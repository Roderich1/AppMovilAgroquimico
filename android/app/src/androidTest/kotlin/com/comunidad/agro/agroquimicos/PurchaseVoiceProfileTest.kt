package com.comunidad.agro.agroquimicos

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.util.ArrayDeque
import java.util.concurrent.Executor

@RunWith(AndroidJUnit4::class)
class PurchaseVoiceProfileTest {
    @Test
    fun previewCoalescesAudioAndReplacesText() {
        val work = ArrayDeque<Runnable>()
        val sizes = mutableListOf<Int>()
        val shown = mutableListOf<String>()
        lateinit var preview: WholeTurnPreview
        preview = WholeTurnPreview(Executor { work.add(it) }, 2, { pcm, size, _ ->
            sizes.add(size)
            if (size == 2) {
                preview.offer(pcm, 4)
                preview.offer(pcm, 6)
                assertTrue(work.isEmpty())
            }
            if (size == 8) "dos litros" else "dos"
        }, { shown.add(it) })
        val pcm = ShortArray(10)
        preview.offer(pcm, 2)
        work.removeFirst().run()
        assertEquals(1, work.size)
        work.removeFirst().run()
        preview.offer(pcm, 8)
        work.removeFirst().run()
        assertEquals(listOf(2, 6, 8), sizes)
        assertEquals(listOf("dos", "dos litros"), shown)
    }

    @Test
    fun stoppingAbortsActivePreviewAndFinalRunsBeforeAnyOtherPreview() {
        val work = ArrayDeque<Runnable>()
        var finalRan = false
        lateinit var preview: WholeTurnPreview
        preview = WholeTurnPreview(Executor { work.add(it) }, 2, { pcm, _, job ->
            preview.offer(pcm, 4)
            assertTrue(preview.close())
            assertTrue(job.cancelled)
            work.add { finalRan = true }
            assertFalse(finalRan)
            "resultado tardío"
        }, { fail("se publicó un parcial después de terminar") })
        preview.offer(ShortArray(4), 2)
        work.removeFirst().run()
        assertEquals(1, work.size)
        work.removeFirst().run()
        assertTrue(finalRan)
    }

    @Test
    fun scopedCancellationCannotResetOrAbortTheFollowingJob() {
        val cancelled = WhisperJob()
        cancelled.cancel()
        assertNull(cancelled.run { throw AssertionError("trabajo cancelado entró a JNI") })
        val next = WhisperJob()
        assertFalse(next.cancelled)
    }

    @Test
    fun threadOptionsRetainTheRequestedValueAndAreBoundedOnlyByDevice() {
        val profile = WholeTurnProfile(requestedThreads = 8)
        assertEquals(8, profile.threads)
        assertEquals(8, profile.effectiveThreads(12))
        assertEquals(6, profile.effectiveThreads(6))
        assertEquals(4, WholeTurnProfile().threads)
    }

    @Test
    fun restartAfterNativeFailureDisablesVulkanBeforeAnotherAttempt() {
        var persisted: String? = null
        fun newGuard() = WhisperVulkanGuard({ persisted }, { persisted = it; true })
        assertTrue(newGuard().begin())
        val restored = newGuard()
        assertFalse(restored.begin())
        assertTrue(restored.disabled)
        assertFalse(newGuard().begin())
        persisted = null
        val recovered = newGuard()
        assertTrue(recovered.begin())
        recovered.complete(false)
        assertTrue(newGuard().disabled)
        persisted = null
        assertTrue(recovered.begin())
        recovered.complete(true)
        assertFalse(newGuard().disabled)
    }

    @Test
    fun ambiguousDetectionPreservesAudioAndConfidentEdgesKeepBothMargins() {
        val length = 48000
        assertEquals(WholeTurnAudio.Window(0, length), WholeTurnAudio.speechEdges(length, null))
        assertEquals(
            WholeTurnAudio.Window(8000, 40000),
            WholeTurnAudio.speechEdges(length, intArrayOf(16000, 32000)),
        )
        assertEquals(
            WholeTurnAudio.Window(0, length),
            WholeTurnAudio.speechEdges(length, intArrayOf(512, length - 512)),
        )
    }
}
