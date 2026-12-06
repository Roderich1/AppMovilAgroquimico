package com.comunidad.agro.agroquimicos

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.SystemClock
import android.util.Log
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Captura PCM mono en memoria y transcribe cada turno con Whisper Small. */
class LocalVoiceEngine(
    context: Context,
    private val listener: Listener,
    /** De dónde sale el audio. En la app, siempre el micrófono. */
    private val openSource: () -> PcmSource = ::MicrophoneSource,
) {

    /**
     * Fuente de PCM 16 kHz mono de un turno.
     *
     * La app usa sólo [MicrophoneSource]. Existe como interfaz para que la
     * prueba instrumentada (`androidTest`) pueda pasar audio de referencia por
     * el mismo motor con Whisper Small y sin micrófono.
     */
    interface PcmSource {
        /** `null` si quedó abierta; si no, (código, detalle) del fallo. */
        fun open(): Pair<String, String>?

        /** Bloquea hasta tener audio. [EOF] al terminar; otro negativo es error. */
        fun read(buffer: ShortArray): Int

        /** El micrófono puede escribir directamente en el buffer acotado del turno. */
        fun readInto(buffer: ShortArray, offset: Int, count: Int): Int {
            val block = ShortArray(count)
            val read = read(block)
            if (read > 0) block.copyInto(buffer, offset, endIndex = read)
            return read
        }

        /** Desbloquea al lector. El turno entero espera su retorno antes de liberar la fuente. */
        fun stopReading() = close()

        /** Desbloquea [read] y suelta el recurso. Idempotente. */
        fun close()

        companion object {
            const val EOF = Int.MIN_VALUE
        }
    }

    /** El micrófono, con `AudioRecord`. El permiso lo comprobó el puente. */
    class MicrophoneSource : PcmSource {
        @Volatile private var record: AudioRecord? = null

        @SuppressLint("MissingPermission")
        override fun open(): Pair<String, String>? {
            val minBuffer = AudioRecord.getMinBufferSize(
                SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            )
            val audio = try {
                AudioRecord(
                    MediaRecorder.AudioSource.VOICE_RECOGNITION, SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                    maxOf(minBuffer, CHUNK_SAMPLES * 2 * 4),
                )
            } catch (t: Throwable) {
                return "engineFailure" to "audio:${t.javaClass.simpleName}"
            }
            if (audio.state != AudioRecord.STATE_INITIALIZED) {
                audio.release()
                return "engineFailure" to "audio-init"
            }
            try {
                audio.startRecording()
            } catch (_: Throwable) {
                audio.release()
                return "engineFailure" to "audio-start"
            }
            if (audio.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                // Otra app tiene el micrófono.
                audio.release()
                return "busy" to "microphone-in-use"
            }
            record = audio
            // Lo que el sistema entregó de verdad (diagnóstico F09): sin audio.
            Log.i(
                TAG,
                "captura: pedido=$SAMPLE_RATE Hz real=${audio.sampleRate} Hz " +
                    "canales=${audio.channelCount} formato=${audio.audioFormat} " +
                    "fuente=VOICE_RECOGNITION",
            )
            return null
        }

        override fun read(buffer: ShortArray): Int =
            record?.read(buffer, 0, buffer.size) ?: PcmSource.EOF

        override fun readInto(buffer: ShortArray, offset: Int, count: Int): Int =
            record?.read(buffer, offset, count, AudioRecord.READ_BLOCKING) ?: PcmSource.EOF

        @Synchronized
        override fun stopReading() {
            val audio = record ?: return
            try {
                if (audio.recordingState == AudioRecord.RECORDSTATE_RECORDING) audio.stop()
            } catch (_: IllegalStateException) {
                // El lector ya tiene la orden de terminar y liberará la fuente.
            }
        }

        @Synchronized
        override fun close() {
            val audio = record ?: return
            record = null
            try {
                audio.stop()
            } catch (_: Throwable) {
                // Ya detenido: lo que importa es soltar el micrófono.
            }
            audio.release()
        }
    }

    interface Listener {
        fun onStage(gen: Int, stage: String)
        fun onPartial(gen: Int, text: String)
        fun onTurnText(gen: Int, text: String?, ms: Long, outcome: String, info: Map<String, Any?>)
        fun onEnded(gen: Int, reason: String)
        fun onError(gen: Int, code: String, detail: String?)
    }

    private val models = LocalVoiceModels(context.applicationContext)
    private val wholeReader: ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread(r, "agro-voz-turno")
    }

    /** Una inferencia a la vez sobre el contexto compartido. */
    private val reviewer: ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread(r, "agro-voz-revision").apply { priority = Thread.NORM_PRIORITY - 1 }
    }

    /** Aborta una inferencia que supera el límite del turno. */
    private val watchdog: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "agro-voz-tope").apply { isDaemon = true }
    }

    @Volatile private var whisper: Long = 0L
    @Volatile private var whisperBackend = "cpu"
    private var vadContext = 0L
    private val vulkanGuard = WhisperVulkanGuard.forApp(context)
    private val vulkanCompiled by lazy {
        WhisperNative.available && runCatching { WhisperNative.vulkanCompiled() }.getOrDefault(false)
    }
    private val power = context.getSystemService(android.os.PowerManager::class.java)
    @Volatile private var whisperFailure: String? = null

    @Volatile private var turn: WholeTurn? = null

    fun describe(): Map<String, Any?> = mapOf(
        "model" to models.whisperName,
        "unavailableReason" to unavailableReason(),
        "vadPresent" to models.vadPresent,
        "vulkanCompiled" to vulkanCompiled,
        "vulkanDisabled" to vulkanGuard.disabled,
        "processors" to availableProcessors(),
    )

    fun unavailableReason(): String? = when {
        models.whisperName == null -> "small-not-packaged"
        !WhisperNative.available -> WhisperNative.loadFailure ?: "native-lib"
        else -> whisperFailure
    }

    /** Carga el modelo desde el ejecutor de inferencia. */
    private fun ensureWhisper(backend: String = "cpu"): Boolean {
        if (whisper != 0L && whisperBackend == backend) return true
        if (!WhisperNative.available || (backend == "cpu" && whisperFailure != null)) return false
        return try {
            val file = models.whisperOrNull() ?: run {
                whisperFailure = "model-missing"
                return false
            }
            if (whisper != 0L) {
                WhisperNative.free(whisper)
                whisper = 0L
            }
            val started = SystemClock.elapsedRealtime()
            whisper = if (backend == "vulkan") WhisperNative.initVulkan(file.absolutePath)
                else WhisperNative.init(file.absolutePath)
            if (backend == "vulkan" && whisper != 0L && !WhisperNative.isVulkan(whisper)) {
                WhisperNative.free(whisper)
                whisper = 0L
            }
            if (backend == "vulkan" && whisper == 0L) return false
            if (whisper == 0L) {
                whisperFailure = "model-load"
            } else {
                whisperBackend = backend
                whisperFailure = null
            }
            Log.i(TAG, "Whisper Small cargado en ${SystemClock.elapsedRealtime() - started} ms")
            whisper != 0L
        } catch (e: LocalVoiceModels.ModelException) {
            if (backend == "vulkan") return false
            whisperFailure = e.code
            false
        } catch (t: Throwable) {
            if (backend == "vulkan") return false
            whisperFailure = "model-${t.javaClass.simpleName}"
            false
        }
    }

    // ------------------------------------------------------------------ turnos

    /** Abre un turno después de comprobar el permiso de micrófono. */
    @Synchronized
    fun start(
        gen: Int,
        hints: String?,
        turnMaxMs: Long = DEFAULT_TURN_MAX_MS,
        turnTimeoutMs: Long = DEFAULT_TURN_TIMEOUT_MS,
        beamSize: Int = 5,
        wholeProfile: WholeTurnProfile = WholeTurnProfile(),
    ) {
        if (turn != null) {
            listener.onError(gen, "busy", "turn-already-open")
            return
        }
        unavailableReason()?.let { reason ->
            listener.onError(gen, "recognizerUnavailable", reason)
            listener.onEnded(gen, "error")
            return
        }
        val next = WholeTurn(
            gen, hints?.takeIf { it.isNotBlank() },
            turnMaxMs.coerceIn(MIN_TURN_MAX_MS, MAX_TURN_MAX_MS),
            turnTimeoutMs.coerceIn(MIN_TURN_TIMEOUT_MS, MAX_TURN_TIMEOUT_MS),
            beamSize.coerceIn(1, MAX_BEAM_SIZE),
            wholeProfile,
        )
        turn = next
        reviewer.execute { next.preloadModel() }
        wholeReader.execute { next.begin() }
    }

    /** Deja de escuchar, termina lo pendiente y entrega lo último. */
    fun stop(gen: Int) {
        val current = turn ?: return
        if (current.gen != gen) return
        current.requestStop("stoppedByUser")
    }

    /**
     * Descarta el turno: no habrá más eventos suyos.
     *
     * Con [gen], sólo si es el turno en curso (#119). Sin número —la Activity
     * perdió el foco, o se desmonta— se descarta el que haya.
     */
    fun cancel(gen: Int? = null) {
        val current = turn ?: return
        if (gen != null && current.gen != gen) return
        current.cancel()
        finish(current)
    }

    fun releaseIfIdle() {
        reviewer.execute {
            if (turn == null) freeModels()
        }
    }

    fun release() {
        cancel()
        reviewer.execute { freeModels() }
    }

    private fun freeModels() {
        if (whisper != 0L) WhisperNative.free(whisper)
        whisper = 0L
        if (vadContext != 0L) WhisperNative.freeVad(vadContext)
        vadContext = 0L
    }

    @Synchronized
    private fun finish(completed: WholeTurn) {
        if (turn === completed) turn = null
    }

    private inner class WholeTurn(
        val gen: Int,
        val hints: String?,
        val maxMs: Long,
        val timeoutMs: Long,
        val beamSize: Int,
        val profile: WholeTurnProfile,
    ) {
        @Volatile var cancelled = false
        private val capturedAt = SystemClock.elapsedRealtime()
        private val processors = availableProcessors()
        private val threadsInUse = profile.effectiveThreads(processors)
        private var firstPreviewMs: Long? = null
        private var fallback: String? = null
        private var modelLoadMs = 0L
        @Volatile private var closeAtNs = 0L
        private val finalJob = WhisperJob()
        private val preview = profile.interval.takeIf { it > 0 }?.let { interval ->
            WholeTurnPreview(reviewer, (SAMPLE_RATE * interval / 1000).toInt(), ::decodePreview) { text ->
                if (!cancelled) {
                    if (firstPreviewMs == null) firstPreviewMs = SystemClock.elapsedRealtime() - capturedAt
                    listener.onPartial(gen, text)
                }
            }
        }
        private val capture = WholeTurnCapture(
            (maxMs * SAMPLE_RATE / 1000).toInt(), CHUNK_SAMPLES,
        ) {
            closeAtNs = SystemClock.elapsedRealtimeNanos()
            preview?.close()
            listener.onStage(gen, "processing")
        }

        fun preloadModel() {
            if (!cancelled) ensureWholeModel()
        }

        /** Se decide y reutiliza en reviewer, también durante el reintento. */
        private fun ensureWholeModel(): Boolean {
            var target = if (profile.vulkan && fallback == null) "vulkan" else "cpu"
            if (target == "vulkan" && (!vulkanCompiled || vulkanGuard.disabled)) {
                fallback = if (!vulkanCompiled) "vulkan-not-built" else "vulkan-disabled"
                target = "cpu"
            }
            if (whisper != 0L && whisperBackend == target) return true
            val started = SystemClock.elapsedRealtime()
            try {
                if (target == "vulkan") {
                    if (vulkanGuard.begin()) {
                        val ready = ensureWhisper("vulkan")
                        vulkanGuard.complete(ready)
                        if (ready) return true
                        fallback = "vulkan-init"
                    } else {
                        fallback = "vulkan-disabled"
                    }
                }
                return ensureWhisper()
            } finally {
                modelLoadMs += SystemClock.elapsedRealtime() - started
            }
        }

        private fun decode(
            samples: FloatArray, job: WhisperJob, beam: Int, noSpeech: FloatArray,
            provisional: Boolean, timings: LongArray? = null,
        ): String? {
            fun invoke() = runCatching {
                job.run { token ->
                    if (profile.briefContext && !provisional) {
                        try {
                            return@run WhisperNative.transcribeJobBrief(
                                whisper, samples, hints, threadsInUse, noSpeech, beam, token,
                                profile.catalogHints, timings,
                            )
                        } catch (_: UnsatisfiedLinkError) {
                            // Las bibliotecas anteriores conservan el contexto habitual.
                        }
                    }
                    if (timings != null) {
                        try {
                            return@run WhisperNative.transcribeJobTimed(
                                whisper, samples, hints, threadsInUse, noSpeech, beam, token,
                                provisional, profile.catalogHints, timings,
                            )
                        } catch (_: UnsatisfiedLinkError) {
                            // Una biblioteca ya empaquetada conserva la entrada anterior.
                        }
                    }
                    WhisperNative.transcribeJob(
                        whisper, samples, hints, threadsInUse, noSpeech, beam, token,
                        provisional, profile.catalogHints,
                    )
                }
            }.getOrNull()
            if (job.cancelled) return null
            if (whisperBackend != "vulkan") return invoke()
            if (vulkanGuard.begin()) {
                val text = invoke()
                vulkanGuard.complete(text != null || job.cancelled)
                if (text != null || job.cancelled) return text
                fallback = "vulkan-inference"
            } else {
                fallback = "vulkan-disabled"
            }
            return if (!job.cancelled && ensureWholeModel()) invoke() else null
        }

        private fun decodePreview(pcm: ShortArray, size: Int, job: WhisperJob): String? {
            if (job.cancelled || cancelled) return null
            val samples = WholeTurnAudio.select(pcm, size)?.floatSamples(pcm) ?: return null
            if (job.cancelled || !ensureWholeModel()) return null
            return decode(samples, job, 1, FloatArray(1), provisional = true)?.trim()
        }

        fun begin() {
            if (cancelled) return
            try {
                val result = capture.read(openSource(), preview?.let { it::offer }) {
                    listener.onStage(gen, "listening")
                } ?: return
                val failure = result.openFailure
                if (failure != null) fail(failure.first, failure.second)
                else if (result.reason == "error") fail("engineFailure", "audio-read")
                else {
                    val deliveredAtNs = SystemClock.elapsedRealtimeNanos()
                    reviewer.execute { transcribe(result, deliveredAtNs) }
                }
            } catch (t: Throwable) {
                preview?.close()
                fail("engineFailure", "collect:${t.javaClass.simpleName}")
            }
        }

        fun requestStop(reason: String) = capture.stop(reason)

        @Synchronized
        fun cancel() {
            cancelled = true
            preview?.close()
            finalJob.cancel()
            capture.cancel()
        }

        /** Hilo de revisión: una inferencia a la vez en el proceso. */
        private fun transcribe(result: WholeTurnCapture.Result, deliveredAtNs: Long) {
            if (cancelled) return
            val reviewAtNs = SystemClock.elapsedRealtimeNanos()
            val pcm = result.pcm
            val stats = (if (result.size == 0) mapOf("audioMs" to 0L)
                else PcmStats.of(pcm, length = result.size)).toMutableMap().apply {
                put("closedBy", result.reason)
                put("droppedMs", 0)
                put("variant", "small")
                put("beamSize", beamSize)
                put("threads", threadsInUse)
                put("threadsRequested", profile.threads)
                put("processors", processors)
                put("previewIntervalMs", profile.interval)
                put("firstPreviewMs", firstPreviewMs)
                put("previewWaitMs", preview?.waitMs ?: 0L)
                put("closeToReviewMs", (reviewAtNs - closeAtNs) / 1_000_000)
                if (profile.collectResources) {
                    put("captureCloseUs", (deliveredAtNs - closeAtNs) / 1000)
                    put("reviewQueueUs", (reviewAtNs - deliveredAtNs) / 1000)
                    put("audioStatsUs", (SystemClock.elapsedRealtimeNanos() - reviewAtNs) / 1000)
                    put("capturedSamples", result.size)
                    put("promptChars", hints?.length ?: 0)
                    put("decodeTimeoutMs", timeoutMs)
                }
                put("audioProfile", if (profile.vad) "silero-edges" else "digital-zeros")
                put("promptProfile", if (profile.catalogHints) "catalog-balanced" else "reference")
                put("requestedBackend", if (profile.vulkan) "vulkan" else "cpu")
                put("vulkanCompiled", vulkanCompiled)
            }
            val prepStart = SystemClock.elapsedRealtimeNanos()
            val window = WholeTurnAudio.select(pcm, result.size)
            val prepared = window?.floatSamples(pcm)
            val edges = if (profile.vad && prepared != null) vadTrim(prepared, stats) else prepared
            val samples = if (profile.compactPauses && edges != null) {
                val compacted = runCatching { WhisperNative.compactPurchasePauses(edges) }.getOrNull()
                stats["pauseCompression"] = if (compacted == null) "unavailable" else "evaluated"
                stats["pauseRemovedSamples"] = edges.size - (compacted?.size ?: edges.size)
                if (compacted != null) stats["audioProfile"] = "${stats["audioProfile"]}+compact-pauses"
                compacted ?: edges
            } else edges
            stats["preprocessUs"] = (SystemClock.elapsedRealtimeNanos() - prepStart) / 1000
            stats["processedAudioMs"] = (samples?.size ?: 0) * 1000L / SAMPLE_RATE
            if (profile.collectResources) stats["processedSamples"] = samples?.size ?: 0
            if (samples == null) {
                stats["loadMs"] = modelLoadMs
                stats["model"] = models.whisperName
                deliver("", 0L, "noSignal", stats, "noSignal")
                return
            }
            val modelBefore = modelLoadMs
            val modelCheckAtNs = SystemClock.elapsedRealtimeNanos()
            val ready = ensureWholeModel()
            if (profile.collectResources) {
                stats["modelReadyCheckUs"] = (SystemClock.elapsedRealtimeNanos() - modelCheckAtNs) / 1000
                stats["loadInReviewMs"] = modelLoadMs - modelBefore
            }
            stats["loadMs"] = modelLoadMs
            if (cancelled) return
            if (!ready) {
                val detail = whisperFailure ?: WhisperNative.loadFailure ?: "model-unavailable"
                stats["detail"] = detail
                synchronized(this) {
                    if (cancelled) return
                    listener.onTurnText(gen, null, 0L, "unavailable", stats)
                    fail("recognizerUnavailable", detail)
                }
                return
            }
            stats["model"] = models.whisperName
            val aborted = AtomicBoolean(false)
            val guard = watchdog.schedule(
                {
                    aborted.set(true)
                    finalJob.cancel()
                },
                timeoutMs,
                TimeUnit.MILLISECONDS,
            )
            val noSpeech = FloatArray(1)
            val started = SystemClock.elapsedRealtimeNanos()
            val loadBefore = modelLoadMs
            val timings = if (profile.collectResources) LongArray(11) { -1 } else null
            val text = try {
                decode(samples, finalJob, beamSize, noSpeech, provisional = false, timings = timings)
            } finally {
                guard.cancel(false)
            }
            val inferenceUs = ((SystemClock.elapsedRealtimeNanos() - started) / 1000 -
                (modelLoadMs - loadBefore) * 1000).coerceAtLeast(0L)
            val took = inferenceUs / 1000
            val outcome = when {
                text != null -> "ok"
                aborted.get() -> "aborted"
                else -> "error"
            }
            stats["inferenceMs"] = took
            stats["loadMs"] = modelLoadMs
            stats["effectiveBackend"] = whisperBackend
            stats["fallback"] = fallback
            if (profile.collectResources) {
                stats["inferenceUs"] = inferenceUs
                val resourcesAtNs = SystemClock.elapsedRealtimeNanos()
                stats["memoryPssKb"] = android.os.Debug.getPss()
                if (android.os.Build.VERSION.SDK_INT >= 29) stats["thermal"] = power?.currentThermalStatus
                runCatching { WhisperNative.cpuFeatures() }.getOrNull()?.let { features ->
                    stats["cpuNeon"] = features and 1 != 0
                    stats["cpuDotprod"] = features and 2 != 0
                    stats["cpuFp16"] = features and 4 != 0
                    stats["cpuI8mm"] = features and 8 != 0
                }
                listOf("jniWaitUs", "melUs", "encoderUs", "promptUs", "decoderUs", "batchDecoderUs", "samplingUs",
                    "jniPrepareUs", "nativeDecodeUs", "jniReturnUs", "encoderContextFrames")
                    .forEachIndexed { index, name -> timings?.get(index)?.takeIf { it >= 0 }?.let { stats[name] = it } }
                stats["resourceMetricsUs"] = (SystemClock.elapsedRealtimeNanos() - resourcesAtNs) / 1000
            }
            stats["noSpeech"] = noSpeech[0].toDouble()
            deliver(text, took, outcome, stats, result.reason)
        }

        private fun vadTrim(samples: FloatArray, stats: MutableMap<String, Any?>): FloatArray {
            val edges = runCatching {
                if (vadContext == 0L) {
                    vadContext = models.vadOrNull()?.let { WhisperNative.initVad(it.absolutePath) } ?: 0L
                }
                if (vadContext == 0L) null else WhisperNative.vadEdges(vadContext, samples)
            }.getOrNull()
            val window = WholeTurnAudio.speechEdges(samples.size, edges)
            stats["vadOutcome"] = when {
                vadContext == 0L -> "unavailable"
                edges == null -> "uncertain"
                window.size == samples.size -> "kept"
                else -> "trimmed"
            }
            return if (window.size == samples.size) samples else samples.copyOfRange(window.start, window.end)
        }

        @Synchronized
        private fun deliver(text: String?, ms: Long, outcome: String, stats: MutableMap<String, Any?>, reason: String) {
            if (cancelled) return
            finish(this)
            if (profile.collectResources) {
                stats["nativeCloseToDeliverUs"] = (SystemClock.elapsedRealtimeNanos() - closeAtNs) / 1000
            }
            listener.onTurnText(gen, text, ms, outcome, stats)
            listener.onEnded(gen, reason)
        }

        @Synchronized
        private fun fail(code: String, detail: String) {
            if (cancelled) return
            finish(this)
            listener.onError(gen, code, detail)
            listener.onEnded(gen, "error")
        }
    }

    /**
     * Métricas del audio de una frase, sin conservar el audio (diagnóstico F09).
     *
     * Niveles en dBFS por ventanas de 50 ms. El «suelo» es el percentil 10 de
     * las ventanas (ruido de fondo); una ventana es voz si supera el suelo en
     * [VOICE_MARGIN_DB]. `trailingQuietMs` cerca de 0 en una frase cerrada al
     * detener indica que se habló hasta el último instante capturado: el final
     * pudo quedar cortado.
     */
    internal object PcmStats {
        private const val WINDOW_MS = 50
        private const val VOICE_MARGIN_DB = 12.0
        private const val CLIP_LEVEL = 32_700

        fun of(pcm: ShortArray, rate: Int = SAMPLE_RATE, length: Int = pcm.size): Map<String, Any?> {
            val n = length
            if (n == 0) return mapOf("audioMs" to 0L)
            var peak = 0
            var clipped = 0
            var sumSq = 0.0
            for (i in 0 until n) {
                val a = abs(pcm[i].toInt())
                if (a > peak) peak = a
                if (a >= CLIP_LEVEL) clipped++
                sumSq += a.toDouble() * a
            }
            val window = rate * WINDOW_MS / 1000
            val levels = ArrayList<Double>()
            val energy = ArrayList<Double>()
            val sizes = ArrayList<Int>()
            var start = 0
            while (start < n) {
                val end = min(n, start + window)
                var w = 0.0
                for (k in start until end) w += pcm[k].toDouble() * pcm[k]
                levels += dbfs(sqrt(w / (end - start)))
                energy += w
                sizes += end - start
                start = end
            }
            val sorted = levels.sorted()
            val floor = sorted[(sorted.size - 1) / 10]
            val loudest = sorted.last()
            val voice = floor + VOICE_MARGIN_DB
            val hasVoice = loudest >= voice
            // Nivel durante el habla y durante el silencio, por separado: la
            // media de toda la frase mezcla los dos (POCO 2026-11-09).
            var speechE = 0.0
            var speechN = 0
            var quietE = 0.0
            var quietN = 0
            for (k in levels.indices) {
                if (levels[k] >= voice) {
                    speechE += energy[k]
                    speechN += sizes[k]
                } else {
                    quietE += energy[k]
                    quietN += sizes[k]
                }
            }
            fun quiet(range: IntProgression): Int {
                var count = 0
                for (k in range) {
                    if (levels[k] >= voice) break
                    count++
                }
                return count * WINDOW_MS
            }
            return mapOf(
                "audioMs" to n * 1000L / rate,
                "rmsDbfs" to dbfs(sqrt(sumSq / n)).roundToInt(),
                "speechRmsDbfs" to if (speechN > 0) dbfs(sqrt(speechE / speechN)).roundToInt() else null,
                "silenceRmsDbfs" to if (quietN > 0) dbfs(sqrt(quietE / quietN)).roundToInt() else null,
                "speechMs" to speechN * 1000L / rate,
                "levelMethod" to "v50ms-p10-12dB",
                "peakDbfs" to dbfs(peak.toDouble()).roundToInt(),
                "floorDbfs" to floor.roundToInt(),
                "loudestDbfs" to loudest.roundToInt(),
                "clipPermille" to clipped * 1000 / n,
                "voiceDetected" to hasVoice,
                "leadingQuietMs" to if (hasVoice) quiet(levels.indices) else -1,
                "trailingQuietMs" to if (hasVoice) quiet(levels.indices.reversed()) else -1,
            )
        }

        private fun dbfs(amplitude: Double): Double =
            if (amplitude <= 0.0) -96.0 else maxOf(-96.0, 20 * log10(amplitude / 32768.0))
    }

    companion object {
        private const val TAG = "AgroVoz"
        const val SAMPLE_RATE = 16_000
        const val CHUNK_SAMPLES = SAMPLE_RATE / 10                  // 100 ms
        private const val MIN_TURN_TIMEOUT_MS = 500L
        const val DEFAULT_TURN_MAX_MS = 30_000L
        private const val MIN_TURN_MAX_MS = 1_000L
        private const val MAX_TURN_MAX_MS = 30_000L
        const val DEFAULT_TURN_TIMEOUT_MS = 45_000L
        /** Haz máximo admitido (whisper.cpp acepta más; no hace falta). */
        private const val MAX_BEAM_SIZE = 8
        private const val MAX_TURN_TIMEOUT_MS = 120_000L
        private fun availableProcessors(): Int = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
    }
}
