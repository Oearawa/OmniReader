package com.omnireader.engine.reader.epub

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.core.model.sanitizeFontFamilyWire
import com.omnireader.core.model.sanitizeThemeWire
import com.omnireader.engine.reader.ReaderEngine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.roundToInt

enum class EpubTheme(val wireValue: String, val label: String) {
    LIGHT("light", "浅色"),
    SEPIA("sepia", "护眼"),
    GREEN("green", "浅绿"),
    DARK("dark", "深色"),
}

data class EpubCustomThemeColors(
    val background: String,
    val text: String,
    val secondary: String,
    val accent: String,
    val isDark: Boolean = false,
)

data class EpubRenderConfig(
    val theme: EpubTheme = EpubTheme.SEPIA,
    val themeWire: String = theme.wireValue,
    val customThemeColors: EpubCustomThemeColors? = null,
    val fontSizePx: Int = 18,
    val lineHeight: Double = 1.7,
    val columnCount: Int = 1,
    val marginPx: Int = 24,
    val safeInsetLeftPx: Int = 0,
    val safeInsetRightPx: Int = 0,
    val flow: String = "paginated",
    val animated: Boolean = true,
    val paragraphSpacingEm: Double = 0.5,
    val firstLineIndent: Boolean = true,
    val fontFamily: String = "system",
    val customFontUrl: String = "",
    val customFontFormat: String = "",
    val pageTurnMode: String = "slide",
    val typographyMode: String = "purified",
) {
    companion object {
        private val VALID_PAGE_TURN_MODES = setOf("slide", "simulation", "scroll", "none")

        fun fromReaderSettings(
            settings: ReaderSettings,
            defaultDualColumn: Boolean,
            currentFlow: String = "paginated",
            safeInsetLeftPx: Int = 0,
            safeInsetRightPx: Int = 0,
            customThemes: List<CustomThemeRecord> = emptyList(),
        ): EpubRenderConfig {
            val safeWire = sanitizeThemeWire(settings.theme)
            val resolvedCustom = resolveActiveCustomTheme(safeWire, customThemes)
            val mappedTheme = when {
                resolvedCustom != null -> if (resolvedCustom.isDark) EpubTheme.DARK else EpubTheme.SEPIA
                safeWire == "light" -> EpubTheme.LIGHT
                safeWire == "green" -> EpubTheme.GREEN
                safeWire == "dark" -> EpubTheme.DARK
                else -> EpubTheme.SEPIA
            }
            val effectiveWire = if (resolvedCustom != null) safeWire else mappedTheme.wireValue
            val customColors = resolvedCustom?.let {
                EpubCustomThemeColors(
                    background = it.backgroundHex,
                    text = it.textHex,
                    secondary = it.secondaryTextHex,
                    accent = it.accentHex,
                    isDark = it.isDark,
                )
            }
            val mappedCols = when (settings.dualColumnMode.trim().lowercase()) {
                "double" -> 2
                "single" -> 1
                else -> if (defaultDualColumn) 2 else 1
            }
            val safePageTurn = settings.pageTurnMode.trim().lowercase().let {
                if (it in VALID_PAGE_TURN_MODES) it else "slide"
            }
            val safeFlow = if (safePageTurn == "scroll" || currentFlow == "scrolled") "scrolled" else "paginated"
            val safeFontFamily = sanitizeFontFamilyWire(settings.fontFamily)
            val safeTypoMode = "purified"
            return EpubRenderConfig(
                theme = mappedTheme,
                themeWire = effectiveWire,
                customThemeColors = customColors,
                fontSizePx = settings.fontSizeSp.roundToInt().coerceIn(12, 36),
                lineHeight = settings.lineHeightMultiplier.coerceIn(1.2, 2.4),
                columnCount = mappedCols,
                marginPx = settings.horizontalMarginDp.roundToInt().coerceIn(12, 40),
                safeInsetLeftPx = safeInsetLeftPx.coerceAtLeast(0),
                safeInsetRightPx = safeInsetRightPx.coerceAtLeast(0),
                flow = safeFlow,
                animated = safePageTurn != "none",
                paragraphSpacingEm = settings.paragraphSpacingEm.coerceIn(0.2, 1.2),
                firstLineIndent = settings.firstLineIndent,
                fontFamily = safeFontFamily,
                pageTurnMode = safePageTurn,
                typographyMode = safeTypoMode,
            )
        }
    }
}

