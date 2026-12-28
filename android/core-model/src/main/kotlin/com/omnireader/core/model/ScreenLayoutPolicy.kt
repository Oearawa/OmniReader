package com.omnireader.core.model

enum class ScreenNavigationMode {
    BOTTOM_IMMERSIVE,
    SIDE,
}

/**
 * Pure aspect-ratio & window-size layout policy aligned with NoyACG NavigationMode / BreakpointManager
 * and `shared/test-vectors/screen_layout.vectors.json`.
 */
object ScreenLayoutPolicy {
    const val INITIAL_SIDE_RATIO: Double = 1.20
    const val SIDE_ENTER_RATIO: Double = 1.25
    const val BOTTOM_ENTER_RATIO: Double = 1.15
    const val RATIO_EPSILON: Double = 1e-6
    const val MIN_DUAL_COLUMN_WIDTH_VP: Double = 600.0
    const val MIN_SQUARE_DUAL_COLUMN_RATIO: Double = 0.85

    fun windowAspectRatio(widthVp: Double, heightVp: Double): Double {
        if (!widthVp.isFinite() || !heightVp.isFinite() || widthVp <= 0.0 || heightVp <= 0.0) {
            return 0.0
        }
        return widthVp / heightVp
    }

    fun resolveNavigationMode(
        widthVp: Double,
        heightVp: Double,
        current: ScreenNavigationMode? = null,
    ): ScreenNavigationMode {
        val ratio = windowAspectRatio(widthVp, heightVp)
        if (ratio <= 0.0) {
            return current ?: ScreenNavigationMode.BOTTOM_IMMERSIVE
        }
        if (current == null) {
            return if (ratio + RATIO_EPSILON >= INITIAL_SIDE_RATIO) {
                ScreenNavigationMode.SIDE
            } else {
                ScreenNavigationMode.BOTTOM_IMMERSIVE
            }
        }
        if (current == ScreenNavigationMode.BOTTOM_IMMERSIVE) {
            return if (ratio + RATIO_EPSILON >= SIDE_ENTER_RATIO) {
                ScreenNavigationMode.SIDE
            } else {
                ScreenNavigationMode.BOTTOM_IMMERSIVE
            }
        }
        return if (ratio <= BOTTOM_ENTER_RATIO + RATIO_EPSILON) {
            ScreenNavigationMode.BOTTOM_IMMERSIVE
        } else {
            ScreenNavigationMode.SIDE
        }
    }

    fun supportsDualColumn(widthVp: Double, heightVp: Double): Boolean {
        val ratio = windowAspectRatio(widthVp, heightVp)
        if (ratio <= 0.0 || widthVp < MIN_DUAL_COLUMN_WIDTH_VP) {
            return false
        }
        return resolveNavigationMode(widthVp, heightVp) == ScreenNavigationMode.SIDE
    }

    fun resolveEffectiveColumnCount(
        widthVp: Double,
        heightVp: Double,
        dualColumnMode: String,
    ): Int {
        return when (dualColumnMode.trim().lowercase()) {
            "single" -> 1
            "double" -> 2
            else -> if (supportsDualColumn(widthVp, heightVp)) 2 else 1
        }
    }

    data class ReaderLayoutSpec(
        val viewportWidthDp: Double,
        val viewportHeightDp: Double,
        val canUseDualColumn: Boolean,
        val effectiveColumnCount: Int,
        val layoutSignature: String,
        val paintSignature: String = "",
    )

    fun resolveAuthoritativeViewportDp(
        measuredWidthPx: Int,
        measuredHeightPx: Int,
        density: Float,
        configWidthDp: Double,
        configHeightDp: Double,
    ): Pair<Double, Double> {
        val safeDensity = if (density.isFinite() && density > 0f) density.toDouble() else 1.0
        val hasMeasured = measuredWidthPx > 0 && measuredHeightPx > 0
        val hasConfig = configWidthDp.isFinite() && configHeightDp.isFinite() &&
            configWidthDp > 0.0 && configHeightDp > 0.0
        if (hasMeasured && hasConfig) {
            val measuredLandscape = measuredWidthPx > measuredHeightPx
            val configLandscape = configWidthDp > configHeightDp
            if (measuredLandscape != configLandscape) {
                return configWidthDp to configHeightDp
            }
            return (measuredWidthPx / safeDensity) to (measuredHeightPx / safeDensity)
        }
        if (hasMeasured) {
            return (measuredWidthPx / safeDensity) to (measuredHeightPx / safeDensity)
        }
        return configWidthDp.coerceAtLeast(1.0) to configHeightDp.coerceAtLeast(1.0)
    }

    fun resolveReaderLayoutSpec(
        viewportWidthDp: Double,
        viewportHeightDp: Double,
        dualColumnMode: String,
        pageTurnMode: String,
        fontSizeSp: Double,
        lineHeightMultiplier: Double,
        horizontalMarginDp: Double,
        paragraphSpacingEm: Double,
        firstLineIndent: Boolean,
        fontFamily: String,
        themeSignature: String,
        safeTopPx: Float = 0f,
        safeBottomPx: Float = 0f,
        safeLeftPx: Int = 0,
        safeRightPx: Int = 0,
    ): ReaderLayoutSpec {
        val safeW = if (viewportWidthDp.isFinite() && viewportWidthDp > 0.0) viewportWidthDp else 360.0
        val safeH = if (viewportHeightDp.isFinite() && viewportHeightDp > 0.0) viewportHeightDp else 800.0
        val canDual = true
        val effectiveCols = resolveEffectiveColumnCount(safeW, safeH, dualColumnMode)
        val sig = "${kotlin.math.round(safeW).toInt()}x${kotlin.math.round(safeH).toInt()}|" +
            "$effectiveCols|$pageTurnMode|" +
            "${kotlin.math.round(fontSizeSp * 10.0).toInt()}|" +
            "${kotlin.math.round(lineHeightMultiplier * 100.0).toInt()}|" +
            "${kotlin.math.round(horizontalMarginDp).toInt()}|" +
            "${kotlin.math.round(paragraphSpacingEm * 100.0).toInt()}|" +
            "${if (firstLineIndent) 1 else 0}|$fontFamily|" +
            "${kotlin.math.round(safeTopPx).toInt()}_${kotlin.math.round(safeBottomPx).toInt()}_${safeLeftPx}_${safeRightPx}"
        return ReaderLayoutSpec(
            viewportWidthDp = safeW,
            viewportHeightDp = safeH,
            canUseDualColumn = canDual,
            effectiveColumnCount = effectiveCols,
            layoutSignature = sig,
            paintSignature = themeSignature,
        )
    }
}
