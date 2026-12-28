package com.omnireader.feature.ui.reader

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

enum class SimulationGrabRegion {
    TOP,
    MIDDLE,
    BOTTOM,
}

/**
 * Stateful 2D curl/fold gesture tracker aligned with `ReaderEmulationFlipPainter.ets`,
 * keeping continuous finger-to-release-to-settle interpolation across top/middle/bottom starts.
 */
class SimulationCurlGestureState {
    companion object {
        private const val MODE_TRAJECTORY = 0
        private const val MODE_DRAGGING = 1
        private const val MODE_RELEASED = 2
    }

    private var cornerMode: Int = MODE_TRAJECTORY
    private var grabY: Float = -1f
    private var fingerX: Float = 0f
    private var fingerY: Float = 0f
    private var lastCornerX: Float = 0f
    private var lastCornerY: Float = 0f
    private var lastCornerProgress: Float = -1f
    private var releaseCornerX: Float = 0f
    private var releaseCornerY: Float = 0f
    private var releaseAnchorY: Float = -1f
    private var releaseProgress: Float = 0f
    private var releaseAnimT: Float = -1f
    private var releaseTargetCommit: Boolean = true
    private var releaseTiltRatio: Float = 0f
    private var lastViewW: Float = 0f
    private var lastViewH: Float = 0f
    private var dragStartX: Float = -1f
    private var lastAnchorY: Float = -1f
    private var lockedAnchorTop: Boolean = false
    private val constrainScratch = FloatArray(2)
    var grabRegion: SimulationGrabRegion = SimulationGrabRegion.MIDDLE
        private set

    fun isReleased(): Boolean = cornerMode == MODE_RELEASED

    fun getReleaseCornerX(): Float = releaseCornerX

    fun getReleaseCornerY(): Float = releaseCornerY

    fun getLastCornerX(): Float = lastCornerX

    fun getLastCornerY(): Float = lastCornerY

    fun hasLastCorner(): Boolean = lastCornerProgress >= 0f

    fun getReleaseAnimT(): Float = releaseAnimT

    fun isReleaseTargetCommit(): Boolean = releaseTargetCommit

    fun getAnchorCornerX(w: Float, mirrored: Boolean): Float = if (mirrored) -1.02f * w else w

    fun getAnchorCornerY(h: Float): Float = if (grabY >= 0f) {
        grabY.coerceIn(h * 0.08f, h * 0.92f)
    } else {
        when (grabRegion) {
            SimulationGrabRegion.TOP -> 0f
            SimulationGrabRegion.MIDDLE -> h * 0.5f
            SimulationGrabRegion.BOTTOM -> h
        }
    }

    fun getRemainingCancelDistance(w: Float, h: Float, mirrored: Boolean): Float {
        if (lastCornerProgress < 0f) return 0f
        return hypot(lastCornerX - getAnchorCornerX(w, mirrored), lastCornerY - getAnchorCornerY(h))
    }

    fun setReleaseAnimProgress(t: Float) {
        if (!t.isFinite()) return
        releaseAnimT = t.coerceIn(0f, 1f)
    }

    fun beginGesture(startY: Float, viewHeight: Float) {
        cornerMode = MODE_TRAJECTORY
        lastCornerProgress = -1f
        releaseAnimT = -1f
        releaseTargetCommit = true
        releaseTiltRatio = 0f
        val safeH = max(1f, viewHeight)
        lastViewH = safeH
        dragStartX = -1f
        lastAnchorY = -1f
        releaseAnchorY = -1f
        grabY = startY.coerceIn(safeH * 0.04f, safeH * 0.96f)
        fingerY = grabY
        grabRegion = when {
            startY < safeH / 3f -> SimulationGrabRegion.TOP
            startY > safeH * 2f / 3f -> SimulationGrabRegion.BOTTOM
            else -> SimulationGrabRegion.MIDDLE
        }
        lockedAnchorTop = startY < safeH * 0.5f
    }

