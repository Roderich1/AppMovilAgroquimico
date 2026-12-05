package com.comunidad.agro.agroquimicos

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class WholeTurnCaptureTest {
    private class Source(private val blockRead: Int? = null) : LocalVoiceEngine.PcmSource {
        val started = CountDownLatch(1)
        val readyToReturn = CountDownLatch(1)
        val requestedSizes = mutableListOf<Int>()
        var position = 0
        var stopped = false
        var closed = false
        var opened = false

        override fun open(): Pair<String, String>? {
            opened = true
            return null
        }

        override fun read(buffer: ShortArray): Int {
            check(!closed)
            requestedSizes += buffer.size
            for (i in buffer.indices) buffer[i] = (++position).toShort()
            if (requestedSizes.size == blockRead) {
                started.countDown() // Ya escribió datos, pero todavía no regresó.
                check(readyToReturn.await(5, TimeUnit.SECONDS))
            }
            return buffer.size
        }

        override fun stopReading() { stopped = true }
        override fun close() { closed = true }
    }

    @Test
    fun stopPreservesPreviousBlocksAndTheReadThatHasNotReturnedYet() {
        val stages = mutableListOf<String>()
        val capture = WholeTurnCapture(30, 4) { stages += "processing" }
        val audio = Source(blockRead = 3)
        val task = FutureTask { capture.read(audio) { stages += "listening" } }
        Thread(task).start()
        assertTrue(audio.started.await(5, TimeUnit.SECONDS))
        capture.stop("stoppedByUser")
        capture.stop("maxDuration")
        assertTrue(audio.stopped)
        assertFalse(audio.closed)
        audio.readyToReturn.countDown()
        val result = task.get(5, TimeUnit.SECONDS)!!
        assertEquals("stoppedByUser", result.reason)
        assertArrayEquals(ShortArray(12) { (it + 1).toShort() }, result.pcm.copyOf(result.size))
        assertEquals(listOf("listening", "processing"), stages)
        assertTrue(audio.closed)
    }

    @Test
    fun maximumDurationRequestsOnlyTheRemainingSamples() {
        val capture = WholeTurnCapture(11, 4) {}
        val audio = Source()
        val result = capture.read(audio) {}!!
        assertEquals("maxDuration", result.reason)
        assertEquals(11, result.size)
        assertEquals(listOf(4, 4, 3), audio.requestedSizes)
        assertArrayEquals(ShortArray(11) { (it + 1).toShort() }, result.pcm)
        assertTrue(audio.closed)
    }

    @Test
    fun cancelDiscardsEvenAReturningReadAfterStop() {
        val capture = WholeTurnCapture(30, 4) {}
        val audio = Source(blockRead = 2)
        val task = FutureTask { capture.read(audio) {} }
        Thread(task).start()
        assertTrue(audio.started.await(5, TimeUnit.SECONDS))
        capture.stop("stoppedByUser")
        capture.cancel()
        assertFalse(audio.closed)
        audio.readyToReturn.countDown()
        assertNull(task.get(5, TimeUnit.SECONDS))
        assertTrue(audio.closed)
    }

    @Test
    fun stopBeforeOpeningDoesNotStartTheMic() {
        val capture = WholeTurnCapture(30, 4) {}
        val audio = Source()
        capture.stop("stoppedByUser")
        val result = capture.read(audio) { error("opened after stop") }
        assertNotNull(result)
        assertEquals(0, result!!.size)
        assertFalse(audio.opened)
    }

    @Test
    fun cancelDuringOpenDoesNotWaitForTheDeviceOrReadFromIt() {
        val entered = CountDownLatch(1)
        val canOpen = CountDownLatch(1)
        val closed = CountDownLatch(1)
        val audio = object : LocalVoiceEngine.PcmSource {
            override fun open(): Pair<String, String>? {
                entered.countDown()
                check(canOpen.await(5, TimeUnit.SECONDS))
                return null
            }
            override fun read(buffer: ShortArray): Int = error("read after cancel")
            override fun close() { closed.countDown() }
        }
        val capture = WholeTurnCapture(30, 4) {}
        val task = FutureTask { capture.read(audio) { error("listening after cancel") } }
        Thread(task).start()
        try {
            assertTrue(entered.await(5, TimeUnit.SECONDS))
            capture.cancel()
        } finally {
            canOpen.countDown()
        }
        assertNull(task.get(5, TimeUnit.SECONDS))
        assertEquals(0L, closed.count)
    }

    @Test
    fun digitalSilenceAndCapturedLengthAreRespected() {
        val pcm = ShortArray(16000)
        pcm[9000] = 1 // Fuera de lo capturado.
        assertNull(WholeTurnAudio.select(pcm, 9000))
        assertNull(WholeTurnAudio.select(pcm, 0))
    }

    @Test
    fun lowVoiceAndLongInternalPausesAreKeptWithMargins() {
        val pcm = ShortArray(48000)
        pcm[8000] = 1
        pcm[40000] = -1
        val window = WholeTurnAudio.select(pcm, pcm.size)!!
        assertEquals(4000, window.start)
        assertEquals(44001, window.end)
        assertArrayEquals(
            FloatArray(window.size) { pcm[window.start + it] / 32768f },
            window.floatSamples(pcm),
            0f,
        )
    }

    @Test
    fun noiseAndSpeechNearEitherEdgeLeaveTheEdgesIntact() {
        val noise = ShortArray(16000) { if (it % 2 == 0) 1 else -1 }
        assertEquals(WholeTurnAudio.Window(0, noise.size), WholeTurnAudio.select(noise, noise.size))
        val speech = ShortArray(16000)
        speech[160] = 53
        speech[15800] = -43
        assertEquals(WholeTurnAudio.Window(0, speech.size), WholeTurnAudio.select(speech, speech.size))
    }

    @Test
    fun cancelledCaptureCannotDeliverIntoTheNextTurn() {
        val ended = CountDownLatch(1)
        val outputs = ConcurrentLinkedQueue<Triple<Int, String?, String>>()
        val failures = ConcurrentLinkedQueue<String>()
        val first = Source(blockRead = 1)
        val silent = object : LocalVoiceEngine.PcmSource {
            override fun open(): Pair<String, String>? = null
            override fun read(buffer: ShortArray): Int = buffer.size
            override fun close() {}
        }
        val listener = object : LocalVoiceEngine.Listener {
            override fun onStage(gen: Int, stage: String) {}
            override fun onPartial(gen: Int, text: String, reviewing: Int) {}
            override fun onSegment(gen: Int, seq: Int, vosk: String, review: String?, reviewMs: Long) {}
            override fun onTurnText(gen: Int, text: String?, ms: Long, outcome: String, info: Map<String, Any?>) {
                outputs.add(Triple(gen, text, outcome))
                if (gen == 2) {
                    check(info["audioMs"] == 1000L)
                    check(info["processedAudioMs"] == 0L)
                }
            }
            override fun onEnded(gen: Int, reason: String) { if (gen == 2) ended.countDown() }
            override fun onError(gen: Int, code: String, detail: String?) { failures.add("$gen $code $detail") }
        }
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        var next: LocalVoiceEngine.PcmSource = first
        val engine = LocalVoiceEngine(context, listener) { next }
        try {
            engine.start(1, null, false, mode = LocalVoiceEngine.MODE_WHOLE, variant = "small")
            assertTrue(first.started.await(5, TimeUnit.SECONDS))
            engine.cancel(1)
            next = silent
            engine.start(2, null, false, mode = LocalVoiceEngine.MODE_WHOLE, variant = "small", turnMaxMs = 1000)
            first.readyToReturn.countDown()
            assertTrue(ended.await(60, TimeUnit.SECONDS))
            assertEquals(emptyList<String>(), failures.toList())
            assertEquals(listOf(Triple(2, "", "noSignal")), outputs.toList())
        } finally {
            first.readyToReturn.countDown()
            engine.release()
        }
    }
}
