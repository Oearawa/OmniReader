package com.omnireader.engine.reader.txt

import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.InMemoryPersistenceStore
import com.omnireader.core.model.Locator
import com.omnireader.core.model.PageSlotIndex
import com.omnireader.core.model.ThreeSlotBufferPool
import com.omnireader.engine.reader.epub.EpubCfi
import com.omnireader.engine.reader.epub.EpubPackage
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.EpubSpineItem
import com.omnireader.engine.reader.epub.EpubTocItem
import com.omnireader.engine.reader.pdf.PdfDocumentMeta
import com.omnireader.engine.reader.pdf.PdfPageLayoutMode
import com.omnireader.engine.reader.pdf.PdfPlatformAdapter
import com.omnireader.engine.reader.pdf.PdfReaderEngine
import com.omnireader.engine.reader.pdf.PdfSearchMatch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class FixedWidthTextMeasurer(
    private val charWidthPx: Float = 20f,
    override val lineHeightPx: Float = 28f,
) : TextMeasurer {
    override fun measureCharWidth(ch: Char): Float = charWidthPx
    override fun measureTextWidth(text: String): Float = text.length * charWidthPx
}

private class StubPdfAdapter(private val pageCount: Int) : PdfPlatformAdapter {
    var lastOpenedPage: Int = -1
    override suspend fun openDocument(localPath: String, initialPageIndex: Int): PdfDocumentMeta {
        lastOpenedPage = initialPageIndex
        return PdfDocumentMeta(totalPages = pageCount, title = "Stub PDF")
    }
    override fun goToPage(pageIndex: Int, scrollYRatio: Double) = Unit
    override fun setPageLayout(layoutMode: PdfPageLayoutMode) = Unit
    override fun setZoom(zoomScale: Double) = Unit
    override suspend fun searchText(query: String): List<PdfSearchMatch> = emptyList()
    override fun clearSearch() = Unit
    override fun closeDocument() = Unit
}

class TxtSlotsAndPersistenceRestoreTest {

    @Test
    fun txtThreePageSlots_prepareCrossChapterNeighborsAndCommitAtomically() = runBlocking {
        val raw = buildString {
            appendLine("第一章 风起")
            repeat(18) { appendLine("这是第一章第${it + 1}段测试正文内容，用于生成多页分页以便验证三页槽位缓存。") }
            appendLine()
            appendLine("第二章 云涌")
            repeat(18) { appendLine("这是第二章第${it + 1}段测试正文内容，用于验证跨章节无缝预备与原子切页。") }
        }
        val book = Book(
            bookId = "local:txt-slots",
            format = BookFormat.TXT,
            title = "槽位测试",
            author = "测试",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 2,
            addedAt = 1L,
            lastReadAt = 1L,
            progressRatio = 0.0,
        )
        val engine = TxtReaderEngine()
        // Calling updateLayout before open() must record viewport without emitting a bogus 1/1 empty frameSlot
        engine.updateLayout(
            viewportWidthPx = 420f,
            viewportHeightPx = 420f,
            measurer = FixedWidthTextMeasurer(),
            typography = TypographyConfig(fontSizeSp = 18f, columnCount = 1),
        )
        assertNull(engine.state.value.frameSlots.current)

        engine.openWithRawText(book, raw)
        engine.updateLayout(
            viewportWidthPx = 420f,
            viewportHeightPx = 420f,
            measurer = FixedWidthTextMeasurer(),
            typography = TypographyConfig(fontSizeSp = 18f, columnCount = 1),
        )

        // At very first page: prev is null, current & next exist
        val initialSlots = engine.state.value.frameSlots
        assertNull(initialSlots.prev)
        assertNotNull(initialSlots.current)
        assertNotNull(initialSlots.next)
        assertEquals(0, initialSlots.current!!.chapterIndex)

        // Advance to last page of chapter 0: next slot must already hold chapter 1 page 0!
        while (engine.state.value.currentPageIndex + 1 < engine.state.value.pages.size) {
            assertTrue(engine.nextPage())
        }
        val ch0EndSlots = engine.state.value.frameSlots
        assertNotNull(ch0EndSlots.prev)
        assertNotNull(ch0EndSlots.next)
        assertEquals(1, ch0EndSlots.next!!.chapterIndex)
        assertEquals(0, ch0EndSlots.next!!.startPageIndex)

        // Atomic cross-chapter commit reuses chapter 1 page 0; prev slot now points to chapter 0 last spread
        assertTrue(engine.nextPage())
        assertEquals(1, engine.state.value.currentChapterIndex)
        assertEquals(0, engine.state.value.currentPageIndex)
        val ch1StartSlots = engine.state.value.frameSlots
        assertNotNull(ch1StartSlots.prev)
        assertEquals(0, ch1StartSlots.prev!!.chapterIndex)

        // Stepping back crosses back to chapter 0 last spread atomically
        assertTrue(engine.previousPage())
        assertEquals(0, engine.state.value.currentChapterIndex)
        assertEquals(engine.state.value.pages.lastIndex, engine.state.value.currentPageIndex)

        // Updating typography invalidates slotKey signatures and preserves chapter
        val keyBefore = engine.state.value.frameSlots.current!!.slotKey
        engine.updateTypography(TypographyConfig(fontSizeSp = 22f, columnCount = 1))
        val keyAfter = engine.state.value.frameSlots.current!!.slotKey
        assertTrue("Typography change must update slotKey", keyBefore != keyAfter)
        val justifiedLines = engine.state.value.pages.flatMap { it.lines }.filter { !it.isParagraphLastLine && it.text.length > 1 }
        assertTrue("Expected justified lines with finite extraLetterSpacingPx", justifiedLines.all { it.extraLetterSpacingPx.isFinite() && it.extraLetterSpacingPx >= 0f })
    }

