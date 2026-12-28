package com.omnireader.engine.reader.txt

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.Locator
import com.omnireader.engine.reader.ReaderEngine
import com.omnireader.engine.reader.epub.EpubCfi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.abs

/**
 * Immutable spread snapshot frozen before drag/animation starts so page-turn
 * rendering performs pure graphical compositing with zero re-pagination flicker.
 */
data class PageSpreadSnapshot(
    val chapterIndex: Int,
    val chapterTitle: String,
    val pages: List<RenderedPage>,
    val spreadNumber: Int,
    val totalSpreads: Int,
    val progressPercent: Int,
    val startPageIndex: Int,
    val bookTitle: String = "",
    val slotKey: String = "${chapterIndex}:${startPageIndex}:${pages.size}",
)

/**
 * Three-page slot cache (`prev`, `current`, `next`) supporting seamless cross-chapter
 * previews and atomic page-turn commit.
 */
data class PageTurnFrameSnapshot(
    val prev: PageSpreadSnapshot? = null,
    val current: PageSpreadSnapshot? = null,
    val next: PageSpreadSnapshot? = null,
) {
    val hasPrev: Boolean get() = prev != null
    val hasNext: Boolean get() = next != null
}

data class TxtReaderState(
    val book: Book? = null,
    val detectedCharsetName: String = "UTF-8",
    val chapters: List<ChapterIndex> = emptyList(),
    val currentChapterIndex: Int = 0,
    val currentChapterTitle: String = "",
    val currentChapterText: String = "",
    val pages: List<RenderedPage> = emptyList(),
    val currentPageIndex: Int = 0,
    val typography: TypographyConfig = TypographyConfig(),
    val frameSlots: PageTurnFrameSnapshot = PageTurnFrameSnapshot(),
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
) {
    val activePages: List<RenderedPage>
        get() {
            if (pages.isEmpty()) return emptyList()
            val first = pages.getOrNull(currentPageIndex) ?: return emptyList()
            if (typography.columnCount == 2) {
                val second = pages.getOrNull(currentPageIndex + 1)
                return if (second != null) listOf(first, second) else listOf(first)
            }
            return listOf(first)
        }

    val totalSpreads: Int
        get() = if (pages.isEmpty()) 1 else {
            if (typography.columnCount == 2) (pages.size + 1) / 2 else pages.size
        }

    val currentSpreadNumber: Int
        get() = if (typography.columnCount == 2) (currentPageIndex / 2) + 1 else currentPageIndex + 1
}

enum class SyncStepStatus {
    STEPPED,
    NEEDS_ASYNC_LOAD,
    AT_BOUNDARY,
}

data class SyncStepResult(
    val status: SyncStepStatus,
    val frameSlots: PageTurnFrameSnapshot,
)

/**
 * Pluggable chapter content loader for structured books (e.g. purified EPUB) so they
 * reuse [TxtReaderEngine] (pagination, kinsoku, dual-column, anchor fallback) directly.
 */
interface ChapterContentSource {
    suspend fun loadChapterContent(chapterIndex: Int): String
}

private data class CachedChapterPages(
    val chapterIndex: Int,
    val chapterText: String,
    val pages: List<RenderedPage>,
)

/**
 * Production TXT ReaderEngine implementation:
 *  - Async charset detection & streaming chapter indexing on Dispatchers.IO
 *  - On-demand chapter decoding with LRU cache + N-1/N+1 prefetch
 *  - Three-page slot cache (`prev`/`current`/`next`) with cross-chapter pre-pagination
 *  - Pure Kotlin pagination with kinsoku, single/dual column spreads, and 1px viewport debounce
 *  - Exact charOffset + anchorText preservation on layout/column changes
 */
