package com.omnireader.feature.ui.reader

import android.content.Context
import android.net.Uri
import androidx.activity.compose.ManagedActivityResultLauncher
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.IntSize
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.ReadingJumpPoint
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TxtReaderState
import com.omnireader.feature.ui.tts.TtsChapterProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * Hosts all non-render peripheral overlays for [TxtReaderScreen]:
 * notice/conflict banner, HUD host, auto-turn/jump-back pills, annotation overlays,
 * and online source/cache/trial overlays.
 */
@Composable
internal fun BoxScope.TxtReaderOverlaysHost(
    context: Context,
    scope: CoroutineScope,
    book: Book,
    bookFingerprint: String,
    engine: TxtReaderEngine,
    state: TxtReaderState,
    locator: Locator?,
    periphery: TxtReaderPeripheryState,
    offscreenCache: AndroidTxtOffscreenSlotCache,
    pageTurnViewRef: NativePageTurnView?,
    viewportSize: IntSize,
    persistenceCoordinator: AppStatePersistenceCoordinator?,
    webDavConfig: WebDavConfig?,
    fontManager: AndroidCustomFontManager,
    fontImportLauncher: ManagedActivityResultLauncher<Array<String>, Uri?>,
    currentSettings: ReaderSettings,
    themePalette: TxtThemePalette,
    activeCustomTheme: CustomThemeRecord?,
    resolvedTxtColors: ResolvedTxtThemeColors,
    customThemes: List<CustomThemeRecord>,
    targetColumnCount: Int,
    canUseDualColumn: Boolean,
    pageTurnMode: PageTurnMode,
    showHud: Boolean,
    activeSheet: ReaderHudSheet,
    lastDayThemeWire: String,
    isInitialOpening: Boolean,
    isAppResumed: Boolean,
    onShowHudChange: (Boolean) -> Unit,
    onActiveSheetChange: (ReaderHudSheet) -> Unit,
    onThemePaletteChange: (TxtThemePalette) -> Unit,
    onLastDayThemeWireChange: (String) -> Unit,
    onPageTurnModeChange: (PageTurnMode) -> Unit,
    onAcceptRemoteConflict: (SyncOutcome.PromptRemoteJump) -> Unit,
    onBookMetadataUpdated: (Book) -> Unit,
    persistSettingsUpdate: (ReaderSettings) -> Unit,
    showBoundaryHint: (String) -> Unit,
    handleRequestBack: () -> Unit,
    onPromoteToBookshelf: () -> Unit,
    onUpsertCustomTheme: ((CustomThemeRecord) -> Unit)?,
    onDeleteCustomTheme: ((String) -> Unit)?,
    onOpenReplaceRulesClick: (() -> Unit)?,
    onStartTts: (
        chapterIndex: Int,
        chapterTitle: String,
        chapterText: String,
        charOffset: Int,
        provider: TtsChapterProvider,
    ) -> Unit,
    onSaveProgress: (Locator) -> Unit,
    onBack: () -> Unit,
) {
    TxtNoticeAndConflictOverlay(
        boundaryNotice = periphery.boundaryNotice,
        pendingConflict = periphery.conflictPrompt,
        showHud = showHud,
        book = book,
        currentChapterIndex = state.currentChapterIndex,
        chapterTitles = state.chapters.map { it.title },
        currentProgressRatio = engine.currentLocator.value?.progressRatio ?: book.progressRatio,
        webDavConfig = webDavConfig,
        onAcceptRemote = onAcceptRemoteConflict,
        onKeepLocal = { periphery.conflictPrompt = null },
    )

    TxtReaderHudHost(
        TxtReaderHudDeps(
            context = context,
            scope = scope,
            book = book,
            bookFingerprint = bookFingerprint,
            engine = engine,
            state = state,
            locator = locator,
            offscreenCache = offscreenCache,
            pageTurnViewRef = pageTurnViewRef,
            persistenceCoordinator = persistenceCoordinator,
            fontManager = fontManager,
            fontImportLauncher = fontImportLauncher,
            currentSettings = currentSettings,
            themePalette = themePalette,
            activeCustomTheme = activeCustomTheme,
            resolvedTxtColors = resolvedTxtColors,
            customThemes = customThemes,
            targetColumnCount = targetColumnCount,
            canUseDualColumn = canUseDualColumn,
            pageTurnMode = pageTurnMode,
            showHud = showHud,
            activeSheet = activeSheet,
            isBookInShelf = periphery.isBookInShelf,
            lastDayThemeWire = lastDayThemeWire,
            windowBrightness = periphery.windowBrightness,
            customFonts = periphery.customFonts,
            bookmarks = periphery.bookmarks,
            highlightNotes = periphery.highlightNotes,
            searchQuery = periphery.searchQuery,
            searchResults = periphery.searchResults,
            isSearching = periphery.isSearching,
            hasSearched = periphery.hasSearched,
            selectedCharsetOverride = periphery.selectedCharsetOverride,
            onShowHudChange = onShowHudChange,
            onActiveSheetChange = onActiveSheetChange,
            onIsBookInShelfChange = { periphery.isBookInShelf = it },
            onThemePaletteChange = onThemePaletteChange,
            onLastDayThemeWireChange = onLastDayThemeWireChange,
            onWindowBrightnessChange = { periphery.windowBrightness = it },
            onCustomFontsChange = { periphery.customFonts = it },
            onPageTurnModeChange = onPageTurnModeChange,
            onChapterErrorChange = { periphery.chapterError = it },
            onBoundaryNoticeChange = { periphery.boundaryNotice = it },
            onBookmarksChange = { periphery.bookmarks = it },
            onHighlightNotesChange = { periphery.highlightNotes = it },
            onBumpAnnotationRevision = { periphery.annotationRevision++ },
            onEditingHighlightTargetChange = { periphery.editingHighlightTarget = it },
            onMarkdownPreviewChange = { periphery.markdownPreview = it },
            onSearchQueryChange = { periphery.searchQuery = it },
            getSearchSeq = { periphery.searchSeq },
            bumpSearchSeq = { ++periphery.searchSeq },
            onSearchResultsChange = { periphery.searchResults = it },
            onIsSearchingChange = { periphery.isSearching = it },
            onHasSearchedChange = { periphery.hasSearched = it },
            onSearchPulseChange = { chapter, range ->
                periphery.searchPulseChapter = chapter
                periphery.searchPulseRange = range
            },
            onSelectedCharsetOverrideChange = { periphery.selectedCharsetOverride = it },
            onBookMetadataUpdated = onBookMetadataUpdated,
            persistSettingsUpdate = persistSettingsUpdate,
            showBoundaryHint = showBoundaryHint,
            handleRequestBack = handleRequestBack,
            onPromoteToBookshelf = onPromoteToBookshelf,
            onUpsertCustomTheme = onUpsertCustomTheme,
            onDeleteCustomTheme = onDeleteCustomTheme,
            onOpenReplaceRulesClick = onOpenReplaceRulesClick,
            onStartTts = onStartTts,
            onRecordJumpOrigin = { reason ->
                val curState = engine.state.value
                val curOffset = curState.activePages.firstOrNull()?.startCharOffset
                    ?: (locator?.charOffset ?: 0)
                periphery.jumpBackStack = ReaderUxHelpers.pushJumpPoint(
                    stack = periphery.jumpBackStack,
                    point = ReadingJumpPoint(
                        chapterIndex = curState.currentChapterIndex,
                        chapterTitle = curState.currentChapterTitle,
                        charOffset = curOffset,
                        progressRatio = locator?.progressRatio ?: 0.0,
                        reason = reason,
                        timestampMs = System.currentTimeMillis(),
                    ),
                )
            },
        ),
    )

    TxtAutoTurnAndPillsOverlay(
        book = book,
        engine = engine,
        scope = scope,
        currentSettings = currentSettings,
        pageTurnMode = pageTurnMode,
        isDark = resolvedTxtColors.isDark,
        bgHex = remember(resolvedTxtColors.bgInt) { String.format("#%06X", 0xFFFFFF and resolvedTxtColors.bgInt) },
        isAutoTurnBlocked = !isAppResumed || periphery.hasBlockingOverlay(showHud, activeSheet),
        showBottomPills = !showHud && periphery.longPressedParagraph == null,
        jumpBackStack = periphery.jumpBackStack,
        onJumpBackStackChange = { periphery.jumpBackStack = it },
        offscreenCache = offscreenCache,
        pageTurnViewRef = pageTurnViewRef,
        onClearOnlineError = { periphery.chapterError = null },
        onSaveProgress = onSaveProgress,
        onShowBoundaryHint = showBoundaryHint,
        onPersistSettingsUpdate = persistSettingsUpdate,
    )

    val txtNotice = periphery.boundaryNotice
    if (txtNotice != null) {
        val hasBottomPills = !showHud &&
            periphery.longPressedParagraph == null &&
            (periphery.jumpBackStack.isNotEmpty() || currentSettings.autoTurnIntervalSec > 0)
        EpubReaderNoticePill(
            notice = txtNotice,
            showHud = showHud,
            hasOpenSheet = activeSheet != ReaderHudSheet.NONE,
            hasBottomPills = hasBottomPills,
            isDark = resolvedTxtColors.isDark,
            bgHex = remember(resolvedTxtColors.bgInt) { String.format("#%06X", 0xFFFFFF and resolvedTxtColors.bgInt) },
        )
    }

    val activeSelectionRects = remember(
        periphery.longPressedParagraph,
        state.frameSlots.current,
        state.typography,
        viewportSize,
    ) {
        val sel = periphery.longPressedParagraph
        if (sel != null && viewportSize.width > 0) {
            computeSelectionRectsOnSpread(
                snapshot = state.frameSlots.current,
                typography = state.typography,
                viewportWidthPx = viewportSize.width.toFloat(),
                startCharOffset = sel.startCharOffset,
                endCharOffset = sel.endCharOffset,
            )
        } else {
            emptyList()
        }
    }

    val lastAutoNextPageMs = remember { longArrayOf(0L) }

    TxtReaderAnnotationOverlays(
        context = context,
        scope = scope,
        book = book,
        bookFingerprint = bookFingerprint,
        isDark = themePalette == TxtThemePalette.DARK,
        persistenceCoordinator = persistenceCoordinator,
        highlightNotes = periphery.highlightNotes,
        onHighlightNotesChange = { periphery.highlightNotes = it },
        onBumpAnnotationRevision = { periphery.annotationRevision++ },
        onShowBoundaryHint = showBoundaryHint,
        longPressedParagraph = periphery.longPressedParagraph,
        onLongPressedParagraphChange = { periphery.longPressedParagraph = it },
        creatingNoteTarget = periphery.creatingNoteTarget,
        onCreatingNoteTargetChange = { periphery.creatingNoteTarget = it },
        editingHighlightTarget = periphery.editingHighlightTarget,
        onEditingHighlightTargetChange = { periphery.editingHighlightTarget = it },
        markdownPreview = periphery.markdownPreview,
        onMarkdownPreviewChange = { periphery.markdownPreview = it },
        lookupTarget = periphery.lookupTarget,
        onLookupTargetChange = { periphery.lookupTarget = it },
        selectionRects = activeSelectionRects,
        isDraggingSelection = periphery.isDraggingSelection,
        onDragSelectionHandle = { isStartHandle: Boolean, xPx: Float, yPx: Float ->
            val curSel = periphery.longPressedParagraph
            if (curSel != null && viewportSize.width > 0) {
                val updated = updateSelectionEndpointFromPoint(
                    target = curSel,
                    isStartHandle = isStartHandle,
                    snapshot = state.frameSlots.current,
                    chapterText = state.currentChapterText,
                    typography = state.typography,
                    viewportWidthPx = viewportSize.width.toFloat(),
                    tapXPx = xPx,
                    tapYPx = yPx,
                )
                val nowMs = System.currentTimeMillis()
                val edgeZonePx = 44f * context.resources.displayMetrics.density
                if ((!isStartHandle || updated.endCharOffset > curSel.endCharOffset) &&
                    nowMs - lastAutoNextPageMs[0] >= 750L &&
                    shouldAutoTurnNextPageForSelection(
                        snapshot = state.frameSlots.current,
                        chapterText = state.currentChapterText,
                        typography = state.typography,
                        viewportWidthPx = viewportSize.width.toFloat(),
                        viewportHeightPx = viewportSize.height.toFloat(),
                        pointerXPx = xPx,
                        pointerYPx = yPx,
                        edgeZonePx = edgeZonePx,
                    )
                ) {
                    lastAutoNextPageMs[0] = nowMs
                    periphery.longPressedParagraph = extendSelectionToNextPage(
                        updated,
                        state.currentChapterText,
                        state.frameSlots.current,
                    )
                    scope.launch { engine.nextPage() }
                } else {
                    periphery.longPressedParagraph = updated
                }
            }
        },
        chapterTextForSelection = state.currentChapterText,
        currentSpreadSnapshot = state.frameSlots.current,
        onStepNextPageForSelection = { scope.launch { engine.nextPage() } },
    )

}
