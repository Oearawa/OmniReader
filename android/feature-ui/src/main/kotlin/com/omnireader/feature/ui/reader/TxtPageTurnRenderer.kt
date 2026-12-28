package com.omnireader.feature.ui.reader

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path as AndroidPath
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import com.omnireader.core.model.DragDirectionLock
import com.omnireader.core.model.PageSlotIndex
import com.omnireader.core.model.resolvePageTurnLayerPlan
import com.omnireader.engine.reader.txt.PageTurnFrameSnapshot
import com.omnireader.engine.reader.txt.TypographyConfig
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

private val SHADOW_RIGHT_STOPS = floatArrayOf(0f, 0.45f, 1f)
private val SHADOW_LEFT_STOPS = floatArrayOf(0f, 0.55f, 1f)
private val FLAP_BACK_STOPS = floatArrayOf(0f, 0.32f, 0.75f, 1f)

/**
 * Pure Android `Canvas` compositor rendering 3-slot offscreen `Bitmap`s across all 5 page-turn
 * `PageDelegate` modes directly inside a native hardware-accelerated `View.onDraw`,
 * enforcing `resolvePageTurnLayerPlan` Z-order with zero Compose recomposition.
 */
fun drawPageTurnToAndroidCanvas(
    canvas: Canvas,
    widthPx: Float,
    heightPx: Float,
    slots: PageTurnFrameSnapshot,
    offscreenCache: AndroidTxtOffscreenSlotCache,
    mode: PageTurnMode,
    theme: TxtThemePalette,
    dragOffsetPx: Float,
    scrollOffsetPx: Float,
    lockedDirection: DragDirectionLock,
    isRubberBand: Boolean,
    typography: TypographyConfig,
    bodyPaint: Paint,
    metaPaint: Paint,
    curlState: SimulationCurlGestureState? = null,
    density: Float = 1f,
    scrollContext: AndroidScrollRenderContext? = null,
    streamScrollY: Float = 0f,
) {
    val wInt = widthPx.roundToInt()
    val hInt = heightPx.roundToInt()
    if (wInt <= 0 || hInt <= 0) return

    val resolvedColors = offscreenCache.getResolvedThemeColors(theme)
    if (mode == PageTurnMode.SCROLL && scrollContext != null) {
        drawScrollLineStreamToCanvas(
            canvas = canvas,
            widthPx = widthPx,
            heightPx = heightPx,
            scrollContext = scrollContext,
            streamScrollY = streamScrollY,
            typography = typography,
            resolvedColors = resolvedColors,
            bodyPaint = bodyPaint,
            metaPaint = metaPaint,
            bgPaint = offscreenCache.getRubberBackPaint(),
            shaderPaint = offscreenCache.getScratchShaderPaint(),
            density = density,
        )
        return
    }

    if (slots.current == null) return

    val isRestingFrame = mode != PageTurnMode.SCROLL && abs(dragOffsetPx) < 0.5f
    val (prevBmp, curBmp, nextBmp) = offscreenCache.syncAndGetBitmaps(
        slots = slots,
        widthPx = wInt,
        heightPx = hInt,
        typography = typography,
        theme = theme,
        bodyPaint = bodyPaint,
        metaPaint = metaPaint,
        density = density,
        deferNeighborOnRotate = isRestingFrame,
    )
    if (curBmp == null || curBmp.isRecycled) return
    val paint = offscreenCache.getDrawPaint()

    if (mode == PageTurnMode.SCROLL) {
        drawScrollCompositeToCanvas(
            canvas = canvas,
            width = widthPx,
            height = heightPx,
            prevBmp = prevBmp,
            curBmp = curBmp,
            nextBmp = nextBmp,
            scrollOffsetPx = scrollOffsetPx,
            bgInt = resolvedColors.bgInt,
            paint = paint,
            bgPaint = offscreenCache.getRubberBackPaint(),
        )
        return
    }

    if (mode == PageTurnMode.NONE || abs(dragOffsetPx) < 0.5f) {
        canvas.drawBitmap(curBmp, 0f, 0f, paint)
        return
    }

    if (isRubberBand) {
        val backPaint = offscreenCache.getRubberBackPaint().apply { color = resolvedColors.backBaseInt }
        canvas.drawRect(0f, 0f, widthPx, heightPx, backPaint)
        canvas.drawBitmap(curBmp, dragOffsetPx, 0f, paint)
        val edgeX = if (dragOffsetPx > 0f) dragOffsetPx else widthPx + dragOffsetPx
        drawEdgeShadowToCanvas(
            canvas = canvas,
            viewWidth = widthPx,
            viewHeight = heightPx,
            edgeX = edgeX,
            shadowWidth = 22f,
            toRight = dragOffsetPx < 0f,
            alphaFactor = 0.45f,
            shaderPaint = offscreenCache.getScratchShaderPaint(),
        )
        return
    }

    val plan = resolvePageTurnLayerPlan(
        modeWireValue = mode.wireValue,
        viewportWidth = widthPx.toDouble(),
        dragOffsetPx = dragOffsetPx.toDouble(),
        lockedDirection = lockedDirection,
    )
    fun slotBitmap(idx: PageSlotIndex): Bitmap? = when (idx) {
        PageSlotIndex.PREV -> prevBmp
        PageSlotIndex.CURRENT -> curBmp
        PageSlotIndex.NEXT -> nextBmp
    }
    val bottomBmp = slotBitmap(plan.bottomSlot)
    val topBmp = slotBitmap(plan.topSlot)
    if (bottomBmp == null || bottomBmp.isRecycled || topBmp == null || topBmp.isRecycled) {
        canvas.drawBitmap(curBmp, dragOffsetPx, 0f, paint)
        return
    }

    drawHorizontalTransitionBitmaps(
        canvas = canvas,
        widthPx = widthPx,
        heightPx = heightPx,
        bottomBmp = bottomBmp,
        topBmp = topBmp,
        mode = mode,
        plan = plan,
        dragOffsetPx = dragOffsetPx,
        theme = theme,
        resolvedColors = resolvedColors,
        paint = paint,
        paperPaint = offscreenCache.getScratchPaperPaint(),
        shaderPaint = offscreenCache.getScratchShaderPaint(),
        ridgePaint = offscreenCache.getScratchRidgePaint(),
        foldClipPath = offscreenCache.getScratchFoldClipPath(),
        curlPath = offscreenCache.getScratchCurlPath(),
        shadowPath = offscreenCache.getScratchShadowPath(),
        matrix = offscreenCache.getScratchMatrix(),
        curlState = curlState,
        density = density,
        columnCount = typography.columnCount,
        offscreenCache = offscreenCache,
    )
}

/**
 * Shared bitmap compositor used by both `NativePageTurnView` (TXT & purified EPUB)
 * and `PublisherSnapshotTurnLayout` (publisher EPUB Snapshot-Over-WebView).
 */
internal fun drawHorizontalTransitionBitmaps(
    canvas: Canvas,
    widthPx: Float,
    heightPx: Float,
    bottomBmp: Bitmap,
    topBmp: Bitmap,
    mode: PageTurnMode,
    plan: com.omnireader.core.model.PageTurnLayerPlan,
    dragOffsetPx: Float,
    theme: TxtThemePalette,
    paint: Paint,
    paperPaint: Paint,
    shaderPaint: Paint,
    ridgePaint: Paint,
    foldClipPath: AndroidPath,
    curlPath: AndroidPath,
    shadowPath: AndroidPath,
    matrix: Matrix,
    curlState: SimulationCurlGestureState?,
    density: Float,
    resolvedColors: ResolvedTxtThemeColors = resolveTxtThemeColorsForPalette(theme, null),
    columnCount: Int = 1,
    offscreenCache: AndroidTxtOffscreenSlotCache? = null,
) {
    val progress = (abs(dragOffsetPx) / widthPx).coerceIn(0f, 1f)
    val bottomX = plan.bottomOffsetX.toFloat()
    val topX = plan.topOffsetX.toFloat()
    val edgeX = plan.shadowEdgeX.toFloat()

    when (mode) {
        PageTurnMode.SLIDE -> {
            // Pure coplanar zero-gap slide: 0 shadow, 0 under-dim, 0 seam gap
            if (plan.turningNext) {
                val nextX = topX + widthPx
                canvas.drawBitmap(topBmp, topX, 0f, paint)
                canvas.drawBitmap(bottomBmp, nextX, 0f, paint)
            } else {
                val prevX = bottomX - widthPx
                canvas.drawBitmap(bottomBmp, bottomX, 0f, paint)
                canvas.drawBitmap(topBmp, prevX, 0f, paint)
            }
        }

        PageTurnMode.SIMULATION -> {
            drawSimulationFlatFoldToCanvas(
                canvas = canvas,
                w = widthPx,
                h = heightPx,
                topBmp = topBmp,
                bottomBmp = bottomBmp,
                turningNext = plan.turningNext,
                progress = progress,
                resolvedColors = resolvedColors,
                paint = paint,
                paperPaint = paperPaint,
                shaderPaint = shaderPaint,
                ridgePaint = ridgePaint,
                flatPath = foldClipPath,
                flapPath = curlPath,
                liftedPath = shadowPath,
                matrix = matrix,
                curlState = curlState,
                density = density,
                columnCount = columnCount,
                offscreenCache = offscreenCache,
            )
        }

        PageTurnMode.SCROLL, PageTurnMode.NONE -> {
            canvas.drawBitmap(topBmp, 0f, 0f, paint)
        }
    }
}

private fun clipHalfPlanePolygon(
    polyX: FloatArray,
    polyY: FloatArray,
    count: Int,
    midX: Float,
    midY: Float,
    nx: Float,
    ny: Float,
    positive: Boolean,
    outX: FloatArray,
    outY: FloatArray,
): Int {
    val sign = if (positive) 1f else -1f
    var outCount = 0
    for (i in 0 until count) {
        val next = (i + 1) % count
        val cx = polyX[i]
        val cy = polyY[i]
        val vx = polyX[next]
        val vy = polyY[next]
        val curSide = sign * ((cx - midX) * nx + (cy - midY) * ny)
        val nextSide = sign * ((vx - midX) * nx + (vy - midY) * ny)
        if (curSide >= 0f && outCount < outX.size) {
            outX[outCount] = cx
            outY[outCount] = cy
            outCount++
        }
        if ((curSide >= 0f) != (nextSide >= 0f)) {
            val denom = curSide - nextSide
            if (abs(denom) > 1e-6f && outCount < outX.size) {
                val t = curSide / denom
                outX[outCount] = cx + (vx - cx) * t
                outY[outCount] = cy + (vy - cy) * t
                outCount++
            }
        }
    }
    return outCount
}

