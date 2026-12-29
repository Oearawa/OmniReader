package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.activity.result.ActivityResultLauncher
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.ui.Modifier
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.formatAnnotationsMarkdown
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.engine.reader.epub.EpubCfi
import com.omnireader.engine.reader.epub.EpubCustomThemeColors
import com.omnireader.engine.reader.epub.EpubReaderState
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.EpubRenderConfig
import com.omnireader.engine.reader.epub.EpubTextExtractor
import com.omnireader.engine.reader.epub.EpubTheme
import com.omnireader.engine.reader.epub.EpubTocItem
import com.omnireader.engine.reader.txt.BookSearchHit
import com.omnireader.engine.reader.txt.ChapterContentSource
import com.omnireader.engine.reader.txt.TxtReaderState
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.feature.ui.tts.TtsChapterPayload
import com.omnireader.feature.ui.tts.TtsChapterProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import kotlin.math.roundToInt

/**
 * Dependencies and mutable UI state passed from [EpubReaderScreen] to [EpubReaderHudHost].
 * Grouping these keeps [EpubReaderScreen] well below Dalvik/R8's 256-register threshold.
 */
internal class EpubReaderHudDeps(
    val context: Context,
    val scope: CoroutineScope,
    val book: Book,
    val bookFingerprint: String,
    val engine: EpubReaderEngine,
    val state: EpubReaderState,
    val locator: Locator?,
    val purifiedEngine: TxtReaderEngine,
    val purifiedState: TxtReaderState,
    val purifiedLocator: Locator?,
    val purifiedOffscreenCache: AndroidTxtOffscreenSlotCache,
    val purifiedViewRef: NativePageTurnView?,
    val extractedDir: File?,
    val activePurifiedSource: ChapterContentSource?,
    val persistenceCoordinator: AppStatePersistenceCoordinator?,
    val fontManager: AndroidCustomFontManager,
    val fontImportLauncher: ActivityResultLauncher<Array<String>>,
    val activeSpineIdx: Int,
    val activeChapterTitle: String,
    val activeProgressRatio: Double,
    val activePageIndicatorText: String,
    val spineCount: Int,
    val resolvedEpubColors: ResolvedTxtThemeColors,
    val dualColumnMode: String = "auto",
    val canUseDualColumn: Boolean,
    val epubTocItems: List<EpubTocItem>,
    val hudTocItems: List<ReaderHudTocItem>,
    val customThemes: List<CustomThemeRecord>,
    val showHudState: MutableState<Boolean>,
    val activeSheetState: MutableState<ReaderHudSheet>,
    val lastDayThemeWireState: MutableState<String>,
    val windowBrightnessState: MutableState<Float>,
    val hasUserNavigatedState: MutableState<Boolean>,
    val customFontsState: MutableState<List<CustomFontRecord>>,
    val bookmarksState: MutableState<List<BookBookmarkRecord>>,
    val highlightNotesState: MutableState<List<HighlightNoteRecord>>,
    val annotationRevisionState: MutableState<Int>,
    val editingHighlightTargetState: MutableState<HighlightNoteRecord?>,
    val searchQueryState: MutableState<String>,
    val searchSeqState: MutableState<Int>,
    val searchResultsState: MutableState<List<BookSearchHit>>,
    val isSearchingState: MutableState<Boolean>,
    val hasSearchedState: MutableState<Boolean>,
    val searchPulseChapterState: MutableState<Int>,
    val searchPulseRangeState: MutableState<IntRange?>,
    val markdownPreviewState: MutableState<String?>,
    val toLegacyHighlights: (List<HighlightNoteRecord>) -> List<HighlightRecord>,
    val readerSettings: com.omnireader.core.model.ReaderSettings = com.omnireader.core.model.ReaderSettings(),
    val onUpdateReaderSettings: (com.omnireader.core.model.ReaderSettings) -> Unit = {},
    val applyAndPersistConfig: (EpubRenderConfig, String?) -> Unit,
    val showNoticeHint: (String) -> Unit,
    val onUpsertCustomTheme: ((CustomThemeRecord) -> Unit)?,
    val onDeleteCustomTheme: ((String) -> Unit)?,
    val onOpenReplaceRulesClick: (() -> Unit)?,
    val onStartTts: (
        startChapterIndex: Int,
        chapterTitle: String,
        chapterText: String,
        startCharOffset: Int,
        provider: TtsChapterProvider,
    ) -> Unit,
    val onBack: () -> Unit,
    val onRecordJumpOrigin: (String) -> Unit = {},
)

