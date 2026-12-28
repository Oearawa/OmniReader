package com.omnireader.feature.ui

import androidx.compose.material3.windowsizeclass.WindowWidthSizeClass
import org.junit.Assert.assertEquals
import org.junit.Test

class AdaptiveLayoutResolverTest {
    @Test
    fun resolve_mapsWindowWidthClassesCorrectly() {
        val compact = AdaptiveLayoutResolver.resolve(WindowWidthSizeClass.Compact)
        assertEquals(AdaptiveNavigationType.BOTTOM_BAR, compact.navigationType)

        val medium = AdaptiveLayoutResolver.resolve(WindowWidthSizeClass.Medium)
        assertEquals(AdaptiveNavigationType.NAVIGATION_RAIL, medium.navigationType)

        val expanded = AdaptiveLayoutResolver.resolve(WindowWidthSizeClass.Expanded)
        assertEquals(AdaptiveNavigationType.PERMANENT_DRAWER, expanded.navigationType)
    }

    @Test
    fun resolveBookshelfColumnsForWidth_scalesFullWidthBookshelfCleanly() {
        // Narrow & straight phones yield 2-3 columns
        assertEquals(2, AdaptiveLayoutResolver.resolveBookshelfColumnsForWidth(280))
        assertEquals(3, AdaptiveLayoutResolver.resolveBookshelfColumnsForWidth(360))
        assertEquals(3, AdaptiveLayoutResolver.resolveBookshelfColumnsForWidth(412))

        // Medium & wide full-width containers scale up cleanly up to 6 columns
        assertEquals(4, AdaptiveLayoutResolver.resolveBookshelfColumnsForWidth(600))
        assertEquals(6, AdaptiveLayoutResolver.resolveBookshelfColumnsForWidth(960))
    }
}
