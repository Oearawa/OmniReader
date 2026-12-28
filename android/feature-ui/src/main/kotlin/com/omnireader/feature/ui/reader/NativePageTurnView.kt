package com.omnireader.feature.ui.reader

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.animation.Interpolator
import android.widget.OverScroller
import com.omnireader.core.model.DragDirectionLock
import com.omnireader.core.model.PageDelegate
import com.omnireader.core.model.PageTurnGestureOutcome
import com.omnireader.core.model.PageTurnPhysicsController
import com.omnireader.core.model.ReaderTapAction
import com.omnireader.core.model.ScrollPageDelegate
import com.omnireader.core.model.createPageDelegate
import com.omnireader.engine.reader.txt.PageTurnFrameSnapshot
import com.omnireader.engine.reader.txt.TxtScrollStreamBuilder
import com.omnireader.engine.reader.txt.TypographyConfig
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt

private class PageTurnModeInterpolator(
    private val modeProvider: () -> String,
) : Interpolator {
    override fun getInterpolation(input: Float): Float =
        com.omnireader.core.model.PageTurnPhysics.easeForMode(modeProvider(), input)
}

/**
 * Hardware-accelerated native Android `View` rendering 3-slot offscreen Bitmaps via
 * `OverScroller` + `computeScroll()` + `postInvalidateOnAnimation()`.
 * Enforces monotonic `activeAnimSeq` guards, synchronous `stepPageSync` commits (zero optimistic
 * bitmap slot sharing), unlimited continuous scroll/fling, and full 2D fold simulation curl.
 */
class NativePageTurnView(context: Context) : View(context) {
    private val scroller = OverScroller(context, PageTurnModeInterpolator { mode.wireValue })
    private val flingScroller = OverScroller(context)
    private val physics = PageTurnPhysicsController()
    private val density = context.resources.displayMetrics.density.coerceAtLeast(1f)
    private val touchSlopPx = android.view.ViewConfiguration.get(context).scaledTouchSlop.toFloat().coerceAtLeast(8f * density)
    private val curlState = SimulationCurlGestureState()

    private var offscreenCache: AndroidTxtOffscreenSlotCache? = null
    private var liveSlots: PageTurnFrameSnapshot = PageTurnFrameSnapshot()
    private var frozenSlots: PageTurnFrameSnapshot? = null
    private var typography: TypographyConfig = TypographyConfig()
    private var theme: TxtThemePalette = TxtThemePalette.SEPIA
    private var bodyPaint: Paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var metaPaint: Paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var mode: PageTurnMode = PageTurnMode.SLIDE
    private var delegate: PageDelegate = createPageDelegate(mode.wireValue, physics)

    private var dragOffsetPx: Float = 0f
    private var scrollOffsetPx: Float = 0f
    private var lockedDirection: DragDirectionLock = DragDirectionLock.NONE
    private var isRubberBand: Boolean = false
    private var pageAnimStartUptimeMs: Long = 0L
    private var pageAnimFirstFrameAligned: Boolean = false
    private var pageAnimDurationMs: Int = 260
    private var pageAnimFromOffsetPx: Float = 0f
    private var pageAnimTargetOffsetPx: Float = 0f
    private val pageAnimFrameRunnable = Runnable { tickPageTurnAnimation() }

    private enum class ActiveAnimKind {
        NONE,
        COMMIT_TURN,
        SNAP_BACK,
        SCROLL_FLING,
        SCROLL_SNAP,
    }

    private var animKind: ActiveAnimKind = ActiveAnimKind.NONE
    private var activeAnimSeq: Long = 0L
    private var animAborted: Boolean = false
    private var runningAnimSeq: Long = 0L
    private var nextTurnId: Long = 0L
    private var activeTurnId: Long = 0L
    private var lastCommittedTurnId: Long = -1L
    private var pendingFirstDragJumpCheck: Boolean = false
    private var pendingReleaseJumpCheck: Boolean = false
    private var releaseStartProgress: Float = 0f
    private var pendingForward: Boolean = true
    private var pendingAsyncCommit: Boolean = false
    private var committedPageRevision: Long = 0L
    private var lastCommittedSlotKey: String? = null
    private var lastFlingY: Int = 0
    private var lastSnapY: Int = 0
    private var auditScrubActive: Boolean = false
    private var lastAuditScrubSeq: Int = -1
    private var lastAuditDragPathSeq: Int = -1
    private var activeDragPathReq: AuditDragPathRequest? = null
    private var activeDragPathDownTimeMs: Long = 0L
    private var activeDragPathStartMs: Long = 0L
    private var activeDragPathRunning: Boolean = false
    private val auditDragPathRunnable = Runnable { stepAuditDragPath() }
    private var scrollSnapTargetPx: Float = 0f
    private var streamScrollY: Float = 0f
    private var activeStreamChapterIndex: Int = -1
    private var scrollReportedChapterIndex: Int = -1
    private var scrollReportedPageIndex: Int = -1

    private var tracking: Boolean = false
    private var activePointerId: Int = MotionEvent.INVALID_POINTER_ID
    private var startX: Float = 0f
    private var startY: Float = 0f
    private var lastScrollTouchY: Float = 0f
    private var movedPastSlop: Boolean = false
    private var verticalScrollStarted: Boolean = false
    private var overlayOpenAtDown: Boolean = false
    private var longPressTriggered: Boolean = false
    private var scrollBoundaryHit: Int = 0 // -1 = first page, +1 = last page, 0 = none
    private var rawScrollRubberY: Float = 0f
    private var velocityTracker: VelocityTracker? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val longPressTimeoutMs = ViewConfiguration.getLongPressTimeout().toLong().coerceIn(380L, 520L)
    private val longPressRunnable = Runnable {
        if (tracking && !movedPastSlop && !overlayOpenAtDown) {
            longPressTriggered = true
            tracking = false
            velocityTracker?.recycle()
            velocityTracker = null
            performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            onLongPressPoint?.invoke(startX, startY)
        }
    }

    var hasOverlayProvider: (() -> Boolean)? = null
    var onViewportChanged: ((Int, Int) -> Unit)? = null
    var onTapPoint: ((Float, Float) -> Boolean)? = null
    var onTapAction: ((ReaderTapAction) -> Unit)? = null
    var leftTapNextPage: Boolean = false
    var onLongPressPoint: ((Float, Float) -> Unit)? = null
    var onLongPressMovePoint: ((Float, Float) -> Unit)? = null
    var onLongPressEnd: (() -> Unit)? = null
    var onDismissOverlayOnDrag: (() -> Unit)? = null
    var onBoundaryHit: ((isFirstPage: Boolean) -> Unit)? = null
    var onCommitTurnSync: ((forward: Boolean) -> PageTurnFrameSnapshot?)? = null
    var onScrollShiftSync: ((forward: Boolean) -> PageTurnFrameSnapshot?)? = null
    var liveSlotsProvider: (() -> PageTurnFrameSnapshot)? = null
    var scrollContextProvider: (() -> AndroidScrollRenderContext?)? = null
    var onScrollSyncPage: ((Int) -> Unit)? = null
    var onScrollCrossChapterSync: ((Boolean) -> AndroidScrollRenderContext?)? = null

    init {
        isFocusable = true
        setLayerType(LAYER_TYPE_HARDWARE, null)
        flingScroller.setFriction(ViewConfiguration.getScrollFriction() * 0.85f)
    }

