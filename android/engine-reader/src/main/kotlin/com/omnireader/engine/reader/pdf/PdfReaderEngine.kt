package com.omnireader.engine.reader.pdf

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.Locator
import com.omnireader.engine.reader.ReaderEngine
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

enum class PdfPageLayoutMode(val pageStep: Int) {
    SINGLE(1),
    DOUBLE(2),
}

data class PdfSearchMatch(
    val pageIndex: Int,
    val matchIndex: Int,
    val snippet: String = "",
)

data class PdfDocumentMeta(
    val totalPages: Int,
    val title: String? = null,
)

/**
 * Platform-agnostic bridge between [PdfReaderEngine] and native PDF viewers
 * (`androidx.pdf` on Android, `@kit.PDFKit` on HarmonyOS, or fakes in JVM tests).
 */
interface PdfPlatformAdapter {
    suspend fun openDocument(localPath: String, initialPageIndex: Int): PdfDocumentMeta
    fun goToPage(pageIndex: Int, scrollYRatio: Double)
    fun setPageLayout(layoutMode: PdfPageLayoutMode)
    fun setZoom(zoomScale: Double)
    suspend fun searchText(query: String): List<PdfSearchMatch>
    fun clearSearch()
    fun closeDocument()
}

class NoOpPdfPlatformAdapter(
    private val defaultPages: Int = 1,
) : PdfPlatformAdapter {
    override suspend fun openDocument(localPath: String, initialPageIndex: Int): PdfDocumentMeta =
        PdfDocumentMeta(totalPages = defaultPages.coerceAtLeast(1))

    override fun goToPage(pageIndex: Int, scrollYRatio: Double) = Unit
    override fun setPageLayout(layoutMode: PdfPageLayoutMode) = Unit
    override fun setZoom(zoomScale: Double) = Unit
    override suspend fun searchText(query: String): List<PdfSearchMatch> = emptyList()
    override fun clearSearch() = Unit
    override fun closeDocument() = Unit
}

data class PdfReaderState(
    val book: Book? = null,
    val totalPages: Int = 1,
    val currentPageIndex: Int = 0,
    val scrollYRatio: Double = 0.0,
    val layoutMode: PdfPageLayoutMode = PdfPageLayoutMode.SINGLE,
    val zoomScale: Double = 1.0,
    val searchQuery: String = "",
    val searchMatches: List<PdfSearchMatch> = emptyList(),
    val currentSearchMatchIndex: Int = -1,
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
) {
    val displayPageNumber: Int get() = currentPageIndex + 1
}

/**
 * Unified PDF [ReaderEngine] implementation managing 0-based `pageIndex`,
 * `scrollYRatio` in `[0.0, 1.0]`, single/double layout mode, zoom bounds,
 * search match navigation, and WebDAV-compatible `Locator` emission.
 */
