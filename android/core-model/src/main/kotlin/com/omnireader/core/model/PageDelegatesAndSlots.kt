package com.omnireader.core.model

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

enum class PageDirection {
    NONE,
    PREV,
    NEXT,
}

enum class SlotShiftDirection {
    NONE,
    PREV,
    NEXT,
}

enum class ScrollBoundaryHit {
    NONE,
    FIRST_PAGE,
    LAST_PAGE,
}

enum class PageSlotIndex(val index: Int) {
    PREV(0),
    CURRENT(1),
    NEXT(2),
}

data class SimulationCurlGeometry(
    val creaseX: Double,
    val flapWidth: Double,
    val foldTopX: Double,
    val foldBottomX: Double,
    val backLeftTop: Double,
    val backLeftBottom: Double,
    val frontCtrlX: Double,
    val backCtrlX: Double,
    val castShadowWidth: Double,
    val isCurlVisible: Boolean,
)

data class ScrollStepResult(
    val slotShift: SlotShiftDirection,
    val settledOffsetY: Double,
    val boundary: ScrollBoundaryHit,
)

private fun clampDouble(v: Double, minV: Double, maxV: Double): Double =
    min(maxV, max(minV, v))

private fun round2Double(v: Double): Double = round(v * 100.0) / 100.0

/**
 * Pure deterministic NaN-safe Bezier curl geometry for [SimulationPageDelegate],
 * matching `shared/test-vectors/reader_interaction.vectors.json`.
 */
fun computeSimulationCurlGeometry(
    viewWidth: Double,
    viewHeight: Double,
    rawCreaseX: Double?,
    touchY: Double?,
): SimulationCurlGeometry {
    val w = if (viewWidth.isFinite() && viewWidth > 1.0) viewWidth else 1.0
    val h = if (viewHeight.isFinite() && viewHeight > 1.0) viewHeight else 1.0
    val creaseX = if (rawCreaseX != null && rawCreaseX.isFinite()) clampDouble(rawCreaseX, 0.0, w) else w
    val safeTouchY = if (touchY != null && touchY.isFinite()) clampDouble(touchY, 0.0, h) else h * 0.5
    val normTouchY = (safeTouchY - h * 0.5) / (h * 0.5)

    val flapWidth = clampDouble(
        min(w * 0.28, min(creaseX, w - creaseX) * 0.9 + 26.0),
        0.0,
        w * 0.35,
    )
    val tiltOffset = clampDouble(normTouchY * flapWidth * 0.14, -flapWidth * 0.16, flapWidth * 0.16)
    val foldTopX = clampDouble(creaseX - flapWidth * 0.14 + tiltOffset, 0.0, w)
    val foldBottomX = clampDouble(creaseX - tiltOffset * 0.5, 0.0, w)
    val isCurlVisible = flapWidth > 2.0 && creaseX > 2.0 && creaseX < w - 2.0
    val backLeftTop = clampDouble(foldTopX - flapWidth, 0.0, foldTopX)
    val backLeftBottom = clampDouble(foldBottomX - flapWidth * 0.86, 0.0, foldBottomX)
    val frontCtrlX = clampDouble((foldTopX + foldBottomX) * 0.5 + flapWidth * 0.08, 0.0, w)
    val backCtrlX = clampDouble((backLeftTop + backLeftBottom) * 0.5 - flapWidth * 0.06, 0.0, w)
    val castShadowWidth = clampDouble(flapWidth * 0.85, 16.0, min(96.0, max(16.0, w - creaseX)))

    return SimulationCurlGeometry(
        creaseX = round2Double(creaseX),
        flapWidth = round2Double(flapWidth),
        foldTopX = round2Double(foldTopX),
        foldBottomX = round2Double(foldBottomX),
        backLeftTop = round2Double(backLeftTop),
        backLeftBottom = round2Double(backLeftBottom),
        frontCtrlX = round2Double(frontCtrlX),
        backCtrlX = round2Double(backCtrlX),
        castShadowWidth = round2Double(castShadowWidth),
        isCurlVisible = isCurlVisible,
    )
}

/**
 * Pure vertical scroll continuity & cross-slot seam evaluator for [ScrollPageDelegate],
 * matching `shared/test-vectors/reader_interaction.vectors.json`.
 */
