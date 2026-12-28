package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ReadingStatsAndMergeTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun locateVectorFile(name: String): File {
        val candidates = listOf(
            File("../../shared/test-vectors/$name"),
            File("../shared/test-vectors/$name"),
            File("shared/test-vectors/$name"),
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("Could not locate shared/test-vectors/$name")
    }

    @Test
    fun syncMergeVectors_bookmarksHighlightsSettingsAndSessions() {
        val root = json.parseToJsonElement(locateVectorFile("sync_merge.vectors.json").readText()).jsonObject

        val bmObj = root.getValue("bookmarkMergeCase").jsonObject
        val bmLocal = json.decodeFromString<List<BookBookmarkRecord>>(bmObj.getValue("local").toString())
        val bmRemote = json.decodeFromString<List<BookBookmarkRecord>>(bmObj.getValue("remote").toString())
        val mergedBm = mergeBookmarks(bmLocal, bmRemote)
        val expectedBmIds = bmObj.getValue("expectedIds").jsonArray.map { it.jsonPrimitive.content }
        assertEquals(expectedBmIds, mergedBm.map { it.id })
        assertEquals(bmObj.getValue("expectedBm1Excerpt").jsonPrimitive.content, mergedBm.first { it.id == "bm-1" }.excerpt)
        assertTrue(mergedBm.first { it.id == "bm-2" }.deleted)
        assertEquals(mergedBm, mergeBookmarks(mergedBm, bmRemote))

        val hlObj = root.getValue("highlightMergeCase").jsonObject
        val hlLocal = json.decodeFromString<List<HighlightNoteRecord>>(hlObj.getValue("local").toString())
        val hlRemote = json.decodeFromString<List<HighlightNoteRecord>>(hlObj.getValue("remote").toString())
        val mergedHl = mergeHighlightNotes(hlLocal, hlRemote)
        val expectedHlIds = hlObj.getValue("expectedIds").jsonArray.map { it.jsonPrimitive.content }
        assertEquals(expectedHlIds, mergedHl.map { it.id })
        assertEquals(hlObj.getValue("expectedHl1Note").jsonPrimitive.content, mergedHl.first { it.id == "hl-1" }.noteText)
        assertEquals(hlObj.getValue("expectedHl1Color").jsonPrimitive.content, mergedHl.first { it.id == "hl-1" }.color)
        assertTrue(mergedHl.first { it.id == "hl-2" }.deleted)
        assertEquals(mergedHl, mergeHighlightNotes(mergedHl, hlRemote))

        val settingsCases = root.getValue("settingsMergeCases").jsonArray
        for (elem in settingsCases) {
            val c = elem.jsonObject
            val local = json.decodeFromString<ReaderSettings>(c.getValue("local").toString())
            val remote = json.decodeFromString<ReaderSettings>(c.getValue("remote").toString())
            val exp = c.getValue("expected").jsonObject
            val merged = mergeReaderSettings(local, remote)
            assertEquals(exp.getValue("theme").jsonPrimitive.content, merged.theme)
            assertEquals(exp.getValue("pageTurnMode").jsonPrimitive.content, merged.pageTurnMode)
            assertEquals(exp.getValue("dualColumnMode").jsonPrimitive.content, merged.dualColumnMode)
            assertEquals(exp.getValue("updatedAt").jsonPrimitive.content.toLong(), merged.updatedAt)
        }

        val smObj = root.getValue("sessionMergeCase").jsonObject
        val sLocal = json.decodeFromString<List<ReadingSessionRecord>>(smObj.getValue("local").toString())
        val sRemote = json.decodeFromString<List<ReadingSessionRecord>>(smObj.getValue("remote").toString())
        val mergedSessions = mergeReadingSessions(sLocal, sRemote)
        val expectedSessionIds = smObj.getValue("expectedSessionIds").jsonArray.map { it.jsonPrimitive.content }
        assertEquals(expectedSessionIds, mergedSessions.map { it.sessionId })
        assertEquals(smObj.getValue("expectedS1DurationSec").jsonPrimitive.int, mergedSessions.first { it.sessionId == "s-1" }.durationSec)
        assertEquals(smObj.getValue("expectedTotalDurationSec").jsonPrimitive.int, mergedSessions.sumOf { it.durationSec })
        assertEquals(mergedSessions, mergeReadingSessions(mergedSessions, sRemote))
    }

    @Test
    fun readingStatsVectors_aggregationStreakAndRankings() {
        val root = json.parseToJsonElement(locateVectorFile("reading_stats.vectors.json").readText()).jsonObject
        val cases = root.getValue("aggregationCases").jsonArray
        for (elem in cases) {
            val c = elem.jsonObject
            val today = c.getValue("todayDateKey").jsonPrimitive.content
            val sessions = json.decodeFromString<List<ReadingSessionRecord>>(c.getValue("sessions").toString())
            val exp = c.getValue("expected").jsonObject
            val snap = computeReadingStatsSnapshot(sessions, today)
            assertEquals(exp.getValue("todayDurationSec").jsonPrimitive.int, snap.todayDurationSec)
            assertEquals(exp.getValue("weekDurationSec").jsonPrimitive.int, snap.weekDurationSec)
            assertEquals(exp.getValue("totalDurationSec").jsonPrimitive.int, snap.totalDurationSec)
            assertEquals(exp.getValue("streakDays").jsonPrimitive.int, snap.streakDays)
            assertEquals(
                exp.getValue("last7DayTotals").jsonArray.map { it.jsonPrimitive.int },
                snap.last7Days.map { it.durationSec },
            )
            assertEquals(exp.getValue("topBookFingerprint").jsonPrimitive.content, snap.bookRankings.first().bookFingerprint)
            assertEquals(exp.getValue("topBookDurationSec").jsonPrimitive.int, snap.bookRankings.first().totalDurationSec)
        }
    }

    @Test
    fun readingTimerTracker_idleBackgroundDiscardFlushAndRollover() = runBlocking {
        var fakeNow = 1_000_000L
        var fakeDate = "2026-11-27"
        val flushed = mutableListOf<ReadingSessionRecord>()
        val tracker = ReadingTimerTracker(
            clockMs = { fakeNow },
            dateKeyProvider = { fakeDate },
            idleTimeoutMs = 180_000L,
            flushIntervalMs = 60_000L,
            minRecordSec = 5,
            onFlush = { flushed.add(it) },
        )

        // Micro-session < 5s discarded
        tracker.startSession("book-1", "fp-1", "龙族", "android-test")
        fakeNow += 4_000L
        assertNull(tracker.stopAndFlush())
        assertTrue(flushed.isEmpty())

        // Active reading for 70s triggers 60s periodic flush, then idle after 180s caps counting
        tracker.startSession("book-1", "fp-1", "龙族", "android-test")
        fakeNow += 30_000L
        tracker.onUserInteraction()
        fakeNow += 40_000L // total 70s active, > 60s flush interval
        val firstFlush = tracker.flushIfNeeded()
        assertNotNull(firstFlush)
        assertEquals(70, firstFlush!!.durationSec)
        val stableSessionId = firstFlush.sessionId

        // Advance 300s without interaction: 180s idle window from last interaction (t=30s) caps total at 210s
        fakeNow += 300_000L
        val afterIdleFlush = tracker.flushIfNeeded()
        assertNotNull(afterIdleFlush)
        assertEquals(stableSessionId, afterIdleFlush!!.sessionId)
        assertEquals(210, afterIdleFlush.durationSec)

        // Background pauses immediately after settling active delta
        tracker.onUserInteraction()
        fakeNow += 10_000L
        tracker.onBackground()
        val bgFlush = flushed.last()
        assertEquals(220, bgFlush.durationSec)

        // Time in background is ignored
        fakeNow += 500_000L
        tracker.onForeground()
        fakeNow += 20_000L
        val finalRec = tracker.stopAndFlush()
        assertNotNull(finalRec)
        assertEquals(240, finalRec!!.durationSec)

        // Store upserts same sessionId without double-counting
        val store = InMemoryPersistenceStore()
        val coordinator = AppStatePersistenceCoordinator(store)
        coordinator.recordReadingSession(firstFlush)
        coordinator.recordReadingSession(finalRec)
        val allSessions = coordinator.listAllReadingSessions()
        assertEquals(1, allSessions.size)
        assertEquals(240, coordinator.getBookTotalReadingSec("book-1", "fp-1"))

        // Midnight rollover starts new sessionId
        tracker.startSession("book-2", "fp-2", "三体", "android-test")
        fakeNow += 20_000L
        fakeDate = "2026-11-28"
        val rolled = tracker.flushIfNeeded()
        assertNotNull(rolled)
        assertEquals("2026-11-27", rolled!!.dateKey)
        fakeNow += 15_000L
        val nextDay = tracker.stopAndFlush()
        assertNotNull(nextDay)
        assertEquals("2026-11-28", nextDay!!.dateKey)
        assertEquals(15, nextDay.durationSec)
    }
}