    @Test
    fun allFormats_persistProgressAndLandOnRestoredPositionOnColdStart() = runBlocking {
        val store = InMemoryPersistenceStore()
        val session1 = AppStatePersistenceCoordinator(store)

        // 1. TXT save -> cold restart -> first frame lands directly on chapter 1 & restored offset
        val raw = buildString {
            appendLine("第一章 起点")
            repeat(12) { appendLine("起点段落 ${it + 1} 内容测试。") }
            appendLine()
            appendLine("第二章 归途")
            repeat(15) { appendLine("归途关键锚点段落 ${it + 1}：长风破浪会有时，直挂云帆济沧海。") }
        }
        val txtBook = Book(
            bookId = "local:persist-txt",
            format = BookFormat.TXT,
            title = "持久化TXT",
            author = "作者",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 2,
            addedAt = 100L,
            lastReadAt = 100L,
            progressRatio = 0.0,
        )
        session1.upsertBook(txtBook, isManagedCopy = true)

        val txtEngine1 = TxtReaderEngine()
        txtEngine1.openWithRawText(txtBook, raw)
        txtEngine1.updateLayout(420f, 360f, FixedWidthTextMeasurer(), TypographyConfig(columnCount = 1))
        txtEngine1.goToChapter(1)
        txtEngine1.nextPage()
        val savedTxtLoc = txtEngine1.currentLocator.value!!
        assertEquals(1, savedTxtLoc.chapterIndex)
        assertTrue((savedTxtLoc.charOffset ?: 0) > 0)
        session1.saveReadingProgress(txtBook.bookId, savedTxtLoc, deviceId = "android-1", pendingSync = true)

        // Cold restart TXT engine
        val session2 = AppStatePersistenceCoordinator(store)
        val restoredTxtLoc = session2.loadReadingProgress(txtBook.bookId)
        assertNotNull(restoredTxtLoc)
        val txtEngine2 = TxtReaderEngine()
        txtEngine2.openWithRawText(txtBook, raw, initialLocator = restoredTxtLoc)
        txtEngine2.updateLayout(420f, 360f, FixedWidthTextMeasurer(), TypographyConfig(columnCount = 1))
        assertEquals(1, txtEngine2.state.value.currentChapterIndex)
        assertEquals(savedTxtLoc.charOffset, txtEngine2.currentLocator.value?.charOffset)

        // 2. EPUB save -> cold restart -> opens directly on saved spineIndex & CFI
        val epubPkg = EpubPackage(
            opfPath = "OEBPS/content.opf",
            title = "持久化EPUB",
            author = "作者",
            coverHref = null,
            manifest = emptyMap(),
            spine = listOf(
                EpubSpineItem(0, "c1", "OEBPS/ch1.xhtml", "application/xhtml+xml"),
                EpubSpineItem(1, "c2", "OEBPS/ch2.xhtml", "application/xhtml+xml"),
                EpubSpineItem(2, "c3", "OEBPS/ch3.xhtml", "application/xhtml+xml"),
            ),
            toc = listOf(
                EpubTocItem("一", "OEBPS/ch1.xhtml", 0),
                EpubTocItem("二", "OEBPS/ch2.xhtml", 1),
                EpubTocItem("三", "OEBPS/ch3.xhtml", 2),
            ),
        )
        val epubBook = Book(
            bookId = "local:persist-epub",
            format = BookFormat.EPUB,
            title = epubPkg.title,
            author = epubPkg.author,
            sourceType = BookOriginType.LOCAL,
            totalChapters = 3,
            addedAt = 100L,
            lastReadAt = 100L,
            progressRatio = 0.0,
        )
        session1.upsertBook(epubBook, isManagedCopy = true)
        val savedEpubCfi = EpubCfi.build(2, listOf(4, 8), 16, "c3")
        session1.saveReadingProgress(
            epubBook.bookId,
            Locator(format = BookFormat.EPUB, progressRatio = 0.78, chapterIndex = 2, chapterTitle = "三", epubCfi = savedEpubCfi),
            pendingSync = true,
        )
        val restoredEpubLoc = session2.loadReadingProgress(epubBook.bookId)
        val epubEngine2 = EpubReaderEngine()
        epubEngine2.openWithPackage(epubBook, epubPkg, initialLocator = restoredEpubLoc)
        assertEquals(2, epubEngine2.state.value.currentSpineIndex)
        assertEquals(savedEpubCfi, epubEngine2.state.value.currentCfi)

        // 3. PDF save -> cold restart -> opens directly on saved pageIndex & scrollYRatio
        val pdfBook = Book(
            bookId = "local:persist-pdf",
            format = BookFormat.PDF,
            title = "持久化PDF",
            author = "作者",
            sourceType = BookOriginType.LOCAL,
            localPath = "/tmp/fake.pdf",
            totalChapters = 20,
            addedAt = 100L,
            lastReadAt = 100L,
            progressRatio = 0.0,
        )
        session1.upsertBook(pdfBook, isManagedCopy = true)
        session1.saveReadingProgress(
            pdfBook.bookId,
            Locator(format = BookFormat.PDF, progressRatio = 0.55, pageIndex = 11, scrollYRatio = 0.42),
            pendingSync = true,
        )
        val restoredPdfLoc = session2.loadReadingProgress(pdfBook.bookId)
        val pdfAdapter = StubPdfAdapter(pageCount = 20)
        val pdfEngine2 = PdfReaderEngine(pdfAdapter)
        pdfEngine2.open(pdfBook, initialLocator = restoredPdfLoc)
        assertEquals(11, pdfEngine2.state.value.currentPageIndex)
        assertEquals(11, pdfAdapter.lastOpenedPage)
        assertEquals(0.42, pdfEngine2.state.value.scrollYRatio, 0.001)
        assertFalse(session2.hydrateColdStart().pendingSyncBookIds.isEmpty())
    }

