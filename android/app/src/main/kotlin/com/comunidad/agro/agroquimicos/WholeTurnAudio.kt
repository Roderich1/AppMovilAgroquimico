package com.comunidad.agro.agroquimicos

/** Sólo trata ceros PCM exactos como ausencia de señal. El ruido y la voz baja pasan íntegros. */
internal object WholeTurnAudio {
    private const val MARGIN_SAMPLES = LocalVoiceEngine.SAMPLE_RATE / 4 // 250 ms por extremo
    private const val MIN_TRIM = LocalVoiceEngine.CHUNK_SAMPLES

    data class Window(val start: Int, val end: Int) {
        val size: Int get() = end - start
        fun floatSamples(pcm: ShortArray): FloatArray = FloatArray(size) { pcm[start + it] / 32768f }
    }

    fun select(pcm: ShortArray, length: Int): Window? {
        var first = 0
        while (first < length && pcm[first] == 0.toShort()) first++
        if (first == length) return null

        var end = length
        while (end > first && pcm[end - 1] == 0.toShort()) end--
        val startWithMargin = maxOf(0, first - MARGIN_SAMPLES)
        val endWithMargin = minOf(length, end + MARGIN_SAMPLES)
        return Window(
            if (startWithMargin >= MIN_TRIM) startWithMargin else 0,
            if (length - endWithMargin >= MIN_TRIM) endWithMargin else length,
        )
    }

    fun speechEdges(length: Int, edges: IntArray?): Window {
        if (edges == null || edges.size != 2 || edges[0] !in 0 until edges[1] || edges[1] > length) {
            return Window(0, length)
        }
        val margin = LocalVoiceEngine.SAMPLE_RATE / 2
        val start = (edges[0] - margin).coerceAtLeast(0)
        val end = (edges[1] + margin).coerceAtMost(length)
        return Window(if (start >= MIN_TRIM) start else 0, if (length - end >= MIN_TRIM) end else length)
    }
}