    private fun scrollContentHeightPx(h: Float): Float = h.coerceAtLeast(1f)

    private fun syncCacheSlots(slots: PageTurnFrameSnapshot) {
        val cache = offscreenCache ?: return
        if (width > 0 && height > 0 && slots.current != null) {
            cache.syncAndGetBitmaps(
                slots = slots,
                widthPx = width,
                heightPx = height,
                typography = typography,
                theme = theme,
                bodyPaint = bodyPaint,
                metaPaint = metaPaint,
                density = density,
            )
        }
    }

    private fun reconcileLiveSlots(): PageTurnFrameSnapshot {
        val latest = liveSlotsProvider?.invoke()
        if (latest != null) {
            liveSlots = latest
        }
        return liveSlots
    }

    private fun commitTurnOnce(turnId: Long, forward: Boolean): PageTurnFrameSnapshot? {
        if (turnId <= 0L || turnId == lastCommittedTurnId) {
            return null
        }
        lastCommittedTurnId = turnId
        val updated = onCommitTurnSync?.invoke(forward)
        if (updated != null) {
            pendingAsyncCommit = false
            liveSlots = updated
            committedPageRevision++
            lastCommittedSlotKey = updated.current?.slotKey
            syncCacheSlots(updated)
        }
        return updated
    }

    fun bind(
        cache: AndroidTxtOffscreenSlotCache,
        slots: PageTurnFrameSnapshot,
        typography: TypographyConfig,
        theme: TxtThemePalette,
        mode: PageTurnMode,
        bodyPaint: Paint,
        metaPaint: Paint,
    ) {
        val authoritativeSlots = liveSlotsProvider?.invoke() ?: slots
        val modeChanged = this.mode != mode
        val slotsChanged = this.liveSlots.current?.slotKey != authoritativeSlots.current?.slotKey
        this.offscreenCache = cache
        this.liveSlots = authoritativeSlots
        if (pendingAsyncCommit && slotsChanged) {
            pendingAsyncCommit = false
            dragOffsetPx = 0f
            frozenSlots = null
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            curlState.reset()
        }
        this.typography = typography
        this.theme = theme
        this.bodyPaint = bodyPaint
        this.metaPaint = metaPaint
        if (modeChanged) {
            val wasScroll = this.mode == PageTurnMode.SCROLL
            if (wasScroll) {
                stepContinuousScroll()
                cache.invalidateAll()
            }
            abortAnimIfRunning()
            pendingAsyncCommit = false
            this.mode = mode
            this.delegate = createPageDelegate(mode.wireValue, physics)
            this.scrollOffsetPx = 0f
            this.scrollBoundaryHit = 0
            this.rawScrollRubberY = 0f
            this.activeStreamChapterIndex = -1
            this.scrollReportedChapterIndex = -1
            this.scrollReportedPageIndex = -1
            (this.delegate as? ScrollPageDelegate)?.setScrollOffset(0.0)
        }
        if (mode == PageTurnMode.SCROLL) {
            val ctx = scrollContextProvider?.invoke()
            val curCh = slots.current?.chapterIndex ?: -1
            val curPg = slots.current?.startPageIndex ?: -1
            val externalJump = slotsChanged &&
                (curCh != scrollReportedChapterIndex || curPg != scrollReportedPageIndex)
            if (ctx != null && (ctx.curStream.chapterIndex != activeStreamChapterIndex || externalJump)) {
                activeStreamChapterIndex = ctx.curStream.chapterIndex
                scrollReportedChapterIndex = curCh
                scrollReportedPageIndex = curPg
                streamScrollY = TxtScrollStreamBuilder.findStreamYForPage(
                    lines = ctx.curStream.lines,
                    pageIndex = slots.current?.startPageIndex ?: 0,
                    lineHeightPx = ctx.curStream.lineHeightPx,
                )
            }
        }
        invalidate()
    }

    fun resetScrollOffset() {
        removeCallbacks(pageAnimFrameRunnable)
        animAborted = true
        activeAnimSeq++
        scroller.abortAnimation()
        flingScroller.abortAnimation()
        animKind = ActiveAnimKind.NONE
        pendingAsyncCommit = false
        scrollOffsetPx = 0f
        streamScrollY = 0f
        activeStreamChapterIndex = -1
        scrollBoundaryHit = 0
        rawScrollRubberY = 0f
        dragOffsetPx = 0f
        frozenSlots = null
        lockedDirection = DragDirectionLock.NONE
        isRubberBand = false
        curlState.reset()
        (delegate as? ScrollPageDelegate)?.setScrollOffset(0.0)
        invalidate()
    }

    fun turnPage(forward: Boolean) {
        abortAnimIfRunning()
        curlState.reset()
        launchTurnAnimation(forward = forward, fromOffsetPx = 0f, slotsToFreeze = reconcileLiveSlots())
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (w > 0 && h > 0 && (abs(w - oldw) > 1 || abs(h - oldh) > 1)) {
            abortAnimIfRunning()
            frozenSlots = null
            dragOffsetPx = 0f
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            curlState.reset()
            onViewportChanged?.invoke(w, h)
        }
    }

    /**
     * Synchronous animation interruption guarded by monotonic [activeAnimSeq]:
     * aborts any running `OverScroller` / `flingScroller`, commits any in-flight `COMMIT_TURN`
     * synchronously via [onCommitTurnSync] (never cloning or sharing bitmap buffers),
     * and leaves clean state for the incoming gesture/tap.
     */
    private fun abortAnimIfRunning() {
        removeCallbacks(pageAnimFrameRunnable)
        val hasScroller = !scroller.isFinished || !flingScroller.isFinished
        if (animKind == ActiveAnimKind.NONE && !hasScroller) return

        val prevKind = animKind
        val prevForward = pendingForward
        val prevTurnId = activeTurnId
        animAborted = true
        activeAnimSeq++
        activeTurnId = 0L
        scroller.abortAnimation()
        flingScroller.abortAnimation()
        animKind = ActiveAnimKind.NONE

        dragOffsetPx = 0f
        frozenSlots = null
        lockedDirection = DragDirectionLock.NONE
        isRubberBand = false
        curlState.reset()

        if (prevKind == ActiveAnimKind.COMMIT_TURN) {
            if (commitTurnOnce(prevTurnId, prevForward) == null) {
                pendingAsyncCommit = true
            }
        } else if (prevKind == ActiveAnimKind.SCROLL_SNAP) {
            val ctx = scrollContextProvider?.invoke()
            if (ctx == null) {
                scrollOffsetPx = 0f
            } else {
                val h = height.toFloat().coerceAtLeast(1f)
                val contentH = scrollContentHeightPx(h)
                val maxY = max(0f, ctx.curStream.totalHeightPx - contentH)
                streamScrollY = streamScrollY.coerceIn(0f, maxY)
            }
            scrollBoundaryHit = 0
            rawScrollRubberY = 0f
        }
        invalidate()
    }

    private fun computeRubberBandY(pullDistancePx: Float, viewHeightPx: Float): Float {
        val maxPull = viewHeightPx * 0.16f
        val damping = (viewHeightPx * 0.42f).coerceAtLeast(1f)
        return maxPull * (1f - exp(-abs(pullDistancePx) / damping))
    }

