package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class CustomThemeAndHeatmapModelsTest {

    private fun loadSharedVectorRoot(): JsonObject {
        val candidates = listOf(
            File("../shared/test-vectors/custom_themes_and_heatmap.vectors.json"),
            File("../../shared/test-vectors/custom_themes_and_heatmap.vectors.json"),
            File("shared/test-vectors/custom_themes_and_heatmap.vectors.json"),
        )
        val file = candidates.firstOrNull { it.isFile }
            ?: error("Could not locate shared/test-vectors/custom_themes_and_heatmap.vectors.json")
        return OmniJson.instance.parseToJsonElement(file.readText(Charsets.UTF_8)).jsonObject
    }

    @Test
    fun matchesSharedContrastRatioVectors() {
        val root = loadSharedVectorRoot()
        val cases = root["contrastCases"]!!.jsonArray
        assertTrue(cases.isNotEmpty())
        for (item in cases) {
            val obj = item.jsonObject
            val id = obj["id"]!!.jsonPrimitive.content
            val fg = obj["fg"]!!.jsonPrimitive.content
            val bg = obj["bg"]!!.jsonPrimitive.content
            val minExpected = obj["expectedMin"]!!.jsonPrimitive.double
            val maxExpected = obj["expectedMax"]!!.jsonPrimitive.double
            val actual = computeContrastRatio(fg, bg)
            assertTrue("$id contrast $actual not in [$minExpected, $maxExpected]", actual in minExpected..maxExpected)
        }
    }

    @Test
    fun matchesSharedTtsSkipRuleVectors() {
        val root = loadSharedVectorRoot()
        val cases = root["ttsSkipCases"]!!.jsonArray
        assertTrue(cases.isNotEmpty())
        for (item in cases) {
            val obj = item.jsonObject
            val id = obj["id"]!!.jsonPrimitive.content
            val text = obj["text"]!!.jsonPrimitive.content
            val expected = obj["expectedText"]!!.jsonPrimitive.content
            val cfgObj = obj["config"]!!.jsonObject
            val customPatterns = cfgObj["customSkipPatterns"]!!.jsonArray.map { it.jsonPrimitive.content }
            val cfg = TtsSkipRuleConfig(
                skipBracketedNotes = cfgObj["skipBracketedNotes"]!!.jsonPrimitive.boolean,
                skipUrlsAndEmails = cfgObj["skipUrlsAndEmails"]!!.jsonPrimitive.boolean,
                skipSymbolOnlyLines = cfgObj["skipSymbolOnlyLines"]!!.jsonPrimitive.boolean,
                customSkipPatterns = customPatterns,
            )
            val actual = applyTtsSkipRules(text, cfg)
            assertEquals("Mismatch for $id", expected, actual)
        }
    }

    @Test
    fun matchesSharedHeatmapVectors() {
        val root = loadSharedVectorRoot()
        val cases = root["heatmapCases"]!!.jsonArray
        assertTrue(cases.isNotEmpty())
        for (item in cases) {
            val obj = item.jsonObject
            val id = obj["id"]!!.jsonPrimitive.content
            val endDateKey = obj["endDateKey"]!!.jsonPrimitive.content
            val daysCount = obj["daysCount"]!!.jsonPrimitive.int
            val sessions = obj["sessions"]!!.jsonArray.mapIndexed { idx, el ->
                val s = el.jsonObject
                ReadingSessionRecord(
                    sessionId = s["sessionId"]!!.jsonPrimitive.content,
                    bookId = s["bookId"]!!.jsonPrimitive.content,
                    bookFingerprint = s["bookId"]!!.jsonPrimitive.content,
                    bookTitle = "Book ${s["bookId"]!!.jsonPrimitive.content}",
                    dateKey = s["dateKey"]!!.jsonPrimitive.content,
                    durationSec = s["durationSec"]!!.jsonPrimitive.int,
                    startedAt = 1000L + idx,
                    endedAt = 2000L + idx,
                    deviceId = "test-dev",
                )
            }
            val summary = buildReadingHeatmap(sessions, endDateKey, daysCount)
            assertEquals("$id activeDays", obj["expectedActiveDays"]!!.jsonPrimitive.int, summary.totalActiveDays)
            assertEquals("$id longestStreak", obj["expectedLongestStreak"]!!.jsonPrimitive.int, summary.longestStreakDays)
            assertEquals("$id currentStreak", obj["expectedCurrentStreak"]!!.jsonPrimitive.int, summary.currentStreakDays)
            assertEquals("$id totalDurationSec", obj["expectedTotalDurationSec"]!!.jsonPrimitive.int, summary.totalDurationSec)
            val expectedLevels = obj["expectedLevels"]!!.jsonArray.map { it.jsonPrimitive.int }
            val expectedBooks = obj["expectedBookCounts"]!!.jsonArray.map { it.jsonPrimitive.int }
            assertEquals("$id levels", expectedLevels, summary.cells.map { it.level })
            assertEquals("$id bookCounts", expectedBooks, summary.cells.map { it.bookCount })
        }
    }

    @Test
    fun readerSettingsPreservesValidCustomThemeWireAndFallsBackInvalid() {
        val valid = ReaderSettings(theme = "custom:warm_linen_01").clamped()
        assertEquals("custom:warm_linen_01", valid.theme)

        val invalid = ReaderSettings(theme = "custom:bad/path!").clamped()
        assertEquals("sepia", invalid.theme)

        assertTrue(isValidThemeWire("custom:night_ink-02"))
        assertFalse(isValidThemeWire("custom:"))
        assertEquals("night_ink-02", extractCustomThemeId("custom:night_ink-02"))
        assertNull(extractCustomThemeId("sepia"))
    }

    @Test
    fun customThemeResolveAndBackupRoundTripAndLegacyCompat() = runBlocking {
        val storeA = InMemoryPersistenceStore()
        val theme = CustomThemeRecord(
            themeId = "warm_01",
            name = "暖亚麻",
            backgroundHex = "#F7F1E3",
            textHex = "#2A241B",
            secondaryTextHex = "#7A6F60",
            accentHex = "#1B88EE",
            isDark = false,
            createdAt = 100L,
            updatedAt = 200L,
            deleted = false,
        )
        storeA.customThemes.upsert(theme)
        storeA.settings.saveSettings(ReaderSettings(theme = "custom:warm_01", updatedAt = 300L))

        val active = storeA.customThemes.listActive()
        assertNotNull(resolveActiveCustomTheme("custom:warm_01", active))
        assertNull(resolveActiveCustomTheme("custom:missing_id", active))

        assertTrue(validateBackupEntryPath("custom_themes.json"))
        val bundle = BackupArchiveCodec.buildBackupBundle(storeA, platform = "ANDROID")
        val entries = BackupArchiveCodec.encodeBackupEntries(bundle)
        assertTrue(entries.containsKey("custom_themes.json"))

        // Restore into a fresh store
        val storeB = InMemoryPersistenceStore()
        val decoded = BackupArchiveCodec.decodeAndValidateBackupEntries(entries)
        BackupArchiveCodec.restoreBackupIntoStore(storeB, decoded)
        val restoredThemes = storeB.customThemes.listActive()
        assertEquals(1, restoredThemes.size)
        assertEquals("暖亚麻", restoredThemes[0].name)
        assertEquals("custom:warm_01", storeB.settings.loadSettings().theme)

        // Legacy backup without custom_themes.json still decodes cleanly
        val legacyEntries = entries.filterKeys { it != "custom_themes.json" }
        val legacyDecoded = BackupArchiveCodec.decodeAndValidateBackupEntries(legacyEntries)
        assertTrue(legacyDecoded.bundle.customThemes.isEmpty())
    }

    @Test
    fun monthlyHeatmapLeapYearAndDayBookBreakdown() {
        val sessions = listOf(
            ReadingSessionRecord("s1", "b1", "fp1", "龙族", "2024-02-29", 1200, 1L, 2L, "d1"),
            ReadingSessionRecord("s2", "b2", "fp2", "三体", "2024-02-29", 600, 3L, 4L, "d1"),
            ReadingSessionRecord("s3", "b1", "fp1", "龙族", "2024-02-29", 300, 5L, 6L, "d1"),
        )
        val leapSummary = buildMonthlyReadingHeatmap(sessions, year = 2024, month1To12 = 2)
        assertEquals(29, leapSummary.cells.size)
        assertEquals("2024-02-29", leapSummary.cells.last().dateKey)
        assertEquals(2100, leapSummary.cells.last().durationSec)
        assertEquals(3, leapSummary.cells.last().level)

        val nonLeapSummary = buildMonthlyReadingHeatmap(emptyList(), year = 2025, month1To12 = 2)
        assertEquals(28, nonLeapSummary.cells.size)

        val dayBooks = listBooksForDate(sessions, "2024-02-29")
        assertEquals(2, dayBooks.size)
        assertEquals("b1", dayBooks[0].bookId)
        assertEquals(1500, dayBooks[0].durationSec)
        assertEquals("b2", dayBooks[1].bookId)
        assertEquals(600, dayBooks[1].durationSec)
    }
}
