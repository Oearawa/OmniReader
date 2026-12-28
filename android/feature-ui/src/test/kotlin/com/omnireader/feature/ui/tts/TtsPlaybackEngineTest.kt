package com.omnireader.feature.ui.tts

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private class FakeTtsSpeechDriver(
    var failInit: Boolean = false,
    var failSpeak: Boolean = false,
) : TtsSpeechDriver {
    private var activeCallbacks: TtsSpeechCallbacks? = null
    val spokenTexts = mutableListOf<String>()
    var lastRequestId: String = ""
    var lastSpeed: Double = 1.0
    var lastPitch: Double = 1.0
    var stopCount: Int = 0
    var shutdownCount: Int = 0

    override fun setCallbacks(callbacks: TtsSpeechCallbacks) {
        this.activeCallbacks = callbacks
    }

    override suspend fun init(): Result<Unit> =
        if (failInit) {
            Result.failure(IllegalStateException("没有可用 TTS 引擎"))
        } else {
            Result.success(Unit)
        }

    override suspend fun speak(text: String, requestId: String, speed: Double, pitch: Double): Result<Unit> {
        if (failSpeak) {
            return Result.failure(IllegalStateException("TTS 播报错误"))
        }
        spokenTexts.add(text)
        lastRequestId = requestId
        lastSpeed = speed
        lastPitch = pitch
        activeCallbacks?.onStart(requestId)
        return Result.success(Unit)
    }

    override suspend fun stop() {
        stopCount++
    }

    override suspend fun shutdown() {
        shutdownCount++
    }

    override fun shutdownImmediate() {
        shutdownCount++
    }

    suspend fun simulateComplete(engine: TtsPlaybackEngine) {
        if (lastRequestId.isNotEmpty()) {
            engine.handleSpeechComplete(lastRequestId)
        }
    }
}

private class FakeAudioFocusController(
    var grant: Boolean = true,
) : TtsAudioFocusController {
    var active: Boolean = false
    var abandonCount: Int = 0
    private var lossCallback: (() -> Unit)? = null

    override fun requestFocus(onFocusLost: () -> Unit): Boolean {
        if (!grant) return false
        active = true
        lossCallback = onFocusLost
        return true
    }

    override fun abandonFocus() {
        if (active) abandonCount++
        active = false
        lossCallback = null
    }

    fun triggerFocusLoss() {
        lossCallback?.invoke()
    }
}

private class FakeSleepTimerScheduler : TtsSleepTimerScheduler {
    var scheduledDelayMs: Long? = null
    var cancelCount: Int = 0
    private var callback: (() -> Unit)? = null

    override fun schedule(delayMs: Long, onExpired: () -> Unit) {
        scheduledDelayMs = delayMs
        callback = onExpired
    }

    override fun cancel() {
        cancelCount++
        callback = null
    }

    fun fireExpired() {
        val cb = callback
        callback = null
        cb?.invoke()
    }
}

class TtsPlaybackEngineTest {
    @Test
    fun sentenceSplitter_handlesMixedPunctuationQuotesEmptyAndLongChunks() {
        assertTrue(TtsSentenceSplitter.split("   \n\t ").isEmpty())

        val sample = "“第一句结束了。”第二句在这里！Hello world? \n第三行没有标点"
        val sentences = TtsSentenceSplitter.split(sample, 400)
        assertEquals(4, sentences.size)
        assertEquals("“第一句结束了。”", sentences[0].text)
        assertEquals(0, sentences[0].startCharOffset)
        assertEquals("第二句在这里！", sentences[1].text)
        assertEquals("Hello world?", sentences[2].text)
        assertEquals("第三行没有标点", sentences[3].text)

        val huge = "字".repeat(950)
        val chunks = TtsSentenceSplitter.split(huge, 400)
        assertEquals(3, chunks.size)
        assertEquals(400, chunks[0].text.length)
        assertEquals(400, chunks[1].text.length)
        assertEquals(150, chunks[2].text.length)
        assertEquals(400, chunks[1].startCharOffset)
        assertEquals(800, chunks[2].startCharOffset)
    }

    @Test
    fun clampTtsSpeedAndPitch_enforcesBounds() {
        assertEquals(0.5, clampTtsSpeed(0.1), 0.001)
        assertEquals(2.0, clampTtsSpeed(3.5), 0.001)
        assertEquals(1.26, clampTtsSpeed(1.256), 0.001)
        assertEquals(1.0, clampTtsSpeed(Double.NaN), 0.001)

        assertEquals(0.5, clampTtsPitch(0.2), 0.001)
        assertEquals(2.0, clampTtsPitch(5.0), 0.001)
    }

