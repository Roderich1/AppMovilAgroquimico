package com.comunidad.agro.agroquimicos

/**
 * Funciones nativas de `libagro_whisper.so` (whisper.cpp).
 *
 * La librería no viaja en el repositorio: la produce
 * `tool/voice_local/build_whisper_libs.sh`. Si no está en el APK, [available]
 * es `false` y sigue disponible la entrada manual.
 */
object WhisperNative {

    /** `null` si la librería se cargó; si no, por qué. Sin datos dictados. */
    val loadFailure: String? = try {
        System.loadLibrary("agro_whisper")
        null
    } catch (t: Throwable) {
        t.javaClass.simpleName
    }

    val available: Boolean get() = loadFailure == null

    external fun init(modelPath: String): Long
    external fun initVulkan(modelPath: String): Long
    external fun isVulkan(context: Long): Boolean
    external fun vulkanCompiled(): Boolean
    external fun initVad(modelPath: String): Long
    external fun freeVad(context: Long)
    external fun vadEdges(context: Long, audio: FloatArray): IntArray?
    external fun compactPurchasePauses(audio: FloatArray): FloatArray?
    external fun free(context: Long)
    external fun newJob(): Long
    external fun cancelJob(job: Long)
    external fun freeJob(job: Long)
    external fun cpuFeatures(): Int
    external fun transcribeJob(
        context: Long, audio: FloatArray, prompt: String?, threads: Int,
        noSpeech: FloatArray, beam: Int, job: Long, preview: Boolean, boundPrompt: Boolean,
    ): String?
    external fun transcribeJobTimed(
        context: Long, audio: FloatArray, prompt: String?, threads: Int,
        noSpeech: FloatArray, beam: Int, job: Long, preview: Boolean, boundPrompt: Boolean,
        timings: LongArray,
    ): String?
    external fun transcribeJobBrief(
        context: Long, audio: FloatArray, prompt: String?, threads: Int,
        noSpeech: FloatArray, beam: Int, job: Long, boundPrompt: Boolean,
        timings: LongArray?,
    ): String?
}