fun evaluateScrollStep(
    viewportHeight: Double,
    currentScrollOffsetY: Double,
    deltaY: Double,
    hasPrev: Boolean,
    hasNext: Boolean,
): ScrollStepResult {
    val vh = if (viewportHeight.isFinite() && viewportHeight > 1.0) viewportHeight else 1.0
    val safeOffset = if (currentScrollOffsetY.isFinite()) currentScrollOffsetY else 0.0
    val safeDelta = if (deltaY.isFinite()) deltaY else 0.0
    val rawNext = safeOffset + safeDelta

    if (!hasPrev && rawNext > 0.0) {
        val maxPull = vh * 0.16
        val damping = max(1.0, vh * 0.42)
        val damped = maxPull * (1.0 - exp(-rawNext / damping))
        return ScrollStepResult(
            slotShift = SlotShiftDirection.NONE,
            settledOffsetY = round2Double(damped),
            boundary = ScrollBoundaryHit.FIRST_PAGE,
        )
    }
    if (!hasNext && rawNext < 0.0) {
        val maxPull = vh * 0.16
        val damping = max(1.0, vh * 0.42)
        val damped = maxPull * (1.0 - exp(-abs(rawNext) / damping))
        return ScrollStepResult(
            slotShift = SlotShiftDirection.NONE,
            settledOffsetY = round2Double(-damped),
            boundary = ScrollBoundaryHit.LAST_PAGE,
        )
    }
    if (rawNext <= -vh && hasNext) {
        return ScrollStepResult(
            slotShift = SlotShiftDirection.NEXT,
            settledOffsetY = round2Double(rawNext + vh),
            boundary = ScrollBoundaryHit.NONE,
        )
    }
    if (rawNext >= vh && hasPrev) {
        return ScrollStepResult(
            slotShift = SlotShiftDirection.PREV,
            settledOffsetY = round2Double(rawNext - vh),
            boundary = ScrollBoundaryHit.NONE,
        )
    }
    return ScrollStepResult(
        slotShift = SlotShiftDirection.NONE,
        settledOffsetY = round2Double(clampDouble(rawNext, -vh, vh)),
        boundary = ScrollBoundaryHit.NONE,
    )
}

data class OffscreenSlotHolder<T>(
    var buffer: T? = null,
    var contentKey: String? = null,
    var widthPx: Int = 0,
    var heightPx: Int = 0,
    var dirty: Boolean = true,
)

/**
 * Fixed 3-slot offscreen buffer pool (`prev`, `current`, `next`) that rotates slot references
 * after page turns so only the newly exposed slot is re-rendered and zero buffers leak.
 */
