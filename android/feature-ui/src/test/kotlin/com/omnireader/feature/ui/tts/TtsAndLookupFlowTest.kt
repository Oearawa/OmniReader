package com.omnireader.feature.ui.tts

import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.feature.ui.reader.BookNotesExportItem
import com.omnireader.feature.ui.reader.LookupDefinition
import com.omnireader.feature.ui.reader.LookupHttpTransport
import com.omnireader.feature.ui.reader.LookupResult
import com.omnireader.feature.ui.reader.ReaderLookupService
import com.omnireader.feature.ui.reader.formatAllBooksAnnotationsMarkdown
import com.omnireader.feature.ui.reader.normalizeLookupQuery
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TtsAndLookupFlowTest {

    @Test
    fun sleepTimerController_countdownAndEndOfChapter_pausesAtExactBoundary() {
        var fakeNow = 100_000L
        var expiredMsg = ""
        val controller = TtsSleepTimerController(
            scope = null,
            nowMsProvider = { fakeNow },
            onTimerExpired = { expiredMsg = it },
        )

        controller.setMode(TtsSleepTimerMode.MINUTES_15, chapterIndex = 2)
        assertEquals(900, controller.state.value.remainingSec)
        assertEquals("15:00", formatSleepTimerShortLabel(controller.state.value))

        fakeNow += 60_000L
        assertFalse(controller.onTick(chapterIndex = 2, chapterJustCompleted = false))
        assertEquals(840, controller.state.value.remainingSec)
        assertEquals("14:00", formatSleepTimerShortLabel(controller.state.value))

        fakeNow = 100_000L + 15 * 60_000L
        assertTrue(controller.onTick(chapterIndex = 2, chapterJustCompleted = false))
        assertEquals(TtsSleepTimerMode.OFF, controller.state.value.mode)
        assertTrue(expiredMsg.contains("定时关闭"))

        expiredMsg = ""
        controller.setMode(TtsSleepTimerMode.END_OF_CHAPTER, chapterIndex = 3)
        assertEquals("本章末停", formatSleepTimerShortLabel(controller.state.value))
        assertFalse(controller.onTick(chapterIndex = 3, chapterJustCompleted = false))
        assertTrue(controller.onChapterCompleted(3))
        assertEquals(TtsSleepTimerMode.OFF, controller.state.value.mode)
        assertTrue(expiredMsg.contains("定时关闭"))
    }

    @Test
    fun locateSentenceOnPages_handlesInsidePageAndCrossPageClamping() {
        val pages = listOf(
            PageCharRange(0, 0, 100),
            PageCharRange(1, 100, 200),
            PageCharRange(2, 200, 300),
        )
        val exact = locateSentenceOnPages(pages, 120, 165)
        assertEquals(1, exact.pageIndex)
        assertEquals(120, exact.highlightStart)
        assertEquals(165, exact.highlightEnd)

        val cross = locateSentenceOnPages(pages, 85, 130)
        assertEquals(0, cross.pageIndex)
        assertEquals(85, cross.highlightStart)
        assertEquals(100, cross.highlightEnd)
    }

    @Test
    fun mediaCommandDispatcher_routesPlayPauseHeadphoneNextPreviousStop() {
        val events = mutableListOf<String>()
        val dispatcher = TtsMediaCommandDispatcher(
            onPlay = { events += "play" },
            onPause = { events += "pause" },
            onStop = { events += "stop" },
            onNext = { events += "next" },
            onPrevious = { events += "prev" },
        )
        dispatcher.dispatch(TtsMediaCommand.PLAY)
        dispatcher.dispatch(TtsMediaCommand.PAUSE)
        dispatcher.dispatch(TtsMediaCommand.HEADPHONE_DISCONNECTED)
        dispatcher.dispatch(TtsMediaCommand.NEXT)
        dispatcher.dispatch(TtsMediaCommand.PREVIOUS)
        dispatcher.dispatch(TtsMediaCommand.STOP)
        assertEquals(listOf("play", "pause", "pause", "next", "prev", "stop"), events)
    }

    @Test
    fun readerLookupService_normalizesQueriesAndSupportsOfflineAndMockOnline() = runBlocking {
        assertEquals("Algorithm", normalizeLookupQuery("  “Algorithm”！\n "))
        assertEquals("画蛇添足", normalizeLookupQuery("【画蛇添足】。"))
        assertEquals(64, normalizeLookupQuery("a".repeat(80)).length)

        val offlineSvc = ReaderLookupService()
        val offRes = offlineSvc.lookup("  \"resilient\"! ")
        assertEquals("offline", offRes.source)
        assertEquals("resilient", offRes.normalizedQuery)
        assertTrue(offRes.summary.contains("有弹性"))

        val mockOnline = LookupHttpTransport { q ->
            LookupResult(
                rawQuery = q,
                normalizedQuery = q,
                source = "online",
                summary = "n. Mock在线释义",
                definitions = listOf(LookupDefinition("n.", "Mock在线释义")),
                externalUrl = "https://mock.dict/$q",
            )
        }
        val onlineSvc = ReaderLookupService(mockOnline)
        val onRes = onlineSvc.lookup("quantum", preferOnline = true)
        assertEquals("online", onRes.source)
        assertTrue(onRes.summary.contains("Mock在线释义"))
    }

    @Test
    fun formatAllBooksAnnotationsMarkdown_groupsActiveNotesAndSkipsEmptyBooks() {
        val items = listOf(
            BookNotesExportItem(
                bookId = "b1",
                bookTitle = "测试书一",
                bookAuthor = "作者甲",
                bookmarks = listOf(
                    BookBookmarkRecord("bm1", "b1", "fp1", 1, "第二章", 20, null, "书签摘录", 1L, 1L, false),
                    BookBookmarkRecord("bm2", "b1", "fp1", 0, "第一章", 0, null, "已删书签", 1L, 2L, true),
                ),
                highlights = listOf(
                    HighlightNoteRecord("hl1", "b1", "fp1", 0, "第一章", 10, 18, null, "高亮原文", "我的想法", AnnotationColor.BLUE.wireValue, 1L, 1L, false),
                ),
            ),
            BookNotesExportItem(
                bookId = "b2",
                bookTitle = "空书",
                bookAuthor = "作者乙",
                bookmarks = emptyList(),
                highlights = emptyList(),
            ),
        )
        val md = formatAllBooksAnnotationsMarkdown(items, "2026-11-28")
        assertTrue(md.contains("# OmniReader 全部笔记归档"))
        assertTrue(md.contains("书籍总数：1"))
        assertTrue(md.contains("书签总数：1"))
        assertTrue(md.contains("划线批注总数：1"))
        assertTrue(md.contains("## 《测试书一》 · 作者甲"))
        assertTrue(md.contains("高亮原文"))
        assertTrue(md.contains("我的想法"))
        assertFalse(md.contains("已删书签"))
        assertFalse(md.contains("空书"))
    }
}
