package com.omnireader.feature.ui

import androidx.compose.material3.windowsizeclass.WindowWidthSizeClass
import com.omnireader.core.model.BookFormat
import com.omnireader.engine.reader.EpubEngine
import com.omnireader.engine.reader.PdfEngine
import com.omnireader.engine.reader.ReaderEngineRouter
import com.omnireader.engine.reader.TxtEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AdaptiveLayoutSpecTest {

    @Test
    fun compactWidth_usesBottomBarAnd3Columns() {
        val spec = AdaptiveLayoutResolver.resolve(WindowWidthSizeClass.Compact)
        assertEquals(AdaptiveNavigationType.BOTTOM_BAR, spec.navigationType)
        assertEquals(3, spec.bookshelfFixedColumns)
        assertNull(spec.bookshelfAdaptiveMinWidthDp)
    }

    @Test
    fun mediumWidth_usesNavigationRailAnd4Columns() {
        val spec = AdaptiveLayoutResolver.resolve(WindowWidthSizeClass.Medium)
        assertEquals(AdaptiveNavigationType.NAVIGATION_RAIL, spec.navigationType)
        assertEquals(4, spec.bookshelfFixedColumns)
        assertNull(spec.bookshelfAdaptiveMinWidthDp)
    }

    @Test
    fun expandedWidth_usesPermanentDrawerAdaptiveColumnsWithoutSplitPane() {
        val spec = AdaptiveLayoutResolver.resolve(WindowWidthSizeClass.Expanded)
        assertEquals(AdaptiveNavigationType.PERMANENT_DRAWER, spec.navigationType)
        assertNull(spec.bookshelfFixedColumns)
        assertNotNull(spec.bookshelfAdaptiveMinWidthDp)
    }

    @Test
    fun readerEngineRouter_routesEachFormatToIsolatedEngine() {
        val router = ReaderEngineRouter()
        assertTrue(router.engineFor(BookFormat.TXT) is TxtEngine)
        assertTrue(router.engineFor(BookFormat.WEB) is TxtEngine)
        assertTrue(router.engineFor(BookFormat.EPUB) is EpubEngine)
        assertTrue(router.engineFor(BookFormat.PDF) is PdfEngine)
    }
}