internal data class SingleColumnRollGeometry(
    val creaseX: Float,
    val creaseTopX: Float,
    val creaseBotX: Float,
    val creaseCtrlX: Float,
    val outerTopX: Float,
    val outerBotX: Float,
    val outerCtrlX: Float,
    val maxRollW: Float,
    val sinP: Float,
    val rollDir: Int,
    val valid: Boolean,
    val creaseArchY: Float = 0f,
    val outerArchY: Float = 0f,
    val creaseMidX: Float = creaseX,
    val outerMidX: Float = creaseX,
    val normalX: Float = 1f,
    val normalY: Float = 0f,
)

/**
 * Pure single-column bounded-cylinder simulation geometry (1:1 with HarmonyOS `computeSingleColumnRollGeometry`):
 * - Paper back width peaks at `0.26 * W` via `sin(PI * p)` (never inflates to a 45-50%W flat slab).
 * - Both crease and outer free edges use smooth corner-responsive quadratic-Bezier curves.
 * - Supplies exact fold-chord unit normal `(normalX, normalY)` so shadows, cylinder lighting,
 *   and subtle mirrored back-of-page bleed-through stay aligned with angled corner drags.
 * - `PREV` exposes target previous page on `[0, creaseX]` strictly unobstructed from frame 1 (`p = 0.01`).
 */
internal fun computeSingleColumnRollGeometry(
    width: Float,
    height: Float,
    progress: Float,
    turningNext: Boolean,
    tiltRatio: Float = 0f,
): SingleColumnRollGeometry {
    val w = max(1f, if (width.isFinite()) width else 1f)
    val h = max(1f, if (height.isFinite()) height else 1f)
    val p = if (progress.isFinite()) progress.coerceIn(0f, 1f) else 0f
    val sinP = sin(Math.PI * p.toDouble()).toFloat()
    if (p <= 0.001f || p >= 0.999f || sinP <= 0.001f) {
        val edge = if (turningNext) w * (1f - p) else w * p
        return SingleColumnRollGeometry(
            creaseX = edge,
            creaseTopX = edge,
            creaseBotX = edge,
            creaseCtrlX = edge,
            outerTopX = edge,
            outerBotX = edge,
            outerCtrlX = edge,
            maxRollW = 0f,
            sinP = 0f,
            rollDir = if (turningNext) -1 else 1,
            valid = false,
            creaseArchY = h * 0.5f,
            outerArchY = h * 0.5f,
            creaseMidX = edge,
            outerMidX = edge,
            normalX = 1f,
            normalY = 0f,
        )
    }
    val tilt = if (tiltRatio.isFinite()) tiltRatio.coerceIn(-1f, 1f) else 0f
    val maxRollW = 0.26f * w * sinP
    val archAmp = min(w * 0.005f, h * 0.006f) * sinP
    val maxSkew = min(w * 0.065f, h * 0.105f)
    val creaseSkew = (tilt * maxRollW * 0.36f).coerceIn(-maxSkew, maxSkew)
    val rollWTop = (maxRollW * (1f - 0.08f * tilt)).coerceIn(0f, 0.28f * w)
    val rollWBot = (maxRollW * (1f + 0.08f * tilt)).coerceIn(0f, 0.28f * w)
    val outerBow = min(w * 0.004f, h * 0.005f) * sinP
    val creaseArchY = h * (0.5f - tilt * 0.08f).coerceIn(0.42f, 0.58f)
    val outerArchY = h * (0.5f - tilt * 0.09f).coerceIn(0.41f, 0.59f)

    val creaseX: Float
    val creaseTopX: Float
    val creaseBotX: Float
    val creaseCtrlX: Float
    val outerTopX: Float
    val outerBotX: Float
    val outerCtrlX: Float
    val rollDir: Int
    if (turningNext) {
        creaseX = w * (1f - p)
        creaseTopX = creaseX + creaseSkew
        creaseBotX = creaseX - creaseSkew
        creaseCtrlX = creaseX + archAmp
        outerTopX = creaseTopX - rollWTop
        outerBotX = creaseBotX - rollWBot
        outerCtrlX = 0.5f * (outerTopX + outerBotX) + outerBow
        rollDir = -1
    } else {
        creaseX = w * p
        creaseTopX = creaseX - creaseSkew
        creaseBotX = creaseX + creaseSkew
        creaseCtrlX = creaseX - archAmp
        outerTopX = creaseTopX + rollWTop
        outerBotX = creaseBotX + rollWBot
        outerCtrlX = 0.5f * (outerTopX + outerBotX) - outerBow
        rollDir = 1
    }
    val chordDx = creaseBotX - creaseTopX
    val chordLen = max(1f, hypot(chordDx, h))
    val normalX = h / chordLen
    val normalY = -chordDx / chordLen
    val creaseMidX = 0.25f * creaseTopX + 0.5f * creaseCtrlX + 0.25f * creaseBotX
    val outerMidX = 0.25f * outerTopX + 0.5f * outerCtrlX + 0.25f * outerBotX
    return SingleColumnRollGeometry(
        creaseX = creaseX,
        creaseTopX = creaseTopX,
        creaseBotX = creaseBotX,
        creaseCtrlX = creaseCtrlX,
        outerTopX = outerTopX,
        outerBotX = outerBotX,
        outerCtrlX = outerCtrlX,
        maxRollW = maxRollW,
        sinP = sinP,
        rollDir = rollDir,
        valid = true,
        creaseArchY = creaseArchY,
        outerArchY = outerArchY,
        creaseMidX = creaseMidX,
        outerMidX = outerMidX,
        normalX = normalX,
        normalY = normalY,
    )
}

internal data class DualSpinePhaseGeometry(
    val spineX: Float,
    val halfW: Float,
    val isPhase1: Boolean,
    val phaseT: Float,
    val leafWidthPx: Float,
    val sinLift: Float,
    val leafOnRight: Boolean,
    val leafUseFrom: Boolean,
    val leftBaseUseFrom: Boolean,
    val rightBaseUseFrom: Boolean,
    val srcStartX: Float,
    val srcEndX: Float,
    val dstStartX: Float,
    val dstEndX: Float,
)

/**
 * Pure dual-column center-spine hinged two-phase turn geometry (`spineX = W * 0.5`),
 * matched 1:1 with HarmonyOS `computeDualSpinePhaseGeometry`.
 */
internal fun computeDualSpinePhaseGeometry(
    width: Float,
    progress: Float,
    turningNext: Boolean,
): DualSpinePhaseGeometry {
    val w = max(1f, if (width.isFinite()) width else 1f)
    val p = if (progress.isFinite()) progress.coerceIn(0f, 1f) else 0f
    val spineX = w * 0.5f
    val halfW = w * 0.5f
    val isPhase1 = p <= 0.5f
    val phaseT = if (isPhase1) p * 2f else (p - 0.5f) * 2f
    val angle = phaseT * (Math.PI * 0.5)
    val leafWidthPx = (if (isPhase1) halfW * cos(angle) else halfW * sin(angle)).toFloat()
    val sinLift = sin(Math.PI * p.toDouble()).toFloat().coerceIn(0f, 1f)
    val leafOnRight = if (turningNext) isPhase1 else !isPhase1
    val srcStartX = if (leafOnRight) spineX else 0f
    val srcEndX = if (leafOnRight) w else spineX
    val dstStartX = if (leafOnRight) spineX else spineX - leafWidthPx
    val dstEndX = if (leafOnRight) spineX + leafWidthPx else spineX
    return DualSpinePhaseGeometry(
        spineX = spineX,
        halfW = halfW,
        isPhase1 = isPhase1,
        phaseT = phaseT,
        leafWidthPx = leafWidthPx,
        sinLift = sinLift,
        leafOnRight = leafOnRight,
        leafUseFrom = isPhase1,
        leftBaseUseFrom = turningNext,
        rightBaseUseFrom = !turningNext,
        srcStartX = srcStartX,
        srcEndX = srcEndX,
        dstStartX = dstStartX,
        dstEndX = dstEndX,
    )
}

internal const val SPINE_MESH_HALF_COLS = 10
internal const val SPINE_MESH_FULL_COLS = 20
internal const val SPINE_MESH_ROWS = 6
internal const val SPINE_MESH_VERTEX_COUNT = (SPINE_MESH_FULL_COLS + 1) * (SPINE_MESH_ROWS + 1)

internal data class DualSpineSoftPageMeshResult(
    val spineX: Float,
    val halfW: Float,
    val isPhase1: Boolean,
    val leafOnRight: Boolean,
    val leafUseFrom: Boolean,
    val leftBaseUseFrom: Boolean,
    val rightBaseUseFrom: Boolean,
    val sinLift: Float,
    val maxLiftZ: Float,
    val thetaTopRad: Float,
    val thetaBottomRad: Float,
    val outerEdgeX: FloatArray,
    val outerEdgeY: FloatArray,
)

/**
 * Pure 3D soft-paper curved book-spine mesh generator (1:1 with HarmonyOS `computeDualSpineSoftPageMesh`):
 * - Hinge column (`u = 0`) is strictly locked at `(spineX = W/2, z = 0)`.
 * - Active vertices lift with real 3D height `z(u, v) > 0` and perspective scaling `d / (d - z)`.
 * - Corner drags (`tiltRatio`) introduce physical `+18°..+30°` corner twist lag across `v ∈ [0, 1]`.
 * - Resting halves stay mathematically untouched (`projX >= spineX` on right leaf, `<= spineX` on left leaf).
 * - All vertex colors keep `alpha = 255` opaque (zero fade-out).
 */
