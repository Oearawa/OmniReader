package com.omnireader.feature.ui.source

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.ReplaceRuleContext
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ReplaceRuleTarget
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.feature.ui.tts.TtsPlaybackEngine
import com.omnireader.feature.ui.tts.TtsSpeechCallbacks
import com.omnireader.feature.ui.tts.TtsSpeechDriver
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReplaceRuleAndHealthCheckerTest {

    @Test
    fun txtReaderEngine_appliesReplaceRules_protectsImages_andRestoresWhenDisabled() = runBlocking {
        val engine = TxtReaderEngine()
        val book = Book(
            bookId = "txt-f027",
            format = BookFormat.TXT,
            title = "龙族",
            author = "江南",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 1,
            addedAt = 1L,
            lastReadAt = 1L,
            progressRatio = 0.0,
        )
        val rawText = "第一章 测试\n请记住本站域名:abc.com\n[[OMNI_IMG:img/fig1.png|alt=请记住本站域名:abc.com]]\n正文开始。"
        val rule = ReplaceRuleRecord(
            id = "r-ad",
            name = "去域名",
            pattern = "请记住本站域名[:：]?\\S*",
            replacement = "",
            isRegex = true,
            enabled = true,
            applyToContent = true,
            applyToTitle = false,
        )
        val ctx = ReplaceRuleContext(bookTitle = "龙族", bookId = "txt-f027", target = ReplaceRuleTarget.CONTENT)
        engine.setReplaceRuleTransform(
            revision = 1L,
            contentTransform = { s -> ReplaceRuleEngine.applyToText(s, listOf(rule), ctx, 1L).text },
        )
        engine.openWithRawText(book, rawText)

        val purified = engine.state.value.currentChapterText
        assertFalse(purified.contains("\n请记住本站域名:abc.com\n"))
        assertTrue(purified.contains("[[OMNI_IMG:img/fig1.png|alt=请记住本站域名:abc.com]]"))
        assertTrue(purified.contains("正文开始。"))

        // Turning off per-book toggle restores original raw text cleanly
        engine.setReplaceRuleTransform(revision = 2L, contentTransform = null)
        engine.reloadCurrentChapterForReplaceRules()
        assertTrue(engine.state.value.currentChapterText.contains("\n请记住本站域名:abc.com\n"))
    }

    @Test
    fun ttsPlaybackEngine_stripsImageAnchors_andAppliesReplaceRules() = runBlocking {
        val spokenTexts = mutableListOf<String>()
        val driver = object : TtsSpeechDriver {
            private var cb: TtsSpeechCallbacks? = null
            override fun setCallbacks(callbacks: TtsSpeechCallbacks) { cb = callbacks }
            override suspend fun init(): Result<Unit> = Result.success(Unit)
            override suspend fun speak(text: String, requestId: String, speed: Double, pitch: Double): Result<Unit> {
                spokenTexts.add(text)
                cb?.onStart(requestId)
                return Result.success(Unit)
            }
            override suspend fun stop() = Unit
            override suspend fun shutdown() = Unit
            override fun shutdownImmediate() = Unit
        }
        val tts = TtsPlaybackEngine(driver = driver, scope = this)
        val adRule = ReplaceRuleRecord(
            id = "tts-ad",
            name = "去广告",
            pattern = "\\[广告\\]",
            replacement = "",
            isRegex = true,
            enabled = true,
            applyToContent = true,
        )
        tts.setTextPreprocessor { _, title, raw ->
            ReplaceRuleEngine.applyToText(raw, listOf(adRule), ReplaceRuleContext(bookTitle = title), 1L).text
        }
        tts.startChapter(
            bookId = "b1",
            bookTitle = "测试书",
            bookAuthor = "作者",
            chapterIndex = 0,
            chapterTitle = "第一章",
            chapterText = "[广告]第一句。[[OMNI_IMG:fig1.png|alt=插图]]",
            startCharOffset = 0,
        )
        assertTrue(spokenTexts.isNotEmpty())
        assertFalse(spokenTexts.first().contains("[广告]"))
        assertFalse(spokenTexts.first().contains("OMNI_IMG"))
        assertTrue(spokenTexts.first().contains("第一句"))
        tts.stop()
    }
}