    /**
     * Continuous unbounded page-stepping across unlimited pages while dragging or flinging vertically.
     * Returns `false` if full-book boundary was hit and caller should halt inertia / enter rubber band.
     */
    private fun stepContinuousScroll(): Boolean {
        val h = height.toFloat().coerceAtLeast(1f)
        var ctx = scrollContextProvider?.invoke()
        if (ctx != null) {
            val contentH = scrollContentHeightPx(h)
            while (streamScrollY < 0f) {
                val prev = ctx?.prevStream
                if (prev == null) {
                    if (ctx?.curStream?.chapterIndex == 0) {
                        val excess = -streamScrollY
                        streamScrollY = -computeRubberBandY(excess, h)
                        scrollBoundaryHit = -1
                        return false
                    }
                    streamScrollY = 0f
                    scrollBoundaryHit = 0
                    return false
                }
                val nextCtx = onScrollCrossChapterSync?.invoke(false)
                if (nextCtx == null) {
                    streamScrollY = 0f
                    scrollBoundaryHit = 0
                    return false
                }
                streamScrollY += prev.totalHeightPx
                activeStreamChapterIndex = nextCtx.curStream.chapterIndex
                scrollReportedChapterIndex = nextCtx.curStream.chapterIndex
                ctx = nextCtx
            }
            while (ctx != null && streamScrollY >= ctx.curStream.totalHeightPx && ctx.nextStream != null) {
                val curTotal = ctx.curStream.totalHeightPx
                val nextCtx = onScrollCrossChapterSync?.invoke(true)
                if (nextCtx == null) break
                streamScrollY -= curTotal
                activeStreamChapterIndex = nextCtx.curStream.chapterIndex
                scrollReportedChapterIndex = nextCtx.curStream.chapterIndex
                ctx = nextCtx
            }
            val activeCtx = ctx
            if (activeCtx != null && activeCtx.nextStream == null) {
                val maxScrollY = max(0f, activeCtx.curStream.totalHeightPx - contentH)
                if (streamScrollY > maxScrollY + 0.5f) {
                    val excess = streamScrollY - maxScrollY
                    streamScrollY = maxScrollY + computeRubberBandY(excess, h)
                    scrollBoundaryHit = 1
                    return false
                }
            }
            if (activeCtx != null) {
                val pageIdx = TxtScrollStreamBuilder.findPageIndexAtY(
                    lines = activeCtx.curStream.lines,
                    targetY = streamScrollY + contentH * 0.25f,
                )
                if (activeCtx.curStream.chapterIndex != scrollReportedChapterIndex || pageIdx != scrollReportedPageIndex) {
                    scrollReportedChapterIndex = activeCtx.curStream.chapterIndex
                    scrollReportedPageIndex = pageIdx
                    onScrollSyncPage?.invoke(pageIdx)
                }
            }
            scrollBoundaryHit = 0
            return true
        }
        while (scrollOffsetPx <= -h) {
            if (!liveSlots.hasNext) {
                val excess = -scrollOffsetPx - h
                scrollOffsetPx = -computeRubberBandY(excess, h)
                scrollBoundaryHit = 1
                rawScrollRubberY = -excess
                return false
            }
            val updated = onScrollShiftSync?.invoke(true)
            if (updated == null) {
                scrollOffsetPx = 0f
                scrollBoundaryHit = 1
                return false
            }
            liveSlots = updated
            scrollOffsetPx += h
            scrollBoundaryHit = 0
            rawScrollRubberY = 0f
        }
        while (scrollOffsetPx >= h) {
            if (!liveSlots.hasPrev) {
                val excess = scrollOffsetPx - h
                scrollOffsetPx = computeRubberBandY(excess, h)
                scrollBoundaryHit = -1
                rawScrollRubberY = excess
                return false
            }
            val updated = onScrollShiftSync?.invoke(false)
            if (updated == null) {
                scrollOffsetPx = 0f
                scrollBoundaryHit = -1
                return false
            }
            liveSlots = updated
            scrollOffsetPx -= h
            scrollBoundaryHit = 0
            rawScrollRubberY = 0f
        }
        if (scrollOffsetPx > 0.5f && !liveSlots.hasPrev) {
            scrollOffsetPx = computeRubberBandY(scrollOffsetPx, h)
            scrollBoundaryHit = -1
            return false
        }
        if (scrollOffsetPx < -0.5f && !liveSlots.hasNext) {
            scrollOffsetPx = -computeRubberBandY(scrollOffsetPx, h)
            scrollBoundaryHit = 1
            return false
        }
        scrollBoundaryHit = 0
        return true
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                abortAnimIfRunning()
                reconcileLiveSlots()
                mainHandler.removeCallbacks(longPressRunnable)
                activePointerId = event.getPointerId(0)
                startX = event.x
                startY = event.y
                lastScrollTouchY = event.y
                tracking = true
                movedPastSlop = false
                longPressTriggered = false
                verticalScrollStarted = false
                scrollBoundaryHit = 0
                rawScrollRubberY = 0f
                overlayOpenAtDown = hasOverlayProvider?.invoke() == true
                if (!overlayOpenAtDown && onLongPressPoint != null) {
                    mainHandler.postDelayed(longPressRunnable, longPressTimeoutMs)
                }

                val vw = width.toFloat().coerceAtLeast(1f)
                val vh = height.toFloat().coerceAtLeast(1f)
                pendingFirstDragJumpCheck = false
                curlState.beginGesture(event.y, vh)
                if (OmniAuditBridge.telemetry.isActive) {
                    OmniAuditBridge.telemetry.setRefreshRateHz(display?.refreshRate ?: 60f)
                    OmniAuditBridge.telemetry.beginTouchDrag(
                        startXRatio = event.x / vw,
                        startYRatio = event.y / vh,
                        nowMs = System.nanoTime() / 1_000_000.0,
                    )
                }

                velocityTracker?.recycle()
                velocityTracker = VelocityTracker.obtain().apply { addMovement(event) }

                delegate.onTouchDown((startX / density).toDouble(), (startY / density).toDouble())
                if (delegate is ScrollPageDelegate) {
                    (delegate as ScrollPageDelegate).setScrollOffset((scrollOffsetPx / density).toDouble())
                }
                return true
            }

            MotionEvent.ACTION_POINTER_DOWN -> {
                // Ignore secondary pointers; keep activePointerId locked to the first finger.
                return true
            }