class PdfReaderEngine(
    private var adapter: PdfPlatformAdapter = NoOpPdfPlatformAdapter(),
) : ReaderEngine {
    override val engineName: String = "PdfEngine (androidx.pdf)"
    override val supportedFormats: Set<BookFormat> = setOf(BookFormat.PDF)

    private val _currentLocator = MutableStateFlow<Locator?>(null)
    override val currentLocator: StateFlow<Locator?> = _currentLocator.asStateFlow()

    private val _state = MutableStateFlow(PdfReaderState())
    val state: StateFlow<PdfReaderState> = _state.asStateFlow()
    private var searchSeq: Long = 0L

    fun attachAdapter(newAdapter: PdfPlatformAdapter) {
        if (this.adapter !== newAdapter) {
            runCatching { this.adapter.closeDocument() }
        }
        this.adapter = newAdapter
        val s = _state.value
        newAdapter.setPageLayout(s.layoutMode)
        newAdapter.setZoom(s.zoomScale)
        if (s.book != null) {
            newAdapter.goToPage(s.currentPageIndex, s.scrollYRatio)
        }
    }

    override suspend fun open(book: Book, initialLocator: Locator?) {
        require(book.format in supportedFormats) {
            "$engineName does not support format ${book.format}"
        }
        close()
        _state.value = _state.value.copy(book = book, isLoading = true, errorMessage = null)

        val targetLocator = initialLocator ?: book.currentLocator
        val requestedPage = (targetLocator?.pageIndex ?: 0).coerceAtLeast(0)
        val requestedScrollY = clampScrollY(targetLocator?.scrollYRatio ?: 0.0)

        val meta = runCatching {
            val path = book.localPath.orEmpty()
            if (path.isNotBlank()) {
                adapter.openDocument(path, requestedPage)
            } else {
                PdfDocumentMeta(totalPages = book.totalChapters.coerceAtLeast(1), title = book.title)
            }
        }.getOrElse { err ->
            _state.value = _state.value.copy(
                isLoading = false,
                errorMessage = err.message ?: "无法打开 PDF 文档",
            )
            return
        }

        val safeTotal = meta.totalPages.coerceAtLeast(1)
        val safePage = requestedPage.coerceIn(0, safeTotal - 1)

        _state.value = _state.value.copy(
            totalPages = safeTotal,
            currentPageIndex = safePage,
            scrollYRatio = requestedScrollY,
            isLoading = false,
            errorMessage = null,
        )
        adapter.setPageLayout(_state.value.layoutMode)
        adapter.setZoom(_state.value.zoomScale)
        adapter.goToPage(safePage, requestedScrollY)
        emitCurrentLocator()
    }

    override suspend fun goTo(locator: Locator) {
        require(locator.format in supportedFormats) {
            "$engineName cannot navigate to locator format ${locator.format}"
        }
        val s = _state.value
        val safePage = (locator.pageIndex ?: s.currentPageIndex).coerceIn(0, (s.totalPages - 1).coerceAtLeast(0))
        val safeScrollY = clampScrollY(locator.scrollYRatio ?: 0.0)
        _state.value = s.copy(
            currentPageIndex = safePage,
            scrollYRatio = safeScrollY,
        )
        adapter.goToPage(safePage, safeScrollY)
        emitCurrentLocator()
    }

    fun nextPage(): Boolean {
        val s = _state.value
        val maxIndex = (s.totalPages - 1).coerceAtLeast(0)
        if (s.currentPageIndex >= maxIndex) return false
        val target = (s.currentPageIndex + s.layoutMode.pageStep).coerceAtMost(maxIndex)
        _state.value = s.copy(currentPageIndex = target, scrollYRatio = 0.0)
        adapter.goToPage(target, 0.0)
        emitCurrentLocator()
        return true
    }

    fun previousPage(): Boolean {
        val s = _state.value
        if (s.currentPageIndex <= 0) return false
        val target = (s.currentPageIndex - s.layoutMode.pageStep).coerceAtLeast(0)
        _state.value = s.copy(currentPageIndex = target, scrollYRatio = 0.0)
        adapter.goToPage(target, 0.0)
        emitCurrentLocator()
        return true
    }

    fun setLayoutMode(mode: PdfPageLayoutMode) {
        val s = _state.value
        if (s.layoutMode == mode) return
        _state.value = s.copy(layoutMode = mode)
        adapter.setPageLayout(mode)
    }

    fun setZoom(zoomScale: Double) {
        val safeZoom = if (zoomScale.isFinite()) zoomScale else 1.0
        val clamped = safeZoom.coerceIn(MIN_ZOOM, MAX_ZOOM)
        _state.value = _state.value.copy(zoomScale = clamped)
        adapter.setZoom(clamped)
    }

    fun zoomIn(step: Double = ZOOM_STEP) = setZoom(_state.value.zoomScale + step)
    fun zoomOut(step: Double = ZOOM_STEP) = setZoom(_state.value.zoomScale - step)
    fun resetZoom() = setZoom(1.0)

    suspend fun search(query: String): List<PdfSearchMatch> {
        val seq = ++searchSeq
        val trimmed = query.trim()
        if (trimmed.isEmpty()) {
            clearSearch()
            return emptyList()
        }
        val matches = runCatching { adapter.searchText(trimmed) }.getOrDefault(emptyList())
        if (seq != searchSeq) return emptyList()
        val firstIndex = if (matches.isNotEmpty()) 0 else -1
        _state.value = _state.value.copy(
            searchQuery = trimmed,
            searchMatches = matches,
            currentSearchMatchIndex = firstIndex,
        )
        if (firstIndex == 0) {
            jumpToSearchMatch(0)
        }
        return matches
    }

    fun nextSearchMatch(): Boolean {
        val s = _state.value
        if (s.searchMatches.isEmpty()) return false
        val next = (s.currentSearchMatchIndex + 1) % s.searchMatches.size
        jumpToSearchMatch(next)
        return true
    }

    fun previousSearchMatch(): Boolean {
        val s = _state.value
        if (s.searchMatches.isEmpty()) return false
        val prev = if (s.currentSearchMatchIndex <= 0) s.searchMatches.lastIndex else s.currentSearchMatchIndex - 1
        jumpToSearchMatch(prev)
        return true
    }

    fun clearSearch() {
        adapter.clearSearch()
        _state.value = _state.value.copy(
            searchQuery = "",
            searchMatches = emptyList(),
            currentSearchMatchIndex = -1,
        )
    }

    fun onPlatformPositionChanged(pageIndex: Int, scrollYRatio: Double, totalPages: Int = _state.value.totalPages) {
        val safeTotal = totalPages.coerceAtLeast(1)
        val safePage = pageIndex.coerceIn(0, safeTotal - 1)
        val safeScroll = clampScrollY(scrollYRatio)
        _state.value = _state.value.copy(
            totalPages = safeTotal,
            currentPageIndex = safePage,
            scrollYRatio = safeScroll,
        )
        emitCurrentLocator()
    }

    override suspend fun close() {
        adapter.closeDocument()
        _currentLocator.value = null
        _state.value = PdfReaderState(layoutMode = _state.value.layoutMode)
    }

    private fun jumpToSearchMatch(matchIdx: Int) {
        val s = _state.value
        val match = s.searchMatches.getOrNull(matchIdx) ?: return
        val safePage = match.pageIndex.coerceIn(0, (s.totalPages - 1).coerceAtLeast(0))
        _state.value = s.copy(
            currentSearchMatchIndex = matchIdx,
            currentPageIndex = safePage,
            scrollYRatio = 0.0,
        )
        adapter.goToPage(safePage, 0.0)
        emitCurrentLocator()
    }

    private fun emitCurrentLocator() {
        val s = _state.value
        val progress = when {
            s.totalPages <= 1 -> 1.0
            s.currentPageIndex >= s.totalPages - 1 -> 1.0
            else -> ((s.currentPageIndex + s.scrollYRatio) / (s.totalPages - 1).toDouble()).coerceIn(0.0, 1.0)
        }
        _currentLocator.value = Locator(
            format = BookFormat.PDF,
            progressRatio = progress,
            pageIndex = s.currentPageIndex,
            scrollYRatio = s.scrollYRatio,
        )
    }

    companion object {
        const val MIN_ZOOM: Double = 0.5
        const val MAX_ZOOM: Double = 4.0
        const val ZOOM_STEP: Double = 0.25

        fun clampScrollY(ratio: Double): Double =
            if (ratio.isNaN() || ratio.isInfinite()) 0.0 else ratio.coerceIn(0.0, 1.0)
    }
}