internal fun computeDualSpineSoftPageMesh(
    width: Float,
    height: Float,
    progress: Float,
    turningNext: Boolean,
    tiltRatio: Float,
    outVerts: FloatArray,
    outColors: IntArray,
    outOuterX: FloatArray = FloatArray(SPINE_MESH_ROWS + 1),
    outOuterY: FloatArray = FloatArray(SPINE_MESH_ROWS + 1),
): DualSpineSoftPageMeshResult {
    val w = max(1f, if (width.isFinite()) width else 1f)
    val h = max(1f, if (height.isFinite()) height else 1f)
    val p = if (progress.isFinite()) progress.coerceIn(0f, 1f) else 0f
    val tilt = if (tiltRatio.isFinite()) tiltRatio.coerceIn(-1f, 1f) else 0f
    val spineX = w * 0.5f
    val halfW = w * 0.5f
    val halfH = h * 0.5f
    val cameraDist = w * 2.65f
    val isPhase1 = p <= 0.5f
    val shapedP = (p - 0.045f * sin(2.0 * Math.PI * p.toDouble()).toFloat()).coerceIn(0f, 1f)
    val phaseT = if (isPhase1) shapedP * 2f else (shapedP - 0.5f) * 2f
    val baseAngle = (if (isPhase1) phaseT * Math.PI * 0.5 else (1f - phaseT) * Math.PI * 0.5).toFloat()
    val envelope = sin(Math.PI * p.toDouble()).toFloat().coerceAtLeast(0f)
    val sinLift = envelope
    val leafOnRight = if (turningNext) isPhase1 else !isPhase1

    var maxLiftZ = 0f
    var thetaTopRad = baseAngle
    var thetaBottomRad = baseAngle
    val colsPlus1 = SPINE_MESH_FULL_COLS + 1
    val maxTheta = (Math.PI * 0.495).toFloat()

    for (row in 0..SPINE_MESH_ROWS) {
        val v = row.toFloat() / SPINE_MESH_ROWS
        val centeredV = v - 0.5f
        val normV = 2f * v - 1f
        val twistRad = -tilt * 0.50f * centeredV * envelope
        val midArcRad = 0.09f * (1f - normV * normV) * envelope * (1f - abs(tilt) * 0.7f)
        val thetaV = (baseAngle + twistRad + midArcRad).coerceIn(0f, maxTheta)
        if (row == 0) thetaTopRad = thetaV
        else if (row == SPINE_MESH_ROWS) thetaBottomRad = thetaV
        val c = cos(thetaV)
        val s = sin(thetaV)
        val flatY = v * h

        for (col in 0..SPINE_MESH_FULL_COLS) {
            val vIdx = row * colsPlus1 + col
            val xyIdx = vIdx * 2
            val isActive: Boolean
            val u: Float
            if (leafOnRight && col >= SPINE_MESH_HALF_COLS) {
                isActive = true
                u = (col - SPINE_MESH_HALF_COLS).toFloat() / SPINE_MESH_HALF_COLS
            } else if (!leafOnRight && col <= SPINE_MESH_HALF_COLS) {
                isActive = true
                u = (SPINE_MESH_HALF_COLS - col).toFloat() / SPINE_MESH_HALF_COLS
            } else {
                isActive = false
                u = 0f
            }

            if (!isActive) {
                outVerts[xyIdx] = spineX
                outVerts[xyIdx + 1] = flatY
                outColors[vIdx] = 0xFFFFFFFF.toInt()
                continue
            }

            val r = u * halfW
            val archWave = sin(u * Math.PI).toFloat()
            val z = if (u <= 0f) 0f else max(0f, r * s * 0.25f + halfW * 0.11f * s * archWave)
            if (z > maxLiftZ) maxLiftZ = z
            val scale = cameraDist / max(cameraDist * 0.35f, cameraDist - z)
            val rawOffset = max(0f, r * c - s * archWave * halfW * 0.04f)
            val signedX = if (leafOnRight) spineX + rawOffset * scale else spineX - rawOffset * scale
            val projX = if (leafOnRight) max(spineX, signedX) else min(spineX, signedX)
            val projY = halfH + (flatY - halfH) * scale

            outVerts[xyIdx] = if (u <= 0f) spineX else projX
            outVerts[xyIdx + 1] = if (u <= 0f) flatY else projY

            val spineDark = 0.14f * s * kotlin.math.exp((-u * 5.2f).toDouble()).toFloat()
            val archShade = 0.09f * s * (u * u)
            val lum = (1f - spineDark - archShade).coerceIn(0.78f, 1f)
            val byteVal = (lum * 255f).roundToInt().coerceIn(0, 255)
            outColors[vIdx] = (0xFF shl 24) or (byteVal shl 16) or (byteVal shl 8) or byteVal

            if (abs(u - 1f) < 1e-4f) {
                outOuterX[row] = projX
                outOuterY[row] = projY
            }
        }
    }

    return DualSpineSoftPageMeshResult(
        spineX = spineX,
        halfW = halfW,
        isPhase1 = isPhase1,
        leafOnRight = leafOnRight,
        leafUseFrom = isPhase1,
        leftBaseUseFrom = turningNext,
        rightBaseUseFrom = !turningNext,
        sinLift = sinLift,
        maxLiftZ = maxLiftZ,
        thetaTopRad = thetaTopRad,
        thetaBottomRad = thetaBottomRad,
        outerEdgeX = outOuterX,
        outerEdgeY = outOuterY,
    )
}

internal data class AndroidCurlBezierSpec(
    val p0x: Float,
    val p0y: Float,
    val p1x: Float,
    val p1y: Float,
    val ctrlX: Float,
    val ctrlY: Float,
    val arcBulge: Float,
)

internal fun computeAndroidCurlBezierSpec(
    polyX: FloatArray,
    polyY: FloatArray,
    count: Int,
    midX: Float,
    midY: Float,
    nx: Float,
    ny: Float,
    widthPx: Float,
    progress: Float,
): AndroidCurlBezierSpec? {
    if (count < 3) return null
    var p0x = 0f
    var p0y = 0f
    var p1x = 0f
    var p1y = 0f
    var found = 0
    for (i in 0 until count) {
        val dist = abs((polyX[i] - midX) * nx + (polyY[i] - midY) * ny)
        if (dist < 0.75f) {
            if (found == 0) {
                p0x = polyX[i]
                p0y = polyY[i]
                found = 1
            } else {
                val sep = hypot(polyX[i] - p0x, polyY[i] - p0y)
                if (sep > 1f) {
                    p1x = polyX[i]
                    p1y = polyY[i]
                    found = 2
                    break
                }
            }
        }
    }
    if (found < 2) return null
    val clampedP = progress.coerceIn(0.02f, 0.98f)
    val sinArc = kotlin.math.sin(kotlin.math.PI * clampedP.toDouble()).toFloat()
    val arcBulge = (widthPx * 0.036f * sinArc).coerceIn(2f, 32f)
    val chordMidX = (p0x + p1x) * 0.5f
    val chordMidY = (p0y + p1y) * 0.5f
    return AndroidCurlBezierSpec(
        p0x = p0x,
        p0y = p0y,
        p1x = p1x,
        p1y = p1y,
        ctrlX = chordMidX - nx * arcBulge,
        ctrlY = chordMidY - ny * arcBulge,
        arcBulge = arcBulge,
    )
}

private fun fillCurvedPolygonPath(
    path: AndroidPath,
    px: FloatArray,
    py: FloatArray,
    count: Int,
    midX: Float,
    midY: Float,
    nx: Float,
    ny: Float,
    bezier: AndroidCurlBezierSpec?,
) {
    path.reset()
    if (count < 3) return
    path.moveTo(px[0], py[0])
    for (i in 0 until count) {
        val next = (i + 1) % count
        val d0 = abs((px[i] - midX) * nx + (py[i] - midY) * ny)
        val d1 = abs((px[next] - midX) * nx + (py[next] - midY) * ny)
        if (bezier != null && d0 < 0.75f && d1 < 0.75f) {
            path.quadTo(bezier.ctrlX, bezier.ctrlY, px[next], py[next])
        } else if (next != 0) {
            path.lineTo(px[next], py[next])
        } else {
            path.lineTo(px[0], py[0])
        }
    }
    path.close()
}

private fun fillCurvedFlapPolygonPath(
    path: AndroidPath,
    px: FloatArray,
    py: FloatArray,
    count: Int,
    midX: Float,
    midY: Float,
    nx: Float,
    ny: Float,
    bezier: AndroidCurlBezierSpec?,
    outerArcBulge: Float,
) {
    if (outerArcBulge <= 0.25f) {
        fillCurvedPolygonPath(path, px, py, count, midX, midY, nx, ny, bezier)
        return
    }
    path.reset()
    if (count < 3) return
    var cx = 0f
    var cy = 0f
    for (i in 0 until count) {
        cx += px[i] / count
        cy += py[i] / count
    }
    path.moveTo(px[0], py[0])
    for (i in 0 until count) {
        val next = (i + 1) % count
        val sx = px[i]
        val sy = py[i]
        val ex = px[next]
        val ey = py[next]
        val d0 = abs((sx - midX) * nx + (sy - midY) * ny)
        val d1 = abs((ex - midX) * nx + (ey - midY) * ny)
        if (bezier != null && d0 < 0.75f && d1 < 0.75f) {
            path.quadTo(bezier.ctrlX, bezier.ctrlY, ex, ey)
        } else {
            val len = hypot(ex - sx, ey - sy)
            if (len > 8f) {
                var ox = -(ey - sy) / len
                var oy = (ex - sx) / len
                if ((sx - cx) * ox + (sy - cy) * oy < 0f) {
                    ox = -ox
                    oy = -oy
                }
                val localBulge = min(outerArcBulge, len * 0.06f)
                path.quadTo((sx + ex) * 0.5f + ox * localBulge, (sy + ey) * 0.5f + oy * localBulge, ex, ey)
            } else {
                path.lineTo(ex, ey)
            }
        }
    }
    path.close()
}

private val EASED_GRAD_STOPS = floatArrayOf(0f, 0.18f, 0.42f, 0.72f, 1f)
internal val CENTER_SPINE_GUTTER_POS = floatArrayOf(0.0f, 0.28f, 0.48f, 0.70f, 1.0f)

internal fun argbFromAlphaRgb(alpha01: Float, rgb: Int): Int {
    val a = (alpha01 * 255f).roundToInt().coerceIn(0, 255)
    return (a shl 24) or (rgb and 0x00FFFFFF)
}

/**
 * Unified 2D quadratic-Bezier bounded-roll & 3D center-spine simulation curl renderer
 * (1:1 parity with HarmonyOS `DualColumnRenderNode`):
 *  - Subtle mirrored back-of-page ink bleed-through (~14.5% light / ~12.2% dark) via reflection
 *    matrix + opaque paper fiber veil (zero `saveLayer`, 100% opaque curled flap).
 *  - Fold-normal-aligned Gaussian cast shadow, contact occlusion, floating outer-edge shadow,
 *    and soft 7-stop cylindrical paper lighting.
 */
private val CYLINDER_SEVEN_STOPS = floatArrayOf(0.0f, 0.06f, 0.16f, 0.30f, 0.50f, 0.80f, 1.0f)
private val NEAR_CREASE_STOPS = floatArrayOf(0f, 0.38f, 1f)
private val CREST_HIGHLIGHT_STOPS = floatArrayOf(0f, 0.5f, 1f)
private const val SPINE_SLICE_COUNT = 20

/**
 * Zero-allocation unit LinearGradient cache driven by `Matrix.setLocalMatrix`.
 * Eliminates per-frame `LinearGradient` + array allocations & Skia shader churn on 120Hz `ACTION_MOVE`.
 */
