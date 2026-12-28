package com.omnireader.core.model

import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FeatureModulesContractTest {

    @Test
    fun readerSettingsFeatureModulesDefaultsAllTrue() {
        val defaults = ReaderSettings().clamped()
        val fm = defaults.featureModules
        assertTrue(fm.ttsEnabled)
        assertTrue(fm.syncAndBackupEnabled)
        assertTrue(fm.transferAndOpdsEnabled)
        assertTrue(fm.statsAndCustomStylingEnabled)
    }

    @Test
    fun readerSettingsFeatureModulesJsonRoundTripWithPartialFalseFlags() {
        val original = ReaderSettings(
            theme = "dark",
            featureModules = FeatureModuleConfig(
                ttsEnabled = true,
                syncAndBackupEnabled = false,
                transferAndOpdsEnabled = false,
                statsAndCustomStylingEnabled = true,
            ),
            updatedAt = 1730000123456L,
        ).clamped()

        val encoded = OmniJson.instance.encodeToString(original)
        val decoded = OmniJson.instance.decodeFromString<ReaderSettings>(encoded).clamped()

        assertEquals(original, decoded)
        assertTrue(decoded.featureModules.ttsEnabled)
        assertFalse(decoded.featureModules.syncAndBackupEnabled)
        assertFalse(decoded.featureModules.transferAndOpdsEnabled)
        assertTrue(decoded.featureModules.statsAndCustomStylingEnabled)
    }

    @Test
    fun legacyJsonMissingFeatureModulesDecodesWithDefaultsTrue() {
        val legacyJson = """
            {
              "schemaVersion": 1,
              "theme": "sepia",
              "fontSizeSp": 19.0,
              "lineHeightMultiplier": 1.65,
              "pageTurnMode": "simulation",
              "updatedAt": 1700000000000
            }
        """.trimIndent()

        val decoded = OmniJson.instance.decodeFromString<ReaderSettings>(legacyJson).clamped()
        val fm = decoded.featureModules

        assertEquals("sepia", decoded.theme)
        assertEquals("simulation", decoded.pageTurnMode)
        assertTrue(fm.ttsEnabled)
        assertTrue(fm.syncAndBackupEnabled)
        assertTrue(fm.transferAndOpdsEnabled)
        assertTrue(fm.statsAndCustomStylingEnabled)
    }

    @Test
    fun mergeReaderSettingsPreservesFeatureModulesWhenRemoteIsNewer() {
        val local = ReaderSettings(
            dualColumnMode = "double",
            featureModules = FeatureModuleConfig(
                ttsEnabled = true,
                syncAndBackupEnabled = true,
                transferAndOpdsEnabled = true,
                statsAndCustomStylingEnabled = true,
            ),
            updatedAt = 1000L,
        )
        val remote = ReaderSettings(
            dualColumnMode = "single",
            featureModules = FeatureModuleConfig(
                ttsEnabled = false,
                syncAndBackupEnabled = true,
                transferAndOpdsEnabled = false,
                statsAndCustomStylingEnabled = true,
            ),
            updatedAt = 2000L,
        )

        val merged = mergeReaderSettings(local, remote)
        assertEquals("double", merged.dualColumnMode)
        assertFalse(merged.featureModules.ttsEnabled)
        assertTrue(merged.featureModules.syncAndBackupEnabled)
        assertFalse(merged.featureModules.transferAndOpdsEnabled)
        assertTrue(merged.featureModules.statsAndCustomStylingEnabled)
    }

    @Test
    fun mergeReaderSettingsPreservesLocalFeatureModulesWhenLocalIsNewer() {
        val local = ReaderSettings(
            featureModules = FeatureModuleConfig(
                ttsEnabled = true,
                syncAndBackupEnabled = false,
                transferAndOpdsEnabled = true,
                statsAndCustomStylingEnabled = false,
            ),
            updatedAt = 5000L,
        )
        val remote = ReaderSettings(
            featureModules = FeatureModuleConfig(
                ttsEnabled = false,
                syncAndBackupEnabled = true,
                transferAndOpdsEnabled = false,
                statsAndCustomStylingEnabled = true,
            ),
            updatedAt = 3000L,
        )

        val merged = mergeReaderSettings(local, remote)
        assertTrue(merged.featureModules.ttsEnabled)
        assertFalse(merged.featureModules.syncAndBackupEnabled)
        assertTrue(merged.featureModules.transferAndOpdsEnabled)
        assertFalse(merged.featureModules.statsAndCustomStylingEnabled)
    }
}