class ThreeSlotBufferPool<T>(
    private val createBuffer: (widthPx: Int, heightPx: Int) -> T,
    private val destroyBuffer: (T) -> Unit,
    private val renderToBuffer: (buffer: T, key: String, widthPx: Int, heightPx: Int) -> Unit,
) {
    private val slots: Array<OffscreenSlotHolder<T>> = arrayOf(
        OffscreenSlotHolder(),
        OffscreenSlotHolder(),
        OffscreenSlotHolder(),
    )

    var bufferAllocations: Int = 0
        private set
    var totalRenders: Int = 0
        private set

    fun getSlotKey(index: PageSlotIndex): String? = slots[index.index].contentKey

    fun getSlotBuffer(index: PageSlotIndex): T? = slots[index.index].buffer

    fun isSlotDirty(index: PageSlotIndex): Boolean = slots[index.index].dirty

    fun resetMetrics() {
        bufferAllocations = 0
        totalRenders = 0
    }

    fun invalidateAll() {
        for (slot in slots) {
            slot.dirty = true
        }
    }

    fun ensureSlots(
        prevKey: String?,
        currentKey: String?,
        nextKey: String?,
        widthPx: Int,
        heightPx: Int,
    ) {
        if (widthPx <= 0 || heightPx <= 0) return
        ensureSingleSlot(PageSlotIndex.PREV, prevKey, widthPx, heightPx)
        ensureSingleSlot(PageSlotIndex.CURRENT, currentKey, widthPx, heightPx)
        ensureSingleSlot(PageSlotIndex.NEXT, nextKey, widthPx, heightPx)
    }

    /**
     * Rotates slot references forward: PREV <- CURRENT <- NEXT, recycling old PREV buffer for new NEXT.
     */
    fun rotateNext(newNextKey: String?, widthPx: Int, heightPx: Int) {
        val recycledPrev = slots[PageSlotIndex.PREV.index]
        slots[PageSlotIndex.PREV.index] = slots[PageSlotIndex.CURRENT.index]
        slots[PageSlotIndex.CURRENT.index] = slots[PageSlotIndex.NEXT.index]
        recycledPrev.contentKey = null
        recycledPrev.dirty = true
        slots[PageSlotIndex.NEXT.index] = recycledPrev
        if (widthPx > 0 && heightPx > 0) {
            ensureSingleSlot(PageSlotIndex.NEXT, newNextKey, widthPx, heightPx)
        }
    }

    /**
     * Rotates slot references backward: NEXT <- CURRENT <- PREV, recycling old NEXT buffer for new PREV.
     */
    fun rotatePrev(newPrevKey: String?, widthPx: Int, heightPx: Int) {
        val recycledNext = slots[PageSlotIndex.NEXT.index]
        slots[PageSlotIndex.NEXT.index] = slots[PageSlotIndex.CURRENT.index]
        slots[PageSlotIndex.CURRENT.index] = slots[PageSlotIndex.PREV.index]
        recycledNext.contentKey = null
        recycledNext.dirty = true
        slots[PageSlotIndex.PREV.index] = recycledNext
        if (widthPx > 0 && heightPx > 0) {
            ensureSingleSlot(PageSlotIndex.PREV, newPrevKey, widthPx, heightPx)
        }
    }

    /**
     * Atomically installs an off-thread pre-rendered buffer into [index] and returns the displaced buffer
     * so callers can recycle or reuse it as a staging surface with zero UI-thread rasterization.
     */
    fun installRenderedBuffer(
        index: PageSlotIndex,
        key: String,
        newBuffer: T,
        widthPx: Int,
        heightPx: Int,
    ): T? {
        val slot = slots[index.index]
        val displaced = slot.buffer
        slot.buffer = newBuffer
        slot.contentKey = key
        slot.widthPx = widthPx
        slot.heightPx = heightPx
        slot.dirty = false
        totalRenders += 1
        return displaced
    }

    fun releaseAll() {
        for (slot in slots) {
            slot.buffer?.let { destroyBuffer(it) }
            slot.buffer = null
            slot.contentKey = null
            slot.widthPx = 0
            slot.heightPx = 0
            slot.dirty = true
        }
    }

    private fun ensureSingleSlot(
        index: PageSlotIndex,
        key: String?,
        widthPx: Int,
        heightPx: Int,
    ) {
        val slot = slots[index.index]
        if (key == null) {
            slot.contentKey = null
            slot.dirty = true
            return
        }
        val sizeChanged = slot.buffer == null || slot.widthPx != widthPx || slot.heightPx != heightPx
        if (sizeChanged) {
            slot.buffer?.let { destroyBuffer(it) }
            slot.buffer = createBuffer(widthPx, heightPx)
            slot.widthPx = widthPx
            slot.heightPx = heightPx
            slot.dirty = true
            bufferAllocations += 1
        }
        if (slot.dirty || slot.contentKey != key) {
            val buf = slot.buffer ?: return
            renderToBuffer(buf, key, widthPx, heightPx)
            slot.contentKey = key
            slot.dirty = false
            totalRenders += 1
        }
    }
}

data class PageDelegateDragFrame(
    val direction: PageDirection,
    val visualOffsetPx: Double,
    val isRubberBand: Boolean,
    val scrollSlotShift: SlotShiftDirection = SlotShiftDirection.NONE,
    val boundaryHit: ScrollBoundaryHit = ScrollBoundaryHit.NONE,
)

data class PageDelegateReleaseDecision(
    val direction: PageDirection,
    val outcome: PageTurnGestureOutcome,
    val targetOffsetPx: Double,
    val durationMs: Int,
    val isRubberBand: Boolean,
)

/**
 * Unified PageDelegate abstraction aligning all 5 page-turn delegates across Android and HarmonyOS.
 */