            MotionEvent.ACTION_MOVE -> {
                if (longPressTriggered) {
                    val lpIdx = event.findPointerIndex(activePointerId)
                    val curX = if (lpIdx >= 0) event.getX(lpIdx) else event.x
                    val curY = if (lpIdx >= 0) event.getY(lpIdx) else event.y
                    onLongPressMovePoint?.invoke(curX, curY)
                    return true
                }
                if (!tracking) return false
                velocityTracker?.addMovement(event)
                val pIdx = event.findPointerIndex(activePointerId)
                if (pIdx < 0) return true
                val curX = event.getX(pIdx)
                val curY = event.getY(pIdx)
                val dxPx = curX - startX
                val dyPx = curY - startY
                val dxDp = (dxPx / density).toDouble()
                val dyDp = (dyPx / density).toDouble()
                val viewW = width.toFloat().coerceAtLeast(1f)
                val viewH = height.toFloat().coerceAtLeast(1f)
                val vwDp = (viewW / density).toDouble()
                val vhDp = (viewH / density).toDouble()

                if (abs(dxDp) >= physics.config.touchSlop || abs(dyDp) >= physics.config.touchSlop) {
                    movedPastSlop = true
                    mainHandler.removeCallbacks(longPressRunnable)
                }
                if (overlayOpenAtDown) {
                    return true
                }

                if (delegate.isVerticalScroll) {
                    if (!verticalScrollStarted && movedPastSlop && abs(dyDp) >= abs(dxDp) * 0.75) {
                        verticalScrollStarted = true
                        lastScrollTouchY = curY
                        onDismissOverlayOnDrag?.invoke()
                    }
                    if (verticalScrollStarted) {
                        val deltaY = curY - lastScrollTouchY
                        lastScrollTouchY = curY
                        val ctx = scrollContextProvider?.invoke()
                        if (ctx != null) {
                            val contentH = scrollContentHeightPx(viewH)
                            val maxScrollY = max(0f, ctx.curStream.totalHeightPx - contentH)
                            if (streamScrollY - deltaY < 0f && ctx.prevStream == null && ctx.curStream.chapterIndex == 0) {
                                rawScrollRubberY += deltaY
                                streamScrollY = -computeRubberBandY(rawScrollRubberY.coerceAtLeast(0f), viewH)
                                scrollBoundaryHit = -1
                            } else if (streamScrollY - deltaY > maxScrollY && ctx.nextStream == null) {
                                rawScrollRubberY += deltaY
                                streamScrollY = maxScrollY + computeRubberBandY((-rawScrollRubberY).coerceAtLeast(0f), viewH)
                                scrollBoundaryHit = 1
                            } else {
                                rawScrollRubberY = 0f
                                streamScrollY -= deltaY
                                stepContinuousScroll()
                            }
                        } else if (scrollOffsetPx + deltaY > 0f && !liveSlots.hasPrev) {
                            rawScrollRubberY += deltaY
                            scrollOffsetPx = computeRubberBandY(rawScrollRubberY.coerceAtLeast(0f), viewH)
                            scrollBoundaryHit = -1
                        } else if (scrollOffsetPx + deltaY < 0f && !liveSlots.hasNext) {
                            rawScrollRubberY += deltaY
                            scrollOffsetPx = -computeRubberBandY((-rawScrollRubberY).coerceAtLeast(0f), viewH)
                            scrollBoundaryHit = 1
                        } else {
                            rawScrollRubberY = 0f
                            scrollOffsetPx += deltaY
                            stepContinuousScroll()
                        }
                        invalidate()
                    }
                    return true
                }

                var lock = delegate.getLockedDirection()
                if (lock == DragDirectionLock.NONE) {
                    val touchSlopDp = (touchSlopPx / density).toDouble()
                    val isSingleColSim = mode == PageTurnMode.SIMULATION && typography.columnCount == 1
                    val slopeRatio = if (isSingleColSim) 0.55 else 1.1
                    if (abs(dxDp) > touchSlopDp && abs(dxDp) >= abs(dyDp) * slopeRatio) {
                        delegate.tryLockHorizontal(dxDp, if (isSingleColSim) 0.0 else dyDp)
                        lock = delegate.getLockedDirection()
                        if (lock != DragDirectionLock.NONE) {
                            onDismissOverlayOnDrag?.invoke()
                            val verified = reconcileLiveSlots()
                            val telActive = OmniAuditBridge.telemetry.isActive
                            val beforeRenders = offscreenCache?.totalRenders ?: 0
                            val syncStartNs = if (telActive) System.nanoTime() else 0L
                            syncCacheSlots(verified)
                            if (telActive) {
                                val syncCostMs = (System.nanoTime() - syncStartNs) / 1_000_000.0
                                val afterRenders = offscreenCache?.totalRenders ?: 0
                                OmniAuditBridge.telemetry.recordDragStartSync(syncCostMs, afterRenders == beforeRenders)
                            }
                            frozenSlots = verified
                            lockedDirection = lock
                            pendingFirstDragJumpCheck = mode == PageTurnMode.SIMULATION
                        }
                    }
                }
                if (lock != DragDirectionLock.NONE) {
                    val slots = frozenSlots ?: liveSlots
                    val frame = delegate.onTouchMove(
                        rawDx = dxDp,
                        rawDy = dyDp,
                        touchX = (curX / density).toDouble(),
                        touchY = (curY / density).toDouble(),
                        viewportWidth = vwDp,
                        viewportHeight = vhDp,
                        hasPrev = slots.hasPrev,
                        hasNext = slots.hasNext,
                    )
                    isRubberBand = frame.isRubberBand
                    if (!isRubberBand && mode == PageTurnMode.SIMULATION) {
                        val forward = lock == DragDirectionLock.NEXT
                        val colCount = if (typography.columnCount >= 2) 2 else 1
                        val effectiveSpan = com.omnireader.core.model.PageTurnPhysics
                            .computeEffectiveDragSpanPx(viewW.toDouble(), density.toDouble(), colCount)
                            .toFloat()
                        val relP = com.omnireader.core.model.PageTurnPhysics
                            .computeRelativeDragProgress(startX.toDouble(), curX.toDouble(), effectiveSpan.toDouble(), forward)
                            .toFloat()
                        dragOffsetPx = (if (forward) -relP else relP) * viewW
                        if (pendingFirstDragJumpCheck && OmniAuditBridge.telemetry.isActive) {
                            pendingFirstDragJumpCheck = false
                            OmniAuditBridge.telemetry.recordFirstDragJumpRatio(relP.toDouble())
                        }
                        if (OmniAuditBridge.telemetry.isActive) {
                            OmniAuditBridge.telemetry.recordTouchSample(
                                touchXRatio = curX / viewW,
                                touchYRatio = curY / viewH,
                                nowMs = System.nanoTime() / 1_000_000.0,
                            )
                        }
                        curlState.dragTo(curX, curY, viewH, viewW)
                    } else {
                        dragOffsetPx = (frame.visualOffsetPx * density).toFloat()
                    }
                    invalidate()
                }
                return true
            }

            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                mainHandler.removeCallbacks(longPressRunnable)
                if (longPressTriggered) {
                    longPressTriggered = false
                    tracking = false
                    activePointerId = MotionEvent.INVALID_POINTER_ID
                    velocityTracker?.recycle()
                    velocityTracker = null
                    onLongPressEnd?.invoke()
                    return true
                }
                if (!tracking) return false
                tracking = false
                velocityTracker?.addMovement(event)
                velocityTracker?.computeCurrentVelocity(1000)
                val velXPx = velocityTracker?.xVelocity ?: 0f
                val velYPx = velocityTracker?.yVelocity ?: 0f
                val velX = (velXPx / density).toDouble()
                velocityTracker?.recycle()
                velocityTracker = null

                val pIdx = event.findPointerIndex(activePointerId)
                val endX = if (pIdx >= 0) event.getX(pIdx) else event.x
                val endY = if (pIdx >= 0) event.getY(pIdx) else event.y
                val finalDxDp = ((endX - startX) / density).toDouble()
                val finalDyDp = ((endY - startY) / density).toDouble()
                val viewW = width.toFloat().coerceAtLeast(1f)
                val viewH = height.toFloat().coerceAtLeast(1f)
                val vwDp = (viewW / density).toDouble()
                val vhDp = (viewH / density).toDouble()
                val isUp = event.actionMasked == MotionEvent.ACTION_UP