/**
 * Abstraction over Android WebView / HarmonyOS ArkWeb JS execution,
 * supporting both the persistent single-page `foliate-js` host (`supportsSinglePageHost = true`)
 * and deterministic offline JVM unit tests via `FakeEpubWebBridge`.
 */
interface EpubWebBridge {
    val supportsSinglePageHost: Boolean
        get() = false

    fun loadChapterUrl(url: String, spineIndex: Int, spineId: String)
    fun openBookInHost(
        bookBaseUrl: String,
        lastLocation: String?,
        config: EpubRenderConfig,
        highlights: List<HighlightRecord>,
    ) = Unit

    fun applyConfig(config: EpubRenderConfig, spineIndex: Int, spineId: String)
    fun goToTarget(target: String) = goToCfi(target)
    fun goToCfi(cfi: String)
    fun goToFragment(fragmentId: String) = Unit
    fun scrollToLastPage() = Unit
    fun nextPage(): Boolean
    fun prevPage(): Boolean
    fun restoreHighlights(highlights: List<HighlightRecord>)
}

class NoOpEpubWebBridge : EpubWebBridge {
    override fun loadChapterUrl(url: String, spineIndex: Int, spineId: String) = Unit
    override fun applyConfig(config: EpubRenderConfig, spineIndex: Int, spineId: String) = Unit
    override fun goToCfi(cfi: String) = Unit
    override fun goToFragment(fragmentId: String) = Unit
    override fun scrollToLastPage() = Unit
    override fun nextPage(): Boolean = false
    override fun prevPage(): Boolean = false
    override fun restoreHighlights(highlights: List<HighlightRecord>) = Unit
}

data class EpubReaderState(
    val book: Book? = null,
    val epubPackage: EpubPackage? = null,
    val tocItems: List<EpubTocItem> = emptyList(),
    val currentSpineIndex: Int = 0,
    val currentChapterTitle: String = "",
    val pageInChapter: Int = 0,
    val totalPagesInChapter: Int = 1,
    val currentCfi: String = "",
    val bookFraction: Double = 0.0,
    val renderConfig: EpubRenderConfig = EpubRenderConfig(),
    val highlights: List<HighlightRecord> = emptyList(),
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
)

/**
 * Unified EPUB [ReaderEngine] implementation backing `johnfactotum/foliate-js`
 * persistent `<foliate-view>` rendering, standard EPUB CFI `Locator` emission,
 * TOC navigation, Overlayer highlights, and WebDAV sync restoration.
 */
