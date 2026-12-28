package com.omnireader.core.model

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

enum class DragDirectionLock {
    NONE,
    NEXT,
    PREV,
}

enum class PageTurnGestureOutcome {
    IGNORE,
    COMMIT_NEXT,
    COMMIT_PREV,
    CANCEL_SNAP_BACK,
    BOUNDARY_FIRST_PAGE,
    BOUNDARY_LAST_PAGE,
}

enum class ReaderTapAction {
    NONE,
    DISMISS_OVERLAY,
    PREV_PAGE,
    TOGGLE_HUD,
    NEXT_PAGE,
}

data class PageTurnPhysicsConfig(
    val touchSlop: Double = 10.0,
    val commitDistanceRatio: Double = 0.08,
    val commitVelocityThreshold: Double = 320.0,
    val pullBackCancelDistance: Double = 12.0,
    val lastMoveUpdateSlop: Double = 3.0,
    val maxRubberBandRatio: Double = 0.16,
    val rubberBandDampingRatio: Double = 0.42,
    val minAnimDurationMs: Int = 120,
    val maxAnimDurationMs: Int = 260,
    val crossChapterCooldownMs: Long = 280L,
)

data class PageTurnGestureDecision(
    val lockedDirection: DragDirectionLock,
    val outcome: PageTurnGestureOutcome,
    val clampedDragOffset: Double,
    val isRubberBand: Boolean,
)

data class AbortAnimSettlement(
    val settledPage: Int,
    val committedPendingTurn: Boolean,
    val resetOffsetToZero: Boolean,
)