    fun dragTo(x: Float, y: Float, viewHeight: Float, viewWidth: Float = 0f) {
        if (!x.isFinite() || !y.isFinite()) return
        val safeH = max(1f, viewHeight)
        lastViewH = safeH
        if (viewWidth > 0f && viewWidth.isFinite()) {
            lastViewW = viewWidth
        }
        if (cornerMode != MODE_DRAGGING && grabY < 0f) {
            grabY = y.coerceIn(safeH * 0.04f, safeH * 0.96f)
            grabRegion = when {
                y < safeH / 3f -> SimulationGrabRegion.TOP
                y > safeH * 2f / 3f -> SimulationGrabRegion.BOTTOM
                else -> SimulationGrabRegion.MIDDLE
            }
            lockedAnchorTop = y < safeH * 0.5f
        }
        if (cornerMode == MODE_DRAGGING) {
            // Direct 1:1 finger tracking (no artificial spine pushback distorting follow-through)
            fingerX = x
            fingerY = y
        } else {
            dragStartX = x
            fingerX = x
            fingerY = y
        }
        cornerMode = MODE_DRAGGING
    }

    fun release(commitTurn: Boolean = true) {
        if (cornerMode != MODE_DRAGGING) {
            reset()
            return
        }
        if (lastCornerProgress < 0f) {
            val safeW = max(1f, lastViewW)
            val safeH = max(1f, lastViewH)
            val startRef = if (dragStartX >= 0f) dragStartX else fingerX
            val dxSigned = fingerX - startRef
            val rawX = if (dxSigned <= 0f) {
                (safeW - 2f * (-dxSigned)).coerceIn(-safeW, safeW)
            } else {
                (-safeW + 2f * dxSigned).coerceIn(-safeW, safeW)
            }
            val fy = computeStableDragAnchorY(rawX, safeW, safeH)
            val relAy = computeRelativeCornerAy(rawX, fingerY, fy, safeW, safeH)
            constrainCurlCorner(rawX, relAy, safeW, fy, safeW, safeH, constrainScratch)
            releaseCornerX = constrainScratch[0]
            releaseCornerY = constrainScratch[1]
            releaseAnchorY = fy
            releaseProgress = 0.05f
        } else {
            releaseCornerX = lastCornerX
            releaseCornerY = lastCornerY
            releaseAnchorY = if (lastAnchorY >= 0f) lastAnchorY else lastCornerY
            releaseProgress = lastCornerProgress
        }
        releaseTiltRatio = getDragTiltRatio(if (lastViewH > 0f) lastViewH else 600f)
        releaseTargetCommit = commitTurn
        releaseAnimT = 0f
        cornerMode = MODE_RELEASED
    }

    fun getDragTiltRatio(viewHeight: Float): Float {
        if (cornerMode == MODE_TRAJECTORY) {
            return 0f
        }
        if (cornerMode == MODE_RELEASED) {
            if (!releaseTargetCommit && releaseAnimT >= 0f) {
                return releaseTiltRatio * max(0f, 1f - releaseAnimT)
            }
            return releaseTiltRatio
        }
        val safeH = max(1f, viewHeight)
        val baseGrabY = if (grabY >= 0f) grabY else safeH * 0.5f
        val regionBias = when (grabRegion) {
            SimulationGrabRegion.TOP -> 0.26f
            SimulationGrabRegion.BOTTOM -> -0.26f
            SimulationGrabRegion.MIDDLE -> 0f
        }
        val fingerDrift = (baseGrabY - fingerY) / (safeH * 0.65f)
        return (regionBias + fingerDrift).coerceIn(-1f, 1f)
    }

    /**
     * Resolves the stable corner anchor Y on the right edge (`fx = w`):
     * - Anchoring to the real page corner (`0` for upper, `h` for lower) eliminates the
     *   20x geometric fold-line explosion (`xTop` jumping 40-50%W on a 20px diagonal nudge).
     * - Middle-third grabs anchor to `grabY` so horizontal swipes remain straight and calm.
     */
    private fun computeStableDragAnchorY(rawAx: Float, safeW: Float, safeH: Float): Float {
        val gY = if (grabY >= 0f) grabY.coerceIn(safeH * 0.04f, safeH * 0.96f) else safeH * 0.5f
        val gNorm = (gY / safeH).coerceIn(0f, 1f)
        return when {
            gNorm < 0.38f -> 0f
            gNorm > 0.62f -> safeH
            else -> gY
        }
    }

