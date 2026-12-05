package com.comunidad.agro.agroquimicos

/** Un lector posee el PCM y la fuente hasta que termina su última lectura. */
internal class WholeTurnCapture(
    private val capacity: Int,
    private val readSize: Int,
    private val onProcessing: () -> Unit,
) {
    data class Result(
        val pcm: ShortArray,
        val size: Int,
        val reason: String,
        val openFailure: Pair<String, String>? = null,
    )

    @Volatile private var end: String? = null
    private var source: LocalVoiceEngine.PcmSource? = null

    @Synchronized
    fun stop(reason: String) {
        if (end != null) return
        end = reason
        onProcessing()
        source?.stopReading()
    }

    @Synchronized
    fun cancel() {
        if (end == "cancelled") return
        end = "cancelled"
        source?.stopReading()
    }

    /** Acepta la lectura en curso después de «Terminar». Cancelar invalida todo el turno. */
    fun read(
        audio: LocalVoiceEngine.PcmSource,
        onSamples: ((ShortArray, Int) -> Unit)? = null,
        onListening: () -> Unit,
    ): Result? {
        val pcm = ShortArray(capacity)
        var size = 0
        try {
            end?.let { return if (it == "cancelled") null else Result(pcm, 0, it) }
            val failure = audio.open()
            synchronized(this) {
                end?.let { return if (it == "cancelled") null else Result(pcm, 0, it) }
                if (failure != null) return Result(pcm, 0, "error", failure)
                source = audio
                onListening()
            }
            while (end == null && size < capacity) {
                val count = audio.readInto(pcm, size, minOf(readSize, capacity - size))
                if (count == LocalVoiceEngine.PcmSource.EOF) break
                if (count < 0) {
                    stop("error")
                    break
                }
                size += count
                if (count > 0) onSamples?.invoke(pcm, size)
            }
            stop(if (size == capacity) "maxDuration" else "stoppedByUser")
            val reason = end ?: "stoppedByUser"
            return if (reason == "cancelled") null else Result(pcm, size, reason)
        } finally {
            synchronized(this) { source = null }
            audio.close()
        }
    }
}