                if (delegate.isVerticalScroll) {
                    if (!verticalScrollStarted && isUp) {
                        handleTap(startX, startY, viewW, viewH)
                    } else if (verticalScrollStarted) {
                        if (scrollBoundaryHit != 0) {
                            onBoundaryHit?.invoke(scrollBoundaryHit < 0)
                            launchScrollSnapBackAnimation()
                        } else if (isUp && abs(velYPx) > 150f) {
                            launchUnlimitedScrollFling(velYPx)
                        }
                    }
                    return true
                }

                val lock = delegate.getLockedDirection()
                if (lock == DragDirectionLock.NONE && isUp) {
                    handleTap(startX, startY, viewW, viewH)
                    return true
                }

                val slots = frozenSlots ?: liveSlots
                if (lock != DragDirectionLock.NONE) {
                    if (OmniAuditBridge.telemetry.isActive) {
                        OmniAuditBridge.telemetry.endTouchDrag()
                    }
                    val release = delegate.onTouchUp(
                        finalDx = finalDxDp,
                        finalDy = finalDyDp,
                        velocityXPerSec = velX,
                        velocityYPerSec = 0.0,
                        viewportWidth = vwDp,
                        viewportHeight = vhDp,
                        hasPrev = slots.hasPrev,
                        hasNext = slots.hasNext,
                    )
                    val forward = lock == DragDirectionLock.NEXT
                    val canTurn = if (forward) slots.hasNext else slots.hasPrev
                    val curProgress = (abs(dragOffsetPx) / viewW).coerceIn(0f, 1f)
                    val signedVel = if (forward) -velX else velX
                    val colCount = if (typography.columnCount >= 2) 2 else 1
                    val modeCommit = canTurn && !isRubberBand && if (mode == PageTurnMode.SIMULATION) {
                        com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(
                            progress = curProgress.toDouble(),
                            signedVelocityDpPerSec = signedVel,
                            columnCount = colCount,
                        )
                    } else {
                        com.omnireader.core.model.PageTurnPhysics.shouldCommitTurn(
                            modeWire = mode.wireValue,
                            dxDp = finalDxDp,
                            velocityXPerSec = velX,
                            viewportWidthDp = vwDp,
                            forward = forward,
                        )
                    }
                    val boundaryOutcome = release.outcome == PageTurnGestureOutcome.BOUNDARY_FIRST_PAGE ||
                        release.outcome == PageTurnGestureOutcome.BOUNDARY_LAST_PAGE
                    curlState.release(commitTurn = modeCommit && !boundaryOutcome)
                    if (mode == PageTurnMode.SIMULATION && curlState.isReleased()) {
                        pendingReleaseJumpCheck = true
                        releaseStartProgress = curProgress
                    }
                    when {
                        release.outcome == PageTurnGestureOutcome.BOUNDARY_FIRST_PAGE -> {
                            onBoundaryHit?.invoke(true)
                            launchSnapBackAnimation(dragOffsetPx, velX)
                        }
                        release.outcome == PageTurnGestureOutcome.BOUNDARY_LAST_PAGE -> {
                            onBoundaryHit?.invoke(false)
                            launchSnapBackAnimation(dragOffsetPx, velX)
                        }
                        modeCommit && forward -> launchTurnAnimation(true, dragOffsetPx, slots, velX)
                        modeCommit && !forward -> launchTurnAnimation(false, dragOffsetPx, slots, velX)
                        else -> launchSnapBackAnimation(dragOffsetPx, velX)
                    }
                } else {
                    curlState.reset()
                    launchSnapBackAnimation(dragOffsetPx)
                }
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun handleTap(tapX: Float, tapY: Float, viewW: Float, viewH: Float) {
        val hasOverlay = overlayOpenAtDown || (hasOverlayProvider?.invoke() == true)
        if (!hasOverlay && !movedPastSlop && onTapPoint?.invoke(tapX, tapY) == true) {
            return
        }
        val rawAction = delegate.onTapZone(
            tapXRatio = (tapX / viewW).toDouble(),
            tapYRatio = (tapY / viewH).toDouble(),
            hasOverlayOpen = hasOverlay,
            wasDraggingPastSlop = movedPastSlop,
        )
        val action = resolveTapActionWithLeftNext(rawAction, leftTapNextPage)
        when (action) {
            ReaderTapAction.PREV_PAGE -> {
                curlState.reset()
                curlState.beginGesture(tapY, viewH)
                launchTurnAnimation(false, 0f, reconcileLiveSlots())
            }
            ReaderTapAction.NEXT_PAGE -> {
                curlState.reset()
                curlState.beginGesture(tapY, viewH)
                launchTurnAnimation(true, 0f, reconcileLiveSlots())
            }
            ReaderTapAction.DISMISS_OVERLAY,
            ReaderTapAction.TOGGLE_HUD -> onTapAction?.invoke(action)
            ReaderTapAction.NONE -> if (dragOffsetPx != 0f) launchSnapBackAnimation(dragOffsetPx)
        }
    }