    /**
     * Converts absolute finger Y into a smooth relative vertical offset from `grabY` anchored
     * to `fy`, guaranteeing `ax = fx && ay = fy` (exact 0px flat sheet) at drag start regardless
     * of where inside the upper/lower/middle zone the user touched down.
     */
    private fun computeRelativeCornerAy(
        rawAx: Float,
        rawFingerY: Float,
        fy: Float,
        safeW: Float,
        safeH: Float,
    ): Float {
        val gY = if (grabY >= 0f) grabY.coerceIn(safeH * 0.04f, safeH * 0.96f) else safeH * 0.5f
        val gNorm = (gY / safeH).coerceIn(0f, 1f)
        val rawDy = rawFingerY - gY
        val liftR = max(0f, safeW - rawAx)
        val naturalBias = when {
            gNorm < 0.38f -> min(liftR * 0.08f, safeH * 0.03f)
            gNorm > 0.62f -> -min(liftR * 0.08f, safeH * 0.03f)
            else -> 0f
        }
        val maxVertReach = safeH * 0.85f
        val relDy = when {
            gNorm < 0.38f -> rawDy.coerceIn(0f, maxVertReach)
            gNorm > 0.62f -> rawDy.coerceIn(-maxVertReach, 0f)
            else -> {
                val kneeT = (abs(rawDy) / (safeH * 0.09f)).coerceIn(0f, 1f)
                val knee = kneeT * kneeT * (3f - 2f * kneeT)
                (rawDy * (0.12f + 0.60f * knee)).coerceIn(-safeH * 0.45f, safeH * 0.45f)
            }
        }
        return fy + relDy + naturalBias
    }

    /**
     * Projects raw corner `(rawAx, rawAy)` onto the physically valid paper-curl domain:
     * 1. Soft-tapers `|ay - fy|` near the right (`fx`) edge so small lifts stay calm and never
     *    whip vertically from tiny finger tremor.
     * 2. Strictly preserves fold sign for TOP (`ay >= fy`) and BOTTOM (`ay <= fy`) grabs so
     *    small reverse tremors never flip a corner 180 degrees to the opposite corner.
     * 3. Smoothly levels `|ay - fy|` toward `0` over the left `0.45W` (`smoothstep`).
     * 4. Enforces left-spine inextensibility circles centered at `(0, fy)`, `(0, 0)`, and `(0, h)`.
     */
    private fun constrainCurlCorner(
        rawAx: Float,
        rawAy: Float,
        fx: Float,
        fy: Float,
        safeW: Float,
        safeH: Float,
        outPair: FloatArray,
    ) {
        var ax = rawAx.coerceIn(-safeW, safeW)
        val gY = if (grabY >= 0f) grabY.coerceIn(safeH * 0.04f, safeH * 0.96f) else safeH * 0.5f
        val gNorm = (gY / safeH).coerceIn(0f, 1f)
        val isTop = gNorm < 0.38f
        val isBot = gNorm > 0.62f
        val isMiddle = !isTop && !isBot

        val liftFromRight = max(0f, fx - ax)
        val liftFromLeft = max(0f, ax + safeW)
        val rightT = (liftFromRight / (safeW * (if (isMiddle) 0.30f else 0.18f))).coerceIn(0f, 1f)
        val rightSmooth = rightT * rightT * (3f - 2f * rightT)
        val rightCap = liftFromRight * (if (isMiddle) (0.06f + 1.09f * rightSmooth) else (0.28f + 0.87f * rightSmooth))
        val leftT = (liftFromLeft / (safeW * 0.45f)).coerceIn(0f, 1f)
        val leftEase = leftT * leftT * (3f - 2f * leftT)
        val softLeftCap = safeH * 0.85f * leftEase
        val maxDy = min(safeH * 0.85f, min(rightCap, softLeftCap))
        var ay = fy + (rawAy - fy).coerceIn(-maxDy, maxDy)
        if (isTop && ay < fy) ay = fy
        if (isBot && ay > fy) ay = fy

        for (pass in 0 until 2) {
            val dx0 = ax
            val dy0 = ay - fy
            val d0 = hypot(dx0, dy0)
            if (d0 > safeW && d0 > 1e-4f) {
                val s = safeW / d0
                ax = dx0 * s
                ay = fy + dy0 * s
            }
            val limTop = hypot(safeW, fy)
            val dTop = hypot(ax, ay)
            if (dTop > limTop && dTop > 1e-4f) {
                val s = limTop / dTop
                ax *= s
                ay *= s
            }
            val limBot = hypot(safeW, safeH - fy)
            val dyBot = ay - safeH
            val dBot = hypot(ax, dyBot)
            if (dBot > limBot && dBot > 1e-4f) {
                val s = limBot / dBot
                ax *= s
                ay = safeH + dyBot * s
            }
        }

        outPair[0] = ax.coerceIn(-safeW, safeW)
        outPair[1] = ay
    }

