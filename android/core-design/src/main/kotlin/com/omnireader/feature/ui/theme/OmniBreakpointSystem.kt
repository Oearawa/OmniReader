package com.omnireader.feature.ui.theme

import androidx.compose.runtime.Immutable
import kotlin.math.max

/**
 * Unified 3-breakpoint adaptive layout tier shared 1:1 with HarmonyOS.
 */
enum class OmniBreakpoint(val wire: String) {
    SM("sm"),
    MD("md"),
    LG("lg"),
}

const val GRID_COLUMNS: Int = 24
const val BREAKPOINT_SM_MAX_DP: Int = 600
const val BREAKPOINT_MD_MAX_DP: Int = 840
const val OMNI_READABLE_MAX_WIDTH_DP: Int = 720

/**
 * Resolves the canonical breakpoint for a window width in dp.
 * Non-finite or non-positive widths safely fall back to [OmniBreakpoint.SM].
 */
fun resolveOmniBreakpoint(widthDp: Float): OmniBreakpoint {
    if (!widthDp.isFinite() || widthDp <= 0f) {
        return OmniBreakpoint.SM
    }
    return when {
        widthDp < BREAKPOINT_SM_MAX_DP -> OmniBreakpoint.SM
        widthDp < BREAKPOINT_MD_MAX_DP -> OmniBreakpoint.MD
        else -> OmniBreakpoint.LG
    }
}

/**
 * Cross-platform responsive layout specification on a 24-column grid.
 */
@Immutable
data class OmniLayoutSpec(
    val breakpoint: OmniBreakpoint,
    val pageMarginDp: Int,
    val gutterDp: Int,
    val bookshelfColumns: Int,
    val bookshelfColSpan: Int,
    val hudBarMaxWidthDp: Int,
    val sidePaneWidthDp: Int,
    val listDetailLeftCols: Int,
    val listDetailRightCols: Int,
)

/**
 * Resolves [OmniLayoutSpec] from the available window width in dp.
 * Non-finite or non-positive widths are clamped to `0f` and map to [OmniBreakpoint.SM].
 */
fun resolveOmniLayoutSpec(widthDp: Float): OmniLayoutSpec {
    val safeW = if (!widthDp.isFinite() || widthDp <= 0f) 0f else widthDp
    val breakpoint = resolveOmniBreakpoint(safeW)
    return when (breakpoint) {
        OmniBreakpoint.SM -> {
            val cols = if (safeW > 0f && safeW < 300f) 2 else 3
            val colSpan = if (cols == 2) 12 else 8
            OmniLayoutSpec(
                breakpoint = breakpoint,
                pageMarginDp = OmniSpacingTokens.pageMarginDp(breakpoint),
                gutterDp = 12,
                bookshelfColumns = cols,
                bookshelfColSpan = colSpan,
                hudBarMaxWidthDp = max(0, safeW.toInt() - 32),
                sidePaneWidthDp = 0,
                listDetailLeftCols = 0,
                listDetailRightCols = GRID_COLUMNS,
            )
        }

        OmniBreakpoint.MD -> OmniLayoutSpec(
            breakpoint = breakpoint,
            pageMarginDp = OmniSpacingTokens.pageMarginDp(breakpoint),
            gutterDp = 16,
            bookshelfColumns = 4,
            bookshelfColSpan = 6,
            hudBarMaxWidthDp = 560,
            sidePaneWidthDp = 360,
            listDetailLeftCols = 0,
            listDetailRightCols = GRID_COLUMNS,
        )

        OmniBreakpoint.LG -> OmniLayoutSpec(
            breakpoint = breakpoint,
            pageMarginDp = OmniSpacingTokens.pageMarginDp(breakpoint),
            gutterDp = 20,
            bookshelfColumns = 6,
            bookshelfColSpan = 4,
            hudBarMaxWidthDp = 560,
            sidePaneWidthDp = 400,
            listDetailLeftCols = 9,
            listDetailRightCols = 15,
        )
    }
}
