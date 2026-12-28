package com.omnireader.core.model

import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Differentiated physical feel profiles for `cover`, `slide`, and `simulation`
 * page-turn transitions, aligned 1:1 with HarmonyOS `PageTurnPhysics.ets`.
 */
data class PageTurnModePhysicsProfile(
    val modeWire: String,
    val followGain: Double,
    val rubberBandDamping: Double,
    val commitDistanceRatio: Double,
    val commitVelocityThreshold: Double,
    val minVelocityCommitDistanceRatio: Double,
    val minCommitDurationMs: Int,
    val maxCommitDurationMs: Int,
    val minCancelDurationMs: Int,
    val maxCancelDurationMs: Int,
    val bezierX1: Double,
    val bezierY1: Double,
    val bezierX2: Double,
    val bezierY2: Double,
)

object PageTurnPhysics {
    val SLIDE = PageTurnModePhysicsProfile(
        modeWire = "slide",
        followGain = 1.0,
        rubberBandDamping = 0.28,
        commitDistanceRatio = 0.20,
        commitVelocityThreshold = 380.0,
        minVelocityCommitDistanceRatio = 0.04,
        minCommitDurationMs = 280,
        maxCommitDurationMs = 360,
        minCancelDurationMs = 180,
        maxCancelDurationMs = 260,
        bezierX1 = 0.28,
        bezierY1 = 0.12,
        bezierX2 = 0.22,
        bezierY2 = 1.0,
    )

    val SIMULATION = PageTurnModePhysicsProfile(
        modeWire = "simulation",
        followGain = 1.0,
        rubberBandDamping = 0.28,
        commitDistanceRatio = 0.22,
        commitVelocityThreshold = 400.0,
        minVelocityCommitDistanceRatio = 0.04,
        minCommitDurationMs = 310,
        maxCommitDurationMs = 340,
        minCancelDurationMs = 240,
        maxCancelDurationMs = 300,
        bezierX1 = 0.28,
        bezierY1 = 0.42,
        bezierX2 = 0.40,
        bezierY2 = 1.0,
    )

    const val WIDE_SCREEN_MAX_COMMIT_DISTANCE_DP: Double = 160.0
    const val MAX_EFFECTIVE_DRAG_SPAN_DP: Double = 720.0
    const val MAX_DUAL_COLUMN_DRAG_SPAN_DP: Double = 420.0
    const val SIMULATION_COMMIT_PROGRESS_THRESHOLD: Double = 0.22
    const val DUAL_COLUMN_SIMULATION_COMMIT_PROGRESS_THRESHOLD: Double = 0.15
    const val DUAL_COLUMN_SIMULATION_COMMIT_VEL_DP: Double = 320.0
    const val SIMULATION_REVERSE_CANCEL_VEL_DP: Double = -350.0

    fun computeEffectiveDragSpanPx(
        viewportWidthPx: Double,
        density: Double = 1.0,
        columnCount: Int = 1,
    ): Double {
        val w = if (viewportWidthPx.isFinite() && viewportWidthPx > 1.0) viewportWidthPx else 1.0
        val d = if (density.isFinite() && density > 0.0) density else 1.0
        if (columnCount >= 2) {
            val capped = MAX_DUAL_COLUMN_DRAG_SPAN_DP * d
            val raw = w * 0.48
            return if (raw < capped) raw else capped
        }
        val capped = MAX_EFFECTIVE_DRAG_SPAN_DP * d
        val raw = w * 0.85
        return if (raw < capped) raw else capped
    }

    fun computeRelativeDragProgress(
        downX: Double,
        touchX: Double,
        effectiveSpanPx: Double,
        forward: Boolean,
    ): Double {
        if (!downX.isFinite() || !touchX.isFinite()) return 0.0
        val span = if (effectiveSpanPx.isFinite() && effectiveSpanPx > 1.0) effectiveSpanPx else 1.0
        val delta = if (forward) (downX - touchX) else (touchX - downX)
        return (delta / span).coerceIn(0.0, 1.0)
    }

    fun shouldCommitSimulationProgress(
        progress: Double,
        signedVelocityDpPerSec: Double,
        columnCount: Int = 1,
    ): Boolean {
        val p = if (progress.isFinite()) progress.coerceIn(0.0, 1.0) else 0.0
        val v = if (signedVelocityDpPerSec.isFinite()) signedVelocityDpPerSec else 0.0
        if (p <= 0.0) return false
        val distThreshold = if (columnCount >= 2) {
            DUAL_COLUMN_SIMULATION_COMMIT_PROGRESS_THRESHOLD
        } else {
            SIMULATION_COMMIT_PROGRESS_THRESHOLD
        }
        if (p >= distThreshold && v > SIMULATION_REVERSE_CANCEL_VEL_DP) return true
        val velThreshold = if (columnCount >= 2) {
            DUAL_COLUMN_SIMULATION_COMMIT_VEL_DP
        } else {
            SIMULATION.commitVelocityThreshold
        }
        return v >= velThreshold && p >= SIMULATION.minVelocityCommitDistanceRatio
    }