sealed class PageDelegate(
    val modeWireValue: String,
    val isVerticalScroll: Boolean,
    protected val physics: PageTurnPhysicsController = PageTurnPhysicsController(),
) {
    protected var lockedHorizontalDirection: DragDirectionLock = DragDirectionLock.NONE
    protected var verticalLocked: Boolean = false
    protected var currentTouchX: Double = 0.0
    protected var currentTouchY: Double = 0.0
    protected var currentOffsetPx: Double = 0.0

    open fun reset() {
        physics.reset()
        lockedHorizontalDirection = DragDirectionLock.NONE
        verticalLocked = false
        currentOffsetPx = 0.0
    }

    open fun onTouchDown(x: Double, y: Double) {
        reset()
        currentTouchX = x
        currentTouchY = y
    }

    open fun tryLockHorizontal(dx: Double, dy: Double): PageDirection {
        val lock = physics.tryLockDirection(dx, dy)
        lockedHorizontalDirection = lock
        return lock.toPageDirection()
    }

    fun getTouchY(): Double = currentTouchY
    fun getLockedDirection(): DragDirectionLock = lockedHorizontalDirection
    fun isBoundaryRubberBand(): Boolean = physics.isBoundaryRubberBand()

    open fun onTouchMove(
        rawDx: Double,
        rawDy: Double,
        touchX: Double,
        touchY: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): PageDelegateDragFrame {
        currentTouchX = touchX
        currentTouchY = touchY
        if (lockedHorizontalDirection == DragDirectionLock.NONE) {
            tryLockHorizontal(rawDx, rawDy)
        }
        if (lockedHorizontalDirection == DragDirectionLock.NONE) {
            return PageDelegateDragFrame(PageDirection.NONE, 0.0, false)
        }
        val visual = physics.updateDrag(rawDx, viewportWidth, hasPrev, hasNext)
        currentOffsetPx = visual
        return PageDelegateDragFrame(
            direction = lockedHorizontalDirection.toPageDirection(),
            visualOffsetPx = visual,
            isRubberBand = physics.isBoundaryRubberBand(),
        )
    }

    open fun onTouchUp(
        finalDx: Double,
        finalDy: Double,
        velocityXPerSec: Double,
        velocityYPerSec: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): PageDelegateReleaseDecision {
        val vw = max(1.0, viewportWidth)
        val decision = physics.resolveRelease(finalDx, velocityXPerSec, vw, hasPrev, hasNext)
        return when (decision.outcome) {
            PageTurnGestureOutcome.COMMIT_NEXT -> PageDelegateReleaseDecision(
                direction = PageDirection.NEXT,
                outcome = PageTurnGestureOutcome.COMMIT_NEXT,
                targetOffsetPx = -vw,
                durationMs = computeDurationMs(vw - abs(currentOffsetPx), vw),
                isRubberBand = false,
            )
            PageTurnGestureOutcome.COMMIT_PREV -> PageDelegateReleaseDecision(
                direction = PageDirection.PREV,
                outcome = PageTurnGestureOutcome.COMMIT_PREV,
                targetOffsetPx = vw,
                durationMs = computeDurationMs(vw - abs(currentOffsetPx), vw),
                isRubberBand = false,
            )
            PageTurnGestureOutcome.BOUNDARY_FIRST_PAGE, PageTurnGestureOutcome.BOUNDARY_LAST_PAGE -> PageDelegateReleaseDecision(
                direction = decision.lockedDirection.toPageDirection(),
                outcome = decision.outcome,
                targetOffsetPx = 0.0,
                durationMs = computeDurationMs(abs(decision.clampedDragOffset), vw),
                isRubberBand = true,
            )
            PageTurnGestureOutcome.CANCEL_SNAP_BACK -> PageDelegateReleaseDecision(
                direction = decision.lockedDirection.toPageDirection(),
                outcome = PageTurnGestureOutcome.CANCEL_SNAP_BACK,
                targetOffsetPx = 0.0,
                durationMs = computeDurationMs(abs(decision.clampedDragOffset), vw),
                isRubberBand = false,
            )
            PageTurnGestureOutcome.IGNORE -> PageDelegateReleaseDecision(
                direction = PageDirection.NONE,
                outcome = PageTurnGestureOutcome.IGNORE,
                targetOffsetPx = 0.0,
                durationMs = 0,
                isRubberBand = false,
            )
        }
    }

    open fun computeDurationMs(remainingDistancePx: Double, viewportSpanPx: Double): Int =
        physics.computeDurationMs(remainingDistancePx, viewportSpanPx)

    open fun onTapZone(
        tapXRatio: Double,
        tapYRatio: Double,
        hasOverlayOpen: Boolean,
        wasDraggingPastSlop: Boolean,
    ): ReaderTapAction = PageTurnPhysicsController.evaluateTapWithOverlay(
        hasOverlayOpen = hasOverlayOpen,
        wasDraggingPastSlop = wasDraggingPastSlop,
        tapXRatio = tapXRatio,
    )

    fun abortAnim(
        isAnimating: Boolean,
        pendingDirection: DragDirectionLock,
        currentPage: Int,
        totalPages: Int,
    ): AbortAnimSettlement = PageTurnPhysicsController.evaluateAbortAnimSettlement(
        isAnimating = isAnimating,
        pendingDirection = pendingDirection,
        currentPage = currentPage,
        totalPages = totalPages,
    )
}