/**
 * Pure deterministic final-intent page-turn gesture & physics controller aligned with
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
class PageTurnPhysicsController(
    val config: PageTurnPhysicsConfig = PageTurnPhysicsConfig(),
) {
    private var lockedDirection: DragDirectionLock = DragDirectionLock.NONE
    private var currentDragOffset: Double = 0.0
    private var isRubberBandActive: Boolean = false
    private var prevRawDx: Double = 0.0
    private var lastMoveSign: Int = 0
    private var peakSameDirDx: Double = 0.0

    fun reset() {
        lockedDirection = DragDirectionLock.NONE
        currentDragOffset = 0.0
        isRubberBandActive = false
        prevRawDx = 0.0
        lastMoveSign = 0
        peakSameDirDx = 0.0
    }

    fun getLockedDirection(): DragDirectionLock = lockedDirection
    fun getCurrentDragOffset(): Double = currentDragOffset
    fun isBoundaryRubberBand(): Boolean = isRubberBandActive
    fun getLastMoveSign(): Int = lastMoveSign

    fun tryLockDirection(dx: Double, dy: Double): DragDirectionLock {
        if (lockedDirection != DragDirectionLock.NONE) return lockedDirection
        val absX = abs(dx)
        val absY = abs(dy)
        if (absX < config.touchSlop || absX <= absY) {
            return DragDirectionLock.NONE
        }
        lockedDirection = if (dx < 0.0) DragDirectionLock.NEXT else DragDirectionLock.PREV
        prevRawDx = dx
        lastMoveSign = if (dx < 0.0) -1 else 1
        val initSameDir = if (lockedDirection == DragDirectionLock.NEXT) min(0.0, dx) else max(0.0, dx)
        peakSameDirDx = abs(initSameDir)
        return lockedDirection
    }

    fun updateDrag(
        rawDx: Double,
        viewportWidth: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): Double {
        if (lockedDirection == DragDirectionLock.NONE) {
            currentDragOffset = 0.0
            isRubberBandActive = false
            return 0.0
        }
        val stepDelta = rawDx - prevRawDx
        if (abs(stepDelta) >= config.lastMoveUpdateSlop) {
            lastMoveSign = if (stepDelta > 0.0) 1 else -1
            prevRawDx = rawDx
        }
        val vw = max(1.0, viewportWidth)
        val sameDirDx = when (lockedDirection) {
            DragDirectionLock.NEXT -> min(0.0, rawDx)
            DragDirectionLock.PREV -> max(0.0, rawDx)
            DragDirectionLock.NONE -> 0.0
        }
        val absSameDir = abs(sameDirDx)
        if (absSameDir > peakSameDirDx) {
            peakSameDirDx = absSameDir
        }
        val targetExists = if (lockedDirection == DragDirectionLock.NEXT) hasNext else hasPrev
        if (!targetExists) {
            isRubberBandActive = true
            val maxPull = vw * config.maxRubberBandRatio
            val damping = max(1.0, vw * config.rubberBandDampingRatio)
            val dampedMag = if (absSameDir == 0.0) 0.0 else maxPull * (1.0 - exp(-absSameDir / damping))
            val signed = if (lockedDirection == DragDirectionLock.NEXT) -dampedMag else dampedMag
            currentDragOffset = round2(signed)
            return currentDragOffset
        }
        isRubberBandActive = false
        val clamped = sameDirDx.coerceIn(-vw, vw)
        currentDragOffset = round2(clamped)
        return currentDragOffset
    }

    fun resolveRelease(
        finalDx: Double,
        velocityPerSec: Double,
        viewportWidth: Double,
        hasPrev: Boolean,
        hasNext: Boolean,
    ): PageTurnGestureDecision {
        if (lockedDirection == DragDirectionLock.NONE) {
            return PageTurnGestureDecision(
                lockedDirection = DragDirectionLock.NONE,
                outcome = PageTurnGestureOutcome.IGNORE,
                clampedDragOffset = 0.0,
                isRubberBand = false,
            )
        }
        val vw = max(1.0, viewportWidth)
        val offset = updateDrag(finalDx, vw, hasPrev, hasNext)
        val targetExists = if (lockedDirection == DragDirectionLock.NEXT) hasNext else hasPrev
        if (!targetExists) {
            return PageTurnGestureDecision(
                lockedDirection = lockedDirection,
                outcome = if (lockedDirection == DragDirectionLock.NEXT) {
                    PageTurnGestureOutcome.BOUNDARY_LAST_PAGE
                } else {
                    PageTurnGestureOutcome.BOUNDARY_FIRST_PAGE
                },
                clampedDragOffset = offset,
                isRubberBand = true,
            )
        }
        val expectedSign = if (lockedDirection == DragDirectionLock.NEXT) -1 else 1
        val absOffset = abs(offset)
        val pullBackAmount = max(0.0, peakSameDirDx - absOffset)
        val sameDirVelocity = if (lockedDirection == DragDirectionLock.NEXT) -velocityPerSec else velocityPerSec
        val reverseVelocity = -sameDirVelocity
        val reversedIntent =
            (lastMoveSign != 0 && lastMoveSign != expectedSign && pullBackAmount >= config.pullBackCancelDistance) ||
                reverseVelocity >= config.commitVelocityThreshold

        val passDistance = absOffset >= vw * config.commitDistanceRatio
        val passVelocity = absOffset > 0.0 && sameDirVelocity >= config.commitVelocityThreshold
        val outcome = if (!reversedIntent && (passDistance || passVelocity)) {
            if (lockedDirection == DragDirectionLock.NEXT) {
                PageTurnGestureOutcome.COMMIT_NEXT
            } else {
                PageTurnGestureOutcome.COMMIT_PREV
            }
        } else {
            PageTurnGestureOutcome.CANCEL_SNAP_BACK
        }
        return PageTurnGestureDecision(
            lockedDirection = lockedDirection,
            outcome = outcome,
            clampedDragOffset = offset,
            isRubberBand = false,
        )
    }

    fun computeDurationMs(remainingDistance: Double, viewportWidth: Double): Int {
        val vw = max(1.0, viewportWidth)
        val ratio = (abs(remainingDistance) / vw).coerceIn(0.0, 1.0)
        val raw = round(config.maxAnimDurationMs * ratio).toInt()
        return raw.coerceIn(config.minAnimDurationMs, config.maxAnimDurationMs)
    }

    companion object {
        fun evaluateStateless(
            viewportWidth: Double,
            initialDx: Double,
            initialDy: Double,
            finalDx: Double,
            velocityPerSec: Double,
            hasPrev: Boolean,
            hasNext: Boolean,
            config: PageTurnPhysicsConfig = PageTurnPhysicsConfig(),
            moveSteps: List<Double> = emptyList(),
        ): PageTurnGestureDecision {
            val ctrl = PageTurnPhysicsController(config)
            val lock = ctrl.tryLockDirection(initialDx, initialDy)
            if (lock == DragDirectionLock.NONE) {
                return PageTurnGestureDecision(
                    lockedDirection = DragDirectionLock.NONE,
                    outcome = PageTurnGestureOutcome.IGNORE,
                    clampedDragOffset = 0.0,
                    isRubberBand = false,
                )
            }
            for (stepDx in moveSteps) {
                ctrl.updateDrag(stepDx, viewportWidth, hasPrev, hasNext)
            }
            return ctrl.resolveRelease(finalDx, velocityPerSec, viewportWidth, hasPrev, hasNext)
        }

        fun evaluateAbortAnimSettlement(
            isAnimating: Boolean,
            pendingDirection: DragDirectionLock,
            currentPage: Int,
            totalPages: Int,
        ): AbortAnimSettlement {
            if (!isAnimating) {
                return AbortAnimSettlement(
                    settledPage = currentPage,
                    committedPendingTurn = false,
                    resetOffsetToZero = false,
                )
            }
            return when {
                pendingDirection == DragDirectionLock.NEXT && currentPage + 1 < totalPages -> AbortAnimSettlement(
                    settledPage = currentPage + 1,
                    committedPendingTurn = true,
                    resetOffsetToZero = true,
                )
                pendingDirection == DragDirectionLock.PREV && currentPage > 0 -> AbortAnimSettlement(
                    settledPage = currentPage - 1,
                    committedPendingTurn = true,
                    resetOffsetToZero = true,
                )
                else -> AbortAnimSettlement(
                    settledPage = currentPage,
                    committedPendingTurn = false,
                    resetOffsetToZero = true,
                )
            }
        }

        fun evaluateTapWithOverlay(
            hasOverlayOpen: Boolean,
            wasDraggingPastSlop: Boolean,
            tapXRatio: Double,
        ): ReaderTapAction {
            if (wasDraggingPastSlop) return ReaderTapAction.NONE
            if (hasOverlayOpen) return ReaderTapAction.DISMISS_OVERLAY
            return when {
                tapXRatio < 0.30 -> ReaderTapAction.PREV_PAGE
                tapXRatio > 0.70 -> ReaderTapAction.NEXT_PAGE
                else -> ReaderTapAction.TOGGLE_HUD
            }
        }

        fun easeCubicOut(t: Float): Float {
            val clamped = t.coerceIn(0f, 1f)
            val inv = 1f - clamped
            return 1f - inv * inv * inv
        }

        private fun round2(v: Double): Double = round(v * 100.0) / 100.0
    }
}

enum class GlobalBackAction {
    DISMISS_DIALOG,
    DISMISS_READER_OVERLAY,
    EXIT_FOCUS_MODE,
    CLOSE_READER,
    SWITCH_TO_BOOKSHELF,
    PROMPT_EXIT,
    EXIT_APP,
}

data class GlobalBackState(
    val hasActiveDialog: Boolean = false,
    val hasReaderOverlay: Boolean = false,
    val isReaderOpen: Boolean = false,
    val isFocusMode: Boolean = false,
    val activeTab: String = "BOOKSHELF",
    val nowMs: Long = 0L,
    val lastBackPressMs: Long = 0L,
)

data class GlobalBackDecision(
    val action: GlobalBackAction,
    val intercepted: Boolean,
)

/**
 * Unified 5-level global back navigation coordinator aligned with
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
class GlobalBackCoordinator(
    private val exitConfirmWindowMs: Long = 2000L,
) {
    private var lastRootBackPressMs: Long = 0L

    fun evaluate(state: GlobalBackState): GlobalBackDecision {
        return when {
            state.hasActiveDialog -> GlobalBackDecision(GlobalBackAction.DISMISS_DIALOG, true)
            state.hasReaderOverlay -> GlobalBackDecision(GlobalBackAction.DISMISS_READER_OVERLAY, true)
            state.isReaderOpen && state.isFocusMode -> GlobalBackDecision(GlobalBackAction.EXIT_FOCUS_MODE, true)
            state.isReaderOpen -> GlobalBackDecision(GlobalBackAction.CLOSE_READER, true)
            state.activeTab != "BOOKSHELF" -> GlobalBackDecision(GlobalBackAction.SWITCH_TO_BOOKSHELF, true)
            state.lastBackPressMs > 0L && (state.nowMs - state.lastBackPressMs) <= exitConfirmWindowMs ->
                GlobalBackDecision(GlobalBackAction.EXIT_APP, false)
            else -> GlobalBackDecision(GlobalBackAction.PROMPT_EXIT, true)
        }
    }

    fun handleBackPress(
        hasActiveDialog: Boolean,
        hasReaderOverlay: Boolean,
        isReaderOpen: Boolean,
        isFocusMode: Boolean,
        activeTab: String,
        nowMs: Long = System.currentTimeMillis(),
    ): GlobalBackDecision {
        val decision = evaluate(
            GlobalBackState(
                hasActiveDialog = hasActiveDialog,
                hasReaderOverlay = hasReaderOverlay,
                isReaderOpen = isReaderOpen,
                isFocusMode = isFocusMode,
                activeTab = activeTab,
                nowMs = nowMs,
                lastBackPressMs = lastRootBackPressMs,
            ),
        )
        lastRootBackPressMs = if (decision.action == GlobalBackAction.PROMPT_EXIT) nowMs else 0L
        return decision
    }
}
