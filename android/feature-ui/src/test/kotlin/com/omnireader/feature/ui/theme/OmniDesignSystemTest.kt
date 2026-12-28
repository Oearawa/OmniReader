package com.omnireader.feature.ui.theme

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OmniDesignSystemTest {

    @Test
    fun spacingLadderAndSemanticMappingsMatchContract() {
        assertEquals(2, OmniSpacingTokens.SPACE_025_DP)
        assertEquals(4, OmniSpacingTokens.SPACE_050_DP)
        assertEquals(8, OmniSpacingTokens.SPACE_100_DP)
        assertEquals(12, OmniSpacingTokens.SPACE_150_DP)
        assertEquals(16, OmniSpacingTokens.SPACE_200_DP)
        assertEquals(20, OmniSpacingTokens.SPACE_250_DP)
        assertEquals(24, OmniSpacingTokens.SPACE_300_DP)
        assertEquals(32, OmniSpacingTokens.SPACE_400_DP)
        assertEquals(48, OmniSpacingTokens.SPACE_600_DP)
        assertEquals(64, OmniSpacingTokens.SPACE_800_DP)

        assertEquals(4, OmniSpacingTokens.INLINE_TIGHT_DP)
        assertEquals(8, OmniSpacingTokens.INLINE_DEFAULT_DP)
        assertEquals(12, OmniSpacingTokens.INLINE_RELAXED_DP)
        assertEquals(8, OmniSpacingTokens.STACK_TIGHT_DP)
        assertEquals(12, OmniSpacingTokens.STACK_CARD_DP)
        assertEquals(24, OmniSpacingTokens.STACK_SECTION_DP)
        assertEquals(12, OmniSpacingTokens.INSET_COMPACT_DP)
        assertEquals(16, OmniSpacingTokens.INSET_DEFAULT_DP)
        assertEquals(20, OmniSpacingTokens.INSET_SPACIOUS_DP)

        assertEquals(16, OmniSpacingTokens.pageMarginDp(OmniBreakpoint.SM))
        assertEquals(24, OmniSpacingTokens.pageMarginDp(OmniBreakpoint.MD))
        assertEquals(32, OmniSpacingTokens.pageMarginDp(OmniBreakpoint.LG))
        assertEquals(16f, OmniSpacingTokens.pageMargin(OmniBreakpoint.SM).value, 0.001f)
        assertEquals(24f, OmniSpacingTokens.pageMargin(OmniBreakpoint.MD).value, 0.001f)
        assertEquals(32f, OmniSpacingTokens.pageMargin(OmniBreakpoint.LG).value, 0.001f)
    }

    @Test
    fun shapeTokensMatchContract() {
        assertEquals(6, OmniShapeTokens.RADIUS_XS_DP)
        assertEquals(8, OmniShapeTokens.RADIUS_COVER_DP)
        assertEquals(12, OmniShapeTokens.RADIUS_CONTROL_DP)
        assertEquals(16, OmniShapeTokens.RADIUS_CARD_DP)
        assertEquals(24, OmniShapeTokens.RADIUS_SHEET_DP)
        assertEquals(999, OmniShapeTokens.RADIUS_PILL_DP)
        assertEquals(0.5f, OmniShapeTokens.HAIRLINE_WIDTH_DP, 0.001f)
        assertEquals(0.75f, OmniShapeTokens.BORDER_WIDTH_DP, 0.001f)
    }

    @Test
    fun layoutSpecResolvesAcrossAllBreakpointsAndEdgeWidths() {
        assertEquals(24, GRID_COLUMNS)
        assertEquals(600, BREAKPOINT_SM_MAX_DP)
        assertEquals(840, BREAKPOINT_MD_MAX_DP)

        val w280 = resolveOmniLayoutSpec(280f)
        assertEquals(OmniBreakpoint.SM, w280.breakpoint)
        assertEquals("sm", w280.breakpoint.wire)
        assertEquals(16, w280.pageMarginDp)
        assertEquals(12, w280.gutterDp)
        assertEquals(2, w280.bookshelfColumns)
        assertEquals(12, w280.bookshelfColSpan)
        assertEquals(248, w280.hudBarMaxWidthDp)
        assertEquals(0, w280.sidePaneWidthDp)
        assertEquals(0, w280.listDetailLeftCols)
        assertEquals(24, w280.listDetailRightCols)

        val w390 = resolveOmniLayoutSpec(390f)
        assertEquals(OmniBreakpoint.SM, w390.breakpoint)
        assertEquals(3, w390.bookshelfColumns)
        assertEquals(8, w390.bookshelfColSpan)
        assertEquals(358, w390.hudBarMaxWidthDp)
        assertEquals(0, w390.sidePaneWidthDp)

        val w600 = resolveOmniLayoutSpec(600f)
        assertEquals(OmniBreakpoint.MD, w600.breakpoint)
        assertEquals("md", w600.breakpoint.wire)
        assertEquals(24, w600.pageMarginDp)
        assertEquals(16, w600.gutterDp)
        assertEquals(4, w600.bookshelfColumns)
        assertEquals(6, w600.bookshelfColSpan)
        assertEquals(560, w600.hudBarMaxWidthDp)
        assertEquals(360, w600.sidePaneWidthDp)
        assertEquals(0, w600.listDetailLeftCols)
        assertEquals(24, w600.listDetailRightCols)

        val w720 = resolveOmniLayoutSpec(720f)
        assertEquals(OmniBreakpoint.MD, w720.breakpoint)
        assertEquals(4, w720.bookshelfColumns)
        assertEquals(360, w720.sidePaneWidthDp)

        val w840 = resolveOmniLayoutSpec(840f)
        assertEquals(OmniBreakpoint.LG, w840.breakpoint)
        assertEquals("lg", w840.breakpoint.wire)
        assertEquals(32, w840.pageMarginDp)
        assertEquals(20, w840.gutterDp)
        assertEquals(6, w840.bookshelfColumns)
        assertEquals(4, w840.bookshelfColSpan)
        assertEquals(560, w840.hudBarMaxWidthDp)
        assertEquals(400, w840.sidePaneWidthDp)
        assertEquals(9, w840.listDetailLeftCols)
        assertEquals(15, w840.listDetailRightCols)

        val w1080 = resolveOmniLayoutSpec(1080f)
        assertEquals(OmniBreakpoint.LG, w1080.breakpoint)
        assertEquals(6, w1080.bookshelfColumns)
        assertEquals(400, w1080.sidePaneWidthDp)

        listOf(-10f, Float.NaN, Float.POSITIVE_INFINITY, 0f).forEach { edgeWidth ->
            val spec = resolveOmniLayoutSpec(edgeWidth)
            assertEquals("width=$edgeWidth", OmniBreakpoint.SM, spec.breakpoint)
            assertEquals("width=$edgeWidth", 3, spec.bookshelfColumns)
            assertEquals("width=$edgeWidth", 8, spec.bookshelfColSpan)
            assertEquals("width=$edgeWidth", 0, spec.hudBarMaxWidthDp)
            assertEquals("width=$edgeWidth", 0, spec.sidePaneWidthDp)
            assertEquals("width=$edgeWidth", 24, spec.listDetailRightCols)
        }
    }

    @Test
    fun surfacePaletteBridgesToWeReadPalette() {
        val light = omniSurfacePalette(isDark = false)
        assertFalse(light.isDark)
        assertEquals(18, light.glassBlurRadiusDp)
        val lightBridge = light.toWeReadPalette()
        assertFalse(lightBridge.isDark)
        assertEquals(light.paperCanvas, lightBridge.canvas)
        assertEquals(light.paperSurface, lightBridge.surface)
        assertEquals(light.inkPrimary, lightBridge.primaryText)
        assertEquals(light.inkSecondary, lightBridge.secondaryText)

        val dark = omniSurfacePalette(isDark = true)
        assertTrue(dark.isDark)
        assertEquals(20, dark.glassBlurRadiusDp)
        val darkBridge = dark.toWeReadPalette()
        assertTrue(darkBridge.isDark)
        assertEquals(dark.paperCanvas, darkBridge.canvas)
        assertEquals(dark.paperSurface, darkBridge.surface)
        assertEquals(dark.inkPrimary, darkBridge.primaryText)
        assertEquals(dark.inkSecondary, darkBridge.secondaryText)
    }

    @Test
    fun glassStyleHandlesThemesShortHexAndInvalidHexWithWcagContrast() {
        val argbRegex = Regex("^#[0-9A-F]{8}$")
        val rgbRegex = Regex("^#[0-9A-F]{6}$")

        val cases = listOf(
            "#FFFFFF" to false,
            "#F5ECD7" to false,
            "#DCEAD6" to false,
            "#111214" to true,
            "#123456" to true,
            "#ABC" to false,
            "not-a-color" to false,
            "not-a-color" to true,
        )

        cases.forEach { (bgHex, isDark) ->
            val style = resolveReaderGlassStyle(bgHex, isDark)
            assertTrue("fillHex=${style.fillHex}", argbRegex.matches(style.fillHex))
            assertTrue("fillFallbackHex=${style.fillFallbackHex}", argbRegex.matches(style.fillFallbackHex))
            assertTrue("strokeTopHex=${style.strokeTopHex}", argbRegex.matches(style.strokeTopHex))
            assertTrue("strokeOuterHex=${style.strokeOuterHex}", argbRegex.matches(style.strokeOuterHex))
            assertTrue("inkPrimaryHex=${style.inkPrimaryHex}", rgbRegex.matches(style.inkPrimaryHex))
            assertTrue("inkSecondaryHex=${style.inkSecondaryHex}", rgbRegex.matches(style.inkSecondaryHex))

            assertEquals(if (isDark) "#DB" else "#E0", style.fillHex.substring(0, 3))
            assertEquals(if (isDark) "#F7" else "#F9", style.fillFallbackHex.substring(0, 3))
            assertEquals(if (isDark) "#24FFFFFF" else "#80FFFFFF", style.strokeTopHex)
            assertEquals(if (isDark) "#14FFFFFF" else "#161A1918", style.strokeOuterHex)
            assertEquals(if (isDark) 20 else 18, style.blurRadiusDp)
            assertEquals(isDark, style.isDark)

            val fillRgb = style.fillHex.substring(3).toInt(16)
            val inkPrimaryRgb = style.inkPrimaryHex.substring(1).toInt(16)
            val inkSecondaryRgb = style.inkSecondaryHex.substring(1).toInt(16)

            val primaryRatio = wcagContrastRatio(inkPrimaryRgb, fillRgb)
            val secondaryRatio = wcagContrastRatio(inkSecondaryRgb, fillRgb)
            assertTrue(
                "primary contrast too low for ($bgHex, isDark=$isDark): $primaryRatio",
                primaryRatio >= 4.5,
            )
            assertTrue(
                "secondary contrast too low for ($bgHex, isDark=$isDark): $secondaryRatio",
                secondaryRatio >= 4.5,
            )
        }

        // Fallback hex verification matches default canvas/surface
        val lightFallback = resolveReaderGlassStyle("not-a-color", isDark = false)
        assertEquals(resolveReaderGlassStyle("#F6F5F1", isDark = false), lightFallback)
        val darkFallback = resolveReaderGlassStyle("not-a-color", isDark = true)
        assertEquals(resolveReaderGlassStyle("#1B1C20", isDark = true), darkFallback)

        // Short #RGB expands identically to #RRGGBB
        assertEquals(
            resolveReaderGlassStyle("#AABBCC", isDark = false),
            resolveReaderGlassStyle("#ABC", isDark = false),
        )
        // #AARRGGBB ignores leading alpha and uses RGB channels
        assertEquals(
            resolveReaderGlassStyle("#F5ECD7", isDark = false),
            resolveReaderGlassStyle("#80F5ECD7", isDark = false),
        )
        // Signed strings must be rejected as invalid hex and fall back
        assertEquals(
            resolveReaderGlassStyle("#F6F5F1", isDark = false),
            resolveReaderGlassStyle("-12345", isDark = false),
        )
        assertEquals(
            resolveReaderGlassStyle("#1B1C20", isDark = true),
            resolveReaderGlassStyle("+12345", isDark = true),
        )
    }

    @Test
    fun motionConstantsAndReduceMotionFallbacksMatchContract() {
        assertEquals(0.97f, OmniMotion.PRESS_SCALE, 0.0001f)
        assertEquals(0.72f, OmniMotion.PRESS_SPRING_DAMPING, 0.0001f)
        assertEquals(520f, OmniMotion.PRESS_SPRING_STIFFNESS, 0.0001f)
        assertEquals(0.78f, OmniMotion.PILL_SLIDE_DAMPING, 0.0001f)
        assertEquals(460f, OmniMotion.PILL_SLIDE_STIFFNESS, 0.0001f)
        assertEquals(240, OmniMotion.SHEET_ENTER_MS)
        assertEquals(180, OmniMotion.SHEET_EXIT_MS)
        assertEquals(180, OmniMotion.NUMBER_ROLL_MS)

        assertEquals(240, OmniMotion.resolveMotionDurationMs(240, reduceMotion = false))
        assertEquals(0, OmniMotion.resolveMotionDurationMs(240, reduceMotion = true))
        assertEquals(0, OmniMotion.resolveMotionDurationMs(-50, reduceMotion = false))

        assertEquals(1.0f, OmniMotion.resolvePressScale(pressed = false, reduceMotion = false), 0.0001f)
        assertEquals(0.97f, OmniMotion.resolvePressScale(pressed = true, reduceMotion = false), 0.0001f)
        assertEquals(1.0f, OmniMotion.resolvePressScale(pressed = true, reduceMotion = true), 0.0001f)

        assertEquals(false, OmniMotion.resolveEffectiveReduceMotion(userPreference = false, systemAnimationsDisabled = false))
        assertEquals(true, OmniMotion.resolveEffectiveReduceMotion(userPreference = true, systemAnimationsDisabled = false))
        assertEquals(true, OmniMotion.resolveEffectiveReduceMotion(userPreference = false, systemAnimationsDisabled = true))
        assertEquals(true, OmniMotion.resolveEffectiveReduceMotion(userPreference = true, systemAnimationsDisabled = true))

        assertEquals(OmniShapeTokens.RADIUS_COVER_DP, WeReadDesignTokens.RADIUS_COVER_DP)
        assertEquals(OmniShapeTokens.RADIUS_CONTROL_DP, WeReadDesignTokens.RADIUS_CONTROL_DP)
        assertEquals(OmniShapeTokens.RADIUS_CARD_DP, WeReadDesignTokens.RADIUS_CARD_DP)
        assertEquals(OmniShapeTokens.RADIUS_SHEET_DP, WeReadDesignTokens.RADIUS_SHEET_DP)
        assertEquals(OmniShapeTokens.RADIUS_PILL_DP, WeReadDesignTokens.RADIUS_PILL_DP)
        assertEquals(OmniShapeTokens.BORDER_WIDTH_DP, WeReadDesignTokens.HAIRLINE_BORDER_WIDTH_DP, 0.0001f)
        assertEquals(720, OMNI_READABLE_MAX_WIDTH_DP)
    }
}