class CoverPageDelegate(
    physics: PageTurnPhysicsController = PageTurnPhysicsController(),
) : PageDelegate("cover", isVerticalScroll = false, physics = physics)

class SlidePageDelegate(
    physics: PageTurnPhysicsController = PageTurnPhysicsController(),
) : PageDelegate("slide", isVerticalScroll = false, physics = physics)

class SimulationPageDelegate(
    physics: PageTurnPhysicsController = PageTurnPhysicsController(),
) : PageDelegate("simulation", isVerticalScroll = false, physics = physics) {
    fun computeCurl(
        viewportWidth: Double,
        viewportHeight: Double,
        dragOffsetPx: Double,
        turningNext: Boolean,
    ): SimulationCurlGeometry {
        val rawCrease = if (turningNext) viewportWidth + dragOffsetPx else dragOffsetPx
        return computeSimulationCurlGeometry(
            viewWidth = viewportWidth,
            viewHeight = viewportHeight,
            rawCreaseX = rawCrease,
            touchY = currentTouchY,
        )
    }
}

class NoAnimPageDelegate(
    physics: PageTurnPhysicsController = PageTurnPhysicsController(),
) : PageDelegate("none", isVerticalScroll = false, physics = physics) {
    override fun computeDurationMs(remainingDistancePx: Double, viewportSpanPx: Double): Int = 0

    override fun onTouchMove(
        rawDx: Double,
        rawDy: Double,
        touchX: Double,
        touchY: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): PageDelegateDragFrame {
        val frame = super.onTouchMove(rawDx, rawDy, touchX, touchY, viewportWidth, viewportHeight, hasPrev, hasNext)
        // Zero intermediate drag offset for instant page switch while retaining final-intent tracking
        return frame.copy(visualOffsetPx = 0.0)
    }
}