    /**
     * Resolves unified continuous single-column page-curl parameters into [out5] with zero allocations:
     * - `[0..1] = (ax, ay)` constrained dragged / animated corner point (1:1 crease follow across full width)
     * - `[2..3] = (fx, fy)` stable right-edge anchor point (`fx = w`, `fy` anchored to grab/corner)
     * - `[4] = modeCode`: always `0f` (unified continuous bisector paper-curl; zero mode lock)
     */
    fun resolvePageCurlTouchAndCorner(
        w: Float,
        h: Float,
        progress: Float,
        turningNext: Boolean,
        out5: FloatArray,
    ) {
        val safeW = max(1f, w)
        val safeH = max(1f, h)
        val p = progress.coerceIn(0f, 1f)
        val fx = safeW

        if (cornerMode == MODE_TRAJECTORY) {
            val u = if (turningNext) p else (1f - p)
            val ax = safeW * (1f - 2.12f * u)
            val arch = kotlin.math.sin(kotlin.math.PI * u.toDouble()).toFloat()
            val liftY = min(safeH * 0.24f, safeW * 0.45f) * arch
            when (grabRegion) {
                SimulationGrabRegion.TOP -> {
                    out5[0] = ax
                    out5[1] = liftY
                    out5[2] = fx
                    out5[3] = 0f
                    out5[4] = 0f
                }
                SimulationGrabRegion.BOTTOM -> {
                    out5[0] = ax
                    out5[1] = safeH - liftY
                    out5[2] = fx
                    out5[3] = safeH
                    out5[4] = 0f
                }
                SimulationGrabRegion.MIDDLE -> {
                    out5[0] = ax
                    out5[1] = safeH * 0.5f
                    out5[2] = fx
                    out5[3] = safeH * 0.5f
                    out5[4] = 0f
                }
            }
            return
        }

        if (cornerMode == MODE_DRAGGING) {
            // 1:1 crease-follow mapping across the full page width (-w..w):
            // crease midX = (ax + w) / 2 moves 1:1 with relative finger displacement deltaX.
            val rawTargetX = if (turningNext) {
                val startRef = if (dragStartX >= 0f) dragStartX else safeW
                val deltaX = (startRef - fingerX).coerceAtLeast(0f)
                (safeW - 2f * deltaX).coerceIn(-safeW, safeW)
            } else {
                val startRef = if (dragStartX >= 0f) dragStartX else 0f
                val deltaX = (fingerX - startRef).coerceAtLeast(0f)
                (-safeW + 2f * deltaX).coerceIn(-safeW, safeW)
            }
            val fy = computeStableDragAnchorY(rawTargetX, safeW, safeH)
            val relAy = computeRelativeCornerAy(rawTargetX, fingerY, fy, safeW, safeH)
            constrainCurlCorner(rawTargetX, relAy, fx, fy, safeW, safeH, constrainScratch)
            val resolvedAx = constrainScratch[0]
            val resolvedAy = constrainScratch[1]
            lastCornerX = resolvedAx
            lastCornerY = resolvedAy
            lastAnchorY = fy
            lastCornerProgress = p
            out5[0] = resolvedAx
            out5[1] = resolvedAy
            out5[2] = fx
            out5[3] = fy
            out5[4] = 0f
            return
        }

        // MODE_RELEASED: continue seamlessly from exact last rendered corner and glide
        // every remaining corner cleanly off-screen without 1-frame snap-cut.
        val t = if (releaseAnimT >= 0f) releaseAnimT.coerceIn(0f, 1f) else p
        val startX = releaseCornerX.coerceIn(-safeW, safeW)
        val fy = (if (releaseAnchorY >= 0f) releaseAnchorY else safeH * 0.5f).coerceIn(0f, safeH)
        val startY = releaseCornerY
        val toFlatRight = (turningNext && !releaseTargetCommit) || (!turningNext && releaseTargetCommit)
        val targetX = if (toFlatRight) safeW else (-safeW * 1.12f)
        val targetY = fy
        val yRaw = if (toFlatRight) t.coerceIn(0f, 1f) else (t * 1.25f).coerceIn(0f, 1f)
        val yEase = if (toFlatRight) yRaw else (yRaw * yRaw * (3f - 2f * yRaw))
        val ax = startX + (targetX - startX) * t
        val ay = startY + (targetY - startY) * yEase
        lastCornerX = ax
        lastCornerY = ay
        lastAnchorY = fy
        lastCornerProgress = p
        out5[0] = ax
        out5[1] = ay
        out5[2] = fx
        out5[3] = fy
        out5[4] = 0f
    }

