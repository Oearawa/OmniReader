package com.omnireader.feature.ui.reader

import android.content.Context
import android.net.Uri
import androidx.activity.compose.ManagedActivityResultLauncher
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.EpubFootnoteAndLinkResolver
import com.omnireader.core.model.EpubFootnoteEntry
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.ReadingJumpPoint
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.EpubReaderState
import com.omnireader.engine.reader.epub.EpubRenderConfig
import com.omnireader.engine.reader.epub.EpubTheme
import com.omnireader.engine.reader.txt.ChapterContentSource
import com.omnireader.engine.reader.txt.RenderedImageBlock
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TxtReaderState
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.tts.TtsChapterProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File

/**
 * Hosts all non-render peripheral overlays for [EpubReaderScreen]:
 * sync conflict banner, notice pill, HUD host, auto-turn/jump-back pills,
 * selection/annotation/lookup/lightbox overlays, and footnote popup.
 */
@Composable
internal fun BoxScope.EpubReaderOverlaysHost(
    context: Context,
    scope: CoroutineScope,
    book: Book,
    bookFingerprint: String,
    engine: EpubReaderEngine,
    state: EpubReaderState,
    locator: Locator?,
    purifiedEngine: TxtReaderEngine,
    purifiedState: TxtReaderState,
    purifiedLocator: Locator?,
    purifiedOffscreenCache: AndroidTxtOffscreenSlotCache,
    purifiedViewRef: NativePageTurnView?,
    purifiedViewportSize: IntSize,
    extractedDir: File?,
    activePurifiedSource: ChapterContentSource?,
    holder: EpubReaderStateHolder,
    persistenceCoordinator: AppStatePersistenceCoordinator?,
    webDavConfig: WebDavConfig?,
    fontManager: AndroidCustomFontManager,
    fontImportLauncher: ManagedActivityResultLauncher<Array<String>, Uri?>,
    readerSettings: ReaderSettings,
    onUpdateReaderSettings: (ReaderSettings) -> Unit,
    resolvedEpubColors: ResolvedTxtThemeColors,
    canUseDualColumn: Boolean,
    customThemes: List<CustomThemeRecord>,
    isAppResumed: Boolean,
    readerNotice: String?,
    activeFootnotePopup: EpubFootnoteEntry?,
    onActiveFootnotePopupChange: (EpubFootnoteEntry?) -> Unit,
    lightboxImage: RenderedImageBlock?,
    onLightboxImageChange: (RenderedImageBlock?) -> Unit,
    jumpBackStack: List<ReadingJumpPoint>,
    onJumpBackStackChange: (List<ReadingJumpPoint>) -> Unit,
    toLegacyHighlights: (List<HighlightNoteRecord>) -> List<HighlightRecord>,
    applyAndPersistConfig: (EpubRenderConfig, String?) -> Unit,
    showNoticeHint: (String) -> Unit,
    onSaveProgress: (Locator) -> Unit,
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
    onBack: () -> Unit,
) {
    val showHud = holder.showHud
    val activeSheet = holder.activeSheet
    val pendingConflict = holder.conflictPrompt
    if (pendingConflict != null && !showHud) {
        EpubReaderSyncConflictBanner(
            pendingConflict = pendingConflict,
            currentChapterTitle = state.currentChapterTitle,
            currentSpineIndex = state.currentSpineIndex,
            localProgress = engine.currentLocator.value?.progressRatio ?: book.progressRatio,
            localUpdatedAtMs = book.lastReadAt,
            webDavConfig = webDavConfig,
            onAcceptRemote = {
                val target = pendingConflict.locator
                holder.conflictPrompt = null
                holder.settledInitialCfi = target.epubCfi
                holder.hasUserNavigated = false
                onSaveProgress(target)
                scope.launch {
                    engine.goTo(target)
                    if (purifiedState.chapters.isNotEmpty()) {
                        purifiedOffscreenCache.invalidateAll()
                        purifiedViewRef?.resetScrollOffset()
                        purifiedEngine.goTo(target)
                    }
                }
            },
            onKeepLocal = { holder.conflictPrompt = null },
        )
    }

    val activeSpineIdx = purifiedState.currentChapterIndex
    var currentChapterRawHtml by remember(book.bookId) { mutableStateOf("") }
    LaunchedEffect(book.bookId, activeSpineIdx, state.epubPackage, extractedDir) {
        currentChapterRawHtml = if (state.epubPackage != null) {
            loadEpubChapterRawHtml(book, state.epubPackage, extractedDir, activeSpineIdx)
        } else {
            ""
        }
    }
    val chapterFootnotes = remember(currentChapterRawHtml, activeSpineIdx) {
        EpubFootnoteAndLinkResolver.extractFootnotesFromHtml(
            html = currentChapterRawHtml,
            chapterIndex = activeSpineIdx,
        )
    }
    val chapterHrefs = remember(state.epubPackage) {
        state.epubPackage?.spine?.map { it.href }.orEmpty()
    }
    val matchedFootnoteForSelection = remember(holder.longPressedParagraph, chapterFootnotes) {
        holder.longPressedParagraph?.let { sel ->
            EpubFootnoteAndLinkResolver.findFootnoteReferenceInText(
                selectedText = sel.quoteText,
                footnotes = chapterFootnotes,
            )
        }
    }

    val activeChapterTitle = purifiedState.currentChapterTitle.ifEmpty { state.currentChapterTitle }
    val activeProgressRatio = purifiedLocator?.progressRatio ?: state.bookFraction
    val activePageIndicatorText =
        "第 ${purifiedState.currentSpreadNumber}/${purifiedState.totalSpreads.coerceAtLeast(1)} 页"
    val epubTocItems = state.tocItems.ifEmpty { state.epubPackage?.toc.orEmpty() }
    val currentCharOffset = purifiedState.activePages.firstOrNull()?.startCharOffset
        ?: (purifiedLocator?.charOffset ?: 0)
    var activeSpineAnchors by remember(book.bookId, activeSpineIdx, extractedDir) {
        mutableStateOf<Map<String, Int>>(emptyMap())
    }
    LaunchedEffect(book.bookId, activeSpineIdx, extractedDir, epubTocItems) {
        val hasMultiInSpine = epubTocItems.count { it.spineIndex == activeSpineIdx } > 1
        if (!hasMultiInSpine) {
            activeSpineAnchors = emptyMap()
            return@LaunchedEffect
        }
        val spineItem = state.epubPackage?.spine?.getOrNull(activeSpineIdx)
        if (spineItem == null) {
            activeSpineAnchors = emptyMap()
            return@LaunchedEffect
        }
        val rawHtml = loadEpubChapterRawHtml(book, state.epubPackage, extractedDir, activeSpineIdx)
        activeSpineAnchors = com.omnireader.engine.reader.epub.EpubTextExtractor
            .extractStructuredTextWithAnchors(rawHtml, spineItem.href)
            .anchorOffsets
    }
    val hudTocItems = remember(epubTocItems, activeSpineIdx, currentCharOffset, activeSpineAnchors) {
        var matchedCurrentIdx = -1
        val matchingIndices = epubTocItems.indices.filter { epubTocItems[it].spineIndex == activeSpineIdx }
        if (matchingIndices.size == 1) {
            matchedCurrentIdx = matchingIndices.first()
        } else if (matchingIndices.size > 1) {
            var bestIdx = matchingIndices.first()
            var bestOffset = -1
            for (idx in matchingIndices) {
                val frag = epubTocItems[idx].fragment
                val off = if (frag.isNullOrBlank()) {
                    0
                } else {
                    com.omnireader.engine.reader.epub.EpubTextExtractor.resolveAnchorOffset(activeSpineAnchors, frag)
                }
                if (off != null && off <= currentCharOffset && off >= bestOffset) {
                    bestOffset = off
                    bestIdx = idx
                }
            }
            matchedCurrentIdx = bestIdx
        }
        epubTocItems.mapIndexed { idx, item ->
            ReaderHudTocItem(
                id = "${idx}_${item.spineIndex}_${item.fragment.orEmpty()}",
                title = item.title,
                isCurrent = idx == matchedCurrentIdx,
            )
        }
    }
    val spineCount = (state.epubPackage?.spine?.size ?: purifiedState.chapters.size.coerceAtLeast(1)).coerceAtLeast(1)

    EpubReaderHudHost(
        EpubReaderHudDeps(
            context = context,
            scope = scope,
            book = book,
            bookFingerprint = bookFingerprint,
            engine = engine,
            state = state,
            locator = locator,
            purifiedEngine = purifiedEngine,
            purifiedState = purifiedState,
            purifiedLocator = purifiedLocator,
            purifiedOffscreenCache = purifiedOffscreenCache,
            purifiedViewRef = purifiedViewRef,
            extractedDir = extractedDir,
            activePurifiedSource = activePurifiedSource,
            persistenceCoordinator = persistenceCoordinator,
            fontManager = fontManager,
            fontImportLauncher = fontImportLauncher,
            activeSpineIdx = activeSpineIdx,
            activeChapterTitle = activeChapterTitle,
            activeProgressRatio = activeProgressRatio,
            activePageIndicatorText = activePageIndicatorText,
            spineCount = spineCount,
            resolvedEpubColors = resolvedEpubColors,
            dualColumnMode = readerSettings.dualColumnMode,
            canUseDualColumn = canUseDualColumn,
            epubTocItems = epubTocItems,
            hudTocItems = hudTocItems,
            customThemes = customThemes,
            showHudState = holder.showHudState,
            activeSheetState = holder.activeSheetState,
            lastDayThemeWireState = holder.lastDayThemeWireState,
            windowBrightnessState = holder.windowBrightnessState,
            hasUserNavigatedState = holder.hasUserNavigatedState,
            customFontsState = holder.customFontsState,
            bookmarksState = holder.bookmarksState,
            highlightNotesState = holder.highlightNotesState,
            annotationRevisionState = holder.annotationRevisionState,
            editingHighlightTargetState = holder.editingHighlightTargetState,
            searchQueryState = holder.searchQueryState,
            searchSeqState = holder.searchSeqState,
            searchResultsState = holder.searchResultsState,
            isSearchingState = holder.isSearchingState,
            hasSearchedState = holder.hasSearchedState,
            searchPulseChapterState = holder.searchPulseChapterState,
            searchPulseRangeState = holder.searchPulseRangeState,
            markdownPreviewState = holder.markdownPreviewState,
            toLegacyHighlights = toLegacyHighlights,
            applyAndPersistConfig = applyAndPersistConfig,
            readerSettings = readerSettings,
            onUpdateReaderSettings = onUpdateReaderSettings,
            showNoticeHint = showNoticeHint,
            onUpsertCustomTheme = onUpsertCustomTheme,
            onDeleteCustomTheme = onDeleteCustomTheme,
            onOpenReplaceRulesClick = onOpenReplaceRulesClick,
            onStartTts = onStartTts,
            onBack = onBack,
            onRecordJumpOrigin = { reason ->
                val curOffset = purifiedState.activePages.firstOrNull()?.startCharOffset
                    ?: (purifiedLocator?.charOffset ?: 0)
                onJumpBackStackChange(
                    ReaderUxHelpers.pushJumpPoint(
                        stack = jumpBackStack,
                        point = ReadingJumpPoint(
                            chapterIndex = activeSpineIdx,
                            chapterTitle = activeChapterTitle,
                            charOffset = curOffset,
                            progressRatio = activeProgressRatio,
                            reason = reason,
                            timestampMs = System.currentTimeMillis(),
                        ),
                    ),
                )
            },
        ),
    )

    val autoTurnSec = ReaderUxHelpers.clampAutoTurnIntervalSec(readerSettings.autoTurnIntervalSec)
    var autoTurnPaused by remember(book.bookId, autoTurnSec) { mutableStateOf(false) }
    val isAutoTurnBlocked = autoTurnSec <= 0 ||
        autoTurnPaused ||
        !isAppResumed ||
        showHud ||
        activeSheet != ReaderHudSheet.NONE ||
        holder.longPressedParagraph != null ||
        holder.lookupTarget != null ||
        holder.creatingNoteTarget != null ||
        holder.editingHighlightTarget != null ||
        holder.markdownPreview != null ||
        lightboxImage != null ||
        activeFootnotePopup != null ||
        pendingConflict != null

    LaunchedEffect(book.bookId, autoTurnSec, isAutoTurnBlocked, purifiedState.chapters.size) {
        if (isAutoTurnBlocked) return@LaunchedEffect
        while (true) {
            delay(autoTurnSec * 1000L)
            if (purifiedState.chapters.isNotEmpty()) {
                val beforeState = purifiedEngine.state.value
                val beforeKey = Triple(
                    beforeState.currentChapterIndex,
                    beforeState.currentSpreadNumber,
                    purifiedEngine.currentLocator.value?.charOffset ?: 0,
                )
                purifiedEngine.nextPage()
                val afterState = purifiedEngine.state.value
                val afterKey = Triple(
                    afterState.currentChapterIndex,
                    afterState.currentSpreadNumber,
                    purifiedEngine.currentLocator.value?.charOffset ?: 0,
                )
                purifiedEngine.currentLocator.value?.let { onSaveProgress(it) }
                if (beforeKey == afterKey) {
                    autoTurnPaused = true
                    showNoticeHint("已到达末尾，已停止自动翻页")
                    break
                }
            } else {
                val beforeLoc = engine.currentLocator.value
                engine.nextPage()
                val afterLoc = engine.currentLocator.value
                afterLoc?.let { onSaveProgress(it) }
                if (beforeLoc != null && afterLoc != null &&
                    beforeLoc.chapterIndex == afterLoc.chapterIndex &&
                    beforeLoc.epubCfi == afterLoc.epubCfi &&
                    beforeLoc.progressRatio == afterLoc.progressRatio
                ) {
                    autoTurnPaused = true
                    showNoticeHint("已到达末尾，已停止自动翻页")
                    break
                }
            }
        }
    }

    val topJumpPoint = jumpBackStack.lastOrNull()
    val showBottomPills = !showHud && holder.longPressedParagraph == null
    val pillGlassStyle = remember(resolvedEpubColors.bgInt, resolvedEpubColors.isDark) {
        resolveReaderGlassStyle(
            String.format("#%06X", 0xFFFFFF and resolvedEpubColors.bgInt),
            resolvedEpubColors.isDark,
        )
    }
    ReaderBottomPillsBar(
        jumpBackLabel = if (showBottomPills && topJumpPoint != null) {
            "↩ ${ReaderUxHelpers.formatJumpBackLabel(topJumpPoint)}"
        } else {
            null
        },
        autoTurnLabel = if (showBottomPills && autoTurnSec > 0) {
            if (autoTurnPaused) "⏸ 自动翻页已暂停" else "▶ 自动翻页 ${autoTurnSec}s"
        } else {
            null
        },
        isDark = resolvedEpubColors.isDark,
        glassStyle = pillGlassStyle,
        onJumpBack = {
            if (purifiedState.chapters.isEmpty()) {
                showNoticeHint("当前模式暂不支持返回跳转")
                return@ReaderBottomPillsBar
            }
            val popRes = ReaderUxHelpers.popJumpPoint(jumpBackStack)
            onJumpBackStackChange(popRes.remaining)
            val target = popRes.point ?: return@ReaderBottomPillsBar
            purifiedOffscreenCache.invalidateAll()
            purifiedViewRef?.resetScrollOffset()
            scope.launch { purifiedEngine.goToChapter(target.chapterIndex, target.charOffset) }
        },
        onDismissJumpBack = { onJumpBackStackChange(emptyList()) },
        onToggleAutoTurn = { autoTurnPaused = !autoTurnPaused },
        onDismissAutoTurn = {
            autoTurnPaused = true
            onUpdateReaderSettings(readerSettings.copy(autoTurnIntervalSec = 0))
        },
        modifier = Modifier
            .align(Alignment.BottomCenter)
            .navigationBarsPadding()
            .padding(start = 12.dp, end = 12.dp, bottom = 34.dp),
    )

    if (readerNotice != null) {
        EpubReaderNoticePill(
            notice = readerNotice,
            showHud = showHud,
            hasOpenSheet = activeSheet != ReaderHudSheet.NONE,
            hasBottomPills = showBottomPills && (topJumpPoint != null || autoTurnSec > 0),
            isDark = resolvedEpubColors.isDark,
            bgHex = remember(resolvedEpubColors.bgInt) { String.format("#%06X", 0xFFFFFF and resolvedEpubColors.bgInt) },
        )
    }

    fun saveNewEpubHighlight(rec: HighlightNoteRecord, hint: String, restoreLegacy: Boolean) {
        scope.launch {
            if (persistenceCoordinator != null) {
                persistenceCoordinator.upsertHighlight(rec)
                holder.highlightNotesState.value = persistenceCoordinator.loadHighlights(book.bookId)
            } else {
                holder.highlightNotesState.value = holder.highlightNotesState.value + rec
            }
            holder.annotationRevisionState.value++
            if (restoreLegacy) {
                engine.restoreHighlights(toLegacyHighlights(holder.highlightNotesState.value))
            }
            showNoticeHint(hint)
        }
    }

    val activeEpubSelectionRects = remember(
        holder.longPressedParagraph,
        purifiedState.frameSlots.current,
        purifiedState.typography,
        purifiedViewportSize,
    ) {
        val sel = holder.longPressedParagraph
        if (sel != null && purifiedViewportSize.width > 0) {
            computeSelectionRectsOnSpread(
                snapshot = purifiedState.frameSlots.current,
                typography = purifiedState.typography,
                viewportWidthPx = purifiedViewportSize.width.toFloat(),
                startCharOffset = sel.startCharOffset,
                endCharOffset = sel.endCharOffset,
            )
        } else {
            emptyList()
        }
    }

    val lastAutoNextPageMs = remember { longArrayOf(0L) }

    EpubSelectionAndNoteOverlays(
        context = context,
        isDark = state.renderConfig.theme == EpubTheme.DARK,
        bookTitle = book.title,
        longPressedParagraph = holder.longPressedParagraph,
        creatingNoteTarget = holder.creatingNoteTarget,
        onDismissLongPress = { holder.longPressedParagraph = null },
        onPickColor = { activeLongPress, colorWire ->
            holder.longPressedParagraph = null
            val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                purifiedState.currentChapterText,
                activeLongPress.startCharOffset,
                activeLongPress.endCharOffset,
            )
            val newRecord = buildEpubHighlightRecord(
                bookId = book.bookId,
                bookFingerprint = bookFingerprint,
                target = activeLongPress,
                noteText = "",
                colorWire = colorWire,
                now = System.currentTimeMillis(),
                contextPrefix = ctxPrefix,
                contextSuffix = ctxSuffix,
            )
            saveNewEpubHighlight(newRecord, "已添加划线", restoreLegacy = false)
        },
        onPickColorWithStyle = { activeLongPress, colorWire, styleWire ->
            holder.longPressedParagraph = null
            val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                purifiedState.currentChapterText,
                activeLongPress.startCharOffset,
                activeLongPress.endCharOffset,
            )
            val newRecord = buildEpubHighlightRecord(
                bookId = book.bookId,
                bookFingerprint = bookFingerprint,
                target = activeLongPress,
                noteText = "",
                colorWire = colorWire,
                now = System.currentTimeMillis(),
                styleWire = styleWire,
                contextPrefix = ctxPrefix,
                contextSuffix = ctxSuffix,
            )
            saveNewEpubHighlight(newRecord, "已添加划线", restoreLegacy = false)
        },
        onOpenWriteNote = { activeLongPress ->
            holder.creatingNoteTarget = activeLongPress to AnnotationColor.YELLOW.wireValue
            holder.longPressedParagraph = null
        },
        onLookup = { activeLongPress ->
            holder.longPressedParagraph = null
            scope.launch {
                val res = ReaderLookupService().lookup(activeLongPress.quoteText)
                holder.lookupTarget = activeLongPress to res
            }
        },
        onOpenFootnote = if (matchedFootnoteForSelection != null) {
            {
                holder.longPressedParagraph = null
                onActiveFootnotePopupChange(matchedFootnoteForSelection)
            }
        } else {
            null
        },
        onCopyQuote = { activeLongPress ->
            copyTextToClipboard(context, book.title, activeLongPress.quoteText)
            holder.longPressedParagraph = null
            showNoticeHint("已复制")
        },
        onDismissCreatingNote = { holder.creatingNoteTarget = null },
        onConfirmCreatingNote = { target, noteText, colorWire ->
            holder.creatingNoteTarget = null
            val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                purifiedState.currentChapterText,
                target.startCharOffset,
                target.endCharOffset,
            )
            val rec = buildEpubHighlightRecord(
                bookId = book.bookId,
                bookFingerprint = bookFingerprint,
                target = target,
                noteText = noteText,
                colorWire = colorWire,
                now = System.currentTimeMillis(),
                contextPrefix = ctxPrefix,
                contextSuffix = ctxSuffix,
            )
            saveNewEpubHighlight(rec, "已保存想法", restoreLegacy = false)
        },
        onConfirmCreatingNoteFull = { target, noteText, colorWire, styleWire, tags ->
            holder.creatingNoteTarget = null
            val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                purifiedState.currentChapterText,
                target.startCharOffset,
                target.endCharOffset,
            )
            val rec = buildEpubHighlightRecord(
                bookId = book.bookId,
                bookFingerprint = bookFingerprint,
                target = target,
                noteText = noteText,
                colorWire = colorWire,
                now = System.currentTimeMillis(),
                styleWire = styleWire,
                tags = tags,
                contextPrefix = ctxPrefix,
                contextSuffix = ctxSuffix,
            )
            saveNewEpubHighlight(rec, "已保存想法", restoreLegacy = false)
        },
        selectionRects = activeEpubSelectionRects,
        isDraggingSelection = holder.isDraggingSelection,
        onDragSelectionHandle = { isStartHandle: Boolean, xPx: Float, yPx: Float ->
            val curSel = holder.longPressedParagraph
            if (curSel != null && purifiedViewportSize.width > 0) {
                val updated = updateSelectionEndpointFromPoint(
                    target = curSel,
                    isStartHandle = isStartHandle,
                    snapshot = purifiedState.frameSlots.current,
                    chapterText = purifiedState.currentChapterText,
                    typography = purifiedState.typography,
                    viewportWidthPx = purifiedViewportSize.width.toFloat(),
                    tapXPx = xPx,
                    tapYPx = yPx,
                )
                val nowMs = System.currentTimeMillis()
                val edgeZonePx = 44f * context.resources.displayMetrics.density
                if ((!isStartHandle || updated.endCharOffset > curSel.endCharOffset) &&
                    nowMs - lastAutoNextPageMs[0] >= 750L &&
                    shouldAutoTurnNextPageForSelection(
                        snapshot = purifiedState.frameSlots.current,
                        chapterText = purifiedState.currentChapterText,
                        typography = purifiedState.typography,
                        viewportWidthPx = purifiedViewportSize.width.toFloat(),
                        viewportHeightPx = purifiedViewportSize.height.toFloat(),
                        pointerXPx = xPx,
                        pointerYPx = yPx,
                        edgeZonePx = edgeZonePx,
                    )
                ) {
                    lastAutoNextPageMs[0] = nowMs
                    holder.longPressedParagraph = extendSelectionToNextPage(
                        updated,
                        purifiedState.currentChapterText,
                        purifiedState.frameSlots.current,
                    )
                    scope.launch { purifiedEngine.nextPage() }
                } else {
                    holder.longPressedParagraph = updated
                }
            }
        },
        chapterTextForSelection = purifiedState.currentChapterText,
        onUpdateLongPressedParagraph = { holder.longPressedParagraph = it },
        currentSpreadSnapshot = purifiedState.frameSlots.current,
        onStepNextPageForSelection = { scope.launch { purifiedEngine.nextPage() } },
    )

    EpubReaderAuxOverlays(
        isDark = state.renderConfig.theme == EpubTheme.DARK,
        bookId = book.bookId,
        bookTitle = book.title,
        bookFingerprint = bookFingerprint,
        extractedDir = extractedDir,
        editingHighlightTarget = holder.editingHighlightTarget,
        lookupTarget = holder.lookupTarget,
        lightboxImage = lightboxImage,
        markdownPreview = holder.markdownPreview,
        onDismissEditHighlight = { holder.editingHighlightTarget = null },
        onSaveEditHighlight = { editingNote, noteText, colorWire ->
            val now = System.currentTimeMillis()
            holder.editingHighlightTarget = null
            scope.launch {
                if (persistenceCoordinator != null) {
                    persistenceCoordinator.updateHighlightNoteAndColor(editingNote.id, noteText, colorWire, now)
                    holder.highlightNotes = persistenceCoordinator.loadHighlights(book.bookId)
                } else {
                    holder.highlightNotes = holder.highlightNotes.map { item ->
                        if (item.id == editingNote.id) {
                            item.copy(noteText = noteText, color = colorWire, updatedAt = now)
                        } else {
                            item
                        }
                    }
                }
                holder.annotationRevision++
                engine.restoreHighlights(toLegacyHighlights(holder.highlightNotes))
                showNoticeHint("已更新笔记")
            }
        },
        onSaveEditHighlightFull = { editingNote, noteText, colorWire, styleWire, tags ->
            val now = System.currentTimeMillis()
            holder.editingHighlightTarget = null
            scope.launch {
                if (persistenceCoordinator != null) {
                    persistenceCoordinator.updateHighlightNoteAndColor(editingNote.id, noteText, colorWire, now, styleWire, tags)
                    holder.highlightNotes = persistenceCoordinator.loadHighlights(book.bookId)
                } else {
                    holder.highlightNotes = holder.highlightNotes.map { item ->
                        if (item.id == editingNote.id) {
                            item.copy(noteText = noteText, color = colorWire, style = styleWire, tags = tags, updatedAt = now)
                        } else {
                            item
                        }
                    }
                }
                holder.annotationRevision++
                engine.restoreHighlights(toLegacyHighlights(holder.highlightNotes))
                showNoticeHint("已更新笔记")
            }
        },
        onDeleteEditHighlight = { editingNote ->
            val now = System.currentTimeMillis()
            holder.editingHighlightTarget = null
            scope.launch {
                if (persistenceCoordinator != null) {
                    persistenceCoordinator.deleteHighlight(editingNote.id, now)
                    holder.highlightNotes = persistenceCoordinator.loadHighlights(book.bookId)
                } else {
                    holder.highlightNotes = holder.highlightNotes.filterNot { it.id == editingNote.id }
                }
                holder.annotationRevision++
                engine.restoreHighlights(toLegacyHighlights(holder.highlightNotes))
                showNoticeHint("已删除划线")
            }
        },
        onDismissLookup = { holder.lookupTarget = null },
        onSaveLookupToNote = { targetPara, lookupRes ->
            holder.lookupTarget = null
            val rec = buildEpubHighlightRecord(
                bookId = book.bookId,
                bookFingerprint = bookFingerprint,
                target = targetPara,
                noteText = "${lookupRes.normalizedQuery}：${lookupRes.summary}",
                colorWire = AnnotationColor.BLUE.wireValue,
                now = System.currentTimeMillis(),
            )
            saveNewEpubHighlight(rec, "已记入笔记", restoreLegacy = true)
        },
        onCopyLookup = { lookupRes ->
            copyTextToClipboard(context, lookupRes.normalizedQuery, lookupRes.summary)
            holder.lookupTarget = null
            showNoticeHint("已复制释义")
        },
        onDismissLightbox = { onLightboxImageChange(null) },
        onCopyMarkdown = { mdText ->
            copyTextToClipboard(context, "${book.title} 笔记", mdText)
            showNoticeHint("已复制到剪贴板")
        },
        onDismissMarkdown = { holder.markdownPreview = null },
    )

    val currentFootnote = activeFootnotePopup
    if (currentFootnote != null) {
        val footnoteJumpLinks = remember(currentChapterRawHtml, currentFootnote.id, activeSpineIdx, chapterHrefs) {
            resolveFootnoteInternalJumpLinks(
                rawHtml = currentChapterRawHtml,
                footnoteId = currentFootnote.id,
                currentChapterIndex = activeSpineIdx,
                chapterHrefs = chapterHrefs,
            )
        }
        ReaderFootnotePopup(
            footnote = currentFootnote,
            isDark = resolvedEpubColors.isDark,
            footnoteLinks = footnoteJumpLinks,
            onJumpToLink = { target ->
                if (purifiedState.chapters.isEmpty()) {
                    showNoticeHint("当前模式暂不支持跳转")
                } else {
                    val curOffset = purifiedState.activePages.firstOrNull()?.startCharOffset
                        ?: (purifiedLocator?.charOffset ?: 0)
                    onJumpBackStackChange(
                        ReaderUxHelpers.pushJumpPoint(
                            stack = jumpBackStack,
                            point = ReadingJumpPoint(
                                chapterIndex = activeSpineIdx,
                                chapterTitle = activeChapterTitle,
                                charOffset = curOffset,
                                progressRatio = activeProgressRatio,
                                reason = "脚注",
                                timestampMs = System.currentTimeMillis(),
                            ),
                        ),
                    )
                    purifiedOffscreenCache.invalidateAll()
                    purifiedViewRef?.resetScrollOffset()
                    scope.launch {
                        val anchorOffset = if (!target.anchorId.isNullOrBlank()) {
                            resolveEpubChapterAnchorOffset(
                                book = book,
                                pkg = state.epubPackage,
                                localExtractedDir = extractedDir,
                                spineIndex = target.resolvedChapterIndex,
                                fragment = target.anchorId,
                            )
                        } else {
                            0
                        }
                        purifiedEngine.goToChapter(target.resolvedChapterIndex, anchorOffset)
                    }
                }
            },
            onDismiss = { onActiveFootnotePopupChange(null) },
        )
    }
}
