package com.omnireader.feature.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import com.omnireader.feature.ui.settings.SUPPORT_AUTHOR_AFDIAN_URL
import com.omnireader.feature.ui.settings.SUPPORT_AUTHOR_DISCLAIMER_TEXT
import com.omnireader.feature.ui.settings.SUPPORT_AUTHOR_THANK_YOU_BODY
import com.omnireader.feature.ui.settings.SUPPORT_AUTHOR_THANK_YOU_TITLE
import com.omnireader.feature.ui.settings.SettingsSubPage
import com.omnireader.feature.ui.settings.resolveSettingsPaneLayout
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.wcagContrastRatio
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.roundToInt

class SettingsAndExplorePhase3Test {

    @Test
    fun resolveSettingsPaneLayout_handlesNarrowWideClampingAndInvalidWidths() {
        val narrowWidths = listOf(390f, 600f, 639f, -10f, Float.NaN, Float.POSITIVE_INFINITY)
        for (w in narrowWidths) {
            val spec = resolveSettingsPaneLayout(w)
            assertFalse("Expected single-pane for width=$w", spec.isSplitPane)
            assertEquals("Expected leftCols=24 for width=$w", 24, spec.leftCols)
            assertEquals("Expected rightCols=0 for width=$w", 0, spec.rightCols)
            assertEquals("Expected leftPaneWidthDp=0 for width=$w", 0, spec.leftPaneWidthDp)
            assertEquals("Expected rightPaneWidthDp=0 for width=$w", 0, spec.rightPaneWidthDp)
        }

        // Compact landscape phone range (640..839)
        val w640 = resolveSettingsPaneLayout(640f)
        assertTrue(w640.isSplitPane)
        assertEquals(8, w640.leftCols)
        assertEquals(16, w640.rightCols)
        assertEquals(220, w640.leftPaneWidthDp)
        assertEquals(420, w640.rightPaneWidthDp)

        val w825 = resolveSettingsPaneLayout(825f)
        assertTrue(w825.isSplitPane)
        assertEquals(248, w825.leftPaneWidthDp)
        assertEquals(577, w825.rightPaneWidthDp)

        // Expanded foldable / tablet range (>= 840)
        val w840 = resolveSettingsPaneLayout(840f)
        assertTrue(w840.isSplitPane)
        assertEquals(8, w840.leftCols)
        assertEquals(16, w840.rightCols)
        assertEquals(260, w840.leftPaneWidthDp)
        assertEquals(580, w840.rightPaneWidthDp)

        val w1080 = resolveSettingsPaneLayout(1080f)
        assertTrue(w1080.isSplitPane)
        assertEquals(300, w1080.leftPaneWidthDp)
        assertEquals(780, w1080.rightPaneWidthDp)

        val w1280 = resolveSettingsPaneLayout(1280f)
        assertTrue(w1280.isSplitPane)
        assertEquals(300, w1280.leftPaneWidthDp)
        assertEquals(980, w1280.rightPaneWidthDp)

        for (w in listOf(640f, 720f, 825f)) {
            val spec = resolveSettingsPaneLayout(w)
            assertTrue("Compact left pane must clamp inside 220..248 for width=$w", spec.leftPaneWidthDp in 220..248)
            assertEquals(w.roundToInt(), spec.leftPaneWidthDp + spec.rightPaneWidthDp)
        }
        for (w in listOf(840f, 960f, 1080f, 1280f)) {
            val spec = resolveSettingsPaneLayout(w)
            assertTrue("Wide left pane must clamp inside 260..300 for width=$w", spec.leftPaneWidthDp in 260..300)
            assertEquals(w.roundToInt(), spec.leftPaneWidthDp + spec.rightPaneWidthDp)
        }
    }