class ScrollPageDelegate(
    physics: PageTurnPhysicsController = PageTurnPhysicsController(),
) : PageDelegate("scroll", isVerticalScroll = true, physics = physics) {
    var scrollOffsetY: Double = 0.0
        private set
    private var lastTouchY: Double = 0.0
    var activeBoundary: ScrollBoundaryHit = ScrollBoundaryHit.NONE
        private set

    fun setScrollOffset(offsetY: Double) {
        scrollOffsetY = if (offsetY.isFinite()) offsetY else 0.0
    }

    override fun onTouchDown(x: Double, y: Double) {
        super.onTouchDown(x, y)
        lastTouchY = y
        activeBoundary = ScrollBoundaryHit.NONE
    }

    override fun onTouchMove(
        rawDx: Double,
        rawDy: Double,
        touchX: Double,
        touchY: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): PageDelegateDragFrame {
        currentTouchX = touchX
        currentTouchY = touchY
        if (!verticalLocked && abs(rawDy) >= physics.config.touchSlop && abs(rawDy) >= abs(rawDx) * 0.75) {
            verticalLocked = true
            lastTouchY = touchY
            return PageDelegateDragFrame(PageDirection.NONE, scrollOffsetY, false)
        }
        if (!verticalLocked) {
            return PageDelegateDragFrame(PageDirection.NONE, scrollOffsetY, false)
        }
        val stepDelta = touchY - lastTouchY
        lastTouchY = touchY
        val step = evaluateScrollStep(
            viewportHeight = viewportHeight,
            currentScrollOffsetY = scrollOffsetY,
            deltaY = stepDelta,
            hasPrev = hasPrev,
            hasNext = hasNext,
        )
        scrollOffsetY = step.settledOffsetY
        activeBoundary = step.boundary
        val dir = when (step.slotShift) {
            SlotShiftDirection.NEXT -> PageDirection.NEXT
            SlotShiftDirection.PREV -> PageDirection.PREV
            SlotShiftDirection.NONE -> if (scrollOffsetY < 0.0) PageDirection.NEXT else if (scrollOffsetY > 0.0) PageDirection.PREV else PageDirection.NONE
        }
        return PageDelegateDragFrame(
            direction = dir,
            visualOffsetPx = scrollOffsetY,
            isRubberBand = step.boundary != ScrollBoundaryHit.NONE,
            scrollSlotShift = step.slotShift,
            boundaryHit = step.boundary,
        )
    }

    override fun onTouchUp(
        finalDx: Double,
        finalDy: Double,
        velocityXPerSec: Double,
        velocityYPerSec: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): PageDelegateReleaseDecision {
        if (!verticalLocked) {
            return PageDelegateReleaseDecision(PageDirection.NONE, PageTurnGestureOutcome.IGNORE, scrollOffsetY, 0, false)
        }
        verticalLocked = false
        val vh = max(1.0, viewportHeight)
        if (activeBoundary != ScrollBoundaryHit.NONE) {
            val outcome = if (activeBoundary == ScrollBoundaryHit.FIRST_PAGE) {
                PageTurnGestureOutcome.BOUNDARY_FIRST_PAGE
            } else {
                PageTurnGestureOutcome.BOUNDARY_LAST_PAGE
            }
            return PageDelegateReleaseDecision(
                direction = PageDirection.NONE,
                outcome = outcome,
                targetOffsetPx = 0.0,
                durationMs = computeDurationMs(abs(scrollOffsetY), vh),
                isRubberBand = true,
            )
        }
        // Compute bounded inertial fling glide distance clamped cleanly by available slots
        val flingDelta = clampDouble(velocityYPerSec * 0.22, -vh * 0.85, vh * 0.85)
        val projected = scrollOffsetY + flingDelta
        val clampedTarget = when {
            !hasPrev && projected > 0.0 -> 0.0
            !hasNext && projected < 0.0 -> 0.0
            else -> projected
        }
        val dur = if (abs(flingDelta) < 6.0) 0 else computeDurationMs(abs(clampedTarget - scrollOffsetY), vh)
        return PageDelegateReleaseDecision(
            direction = if (clampedTarget < scrollOffsetY) PageDirection.NEXT else PageDirection.PREV,
            outcome = PageTurnGestureOutcome.CANCEL_SNAP_BACK,
            targetOffsetPx = round2Double(clampedTarget),
            durationMs = dur,
            isRubberBand = false,
        )
    }

    override fun onTapZone(
        tapXRatio: Double,
        tapYRatio: Double,
        hasOverlayOpen: Boolean,
        wasDraggingPastSlop: Boolean,
    ): ReaderTapAction {
        if (wasDraggingPastSlop) return ReaderTapAction.NONE
        if (hasOverlayOpen) return ReaderTapAction.DISMISS_OVERLAY
        return when {
            tapYRatio < 0.25 || tapXRatio < 0.30 -> ReaderTapAction.PREV_PAGE
            tapYRatio > 0.75 || tapXRatio > 0.70 -> ReaderTapAction.NEXT_PAGE
            else -> ReaderTapAction.TOGGLE_HUD
        }
    }
}

data class PageTurnLayerPlan(
    val modeWireValue: String,
    val bottomSlot: PageSlotIndex,
    val topSlot: PageSlotIndex,
    val bottomOffsetX: Double,
    val topOffsetX: Double,
    val shadowEdgeX: Double,
    val shadowToRight: Boolean,
    val turningNext: Boolean,
)

/**
 * Deterministic Z-order and coordinate plan for horizontal page transitions:
 *  - `cover` + NEXT (`dx <= 0`): bottom = NEXT @ 0, top = CURRENT @ dx, shadow right of `w + dx`
 *  - `cover` + PREV (`dx >= 0`): bottom = CURRENT @ 0, top = PREV @ dx - w, shadow right of `dx`
 *  - `simulation` + NEXT (`dx <= 0`): bottom = NEXT @ 0, top = CURRENT, crease `w + dx`
 *  - `simulation` + PREV (`dx >= 0`): bottom = CURRENT @ 0, top = PREV, crease `dx`
 *  - `slide` + NEXT (`dx <= 0`): bottom = NEXT @ w + dx, top = CURRENT @ dx, shadow left of `w + dx`
 *  - `slide` + PREV (`dx >= 0`): bottom = CURRENT @ dx, top = PREV @ dx - w, shadow right of `dx`
 */
