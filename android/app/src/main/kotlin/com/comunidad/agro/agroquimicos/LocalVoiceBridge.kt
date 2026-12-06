package com.comunidad.agro.agroquimicos

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Puente de texto, estados y permisos para [LocalVoiceEngine]. */
class LocalVoiceBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    LocalVoiceEngine.Listener {

    private val method = MethodChannel(messenger, METHOD_CHANNEL)
    private val event = EventChannel(messenger, EVENT_CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val engine = LocalVoiceEngine(activity.applicationContext, this)

    private var sink: EventChannel.EventSink? = null
    private var pendingStart: PendingStart? = null
    private var permissionInFlight = false

    private data class PendingStart(
        val gen: Int,
        val hints: String?,
        val turnMaxMs: Long,
        val turnTimeoutMs: Long,
        val beamSize: Int,
        val wholeProfile: WholeTurnProfile,
    ) {
        fun startOn(engine: LocalVoiceEngine) = engine.start(
            gen, hints, turnMaxMs, turnTimeoutMs,
            beamSize, wholeProfile = wholeProfile,
        )
    }

    init {
        method.setMethodCallHandler(this)
        event.setStreamHandler(this)
    }

    fun detach() {
        permissionInFlight = false
        pendingStart = null
        engine.release()
        method.setMethodCallHandler(null)
        event.setStreamHandler(null)
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "describe" -> result.success(
                engine.describe() + mapOf("airplaneMode" to airplaneMode()),
            )

            "start" -> {
                val gen = call.argument<Int>("gen") ?: 0
                val hints = call.argument<String>("hints")
                val unavailable = engine.unavailableReason()
                if (unavailable != null) {
                    onError(gen, "recognizerUnavailable", unavailable)
                    onEnded(gen, "error")
                    result.success(null)
                    return
                }
                val turnMaxMs = call.argument<Number>("turnMaxMs")?.toLong()
                    ?: LocalVoiceEngine.DEFAULT_TURN_MAX_MS
                val turnTimeoutMs = call.argument<Number>("turnTimeoutMs")?.toLong()
                    ?: LocalVoiceEngine.DEFAULT_TURN_TIMEOUT_MS
                // Ancho del haz del turno entero (F09, 2026-11-10); 1 = voraz.
                val beamSize = call.argument<Number>("beamSize")?.toInt() ?: 1
                val wholeProfile = WholeTurnProfile(
                    requestedThreads = call.argument<Number>("wholeThreads")?.toInt() ?: 4,
                    previewIntervalMs = call.argument<Number>("previewIntervalMs")?.toLong() ?: 0L,
                    vad = call.argument<Boolean>("wholeVad") == true,
                    vulkan = call.argument<Boolean>("wholeVulkan") == true,
                    catalogHints = call.argument<Boolean>("wholeCatalogHints") == true,
                    collectResources = call.argument<Boolean>("wholeCollectResources") == true,
                    compactPauses = call.argument<Boolean>("wholeCompactPauses") == true,
                    briefContext = call.argument<Boolean>("wholeBriefContext") == true,
                )
                val pending = PendingStart(
                    gen, hints, turnMaxMs, turnTimeoutMs,
                    beamSize, wholeProfile,
                )
                if (hasMicPermission()) {
                    pending.startOn(engine)
                    result.success(null)
                } else {
                    pendingStart = pending
                    // La respuesta dice YA que habrá diálogo: llega a Dart antes
                    // que la pausa que el propio diálogo provoca. Si Dart se
                    // enterara sólo por el evento, la pausa podría llegar antes,
                    // la sesión cancelaría y conceder no arrancaría nada
                    // (medido en el emulador, 2026-11-05).
                    result.success("awaitingPermission")
                    if (!permissionInFlight) {
                        permissionInFlight = true
                        activity.requestPermissions(
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            MIC_REQUEST,
                        )
                    }
                }
            }

            "stop" -> {
                engine.stop(call.argument<Int>("gen") ?: 0)
                result.success(null)
            }

            // Con número, sólo ese turno: la pantalla que se va no puede
            // cortar el turno que ya abrió la siguiente (#119).
            "cancel" -> {
                cancelTurn(call.argument<Int>("gen"))
                result.success(null)
            }

            "openSettings" -> result.success(openAppSettings())

            // La pantalla se va: suelta su turno y, si no queda ninguno, la
            // memoria de los modelos. El motor sigue sirviendo a la siguiente.
            "dispose" -> {
                cancelTurn(call.argument<Int>("gen"))
                engine.releaseIfIdle()
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    /** La Activity perdió el foco: se suelta el micrófono sin esperar a Dart. */
    fun onHostPaused() {
        // El diálogo de permisos pausa esta Activity; mientras se espera no hay
        // micrófono abierto y la petición debe sobrevivir (`DEFECTO-005`).
        if (pendingStart != null) return
        engine.cancel()
        send(mapOf("type" to "cancelled"))
    }

    fun onPermissionResult(granted: Boolean) {
        permissionInFlight = false
        val pending = pendingStart ?: return
        pendingStart = null
        if (granted) {
            pending.startOn(engine)
            return
        }
        val permanent = !activity.shouldShowRequestPermissionRationale(
            Manifest.permission.RECORD_AUDIO,
        )
        onError(
            pending.gen,
            if (permanent) "permissionPermanentlyDenied" else "permissionDenied",
            null,
        )
    }

    private fun cancelTurn(gen: Int?) {
        if (gen == null || pendingStart?.gen == gen) pendingStart = null
        engine.cancel(gen)
    }

    private fun hasMicPermission(): Boolean =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun airplaneMode(): Boolean? = try {
        Settings.Global.getInt(activity.contentResolver, Settings.Global.AIRPLANE_MODE_ON) == 1
    } catch (_: Throwable) {
        null
    }

    private fun openAppSettings(): Boolean = try {
        activity.startActivity(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        true
    } catch (_: Throwable) {
        false
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    // --------------------------------------------------------- Engine.Listener

    override fun onStage(gen: Int, stage: String) =
        send(mapOf("type" to "stage", "gen" to gen, "stage" to stage))

    override fun onPartial(gen: Int, text: String) =
        send(mapOf("type" to "partial", "gen" to gen, "text" to text))

    override fun onTurnText(gen: Int, text: String?, ms: Long, outcome: String, info: Map<String, Any?>) {
        if (!info.containsKey("nativeCloseToDeliverUs")) {
            send(mapOf("type" to "turnText", "gen" to gen, "text" to text, "ms" to ms,
                "outcome" to outcome, "info" to info))
            return
        }
        val queuedAtNs = SystemClock.elapsedRealtimeNanos()
        main.post {
            val measured = info + ("bridgeQueueUs" to (SystemClock.elapsedRealtimeNanos() - queuedAtNs) / 1000)
            sink?.success(
                mapOf(
                    "type" to "turnText", "gen" to gen, "text" to text, "ms" to ms,
                    "outcome" to outcome, "info" to measured,
                ),
            )
        }
    }

    override fun onEnded(gen: Int, reason: String) =
        send(mapOf("type" to "ended", "gen" to gen, "reason" to reason))

    override fun onError(gen: Int, code: String, detail: String?) =
        send(mapOf("type" to "error", "gen" to gen, "code" to code, "detail" to detail))

    private fun send(payload: Map<String, Any?>) {
        main.post { sink?.success(payload) }
    }

    companion object {
        const val METHOD_CHANNEL = "agro.voice/local"
        const val EVENT_CHANNEL = "agro.voice/local_events"
        const val MIC_REQUEST = 9010
    }
}
