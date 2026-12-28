package com.omnireader.engine.reader.txt

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BookSearchEngineTest {
    private val sampleBook = Book(
        bookId = "local:search_test",
        format = BookFormat.TXT,
        title = "龙族测试",
        author = "江南",
        sourceType = BookOriginType.LOCAL,
        totalChapters = 2,
        addedAt = 100L,
        lastReadAt = 100L,
        progressRatio = 0.0,
    )

    @Test
    fun searchInBook_matchesChineseEnglishCaseInsensitiveAndEmptyQuery() = runBlocking {
        val engine = TxtReaderEngine()
        val rawText = buildString {
            appendLine("第一章 卡塞尔之门")
            appendLine("雨夜里，卡塞尔学院的钟声突然敲响。Before Cassell College opened, CASSELL stood ready.")
            appendLine("第二章 自由一日")
            appendLine("第二天清晨，卡塞尔学院派出的专列停靠在站台。")
        }
        engine.openWithRawText(sampleBook, rawText)

        val cnHits = engine.searchInBook("卡塞尔学院")
        assertTrue(cnHits.size >= 2)
        assertEquals(0, cnHits.first().chapterIndex)
        assertEquals(1, cnHits.last().chapterIndex)
        for (hit in cnHits) {
            val matched = hit.snippet.substring(hit.matchStart, hit.matchStart + hit.matchLength)
            assertEquals("卡塞尔学院", matched)
        }

        val enHits = engine.searchInBook("cassell")
        assertEquals(2, enHits.size)
        for (hit in enHits) {
            val matched = hit.snippet.substring(hit.matchStart, hit.matchStart + hit.matchLength)
            assertTrue(matched.equals("cassell", ignoreCase = true))
        }

        assertTrue(engine.searchInBook("   ").isEmpty())
    }

    @Test
    fun searchChaptersText_respectsLimitAndCancellation() {
        val text = (1..600).joinToString(" ") { "alpha_$it" }
        val chapters = listOf(
            SearchableChapterText(chapterIndex = 0, chapterTitle = "高频章", text = text),
        )
        val capped = searchChaptersText(chapters, "alpha", limit = 500)
        assertEquals(500, capped.size)

        var checks = 0
        val cancelled = searchChaptersText(chapters, "alpha", limit = 500) {
            checks += 1
            checks > 2
        }
        assertTrue(cancelled.size < 5)
    }
}