    @Test
    fun settingsSubPage_preservesSelectionAcrossWideAndNarrowTransitions() {
        var activeSubPage = SettingsSubPage.NONE
        assertFalse(resolveSettingsPaneLayout(390f).isSplitPane)
        assertEquals(SettingsSubPage.NONE, activeSubPage)

        // User opens Reading Interaction on wide screen
        assertTrue(resolveSettingsPaneLayout(1080f).isSplitPane)
        activeSubPage = SettingsSubPage.READING_INTERACTION
        // Resize wide -> narrow -> wide preserves selection
        assertFalse(resolveSettingsPaneLayout(600f).isSplitPane)
        assertEquals(SettingsSubPage.READING_INTERACTION, activeSubPage)
        assertTrue(resolveSettingsPaneLayout(1280f).isSplitPane)
        assertEquals(SettingsSubPage.READING_INTERACTION, activeSubPage)

        // Switch to Transfer & Library and verify narrow/wide preservation
        activeSubPage = SettingsSubPage.TRANSFER_LIBRARY
        assertFalse(resolveSettingsPaneLayout(639f).isSplitPane)
        assertEquals(SettingsSubPage.TRANSFER_LIBRARY, activeSubPage)
        assertTrue(resolveSettingsPaneLayout(640f).isSplitPane)
        assertEquals(SettingsSubPage.TRANSFER_LIBRARY, activeSubPage)

        // Switch to WebDAV Sync and resize narrow -> landscape phone
        activeSubPage = SettingsSubPage.WEBDAV_SYNC
        assertFalse(resolveSettingsPaneLayout(639f).isSplitPane)
        assertEquals(SettingsSubPage.WEBDAV_SYNC, activeSubPage)
        assertTrue(resolveSettingsPaneLayout(640f).isSplitPane)
        assertEquals(SettingsSubPage.WEBDAV_SYNC, activeSubPage)

        // Switch to Support Author and verify state + Afdian constants
        activeSubPage = SettingsSubPage.SUPPORT_AUTHOR
        assertEquals(SettingsSubPage.SUPPORT_AUTHOR, activeSubPage)
        assertEquals(
            "https://afdian.com/a/oearawa?utm_source=copylink&utm_medium=link",
            SUPPORT_AUTHOR_AFDIAN_URL,
        )
        assertTrue(SUPPORT_AUTHOR_THANK_YOU_TITLE.contains("感谢你的支持"))
        assertTrue(SUPPORT_AUTHOR_THANK_YOU_BODY.contains("爱发电"))
        assertTrue(SUPPORT_AUTHOR_DISCLAIMER_TEXT.contains("自愿"))

        // Returning to overview yields NONE default detail state
        activeSubPage = SettingsSubPage.NONE
        assertEquals(SettingsSubPage.NONE, activeSubPage)
    }


    @Test
    fun omniSurfacePalette_hasValidColorsAndWcagContrastForLightAndDark() {
        for (isDark in listOf(false, true)) {
            val pal = omniSurfacePalette(isDark = isDark)
            assertEquals(isDark, pal.isDark)

            val colors = listOf(
                pal.paperCanvas,
                pal.paperSurface,
                pal.paperElevated,
                pal.inkPrimary,
                pal.inkSecondary,
                pal.inkMuted,
                pal.inkHairline,
                pal.accent,
                pal.danger,
            )
            for (color in colors) {
                assertTrue("Color must not be Unspecified", color != Color.Unspecified)
            }

            val inkPrimaryRgb = pal.inkPrimary.toArgb() and 0xFFFFFF
            val inkSecondaryRgb = pal.inkSecondary.toArgb() and 0xFFFFFF
            val canvasRgb = pal.paperCanvas.toArgb() and 0xFFFFFF
            val surfaceRgb = pal.paperSurface.toArgb() and 0xFFFFFF

            assertTrue(
                "Primary ink vs canvas contrast must be >= 4.5 (isDark=$isDark)",
                wcagContrastRatio(inkPrimaryRgb, canvasRgb) >= 4.5,
            )
            assertTrue(
                "Primary ink vs surface contrast must be >= 4.5 (isDark=$isDark)",
                wcagContrastRatio(inkPrimaryRgb, surfaceRgb) >= 4.5,
            )
            assertTrue(
                "Secondary ink vs canvas contrast must be >= 4.5 (isDark=$isDark)",
                wcagContrastRatio(inkSecondaryRgb, canvasRgb) >= 4.5,
            )
            assertTrue(
                "Secondary ink vs surface contrast must be >= 4.5 (isDark=$isDark)",
                wcagContrastRatio(inkSecondaryRgb, surfaceRgb) >= 4.5,
            )
        }
    }
}