class EpubReaderEngine(
    private var bridge: EpubWebBridge = NoOpEpubWebBridge(),
) : ReaderEngine {
    override val engineName: String = "EpubEngine (WebView + foliate-js)"
    override val supportedFormats: Set<BookFormat> = setOf(BookFormat.EPUB, BookFormat.MOBI, BookFormat.AZW3, BookFormat.FB2)

    private val _currentLocator = MutableStateFlow<Locator?>(null)
    override val currentLocator: StateFlow<Locator?> = _currentLocator.asStateFlow()

    private val _state = MutableStateFlow(EpubReaderState())
    val state: StateFlow<EpubReaderState> = _state.asStateFlow()

    private var pendingTargetCfi: String? = null
    private var pendingTargetFragment: String? = null
    private var pendingJumpToLastPage: Boolean = false
    private var isHostShellReady: Boolean = false
    private var pendingHostOpen: Boolean = false
    private var initialHostLocation: String? = null

    fun attachBridge(newBridge: EpubWebBridge) {
        this.bridge = newBridge
        val s = _state.value
        if (newBridge.supportsSinglePageHost) {
            if (isHostShellReady && s.book != null && pendingHostOpen) {
                dispatchOpenToHost()
            }
            return
        }
        val spineItem = s.epubPackage?.spine?.getOrNull(s.currentSpineIndex)
        if (spineItem != null) {
            newBridge.loadChapterUrl(buildVirtualUrl(spineItem.href), spineItem.index, spineItem.idref)
        }
    }

    fun onHostReady() {
        isHostShellReady = true
        if (bridge.supportsSinglePageHost && pendingHostOpen && _state.value.book != null) {
            dispatchOpenToHost()
        }
    }

    fun detachHostShell() {
        isHostShellReady = false
        pendingHostOpen = _state.value.book != null
    }

    override suspend fun open(book: Book, initialLocator: Locator?) {
        require(book.format in supportedFormats) {
            "$engineName does not support format ${book.format}"
        }
        val preserveHostReady = bridge.supportsSinglePageHost && isHostShellReady
        close()
        isHostShellReady = preserveHostReady
        _state.value = _state.value.copy(book = book, isLoading = true, errorMessage = null)

        val localPath = book.localPath
        val pkg = if (!localPath.isNullOrBlank() && File(localPath).exists()) {
            withContext(Dispatchers.IO) { runCatching { EpubPackageParser.parseFromZipFile(File(localPath)) }.getOrNull() }
        } else {
            null
        }
        openWithPackage(book, pkg, initialLocator)
    }

    fun openWithPackage(
        book: Book,
        epubPackage: EpubPackage?,
        initialLocator: Locator? = null,
        initialHighlights: List<HighlightRecord> = emptyList(),
    ) {
        val targetLoc = initialLocator ?: book.currentLocator
        val cfi = targetLoc?.epubCfi
        val spineFromCfi = extractSpineIndexFromHostCfi(cfi)
        val totalSpine = epubPackage?.spine?.size ?: book.totalChapters.coerceAtLeast(1)
        val locChapterIndex = targetLoc?.chapterIndex
        val startSpine = when {
            spineFromCfi in 0 until totalSpine -> spineFromCfi
            locChapterIndex != null -> locChapterIndex.coerceIn(0, totalSpine - 1)
            else -> 0
        }

        val validSavedCfi = cfi?.takeIf { isValidHostCfi(it) }
        val effectiveCfi = validSavedCfi ?: run {
            val spineId = epubPackage?.spine?.getOrNull(startSpine)?.idref
            EpubCfi.build(startSpine, listOf(4, 2), 0, spineId)
        }

        pendingTargetCfi = effectiveCfi
        pendingJumpToLastPage = false
        initialHostLocation = validSavedCfi ?: epubPackage?.spine?.getOrNull(startSpine)?.href
        pendingHostOpen = true

        _state.value = _state.value.copy(
            book = book,
            epubPackage = epubPackage,
            tocItems = epubPackage?.toc.orEmpty(),
            currentSpineIndex = startSpine,
            currentChapterTitle = resolveChapterTitle(epubPackage, startSpine, targetLoc?.chapterTitle),
            currentCfi = effectiveCfi,
            bookFraction = (targetLoc?.progressRatio ?: book.progressRatio).coerceIn(0.0, 1.0),
            highlights = initialHighlights,
            isLoading = false,
            errorMessage = null,
        )

        if (bridge.supportsSinglePageHost) {
            if (isHostShellReady) {
                dispatchOpenToHost()
            }
        } else {
            val spineItem = epubPackage?.spine?.getOrNull(startSpine)
            if (spineItem != null) {
                bridge.loadChapterUrl(buildVirtualUrl(spineItem.href), spineItem.index, spineItem.idref)
            }
        }
        emitLocator(effectiveCfi, progressInChapter = 0.0, explicitOverallRatio = targetLoc?.progressRatio)
    }

    private fun dispatchOpenToHost() {
        val s = _state.value
        pendingHostOpen = false
        bridge.openBookInHost(
            bookBaseUrl = BOOK_MOUNT_URL,
            lastLocation = initialHostLocation,
            config = s.renderConfig,
            highlights = s.highlights,
        )
    }

    override suspend fun goTo(locator: Locator) {
        require(locator.format in supportedFormats) {
            "$engineName cannot navigate to locator format ${locator.format}"
        }
        val cfi = locator.epubCfi
        val s = _state.value
        val spineCount = s.epubPackage?.spine?.size ?: (s.book?.totalChapters ?: 1).coerceAtLeast(1)
        val locChapterIndex = locator.chapterIndex
        val targetSpine = when {
            extractSpineIndexFromHostCfi(cfi) in 0 until spineCount -> extractSpineIndexFromHostCfi(cfi)
            locChapterIndex != null -> locChapterIndex.coerceIn(0, spineCount - 1)
            else -> s.currentSpineIndex
        }

        val targetCfi = cfi?.takeIf { isValidHostCfi(it) }
            ?: EpubCfi.build(targetSpine, listOf(4, 2), 0, s.epubPackage?.spine?.getOrNull(targetSpine)?.idref)

        if (bridge.supportsSinglePageHost) {
            val targetTitle = resolveChapterTitle(s.epubPackage, targetSpine, locator.chapterTitle)
            _state.value = s.copy(
                currentSpineIndex = targetSpine,
                currentChapterTitle = targetTitle,
                currentCfi = targetCfi,
            )
            if (isHostShellReady) {
                bridge.goToTarget(targetCfi)
            } else {
                initialHostLocation = s.epubPackage?.spine?.getOrNull(targetSpine)?.href ?: targetCfi
                pendingHostOpen = true
            }
            emitLocator(targetCfi, progressInChapter = 0.0, explicitOverallRatio = locator.progressRatio)
            return
        }

        if (targetSpine != s.currentSpineIndex) {
            pendingTargetCfi = targetCfi
            pendingJumpToLastPage = false
            loadSpineChapter(targetSpine)
        } else {
            _state.value = s.copy(currentCfi = targetCfi)
            bridge.goToCfi(targetCfi)
            emitLocator(targetCfi, progressInChapter = 0.0)
        }
    }

    fun goToSpine(spineIndex: Int, fragment: String? = null) {
        val s = _state.value
        val spineCount = s.epubPackage?.spine?.size ?: return
        val safeIdx = spineIndex.coerceIn(0, (spineCount - 1).coerceAtLeast(0))
        val spineItem = s.epubPackage.spine[safeIdx]
        val cfi = EpubCfi.build(safeIdx, listOf(4, 2), 0, spineItem.idref)
        val cleanFrag = fragment?.trim()?.trimStart('#')?.takeIf { it.isNotEmpty() }

        if (bridge.supportsSinglePageHost) {
            val targetHref = if (cleanFrag != null) "${spineItem.href}#$cleanFrag" else spineItem.href
            _state.value = s.copy(
                currentSpineIndex = safeIdx,
                currentChapterTitle = resolveChapterTitle(s.epubPackage, safeIdx, null),
                currentCfi = cfi,
            )
            if (isHostShellReady) {
                bridge.goToTarget(targetHref)
            } else {
                initialHostLocation = targetHref
                pendingHostOpen = true
            }
            return
        }

        if (safeIdx == s.currentSpineIndex && cleanFrag != null) {
            pendingTargetFragment = null
            pendingTargetCfi = null
            pendingJumpToLastPage = false
            bridge.goToFragment(cleanFrag)
            return
        }

        pendingTargetFragment = cleanFrag
        pendingTargetCfi = if (cleanFrag == null) cfi else null
        pendingJumpToLastPage = false
        loadSpineChapter(safeIdx)
    }

    fun goToTocItem(item: EpubTocItem) {
        val s = _state.value
        val cleanFrag = item.fragment?.trim()?.trimStart('#')?.takeIf { it.isNotEmpty() }
        if (bridge.supportsSinglePageHost) {
            val targetHref = when {
                item.href.contains('#') -> item.href
                cleanFrag != null -> "${item.href}#$cleanFrag"
                else -> item.href
            }
            _state.value = s.copy(
                currentSpineIndex = item.spineIndex.coerceAtLeast(0),
                currentChapterTitle = item.title,
            )
            if (isHostShellReady) {
                bridge.goToTarget(targetHref)
            } else {
                initialHostLocation = targetHref
                pendingHostOpen = true
            }
            return
        }

        val spineCount = s.epubPackage?.spine?.size ?: return
        if (spineCount <= 0) return
        val safeIdx = item.spineIndex.coerceIn(0, spineCount - 1)
        if (safeIdx == s.currentSpineIndex) {
            pendingTargetFragment = null
            pendingTargetCfi = null
            pendingJumpToLastPage = false
            if (cleanFrag != null) {
                bridge.goToFragment(cleanFrag)
            } else {
                val spineId = s.epubPackage.spine[safeIdx].idref
                val topCfi = EpubCfi.build(safeIdx, listOf(4, 2), 0, spineId)
                _state.value = s.copy(currentChapterTitle = item.title, pageInChapter = 0, currentCfi = topCfi)
                bridge.goToCfi(topCfi)
                emitLocator(topCfi, progressInChapter = 0.0)
            }
        } else {
            goToSpine(safeIdx, cleanFrag)
            _state.value = _state.value.copy(currentChapterTitle = item.title)
        }
    }

    fun onBoundaryReached(direction: String): Boolean {
        if (bridge.supportsSinglePageHost) {
            return when (direction.lowercase()) {
                "next" -> bridge.nextPage()
                "prev" -> bridge.prevPage()
                else -> false
            }
        }
        val s = _state.value
        val spineCount = s.epubPackage?.spine?.size ?: 1
        return when (direction.lowercase()) {
            "next" -> {
                if (s.currentSpineIndex + 1 < spineCount) {
                    goToSpine(s.currentSpineIndex + 1)
                    true
                } else {
                    false
                }
            }
            "prev" -> {
                if (s.currentSpineIndex > 0) {
                    val prevSpine = s.currentSpineIndex - 1
                    pendingTargetCfi = null
                    pendingTargetFragment = null
                    pendingJumpToLastPage = true
                    loadSpineChapter(prevSpine)
                    true
                } else {
                    false
                }
            }
            else -> false
        }
    }

    fun nextPage(): Boolean {
        val movedInChapter = bridge.nextPage()
        if (movedInChapter || bridge.supportsSinglePageHost) return movedInChapter
        return onBoundaryReached("next")
    }

    fun previousPage(): Boolean {
        val movedInChapter = bridge.prevPage()
        if (movedInChapter || bridge.supportsSinglePageHost) return movedInChapter
        return onBoundaryReached("prev")
    }

    fun updateRenderConfig(config: EpubRenderConfig) {
        val s = _state.value
        val savedCfi = s.currentCfi
        _state.value = s.copy(renderConfig = config)
        val spineId = s.epubPackage?.spine?.getOrNull(s.currentSpineIndex)?.idref.orEmpty()
        bridge.applyConfig(config, s.currentSpineIndex, spineId)
        if (!bridge.supportsSinglePageHost && EpubCfi.parse(savedCfi).valid) {
            bridge.goToCfi(savedCfi)
        }
    }

    fun onFoliateTocLoaded(items: List<EpubTocItem>) {
        if (items.isEmpty()) return
        val s = _state.value
        val resolvedTitle = items.firstOrNull { it.spineIndex == s.currentSpineIndex }?.title ?: s.currentChapterTitle
        _state.value = s.copy(
            tocItems = items,
            currentChapterTitle = resolvedTitle,
        )
    }

    fun onFoliateRelocate(
        epubCfi: String,
        spineIndex: Int,
        chapterTitle: String,
        pageInChapter: Int,
        totalPagesInChapter: Int,
        bookFraction: Double,
        anchorText: String,
    ) {
        val s = _state.value
        val safeSpine = spineIndex.coerceAtLeast(0)
        val safeCfi = if (epubCfi.startsWith("epubcfi(")) epubCfi else s.currentCfi
        val safeFraction = bookFraction.coerceIn(0.0, 1.0)
        val resolvedTitle = chapterTitle.trim().ifEmpty {
            s.tocItems.firstOrNull { it.spineIndex == safeSpine }?.title
                ?: resolveChapterTitle(s.epubPackage, safeSpine, s.currentChapterTitle)
        }
        _state.value = s.copy(
            currentSpineIndex = safeSpine,
            currentChapterTitle = resolvedTitle,
            currentCfi = safeCfi,
            pageInChapter = pageInChapter.coerceAtLeast(0),
            totalPagesInChapter = totalPagesInChapter.coerceAtLeast(1),
            bookFraction = safeFraction,
        )
        emitLocator(
            cfi = safeCfi,
            progressInChapter = safeFraction,
            anchorText = anchorText.ifEmpty { null },
            explicitOverallRatio = safeFraction,
        )
    }

    fun onHostError(message: String) {
        _state.value = _state.value.copy(
            isLoading = false,
            errorMessage = message.ifBlank { "EPUB 加载失败" },
        )
    }

    fun onRuntimeReady(totalPagesInChapter: Int) {
        val s = _state.value
        val safeTotal = totalPagesInChapter.coerceAtLeast(1)
        _state.value = s.copy(totalPagesInChapter = safeTotal, isLoading = false)
        if (bridge.supportsSinglePageHost) {
            return
        }
        val spineId = s.epubPackage?.spine?.getOrNull(s.currentSpineIndex)?.idref.orEmpty()
        bridge.applyConfig(s.renderConfig, s.currentSpineIndex, spineId)
        bridge.restoreHighlights(s.highlights)

        val pendingFrag = pendingTargetFragment
        val pendingCfi = pendingTargetCfi
        if (pendingFrag != null) {
            pendingTargetFragment = null
            pendingTargetCfi = null
            bridge.goToFragment(pendingFrag)
        } else if (pendingCfi != null) {
            pendingTargetCfi = null
            bridge.goToCfi(pendingCfi)
        } else if (pendingJumpToLastPage) {
            pendingJumpToLastPage = false
            val lastPage = safeTotal - 1
            _state.value = _state.value.copy(pageInChapter = lastPage)
            bridge.scrollToLastPage()
        }
    }

    fun onLocationChanged(
        epubCfi: String,
        pageInChapter: Int,
        totalPagesInChapter: Int,
        progressInChapter: Double,
        anchorText: String,
    ) {
        val s = _state.value
        val safeCfi = if (EpubCfi.parse(epubCfi).valid || epubCfi.startsWith("epubcfi(")) epubCfi else s.currentCfi
        _state.value = s.copy(
            currentCfi = safeCfi,
            pageInChapter = pageInChapter.coerceAtLeast(0),
            totalPagesInChapter = totalPagesInChapter.coerceAtLeast(1),
        )
        emitLocator(safeCfi, progressInChapter.coerceIn(0.0, 1.0), anchorText.ifEmpty { null })
    }

    fun onHighlightCreated(startCfi: String, endCfi: String, selectedText: String, color: String = "#FFE082"): HighlightRecord {
        val s = _state.value
        val activeFormat = s.book?.format ?: BookFormat.EPUB
        val record = HighlightRecord(
            id = "hl-${System.currentTimeMillis()}-${s.highlights.size}",
            createdAt = System.currentTimeMillis(),
            color = color,
            quote = selectedText,
            locator = Locator(
                format = activeFormat,
                progressRatio = _currentLocator.value?.progressRatio ?: 0.0,
                chapterIndex = s.currentSpineIndex,
                chapterTitle = s.currentChapterTitle,
                epubCfi = startCfi,
            ),
            endLocator = Locator(
                format = activeFormat,
                progressRatio = _currentLocator.value?.progressRatio ?: 0.0,
                chapterIndex = s.currentSpineIndex,
                chapterTitle = s.currentChapterTitle,
                epubCfi = endCfi,
            ),
        )
        val updated = s.highlights + record
        _state.value = s.copy(highlights = updated)
        bridge.restoreHighlights(updated)
        return record
    }

    fun restoreHighlights(highlights: List<HighlightRecord>) {
        _state.value = _state.value.copy(highlights = highlights)
        bridge.restoreHighlights(highlights)
    }

    override suspend fun close() {
        pendingTargetCfi = null
        pendingTargetFragment = null
        pendingJumpToLastPage = false
        isHostShellReady = false
        pendingHostOpen = false
        initialHostLocation = null
        _currentLocator.value = null
        _state.value = EpubReaderState(renderConfig = _state.value.renderConfig)
    }

    private fun loadSpineChapter(spineIndex: Int) {
        val s = _state.value
        val pkg = s.epubPackage
        val spineItem = pkg?.spine?.getOrNull(spineIndex)
        val title = resolveChapterTitle(pkg, spineIndex, null)
        val cfi = pendingTargetCfi ?: EpubCfi.build(spineIndex, listOf(4, 2), 0, spineItem?.idref)

        _state.value = s.copy(
            currentSpineIndex = spineIndex,
            currentChapterTitle = title,
            pageInChapter = 0,
            currentCfi = cfi,
        )
        if (spineItem != null) {
            bridge.loadChapterUrl(buildVirtualUrl(spineItem.href), spineItem.index, spineItem.idref)
        }
        emitLocator(cfi, progressInChapter = 0.0)
    }

    private fun isValidHostCfi(cfi: String?): Boolean {
        if (cfi.isNullOrBlank()) return false
        if (EpubCfi.parse(cfi).valid) return true
        val trimmed = cfi.trim()
        return trimmed.startsWith("epubcfi(") && trimmed.endsWith(")") && trimmed.contains("!")
    }

    private fun extractSpineIndexFromHostCfi(cfi: String?): Int {
        val strictIdx = EpubCfi.extractSpineIndex(cfi)
        if (strictIdx >= 0) return strictIdx
        if (cfi.isNullOrBlank()) return -1
        val match = HOST_CFI_SPINE_REGEX.find(cfi.trim()) ?: return -1
        val step = match.groupValues[1].toIntOrNull() ?: return -1
        return if (step >= 2 && step % 2 == 0) step / 2 - 1 else -1
    }

    private fun resolveChapterTitle(pkg: EpubPackage?, spineIndex: Int, fallback: String?): String {
        val tocHit = pkg?.toc?.firstOrNull { it.spineIndex == spineIndex }?.title
        if (!tocHit.isNullOrBlank()) return tocHit
        if (!fallback.isNullOrBlank()) return fallback
        return "第 ${spineIndex + 1} 章"
    }

    private fun emitLocator(
        cfi: String,
        progressInChapter: Double,
        anchorText: String? = null,
        explicitOverallRatio: Double? = null,
    ) {
        val s = _state.value
        val totalSpine = (s.epubPackage?.spine?.size ?: s.book?.totalChapters ?: 1).coerceAtLeast(1)
        val overall = (explicitOverallRatio ?: ((s.currentSpineIndex + progressInChapter) / totalSpine.toDouble()))
            .coerceIn(0.0, 1.0)
        _currentLocator.value = Locator(
            format = s.book?.format ?: BookFormat.EPUB,
            progressRatio = overall,
            chapterIndex = s.currentSpineIndex,
            chapterTitle = s.currentChapterTitle,
            anchorText = anchorText,
            epubCfi = cfi,
        )
    }

    companion object {
        private val HOST_CFI_SPINE_REGEX = Regex("^epubcfi\\(/6/(\\d+)(?:\\[[^\\]]+\\])?!")
        const val VIRTUAL_ORIGIN: String = "https://epub.omnireader.local"
        const val RUNTIME_SCRIPT_PATH: String = "/__omni__/omni-epub-runtime.js"
        const val READER_SHELL_PATH: String = "/__omni__/reader.html"
        const val READER_SHELL_URL: String = "$VIRTUAL_ORIGIN$READER_SHELL_PATH"
        const val BOOK_MOUNT_URL: String = "$VIRTUAL_ORIGIN/book/"

        fun buildVirtualUrl(entryHref: String): String =
            "$VIRTUAL_ORIGIN/${entryHref.trimStart('/')}"
    }
}
