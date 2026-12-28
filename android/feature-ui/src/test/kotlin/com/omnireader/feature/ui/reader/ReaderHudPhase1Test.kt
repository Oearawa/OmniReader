package com.omnireader.feature.ui.reader

import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.feature.ui.theme.OmniBreakpoint
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.wcagContrastRatio
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderHudPhase1Test {

    @Test
    fun resolveReaderThemeBgHexHandlesBuiltinsCustomAndFallback() {
        val customThemes = listOf(
            CustomThemeRecord(
                themeId = "amber",
                name = "琥珀",
                backgroundHex = "#F3E5C8",
                textHex = "#2A2218",
                secondaryTextHex = "#6A5D4D",
                accentHex = "#B36A1E",
                isDark = false,
            ),
            CustomThemeRecord(
                themeId = "deleted_theme",
                name = "已删除",
                backgroundHex = "#123456",
                textHex = "#EEEEEE",
                secondaryTextHex = "#BBBBBB",
                accentHex = "#2F80ED",
                isDark = true,
                deleted = true,
            ),
        )

        assertEquals("#FFFFFF", resolveReaderThemeBgHex("light", customThemes))
        assertEquals("#F5EFE4", resolveReaderThemeBgHex("sepia", customThemes))
        assertEquals("#DCEAD6", resolveReaderThemeBgHex("green", customThemes))
        assertEquals("#111214", resolveReaderThemeBgHex("dark", customThemes))
        assertEquals("#F3E5C8", resolveReaderThemeBgHex("custom:amber", customThemes))
        assertEquals("#F5EFE4", resolveReaderThemeBgHex("custom:deleted_theme", customThemes))
        assertEquals("#F5EFE4", resolveReaderThemeBgHex("custom:missing", customThemes))
        assertEquals("#F5EFE4", resolveReaderThemeBgHex("unknown", customThemes))
    }

    @Test
    fun resolveReaderGlassStyleMeetsWcagContrastAcrossAllThemes() {
        val customThemes = listOf(
            CustomThemeRecord(
                themeId = "warm_paper",
                name = "暖纸",
                backgroundHex = "#EFE4CF",
                textHex = "#262018",
                secondaryTextHex = "#6B6052",
                accentHex = "#2F80ED",
                isDark = false,
            ),
            CustomThemeRecord(
                themeId = "night_slate",
                name = "夜石",
                backgroundHex = "#181C22",
                textHex = "#E4E8EE",
                secondaryTextHex = "#9BA3AE",
                accentHex = "#5EA3FF",
                isDark = true,
            ),
        )

        val cases = listOf(
            "light" to false,
            "sepia" to false,
            "green" to false,
            "dark" to true,
            "custom:warm_paper" to false,
            "custom:night_slate" to true,
        )

        cases.forEach { (wire, isDark) ->
            val bgHex = resolveReaderThemeBgHex(wire, customThemes)
            val style = resolveReaderGlassStyle(bgHex, isDark)
            val fillRgb = style.fillHex.substring(3).toInt(16)
            val fallbackRgb = style.fillFallbackHex.substring(3).toInt(16)
            val primaryRgb = style.inkPrimaryHex.substring(1).toInt(16)
            val secondaryRgb = style.inkSecondaryHex.substring(1).toInt(16)

            val primaryFillContrast = wcagContrastRatio(primaryRgb, fillRgb)
            val secondaryFillContrast = wcagContrastRatio(secondaryRgb, fillRgb)
            val primaryFallbackContrast = wcagContrastRatio(primaryRgb, fallbackRgb)
            val secondaryFallbackContrast = wcagContrastRatio(secondaryRgb, fallbackRgb)

            assertTrue(
                "primary/fill contrast < 4.5 for $wire: $primaryFillContrast",
                primaryFillContrast >= 4.5,
            )
            assertTrue(
                "secondary/fill contrast < 4.5 for $wire: $secondaryFillContrast",
                secondaryFillContrast >= 4.5,
            )
            assertTrue(
                "primary/fallback contrast < 4.5 for $wire: $primaryFallbackContrast",
                primaryFallbackContrast >= 4.5,
            )
            assertTrue(
                "secondary/fallback contrast < 4.5 for $wire: $secondaryFallbackContrast",
                secondaryFallbackContrast >= 4.5,
            )
        }
    }

    @Test
    fun layoutSpecMapsCompactBottomSheetAndExpandedSupportingPane() {
        val phone = resolveOmniLayoutSpec(390f)
        assertEquals(OmniBreakpoint.SM, phone.breakpoint)
        assertEquals(0, phone.sidePaneWidthDp)

        val foldable = resolveOmniLayoutSpec(600f)
        assertEquals(OmniBreakpoint.MD, foldable.breakpoint)
        assertEquals(360, foldable.sidePaneWidthDp)
        assertEquals(560, foldable.hudBarMaxWidthDp)

        val tablet = resolveOmniLayoutSpec(840f)
        assertEquals(OmniBreakpoint.LG, tablet.breakpoint)
        assertEquals(400, tablet.sidePaneWidthDp)
        assertEquals(560, tablet.hudBarMaxWidthDp)

        val desktop = resolveOmniLayoutSpec(1080f)
        assertEquals(OmniBreakpoint.LG, desktop.breakpoint)
        assertEquals(400, desktop.sidePaneWidthDp)
        assertEquals(560, desktop.hudBarMaxWidthDp)
    }

    @Test
    fun scrollPagesMatchChapterPreventsStaleChapterCachePoisoning() {
        val ch4Page = com.omnireader.engine.reader.txt.RenderedPage(
            pageIndex = 0,
            chapterIndex = 3,
            startCharOffset = 0,
            endCharOffset = 10,
            anchorText = "ch4",
            lines = emptyList(),
        )
        assertTrue(scrollPagesMatchChapter(3, listOf(ch4Page)))
        assertTrue(!scrollPagesMatchChapter(5, listOf(ch4Page)))
        assertTrue(scrollPagesMatchChapter(5, emptyList()))
    }
}