    private fun launchTurnAnimation(
        forward: Boolean,
        fromOffsetPx: Float,
        slotsToFreeze: PageTurnFrameSnapshot,
        releaseVelDpPerSec: Double = 0.0,
    ) {
        val verifiedSlots = liveSlotsProvider?.invoke()?.let { cur ->
            if (cur.current?.slotKey != slotsToFreeze.current?.slotKey) cur else slotsToFreeze
        } ?: slotsToFreeze
        liveSlots = verifiedSlots
        val w = width.toFloat().coerceAtLeast(1f)
        val targetSnap = if (forward) verifiedSlots.next else verifiedSlots.prev
        val curKey = verifiedSlots.current?.slotKey
        val targetKey = targetSnap?.slotKey
        if (curKey != null && targetKey != null && curKey == targetKey) {
            OmniAuditBridge.telemetry.recordSelfFlip()
            frozenSlots = null
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            dragOffsetPx = 0f
            animKind = ActiveAnimKind.NONE
            invalidate()
            return
        }
        if (mode == PageTurnMode.SCROLL) {
            val h = height.toFloat().coerceAtLeast(1f)
            val dur = physics.computeDurationMs(h.toDouble(), h.toDouble()).coerceAtLeast(16)
            val ctx = scrollContextProvider?.invoke()
            if (ctx != null) {
                val contentH = scrollContentHeightPx(h)
                val maxY = max(0f, ctx.curStream.totalHeightPx - contentH)
                if (!forward && streamScrollY <= 0.5f && ctx.prevStream == null) {
                    onBoundaryHit?.invoke(true)
                    return
                }
                if (forward && streamScrollY >= maxY - 0.5f && ctx.nextStream == null) {
                    onBoundaryHit?.invoke(false)
                    return
                }
                runningAnimSeq = ++activeAnimSeq
                animAborted = false
                animKind = ActiveAnimKind.SCROLL_SNAP
                val startYInt = streamScrollY.roundToInt()
                val deltaPx = if (forward) contentH * 0.85f else -contentH * 0.85f
                val targetPx = streamScrollY + deltaPx
                scrollSnapTargetPx = targetPx
                lastSnapY = startYInt
                scroller.startScroll(0, startYInt, 0, (targetPx - startYInt).roundToInt(), dur)
            } else {
                if (targetSnap == null) {
                    onBoundaryHit?.invoke(!forward)
                    return
                }
                runningAnimSeq = ++activeAnimSeq
                animAborted = false
                animKind = ActiveAnimKind.SCROLL_SNAP
                val startYInt = scrollOffsetPx.roundToInt()
                val targetPx = scrollOffsetPx + (if (forward) -h else h)
                scrollSnapTargetPx = targetPx
                lastSnapY = startYInt
                scroller.startScroll(0, startYInt, 0, (targetPx - startYInt).roundToInt(), dur)
            }
            postInvalidateOnAnimation()
            return
        }

        val hasTarget = targetSnap != null
        if (!hasTarget) {
            frozenSlots = null
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            onBoundaryHit?.invoke(!forward)
            if (abs(fromOffsetPx) >= 0.5f) {
                launchSnapBackAnimation(fromOffsetPx)
            } else {
                dragOffsetPx = 0f
                animKind = ActiveAnimKind.NONE
                invalidate()
            }
            return
        }

        if (mode == PageTurnMode.NONE) {
            dragOffsetPx = 0f
            frozenSlots = null
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            animKind = ActiveAnimKind.NONE
            curlState.reset()
            commitTurnOnce(++nextTurnId, forward)
            invalidate()
            return
        }

        val targetOffset = if (forward) -w else w
        val remaining = abs(targetOffset - fromOffsetPx)
        val isSimRelease = mode == PageTurnMode.SIMULATION && curlState.isReleased()
        val dur = if (isSimRelease) {
            val curP = (abs(fromOffsetPx) / w).coerceIn(0f, 1f)
            computeSimulationReleaseDurationMs(
                remainingVisualPx = (1f - curP) * w,
                totalSpanPx = w,
                releaseVelDpPerSec = releaseVelDpPerSec,
                isCommit = true,
            )
        } else {
            val baseDur = com.omnireader.core.model.PageTurnPhysics.computeCommitDurationMs(
                modeWire = mode.wireValue,
                remainingPx = remaining.toDouble(),
                viewportWidthPx = w.toDouble(),
                releaseVelocityDpPerSec = releaseVelDpPerSec,
            )
            if (mode == PageTurnMode.SIMULATION) baseDur.coerceIn(310, 340) else baseDur.coerceAtLeast(16)
        }
        runningAnimSeq = ++activeAnimSeq
        activeTurnId = ++nextTurnId
        animAborted = false
        syncCacheSlots(verifiedSlots)
        frozenSlots = verifiedSlots
        lockedDirection = if (forward) DragDirectionLock.NEXT else DragDirectionLock.PREV
        isRubberBand = false
        pendingForward = forward
        startPageTurnFrameLoop(
            kind = ActiveAnimKind.COMMIT_TURN,
            fromOffsetPx = fromOffsetPx,
            targetOffsetPx = targetOffset,
            durationMs = dur,
        )
    }

    private fun launchSnapBackAnimation(
        fromOffsetPx: Float,
        releaseVelDpPerSec: Double = 0.0,
    ) {
        val w = width.toFloat().coerceAtLeast(1f)
        val isSimRelease = mode == PageTurnMode.SIMULATION && curlState.isReleased()
        if (abs(fromOffsetPx) < 0.5f && !isSimRelease) {
            dragOffsetPx = 0f
            frozenSlots = null
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            animKind = ActiveAnimKind.NONE
            curlState.reset()
            invalidate()
            return
        }
        val dur = if (isSimRelease) {
            computeSimulationReleaseDurationMs(
                remainingVisualPx = abs(fromOffsetPx),
                totalSpanPx = w,
                releaseVelDpPerSec = releaseVelDpPerSec,
                isCommit = false,
            )
        } else {
            com.omnireader.core.model.PageTurnPhysics.computeCancelDurationMs(
                modeWire = mode.wireValue,
                remainingPx = abs(fromOffsetPx).toDouble(),
                viewportWidthPx = w.toDouble(),
            ).coerceAtLeast(16)
        }
        runningAnimSeq = ++activeAnimSeq
        activeTurnId = ++nextTurnId
        animAborted = false
        startPageTurnFrameLoop(
            kind = ActiveAnimKind.SNAP_BACK,
            fromOffsetPx = fromOffsetPx,
            targetOffsetPx = 0f,
            durationMs = dur,
        )
    }

    private fun startPageTurnFrameLoop(
        kind: ActiveAnimKind,
        fromOffsetPx: Float,
        targetOffsetPx: Float,
        durationMs: Int,
    ) {
        removeCallbacks(pageAnimFrameRunnable)
        scroller.abortAnimation()
        animKind = kind
        pageAnimStartUptimeMs = SystemClock.uptimeMillis()
        pageAnimFirstFrameAligned = false
        pageAnimDurationMs = durationMs.coerceAtLeast(16)
        pageAnimFromOffsetPx = fromOffsetPx
        pageAnimTargetOffsetPx = targetOffsetPx
        if (mode == PageTurnMode.SIMULATION && curlState.isReleased()) {
            curlState.setReleaseAnimProgress(0f)
        }
        invalidate()
        postOnAnimation(pageAnimFrameRunnable)
    }

    private fun tickPageTurnAnimation() {
        val kind = animKind
        if (kind != ActiveAnimKind.COMMIT_TURN && kind != ActiveAnimKind.SNAP_BACK) return
        val seq = runningAnimSeq
        if (animAborted || seq != activeAnimSeq) {
            OmniAuditBridge.telemetry.recordStaleSessionCallback()
            return
        }
        val nowMs = SystemClock.uptimeMillis()
        if (!pageAnimFirstFrameAligned) {
            pageAnimFirstFrameAligned = true
            if (nowMs - pageAnimStartUptimeMs > 16L) {
                pageAnimStartUptimeMs = nowMs - 8L
            }
        }
        val elapsed = (nowMs - pageAnimStartUptimeMs).coerceAtLeast(0L)
        val rawT = (elapsed.toFloat() / pageAnimDurationMs.toFloat()).coerceIn(0f, 1f)
        val isReleasedCurl = mode == PageTurnMode.SIMULATION && curlState.isReleased()
        val easedT = if (isReleasedCurl) {
            easeSimulationReleaseProgress(rawT)
        } else {
            com.omnireader.core.model.PageTurnPhysics.easeForMode(mode.wireValue, rawT)
        }
        dragOffsetPx = pageAnimFromOffsetPx + (pageAnimTargetOffsetPx - pageAnimFromOffsetPx) * easedT
        if (isReleasedCurl) {
            curlState.setReleaseAnimProgress(easedT)
            if (pendingReleaseJumpCheck && OmniAuditBridge.telemetry.isActive) {
                pendingReleaseJumpCheck = false
                val vw = width.toFloat().coerceAtLeast(1f)
                val prog = (abs(dragOffsetPx) / vw).coerceIn(0f, 1f)
                OmniAuditBridge.telemetry.recordReleaseJumpRatio(abs(prog - releaseStartProgress).toDouble())
            }
        }
        if (rawT < 1f) {
            invalidate()
            postOnAnimation(pageAnimFrameRunnable)
            return
        }
        finishPageTurnAnimation(kind)
    }

