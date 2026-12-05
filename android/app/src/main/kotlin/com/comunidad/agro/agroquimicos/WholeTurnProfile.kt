package com.comunidad.agro.agroquimicos

import android.os.SystemClock
import java.util.concurrent.Executor

data class WholeTurnProfile(
    val requestedThreads: Int = 4,
    val previewIntervalMs: Long = 0,
    val vad: Boolean = false,
    val vulkan: Boolean = false,
    val catalogHints: Boolean = false,
    val collectResources: Boolean = false,
    val compactPauses: Boolean = false,
    val briefContext: Boolean = false,
) {
    companion object {
        val threadOptions = setOf(2, 4, 6, 8)
    }

    val threads get() = requestedThreads.takeIf { it in threadOptions } ?: 4
    val interval get() = if (previewIntervalMs == 0L) 0L else previewIntervalMs.coerceIn(750L, 6000L)
    fun effectiveThreads(available: Int) = minOf(threads, available.coerceAtLeast(1))
}

/** El aborto pertenece a una invocación. Libera su señal después del retorno JNI. */
internal class WhisperJob {
    @Volatile var cancelled = false
        private set
    private var handle = 0L

    @Synchronized
    fun cancel() {
        cancelled = true
        if (handle != 0L) WhisperNative.cancelJob(handle)
    }

    fun run(block: (Long) -> String?): String? {
        val token = synchronized(this) {
            if (cancelled) return null
            WhisperNative.newJob().also { handle = it }
        }
        if (token == 0L) return null
        try {
            return block(token)
        } finally {
            synchronized(this) {
                handle = 0L
                WhisperNative.freeJob(token)
            }
        }
    }
}

/** Sólo se publica un prefijo recibido. El lector escribe después de ese prefijo. */
internal class WholeTurnPreview(
    private val executor: Executor,
    private val stepSamples: Int,
    private val run: (ShortArray, Int, WhisperJob) -> String?,
    private val publish: (String) -> Unit,
) {
    private data class Snapshot(val pcm: ShortArray, val size: Int)

    private var pending: Snapshot? = null
    private var scheduled = false
    private var closed = false
    private var active: WhisperJob? = null
    private var lastOffered = 0
    private var lastText: String? = null
    private var waitingSince: Long? = null
    var waitMs = 0L
        private set

    @Synchronized
    fun offer(pcm: ShortArray, size: Int) {
        if (closed || size - lastOffered < stepSamples) return
        lastOffered = size
        pending = Snapshot(pcm, size)
        schedule()
    }

    @Synchronized
    fun close(): Boolean {
        closed = true
        pending = null
        val job = active ?: return false
        if (waitingSince == null) waitingSince = SystemClock.elapsedRealtime()
        job.cancel()
        return true
    }

    private fun schedule() {
        if (!scheduled && pending != null) {
            scheduled = true
            executor.execute(::decode)
        }
    }

    private fun decode() {
        val job = WhisperJob()
        val snapshot = synchronized(this) {
            pending?.also {
                active = job
                pending = null
            } ?: run {
                scheduled = false
                return
            }
        }
        var text: String? = null
        try {
            text = run(snapshot.pcm, snapshot.size, job)
        } finally {
            synchronized(this) {
                waitingSince?.let { waitMs = SystemClock.elapsedRealtime() - it }
                active = null
                scheduled = false
                if (!closed && !text.isNullOrBlank() && text != lastText) {
                    lastText = text
                    publish(text)
                }
                schedule()
            }
        }
    }
}
