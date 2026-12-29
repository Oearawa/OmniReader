package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.activity.result.ActivityResultLauncher
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.formatAnnotationsMarkdown
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.engine.reader.txt.BookSearchHit
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TxtReaderState
import com.omnireader.feature.ui.tts.TtsChapterPayload
import com.omnireader.feature.ui.tts.TtsChapterProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/**
 * Dependencies and state accessors passed from [TxtReaderScreen] to [TxtReaderHudHost].
 * Splitting the HUD wiring reduces Dalvik/R8 register pressure in [TxtReaderScreen].
 */
internal class TxtReaderHudDeps(
    val context: Context,
    val scope: CoroutineScope,
    val book: Book,
    val bookFingerprint: String,
    val engine: TxtReaderEngine,
    val state: TxtReaderState,
    val locator: Locator?,
    val offscreenCache: AndroidTxtOffscreenSlotCache,
    val pageTurnViewRef: NativePageTurnView?,
    val persistenceCoordinator: AppStatePersistenceCoordinator?,
    val fontManager: AndroidCustomFontManager,
    val fontImportLauncher: ActivityResultLauncher<Array<String>>,
    val currentSettings: ReaderSettings,
    val themePalette: TxtThemePalette,
    val activeCustomTheme: CustomThemeRecord?,
    val resolvedTxtColors: ResolvedTxtThemeColors,
    val customThemes: List<CustomThemeRecord>,
    val targetColumnCount: Int,
    val canUseDualColumn: Boolean,
    val pageTurnMode: PageTurnMode,
    val showHud: Boolean,
    val activeSheet: ReaderHudSheet,
    val isBookInShelf: Boolean,
    val lastDayThemeWire: String,
    val windowBrightness: Float,
    val customFonts: List<CustomFontRecord>,
    val bookmarks: List<BookBookmarkRecord>,
    val highlightNotes: List<HighlightNoteRecord>,
    val searchQuery: String,
    val searchResults: List<BookSearchHit>,
    val isSearching: Boolean,
    val hasSearched: Boolean,
    val selectedCharsetOverride: String,
    val onShowHudChange: (Boolean) -> Unit,
    val onActiveSheetChange: (ReaderHudSheet) -> Unit,
    val onIsBookInShelfChange: (Boolean) -> Unit,
    val onThemePaletteChange: (TxtThemePalette) -> Unit,
    val onLastDayThemeWireChange: (String) -> Unit,
    val onWindowBrightnessChange: (Float) -> Unit,
    val onCustomFontsChange: (List<CustomFontRecord>) -> Unit,
    val onPageTurnModeChange: (PageTurnMode) -> Unit,
    val onChapterErrorChange: (String?) -> Unit,
    val onBoundaryNoticeChange: (String?) -> Unit,
    val onBookmarksChange: (List<BookBookmarkRecord>) -> Unit,
    val onHighlightNotesChange: (List<HighlightNoteRecord>) -> Unit,
    val onBumpAnnotationRevision: () -> Unit,
    val onEditingHighlightTargetChange: (HighlightNoteRecord?) -> Unit,
    val onMarkdownPreviewChange: (String?) -> Unit,
    val onSearchQueryChange: (String) -> Unit,
    val getSearchSeq: () -> Int,
    val bumpSearchSeq: () -> Int,
    val onSearchResultsChange: (List<BookSearchHit>) -> Unit,
    val onIsSearchingChange: (Boolean) -> Unit,
    val onHasSearchedChange: (Boolean) -> Unit,
    val onSearchPulseChange: (chapter: Int, range: IntRange?) -> Unit,
    val onSelectedCharsetOverrideChange: (String) -> Unit,
    val onBookMetadataUpdated: (Book) -> Unit = {},
    val persistSettingsUpdate: (ReaderSettings) -> Unit,
    val showBoundaryHint: (String) -> Unit,
    val handleRequestBack: () -> Unit,
    val onPromoteToBookshelf: () -> Unit,
    val onUpsertCustomTheme: ((CustomThemeRecord) -> Unit)?,
    val onDeleteCustomTheme: ((String) -> Unit)?,
    val onOpenReplaceRulesClick: (() -> Unit)?,
    val onStartTts: (
        chapterIndex: Int,
        chapterTitle: String,
        chapterText: String,
        charOffset: Int,
        provider: TtsChapterProvider,
    ) -> Unit,
    val onRecordJumpOrigin: (String) -> Unit = {},
)