    /**
     * Records the exact post-constraint corner `(ax, ay)` rendered on screen so `release()`
     * continues from the exact visual position with zero discontinuity.
     */
    fun recordRenderedCurlCorner(ax: Float, ay: Float, progress: Float) {
        if (cornerMode == MODE_DRAGGING && ax.isFinite() && ay.isFinite()) {
            lastCornerX = ax
            lastCornerY = ay
            lastCornerProgress = progress.coerceIn(0f, 1f)
        }
    }

    fun reset() {
        cornerMode = MODE_TRAJECTORY
        lastCornerProgress = -1f
        releaseAnimT = -1f
        releaseTargetCommit = true
        releaseTiltRatio = 0f
        grabY = -1f
        lastAnchorY = -1f
        releaseAnchorY = -1f
        dragStartX = -1f
        lockedAnchorTop = false
        grabRegion = SimulationGrabRegion.MIDDLE
    }

    internal fun computeGrabAndTarget(
        w: Float,
        h: Float,
        progress: Float,
        mirrored: Boolean,
        density: Float,
    ): FloatArray {
        val gX = w
        val startX = if (mirrored) -1.02f * w else w
        val endX = if (mirrored) w else -1.02f * w
        if (cornerMode == MODE_TRAJECTORY) {
            // Click / volume-key turns use a pure vertical-axis horizontal roll
            val trajGY = h * 0.5f
            val trajX = startX + (endX - startX) * progress
            return floatArrayOf(gX, trajGY, trajX, trajGY)
        }
        val gY = if (grabY >= 0f) {
            grabY.coerceIn(h * 0.08f, h * 0.92f)
        } else {
            when (grabRegion) {
                SimulationGrabRegion.TOP -> 0f
                SimulationGrabRegion.MIDDLE -> h * 0.5f
                SimulationGrabRegion.BOTTOM -> h
            }
        }
        val minBoundX = min(startX, endX)
        var tx = startX
        var ty = gY
        if (cornerMode == MODE_DRAGGING) {
            val ramp = ((progress * w) / max(1f, 36f * density)).coerceIn(0f, 1f)
            val follow = ramp * ramp * (3f - 2f * ramp)
            // Full-width drag mapping: dragging to ~15% opposite edge smoothly advances crease near screen edge
            val dragSpan = max(1f, w * 0.85f)
            val desiredTx = if (mirrored) {
                val dragRatio = (fingerX / dragSpan).coerceIn(0f, 1f)
                startX + ((gX - 0.5f) - startX) * dragRatio
            } else {
                val dragRatio = ((w - fingerX) / dragSpan).coerceIn(0f, 1f)
                w + (endX - w) * dragRatio
            }
            tx = (startX + (desiredTx - startX) * follow).coerceIn(minBoundX, gX - 0.5f)
            // Direct 1:1 finger-Y curl tracking + natural corner lift when grabbed near top/bottom edge
            val rawDy = fingerY - gY
            val dragFrac = ((if (mirrored) tx else (w - tx)) / max(1f, w)).coerceIn(0f, 1f)
            val cornerBias = when (grabRegion) {
                SimulationGrabRegion.BOTTOM -> -(gY - h * 0.5f) * 0.48f * sin(Math.PI.toFloat() * dragFrac)
                SimulationGrabRegion.TOP -> (h * 0.5f - gY) * 0.48f * sin(Math.PI.toFloat() * dragFrac)
                SimulationGrabRegion.MIDDLE -> 0f
            }
            ty = (gY + (rawDy + cornerBias) * follow).coerceIn(0f, h)

            // Left spine constraint circle centered at (0, gY) with radius W + corner bounds
            val dxSpine = tx
            val dySpine = ty - gY
            val distSpine = hypot(dxSpine, dySpine)
            if (distSpine > w && distSpine > 0.001f) {
                tx = dxSpine * w / distSpine
                ty = gY + dySpine * w / distSpine
            }
            for (pass in 0 until 2) {
                for (i in 0 until 2) {
                    val spineY = if (i == 0) 0f else h
                    val limit = hypot(gX, gY - spineY)
                    val dist = hypot(tx, ty - spineY)
                    if (dist > limit && dist > 0.001f) {
                        tx = tx * limit / dist
                        ty = spineY + (ty - spineY) * limit / dist
                    }
                }
            }
        } else if (releaseAnimT >= 0f) {
            val t = releaseAnimT.coerceIn(0f, 1f)
            if (releaseTargetCommit) {
                tx = releaseCornerX + (endX - releaseCornerX) * t
                val targetTy = h * 0.5f
                ty = releaseCornerY + (targetTy - releaseCornerY) * t
            } else {
                tx = releaseCornerX + (startX - releaseCornerX) * t
                ty = releaseCornerY + (gY - releaseCornerY) * t
            }
        } else if (progress >= releaseProgress) {
            val rem = max(0.0001f, 1f - releaseProgress)
            val t = ((progress - releaseProgress) / rem).coerceIn(0f, 1f)
            tx = releaseCornerX + (endX - releaseCornerX) * t
            if (!mirrored) {
                val relDx = max(1f, abs(gX - releaseCornerX))
                val relSlope = ((releaseCornerY - gY) / relDx).coerceIn(-0.90f, 0.90f)
                val targetTy = (releaseCornerY + relSlope * abs(endX - releaseCornerX) * 0.35f).coerceIn(0f, h)
                ty = releaseCornerY + (targetTy - releaseCornerY) * t
            } else {
                val tyT = min(1f, t * 1.35f)
                ty = releaseCornerY + (gY - releaseCornerY) * tyT
            }
        } else {
            val t = (progress / max(0.0001f, releaseProgress)).coerceIn(0f, 1f)
            tx = startX + (releaseCornerX - startX) * t
            ty = gY + (releaseCornerY - gY) * t
        }
        val absDxFinal = max(1f, gX - tx)
        val maxTiltFinal = if (mirrored) {
            min(h * 0.45f, absDxFinal * 0.72f)
        } else {
            min(h * 0.45f, absDxFinal * 0.90f)
        }
        ty = (gY + (ty - gY).coerceIn(-maxTiltFinal, maxTiltFinal)).coerceIn(0f, h)
        lastCornerX = tx
        lastCornerY = ty
        lastCornerProgress = progress
        return floatArrayOf(gX, gY, tx, ty)
    }