    fun computeCommitDistanceThresholdDp(modeWire: String, viewportWidthDp: Double): Double {
        val p = profileForMode(modeWire)
        val w = if (viewportWidthDp.isFinite() && viewportWidthDp > 1.0) viewportWidthDp else 1.0
        val ratioDist = w * p.commitDistanceRatio
        return if (ratioDist < WIDE_SCREEN_MAX_COMMIT_DISTANCE_DP) ratioDist else WIDE_SCREEN_MAX_COMMIT_DISTANCE_DP
    }

    fun profileForMode(modeWire: String): PageTurnModePhysicsProfile = when (modeWire.trim().lowercase()) {
        "simulation" -> SIMULATION
        else -> SLIDE
    }

    fun evaluateCubicBezier(x1: Double, y1: Double, x2: Double, y2: Double, tRaw: Double): Double {
        if (!tRaw.isFinite() || tRaw <= 0.0) return 0.0
        if (tRaw >= 1.0) return 1.0
        var lo = 0.0
        var hi = 1.0
        var u = tRaw
        for (i in 0 until 14) {
            u = 0.5 * (lo + hi)
            val inv = 1.0 - u
            val x = 3.0 * inv * inv * u * x1 + 3.0 * inv * u * u * x2 + u * u * u
            if (x < tRaw) lo = u else hi = u
        }
        u = 0.5 * (lo + hi)
        val inv = 1.0 - u
        return (3.0 * inv * inv * u * y1 + 3.0 * inv * u * u * y2 + u * u * u).coerceIn(0.0, 1.0)
    }

    fun easeForMode(modeWire: String, t: Float): Float {
        val p = profileForMode(modeWire)
        return evaluateCubicBezier(p.bezierX1, p.bezierY1, p.bezierX2, p.bezierY2, t.toDouble()).toFloat()
    }

    fun computeCommitDurationMs(
        modeWire: String,
        remainingPx: Double,
        viewportWidthPx: Double,
        releaseVelocityDpPerSec: Double = 0.0,
    ): Int {
        val p = profileForMode(modeWire)
        val w = if (viewportWidthPx.isFinite() && viewportWidthPx > 1.0) viewportWidthPx else 1.0
        val rem = if (remainingPx.isFinite()) abs(remainingPx) else w
        val ratio = (rem / w).coerceIn(0.0, 1.0)
        val velBoost = if (releaseVelocityDpPerSec.isFinite()) {
            (abs(releaseVelocityDpPerSec) / 2400.0).coerceIn(0.0, 0.28)
        } else {
            0.0
        }
        val effectiveRatio = (ratio * (1.0 - velBoost)).coerceIn(0.0, 1.0)
        val raw = p.minCommitDurationMs + (p.maxCommitDurationMs - p.minCommitDurationMs) * effectiveRatio
        return raw.roundToInt().coerceIn(p.minCommitDurationMs, p.maxCommitDurationMs)
    }

    fun computeCancelDurationMs(
        modeWire: String,
        remainingPx: Double,
        viewportWidthPx: Double,
    ): Int {
        val p = profileForMode(modeWire)
        val w = if (viewportWidthPx.isFinite() && viewportWidthPx > 1.0) viewportWidthPx else 1.0
        val rem = if (remainingPx.isFinite()) abs(remainingPx) else w
        val ratio = (rem / w).coerceIn(0.0, 1.0)
        val raw = p.minCancelDurationMs + (p.maxCancelDurationMs - p.minCancelDurationMs) * ratio
        return raw.roundToInt().coerceIn(p.minCancelDurationMs, p.maxCancelDurationMs)
    }

    fun shouldCommitTurn(
        modeWire: String,
        dxDp: Double,
        velocityXPerSec: Double,
        viewportWidthDp: Double,
        forward: Boolean,
    ): Boolean {
        val p = profileForMode(modeWire)
        val w = if (viewportWidthDp.isFinite() && viewportWidthDp > 1.0) viewportWidthDp else 1.0
        val signedDx = if (forward) -dxDp else dxDp
        val signedVel = if (forward) -velocityXPerSec else velocityXPerSec
        if (signedDx <= 0.0) return false
        return signedDx >= computeCommitDistanceThresholdDp(modeWire, w) ||
            (signedVel >= p.commitVelocityThreshold && signedDx >= w * p.minVelocityCommitDistanceRatio)
    }

    fun applySimulationSpineTension(rawX: Float, viewWidth: Float): Float {
        if (!rawX.isFinite() || !viewWidth.isFinite() || viewWidth <= 1f) return rawX
        val spineThreshold = viewWidth * 0.15f
        return if (rawX in 0f..spineThreshold) {
            val deficit = spineThreshold - rawX
            rawX + deficit * 0.18f
        } else {
            rawX
        }
    }
}
