package com.omnireader.feature.ui.reader

import android.graphics.Paint
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.viewinterop.AndroidView
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.ReaderTapAction
import com.omnireader.engine.reader.txt.RenderedImageBlock
import com.omnireader.engine.reader.txt.SyncStepStatus
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TxtReaderState
import kotlinx.coroutines.launch
import kotlin.math.abs

@Composable
internal fun EpubPurifiedReaderPane(
    purifiedEngine: TxtReaderEngine,
    purifiedState: TxtReaderState,
    purifiedOffscreenCache: AndroidTxtOffscreenSlotCache,
    illustrationCache: EpubIllustrationBitmapCache,
    illustrationRefreshTick: Int,
    purifiedThemePalette: TxtThemePalette,
    purifiedPageTurnMode: PageTurnMode,
    purifiedBodyPaint: Paint,
    purifiedMetaPaint: Paint,
    highlightNotes: List<HighlightNoteRecord>,
    searchPulseChapter: Int,
    searchPulseRange: IntRange?,
    annotationRevision: Int,
    leftTapNextPage: Boolean = false,
    hasOverlay: Boolean,
    viewportSize: IntSize,
    onViewportSizeChanged: (IntSize) -> Unit,
    onViewRefChanged: (NativePageTurnView) -> Unit,
    onDismissOverlayOnDragCallback: () -> Unit,
    onOpenLightbox: (RenderedImageBlock) -> Unit,
    onDismissOverlayTap: () -> Unit,
    onToggleHudTap: () -> Unit,
    onBoundaryHitCallback: (Boolean) -> Unit,
    onLongPressParagraph: (LongPressedParagraphTarget) -> Unit,
    onUserNavigated: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val hasOverlayLatest by rememberUpdatedState(hasOverlay)
    val viewportLatest by rememberUpdatedState(viewportSize)
    val latestBodyPaint by rememberUpdatedState(purifiedBodyPaint)
    val latestHighlights by rememberUpdatedState(highlightNotes)
    val scrollStreamCache = remember(purifiedEngine) { AndroidScrollStreamCache() }

    AndroidView(
        modifier = Modifier.fillMaxSize(),
        factory = { viewCtx ->
            NativePageTurnView(viewCtx).apply {
                hasOverlayProvider = { hasOverlayLatest }
                scrollContextProvider = {
                    scrollStreamCache.buildContext(
                        engine = purifiedEngine,
                        bookTitle = purifiedEngine.state.value.frameSlots.current?.bookTitle.orEmpty(),
                        bodyPaint = latestBodyPaint,
                        highlights = latestHighlights,
                        illustrationCache = illustrationCache,
                    )
                }
                onScrollSyncPage = { pageIdx ->
                    onUserNavigated()
                    purifiedEngine.syncScrollPageIndex(pageIdx)
                }
                onScrollCrossChapterSync = { forward ->
                    if (purifiedEngine.stepScrollChapterSync(forward)) {
                        onUserNavigated()
                        scrollStreamCache.buildContext(
                            engine = purifiedEngine,
                            bookTitle = purifiedEngine.state.value.frameSlots.current?.bookTitle.orEmpty(),
                            bodyPaint = latestBodyPaint,
                            highlights = latestHighlights,
                            illustrationCache = illustrationCache,
                        )
                    } else {
                        null
                    }
                }
                onViewportChanged = { w, h ->
                    val cur = viewportLatest
                    if (abs(w - cur.width) > 1 || abs(h - cur.height) > 1) {
                        onViewportSizeChanged(IntSize(w, h))
                    }
                }
                this.onDismissOverlayOnDrag = onDismissOverlayOnDragCallback
                onTapPoint = { xPx, yPx ->
                    val curState = purifiedEngine.state.value
                    val hit = hitTestImageBlockOnSpread(
                        snapshot = curState.frameSlots.current,
                        typography = curState.typography,
                        viewportWidthPx = width.toFloat(),
                        tapX = xPx,
                        tapY = yPx,
                    )
                    if (hit != null) {
                        onOpenLightbox(hit)
                        true
                    } else {
                        false
                    }
                }
                onTapAction = { action ->
                    when (action) {
                        ReaderTapAction.DISMISS_OVERLAY -> onDismissOverlayTap()
                        ReaderTapAction.TOGGLE_HUD -> onToggleHudTap()
                        else -> Unit
                    }
                }
                this.onBoundaryHit = onBoundaryHitCallback
                onLongPressPoint = { xPx, yPx ->
                    val curState = purifiedEngine.state.value
                    val target = hitTestWordOrPhraseOnSpread(
                        snapshot = curState.frameSlots.current,
                        chapterText = curState.currentChapterText,
                        typography = curState.typography,
                        viewportWidthPx = width.toFloat(),
                        tapXPx = xPx,
                        tapYPx = yPx,
                    )
                    if (target != null) {
                        onLongPressParagraph(target)
                    }
                }
                onCommitTurnSync = { forward ->
                    onUserNavigated()
                    val step = purifiedEngine.stepPageSync(forward)
                    when (step.status) {
                        SyncStepStatus.STEPPED -> step.frameSlots
                        SyncStepStatus.NEEDS_ASYNC_LOAD -> {
                            scope.launch {
                                if (forward) purifiedEngine.nextPage() else purifiedEngine.previousPage()
                            }
                            null
                        }
                        SyncStepStatus.AT_BOUNDARY -> null
                    }
                }
                liveSlotsProvider = { purifiedEngine.state.value.frameSlots }
                onScrollShiftSync = { forward ->
                    onUserNavigated()
                    val step = purifiedEngine.stepPageSync(forward)
                    when (step.status) {
                        SyncStepStatus.STEPPED -> step.frameSlots
                        SyncStepStatus.NEEDS_ASYNC_LOAD -> {
                            scope.launch {
                                if (forward) purifiedEngine.nextPage() else purifiedEngine.previousPage()
                            }
                            null
                        }
                        SyncStepStatus.AT_BOUNDARY -> null
                    }
                }
                onViewRefChanged(this)
            }
        },
        update = { view ->
            onViewRefChanged(view)
            view.leftTapNextPage = leftTapNextPage
            val _unusedTick = illustrationRefreshTick
            purifiedOffscreenCache.setIllustrationCache(illustrationCache)
            purifiedOffscreenCache.setAnnotationRenderState(
                highlights = highlightNotes,
                searchPulseChapter = searchPulseChapter,
                searchPulseStart = searchPulseRange?.first ?: -1,
                searchPulseEnd = searchPulseRange?.last ?: -1,
                revision = annotationRevision,
            )
            view.bind(
                cache = purifiedOffscreenCache,
                slots = purifiedState.frameSlots,
                typography = purifiedState.typography,
                theme = purifiedThemePalette,
                mode = purifiedPageTurnMode,
                bodyPaint = purifiedBodyPaint,
                metaPaint = purifiedMetaPaint,
            )
            if (OmniAuditBridge.enabled) {
                view.syncAuditScrub(OmniAuditBridge.scrubFlow.value)
            }
        },
    )
}