    private fun finishPageTurnAnimation(finishedKind: ActiveAnimKind) {
        val forward = pendingForward
        val finishedTurnId = activeTurnId
        activeTurnId = 0L
        animKind = ActiveAnimKind.NONE
        if (finishedKind == ActiveAnimKind.COMMIT_TURN) {
            val updated = commitTurnOnce(finishedTurnId, forward)
            if (updated != null) {
                dragOffsetPx = 0f
                frozenSlots = null
                lockedDirection = DragDirectionLock.NONE
                isRubberBand = false
                curlState.reset()
            } else {
                pendingAsyncCommit = true
                val w = width.toFloat().coerceAtLeast(1f)
                dragOffsetPx = if (forward) -w else w
                lockedDirection = if (forward) DragDirectionLock.NEXT else DragDirectionLock.PREV
                isRubberBand = false
                curlState.reset()
            }
        } else {
            if (mode == PageTurnMode.SIMULATION && curlState.isReleased() && OmniAuditBridge.telemetry.isActive) {
                val vw = width.toFloat().coerceAtLeast(1f)
                val prog = (abs(dragOffsetPx) / vw).coerceIn(0f, 1f)
                OmniAuditBridge.telemetry.recordCancelSnapRatio(prog.toDouble())
            }
            pendingReleaseJumpCheck = false
            dragOffsetPx = 0f
            frozenSlots = null
            lockedDirection = DragDirectionLock.NONE
            isRubberBand = false
            curlState.reset()
        }
        invalidate()
    }

    private fun launchUnlimitedScrollFling(velocityYPxPerSec: Float) {
        runningAnimSeq = ++activeAnimSeq
        activeTurnId = ++nextTurnId
        animAborted = false
        animKind = ActiveAnimKind.SCROLL_FLING
        lastFlingY = 0
        flingScroller.fling(0, 0, 0, velocityYPxPerSec.roundToInt(), 0, 0, Int.MIN_VALUE, Int.MAX_VALUE)
        postInvalidateOnAnimation()
    }

    private fun launchScrollSnapBackAnimation() {
        val h = height.toFloat().coerceAtLeast(1f)
        val ctx = scrollContextProvider?.invoke()
        if (ctx != null) {
            val contentH = scrollContentHeightPx(h)
            val maxY = max(0f, ctx.curStream.totalHeightPx - contentH)
            val targetY = if (streamScrollY < 0f) 0f else if (streamScrollY > maxY) maxY else streamScrollY
            val diff = targetY - streamScrollY
            if (abs(diff) < 0.5f) {
                streamScrollY = targetY
                scrollBoundaryHit = 0
                rawScrollRubberY = 0f
                animKind = ActiveAnimKind.NONE
                invalidate()
                return
            }
            val dur = physics.computeDurationMs(abs(diff).toDouble(), h.toDouble()).coerceAtLeast(16)
            runningAnimSeq = ++activeAnimSeq
            animAborted = false
            animKind = ActiveAnimKind.SCROLL_SNAP
            scrollSnapTargetPx = targetY
            val startYInt = streamScrollY.roundToInt()
            lastSnapY = startYInt
            scroller.startScroll(0, startYInt, 0, (targetY - startYInt).roundToInt(), dur)
            postInvalidateOnAnimation()
            return
        }
        val startYInt = scrollOffsetPx.roundToInt()
        if (abs(scrollOffsetPx) < 0.5f) {
            scrollOffsetPx = 0f
            scrollBoundaryHit = 0
            rawScrollRubberY = 0f
            animKind = ActiveAnimKind.NONE
            invalidate()
            return
        }
        val dur = physics.computeDurationMs(abs(scrollOffsetPx).toDouble(), h.toDouble()).coerceAtLeast(16)
        runningAnimSeq = ++activeAnimSeq
        activeTurnId = ++nextTurnId
        animAborted = false
        animKind = ActiveAnimKind.SCROLL_SNAP
        scrollSnapTargetPx = 0f
        lastSnapY = startYInt
        scroller.startScroll(0, startYInt, 0, -startYInt, dur)
        postInvalidateOnAnimation()
    }

    override fun computeScroll() {
        if (animKind != ActiveAnimKind.SCROLL_FLING && animKind != ActiveAnimKind.SCROLL_SNAP) {
            return
        }
        val seq = runningAnimSeq
        if (animAborted || seq != activeAnimSeq) {
            return
        }

        if (animKind == ActiveAnimKind.SCROLL_FLING) {
            if (flingScroller.computeScrollOffset()) {
                val curY = flingScroller.currY
                val dy = (curY - lastFlingY).toFloat()
                lastFlingY = curY
                if (scrollContextProvider != null) {
                    streamScrollY -= dy
                } else {
                    scrollOffsetPx += dy
                }
                val ok = stepContinuousScroll()
                if (!ok) {
                    flingScroller.abortAnimation()
                    onBoundaryHit?.invoke(scrollBoundaryHit < 0)
                    launchScrollSnapBackAnimation()
                    return
                }
                postInvalidateOnAnimation()
                return
            }
            animKind = ActiveAnimKind.NONE
            stepContinuousScroll()
            invalidate()
            return
        }

        if (scroller.computeScrollOffset()) {
            val curY = scroller.currY
            val dy = (curY - lastSnapY).toFloat()
            lastSnapY = curY
            if (scrollContextProvider != null) {
                streamScrollY += dy
            } else {
                scrollOffsetPx += dy
            }
            val ok = stepContinuousScroll()
            if (!ok) {
                scroller.abortAnimation()
                activeTurnId = 0L
                animKind = ActiveAnimKind.NONE
                if (scrollContextProvider != null) {
                    val h = height.toFloat().coerceAtLeast(1f)
                    val ctx = scrollContextProvider?.invoke()
                    if (ctx != null) {
                        val contentH = scrollContentHeightPx(h)
                        streamScrollY = streamScrollY.coerceIn(0f, max(0f, ctx.curStream.totalHeightPx - contentH))
                    }
                } else {
                    scrollOffsetPx = 0f
                }
                if (scrollBoundaryHit != 0) {
                    onBoundaryHit?.invoke(scrollBoundaryHit < 0)
                }
                scrollBoundaryHit = 0
                rawScrollRubberY = 0f
                invalidate()
                return
            }
            postInvalidateOnAnimation()
            return
        }

        // Scroll snap animation completed cleanly (and seq is still valid)
        activeTurnId = 0L
        animKind = ActiveAnimKind.NONE
        if (scrollContextProvider != null) {
            val ok = stepContinuousScroll()
            if (!ok) {
                val h = height.toFloat().coerceAtLeast(1f)
                val ctx = scrollContextProvider?.invoke()
                if (ctx != null) {
                    val contentH = scrollContentHeightPx(h)
                    streamScrollY = streamScrollY.coerceIn(0f, max(0f, ctx.curStream.totalHeightPx - contentH))
                }
            }
        } else {
            val ok = stepContinuousScroll()
            if (!ok) {
                scrollOffsetPx = 0f
            }
        }
        scrollBoundaryHit = 0
        rawScrollRubberY = 0f
        invalidate()
    }

    fun syncAuditScrub(scrub: AuditScrubState) {
        if (!OmniAuditBridge.enabled || scrub.seq == lastAuditScrubSeq) return
        lastAuditScrubSeq = scrub.seq
        if (!scrub.active) {
            if (auditScrubActive) {
                clearAuditScrub()
            }
            return
        }
        applyAuditScrub(scrub)
    }