class TxtReaderEngine(
    private val rules: TxtChapterRules = TxtChapterRules.DEFAULT,
) : ReaderEngine {
    override val engineName: String = "TxtEngine (Canvas)"
    override val supportedFormats: Set<BookFormat> = setOf(BookFormat.TXT, BookFormat.WEB)

    private val _currentLocator = MutableStateFlow<Locator?>(null)
    override val currentLocator: StateFlow<Locator?> = _currentLocator.asStateFlow()

    private val _state = MutableStateFlow(TxtReaderState())
    val state: StateFlow<TxtReaderState> = _state.asStateFlow()

    private var repository: TxtChapterRepository? = null
    private var inMemoryChapters: List<TextChapterSlice>? = null
    private var chapterContentSource: ChapterContentSource? = null

    @Volatile
    private var viewportWidthPx: Float = 0f
    @Volatile
    private var viewportHeightPx: Float = 0f
    @Volatile
    private var activeMeasurer: TextMeasurer? = null
    private var committedLayoutKey: String = ""

    private fun buildLayoutKey(
        w: Float,
        h: Float,
        typography: TypographyConfig,
        measurer: TextMeasurer,
    ): String = "${w.toInt()}x${h.toInt()}|${typography.signatureKey()}|${System.identityHashCode(measurer)}"

    @Volatile
    private var replaceRulesRevision: Long = 0L
    @Volatile
    private var replaceContentTransform: ((String) -> String)? = null
    @Volatile
    private var replaceTitleTransform: ((String) -> String)? = null

    fun setReplaceRuleTransform(
        revision: Long,
        contentTransform: ((String) -> String)?,
        titleTransform: ((String) -> String)? = null,
    ): Boolean {
        if (revision == replaceRulesRevision &&
            (contentTransform == null) == (replaceContentTransform == null) &&
            (titleTransform == null) == (replaceTitleTransform == null) &&
            revision != 0L
        ) {
            return false
        }
        replaceRulesRevision = revision
        replaceContentTransform = contentTransform
        replaceTitleTransform = titleTransform
        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        return true
    }

    suspend fun reloadCurrentChapterForReplaceRules() {
        val s = _state.value
        if (s.chapters.isEmpty()) return
        val currentPage = s.pages.getOrNull(s.currentPageIndex)
        val charOffset = currentPage?.startCharOffset ?: _currentLocator.value?.charOffset ?: 0
        val anchor = _currentLocator.value?.anchorText
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        loadAndDisplayChapter(
            chapterIndex = s.currentChapterIndex,
            expectedCharOffset = charOffset,
            anchorText = anchor,
        )
    }

    fun formatChapterTitle(rawTitle: String): String {
        val transform = replaceTitleTransform ?: return rawTitle
        return if (rawTitle.isEmpty()) rawTitle else transform(rawTitle)
    }
    private var imageAspectRatioProvider: (String) -> Float? = { null }
    private var pendingRestoreOffset: Int? = null
    private var pendingRestoreAnchor: String? = null
    private var logicalAnchorCharOffset: Int? = null
    private var logicalAnchorText: String? = null
    private val chapterPagesCache = linkedMapOf<Int, CachedChapterPages>()
    private val cacheLock = Any()
    private val cacheGeneration = AtomicLong(0L)
    private val prePaginateExceptionHandler = CoroutineExceptionHandler { _, _ -> }
    private val prePaginateJob = SupervisorJob()
    private val prePaginateScope = CoroutineScope(prePaginateJob + Dispatchers.Default + prePaginateExceptionHandler)
    private var activePrePaginateJob: Job? = null

    override suspend fun open(book: Book, initialLocator: Locator?) {
        require(book.format in supportedFormats) {
            "$engineName does not support format ${book.format}"
        }
        close()
        _state.value = _state.value.copy(book = book, isLoading = true, errorMessage = null)

        val path = book.localPath
        if (path.isNullOrBlank()) {
            _state.value = _state.value.copy(
                isLoading = false,
                errorMessage = "本地文件路径为空，请先导入 TXT 文件",
            )
            return
        }

        val file = File(path)
        if (!file.exists() || !file.isFile) {
            _state.value = _state.value.copy(
                isLoading = false,
                errorMessage = "找不到本地文件：$path",
            )
            return
        }

        val autoDetected = TxtCharsetDetector.detect(file)
        val detected = TxtCharsetDetector.resolveCharsetByName(book.charset, autoDetected.bomLength) ?: autoDetected
        val chapterIndices = TxtChapterIndexer.indexFile(file, detected, rules)
        val repo = TxtChapterRepository(file, detected, chapterIndices)
        repository = repo

        val targetLocator = initialLocator ?: book.currentLocator
        val targetChapter = (targetLocator?.chapterIndex ?: 0).coerceIn(0, chapterIndices.lastIndex)
        val targetOffset = targetLocator?.charOffset ?: 0
        val targetAnchor = targetLocator?.anchorText

        _state.value = _state.value.copy(
            detectedCharsetName = detected.name,
            chapters = chapterIndices,
            isLoading = false,
        )
        loadAndDisplayChapter(targetChapter, targetOffset, targetAnchor)
    }

    /**
     * Re-indexes and re-decodes the currently open local TXT file with a manually selected
     * charset (or auto-detection when `charsetName` is null / "AUTO").
     */
    suspend fun reloadWithCharset(
        charsetName: String?,
        overrideRules: TxtChapterRules = rules,
    ) {
        val book = _state.value.book ?: return
        val path = book.localPath
        if (path.isNullOrBlank()) return
        val file = File(path)
        if (!file.exists() || !file.isFile) return

        val prevChapter = _state.value.currentChapterIndex
        val prevOffset = currentLocator.value?.charOffset ?: 0
        val autoDetected = TxtCharsetDetector.detect(file)
        val detected = TxtCharsetDetector.resolveCharsetByName(charsetName, autoDetected.bomLength) ?: autoDetected
        val chapterIndices = TxtChapterIndexer.indexFile(file, detected, overrideRules)
        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        repository?.close()
        val repo = TxtChapterRepository(file, detected, chapterIndices)
        repository = repo
        val targetChapter = prevChapter.coerceIn(0, (chapterIndices.size - 1).coerceAtLeast(0))
        _state.value = _state.value.copy(
            book = book.copy(charset = charsetName?.takeIf { it.isNotBlank() && !it.equals("AUTO", ignoreCase = true) }),
            detectedCharsetName = detected.name,
            chapters = chapterIndices,
            isLoading = false,
            errorMessage = null,
        )
        loadAndDisplayChapter(targetChapter, prevOffset, null)
    }

    /**
     * Opens an in-memory TXT document (useful for samples and deterministic JVM unit tests).
     */
    suspend fun openWithRawText(
        book: Book,
        rawText: String,
        initialLocator: Locator? = null,
    ) {
        require(book.format in supportedFormats) {
            "$engineName does not support format ${book.format}"
        }
        close()
        val slices = withContext(Dispatchers.Default) {
            TxtChapterIndexer.splitText(rawText, rules)
        }
        inMemoryChapters = slices
        val indices = slices.map {
            ChapterIndex(it.index, it.title, it.startOffset.toLong(), it.endOffset.toLong())
        }
        val targetLocator = initialLocator ?: book.currentLocator
        val targetChapter = (targetLocator?.chapterIndex ?: 0).coerceIn(0, indices.lastIndex)
        val targetOffset = targetLocator?.charOffset ?: 0
        val targetAnchor = targetLocator?.anchorText

        _state.value = _state.value.copy(
            book = book,
            detectedCharsetName = "UTF-8",
            chapters = indices,
            isLoading = false,
            errorMessage = null,
        )
        loadAndDisplayChapter(targetChapter, targetOffset, targetAnchor)
    }

    /**
     * Opens a chapter-stream book backed by an external chapter source loader (e.g. Purified EPUB).
     */
    suspend fun openWithStructuredChapters(
        book: Book,
        chapterTitles: List<String>,
        source: ChapterContentSource,
        initialLocator: Locator? = null,
    ) {
        close()
        chapterContentSource = source
        val indices = chapterTitles.mapIndexed { idx, title ->
            ChapterIndex(idx, title, 0L, 0L)
        }
        val targetLocator = initialLocator ?: book.currentLocator
        val cfiSpine = extractSpineIndexFlexible(targetLocator?.epubCfi)
        val rawChapter = targetLocator?.chapterIndex ?: if (cfiSpine >= 0) cfiSpine else 0
        val targetChapter = if (indices.isEmpty()) 0 else rawChapter.coerceIn(0, indices.lastIndex)
        val targetOffset = targetLocator?.charOffset ?: 0
        val targetAnchor = targetLocator?.anchorText

        _state.value = _state.value.copy(
            book = book,
            detectedCharsetName = "UTF-8",
            chapters = indices,
            isLoading = false,
            errorMessage = null,
        )
        if (indices.isNotEmpty()) {
            loadAndDisplayChapter(targetChapter, targetOffset, targetAnchor)
        }
    }

    /**
     * Switches the active chapter source while preserving reading anchor position.
     */
    suspend fun switchChapterSource(
        chapterTitles: List<String>,
        source: ChapterContentSource,
        targetChapterIndex: Int,
        preserveCharOffset: Int = _currentLocator.value?.charOffset ?: 0,
        preserveAnchorText: String? = _currentLocator.value?.anchorText,
    ) {
        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        chapterContentSource = source
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        val indices = chapterTitles.mapIndexed { idx, title ->
            ChapterIndex(idx, title, 0L, 0L)
        }
        _state.value = _state.value.copy(
            chapters = indices,
            isLoading = false,
            errorMessage = null,
        )
        if (indices.isNotEmpty()) {
            val safeIdx = targetChapterIndex.coerceIn(0, indices.lastIndex)
            loadAndDisplayChapter(safeIdx, preserveCharOffset, preserveAnchorText)
        }
    }

    fun setImageAspectRatioProvider(provider: (String) -> Float?) {
        imageAspectRatioProvider = provider
    }

    suspend fun repaginateForUpdatedImages() {
        val currentLoc = _currentLocator.value
        synchronized(cacheLock) { chapterPagesCache.clear() }
        val s = _state.value
        if (s.chapters.isEmpty() && s.currentChapterText.isEmpty()) return
        val curMeasurer = activeMeasurer
        val key = if (curMeasurer != null) buildLayoutKey(viewportWidthPx, viewportHeightPx, s.typography, curMeasurer) else ""
        repaginateCurrentChapter(
            expectedCharOffset = currentLoc?.charOffset ?: 0,
            anchorText = currentLoc?.anchorText,
            commitKey = key,
        )
    }

    suspend fun updateLayout(
        viewportWidthPx: Float,
        viewportHeightPx: Float,
        measurer: TextMeasurer,
        typography: TypographyConfig = _state.value.typography,
    ) {
        if (viewportWidthPx <= 0f || viewportHeightPx <= 0f) return
        val s = _state.value
        val requestedKey = buildLayoutKey(viewportWidthPx, viewportHeightPx, typography, measurer)
        if (committedLayoutKey == requestedKey && s.pages.isNotEmpty() && pendingRestoreOffset == null) {
            return
        }

        val currentLoc = _currentLocator.value
        val preserveOffset = pendingRestoreOffset ?: logicalAnchorCharOffset ?: currentLoc?.charOffset ?: 0
        val preserveAnchor = pendingRestoreAnchor ?: logicalAnchorText ?: currentLoc?.anchorText
        pendingRestoreOffset = null
        pendingRestoreAnchor = null

        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        committedLayoutKey = ""
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }

        if (s.chapters.isEmpty() && s.currentChapterText.isEmpty()) {
            this.viewportWidthPx = viewportWidthPx
            this.viewportHeightPx = viewportHeightPx
            this.activeMeasurer = measurer
            _state.value = s.copy(typography = typography)
            return
        }

        repaginateCurrentChapter(
            expectedCharOffset = preserveOffset,
            anchorText = preserveAnchor,
            targetWidthPx = viewportWidthPx,
            targetHeightPx = viewportHeightPx,
            targetMeasurer = measurer,
            targetTypography = typography,
            commitKey = requestedKey,
            preserveLogicalAnchor = true,
        )
    }

    suspend fun setColumnCount(columnCount: Int) {
        val currentTypography = _state.value.typography
        if (currentTypography.columnCount == columnCount && committedLayoutKey.isNotEmpty()) return
        val updated = currentTypography.copy(columnCount = columnCount)
        val currentLoc = _currentLocator.value
        val curMeasurer = activeMeasurer
        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        committedLayoutKey = ""
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        if (curMeasurer == null || viewportWidthPx <= 0f || viewportHeightPx <= 0f) {
            _state.value = _state.value.copy(typography = updated)
        }
        repaginateCurrentChapter(
            expectedCharOffset = logicalAnchorCharOffset ?: currentLoc?.charOffset ?: 0,
            anchorText = logicalAnchorText ?: currentLoc?.anchorText,
            targetTypography = updated,
            commitKey = curMeasurer?.let { buildLayoutKey(viewportWidthPx, viewportHeightPx, updated, it) },
            preserveLogicalAnchor = true,
        )
    }

    suspend fun updateTypography(typography: TypographyConfig) {
        if (_state.value.typography == typography && committedLayoutKey.isNotEmpty()) return
        val currentLoc = _currentLocator.value
        val curMeasurer = activeMeasurer
        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        committedLayoutKey = ""
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        if (curMeasurer == null || viewportWidthPx <= 0f || viewportHeightPx <= 0f) {
            _state.value = _state.value.copy(typography = typography)
        }
        repaginateCurrentChapter(
            expectedCharOffset = logicalAnchorCharOffset ?: currentLoc?.charOffset ?: 0,
            anchorText = logicalAnchorText ?: currentLoc?.anchorText,
            targetTypography = typography,
            commitKey = curMeasurer?.let { buildLayoutKey(viewportWidthPx, viewportHeightPx, typography, it) },
            preserveLogicalAnchor = true,
        )
    }

    /**
     * Synchronous non-blocking page step for UI hot-path gesture commits / scroll shifts.
     * Steps immediately inside current chapter or already-cached adjacent chapter, avoiding
     * async slot fabrication (`promoteOptimisticSlots`) and double-skip races.
     */
    fun stepPageSync(forward: Boolean): SyncStepResult {
        val s = _state.value
        if (s.pages.isEmpty()) {
            return SyncStepResult(SyncStepStatus.AT_BOUNDARY, s.frameSlots)
        }
        val col = s.typography.columnCount
        if (forward) {
            val nextIdx = s.currentPageIndex + col
            if (nextIdx < s.pages.size) {
                _state.value = s.copy(currentPageIndex = nextIdx)
                emitCurrentLocator()
                refreshTurnSlotsFromCacheOnly()
                scheduleBackgroundAdjacentPrePagination(s.currentChapterIndex)
                return SyncStepResult(SyncStepStatus.STEPPED, _state.value.frameSlots)
            }
            val nextChIdx = s.currentChapterIndex + 1
            if (nextChIdx >= s.chapters.size) {
                return SyncStepResult(SyncStepStatus.AT_BOUNDARY, s.frameSlots)
            }
            val cached = synchronized(cacheLock) { chapterPagesCache[nextChIdx] }
            if (cached != null && cached.pages.isNotEmpty()) {
                _state.value = s.copy(
                    currentChapterIndex = nextChIdx,
                    currentChapterTitle = s.chapters[nextChIdx].title,
                    currentChapterText = cached.chapterText,
                    pages = cached.pages,
                    currentPageIndex = 0,
                )
                emitCurrentLocator()
                refreshTurnSlotsFromCacheOnly()
                scheduleBackgroundAdjacentPrePagination(nextChIdx)
                return SyncStepResult(SyncStepStatus.STEPPED, _state.value.frameSlots)
            }
            return SyncStepResult(SyncStepStatus.NEEDS_ASYNC_LOAD, s.frameSlots)
        } else {
            val prevIdx = s.currentPageIndex - col
            if (prevIdx >= 0) {
                _state.value = s.copy(currentPageIndex = prevIdx)
                emitCurrentLocator()
                refreshTurnSlotsFromCacheOnly()
                scheduleBackgroundAdjacentPrePagination(s.currentChapterIndex)
                return SyncStepResult(SyncStepStatus.STEPPED, _state.value.frameSlots)
            }
            val prevChIdx = s.currentChapterIndex - 1
            if (prevChIdx < 0) {
                return SyncStepResult(SyncStepStatus.AT_BOUNDARY, s.frameSlots)
            }
            val cached = synchronized(cacheLock) { chapterPagesCache[prevChIdx] }
            if (cached != null && cached.pages.isNotEmpty()) {
                val lastSpreadStart = computeLastSpreadIndex(cached.pages.size, col)
                _state.value = s.copy(
                    currentChapterIndex = prevChIdx,
                    currentChapterTitle = s.chapters[prevChIdx].title,
                    currentChapterText = cached.chapterText,
                    pages = cached.pages,
                    currentPageIndex = lastSpreadStart,
                )
                emitCurrentLocator()
                refreshTurnSlotsFromCacheOnly()
                scheduleBackgroundAdjacentPrePagination(prevChIdx)
                return SyncStepResult(SyncStepStatus.STEPPED, _state.value.frameSlots)
            }
            return SyncStepResult(SyncStepStatus.NEEDS_ASYNC_LOAD, s.frameSlots)
        }
    }

    /**
     * Atomically advances to the next spread (reusing pre-paginated adjacent chapter when
     * crossing chapter boundary so animation commit has zero blank frames or re-layout).
     */
    suspend fun nextPage(): Boolean {
        val s = _state.value
        if (s.pages.isEmpty()) return false
        val step = s.typography.columnCount
        val nextIndex = s.currentPageIndex + step
        if (nextIndex < s.pages.size) {
            val updated = s.copy(currentPageIndex = nextIndex)
            _state.value = updated
            emitCurrentLocator()
            refreshTurnSlots()
            return true
        }
        val nextChapterIdx = s.currentChapterIndex + 1
        if (nextChapterIdx < s.chapters.size) {
            val cached = synchronized(cacheLock) { chapterPagesCache[nextChapterIdx] }
            if (cached != null && cached.pages.isNotEmpty()) {
                _state.value = s.copy(
                    currentChapterIndex = nextChapterIdx,
                    currentChapterTitle = s.chapters[nextChapterIdx].title,
                    currentChapterText = cached.chapterText,
                    pages = cached.pages,
                    currentPageIndex = 0,
                )
                emitCurrentLocator()
                refreshTurnSlots()
            } else {
                loadAndDisplayChapter(nextChapterIdx, expectedCharOffset = 0, anchorText = null)
            }
            return true
        }
        return false
    }

    /**
     * Atomically steps back to the previous spread (reusing pre-paginated previous chapter
     * last spread when crossing chapter boundary).
     */
    suspend fun previousPage(): Boolean {
        val s = _state.value
        if (s.pages.isEmpty()) return false
        val step = s.typography.columnCount
        val prevIndex = s.currentPageIndex - step
        if (prevIndex >= 0) {
            val updated = s.copy(currentPageIndex = prevIndex)
            _state.value = updated
            emitCurrentLocator()
            refreshTurnSlots()
            return true
        }
        val prevChapterIdx = s.currentChapterIndex - 1
        if (prevChapterIdx >= 0) {
            val cached = synchronized(cacheLock) { chapterPagesCache[prevChapterIdx] }
            if (cached != null && cached.pages.isNotEmpty()) {
                val lastSpreadStart = computeLastSpreadIndex(cached.pages.size, s.typography.columnCount)
                _state.value = s.copy(
                    currentChapterIndex = prevChapterIdx,
                    currentChapterTitle = s.chapters[prevChapterIdx].title,
                    currentChapterText = cached.chapterText,
                    pages = cached.pages,
                    currentPageIndex = lastSpreadStart,
                )
                emitCurrentLocator()
                refreshTurnSlots()
            } else {
                loadAndDisplayChapter(
                    chapterIndex = prevChapterIdx,
                    expectedCharOffset = Int.MAX_VALUE,
                    anchorText = null,
                    jumpToLastSpread = true,
                )
            }
            return true
        }
        return false
    }

    suspend fun goToChapter(chapterIndex: Int, charOffset: Int = 0, anchorText: String? = null) {
        val chapters = _state.value.chapters
        if (chapters.isEmpty()) return
        val safeIdx = chapterIndex.coerceIn(0, chapters.lastIndex)
        loadAndDisplayChapter(safeIdx, charOffset, anchorText)
    }

    override suspend fun goTo(locator: Locator) {
        val activeFormat = _state.value.book?.format
        require(locator.format in supportedFormats || locator.format == activeFormat) {
            "$engineName cannot navigate to locator format ${locator.format}"
        }
        val cfiSpine = extractSpineIndexFlexible(locator.epubCfi)
        val targetChapter = locator.chapterIndex
            ?: if (cfiSpine >= 0) cfiSpine else _state.value.currentChapterIndex
        val targetOffset = locator.charOffset ?: 0
        goToChapter(targetChapter, targetOffset, locator.anchorText)
    }

    override suspend fun close() {
        activePrePaginateJob?.cancel()
        activePrePaginateJob = null
        cacheGeneration.incrementAndGet()
        prePaginateJob.cancelChildren()
        repository?.close()
        repository = null
        inMemoryChapters = null
        chapterContentSource = null
        pendingRestoreOffset = null
        pendingRestoreAnchor = null
        logicalAnchorCharOffset = null
        logicalAnchorText = null
        committedLayoutKey = ""
        synchronized(cacheLock) {
            chapterPagesCache.clear()
        }
        _currentLocator.value = null
        _state.value = TxtReaderState(typography = _state.value.typography)
    }

    suspend fun loadChapterText(chapterIndex: Int): String? {
        val chapters = _state.value.chapters
        if (chapterIndex !in chapters.indices) return null
        return readChapterText(chapterIndex, prefetchAdjacent = false)
    }

    /**
     * Searches all indexed chapters off the main thread, respecting cancellation and hit limit.
     */
    suspend fun searchInBook(
        query: String,
        limit: Int = 500,
        isCancelled: () -> Boolean = { false },
    ): List<BookSearchHit> = withContext(Dispatchers.Default) {
        val trimmed = query.trim()
        val maxHits = if (limit > 0) limit else 500
        val chapters = _state.value.chapters
        if (trimmed.isEmpty() || chapters.isEmpty()) {
            return@withContext emptyList()
        }
        val hits = mutableListOf<BookSearchHit>()

        for (ch in chapters) {
            if (isCancelled() || hits.size >= maxHits) break
            val text = readChapterTextForSearch(ch.chapterIndex)
            if (text.isEmpty()) continue
            val remaining = maxHits - hits.size
            val chapterHits = searchChaptersText(
                chapters = listOf(
                    SearchableChapterText(
                        chapterIndex = ch.chapterIndex,
                        chapterTitle = ch.title,
                        text = text,
                    ),
                ),
                query = trimmed,
                limit = remaining,
                isCancelled = isCancelled,
            )
            hits.addAll(chapterHits)
        }
        hits
    }

    private suspend fun readChapterText(chapterIndex: Int, prefetchAdjacent: Boolean): String {
        val chapters = _state.value.chapters
        if (chapterIndex !in chapters.indices) return ""
        val raw = repository?.loadChapter(chapterIndex, prefetchAdjacent = prefetchAdjacent)
            ?: inMemoryChapters?.getOrNull(chapterIndex)?.content
            ?: chapterContentSource?.loadChapterContent(chapterIndex)
            ?: ""
        val transform = replaceContentTransform ?: return raw
        return if (raw.isEmpty()) raw else applyTransformPreservingMarkers(raw, transform)
    }

    private fun applyTransformPreservingMarkers(raw: String, transform: (String) -> String): String {
        if (!raw.contains("[[OMNI_")) return transform(raw)
        return raw.split('\n').joinToString("\n") { line ->
            val trimmed = line.trim()
            if ((trimmed.startsWith("[[OMNI_IMG:") && trimmed.endsWith("]]")) || trimmed == "[[OMNI_HR]]") {
                line
            } else {
                transform(line)
            }
        }
    }

    private suspend fun readChapterTextForSearch(chapterIndex: Int): String {
        val chapters = _state.value.chapters
        if (chapterIndex !in chapters.indices) return ""
        val raw = repository?.readChapterWithoutCaching(chapterIndex)
            ?: inMemoryChapters?.getOrNull(chapterIndex)?.content
            ?: chapterContentSource?.loadChapterContent(chapterIndex)
            ?: ""
        val transform = replaceContentTransform ?: return raw
        return if (raw.isEmpty()) raw else applyTransformPreservingMarkers(raw, transform)
    }

    private suspend fun getOrPaginateChapter(chapterIndex: Int): CachedChapterPages? {
        val gen = cacheGeneration.get()
        val measurer = activeMeasurer ?: return null
        val w = viewportWidthPx
        val h = viewportHeightPx
        if (w <= 0f || h <= 0f) return null
        val chapters = _state.value.chapters
        if (chapterIndex !in chapters.indices) return null

        synchronized(cacheLock) { chapterPagesCache[chapterIndex] }?.let { return it }

        val text = readChapterText(chapterIndex, prefetchAdjacent = false)
        if (gen != cacheGeneration.get()) return null
        val typography = _state.value.typography
        val pages = withContext(Dispatchers.Default) {
            TxtPaginator.paginate(
                chapterIndex = chapterIndex,
                chapterText = text,
                viewportWidthPx = w,
                viewportHeightPx = h,
                measurer = measurer,
                config = typography,
                imageAspectRatioProvider = imageAspectRatioProvider,
            )
        }
        if (gen != cacheGeneration.get()) return null
        val entry = CachedChapterPages(chapterIndex, text, pages)
        synchronized(cacheLock) {
            if (gen != cacheGeneration.get()) return null
            chapterPagesCache[chapterIndex] = entry
            trimChapterPagesCache(_state.value.currentChapterIndex)
        }
        return entry
    }

    private fun trimChapterPagesCache(centerChapter: Int) {
        val iterator = chapterPagesCache.keys.iterator()
        while (iterator.hasNext()) {
            val k = iterator.next()
            if (abs(k - centerChapter) > 1) {
                iterator.remove()
            }
        }
    }

    private suspend fun loadAndDisplayChapter(
        chapterIndex: Int,
        expectedCharOffset: Int,
        anchorText: String?,
        jumpToLastSpread: Boolean = false,
    ) {
        val chapters = _state.value.chapters
        if (chapterIndex !in chapters.indices) return
        val chapterText = readChapterText(chapterIndex, prefetchAdjacent = true)

        _state.value = _state.value.copy(
            currentChapterIndex = chapterIndex,
            currentChapterTitle = chapters[chapterIndex].title,
            currentChapterText = chapterText,
        )

        repaginateCurrentChapter(
            expectedCharOffset = expectedCharOffset,
            anchorText = anchorText,
            jumpToLastSpread = jumpToLastSpread,
        )
    }

    private suspend fun repaginateCurrentChapter(
        expectedCharOffset: Int,
        anchorText: String?,
        jumpToLastSpread: Boolean = false,
        targetWidthPx: Float = this.viewportWidthPx,
        targetHeightPx: Float = this.viewportHeightPx,
        targetMeasurer: TextMeasurer? = this.activeMeasurer,
        targetTypography: TypographyConfig = _state.value.typography,
        commitKey: String? = null,
        preserveLogicalAnchor: Boolean = false,
    ) {
        val s = _state.value
        if (targetMeasurer == null || targetWidthPx <= 0f || targetHeightPx <= 0f) {
            // Layout not measured yet; retain target offset/anchor for exact first-frame placement.
            val clamped = expectedCharOffset.coerceIn(0, s.currentChapterText.length)
            pendingRestoreOffset = clamped
            pendingRestoreAnchor = anchorText
            _currentLocator.value = buildLocator(s.currentChapterIndex, s.currentChapterTitle, clamped, anchorText)
            return
        }

        val chapterIdx = s.currentChapterIndex
        val chapterText = s.currentChapterText
        val pages = withContext(Dispatchers.Default) {
            TxtPaginator.paginate(
                chapterIndex = chapterIdx,
                chapterText = chapterText,
                viewportWidthPx = targetWidthPx,
                viewportHeightPx = targetHeightPx,
                measurer = targetMeasurer,
                config = targetTypography,
                imageAspectRatioProvider = imageAspectRatioProvider,
            )
        }
        this.viewportWidthPx = targetWidthPx
        this.viewportHeightPx = targetHeightPx
        this.activeMeasurer = targetMeasurer
        synchronized(cacheLock) {
            chapterPagesCache[chapterIdx] = CachedChapterPages(chapterIdx, chapterText, pages)
            trimChapterPagesCache(chapterIdx)
        }

        val pageIndex = if (jumpToLastSpread) {
            computeLastSpreadIndex(pages.size, targetTypography.columnCount)
        } else {
            TxtPaginator.findPageIndexForOffset(
                pages = pages,
                chapterText = chapterText,
                expectedCharOffset = expectedCharOffset,
                anchorText = anchorText,
                columnCount = targetTypography.columnCount,
            )
        }

        _state.value = _state.value.copy(
            typography = targetTypography,
            pages = pages,
            currentPageIndex = pageIndex,
        )
        committedLayoutKey = commitKey ?: buildLayoutKey(targetWidthPx, targetHeightPx, targetTypography, targetMeasurer)
        emitCurrentLocator(updateLogicalAnchor = !preserveLogicalAnchor)
        refreshTurnSlotsFromCacheOnly()
        scheduleBackgroundAdjacentPrePagination(chapterIdx)
        refreshTurnSlots()
    }

    private fun refreshTurnSlotsFromCacheOnly() {
        val s = _state.value
        if (s.pages.isEmpty()) {
            _state.value = s.copy(frameSlots = PageTurnFrameSnapshot())
            return
        }
        val colCount = s.typography.columnCount
        val totalChapters = s.chapters.size.coerceAtLeast(1)

        val curSnap = buildSpreadSnapshot(
            chapterIndex = s.currentChapterIndex,
            chapterTitle = s.currentChapterTitle,
            allPages = s.pages,
            startPageIndex = s.currentPageIndex,
            columnCount = colCount,
            totalChapters = totalChapters,
        )

        val prevSnap: PageSpreadSnapshot? = when {
            s.currentPageIndex - colCount >= 0 -> buildSpreadSnapshot(
                chapterIndex = s.currentChapterIndex,
                chapterTitle = s.currentChapterTitle,
                allPages = s.pages,
                startPageIndex = s.currentPageIndex - colCount,
                columnCount = colCount,
                totalChapters = totalChapters,
            )
            s.currentChapterIndex - 1 >= 0 -> {
                val prevCh = synchronized(cacheLock) { chapterPagesCache[s.currentChapterIndex - 1] }
                if (prevCh != null && prevCh.pages.isNotEmpty()) {
                    val lastIdx = computeLastSpreadIndex(prevCh.pages.size, colCount)
                    buildSpreadSnapshot(
                        chapterIndex = prevCh.chapterIndex,
                        chapterTitle = s.chapters[prevCh.chapterIndex].title,
                        allPages = prevCh.pages,
                        startPageIndex = lastIdx,
                        columnCount = colCount,
                        totalChapters = totalChapters,
                    )
                } else {
                    null
                }
            }
            else -> null
        }

        val nextSnap: PageSpreadSnapshot? = when {
            s.currentPageIndex + colCount < s.pages.size -> buildSpreadSnapshot(
                chapterIndex = s.currentChapterIndex,
                chapterTitle = s.currentChapterTitle,
                allPages = s.pages,
                startPageIndex = s.currentPageIndex + colCount,
                columnCount = colCount,
                totalChapters = totalChapters,
            )
            s.currentChapterIndex + 1 < s.chapters.size -> {
                val nextCh = synchronized(cacheLock) { chapterPagesCache[s.currentChapterIndex + 1] }
                if (nextCh != null && nextCh.pages.isNotEmpty()) {
                    buildSpreadSnapshot(
                        chapterIndex = nextCh.chapterIndex,
                        chapterTitle = s.chapters[nextCh.chapterIndex].title,
                        allPages = nextCh.pages,
                        startPageIndex = 0,
                        columnCount = colCount,
                        totalChapters = totalChapters,
                    )
                } else {
                    null
                }
            }
            else -> null
        }

        val nextSlots = PageTurnFrameSnapshot(
            prev = prevSnap,
            current = curSnap,
            next = nextSnap,
        )
        _state.update { cur ->
            if (cur.currentChapterIndex == s.currentChapterIndex && cur.currentPageIndex == s.currentPageIndex) {
                cur.copy(frameSlots = nextSlots)
            } else {
                cur
            }
        }
    }

    private suspend fun refreshTurnSlots() {
        val s = _state.value
        if (s.pages.isEmpty()) {
            _state.value = s.copy(frameSlots = PageTurnFrameSnapshot())
            return
        }
        val colCount = s.typography.columnCount
        if (s.currentPageIndex - colCount < 0 && s.currentChapterIndex - 1 >= 0) {
            getOrPaginateChapter(s.currentChapterIndex - 1)
        }
        if (s.currentPageIndex + colCount >= s.pages.size && s.currentChapterIndex + 1 < s.chapters.size) {
            getOrPaginateChapter(s.currentChapterIndex + 1)
        }
        refreshTurnSlotsFromCacheOnly()
        scheduleBackgroundAdjacentPrePagination(_state.value.currentChapterIndex)
    }

    fun getCachedChapterPages(chapterIndex: Int): Pair<String, List<RenderedPage>>? {
        val s = _state.value
        if (chapterIndex < 0 || chapterIndex >= s.chapters.size) return null
        val title = s.chapters[chapterIndex].title
        if (chapterIndex == s.currentChapterIndex && s.pages.isNotEmpty()) {
            return title to s.pages
        }
        val cached = synchronized(cacheLock) { chapterPagesCache[chapterIndex] } ?: return null
        return title to cached.pages
    }

    fun syncScrollPageIndex(pageIndex: Int): Boolean {
        val s = _state.value
        if (s.pages.isEmpty()) return false
        val clamped = pageIndex.coerceIn(0, s.pages.lastIndex)
        if (clamped == s.currentPageIndex) return false
        _state.value = s.copy(currentPageIndex = clamped)
        emitCurrentLocator()
        refreshTurnSlotsFromCacheOnly()
        return true
    }

    fun stepScrollChapterSync(forward: Boolean): Boolean {
        val s = _state.value
        val targetCh = if (forward) s.currentChapterIndex + 1 else s.currentChapterIndex - 1
        if (targetCh < 0 || targetCh >= s.chapters.size) return false
        val cached = synchronized(cacheLock) { chapterPagesCache[targetCh] } ?: return false
        if (cached.pages.isEmpty()) return false
        val title = s.chapters[targetCh].title
        val targetPage = if (forward) 0 else cached.pages.lastIndex
        _state.value = s.copy(
            currentChapterIndex = targetCh,
            currentChapterTitle = title,
            currentChapterText = cached.chapterText,
            pages = cached.pages,
            currentPageIndex = targetPage,
        )
        emitCurrentLocator()
        refreshTurnSlotsFromCacheOnly()
        scheduleBackgroundAdjacentPrePagination(targetCh)
        return true
    }

    private fun scheduleBackgroundAdjacentPrePagination(centerChapter: Int) {
        val total = _state.value.chapters.size
        if (total <= 1 || activeMeasurer == null || viewportWidthPx <= 0f || viewportHeightPx <= 0f) return
        val needNext = centerChapter + 1 < total && synchronized(cacheLock) { !chapterPagesCache.containsKey(centerChapter + 1) }
        val needPrev = centerChapter - 1 >= 0 && synchronized(cacheLock) { !chapterPagesCache.containsKey(centerChapter - 1) }
        if (!needNext && !needPrev) return
        activePrePaginateJob?.cancel()
        activePrePaginateJob = prePaginateScope.launch {
            try {
                if (needNext) {
                    getOrPaginateChapter(centerChapter + 1)
                }
                if (needPrev) {
                    getOrPaginateChapter(centerChapter - 1)
                }
                if (_state.value.currentChapterIndex == centerChapter) {
                    refreshTurnSlotsFromCacheOnly()
                }
            } catch (ce: CancellationException) {
                throw ce
            } catch (_: Throwable) {
                // Ignore background pre-pagination I/O or online fetch errors
            }
        }
    }

    private fun buildSpreadSnapshot(
        chapterIndex: Int,
        chapterTitle: String,
        allPages: List<RenderedPage>,
        startPageIndex: Int,
        columnCount: Int,
        totalChapters: Int,
    ): PageSpreadSnapshot? {
        val first = allPages.getOrNull(startPageIndex) ?: return null
        val spreadPages = if (columnCount == 2) {
            val second = allPages.getOrNull(startPageIndex + 1)
            if (second != null) listOf(first, second) else listOf(first)
        } else {
            listOf(first)
        }
        val totalSpreads = if (columnCount == 2) (allPages.size + 1) / 2 else allPages.size
        val spreadNumber = if (columnCount == 2) (startPageIndex / 2) + 1 else startPageIndex + 1
        val chapterFraction = startPageIndex.toDouble() / allPages.size.coerceAtLeast(1)
        val progress = ((chapterIndex + chapterFraction) / totalChapters.toDouble()).coerceIn(0.0, 1.0)
        return PageSpreadSnapshot(
            chapterIndex = chapterIndex,
            chapterTitle = chapterTitle,
            pages = spreadPages,
            spreadNumber = spreadNumber,
            totalSpreads = totalSpreads.coerceAtLeast(1),
            progressPercent = (progress * 100).toInt(),
            startPageIndex = startPageIndex,
            bookTitle = _state.value.book?.title ?: "",
            slotKey = "${_state.value.book?.bookId ?: ""}:${chapterIndex}:${startPageIndex}:${totalSpreads}:${spreadPages.size}:${first.startCharOffset}-${first.endCharOffset}:${first.lines.size}:${_state.value.typography.signatureKey()}",
        )
    }

    private fun computeLastSpreadIndex(pageCount: Int, columnCount: Int): Int {
        if (pageCount <= 0) return 0
        val lastIdx = pageCount - 1
        return if (columnCount == 2) (lastIdx / 2) * 2 else lastIdx
    }

    private fun emitCurrentLocator(updateLogicalAnchor: Boolean = true) {
        val s = _state.value
        val page = s.pages.getOrNull(s.currentPageIndex)
        val charOffset = page?.startCharOffset ?: 0
        val anchor = page?.anchorText
        if (updateLogicalAnchor || logicalAnchorCharOffset == null) {
            logicalAnchorCharOffset = charOffset
            logicalAnchorText = anchor
        }
        val reportOffset = if (!updateLogicalAnchor) (logicalAnchorCharOffset ?: charOffset) else charOffset
        val reportAnchor = if (!updateLogicalAnchor) (logicalAnchorText ?: anchor) else anchor
        _currentLocator.value = buildLocator(s.currentChapterIndex, s.currentChapterTitle, reportOffset, reportAnchor)
    }

    private fun buildLocator(
        chapterIndex: Int,
        chapterTitle: String,
        charOffset: Int,
        anchorText: String?,
    ): Locator {
        val stateVal = _state.value
        val total = stateVal.chapters.size.coerceAtLeast(1)
        val lastPageStart = computeLastSpreadIndex(stateVal.pages.size, stateVal.typography.columnCount)
        val chapterFraction = when {
            stateVal.pages.isEmpty() -> if (chapterIndex >= total - 1) 1.0 else 0.0
            lastPageStart <= 0 -> if (chapterIndex >= total - 1) 1.0 else 0.0
            else -> (stateVal.currentPageIndex.toDouble() / lastPageStart.toDouble()).coerceIn(0.0, 1.0)
        }
        val progress = ((chapterIndex + chapterFraction) / total.toDouble()).coerceIn(0.0, 1.0)
        val fmt = _state.value.book?.format ?: BookFormat.TXT
        val cfi = if (
            fmt == BookFormat.EPUB ||
            fmt == BookFormat.MOBI ||
            fmt == BookFormat.AZW3 ||
            fmt == BookFormat.FB2
        ) {
            EpubCfi.build(spineIndex = chapterIndex, charOffset = charOffset)
        } else {
            null
        }
        return Locator(
            format = fmt,
            progressRatio = progress,
            chapterIndex = chapterIndex,
            chapterTitle = chapterTitle,
            charOffset = charOffset,
            anchorText = anchorText?.ifEmpty { null },
            epubCfi = cfi,
        )
    }

    private fun extractSpineIndexFlexible(cfi: String?): Int {
        if (cfi.isNullOrBlank()) return -1
        val exact = EpubCfi.extractSpineIndex(cfi)
        if (exact >= 0) return exact
        val m = Regex("^epubcfi\\(/6/(\\d+)").find(cfi.trim()) ?: return -1
        val step = m.groupValues[1].toIntOrNull() ?: return -1
        return if (step >= 2 && step % 2 == 0) step / 2 - 1 else -1
    }
}