    private fun cornerArcY(w: Float, h: Float, ax: Float, endX: Float, topCorner: Boolean): Float {
        val radius = 0.6f * w
        val centerX = w - radius
        val offset = if (ax >= centerX) {
            sqrt(max(0f, radius * radius - (ax - centerX) * (ax - centerX)))
        } else {
            val fall = min(1f, (centerX - ax) / max(1f, centerX - endX))
            radius * cos(fall * Math.PI.toFloat() * 0.5f)
        }
        return (if (topCorner) offset else h - offset).coerceIn(1f, max(1f, h - 1f))
    }
}

internal const val BOOK_SPINE_GUTTER_WIDTH_DP = 22f

internal fun computeCenterSpinePeakAlpha(
    isDark: Boolean,
    themeWire: String = "sepia",
): Float {
    val norm = themeWire.lowercase()
    return when {
        isDark || norm == "dark" -> 0.260f
        norm == "light" || norm == "green" -> 0.070f
        else -> 0.078f
    }
}

internal fun easeSimulationReleaseProgress(rawT: Float): Float {
    if (!rawT.isFinite() || rawT <= 0f) return 0f
    if (rawT >= 1f) return 1f
    // Velocity-matched pure deceleration curve (initial slope ~1.0x, zero frame-1 lunge)
    return com.omnireader.core.model.PageTurnPhysics
        .evaluateCubicBezier(0.25, 0.25, 0.30, 1.0, rawT.toDouble())
        .toFloat()
        .coerceIn(0f, 1f)
}

internal fun computeSimulationReleaseDurationMs(
    remainingVisualPx: Float,
    totalSpanPx: Float,
    releaseVelDpPerSec: Double,
    isCommit: Boolean,
): Int {
    val safeTotal = max(1f, totalSpanPx)
    val safeRem = if (remainingVisualPx.isFinite()) abs(remainingVisualPx) else safeTotal
    val ratio = (safeRem / safeTotal).coerceIn(0f, 1f)
    val velBoost = if (releaseVelDpPerSec.isFinite()) {
        (abs(releaseVelDpPerSec) / 2800.0).coerceIn(0.0, 0.25)
    } else {
        0.0
    }
    val minDur = if (isCommit) 240 else 200
    val maxDur = if (isCommit) 320 else 280
    val base = minDur + (maxDur - minDur) * ratio
    return (base * (1.0 - velBoost)).roundToInt().coerceIn(minDur, maxDur)
}
