package com.omnireader.feature.ui

import androidx.compose.material3.windowsizeclass.WindowWidthSizeClass

enum class AdaptiveNavigationType {
    BOTTOM_BAR,
    NAVIGATION_RAIL,
    PERMANENT_DRAWER,
}

enum class TopLevelDestination(val label: String) {
    BOOKSHELF("书架"),
    STATS("统计"),
    EXPLORE("探索"),
    SETTINGS("设置"),
}

data class AdaptiveLayoutSpec(
    val widthSizeClass: WindowWidthSizeClass,
    val navigationType: AdaptiveNavigationType,
    val bookshelfFixedColumns: Int?,
    val bookshelfAdaptiveMinWidthDp: Int?,
)

object AdaptiveLayoutResolver {
    fun resolve(widthSizeClass: WindowWidthSizeClass): AdaptiveLayoutSpec = when (widthSizeClass) {
        WindowWidthSizeClass.Compact -> AdaptiveLayoutSpec(
            widthSizeClass = widthSizeClass,
            navigationType = AdaptiveNavigationType.BOTTOM_BAR,
            bookshelfFixedColumns = 3,
            bookshelfAdaptiveMinWidthDp = null,
        )

        WindowWidthSizeClass.Medium -> AdaptiveLayoutSpec(
            widthSizeClass = widthSizeClass,
            navigationType = AdaptiveNavigationType.NAVIGATION_RAIL,
            bookshelfFixedColumns = 4,
            bookshelfAdaptiveMinWidthDp = null,
        )

        WindowWidthSizeClass.Expanded -> AdaptiveLayoutSpec(
            widthSizeClass = widthSizeClass,
            navigationType = AdaptiveNavigationType.PERMANENT_DRAWER,
            bookshelfFixedColumns = null,
            bookshelfAdaptiveMinWidthDp = 156,
        )

        else -> AdaptiveLayoutSpec(
            widthSizeClass = widthSizeClass,
            navigationType = AdaptiveNavigationType.BOTTOM_BAR,
            bookshelfFixedColumns = 3,
            bookshelfAdaptiveMinWidthDp = null,
        )
    }

    /**
     * Computes bookshelf column count from the ACTUAL full-width bookshelf container width (dp).
     */
    fun resolveBookshelfColumnsForWidth(containerWidthDp: Int): Int {
        if (containerWidthDp <= 0) return 3
        if (containerWidthDp < 600) {
            return if (containerWidthDp < 300) 2 else 3
        }
        val usable = (containerWidthDp - 32).coerceAtLeast(0)
        return ((usable + 12) / 136).coerceIn(3, 6)
    }
}