fun resolvePageTurnLayerPlan(
    modeWireValue: String,
    viewportWidth: Double,
    dragOffsetPx: Double,
    lockedDirection: DragDirectionLock = DragDirectionLock.NONE,
): PageTurnLayerPlan {
    val w = if (viewportWidth.isFinite() && viewportWidth > 1.0) viewportWidth else 1.0
    val safeDx = if (dragOffsetPx.isFinite()) dragOffsetPx else 0.0
    val turningNext = lockedDirection == DragDirectionLock.NEXT ||
        (lockedDirection == DragDirectionLock.NONE && safeDx < 0.0)
    val clampedDx = if (turningNext) {
        clampDouble(safeDx, -w, 0.0)
    } else {
        clampDouble(safeDx, 0.0, w)
    }
    return when (modeWireValue.lowercase()) {
        "slide" -> if (turningNext) {
            val seam = clampDouble(w + clampedDx, 0.0, w)
            PageTurnLayerPlan(
                modeWireValue = "slide",
                bottomSlot = PageSlotIndex.NEXT,
                topSlot = PageSlotIndex.CURRENT,
                bottomOffsetX = round2Double(seam),
                topOffsetX = round2Double(clampedDx),
                shadowEdgeX = round2Double(seam),
                shadowToRight = false,
                turningNext = true,
            )
        } else {
            val seam = clampDouble(clampedDx, 0.0, w)
            PageTurnLayerPlan(
                modeWireValue = "slide",
                bottomSlot = PageSlotIndex.CURRENT,
                topSlot = PageSlotIndex.PREV,
                bottomOffsetX = round2Double(seam),
                topOffsetX = round2Double(seam - w),
                shadowEdgeX = round2Double(seam),
                shadowToRight = true,
                turningNext = false,
            )
        }

        "simulation" -> if (turningNext) {
            val edge = clampDouble(w + clampedDx, 0.0, w)
            PageTurnLayerPlan(
                modeWireValue = "simulation",
                bottomSlot = PageSlotIndex.NEXT,
                topSlot = PageSlotIndex.CURRENT,
                bottomOffsetX = 0.0,
                topOffsetX = 0.0,
                shadowEdgeX = round2Double(edge),
                shadowToRight = true,
                turningNext = true,
            )
        } else {
            val edge = clampDouble(clampedDx, 0.0, w)
            PageTurnLayerPlan(
                modeWireValue = "simulation",
                bottomSlot = PageSlotIndex.CURRENT,
                topSlot = PageSlotIndex.PREV,
                bottomOffsetX = 0.0,
                topOffsetX = 0.0,
                shadowEdgeX = round2Double(edge),
                shadowToRight = true,
                turningNext = false,
            )
        }

        else -> if (turningNext) {
            val seam = clampDouble(w + clampedDx, 0.0, w)
            PageTurnLayerPlan(
                modeWireValue = "slide",
                bottomSlot = PageSlotIndex.NEXT,
                topSlot = PageSlotIndex.CURRENT,
                bottomOffsetX = round2Double(seam),
                topOffsetX = round2Double(clampedDx),
                shadowEdgeX = round2Double(seam),
                shadowToRight = false,
                turningNext = true,
            )
        } else {
            val seam = clampDouble(clampedDx, 0.0, w)
            PageTurnLayerPlan(
                modeWireValue = "slide",
                bottomSlot = PageSlotIndex.CURRENT,
                topSlot = PageSlotIndex.PREV,
                bottomOffsetX = round2Double(seam),
                topOffsetX = round2Double(seam - w),
                shadowEdgeX = round2Double(seam),
                shadowToRight = true,
                turningNext = false,
            )
        }
    }
}

fun DragDirectionLock.toPageDirection(): PageDirection = when (this) {
    DragDirectionLock.NEXT -> PageDirection.NEXT
    DragDirectionLock.PREV -> PageDirection.PREV
    DragDirectionLock.NONE -> PageDirection.NONE
}

fun createPageDelegate(
    modeWireValue: String,
    physics: PageTurnPhysicsController = PageTurnPhysicsController(),
): PageDelegate = when (modeWireValue.lowercase()) {
    "simulation" -> SimulationPageDelegate(physics)
    "scroll" -> ScrollPageDelegate(physics)
    "none" -> NoAnimPageDelegate(physics)
    else -> SlidePageDelegate(physics)
}