    @Test
    fun rapidTurnStress_20ClicksThroughBoundaryAndReverse_keepsDistinctBuffersAndNeverLocks() = runBlocking {
        class Box(val id: Int)
        var nextBoxId = 1
        val pool = ThreeSlotBufferPool<Box>(
            createBuffer = { _, _ -> Box(nextBoxId++) },
            destroyBuffer = { },
            renderToBuffer = { _, _, _, _ -> },
        )

        val raw = buildString {
            appendLine("第一章 极速")
            repeat(22) { appendLine("第${it + 1}段：连续极速翻页测试文本内容，跨章与末页反向恢复验证。") }
            appendLine()
            appendLine("第二章 终章")
            repeat(22) { appendLine("第二章第${it + 1}段：保证到达最后一页时不卡死、可瞬间反向退回倒数第二页。") }
        }
        val book = Book(
            bookId = "local:rapid-stress",
            format = BookFormat.TXT,
            title = "极速压力",
            author = "测试",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 2,
            addedAt = 1L,
            lastReadAt = 1L,
            progressRatio = 0.0,
        )
        val engine = TxtReaderEngine()
        engine.openWithRawText(book, raw)
        engine.updateLayout(420f, 380f, FixedWidthTextMeasurer(), TypographyConfig(fontSizeSp = 18f, columnCount = 1))
        // Ensure neighbor chapter is cached for synchronous step
        engine.goToChapter(1)
        engine.goToChapter(0)

        fun assertDistinctSlots(snap: PageTurnFrameSnapshot) {
            pool.ensureSlots(snap.prev?.slotKey, snap.current?.slotKey, snap.next?.slotKey, 420, 380)
            val prevBuf = if (snap.prev != null) pool.getSlotBuffer(PageSlotIndex.PREV) else null
            val curBuf = if (snap.current != null) pool.getSlotBuffer(PageSlotIndex.CURRENT) else null
            val nextBuf = if (snap.next != null) pool.getSlotBuffer(PageSlotIndex.NEXT) else null
            if (prevBuf != null && curBuf != null) assertTrue(prevBuf !== curBuf)
            if (curBuf != null && nextBuf != null) assertTrue(curBuf !== nextBuf)
            if (prevBuf != null && nextBuf != null) assertTrue(prevBuf !== nextBuf)
        }

        var prevRank = engine.state.value.currentChapterIndex * 1000 + engine.state.value.currentPageIndex
        var hitEnd = false
        for (i in 0 until 20) {
            val res = engine.stepPageSync(true)
            val curRank = engine.state.value.currentChapterIndex * 1000 + engine.state.value.currentPageIndex
            assertDistinctSlots(res.frameSlots)
            if (res.status == SyncStepStatus.STEPPED) {
                assertFalse("Should not step forward after boundary hit", hitEnd)
                if (engine.state.value.currentChapterIndex == prevRank / 1000) {
                    assertEquals("Single-spread monotonic advance expected", prevRank + 1, curRank)
                } else {
                    assertEquals(1, engine.state.value.currentChapterIndex)
                    assertEquals(0, engine.state.value.currentPageIndex)
                }
                prevRank = curRank
            } else {
                assertEquals(SyncStepStatus.AT_BOUNDARY, res.status)
                hitEnd = true
                assertNull(res.frameSlots.next)
                assertNotNull(res.frameSlots.prev)
                assertEquals(prevRank, curRank)
            }
        }
        assertTrue("Expected 20 clicks to reach book end", hitEnd)

        // Immediately reverse 10 rapid steps from book's final page: must NEVER lock on last page
        for (i in 0 until 10) {
            val beforeChapter = engine.state.value.currentChapterIndex
            val beforePage = engine.state.value.currentPageIndex
            val res = engine.stepPageSync(false)
            assertEquals("Reverse turn #$i must succeed immediately from last page", SyncStepStatus.STEPPED, res.status)
            assertDistinctSlots(res.frameSlots)
            val afterChapter = engine.state.value.currentChapterIndex
            val afterPage = engine.state.value.currentPageIndex
            assertTrue(afterChapter < beforeChapter || (afterChapter == beforeChapter && afterPage == beforePage - 1))
        }
    }
}