private object UnitLinearGradientCache {
    private const val MAX_ENTRIES = 128
    private val cache = HashMap<Long, LinearGradient>(64)
    private val scratchMatrix = android.graphics.Matrix()
    private val scratchValues = FloatArray(9)
    private val scratchColors7 = IntArray(7)
    private val scratchColors3 = IntArray(3)

    fun apply(
        shaderPaint: Paint,
        cacheKey: Long,
        x0: Float,
        y0: Float,
        x1: Float,
        y1: Float,
        colors: IntArray,
        stops: FloatArray,
    ) {
        val dx = x1 - x0
        val dy = y1 - y0
        if (dx * dx + dy * dy < 0.0001f) {
            shaderPaint.shader = null
            return
        }
        var grad = cache[cacheKey]
        if (grad == null) {
            if (cache.size >= MAX_ENTRIES) {
                cache.clear()
            }
            grad = LinearGradient(0f, 0f, 1f, 0f, colors.copyOf(), stops, Shader.TileMode.CLAMP)
            cache[cacheKey] = grad
        }
        scratchValues[0] = dx
        scratchValues[1] = -dy
        scratchValues[2] = x0
        scratchValues[3] = dy
        scratchValues[4] = dx
        scratchValues[5] = y0
        scratchValues[6] = 0f
        scratchValues[7] = 0f
        scratchValues[8] = 1f
        scratchMatrix.setValues(scratchValues)
        grad.setLocalMatrix(scratchMatrix)
        shaderPaint.shader = grad
    }

    fun getScratchColors7(): IntArray = scratchColors7
    fun getScratchColors3(): IntArray = scratchColors3
}

private fun drawEasedFiveStopShadowToCanvas(
    canvas: Canvas,
    path: AndroidPath,
    x0: Float,
    y0: Float,
    x1: Float,
    y1: Float,
    maxAlphaByte: Int,
    rgb: Int,
    shaderPaint: Paint,
    colorsOut: IntArray,
) {
    if (maxAlphaByte <= 0) return
    val qAlpha = (maxAlphaByte.coerceIn(0, 255) and 0xFE)
    if (qAlpha <= 0) return
    val baseRgb = rgb and 0x00FFFFFF
    colorsOut[0] = (qAlpha shl 24) or baseRgb
    colorsOut[1] = ((qAlpha * 0.58f).roundToInt().coerceIn(0, 255) shl 24) or baseRgb
    colorsOut[2] = ((qAlpha * 0.24f).roundToInt().coerceIn(0, 255) shl 24) or baseRgb
    colorsOut[3] = ((qAlpha * 0.06f).roundToInt().coerceIn(0, 255) shl 24) or baseRgb
    colorsOut[4] = 0
    val key = (1L shl 40) or (qAlpha.toLong() shl 24) or baseRgb.toLong()
    UnitLinearGradientCache.apply(shaderPaint, key, x0, y0, x1, y1, colorsOut, EASED_GRAD_STOPS)
    canvas.drawPath(path, shaderPaint)
    shaderPaint.shader = null
}

private fun drawNearCreaseShadowToCanvas(
    canvas: Canvas,
    path: AndroidPath,
    x0: Float,
    y0: Float,
    x1: Float,
    y1: Float,
    maxAlphaByte: Int,
    rgb: Int,
    shaderPaint: Paint,
    colorsOut: IntArray,
) {
    if (maxAlphaByte <= 0) return
    val qAlpha = (maxAlphaByte.coerceIn(0, 255) and 0xFE)
    if (qAlpha <= 0) return
    val baseRgb = rgb and 0x00FFFFFF
    colorsOut[0] = (qAlpha shl 24) or baseRgb
    colorsOut[1] = ((qAlpha * 0.32f).roundToInt().coerceIn(0, 255) shl 24) or baseRgb
    colorsOut[2] = 0
    val key = (2L shl 40) or (qAlpha.toLong() shl 24) or baseRgb.toLong()
    UnitLinearGradientCache.apply(shaderPaint, key, x0, y0, x1, y1, colorsOut, NEAR_CREASE_STOPS)
    canvas.drawPath(path, shaderPaint)
    shaderPaint.shader = null
}

/**
 * Unified simulation dispatcher (1:1 parity with HarmonyOS `DualColumnRenderNode`):
 * - `columnCount >= 2`: center-spine hinged two-phase page turn (`spineX = W * 0.5`)
 * - `columnCount == 1`: bounded-cylinder single-column curl (`maxRollW <= 0.26W`, unobstructed `PREV`, `alpha = 255`)
 */
private fun drawSimulationFlatFoldToCanvas(
    canvas: Canvas,
    w: Float,
    h: Float,
    topBmp: Bitmap,
    bottomBmp: Bitmap,
    turningNext: Boolean,
    progress: Float,
    resolvedColors: ResolvedTxtThemeColors,
    paint: Paint,
    paperPaint: Paint,
    shaderPaint: Paint,
    ridgePaint: Paint,
    flatPath: AndroidPath,
    flapPath: AndroidPath,
    liftedPath: AndroidPath,
    matrix: Matrix,
    curlState: SimulationCurlGestureState?,
    density: Float,
    columnCount: Int = 1,
    offscreenCache: AndroidTxtOffscreenSlotCache? = null,
) {
    val fromBmp = if (turningNext) topBmp else bottomBmp
    val toBmp = if (turningNext) bottomBmp else topBmp
    val tiltRatio = curlState?.getDragTiltRatio(h) ?: 0f
    if (columnCount >= 2) {
        drawDualColumnSpineSimulationToCanvas(
            canvas = canvas,
            w = w,
            h = h,
            fromBmp = fromBmp,
            toBmp = toBmp,
            turningNext = turningNext,
            progress = progress,
            tiltRatio = tiltRatio,
            resolvedColors = resolvedColors,
            paint = paint,
            shaderPaint = shaderPaint,
            ridgePaint = ridgePaint,
            scratchPath = liftedPath,
            density = density,
            offscreenCache = offscreenCache,
        )
        return
    }
    drawSingleColumnPageCurlToCanvas(
        canvas = canvas,
        w = w,
        h = h,
        fromBmp = fromBmp,
        toBmp = toBmp,
        turningNext = turningNext,
        progress = progress,
        resolvedColors = resolvedColors,
        paint = paint,
        paperPaint = paperPaint,
        shaderPaint = shaderPaint,
        ridgePaint = ridgePaint,
        curlRegionPath = flatPath,
        backPath = flapPath,
        matrix = matrix,
        curlState = curlState,
        density = density,
        offscreenCache = offscreenCache,
    )
}

private val REFLECT_MATRIX_VALUES = FloatArray(9)
private val CURL_TOUCH_SCRATCH = FloatArray(5)
private val CURL_UNDER_GRAD_STOPS = floatArrayOf(0f, 0.28f, 1f)
private val CURL_BACK_MATTE_STOPS = floatArrayOf(0.0f, 0.14f, 0.36f, 0.68f, 1.0f)
private val CURL_BACK_COLORS_5 = IntArray(5)
private val CURL_GEOM_BUF = FloatArray(22)

private fun blendOpaqueRgb(baseArgb: Int, targetArgb: Int, t: Float): Int {
    val ct = t.coerceIn(0f, 1f)
    val br = (baseArgb ushr 16) and 0xFF
    val bg = (baseArgb ushr 8) and 0xFF
    val bb = baseArgb and 0xFF
    val tr = (targetArgb ushr 16) and 0xFF
    val tg = (targetArgb ushr 8) and 0xFF
    val tb = targetArgb and 0xFF
    val r = (br + (tr - br) * ct).roundToInt().coerceIn(0, 255)
    val g = (bg + (tg - bg) * ct).roundToInt().coerceIn(0, 255)
    val b = (bb + (tb - bb) * ct).roundToInt().coerceIn(0, 255)
    return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
}

/**
 * Tileable uncoated book-paper grain & cellulose fiber cache (128x128, zero steady-state allocations).
 * Rendered in the reflected page coordinate space so paper tooth turns naturally with the curled sheet.
 */
private object PaperBackGrainCache {
    private const val TILE_SIZE = 128
    private var lightShader: BitmapShader? = null
    private var darkShader: BitmapShader? = null
    private var lightScale: Float = -1f
    private var darkScale: Float = -1f
    private val scaleMatrix = Matrix()
    private val grainPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    private fun buildGrainBitmap(isDark: Boolean): Bitmap {
        val pixels = IntArray(TILE_SIZE * TILE_SIZE)
        val clumpGrid = IntArray((TILE_SIZE / 2) * (TILE_SIZE / 2))
        var state = if (isDark) 0x51C39B2D else 0x2F6E4B91
        fun nextU32(): Int {
            state = state * 1664525 + 1013904223
            return state
        }
        fun nextUnit(): Float = ((nextU32() ushr 8) and 0xFFFFFF) / 16777216f

        for (i in clumpGrid.indices) {
            clumpGrid[i] = ((nextUnit() * 11f).roundToInt()).coerceIn(0, 11)
        }
        // Fine two-octave paper tooth (soft, smooth uncoated paper feel)
        for (y in 0 until TILE_SIZE) {
            val rowOff = y * TILE_SIZE
            val clumpRow = (y ushr 1) * (TILE_SIZE / 2)
            for (x in 0 until TILE_SIZE) {
                val r = nextUnit()
                val clump = clumpGrid[clumpRow + (x ushr 1)]
                val idx = rowOff + x
                if (isDark) {
                    if (r < 0.24f) {
                        val a = (2 + (nextUnit() * 5f).roundToInt() + (clump shr 3)).coerceIn(0, 9)
                        pixels[idx] = (a shl 24) or 0xD2CFC8
                    } else {
                        val a = (2 + (nextUnit() * 8f).roundToInt() + (clump shr 2)).coerceIn(0, 12)
                        pixels[idx] = a shl 24
                    }
                } else {
                    if (r < 0.22f) {
                        val a = (2 + (nextUnit() * 4f).roundToInt() + (clump shr 3)).coerceIn(0, 8)
                        pixels[idx] = (a shl 24) or 0xFFFBF2
                    } else {
                        val a = (2 + (nextUnit() * 8f).roundToInt() + (clump shr 2)).coerceIn(0, 13)
                        pixels[idx] = (a shl 24) or 0x43382B
                    }
                }
            }
        }
        // Seamless wrapped short cellulose micro-fibers
        val fiberCount = if (isDark) 52 else 72
        for (f in 0 until fiberCount) {
            val startX = nextUnit() * TILE_SIZE
            val startY = nextUnit() * TILE_SIZE
            val angle = nextUnit() * kotlin.math.PI.toFloat() * 2f
            val length = 4 + (nextUnit() * 9f).roundToInt()
            val dirX = cos(angle)
            val dirY = sin(angle)
            val brightFiber = nextUnit() < (if (isDark) 0.42f else 0.22f)
            val fRgb = when {
                isDark && brightFiber -> 0xCFCBC2
                isDark -> 0x000000
                brightFiber -> 0xFFFDF6
                else -> 0x4A3E30
            }
            val fAlpha = when {
                isDark && brightFiber -> (3 + (nextUnit() * 3f).roundToInt()).coerceIn(0, 6)
                isDark -> (4 + (nextUnit() * 5f).roundToInt()).coerceIn(0, 9)
                brightFiber -> (4 + (nextUnit() * 4f).roundToInt()).coerceIn(0, 8)
                else -> (5 + (nextUnit() * 7f).roundToInt()).coerceIn(0, 12)
            }
            val fColor = (fAlpha shl 24) or fRgb
            for (s in 0..length) {
                val px = ((startX + dirX * s).roundToInt() % TILE_SIZE + TILE_SIZE) % TILE_SIZE
                val py = ((startY + dirY * s).roundToInt() % TILE_SIZE + TILE_SIZE) % TILE_SIZE
                val pIdx = py * TILE_SIZE + px
                if (((pixels[pIdx] ushr 24) and 0xFF) < fAlpha) {
                    pixels[pIdx] = fColor
                }
            }
        }
        return Bitmap.createBitmap(pixels, TILE_SIZE, TILE_SIZE, Bitmap.Config.ARGB_8888)
    }