@Composable
internal fun EpubReaderHudHost(deps: EpubReaderHudDeps) {
    val state = deps.state
    val purifiedState = deps.purifiedState
    val purifiedEngine = deps.purifiedEngine
    val engine = deps.engine
    val scope = deps.scope
    val featureModules = deps.readerSettings.featureModules

    WeReadReaderHudOverlay(
        showHud = deps.showHudState.value,
        activeSheet = deps.activeSheetState.value,
        onSelectSheet = { deps.activeSheetState.value = it },
        onDismissHud = {
            deps.activeSheetState.value = ReaderHudSheet.NONE
            deps.showHudState.value = false
        },
        onBack = deps.onBack,
        bookTitle = deps.book.title,
        chapterTitle = deps.activeChapterTitle,
        progressRatio = deps.activeProgressRatio,
        pageIndicatorText = deps.activePageIndicatorText,
        activeThemeWire = state.renderConfig.themeWire.ifBlank { state.renderConfig.theme.wireValue },
        customThemes = deps.customThemes,
        onUpsertCustomTheme = deps.onUpsertCustomTheme,
        onDeleteCustomTheme = deps.onDeleteCustomTheme,
        onSelectThemeWire = { wire ->
            val matched = resolveActiveCustomTheme(wire, deps.customThemes)
            val targetIsDark = wire == "dark" || (matched?.isDark == true)
            if (!targetIsDark) deps.lastDayThemeWireState.value = wire
            val theme = if (matched != null) {
                if (matched.isDark) EpubTheme.DARK else EpubTheme.SEPIA
            } else {
                EpubTheme.entries.firstOrNull { it.wireValue == wire } ?: EpubTheme.SEPIA
            }
            val colors = matched?.let {
                EpubCustomThemeColors(
                    background = it.backgroundHex,
                    text = it.textHex,
                    secondary = it.secondaryTextHex,
                    accent = it.accentHex,
                    isDark = it.isDark,
                )
            }
            deps.purifiedOffscreenCache.setCustomTheme(matched)
            val latestCfg = engine.state.value.renderConfig
            deps.applyAndPersistConfig(
                latestCfg.copy(
                    theme = theme,
                    themeWire = if (matched != null) "custom:${matched.themeId}" else theme.wireValue,
                    customThemeColors = colors,
                ),
                null,
            )
        },
        onToggleDayNight = {
            val latestCfg = engine.state.value.renderConfig
            val curWire = latestCfg.themeWire.ifBlank { latestCfg.theme.wireValue }
            val nextWire = if (deps.resolvedEpubColors.isDark) {
                deps.lastDayThemeWireState.value.takeIf { it != "dark" } ?: "sepia"
            } else {
                deps.lastDayThemeWireState.value = curWire
                "dark"
            }
            val matched = resolveActiveCustomTheme(nextWire, deps.customThemes)
            val theme = if (matched != null) {
                if (matched.isDark) EpubTheme.DARK else EpubTheme.SEPIA
            } else {
                EpubTheme.entries.firstOrNull { it.wireValue == nextWire } ?: EpubTheme.SEPIA
            }
            val colors = matched?.let {
                EpubCustomThemeColors(
                    background = it.backgroundHex,
                    text = it.textHex,
                    secondary = it.secondaryTextHex,
                    accent = it.accentHex,
                    isDark = it.isDark,
                )
            }
            deps.purifiedOffscreenCache.setCustomTheme(matched)
            deps.applyAndPersistConfig(
                latestCfg.copy(
                    theme = theme,
                    themeWire = if (matched != null) "custom:${matched.themeId}" else theme.wireValue,
                    customThemeColors = colors,
                ),
                null,
            )
        },
        windowBrightness = deps.windowBrightnessState.value,
        onBrightnessChange = { b ->
            val clamped = b.coerceIn(0.1f, 1.0f)
            deps.windowBrightnessState.value = clamped
            setWindowBrightness(deps.context, clamped)
        },
        fontSizePx = state.renderConfig.fontSizePx,
        onFontSizeChange = { nextSize ->
            deps.applyAndPersistConfig(state.renderConfig.copy(fontSizePx = nextSize.coerceIn(12, 36)), null)
        },
        horizontalMarginDp = state.renderConfig.marginPx,
        onHorizontalMarginChange = { nextMargin ->
            deps.applyAndPersistConfig(state.renderConfig.copy(marginPx = nextMargin.coerceIn(12, 40)), null)
        },
        lineHeightMultiplier = state.renderConfig.lineHeight,
        onLineHeightChange = { nextLh ->
            deps.applyAndPersistConfig(state.renderConfig.copy(lineHeight = nextLh.coerceIn(1.2, 2.4)), null)
        },
        paragraphSpacingEm = state.renderConfig.paragraphSpacingEm,
        onParagraphSpacingChange = { nextPs ->
            deps.applyAndPersistConfig(state.renderConfig.copy(paragraphSpacingEm = nextPs.coerceIn(0.2, 1.2)), null)
        },
        firstLineIndent = state.renderConfig.firstLineIndent,
        onFirstLineIndentChange = { nextIndent ->
            deps.applyAndPersistConfig(state.renderConfig.copy(firstLineIndent = nextIndent), null)
        },
        fontFamilyWire = state.renderConfig.fontFamily,
        customFonts = deps.customFontsState.value,
        onFontFamilyChange = { nextFamily ->
            deps.applyAndPersistConfig(state.renderConfig.copy(fontFamily = nextFamily), null)
        },
        onImportCustomFontClick = if (featureModules.statsAndCustomStylingEnabled) {
            {
                deps.fontImportLauncher.launch(arrayOf("*/*"))
            }
        } else {
            null
        },
        onDeleteCustomFont = if (featureModules.statsAndCustomStylingEnabled) {
            { fontId ->
                scope.launch {
                    deps.fontManager.deleteFont(fontId)
                    deps.customFontsState.value = deps.fontManager.listFonts()
                    if (state.renderConfig.fontFamily == "custom:$fontId") {
                        deps.applyAndPersistConfig(state.renderConfig.copy(fontFamily = "system"), null)
                    }
                }
            }
        } else {
            null
        },
        supportsEditorialTypography = true,
        columnCount = state.renderConfig.columnCount,
        dualColumnMode = deps.dualColumnMode,
        canUseDualColumn = deps.canUseDualColumn,
        onSelectColumnCount = { cols ->
            val nextMode = when (cols) {
                2 -> "double"
                1 -> "single"
                else -> "auto"
            }
            deps.applyAndPersistConfig(
                state.renderConfig.copy(columnCount = if (cols == 0) state.renderConfig.columnCount else cols),
                nextMode,
            )
        },
        pageTurnLabel = when (state.renderConfig.pageTurnMode) {
            "simulation" -> "仿真"
            "scroll" -> "滚动"
            "none" -> "无动画"
            else -> "平移"
        },
        pageTurnOptions = listOf(
            ReaderHudPageTurnOption("slide", "平移", state.renderConfig.pageTurnMode == "slide" || state.renderConfig.pageTurnMode == "cover"),
            ReaderHudPageTurnOption("simulation", "仿真", state.renderConfig.pageTurnMode == "simulation"),
            ReaderHudPageTurnOption("scroll", "滚动", state.renderConfig.pageTurnMode == "scroll"),
            ReaderHudPageTurnOption("none", "无动画", state.renderConfig.pageTurnMode == "none"),
        ),
        onSelectPageTurnOption = { wire ->
            val nextFlow = if (wire == "scroll") "scrolled" else "paginated"
            val nextAnim = wire != "none"
            deps.purifiedViewRef?.resetScrollOffset()
            deps.applyAndPersistConfig(
                state.renderConfig.copy(
                    pageTurnMode = wire,
                    flow = nextFlow,
                    animated = nextAnim,
                ),
                null,
            )
        },
        tocItems = deps.hudTocItems,
        onSelectTocIndex = { idx ->
            val item = deps.epubTocItems.getOrNull(idx) ?: return@WeReadReaderHudOverlay
            if (item.spineIndex != deps.activeSpineIdx || !item.fragment.isNullOrBlank()) {
                deps.onRecordJumpOrigin("目录")
            }
            deps.activeSheetState.value = ReaderHudSheet.NONE
            deps.showHudState.value = false
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch {
                    val anchorOffset = if (!item.fragment.isNullOrBlank()) {
                        resolveEpubChapterAnchorOffset(
                            book = deps.book,
                            pkg = state.epubPackage,
                            localExtractedDir = deps.extractedDir,
                            spineIndex = item.spineIndex,
                            fragment = item.fragment,
                        )
                    } else {
                        0
                    }
                    purifiedEngine.goToChapter(item.spineIndex, anchorOffset)
                }
            }
        },
        highlights = state.highlights,
        onSelectHighlight = { hl ->
            deps.onRecordJumpOrigin("笔记")
            deps.activeSheetState.value = ReaderHudSheet.NONE
            deps.showHudState.value = false
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch { purifiedEngine.goTo(hl.locator) }
            }
        },
        onCreateHighlight = null,
        isCurrentPageBookmarked = hasBookmarkOnSpread(
            bookmarks = deps.bookmarksState.value,
            chapterIndex = deps.activeSpineIdx,
            snapshot = purifiedState.frameSlots.current,
            cfi = null,
        ),
        onToggleBookmark = {
            val now = System.currentTimeMillis()
            val curPage = purifiedState.activePages.firstOrNull()
            val charOff = curPage?.startCharOffset ?: (deps.purifiedLocator?.charOffset ?: 0)
            val pageStart = curPage?.startCharOffset ?: charOff
            val pageEnd = purifiedState.activePages.lastOrNull()?.endCharOffset ?: (pageStart + 200)
            val excerpt = curPage?.lines?.take(2)?.joinToString("") { it.text }?.trim().orEmpty()
            val bmCfi: String? = null
            val pc = deps.persistenceCoordinator
            scope.launch {
                val added = if (pc != null) {
                    val res = pc.toggleBookmark(
                        bookId = deps.book.bookId,
                        bookFingerprint = deps.bookFingerprint,
                        chapterIndex = deps.activeSpineIdx,
                        chapterTitle = deps.activeChapterTitle,
                        charOffset = charOff,
                        cfi = bmCfi,
                        excerpt = excerpt,
                        pageStartCharOffset = pageStart,
                        pageEndCharOffset = pageEnd,
                        nowMs = now,
                    )
                    deps.bookmarksState.value = pc.loadBookmarks(deps.book.bookId)
                    res
                } else {
                    val currentList = deps.bookmarksState.value
                    val existing = currentList.firstOrNull {
                        !it.deleted && it.chapterIndex == deps.activeSpineIdx && it.charOffset in pageStart..pageEnd
                    }
                    if (existing != null) {
                        deps.bookmarksState.value = currentList.filterNot { it.id == existing.id }
                        false
                    } else {
                        deps.bookmarksState.value = currentList + BookBookmarkRecord(
                            id = "bm-$now",
                            bookId = deps.book.bookId,
                            bookFingerprint = deps.bookFingerprint,
                            chapterIndex = deps.activeSpineIdx,
                            chapterTitle = deps.activeChapterTitle,
                            charOffset = charOff.coerceAtLeast(0),
                            cfi = bmCfi,
                            excerpt = excerpt,
                            createdAt = now,
                            updatedAt = now,
                            deleted = false,
                        )
                        true
                    }
                }
                deps.showNoticeHint(if (added) "已添加书签" else "已移除书签")
            }
        },
        bookmarks = deps.bookmarksState.value,
        onSelectBookmark = { bm ->
            deps.onRecordJumpOrigin("书签")
            deps.activeSheetState.value = ReaderHudSheet.NONE
            deps.showHudState.value = false
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch { purifiedEngine.goToChapter(bm.chapterIndex, bm.charOffset) }
            }
        },
        onDeleteBookmark = { bm ->
            val pc = deps.persistenceCoordinator
            scope.launch {
                val now = System.currentTimeMillis()
                if (pc != null) {
                    pc.deleteBookmark(bm.id, now)
                    deps.bookmarksState.value = pc.loadBookmarks(deps.book.bookId)
                } else {
                    deps.bookmarksState.value = deps.bookmarksState.value.filterNot { it.id == bm.id }
                }
            }
        },
        highlightNotes = deps.highlightNotesState.value,
        onSelectHighlightNote = { hl ->
            deps.onRecordJumpOrigin("笔记")
            deps.activeSheetState.value = ReaderHudSheet.NONE
            deps.showHudState.value = false
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch { purifiedEngine.goToChapter(hl.chapterIndex, hl.startCharOffset) }
            }
        },
        onEditHighlightNote = { hl ->
            deps.editingHighlightTargetState.value = hl
        },
        onDeleteHighlightNote = { hl ->
            val pc = deps.persistenceCoordinator
            scope.launch {
                val now = System.currentTimeMillis()
                if (pc != null) {
                    pc.deleteHighlight(hl.id, now)
                    deps.highlightNotesState.value = pc.loadHighlights(deps.book.bookId)
                } else {
                    deps.highlightNotesState.value = deps.highlightNotesState.value.filterNot { it.id == hl.id }
                }
                deps.annotationRevisionState.value++
                val legacy = deps.toLegacyHighlights(deps.highlightNotesState.value)
                engine.restoreHighlights(legacy)
            }
        },
        onExportAnnotationsMarkdown = {
            val md = formatAnnotationsMarkdown(deps.book.title, deps.highlightNotesState.value, deps.bookmarksState.value)
            copyTextToClipboard(deps.context, "${deps.book.title} 笔记", md)
            deps.markdownPreviewState.value = md
        },
        supportsSearch = purifiedState.chapters.isNotEmpty(),
        searchQuery = deps.searchQueryState.value,
        onSearchQueryChange = { nextQ ->
            deps.searchQueryState.value = nextQ
            if (nextQ.isBlank()) {
                deps.searchSeqState.value++
                deps.searchResultsState.value = emptyList()
                deps.hasSearchedState.value = false
                deps.isSearchingState.value = false
            }
        },
        onExecuteSearch = { queryToRun ->
            val mySeq = ++deps.searchSeqState.value
            if (queryToRun.isBlank()) {
                deps.searchResultsState.value = emptyList()
                deps.hasSearchedState.value = false
                deps.isSearchingState.value = false
            } else {
                deps.isSearchingState.value = true
                deps.hasSearchedState.value = true
                scope.launch {
                    val hits = purifiedEngine.searchInBook(queryToRun, limit = 500) { deps.searchSeqState.value != mySeq }
                    if (deps.searchSeqState.value == mySeq) {
                        deps.searchResultsState.value = hits
                        deps.isSearchingState.value = false
                    }
                }
            }
        },
        searchResults = deps.searchResultsState.value,
        isSearching = deps.isSearchingState.value,
        hasSearched = deps.hasSearchedState.value,
        onSelectSearchHit = { hit ->
            deps.onRecordJumpOrigin("搜索")
            deps.activeSheetState.value = ReaderHudSheet.NONE
            deps.showHudState.value = false
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch {
                    purifiedEngine.goToChapter(hit.chapterIndex, hit.charOffset)
                    deps.searchPulseChapterState.value = hit.chapterIndex
                    deps.searchPulseRangeState.value = hit.charOffset until (hit.charOffset + hit.matchLength.coerceAtLeast(1))
                    deps.annotationRevisionState.value++
                }
            }
        },
        onSwitchSourceClick = null,
        onOpenReplaceRulesClick = deps.onOpenReplaceRulesClick?.let { cb ->
            {
                deps.activeSheetState.value = ReaderHudSheet.NONE
                deps.showHudState.value = false
                cb()
            }
        },
        onPrevChapter = {
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch {
                    purifiedEngine.goToChapter((purifiedState.currentChapterIndex - 1).coerceAtLeast(0))
                }
            }
        },
        onNextChapter = {
            deps.hasUserNavigatedState.value = true
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch {
                    purifiedEngine.goToChapter(
                        (purifiedState.currentChapterIndex + 1).coerceAtMost(purifiedState.chapters.lastIndex.coerceAtLeast(0)),
                    )
                }
            }
        },
        canPrevChapter = deps.activeSpineIdx > 0,
        canNextChapter = deps.activeSpineIdx + 1 < deps.spineCount,
        onScrubProgressFraction = { frac ->
            deps.hasUserNavigatedState.value = true
            val targetSpine = (frac * (deps.spineCount - 1)).roundToInt().coerceIn(0, deps.spineCount - 1)
            if (kotlin.math.abs(targetSpine - deps.activeSpineIdx) >= 1) {
                deps.onRecordJumpOrigin("进度")
            }
            if (purifiedState.chapters.isNotEmpty()) {
                deps.purifiedOffscreenCache.invalidateAll()
                deps.purifiedViewRef?.resetScrollOffset()
                scope.launch {
                    val targetOffset = if (frac >= 0.995f && targetSpine >= deps.spineCount - 1) Int.MAX_VALUE else 0
                    purifiedEngine.goToChapter(targetSpine, charOffset = targetOffset)
                }
            }
        },
        autoTurnIntervalSec = deps.readerSettings.autoTurnIntervalSec,
        onAutoTurnIntervalChange = { sec ->
            deps.onUpdateReaderSettings(deps.readerSettings.copy(autoTurnIntervalSec = sec))
        },
        onStartTtsClick = if (featureModules.ttsEnabled) {
            {
                val dir = deps.extractedDir
                val spineIndex = deps.activeSpineIdx
                val pkg = state.epubPackage
                val fallbackTitle = deps.activeChapterTitle
                val provider = TtsChapterProvider { targetIdx ->
                    if (purifiedState.chapters.isNotEmpty()) {
                        val title = purifiedState.chapters.getOrNull(targetIdx)?.title ?: "第 ${targetIdx + 1} 节"
                        val text = purifiedEngine.loadChapterText(targetIdx) ?: return@TtsChapterProvider null
                        return@TtsChapterProvider TtsChapterPayload(
                            chapterIndex = targetIdx,
                            chapterTitle = title,
                            chapterText = text,
                        )
                    }
                    val spineItem = pkg?.spine?.getOrNull(targetIdx) ?: return@TtsChapterProvider null
                    val rawHtml = withContext(Dispatchers.IO) {
                        val fromCache = dir?.let { d ->
                            EpubExtractedCache.resolveRawBookEntry(d, spineItem.href).file
                                ?.takeIf { it.isFile }
                                ?.readText(Charsets.UTF_8)
                        }
                        fromCache ?: deps.book.localPath?.let { path ->
                            runCatching {
                                java.util.zip.ZipFile(File(path)).use { zf ->
                                    val entry = zf.getEntry(spineItem.href.trimStart('/')) ?: return@use null
                                    zf.getInputStream(entry).bufferedReader(Charsets.UTF_8).readText()
                                }
                            }.getOrNull()
                        }
                    } ?: return@TtsChapterProvider null
                    val text = EpubTextExtractor.extractPlainText(rawHtml)
                    val title = pkg.toc.firstOrNull { it.spineIndex == targetIdx }?.title
                        ?.takeIf { it.isNotBlank() }
                        ?: "第 ${targetIdx + 1} 章"
                    TtsChapterPayload(
                        chapterIndex = targetIdx,
                        chapterTitle = title,
                        chapterText = text,
                    )
                }
                deps.activeSheetState.value = ReaderHudSheet.NONE
                deps.showHudState.value = false
                scope.launch {
                    val payload = provider.loadChapter(spineIndex)
                    deps.onStartTts(
                        spineIndex,
                        payload?.chapterTitle ?: fallbackTitle,
                        payload?.chapterText.orEmpty(),
                        deps.purifiedLocator?.charOffset ?: 0,
                        provider,
                    )
                }
            }
        } else {
            null
        },
        modifier = Modifier.fillMaxSize(),
    )
}
