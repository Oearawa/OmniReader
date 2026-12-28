package com.omnireader.engine.reader.pdf

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import com.omnireader.engine.reader.PdfEngine
import com.omnireader.engine.reader.ReaderEngineRouter
import com.omnireader.engine.reader.TxtEngine
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PdfReaderEngineTest {

    private class FakePdfPlatformAdapter(
        private val totalPages: Int = 10,
        private val searchIndex: Map<String, List<PdfSearchMatch>> = emptyMap(),
    ) : PdfPlatformAdapter {
        var lastPageIndex: Int = -1
        var lastScrollY: Double = -1.0
        var lastLayout: PdfPageLayoutMode = PdfPageLayoutMode.SINGLE
        var lastZoom: Double = 1.0
        var closed: Boolean = false

        override suspend fun openDocument(localPath: String, initialPageIndex: Int): PdfDocumentMeta =
            PdfDocumentMeta(totalPages = totalPages, title = "Sample PDF")

        override fun goToPage(pageIndex: Int, scrollYRatio: Double) {
            lastPageIndex = pageIndex
            lastScrollY = scrollYRatio
        }

        override fun setPageLayout(layoutMode: PdfPageLayoutMode) {
            lastLayout = layoutMode
        }

        override fun setZoom(zoomScale: Double) {
            lastZoom = zoomScale
        }

        override suspend fun searchText(query: String): List<PdfSearchMatch> =
            searchIndex[query].orEmpty()

        override fun clearSearch() = Unit

        override fun closeDocument() {
            closed = true
        }
    }

    private fun samplePdfBook(localPath: String = "/tmp/sample.pdf"): Book = Book(
        bookId = "local:01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950",
        format = BookFormat.PDF,
        title = "深入理解计算机系统",
        author = "Randal E. Bryant",
        sourceType = BookOriginType.LOCAL,
        localPath = localPath,
        fileSize = 131072L,
        partialHash = "01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950",
        totalChapters = 10,
        addedAt = 1730000000000L,
        lastReadAt = 1730000300000L,
        progressRatio = 0.0,
    )

    @Test
    fun router_isolatesTxtAndPdfEngines() {
        val router = ReaderEngineRouter()
        assertTrue(router.engineFor(BookFormat.TXT) is TxtEngine)
        assertTrue(router.engineFor(BookFormat.PDF) is PdfEngine)
    }

    @Test
    fun pdfEngine_clampsPageIndexScrollYAndZoomBounds() = runBlocking {
        val adapter = FakePdfPlatformAdapter(totalPages = 10)
        val engine = PdfReaderEngine(adapter)

        engine.open(
            samplePdfBook(),
            Locator(format = BookFormat.PDF, progressRatio = 0.0, pageIndex = 999, scrollYRatio = 2.5),
        )
        assertEquals(9, engine.state.value.currentPageIndex)
        assertEquals(1.0, engine.state.value.scrollYRatio, 1e-6)
        assertEquals(9, adapter.lastPageIndex)
        assertEquals(1.0, adapter.lastScrollY, 1e-6)

        engine.goTo(Locator(format = BookFormat.PDF, progressRatio = 0.0, pageIndex = -5, scrollYRatio = Double.NaN))
        assertEquals(0, engine.state.value.currentPageIndex)
        assertEquals(0.0, engine.state.value.scrollYRatio, 1e-6)

        engine.setZoom(10.0)
        assertEquals(PdfReaderEngine.MAX_ZOOM, engine.state.value.zoomScale, 1e-6)
        engine.setZoom(0.1)
        assertEquals(PdfReaderEngine.MIN_ZOOM, engine.state.value.zoomScale, 1e-6)
        engine.resetZoom()
        assertEquals(1.0, engine.state.value.zoomScale, 1e-6)
    }

    @Test
    fun pdfEngine_singleAndDoublePageStepping_andSearchNavigation() = runBlocking {
        val matches = listOf(
            PdfSearchMatch(pageIndex = 2, matchIndex = 0, snippet = "cache"),
            PdfSearchMatch(pageIndex = 6, matchIndex = 1, snippet = "cache"),
            PdfSearchMatch(pageIndex = 8, matchIndex = 2, snippet = "cache"),
        )
        val adapter = FakePdfPlatformAdapter(totalPages = 10, searchIndex = mapOf("cache" to matches))
        val engine = PdfReaderEngine(adapter)

        engine.open(samplePdfBook(), null)
        assertEquals(0, engine.state.value.currentPageIndex)
        assertFalse(engine.previousPage())

        // Single-page stepping (step = 1)
        assertTrue(engine.nextPage())
        assertEquals(1, engine.state.value.currentPageIndex)

        // Switch to double-page layout (step = 2) preserving current position
        engine.setLayoutMode(PdfPageLayoutMode.DOUBLE)
        assertEquals(PdfPageLayoutMode.DOUBLE, adapter.lastLayout)
        assertEquals(1, engine.state.value.currentPageIndex)

        assertTrue(engine.nextPage())
        assertEquals(3, engine.state.value.currentPageIndex)
        assertTrue(engine.previousPage())
        assertEquals(1, engine.state.value.currentPageIndex)

        // Search and cycle matches
        val found = engine.search("cache")
        assertEquals(3, found.size)
        assertEquals(2, engine.state.value.currentPageIndex)
        assertTrue(engine.nextSearchMatch())
        assertEquals(6, engine.state.value.currentPageIndex)
        assertTrue(engine.previousSearchMatch())
        assertEquals(2, engine.state.value.currentPageIndex)

        engine.clearSearch()
        assertTrue(engine.state.value.searchMatches.isEmpty())
    }

    @Test
    fun reachingLastPageReportsExact100PercentProgress() = runBlocking {
        val adapter = FakePdfPlatformAdapter(totalPages = 10)
        val engine = PdfReaderEngine(adapter)
        engine.open(samplePdfBook(), null)
        assertEquals(0.0, engine.currentLocator.value?.progressRatio ?: -1.0, 1e-6)

        engine.goTo(Locator(format = BookFormat.PDF, progressRatio = 1.0, pageIndex = 9, scrollYRatio = 0.0))
        assertEquals(9, engine.state.value.currentPageIndex)
        assertEquals(1.0, engine.currentLocator.value?.progressRatio ?: -1.0, 1e-6)
    }
}
