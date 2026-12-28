package com.omnireader.core.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ScreenLayoutPolicyTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Serializable
    private data class NavModeCase(
        val id: String,
        val widthVp: Double,
        val heightVp: Double,
        val currentMode: ScreenNavigationMode? = null,
        val expectedMode: ScreenNavigationMode,
    )

    @Serializable
    private data class DualColumnCase(
        val id: String,
        val widthVp: Double,
        val heightVp: Double,
        val dualColumnMode: String,
        val expectedSupportsDualColumn: Boolean,
        val expectedColumnCount: Int,
    )

    @Serializable
    private data class ScreenLayoutVectorFile(
        val navigationModeCases: List<NavModeCase>,
        val dualColumnCases: List<DualColumnCase>,
    )

    private fun resolveVectorsFile(): File {
        val candidates = listOf(
            File("../../shared/test-vectors/screen_layout.vectors.json"),
            File("../shared/test-vectors/screen_layout.vectors.json"),
            File("shared/test-vectors/screen_layout.vectors.json"),
        )
        return candidates.firstOrNull { it.isFile }
            ?: error("Unable to locate screen_layout.vectors.json from cwd=${File("").absolutePath}")
    }

    @Test
    fun screenLayoutVectors_navigationHysteresisAndDualColumnMatchAllCases() {
        val vectors = json.decodeFromString(
            ScreenLayoutVectorFile.serializer(),
            resolveVectorsFile().readText(Charsets.UTF_8),
        )
        for (c in vectors.navigationModeCases) {
            val actual = ScreenLayoutPolicy.resolveNavigationMode(c.widthVp, c.heightVp, c.currentMode)
            assertEquals("${c.id}: navigation mode mismatch", c.expectedMode, actual)
        }
        for (d in vectors.dualColumnCases) {
            val supports = ScreenLayoutPolicy.supportsDualColumn(d.widthVp, d.heightVp)
            val cols = ScreenLayoutPolicy.resolveEffectiveColumnCount(d.widthVp, d.heightVp, d.dualColumnMode)
            assertEquals("${d.id}: supportsDualColumn mismatch", d.expectedSupportsDualColumn, supports)
            assertEquals("${d.id}: effectiveColumnCount mismatch", d.expectedColumnCount, cols)
        }
    }

    @Test
    fun readerLayoutSpec_rotationRoundTripPreservesDoublePreferenceAndUpdatesSignature() {
        val port1 = ScreenLayoutPolicy.resolveReaderLayoutSpec(
            viewportWidthDp = 411.0,
            viewportHeightDp = 905.0,
            dualColumnMode = "double",
            pageTurnMode = "simulation",
            fontSizeSp = 18.0,
            lineHeightMultiplier = 1.7,
            horizontalMarginDp = 24.0,
            paragraphSpacingEm = 0.5,
            firstLineIndent = true,
            fontFamily = "system",
            themeSignature = "sepia",
        )
        assertTrue(port1.canUseDualColumn)
        assertEquals(2, port1.effectiveColumnCount)

        val portAuto = ScreenLayoutPolicy.resolveReaderLayoutSpec(
            viewportWidthDp = 411.0,
            viewportHeightDp = 905.0,
            dualColumnMode = "auto",
            pageTurnMode = "simulation",
            fontSizeSp = 18.0,
            lineHeightMultiplier = 1.7,
            horizontalMarginDp = 24.0,
            paragraphSpacingEm = 0.5,
            firstLineIndent = true,
            fontFamily = "system",
            themeSignature = "sepia",
        )
        assertTrue(portAuto.canUseDualColumn)
        assertEquals(1, portAuto.effectiveColumnCount)

        val land90 = ScreenLayoutPolicy.resolveReaderLayoutSpec(
            viewportWidthDp = 905.0,
            viewportHeightDp = 411.0,
            dualColumnMode = "double",
            pageTurnMode = "simulation",
            fontSizeSp = 18.0,
            lineHeightMultiplier = 1.7,
            horizontalMarginDp = 24.0,
            paragraphSpacingEm = 0.5,
            firstLineIndent = true,
            fontFamily = "system",
            themeSignature = "sepia",
        )
        assertTrue(land90.canUseDualColumn)
        assertEquals(2, land90.effectiveColumnCount)
        assertNotEquals(port1.layoutSignature, land90.layoutSignature)

        // Orientation-flip guard: stale portrait measured pixels with landscape config resolves landscape immediately
        val flippedDims = ScreenLayoutPolicy.resolveAuthoritativeViewportDp(
            measuredWidthPx = 1440,
            measuredHeightPx = 3168,
            density = 3.5f,
            configWidthDp = 905.0,
            configHeightDp = 411.0,
        )
        assertEquals(905.0, flippedDims.first, 0.01)
        assertEquals(411.0, flippedDims.second, 0.01)

        // Rotating back portrait -> landscape preserves 2-column layout and identical signature
        val land270 = ScreenLayoutPolicy.resolveReaderLayoutSpec(
            viewportWidthDp = flippedDims.first,
            viewportHeightDp = flippedDims.second,
            dualColumnMode = "double",
            pageTurnMode = "simulation",
            fontSizeSp = 18.0,
            lineHeightMultiplier = 1.7,
            horizontalMarginDp = 24.0,
            paragraphSpacingEm = 0.5,
            firstLineIndent = true,
            fontFamily = "system",
            themeSignature = "sepia",
        )
        assertEquals(2, land270.effectiveColumnCount)
        assertEquals(land90.layoutSignature, land270.layoutSignature)
    }
}
