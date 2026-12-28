package com.omnireader.feature.ui.tts

import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.ReplaceRuleContext
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ReplaceRuleTarget
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.core.model.TtsVoiceOption
import com.omnireader.feature.ui.reader.TxtThemePalette
import com.omnireader.feature.ui.reader.resolveTxtThemeColors
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class MockVoiceTtsDriver(
    private val availableVoices: List<TtsVoiceOption>,
) : TtsSpeechDriver {
    private var callbacks: TtsSpeechCallbacks? = null
    val spokenTexts = mutableListOf<String>()
    var activeVoiceId: String? = null

    override suspend fun init(): Result<Unit> = Result.success(Unit)
    override fun setCallbacks(callbacks: TtsSpeechCallbacks) {
        this.callbacks = callbacks
    }

    override suspend fun speak(text: String, requestId: String, speed: Double, pitch: Double): Result<Unit> {
        spokenTexts.add(text)
        callbacks?.onStart(requestId)
        return Result.success(Unit)
    }

    override suspend fun stop() {}
    override suspend fun shutdown() {}

    override suspend fun listVoices(): List<TtsVoiceOption> = availableVoices

    override suspend fun setVoice(voiceId: String?): Boolean {
        if (voiceId == null) {
            activeVoiceId = null
            return true
        }
        val exists = availableVoices.any { it.voiceId == voiceId }
        return if (exists) {
            activeVoiceId = voiceId
            true
        } else {
            activeVoiceId = null
            false
        }
    }
}

class TtsVoiceSkipAndHeatmapTest {

    @Test
    fun chainsReplaceRulesBeforeTtsSkipRulesWithoutMutatingSource() = runBlocking {
        val driver = MockVoiceTtsDriver(emptyList())
        val engine = TtsPlaybackEngine(driver = driver, scope = CoroutineScope(Dispatchers.Unconfined))

        val replaceRules = listOf(
            ReplaceRuleRecord(
                id = "r1",
                name = "清理广告水印",
                pattern = "【广告推广】",
                replacement = "",
                isRegex = false,
                enabled = true,
            ),
        )
        engine.setTextPreprocessor { bid, bTitle, rawText ->
            ReplaceRuleEngine.applyToText(
                text = rawText,
                rules = replaceRules,
                context = ReplaceRuleContext(bookTitle = bTitle, bookId = bid, target = ReplaceRuleTarget.CONTENT),
                revision = 1L,
            ).text
        }
        engine.setSkipRuleConfig(
            TtsSkipRuleConfig(
                skipBracketedNotes = true,
                skipUrlsAndEmails = true,
                skipSymbolOnlyLines = true,
                customSkipPatterns = listOf("^本章完$", "[bad("),
            ),
        )

        val originalChapter =
            "【广告推广】第一句正文（PS：作者说）。\n======\n访问 https://example.com 继续读。\n本章完"
        engine.startChapter(
            bookId = "b1",
            bookTitle = "测试书",
            bookAuthor = "作者",
            chapterIndex = 0,
            chapterTitle = "第一章",
            chapterText = originalChapter,
        )

        val spokenFirst = driver.spokenTexts.firstOrNull().orEmpty()
        assertFalse(spokenFirst.contains("广告推广"))
        assertFalse(spokenFirst.contains("作者说"))
        assertFalse(spokenFirst.contains("https://"))
        assertFalse(spokenFirst.contains("======"))
        assertTrue(spokenFirst.contains("第一句正文"))
        // Original string remains completely intact
        assertTrue(originalChapter.contains("【广告推广】"))
        assertTrue(originalChapter.contains("（PS：作者说）"))
    }

    @Test
    fun listsVoicesSwitchesAndFallsBackSilentlyWhenMissing() = runBlocking {
        val voices = listOf(
            TtsVoiceOption("zh-cn-offline-1", "中文离线女声", "zh-CN", 400, false),
            TtsVoiceOption("en-us-online-1", "English Online", "en-US", 300, true),
        )
        val driver = MockVoiceTtsDriver(voices)
        val engine = TtsPlaybackEngine(driver = driver, scope = CoroutineScope(Dispatchers.Unconfined))

        val listed = engine.listAvailableVoices()
        assertEquals(2, listed.size)
        assertEquals("zh-cn-offline-1", listed[0].voiceId)

        assertTrue(engine.setVoiceId("zh-cn-offline-1"))
        assertEquals("zh-cn-offline-1", driver.activeVoiceId)
        assertEquals("zh-cn-offline-1", engine.getSnapshot().selectedVoiceId)

        // Missing voice gracefully falls back to null (system default)
        assertFalse(engine.setVoiceId("nonexistent-voice-999"))
        assertNull(driver.activeVoiceId)
        assertNull(engine.getSnapshot().selectedVoiceId)
    }

    @Test
    fun resolveTxtThemeColorsAppliesCustomAndFallsBackToSepiaWhenDeleted() {
        val custom = CustomThemeRecord(
            themeId = "ocean_dark",
            name = "深海夜读",
            backgroundHex = "#101820",
            textHex = "#D6E2EC",
            secondaryTextHex = "#7A8E9E",
            accentHex = "#3B9EFF",
            isDark = true,
        )
        val resolved = resolveTxtThemeColors("custom:ocean_dark", listOf(custom))
        assertEquals("custom:ocean_dark", resolved.wireValue)
        assertTrue(resolved.isDark)

        // Missing or soft-deleted custom theme falls back to SEPIA seamlessly
        val fallbackMissing = resolveTxtThemeColors("custom:deleted_id", listOf(custom))
        assertEquals(TxtThemePalette.SEPIA.wireValue, fallbackMissing.wireValue)
        assertEquals(TxtThemePalette.SEPIA.bgInt, fallbackMissing.bgInt)
        assertFalse(fallbackMissing.isDark)

        val fallbackDeleted = resolveTxtThemeColors("custom:ocean_dark", listOf(custom.copy(deleted = true)))
        assertEquals(TxtThemePalette.SEPIA.wireValue, fallbackDeleted.wireValue)
    }
}