    @Test
    fun playbackLifecycle_pauseResumeNextPrevAndAutoAdvanceChapter() = runBlocking {
        val driver = FakeTtsSpeechDriver()
        val focus = FakeAudioFocusController()
        val timer = FakeSleepTimerScheduler()
        val engine = TtsPlaybackEngine(driver, CoroutineScope(Dispatchers.Unconfined), focus, timer)

        val synced = mutableListOf<Triple<Int, Int, String>>()
        engine.setProgressSyncListener { ch, off, anchor -> synced.add(Triple(ch, off, anchor)) }
        engine.setChapterProvider { chIdx ->
            when (chIdx) {
                0 -> TtsChapterPayload(0, "第一章", "一章一句。一章二句。")
                1 -> TtsChapterPayload(1, "第二章", "二章一句。")
                else -> null
            }
        }

        engine.setSpeed(1.5)
        engine.startChapter("book:1", "龙族", "江南", 0, "第一章", "一章一句。一章二句。", 0)
        assertEquals(TtsPlaybackStatus.PLAYING, engine.getSnapshot().status)
        assertEquals(0, engine.getSnapshot().sentenceIndex)
        assertEquals(1.5, driver.lastSpeed, 0.001)
        assertTrue(focus.active)

        driver.simulateComplete(engine)
        assertEquals(1, engine.getSnapshot().sentenceIndex)
        assertEquals(5, engine.getSnapshot().currentCharOffset)
        assertEquals(Triple(0, 5, "一章二句。"), synced.last())

        engine.pause()
        assertEquals(TtsPlaybackStatus.PAUSED, engine.getSnapshot().status)
        assertEquals(1, engine.getSnapshot().sentenceIndex)

        engine.resume()
        assertEquals(TtsPlaybackStatus.PLAYING, engine.getSnapshot().status)
        assertEquals(1, engine.getSnapshot().sentenceIndex)

        // Completing last sentence of chapter 0 auto-advances to chapter 1
        driver.simulateComplete(engine)
        assertEquals(1, engine.getSnapshot().chapterIndex)
        assertEquals("第二章", engine.getSnapshot().chapterTitle)
        assertEquals(0, engine.getSnapshot().sentenceIndex)

        // previousSentence at index 0 returns to chapter 0
        engine.previousSentence()
        assertEquals(0, engine.getSnapshot().chapterIndex)

        // nextSentence from 0 -> 1, then nextSentence at end of chapter 1 -> stops at end of book
        engine.nextChapter()
        assertEquals(1, engine.getSnapshot().chapterIndex)
        driver.simulateComplete(engine)
        assertEquals(TtsPlaybackStatus.IDLE, engine.getSnapshot().status)
        assertFalse(focus.active)
    }

    @Test
    fun sleepTimerAndAudioFocusLoss_triggerStopAndPause() = runBlocking {
        val driver = FakeTtsSpeechDriver()
        val focus = FakeAudioFocusController()
        val timer = FakeSleepTimerScheduler()
        val engine = TtsPlaybackEngine(driver, CoroutineScope(Dispatchers.Unconfined), focus, timer)

        engine.startChapter("book:2", "测试书", "作者", 0, "第一章", "第一句。第二句。", 0)
        assertEquals(TtsPlaybackStatus.PLAYING, engine.getSnapshot().status)

        // Losing audio focus auto-pauses
        focus.triggerFocusLoss()
        assertEquals(TtsPlaybackStatus.PAUSED, engine.getSnapshot().status)

        engine.resume()
        assertEquals(TtsPlaybackStatus.PLAYING, engine.getSnapshot().status)

        // Setting 15 min sleep timer schedules 900_000 ms; firing stops engine cleanly
        engine.setSleepTimerMinutes(15)
        assertEquals(900_000L, timer.scheduledDelayMs)
        assertEquals(15, engine.getSnapshot().sleepTimerMinutes)

        timer.fireExpired()
        assertEquals(TtsPlaybackStatus.IDLE, engine.getSnapshot().status)
        assertEquals(0, engine.getSnapshot().sleepTimerMinutes)
        assertFalse(focus.active)
    }

    @Test
    fun driverFailure_transitionsToErrorGracefullyAndShutdownCleansUp() = runBlocking {
        val failingInitDriver = FakeTtsSpeechDriver(failInit = true)
        val focus = FakeAudioFocusController()
        val engine1 = TtsPlaybackEngine(failingInitDriver, CoroutineScope(Dispatchers.Unconfined), focus)
        engine1.startChapter("book:3", "坏引擎", "", 0, "第一章", "测试正文。", 0)
        assertEquals(TtsPlaybackStatus.ERROR, engine1.getSnapshot().status)
        assertTrue(engine1.getSnapshot().errorMessage.contains("没有可用 TTS 引擎"))
        engine1.shutdown()
        assertEquals(1, failingInitDriver.shutdownCount)

        val failingSpeakDriver = FakeTtsSpeechDriver(failSpeak = true)
        val engine2 = TtsPlaybackEngine(failingSpeakDriver, CoroutineScope(Dispatchers.Unconfined), focus)
        engine2.startChapter("book:4", "播报异常", "", 0, "第一章", "测试正文。", 0)
        assertEquals(TtsPlaybackStatus.ERROR, engine2.getSnapshot().status)
        assertFalse(focus.active)
        engine2.shutdownImmediate()
        assertEquals(1, failingSpeakDriver.shutdownCount)
    }

    @Test
    fun auditHardening_requestPauseImmediatePreventsChapterAdvance_andDecimalEllipsisIntact() = runBlocking {
        // 1. Decimal numbers & ASCII ellipsis must not be split into broken fragments
        val sentences = TtsSentenceSplitter.split("圆周率约等于3.14。等等...继续。")
        assertEquals(listOf("圆周率约等于3.14。", "等等...", "继续。"), sentences.map { it.text })

        // 2. Synchronous requestPauseImmediate() inside onChapterCompleted prevents auto-advancing
        val driver = FakeTtsSpeechDriver()
        val focus = FakeAudioFocusController()
        val engine = TtsPlaybackEngine(driver, CoroutineScope(Dispatchers.Unconfined), focus)
        var advanced = false
        engine.setChapterProvider(TtsChapterProvider { chapterIndex ->
            if (chapterIndex == 1) {
                advanced = true
                TtsChapterPayload(1, "第二章", "不应朗读。")
            } else {
                null
            }
        })
        engine.setChapterCompletedListener {
            engine.requestPauseImmediate()
        }
        engine.startChapter("book:eoc", "测试", "作者", 0, "第一章", "唯一一句。", 0)
        driver.simulateComplete(engine)
        assertFalse("requestPauseImmediate must prevent auto-advancing to chapter 1", advanced)
        assertEquals(TtsPlaybackStatus.PAUSED, engine.getSnapshot().status)
    }
}