    fun getPaint(isDark: Boolean, density: Float): Paint {
        val targetScale = max(1f, density * 0.42f)
        val shader = if (isDark) {
            var s = darkShader
            if (s == null) {
                s = BitmapShader(buildGrainBitmap(true), Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
                darkShader = s
                darkScale = -1f
            }
            if (abs(darkScale - targetScale) > 0.01f) {
                scaleMatrix.setScale(targetScale, targetScale)
                s.setLocalMatrix(scaleMatrix)
                darkScale = targetScale
            }
            s
        } else {
            var s = lightShader
            if (s == null) {
                s = BitmapShader(buildGrainBitmap(false), Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
                lightShader = s
                lightScale = -1f
            }
            if (abs(lightScale - targetScale) > 0.01f) {
                scaleMatrix.setScale(targetScale, targetScale)
                s.setLocalMatrix(scaleMatrix)
                lightScale = targetScale
            }
            s
        }
        grainPaint.shader = shader
        return grainPaint
    }
}

internal data class SinglePageCurlGeometry(
    val valid: Boolean,
    val showUnderFull: Boolean,
    val ax: Float,
    val ay: Float,
    val bx: Float,
    val by: Float,
    val cx: Float,
    val cy: Float,
    val dx: Float,
    val dy: Float,
    val ex: Float,
    val ey: Float,
    val fx: Float,
    val fy: Float,
    val hx: Float,
    val hy: Float,
    val ix: Float,
    val iy: Float,
    val jx: Float,
    val jy: Float,
    val kx: Float,
    val ky: Float,
)

/**
 * Zero-allocation 9-point Bezier page-curl solver writing 22 floats into [out22]:
 * `[0..1]=a, [2..3]=b, [4..5]=c, [6..7]=d, [8..9]=e, [10..11]=f,
 *  [12..13]=h, [14..15]=i, [16..17]=j, [18..19]=k, [20]=valid(1/0), [21]=showUnderFull(1/0)`.
 *
 * When [enforceLeftSpine] is true (live dragging / cancel snap-back), applies exact similar-triangle
 * left-spine binding (`cx >= 0`) so the page never tears off the spine or distorts at the left edge.
 * When [enforceLeftSpine] is false (commit release / tap turn), lets the corner glide seamlessly
 * off the left edge to `-w` with zero lock-up or jump.
 */
internal fun computeBezierPageCurlInto(
    w: Float,
    h: Float,
    rawAx: Float,
    rawAy: Float,
    fx: Float,
    fy: Float,
    enforceLeftSpine: Boolean,
    out22: FloatArray,
): Boolean {
    out22[20] = 0f
    out22[21] = 0f
    if (w <= 1f || h <= 1f || !rawAx.isFinite() || !rawAy.isFinite()) return false
    if (rawAx >= w - 1f) return false
    if (rawAx <= -w + 1f) {
        out22[21] = 1f
        return false
    }

    var ax = rawAx
    val minDy = max(2f, h * 0.005f)
    var ay = rawAy.coerceIn(1f, h - 1f)
    if (abs(fy - ay) < minDy) {
        ay = if (fy > h * 0.5f) (h - minDy) else minDy
    }

    val maxHyBound = h * 14f
    var gx = (ax + fx) * 0.5f
    var gy = (ay + fy) * 0.5f
    var dxG = if (abs(fx - gx) < 0.5f) 0.5f else (fx - gx)
    var dyG = if (abs(fy - gy) < 0.25f) (if (fy > h * 0.5f) 0.25f else -0.25f) else (fy - gy)
    var ex = gx - (fy - gy) * (fy - gy) / dxG
    var hy = (gy - (fx - gx) * (fx - gx) / dyG).coerceIn(-maxHyBound, h + maxHyBound)
    var cx = ex - (fx - ex) * 0.5f
    var jy = (hy - (fy - hy) * 0.5f).coerceIn(-maxHyBound * 1.5f, h + maxHyBound * 1.5f)

    if (enforceLeftSpine && cx < 0f) {
        val w0 = w - cx
        val w1 = abs(fx - ax)
        val w2 = (w * w1) / max(1f, w0)
        ax = (fx - w2).coerceIn(1f, w - 1f)
        val h1 = abs(fy - ay)
        val h2 = (w2 * h1) / max(1f, w1)
        ay = if (fy > h * 0.5f) (fy - h2) else (fy + h2)
        ay = ay.coerceIn(1f, h - 1f)
        if (abs(fy - ay) < minDy) {
            ay = if (fy > h * 0.5f) (h - minDy) else minDy
        }
        gx = (ax + fx) * 0.5f
        gy = (ay + fy) * 0.5f
        dxG = if (abs(fx - gx) < 0.5f) 0.5f else (fx - gx)
        dyG = if (abs(fy - gy) < 0.25f) (if (fy > h * 0.5f) 0.25f else -0.25f) else (fy - gy)
        ex = gx - (fy - gy) * (fy - gy) / dxG
        hy = (gy - (fx - gx) * (fx - gx) / dyG).coerceIn(-maxHyBound, h + maxHyBound)
        cx = max(0f, ex - (fx - ex) * 0.5f)
        jy = (hy - (fy - hy) * 0.5f).coerceIn(-maxHyBound * 1.5f, h + maxHyBound * 1.5f)
    }

    val ey = fy
    val hx = fx
    val cy = fy
    val jx = fx

    // Intersect (a, e) with (c, j) -> b
    val denomB = (ax - ex) * (cy - jy) - (ay - ey) * (cx - jx)
    if (abs(denomB) < 1e-3f) return false
    val t1B = ax * ey - ay * ex
    val t2CJ = cx * jy - cy * jx
    val bx = (t1B * (cx - jx) - (ax - ex) * t2CJ) / denomB
    val by = (t1B * (cy - jy) - (ay - ey) * t2CJ) / denomB
    if (!bx.isFinite() || !by.isFinite()) return false

    // Intersect (a, h) with (c, j) -> k
    val denomK = (ax - hx) * (cy - jy) - (ay - hy) * (cx - jx)
    if (abs(denomK) < 1e-3f) return false
    val t1K = ax * hy - ay * hx
    val kx = (t1K * (cx - jx) - (ax - hx) * t2CJ) / denomK
    val ky = (t1K * (cy - jy) - (ay - hy) * t2CJ) / denomK
    if (!kx.isFinite() || !ky.isFinite()) return false

    val dx = (cx + 2f * ex + bx) * 0.25f
    val dy = (cy + 2f * ey + by) * 0.25f
    val ix = (jx + 2f * hx + kx) * 0.25f
    val iy = (jy + 2f * hy + ky) * 0.25f

    out22[0] = ax; out22[1] = ay
    out22[2] = bx; out22[3] = by
    out22[4] = cx; out22[5] = cy
    out22[6] = dx; out22[7] = dy
    out22[8] = ex; out22[9] = ey
    out22[10] = fx; out22[11] = fy
    out22[12] = hx; out22[13] = hy
    out22[14] = ix; out22[15] = iy
    out22[16] = jx; out22[17] = jy
    out22[18] = kx; out22[19] = ky
    out22[20] = 1f
    out22[21] = 0f
    return true
}

internal fun computeBezierPageCurlGeometry(
    w: Float,
    h: Float,
    rawAx: Float,
    rawAy: Float,
    fx: Float,
    fy: Float,
    enforceLeftSpine: Boolean = false,
): SinglePageCurlGeometry {
    val tmp = FloatArray(22)
    val ok = computeBezierPageCurlInto(w, h, rawAx, rawAy, fx, fy, enforceLeftSpine, tmp)
    return SinglePageCurlGeometry(
        valid = ok,
        showUnderFull = tmp[21] >= 0.5f,
        ax = tmp[0], ay = tmp[1],
        bx = tmp[2], by = tmp[3],
        cx = tmp[4], cy = tmp[5],
        dx = tmp[6], dy = tmp[7],
        ex = tmp[8], ey = tmp[9],
        fx = fx, fy = fy,
        hx = tmp[12], hy = tmp[13],
        ix = tmp[14], iy = tmp[15],
        jx = tmp[16], jy = tmp[17],
        kx = tmp[18], ky = tmp[19],
    )
}

private fun drawSingleColumnPageCurlToCanvas(
    canvas: Canvas,
    w: Float,
    h: Float,
    fromBmp: Bitmap,
    toBmp: Bitmap,
    turningNext: Boolean,
    progress: Float,
    resolvedColors: ResolvedTxtThemeColors,
    paint: Paint,
    paperPaint: Paint,
    shaderPaint: Paint,
    ridgePaint: Paint,
    curlRegionPath: AndroidPath,
    backPath: AndroidPath,
    matrix: Matrix,
    curlState: SimulationCurlGestureState?,
    density: Float,
    offscreenCache: AndroidTxtOffscreenSlotCache?,
) {
    val frontBmp = if (turningNext) fromBmp else toBmp
    val underBmp = if (turningNext) toBmp else fromBmp

    if (curlState != null) {
        curlState.resolvePageCurlTouchAndCorner(w, h, progress, turningNext, CURL_TOUCH_SCRATCH)
    } else {
        val u = if (turningNext) progress.coerceIn(0f, 1f) else (1f - progress.coerceIn(0f, 1f))
        val arch = kotlin.math.sin(kotlin.math.PI * u.toDouble()).toFloat()
        val liftY = min(h * 0.24f, w * 0.45f) * arch
        CURL_TOUCH_SCRATCH[0] = w * (1f - 2.12f * u)
        CURL_TOUCH_SCRATCH[1] = h - liftY
        CURL_TOUCH_SCRATCH[2] = w
        CURL_TOUCH_SCRATCH[3] = h
        CURL_TOUCH_SCRATCH[4] = 0f
    }

    val ax = CURL_TOUCH_SCRATCH[0]
    val ay = CURL_TOUCH_SCRATCH[1]
    val fx = CURL_TOUCH_SCRATCH[2]
    val fy = CURL_TOUCH_SCRATCH[3]
    val modeCode = CURL_TOUCH_SCRATCH[4]
    val isDark = resolvedColors.isDark
    val shadowRgb = if (isDark) 0x000000 else 0x1A1510
    val cols3 = offscreenCache?.scratchColors3 ?: IntArray(3)

    if (ax >= w - 0.5f && abs(ay - fy) < 0.5f) {
        canvas.drawBitmap(frontBmp, 0f, 0f, paint)
        return
    }
    if (ax <= -w * 1.10f && abs(ay - fy) < 0.5f) {
        canvas.drawBitmap(underBmp, 0f, 0f, paint)
        return
    }

    curlState?.recordRenderedCurlCorner(ax, ay, progress)
    if (OmniAuditBridge.telemetry.isActive) {
        OmniAuditBridge.telemetry.recordCurlFrame(
            progress = progress,
            cornerXRatio = ax / max(1f, w),
            cornerYRatio = ay / max(1f, h),
            foldModeCode = modeCode.roundToInt(),
            renderTimeMs = System.nanoTime() / 1_000_000.0,
        )
    }

    // Unified continuous perpendicular-bisector fold geometry:
    // Smoothly handles horizontal, top-corner, bottom-corner, and cross-zone diagonal drags
    // with zero mode locking, zero anchor flipping, and zero steady-state allocations.
    val midX = (ax + fx) * 0.5f
    val midY = (ay + fy) * 0.5f
    val dx = fx - ax
    val dy = fy - ay
    val dist = hypot(dx, dy).coerceAtLeast(1f)
    val nx = dx / dist
    val ny = dy / dist

    val sheetX = offscreenCache?.scratchSheetX ?: FloatArray(4)
    val sheetY = offscreenCache?.scratchSheetY ?: FloatArray(4)
    val underX = offscreenCache?.scratchLiftedX ?: FloatArray(8)
    val underY = offscreenCache?.scratchLiftedY ?: FloatArray(8)
    sheetX[0] = 0f; sheetY[0] = 0f
    sheetX[1] = w; sheetY[1] = 0f
    sheetX[2] = w; sheetY[2] = h
    sheetX[3] = 0f; sheetY[3] = h

    // If all 4 viewport corners are already on the peeled-open side, draw underBmp cleanly
    val allInUnder =
        ((0f - midX) * nx + (0f - midY) * ny >= 0f) &&
        ((w - midX) * nx + (0f - midY) * ny >= 0f) &&
        ((w - midX) * nx + (h - midY) * ny >= 0f) &&
        ((0f - midX) * nx + (h - midY) * ny >= 0f)
    if (allInUnder) {
        canvas.drawBitmap(underBmp, 0f, 0f, paint)
        return
    }

    val underCount = clipHalfPlanePolygon(
        polyX = sheetX,
        polyY = sheetY,
        count = 4,
        midX = midX,
        midY = midY,
        nx = nx,
        ny = ny,
        positive = true,
        outX = underX,
        outY = underY,
    )
    if (underCount < 3) {
        canvas.drawBitmap(if (ax <= 0f) underBmp else frontBmp, 0f, 0f, paint)
        return
    }

    // Layer 1: Full front page (unclipped, zero seam artifacts)
    canvas.drawBitmap(frontBmp, 0f, 0f, paint)

    // Layer 2: Peeled-open underneath region R_under + airy restrained cast shadow
    curlRegionPath.reset()
    curlRegionPath.moveTo(underX[0], underY[0])
    for (i in 1 until underCount) {
        curlRegionPath.lineTo(underX[i], underY[i])
    }
    curlRegionPath.close()

    canvas.save()
    canvas.clipPath(curlRegionPath)
    canvas.drawBitmap(underBmp, 0f, 0f, paint)

    val underShadowDist = (dist * 0.16f).coerceIn(12f * density, w * 0.11f)
    val underMaxAlpha = if (isDark) 0.36f else 0.17f
    cols3[0] = argbFromAlphaRgb(underMaxAlpha, shadowRgb)
    cols3[1] = argbFromAlphaRgb(underMaxAlpha * 0.28f, shadowRgb)
    cols3[2] = argbFromAlphaRgb(0f, shadowRgb)
    shaderPaint.shader = LinearGradient(
        midX,
        midY,
        midX + nx * underShadowDist,
        midY + ny * underShadowDist,
        cols3,
        CURL_UNDER_GRAD_STOPS,
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(curlRegionPath, shaderPaint)
    shaderPaint.shader = null
    canvas.restore()

    // Layer 3: Reflected paper-back leaf R_back = mirror(R_under across fold line)
    val backX = offscreenCache?.scratchFlapX ?: FloatArray(8)
    val backY = offscreenCache?.scratchFlapY ?: FloatArray(8)
    for (i in 0 until underCount) {
        val vx = underX[i]
        val vy = underY[i]
        val proj = (vx - midX) * nx + (vy - midY) * ny
        backX[i] = vx - 2f * proj * nx
        backY[i] = vy - 2f * proj * ny
    }

    backPath.reset()
    backPath.moveTo(backX[0], backY[0])
    for (i in 1 until underCount) {
        backPath.lineTo(backX[i], backY[i])
    }
    backPath.close()

    canvas.save()
    canvas.clipPath(backPath)
    // Matte uncoated reverse-paper base (slightly warmer/muted than front page, never glossy white)
    paperPaint.color = blendOpaqueRgb(resolvedColors.bgInt, resolvedColors.backBaseInt, if (isDark) 0.28f else 0.52f)
    paperPaint.alpha = 255
    canvas.drawPath(backPath, paperPaint)

    // Householder reflection matrix across fold line passing through (midX, midY) with normal (nx, ny)
    val r00 = 1f - 2f * nx * nx
    val r01 = -2f * nx * ny
    val r10 = r01
    val r11 = 1f - 2f * ny * ny
    val dotMid = midX * nx + midY * ny
    val tx = 2f * dotMid * nx
    val ty = 2f * dotMid * ny
    REFLECT_MATRIX_VALUES[0] = r00
    REFLECT_MATRIX_VALUES[1] = r01
    REFLECT_MATRIX_VALUES[2] = tx
    REFLECT_MATRIX_VALUES[3] = r10
    REFLECT_MATRIX_VALUES[4] = r11
    REFLECT_MATRIX_VALUES[5] = ty
    REFLECT_MATRIX_VALUES[6] = 0f
    REFLECT_MATRIX_VALUES[7] = 0f
    REFLECT_MATRIX_VALUES[8] = 1f
    matrix.setValues(REFLECT_MATRIX_VALUES)

    val prevAlpha = paint.alpha
    paint.alpha = if (isDark) 16 else 15
    canvas.drawBitmap(frontBmp, matrix, paint)
    paint.alpha = prevAlpha

    // Uncoated paper-fiber tooth & micro-fibers moving in reflected page space
    canvas.save()
    canvas.concat(matrix)
    canvas.drawRect(0f, 0f, w, h, PaperBackGrainCache.getPaint(isDark, density))
    canvas.restore()

    // Broad 5-stop matte diffuse lighting (zero sharp white plastic specular band)
    val backSpan = (dist * 0.56f).coerceAtLeast(22f * density)
    val warmDiffuseRgb = if (isDark) 0x404248 else 0xFFF8EE
    val warmShadeRgb = if (isDark) 0x000000 else 0x241C14
    CURL_BACK_COLORS_5[0] = argbFromAlphaRgb(if (isDark) 0.32f else 0.16f, shadowRgb)
    CURL_BACK_COLORS_5[1] = argbFromAlphaRgb(if (isDark) 0.14f else 0.075f, shadowRgb)
    CURL_BACK_COLORS_5[2] = argbFromAlphaRgb(if (isDark) 0.025f else 0.035f, warmDiffuseRgb)
    CURL_BACK_COLORS_5[3] = argbFromAlphaRgb(if (isDark) 0.06f else 0.035f, warmShadeRgb)
    CURL_BACK_COLORS_5[4] = argbFromAlphaRgb(if (isDark) 0.18f else 0.095f, shadowRgb)
    shaderPaint.shader = LinearGradient(
        midX,
        midY,
        midX - nx * backSpan,
        midY - ny * backSpan,
        CURL_BACK_COLORS_5,
        CURL_BACK_MATTE_STOPS,
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(backPath, shaderPaint)
    shaderPaint.shader = null
    canvas.restore()
}

private fun drawSingleColumnBoundedRollToCanvas(
    canvas: Canvas,
    w: Float,
    h: Float,
    fromBmp: Bitmap,
    toBmp: Bitmap,
    turningNext: Boolean,
    progress: Float,
    tiltRatio: Float,
    resolvedColors: ResolvedTxtThemeColors,
    paint: Paint,
    paperPaint: Paint,
    shaderPaint: Paint,
    ridgePaint: Paint,
    leftPath: AndroidPath,
    flapPath: AndroidPath,
    rightPath: AndroidPath,
    matrix: Matrix,
    density: Float,
    offscreenCache: AndroidTxtOffscreenSlotCache?,
) {
    val geom = computeSingleColumnRollGeometry(w, h, progress, turningNext, tiltRatio)
    if (!geom.valid) {
        val bmp = if (progress >= 0.5f) toBmp else fromBmp
        canvas.drawBitmap(bmp, 0f, 0f, paint)
        return
    }

    val isDark = resolvedColors.isDark
    val shadowRgb = if (isDark) 0x000000 else 0x1A1612
    val sinP = geom.sinP
    val fade = (1f - progress * 0.40f).coerceIn(0.22f, 1f)
    val rollW = max(1f, geom.maxRollW)
    val nx = geom.normalX
    val ny = geom.normalY
    val cols5 = offscreenCache?.scratchColors5 ?: IntArray(5)
    val cols3 = offscreenCache?.scratchColors3 ?: IntArray(3)
    val leftBmp = if (turningNext) fromBmp else toBmp

    // 1. Base full-screen layer (PREV keeps `from` full-width and reveals `to` cleanly left of crease)
    canvas.drawBitmap(if (turningNext) toBmp else fromBmp, 0f, 0f, paint)

    leftPath.reset()
    leftPath.moveTo(0f, 0f)
    leftPath.lineTo(geom.creaseTopX, 0f)
    leftPath.quadTo(geom.creaseCtrlX, geom.creaseArchY, geom.creaseBotX, h)
    leftPath.lineTo(0f, h)
    leftPath.close()

    rightPath.reset()
    rightPath.moveTo(geom.creaseTopX, 0f)
    rightPath.lineTo(w, 0f)
    rightPath.lineTo(w, h)
    rightPath.lineTo(geom.creaseBotX, h)
    rightPath.quadTo(geom.creaseCtrlX, geom.creaseArchY, geom.creaseTopX, 0f)
    rightPath.close()

    // 2. Left-of-crease page (`from` when NEXT; `to` / prev page when PREV — unobstructed from frame 1!)
    canvas.save()
    canvas.clipPath(leftPath)
    canvas.drawBitmap(leftBmp, 0f, 0f, paint)
    canvas.restore()

    // 3. Fold-normal-aligned crisp-to-soft cast shadow + delicate contact occlusion on revealed page
    val castW = max(10f * density, min(max(24f * density, w * 0.068f), max(16f * density, rollW * 0.52f)) * (0.45f + 0.55f * sinP))
    val nearW = max(3f * density, min(w * 0.016f, rollW * 0.12f))
    val creaseA = ((if (isDark) 0x52 else 0x30) * fade * (0.35f + 0.65f * sinP)).roundToInt().coerceIn(0, 255)
    val nearA = ((if (isDark) 0x46 else 0x26) * fade * (0.35f + 0.65f * sinP)).roundToInt().coerceIn(0, 255)

    if (turningNext) {
        canvas.save()
        canvas.clipPath(rightPath)
        drawEasedFiveStopShadowToCanvas(
            canvas, rightPath,
            geom.creaseMidX, geom.creaseArchY,
            geom.creaseMidX + nx * castW, geom.creaseArchY + ny * castW,
            creaseA, shadowRgb, shaderPaint, cols5,
        )
        drawNearCreaseShadowToCanvas(
            canvas, rightPath,
            geom.creaseMidX, geom.creaseArchY,
            geom.creaseMidX + nx * nearW, geom.creaseArchY + ny * nearW,
            nearA, shadowRgb, shaderPaint, cols3,
        )
        canvas.restore()
    } else {
        val prevCreaseA = (creaseA * 0.72f).roundToInt().coerceIn(0, 255)
        val prevNearA = (nearA * 0.65f).roundToInt().coerceIn(0, 255)
        canvas.save()
        canvas.clipPath(leftPath)
        drawEasedFiveStopShadowToCanvas(
            canvas, leftPath,
            geom.creaseMidX, geom.creaseArchY,
            geom.creaseMidX - nx * castW, geom.creaseArchY - ny * castW,
            prevCreaseA, shadowRgb, shaderPaint, cols5,
        )
        drawNearCreaseShadowToCanvas(
            canvas, leftPath,
            geom.creaseMidX, geom.creaseArchY,
            geom.creaseMidX - nx * nearW, geom.creaseArchY - ny * nearW,
            prevNearA, shadowRgb, shaderPaint, cols3,
        )
        canvas.restore()
    }

    // 4. Floating outer free-edge subtle drop shadow on flat page
    val edgeW = max(8f * density, min(w * 0.042f, rollW * 0.26f) * (0.45f + 0.55f * sinP))
    val edgeA = ((if (isDark) 0x2A else 0x16) * fade * (0.40f + 0.60f * sinP)).roundToInt().coerceIn(0, 255)
    if (edgeW > 0.5f && edgeA > 0) {
        val outerSign = geom.rollDir.toFloat()
        val shiftX = outerSign * nx * edgeW
        val shiftY = outerSign * ny * edgeW
        flapPath.reset()
        flapPath.moveTo(geom.outerTopX, 0f)
        flapPath.quadTo(geom.outerCtrlX, geom.outerArchY, geom.outerBotX, h)
        flapPath.lineTo(geom.outerBotX + shiftX, h + shiftY)
        flapPath.quadTo(geom.outerCtrlX + shiftX, geom.outerArchY + shiftY, geom.outerTopX + shiftX, shiftY)
        flapPath.close()
        canvas.save()
        canvas.clipPath(if (turningNext) leftPath else rightPath)
        drawEasedFiveStopShadowToCanvas(
            canvas, flapPath,
            geom.outerMidX, geom.outerArchY,
            geom.outerMidX + shiftX, geom.outerArchY + shiftY,
            edgeA, shadowRgb, shaderPaint, cols5,
        )
        canvas.restore()
    }

    // 5. Curled paper back with subtle mirrored ink bleed-through + soft cylindrical lighting (100% opaque, zero saveLayer)
    flapPath.reset()
    flapPath.moveTo(geom.creaseTopX, 0f)
    flapPath.quadTo(geom.creaseCtrlX, geom.creaseArchY, geom.creaseBotX, h)
    flapPath.lineTo(geom.outerBotX, h)
    flapPath.quadTo(geom.outerCtrlX, geom.outerArchY, geom.outerTopX, 0f)
    flapPath.close()

    canvas.save()
    canvas.clipPath(flapPath)
    // 5a. Opaque paper base guarantees zero transparent edge holes
    paperPaint.color = resolvedColors.bgInt
    canvas.drawPath(flapPath, paperPaint)

    // 5b. Mirrored lifted page reflected across the tilted crease axis
    val dotM = geom.creaseMidX * nx + geom.creaseArchY * ny
    REFLECT_MATRIX_VALUES[0] = 1f - 2f * nx * nx
    REFLECT_MATRIX_VALUES[1] = -2f * nx * ny
    REFLECT_MATRIX_VALUES[2] = 2f * dotM * nx
    REFLECT_MATRIX_VALUES[3] = -2f * ny * nx
    REFLECT_MATRIX_VALUES[4] = 1f - 2f * ny * ny
    REFLECT_MATRIX_VALUES[5] = 2f * dotM * ny
    REFLECT_MATRIX_VALUES[6] = 0f
    REFLECT_MATRIX_VALUES[7] = 0f
    REFLECT_MATRIX_VALUES[8] = 1f
    matrix.setValues(REFLECT_MATRIX_VALUES)
    canvas.save()
    canvas.concat(matrix)
    canvas.drawBitmap(leftBmp, 0f, 0f, paint)
    canvas.restore()

    // 5c. Matte uncoated paper-fiber veil so mirrored ink softly bleeds through reverse paper
    val tintBase = blendOpaqueRgb(resolvedColors.bgInt, resolvedColors.backBaseInt, if (isDark) 0.28f else 0.52f)
    val veilAlpha = if (isDark) 0xEC else 0xEA
    paperPaint.color = (veilAlpha shl 24) or (tintBase and 0x00FFFFFF)
    canvas.drawPath(flapPath, paperPaint)

    canvas.save()
    canvas.concat(matrix)
    canvas.drawRect(0f, 0f, w, h, PaperBackGrainCache.getPaint(isDark, density))
    canvas.restore()

    // 5d. Fold-normal-aligned matte diffuse crease-bend shading (no sharp white plastic stripe)
    val flapCreaseA = (((if (isDark) 0x30 else 0x1E) * fade * (0.45f + 0.55f * sinP)).roundToInt().coerceIn(0, 255) and 0xFE)
    val hlPeak = if (isDark) 0.025f else 0.045f
    val hlMaxA = ((hlPeak * fade * (0.40f + 0.60f * sinP) * 255f).roundToInt().coerceIn(0, 255) and 0xFE)
    val diffuseRgb = if (isDark) 0x00404248 else 0x00FFF8EE
    val midShadeA = (flapCreaseA * 0.14f).roundToInt().coerceIn(0, 255)
    val outerShadeA = (flapCreaseA * 0.26f).roundToInt().coerceIn(0, 255)
    val cylEndX = geom.creaseMidX + geom.rollDir * nx * rollW
    val cylEndY = geom.creaseArchY + geom.rollDir * ny * rollW
    val cylColors = UnitLinearGradientCache.getScratchColors7()
    cylColors[0] = (flapCreaseA shl 24) or shadowRgb
    cylColors[1] = ((flapCreaseA * 0.34f).roundToInt().coerceIn(0, 255) shl 24) or shadowRgb
    cylColors[2] = (hlMaxA shl 24) or diffuseRgb
    cylColors[3] = ((hlMaxA * 0.42f).roundToInt().coerceIn(0, 255) shl 24) or diffuseRgb
    cylColors[4] = 0
    cylColors[5] = (midShadeA shl 24) or shadowRgb
    cylColors[6] = (outerShadeA shl 24) or shadowRgb
    val cylKey = (3L shl 40) or (flapCreaseA.toLong() shl 32) or (hlMaxA.toLong() shl 24) or (shadowRgb and 0x00FFFFFF).toLong()
    UnitLinearGradientCache.apply(shaderPaint, cylKey, geom.creaseMidX, geom.creaseArchY, cylEndX, cylEndY, cylColors, CYLINDER_SEVEN_STOPS)
    canvas.drawPath(flapPath, shaderPaint)
    shaderPaint.shader = null
    canvas.restore()

    // Ultra-delicate curved paper outer edge rim
    ridgePaint.color = if (isDark) 0x1AFFFFFF else 0x12000000
    ridgePaint.strokeWidth = max(0.7f, density * 0.55f)
    rightPath.reset()
    rightPath.moveTo(geom.outerTopX, 0f)
    rightPath.quadTo(geom.outerCtrlX, geom.outerArchY, geom.outerBotX, h)
    canvas.drawPath(rightPath, ridgePaint)
}

/**
 * Dual-column center-spine hinged two-phase simulation (`spineX = W * 0.5`),
 * matched 1:1 with HarmonyOS `drawDualColumnSpineSimulation`:
 * - Zero `saveLayer`, `<= 20` vertical strips, `alpha = 255` opaque, zero fade-out.
 */
private fun drawDualColumnSpineSimulationToCanvas(
    canvas: Canvas,
    w: Float,
    h: Float,
    fromBmp: Bitmap,
    toBmp: Bitmap,
    turningNext: Boolean,
    progress: Float,
    tiltRatio: Float,
    resolvedColors: ResolvedTxtThemeColors,
    paint: Paint,
    shaderPaint: Paint,
    ridgePaint: Paint,
    scratchPath: AndroidPath,
    density: Float,
    offscreenCache: AndroidTxtOffscreenSlotCache?,
) {
    val meshVerts = offscreenCache?.scratchMeshVerts ?: FloatArray(SPINE_MESH_VERTEX_COUNT * 2)
    val meshColors = offscreenCache?.scratchMeshColors ?: IntArray(SPINE_MESH_VERTEX_COUNT)
    val outX = offscreenCache?.scratchMeshOuterX ?: FloatArray(SPINE_MESH_ROWS + 1)
    val outY = offscreenCache?.scratchMeshOuterY ?: FloatArray(SPINE_MESH_ROWS + 1)
    val srcRect = offscreenCache?.scratchSrcRect ?: Rect()
    val dstRect = offscreenCache?.scratchDstRect ?: RectF()
    val cols5 = offscreenCache?.scratchColors5 ?: IntArray(5)
    val cols3 = offscreenCache?.scratchColors3 ?: IntArray(3)

    val mesh = computeDualSpineSoftPageMesh(
        width = w,
        height = h,
        progress = progress,
        turningNext = turningNext,
        tiltRatio = tiltRatio,
        outVerts = meshVerts,
        outColors = meshColors,
        outOuterX = outX,
        outOuterY = outY,
    )
    val spineX = mesh.spineX
    val sinLift = mesh.sinLift
    val isDark = resolvedColors.isDark
    val shadowRgb = if (isDark) 0x000000 else 0x111111
    val hInt = h.roundToInt()
    val wInt = w.roundToInt()
    val spineInt = spineX.roundToInt()

    // 1. Stationary base plate (`left = L1`, `right = R2`), resting half untouched
    val leftBaseBmp = if (mesh.leftBaseUseFrom) fromBmp else toBmp
    val rightBaseBmp = if (mesh.rightBaseUseFrom) fromBmp else toBmp
    srcRect.set(0, 0, spineInt, hInt)
    dstRect.set(0f, 0f, spineX, h)
    canvas.drawBitmap(leftBaseBmp, srcRect, dstRect, paint)

    srcRect.set(spineInt, 0, wInt, hInt)
    dstRect.set(spineX, 0f, w, h)
    canvas.drawBitmap(rightBaseBmp, srcRect, dstRect, paint)

    // 2. Curved contour cast shadow + single hardware-accelerated `drawBitmapMesh` clipped to active half
    val leafBmp = if (mesh.leafUseFrom) fromBmp else toBmp
    val dirSign = if (mesh.leafOnRight) 1f else -1f
    val clipL = if (mesh.leafOnRight) spineX else 0f
    val clipR = if (mesh.leafOnRight) w else spineX

    canvas.save()
    canvas.clipRect(clipL, 0f, clipR, h)

    if (sinLift > 0.005f) {
        val shadowEnv = sinLift
        val heightRatio = min(1f, mesh.maxLiftZ / max(1f, mesh.halfW * 0.42f))
        val shadowW = max(10f * density, min(mesh.halfW * 0.32f, 72f * density) * (0.20f + 0.80f * heightRatio))
        val castA = ((if (isDark) 0x56 else 0x36) * shadowEnv).roundToInt().coerceIn(0, 255)
        val nearW = max(4f * density, min(mesh.halfW * 0.055f, 14f * density))
        val nearA = ((if (isDark) 0x2C else 0x1B) * shadowEnv).roundToInt().coerceIn(0, 255)
        if (castA > 0) {
            val midEdgeX = outX[SPINE_MESH_ROWS / 2]
            scratchPath.reset()
            scratchPath.moveTo(outX[0], max(-4f, outY[0]))
            for (r in 1..SPINE_MESH_ROWS) {
                scratchPath.lineTo(outX[r], outY[r])
            }
            for (r in SPINE_MESH_ROWS downTo 0) {
                scratchPath.lineTo(outX[r] + dirSign * shadowW, outY[r])
            }
            scratchPath.close()
            drawEasedFiveStopShadowToCanvas(
                canvas,
                scratchPath,
                midEdgeX,
                0f,
                midEdgeX + dirSign * shadowW,
                0f,
                castA,
                shadowRgb,
                shaderPaint,
                cols5,
            )
            if (nearA > 0) {
                drawNearCreaseShadowToCanvas(
                    canvas,
                    scratchPath,
                    midEdgeX,
                    0f,
                    midEdgeX + dirSign * nearW,
                    0f,
                    nearA,
                    shadowRgb,
                    shaderPaint,
                    cols3,
                )
            }
        }
    }

    // Single hardware-accelerated 3D soft-paper mesh call (zero slice seams, alpha = 255)
    canvas.drawBitmapMesh(
        leafBmp,
        SPINE_MESH_FULL_COLS,
        SPINE_MESH_ROWS,
        meshVerts,
        0,
        meshColors,
        0,
        paint,
    )

    // Soft translucent crest highlight following lifted paper arch (works on all 4 themes including OLED Dark)
    if (sinLift > 0.02f) {
        val midEdgeX = outX[SPINE_MESH_ROWS / 2]
        val crestSpan = max(12f * density, abs(midEdgeX - spineX))
        val crestCenterX = spineX + dirSign * crestSpan * 0.42f
        val crestHalfW = max(10f * density, crestSpan * 0.34f)
        val hlA = (((if (isDark) 0.045f else 0.13f) * sinLift * 255f).roundToInt().coerceIn(0, 255) and 0xFE)
        if (hlA > 0) {
            cols3[0] = 0
            cols3[1] = (hlA shl 24) or 0x00FFFFFF
            cols3[2] = 0
            val hlKey = (4L shl 40) or (hlA.toLong() shl 24)
            UnitLinearGradientCache.apply(
                shaderPaint,
                hlKey,
                crestCenterX - crestHalfW,
                0f,
                crestCenterX + crestHalfW,
                0f,
                cols3,
                CREST_HIGHLIGHT_STOPS,
            )
            scratchPath.reset()
            scratchPath.moveTo(spineX, 0f)
            for (r in 0..SPINE_MESH_ROWS) {
                scratchPath.lineTo(outX[r], outY[r])
            }
            scratchPath.lineTo(spineX, h)
            scratchPath.close()
            canvas.drawPath(scratchPath, shaderPaint)
            shaderPaint.shader = null
        }

        // Delicate curved paper-thickness outer edge rim
        ridgePaint.color = if (isDark) 0x16FFFFFF else 0x10000000
        ridgePaint.strokeWidth = max(0.7f, density * 0.60f)
        scratchPath.reset()
        scratchPath.moveTo(outX[0], outY[0])
        for (r in 1..SPINE_MESH_ROWS) {
            scratchPath.lineTo(outX[r], outY[r])
        }
        canvas.drawPath(scratchPath, ridgePaint)
    }

    canvas.restore()

    // 4. Incremental center book-spine gutter deepening only (static spreads already bake 1x basePeak,
    //    so adding only `sinLift`-weighted extra alpha avoids the 1x -> 2x pop-in on frame 1)
    val basePeak = computeCenterSpinePeakAlpha(isDark, resolvedColors.wireValue)
    val extraPeak = min(0.14f, basePeak * 0.62f * sinLift)
    val qPeakByte = ((extraPeak * 255f).roundToInt().coerceIn(0, 255) and 0xFE)
    if (qPeakByte > 0) {
        val gutterW = max(14f, BOOK_SPINE_GUTTER_WIDTH_DP * density)
        val halfG = gutterW * 0.5f
        val rgb = shadowRgb and 0x00FFFFFF
        val pA = (qPeakByte shl 24) or rgb
        val sA = (((qPeakByte * 0.42f).roundToInt().coerceIn(0, 255)) shl 24) or rgb
        cols5[0] = 0; cols5[1] = sA; cols5[2] = pA; cols5[3] = sA; cols5[4] = 0
        val spineKey = (5L shl 40) or (qPeakByte.toLong() shl 24) or rgb.toLong()
        UnitLinearGradientCache.apply(
            shaderPaint,
            spineKey,
            spineX - halfG,
            0f,
            spineX + halfG,
            0f,
            cols5,
            CENTER_SPINE_GUTTER_POS,
        )
        canvas.drawRect(spineX - halfG, 0f, spineX + halfG, h, shaderPaint)
        shaderPaint.shader = null
    }
}

private fun drawEdgeShadowToCanvas(
    canvas: Canvas,
    viewWidth: Float,
    viewHeight: Float,
    edgeX: Float,
    shadowWidth: Float,
    toRight: Boolean,
    alphaFactor: Float,
    shaderPaint: Paint,
) {
    val safeAlpha = alphaFactor.coerceIn(0f, 1f)
    if (safeAlpha <= 0.01f) return
    val qA1 = (((0.28f * safeAlpha) * 255f).roundToInt().coerceIn(0, 255) and 0xFE)
    val qA2 = (((0.10f * safeAlpha) * 255f).roundToInt().coerceIn(0, 255) and 0xFE)
    val a1 = qA1 shl 24
    val a2 = qA2 shl 24
    val edgeCols = UnitLinearGradientCache.getScratchColors3()
    if (toRight) {
        val w = shadowWidth.coerceAtMost((viewWidth - edgeX).coerceAtLeast(0f))
        if (w <= 0.5f) return
        edgeCols[0] = a1; edgeCols[1] = a2; edgeCols[2] = AndroidColor.TRANSPARENT
        val key = (6L shl 40) or (qA1.toLong() shl 24) or qA2.toLong()
        UnitLinearGradientCache.apply(shaderPaint, key, edgeX, 0f, edgeX + w, 0f, edgeCols, SHADOW_RIGHT_STOPS)
        canvas.drawRect(edgeX, 0f, edgeX + w, viewHeight, shaderPaint)
        shaderPaint.shader = null
    } else {
        val left = (edgeX - shadowWidth).coerceAtLeast(0f)
        val w = (edgeX - left).coerceAtLeast(0f)
        if (w <= 0.5f) return
        edgeCols[0] = AndroidColor.TRANSPARENT; edgeCols[1] = a2; edgeCols[2] = a1
        val key = (7L shl 40) or (qA1.toLong() shl 24) or qA2.toLong()
        UnitLinearGradientCache.apply(shaderPaint, key, left, 0f, edgeX, 0f, edgeCols, SHADOW_LEFT_STOPS)
        canvas.drawRect(left, 0f, edgeX, viewHeight, shaderPaint)
        shaderPaint.shader = null
    }
}