@Composable
internal fun TxtReaderHudHost(deps: TxtReaderHudDeps) {
    val state = deps.state
    val book = deps.book
    val featureModules = deps.currentSettings.featureModules
    val txtTocItems = remember(
        state.chapters,
        state.currentChapterIndex,
    ) {
        state.chapters.map { ch ->
            ReaderHudTocItem(
                id = ch.chapterIndex.toString(),
                title = ch.title,
                isCurrent = ch.chapterIndex == state.currentChapterIndex,
                isCached = false,
                isVolume = false,
            )
        }
    }
    val txtPageTurnOptions = remember(deps.pageTurnMode) {
        PageTurnMode.entries.map { mode ->
            ReaderHudPageTurnOption(
                wireValue = mode.wireValue,
                label = mode.label,
                selected = mode == deps.pageTurnMode,
            )
        }
    }
    val totalChapterCount = state.chapters.size.coerceAtLeast(1)
    val txtProgressRatio = deps.locator?.progressRatio ?: if (totalChapterCount > 1) {
        state.currentChapterIndex.toDouble() / (totalChapterCount - 1).toDouble()
    } else {
        0.0
    }

    WeReadReaderHudOverlay(
        showHud = deps.showHud,
        activeSheet = deps.activeSheet,
        onSelectSheet = deps.onActiveSheetChange,
        onDismissHud = {
            deps.onActiveSheetChange(ReaderHudSheet.NONE)
            deps.onShowHudChange(false)
        },
        onBack = deps.handleRequestBack,
        showAddToBookshelfAction = book.format == BookFormat.WEB && !deps.isBookInShelf,
        onAddToBookshelfClick = {
            deps.onIsBookInShelfChange(true)
            deps.onPromoteToBookshelf()
            deps.showBoundaryHint("已加入书架")
        },
        bookTitle = book.title,
        chapterTitle = state.currentChapterTitle,
        progressRatio = txtProgressRatio,
        pageIndicatorText = "第 ${state.currentSpreadNumber}/${state.totalSpreads} 页",
        activeThemeWire = if (deps.activeCustomTheme != null) {
            "custom:${deps.activeCustomTheme.themeId}"
        } else {
            deps.themePalette.wireValue
        },
        customThemes = deps.customThemes,
        onUpsertCustomTheme = deps.onUpsertCustomTheme,
        onDeleteCustomTheme = deps.onDeleteCustomTheme,
        onSelectThemeWire = { wire ->
            val matchedCustom = resolveActiveCustomTheme(wire, deps.customThemes)
            val targetIsDark = wire == "dark" || (matchedCustom?.isDark == true)
            if (!targetIsDark) deps.onLastDayThemeWireChange(wire)
            deps.onThemePaletteChange(TxtThemePalette.fromWireValue(wire))
            deps.offscreenCache.setCustomTheme(matchedCustom)
            deps.pageTurnViewRef?.invalidate()
            deps.persistSettingsUpdate(deps.currentSettings.copy(theme = wire))
        },
        onToggleDayNight = {
            val curWire = deps.currentSettings.theme
            val curIsDark = deps.resolvedTxtColors.isDark
            val nextWire = if (curIsDark) {
                deps.lastDayThemeWire.takeIf { it != "dark" } ?: "sepia"
            } else {
                deps.onLastDayThemeWireChange(curWire)
                "dark"
            }
            val matchedCustom = resolveActiveCustomTheme(nextWire, deps.customThemes)
            deps.onThemePaletteChange(TxtThemePalette.fromWireValue(nextWire))
            deps.offscreenCache.setCustomTheme(matchedCustom)
            deps.pageTurnViewRef?.invalidate()
            deps.persistSettingsUpdate(deps.currentSettings.copy(theme = nextWire))
        },
        windowBrightness = deps.windowBrightness,
        onBrightnessChange = { b ->
            val clamped = b.coerceIn(0.1f, 1.0f)
            deps.onWindowBrightnessChange(clamped)
            setWindowBrightness(deps.context, clamped)
        },
        fontSizePx = deps.currentSettings.fontSizeSp.roundToInt(),
        onFontSizeChange = { nextSize ->
            deps.persistSettingsUpdate(deps.currentSettings.copy(fontSizeSp = nextSize.toDouble().coerceIn(12.0, 36.0)))
        },
        horizontalMarginDp = (deps.currentSettings.horizontalMarginDp ?: 24.0).roundToInt(),
        onHorizontalMarginChange = { nextMargin ->
            deps.persistSettingsUpdate(deps.currentSettings.copy(horizontalMarginDp = nextMargin.toDouble().coerceIn(12.0, 40.0)))
        },
        lineHeightMultiplier = deps.currentSettings.lineHeightMultiplier,
        onLineHeightChange = { nextLh ->
            deps.persistSettingsUpdate(deps.currentSettings.copy(lineHeightMultiplier = nextLh.coerceIn(1.3, 2.2)))
        },
        paragraphSpacingEm = deps.currentSettings.paragraphSpacingEm,
        onParagraphSpacingChange = { nextPs ->
            val clampedEm = nextPs.coerceIn(0.2, 1.2)
            deps.persistSettingsUpdate(
                deps.currentSettings.copy(
                    paragraphSpacingEm = clampedEm,
                    paragraphSpacingDp = (deps.currentSettings.fontSizeSp * clampedEm).coerceIn(6.0, 32.0),
                ),
            )
        },
        firstLineIndent = deps.currentSettings.firstLineIndent,
        onFirstLineIndentChange = { nextIndent ->
            deps.persistSettingsUpdate(deps.currentSettings.copy(firstLineIndent = nextIndent))
        },
        fontFamilyWire = deps.currentSettings.fontFamily,
        customFonts = deps.customFonts,
        onFontFamilyChange = { nextFamily ->
            deps.persistSettingsUpdate(deps.currentSettings.copy(fontFamily = nextFamily))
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
                deps.scope.launch {
                    deps.fontManager.deleteFont(fontId)
                    deps.onCustomFontsChange(deps.fontManager.listFonts())
                    if (deps.currentSettings.fontFamily == "custom:$fontId") {
                        deps.persistSettingsUpdate(deps.currentSettings.copy(fontFamily = "system"))
                    }
                }
            }
        } else {
            null
        },
        supportsEditorialTypography = true,
        columnCount = deps.targetColumnCount,
        dualColumnMode = deps.currentSettings.dualColumnMode,
        canUseDualColumn = deps.canUseDualColumn,
        onSelectColumnCount = { cols ->
            val nextMode = when (cols) {
                2 -> "double"
                1 -> "single"
                else -> "auto"
            }
            deps.persistSettingsUpdate(deps.currentSettings.copy(dualColumnMode = nextMode))
        },
        pageTurnLabel = deps.pageTurnMode.label,
        pageTurnOptions = txtPageTurnOptions,
        onSelectPageTurnOption = { wire ->
            val mode = PageTurnMode.fromWireValue(wire)
            deps.onPageTurnModeChange(mode)
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.persistSettingsUpdate(deps.currentSettings.copy(pageTurnMode = mode.wireValue))
        },
        tocItems = txtTocItems,
        onSelectTocIndex = { idx ->
            val chapter = state.chapters.getOrNull(idx) ?: return@WeReadReaderHudOverlay
            if (chapter.chapterIndex != state.currentChapterIndex) {
                deps.onRecordJumpOrigin("目录")
            }
            deps.onActiveSheetChange(ReaderHudSheet.NONE)
            deps.onShowHudChange(false)
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.onChapterErrorChange(null)
            deps.scope.launch {
                deps.engine.goToChapter(chapter.chapterIndex)
            }
        },
        highlights = emptyList(),
        onSelectHighlight = {},
        onCreateHighlight = null,
        isCurrentPageBookmarked = hasBookmarkOnSpread(
            bookmarks = deps.bookmarks,
            chapterIndex = state.currentChapterIndex,
            snapshot = state.frameSlots.current,
        ),
        onToggleBookmark = {
            val curPage = state.activePages.firstOrNull()
            val pageStart = curPage?.startCharOffset ?: (deps.locator?.charOffset ?: 0)
            val pageEnd = state.activePages.lastOrNull()?.endCharOffset ?: (pageStart + 200)
            val excerpt = curPage?.lines?.take(2)?.joinToString("") { it.text }?.trim().orEmpty()
            val now = System.currentTimeMillis()
            deps.scope.launch {
                val coordinator = deps.persistenceCoordinator
                val added = if (coordinator != null) {
                    val res = coordinator.toggleBookmark(
                        bookId = book.bookId,
                        bookFingerprint = deps.bookFingerprint,
                        chapterIndex = state.currentChapterIndex,
                        chapterTitle = state.currentChapterTitle,
                        charOffset = pageStart,
                        cfi = null,
                        excerpt = excerpt,
                        pageStartCharOffset = pageStart,
                        pageEndCharOffset = pageEnd,
                        nowMs = now,
                    )
                    deps.onBookmarksChange(coordinator.loadBookmarks(book.bookId))
                    res
                } else {
                    val existing = deps.bookmarks.firstOrNull {
                        !it.deleted && it.chapterIndex == state.currentChapterIndex && it.charOffset in pageStart..pageEnd
                    }
                    if (existing != null) {
                        deps.onBookmarksChange(deps.bookmarks.filterNot { it.id == existing.id })
                        false
                    } else {
                        deps.onBookmarksChange(
                            deps.bookmarks + BookBookmarkRecord(
                                id = "bm-$now",
                                bookId = book.bookId,
                                bookFingerprint = deps.bookFingerprint,
                                chapterIndex = state.currentChapterIndex,
                                chapterTitle = state.currentChapterTitle,
                                charOffset = pageStart.coerceAtLeast(0),
                                cfi = null,
                                excerpt = excerpt,
                                createdAt = now,
                                updatedAt = now,
                                deleted = false,
                            ),
                        )
                        true
                    }
                }
                deps.showBoundaryHint(if (added) "已添加书签" else "已移除书签")
            }
        },
        bookmarks = deps.bookmarks,
        onSelectBookmark = { bm ->
            deps.onRecordJumpOrigin("书签")
            deps.onActiveSheetChange(ReaderHudSheet.NONE)
            deps.onShowHudChange(false)
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.scope.launch {
                deps.engine.goToChapter(bm.chapterIndex, bm.charOffset)
            }
        },
        onDeleteBookmark = { bm ->
            deps.scope.launch {
                val now = System.currentTimeMillis()
                val coordinator = deps.persistenceCoordinator
                if (coordinator != null) {
                    coordinator.deleteBookmark(bm.id, now)
                    deps.onBookmarksChange(coordinator.loadBookmarks(book.bookId))
                } else {
                    deps.onBookmarksChange(deps.bookmarks.filterNot { it.id == bm.id })
                }
            }
        },
        highlightNotes = deps.highlightNotes,
        onSelectHighlightNote = { hl ->
            deps.onRecordJumpOrigin("笔记")
            deps.onActiveSheetChange(ReaderHudSheet.NONE)
            deps.onShowHudChange(false)
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.scope.launch {
                deps.engine.goToChapter(hl.chapterIndex, hl.startCharOffset)
            }
        },
        onEditHighlightNote = { hl ->
            deps.onEditingHighlightTargetChange(hl)
        },
        onDeleteHighlightNote = { hl ->
            deps.scope.launch {
                val now = System.currentTimeMillis()
                val coordinator = deps.persistenceCoordinator
                if (coordinator != null) {
                    coordinator.deleteHighlight(hl.id, now)
                    deps.onHighlightNotesChange(coordinator.loadHighlights(book.bookId))
                } else {
                    deps.onHighlightNotesChange(deps.highlightNotes.filterNot { it.id == hl.id })
                }
                deps.onBumpAnnotationRevision()
            }
        },
        onExportAnnotationsMarkdown = {
            val md = formatAnnotationsMarkdown(book.title, deps.highlightNotes, deps.bookmarks)
            copyTextToClipboard(deps.context, "${book.title} 笔记", md)
            deps.onMarkdownPreviewChange(md)
        },
        supportsSearch = true,
        searchQuery = deps.searchQuery,
        onSearchQueryChange = { nextQ ->
            deps.onSearchQueryChange(nextQ)
            if (nextQ.isBlank()) {
                deps.bumpSearchSeq()
                deps.onSearchResultsChange(emptyList())
                deps.onHasSearchedChange(false)
                deps.onIsSearchingChange(false)
            }
        },
        onExecuteSearch = { queryToRun ->
            val mySeq = deps.bumpSearchSeq()
            if (queryToRun.isBlank()) {
                deps.onSearchResultsChange(emptyList())
                deps.onHasSearchedChange(false)
                deps.onIsSearchingChange(false)
            } else {
                deps.onIsSearchingChange(true)
                deps.onHasSearchedChange(true)
                deps.scope.launch {
                    val hits = deps.engine.searchInBook(queryToRun, limit = 500) { deps.getSearchSeq() != mySeq }
                    if (deps.getSearchSeq() == mySeq) {
                        deps.onSearchResultsChange(hits)
                        deps.onIsSearchingChange(false)
                    }
                }
            }
        },
        searchResults = deps.searchResults,
        isSearching = deps.isSearching,
        hasSearched = deps.hasSearched,
        onSelectSearchHit = { hit ->
            deps.onRecordJumpOrigin("搜索")
            deps.onActiveSheetChange(ReaderHudSheet.NONE)
            deps.onShowHudChange(false)
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.scope.launch {
                deps.engine.goToChapter(hit.chapterIndex, hit.charOffset)
                deps.onSearchPulseChange(
                    hit.chapterIndex,
                    hit.charOffset until (hit.charOffset + hit.matchLength.coerceAtLeast(1)),
                )
                deps.onBumpAnnotationRevision()
            }
        },
        onSwitchSourceClick = null,
        onOpenOnlineCacheClick = null,
        onReloadChapterClick = null,
        onOpenReplaceRulesClick = deps.onOpenReplaceRulesClick?.let { cb ->
            {
                deps.onActiveSheetChange(ReaderHudSheet.NONE)
                deps.onShowHudChange(false)
                cb()
            }
        },
        onPrevChapter = {
            val targetCh = (state.currentChapterIndex - 1).coerceAtLeast(0)
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.onChapterErrorChange(null)
            deps.scope.launch {
                deps.engine.goToChapter(targetCh)
            }
        },
        onNextChapter = {
            val targetCh = (state.currentChapterIndex + 1).coerceAtMost(totalChapterCount - 1)
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.onChapterErrorChange(null)
            deps.scope.launch {
                deps.engine.goToChapter(targetCh)
            }
        },
        canPrevChapter = state.currentChapterIndex > 0,
        canNextChapter = state.currentChapterIndex + 1 < state.chapters.size,
        onScrubProgressFraction = { frac ->
            val targetCh = (frac * (totalChapterCount - 1)).roundToInt().coerceIn(0, totalChapterCount - 1)
            if (kotlin.math.abs(targetCh - state.currentChapterIndex) >= 1) {
                deps.onRecordJumpOrigin("进度")
            }
            deps.offscreenCache.invalidateAll()
            deps.pageTurnViewRef?.resetScrollOffset()
            deps.onChapterErrorChange(null)
            deps.scope.launch {
                val targetOffset = if (frac >= 0.995f && targetCh >= totalChapterCount - 1) Int.MAX_VALUE else 0
                deps.engine.goToChapter(targetCh, charOffset = targetOffset)
            }
        },
        autoTurnIntervalSec = deps.currentSettings.autoTurnIntervalSec,
        onAutoTurnIntervalChange = { sec ->
            deps.persistSettingsUpdate(deps.currentSettings.copy(autoTurnIntervalSec = sec))
        },
        onStartTtsClick = if (featureModules.ttsEnabled) {
            {
                deps.onActiveSheetChange(ReaderHudSheet.NONE)
                deps.onShowHudChange(false)
                val chapters = state.chapters
                val startIdx = state.currentChapterIndex
                val startTitle = state.currentChapterTitle
                val startText = state.currentChapterText
                val offset = deps.locator?.charOffset ?: 0
                val provider = TtsChapterProvider { targetIdx ->
                    val item = chapters.getOrNull(targetIdx) ?: return@TtsChapterProvider null
                    val text = deps.engine.loadChapterText(targetIdx) ?: return@TtsChapterProvider null
                    TtsChapterPayload(
                        chapterIndex = targetIdx,
                        chapterTitle = item.title,
                        chapterText = text,
                    )
                }
                deps.onStartTts(startIdx, startTitle, startText, offset, provider)
            }
        } else {
            null
        },
        currentCharsetName = if (book.format == BookFormat.TXT) {
            deps.selectedCharsetOverride.ifBlank { state.detectedCharsetName }
        } else {
            ""
        },
        onSelectCharset = if (book.format == BookFormat.TXT) {
            { nextCharset ->
                deps.onSelectedCharsetOverrideChange(nextCharset.orEmpty())
                deps.offscreenCache.invalidateAll()
                deps.pageTurnViewRef?.resetScrollOffset()
                deps.scope.launch {
                    deps.engine.reloadWithCharset(nextCharset)
                    val updatedBook = book.copy(charset = nextCharset)
                    deps.onBookMetadataUpdated(updatedBook)
                    withContext(Dispatchers.IO) {
                        deps.persistenceCoordinator?.upsertBook(
                            updatedBook,
                            isManagedCopy = false,
                        )
                    }
                }
            }
        } else {
            null
        },
        modifier = Modifier.fillMaxSize(),
    )
}