    fun syncAuditDragPath(req: AuditDragPathRequest?) {
        if (!OmniAuditBridge.enabled || req == null || req.seq == lastAuditDragPathSeq) return
        if (req.pointCount < 2) return
        lastAuditDragPathSeq = req.seq
        cancelAuditDragPath()
        val w = width.toFloat().coerceAtLeast(1f)
        val h = height.toFloat().coerceAtLeast(1f)
        activeDragPathReq = req
        val nowMs = SystemClock.uptimeMillis()
        activeDragPathDownTimeMs = nowMs
        activeDragPathStartMs = nowMs
        activeDragPathRunning = true
        val x0 = req.pointsX[0] * w
        val y0 = req.pointsY[0] * h
        val downEvent = MotionEvent.obtain(nowMs, nowMs, MotionEvent.ACTION_DOWN, x0, y0, 0)
        onTouchEvent(downEvent)
        downEvent.recycle()
        postOnAnimation(auditDragPathRunnable)
    }

    private fun cancelAuditDragPath() {
        removeCallbacks(auditDragPathRunnable)
        activeDragPathRunning = false
        activeDragPathReq = null
    }

    private fun stepAuditDragPath() {
        val req = activeDragPathReq
        if (!activeDragPathRunning || req == null || req.pointCount < 2) {
            cancelAuditDragPath()
            return
        }
        val w = width.toFloat().coerceAtLeast(1f)
        val h = height.toFloat().coerceAtLeast(1f)
        val nowMs = SystemClock.uptimeMillis()
        val elapsed = (nowMs - activeDragPathStartMs).coerceAtLeast(0L)
        val dur = req.durationMs.coerceAtLeast(80)
        val frac = (elapsed.toFloat() / dur.toFloat()).coerceIn(0f, 1f)
        val segCount = req.pointCount - 1
        val scaled = frac * segCount
        val segIdx = scaled.toInt().coerceIn(0, segCount - 1)
        val localT = (scaled - segIdx).coerceIn(0f, 1f)
        val xPx = (req.pointsX[segIdx] + (req.pointsX[segIdx + 1] - req.pointsX[segIdx]) * localT) * w
        val yPx = (req.pointsY[segIdx] + (req.pointsY[segIdx + 1] - req.pointsY[segIdx]) * localT) * h
        val moveEvent = MotionEvent.obtain(activeDragPathDownTimeMs, nowMs, MotionEvent.ACTION_MOVE, xPx, yPx, 0)
        onTouchEvent(moveEvent)
        moveEvent.recycle()
        if (frac < 1f) {
            postOnAnimation(auditDragPathRunnable)
            return
        }
        activeDragPathRunning = false
        activeDragPathReq = null
        if (req.release) {
            val upEvent = MotionEvent.obtain(activeDragPathDownTimeMs, nowMs + 4L, MotionEvent.ACTION_UP, xPx, yPx, 0)
            onTouchEvent(upEvent)
            upEvent.recycle()
        }
    }

    fun applyAuditScrub(scrub: AuditScrubState) {
        val w = width.toFloat().coerceAtLeast(1f)
        val h = height.toFloat().coerceAtLeast(1f)
        abortAnimIfRunning()
        reconcileLiveSlots()
        val coords = resolveAuditScrubCoordinates(
            direction = scrub.direction,
            progress = scrub.progress,
            touchXRatio = scrub.touchXRatio,
            touchYRatio = scrub.touchYRatio,
            viewWidthPx = w,
            viewHeightPx = h,
        )
        val forward = scrub.direction != "prev"
        auditScrubActive = true
        frozenSlots = liveSlots
        lockedDirection = if (forward) DragDirectionLock.NEXT else DragDirectionLock.PREV
        isRubberBand = false
        dragOffsetPx = coords[0]
        if (mode == PageTurnMode.SIMULATION) {
            curlState.beginGesture(coords[2], h)
            curlState.dragTo(coords[1], coords[2], h, w)
        }
        invalidate()
    }

    fun clearAuditScrub() {
        auditScrubActive = false
        dragOffsetPx = 0f
        frozenSlots = null
        lockedDirection = DragDirectionLock.NONE
        isRubberBand = false
        curlState.reset()
        invalidate()
    }

    private val prefillNeighborRunnable = Runnable {
        if (!tracking && animKind == ActiveAnimKind.NONE && !auditScrubActive) {
            offscreenCache?.submitDeferredNeighborAsync(mainHandler)
        }
    }

    override fun onDraw(canvas: Canvas) {
        val cache = offscreenCache ?: return
        val slots = frozenSlots ?: liveSlots
        if (slots.current == null) {
            canvas.drawColor(theme.bgInt)
            return
        }
        val telemetryActive = OmniAuditBridge.telemetry.isActive
        val startNs = if (telemetryActive) System.nanoTime() else 0L
        val scrollCtx = if (mode == PageTurnMode.SCROLL) scrollContextProvider?.invoke() else null
        drawPageTurnToAndroidCanvas(
            canvas = canvas,
            widthPx = width.toFloat(),
            heightPx = height.toFloat(),
            slots = slots,
            offscreenCache = cache,
            mode = mode,
            theme = theme,
            dragOffsetPx = dragOffsetPx,
            scrollOffsetPx = scrollOffsetPx,
            lockedDirection = lockedDirection,
            isRubberBand = isRubberBand,
            typography = typography,
            bodyPaint = bodyPaint,
            metaPaint = metaPaint,
            curlState = curlState,
            density = density,
            scrollContext = scrollCtx,
            streamScrollY = streamScrollY,
        )
        if (cache.hasPendingDeferredNeighbor() && !cache.isBackgroundRasterInFlight()) {
            mainHandler.removeCallbacks(prefillNeighborRunnable)
            mainHandler.post(prefillNeighborRunnable)
        }
        if (telemetryActive) {
            if (tracking || animKind != ActiveAnimKind.NONE) {
                val endNs = System.nanoTime()
                val w = width.toFloat().coerceAtLeast(1f)
                val progress = (abs(dragOffsetPx) / w).coerceIn(0f, 1f)
                var flags = AuditFrameFlags.SNAPSHOT_HIT
                if (isRubberBand) flags = flags or AuditFrameFlags.SNAPSHOT_MISS_UNDERLAY
                OmniAuditBridge.telemetry.recordFrameNs(
                    nowNs = endNs,
                    drawDurationNs = endNs - startNs,
                    progress = progress,
                    flags = flags,
                )
            } else {
                OmniAuditBridge.telemetry.resetFrameClock()
            }
        }
    }

    override fun onDetachedFromWindow() {
        cancelAuditDragPath()
        mainHandler.removeCallbacks(longPressRunnable)
        if (longPressTriggered) {
            longPressTriggered = false
            onLongPressEnd?.invoke()
        }
        tracking = false
        activePointerId = MotionEvent.INVALID_POINTER_ID
        mainHandler.removeCallbacks(prefillNeighborRunnable)
        offscreenCache?.cancelPendingBackgroundRaster()
        removeCallbacks(pageAnimFrameRunnable)
        animAborted = true
        activeAnimSeq++
        velocityTracker?.recycle()
        velocityTracker = null
        scroller.abortAnimation()
        flingScroller.abortAnimation()
        super.onDetachedFromWindow()
    }

    companion object {
        internal fun resolveTapActionWithLeftNext(
            rawAction: ReaderTapAction,
            leftTapNextPage: Boolean,
        ): ReaderTapAction =
            if (leftTapNextPage && rawAction == ReaderTapAction.PREV_PAGE) {
                ReaderTapAction.NEXT_PAGE
            } else {
                rawAction
            }
    }
}
