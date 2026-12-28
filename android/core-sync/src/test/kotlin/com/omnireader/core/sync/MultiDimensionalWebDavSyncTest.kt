package com.omnireader.core.sync

import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingSessionRecord
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MultiDimensionalWebDavSyncTest {

    private class MockTransport(
        var failPathSubstring: String? = null,
    ) : WebDavTransport {
        val collections = mutableSetOf<String>()
        val files = mutableMapOf<String, ByteArray>()

        override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse {
            val url = request.url.trimEnd('/')
            val failSub = failPathSubstring
            if (failSub != null && url.contains(failSub)) {
                return WebDavHttpResponse(statusCode = 503)
            }
            return when (request.method.uppercase()) {
                "MKCOL" -> {
                    collections.add(url)
                    WebDavHttpResponse(statusCode = 201)
                }
                "PUT" -> {
                    files[url] = request.body ?: ByteArray(0)
                    WebDavHttpResponse(statusCode = 201)
                }
                "GET" -> {
                    val data = files[url]
                    if (data == null) WebDavHttpResponse(statusCode = 404)
                    else WebDavHttpResponse(statusCode = 200, body = data)
                }
                "PROPFIND" -> WebDavHttpResponse(statusCode = 207)
                else -> WebDavHttpResponse(statusCode = 400)
            }
        }
    }

    private fun testConfig() = WebDavConfig(
        baseUrl = "https://dav.example.test/dav",
        username = "alice",
        password = "secret",
        deviceId = "android-1",
        deviceName = "Pixel",
    )

    @Test
    fun syncBookAnnotations_404Init_bidirectionalMerge_andTombstonePropagation() = runBlocking {
        val transport = MockTransport()
        val client = StandardWebDavClient(testConfig(), transport)
        val coordinator = SyncCoordinator(client)

        val localBm = listOf(
            BookBookmarkRecord("bm-1", "local:fp1", "fp1", 1, "Ch1", 20, null, "ex1", 100L, 100L, false),
            BookBookmarkRecord("bm-2", "local:fp1", "fp1", 2, "Ch2", 40, null, "ex2", 200L, 200L, false),
        )
        val localHl = listOf(
            HighlightNoteRecord("hl-1", "local:fp1", "fp1", 1, "Ch1", 5, 15, null, "quote1", "local note", "blue", 100L, 300L, false),
        )

        // First sync on 404 initializes remote file
        val initRes = coordinator.syncBookAnnotations("local:fp1", "fp1", localBm, localHl, nowMs = 500L)
        assertEquals(null, initRes.error)
        assertTrue(initRes.pushedToRemote)
        assertTrue(transport.files.containsKey("https://dav.example.test/dav/omni-reader/v1/annotations/fp1.json"))

        // Second device updates bm-2 (tombstone) & adds hl-2, while local still has old bm-2
        val remoteCoordinator = SyncCoordinator(StandardWebDavClient(testConfig().copy(deviceId = "harmony-1"), transport))
        val remoteRes = remoteCoordinator.syncBookAnnotations(
            bookId = "local:fp1",
            bookFingerprint = "fp1",
            localBookmarks = listOf(
                BookBookmarkRecord("bm-2", "local:fp1", "fp1", 2, "Ch2", 40, null, "ex2", 200L, 450L, true),
            ),
            localHighlights = listOf(
                HighlightNoteRecord("hl-2", "local:fp1", "fp1", 3, "Ch3", 0, 10, null, "quote2", "harmony note", "green", 400L, 400L, false),
            ),
            nowMs = 600L,
        )
        assertEquals(null, remoteRes.error)
        assertTrue(remoteRes.pushedToRemote)
        assertTrue(remoteRes.mergedBookmarks.first { it.id == "bm-2" }.deleted)

        // First device pulls again -> converges without double push
        val converged = coordinator.syncBookAnnotations("local:fp1", "fp1", localBm, localHl, nowMs = 700L)
        assertFalse(converged.pushedToRemote)
        assertTrue(converged.mergedBookmarks.first { it.id == "bm-2" }.deleted)
        assertEquals(2, converged.mergedHighlights.size)
    }

    @Test
    fun syncReaderSettings_preservesLocalDualColumnMode_and_handlesLww() = runBlocking {
        val transport = MockTransport()
        val androidCoord = SyncCoordinator(StandardWebDavClient(testConfig(), transport))
        val harmonyCoord = SyncCoordinator(StandardWebDavClient(testConfig().copy(deviceId = "harmony-1"), transport))

        val androidLocal = ReaderSettings(
            theme = "light",
            fontSizeSp = 18.0,
            dualColumnMode = "single",
            updatedAt = 1000L,
        )
        val init = androidCoord.syncReaderSettings(androidLocal)
        assertTrue(init.pushedToRemote)
        assertFalse(init.updatedLocal)

        val harmonyNewer = ReaderSettings(
            theme = "sepia",
            fontSizeSp = 22.0,
            pageTurnMode = "simulation",
            dualColumnMode = "double",
            fontFamily = "serif",
            typographyMode = "purified",
            updatedAt = 2500L,
        )
        val harmonyPush = harmonyCoord.syncReaderSettings(harmonyNewer)
        assertTrue(harmonyPush.pushedToRemote)

        val androidPull = androidCoord.syncReaderSettings(androidLocal)
        assertEquals(null, androidPull.error)
        assertTrue(androidPull.updatedLocal)
        assertFalse(androidPull.pushedToRemote)
        assertEquals("sepia", androidPull.mergedSettings.theme)
        assertEquals(22.0, androidPull.mergedSettings.fontSizeSp, 0.01)
        assertEquals("single", androidPull.mergedSettings.dualColumnMode)
        assertEquals("serif", androidPull.mergedSettings.fontFamily)
    }

    @Test
    fun syncReadingSessions_deduplicatesBySessionId_and_isolatesPartialFailures() = runBlocking {
        val transport = MockTransport()
        val coordinator = SyncCoordinator(StandardWebDavClient(testConfig(), transport))

        val localSessions = listOf(
            ReadingSessionRecord("s-1", "local:fp1", "fp1", "龙族", "2026-11-27", 180, 1000L, 181000L, "android-1"),
        )
        val init = coordinator.syncReadingSessions(localSessions, nowMs = 2000L)
        assertEquals(null, init.error)
        assertTrue(init.pushedToRemote)
        assertEquals(0, init.addedDurationSec)

        // Remote adds s-2 and updates s-1 duration to 300s
        val harmonyCoord = SyncCoordinator(StandardWebDavClient(testConfig().copy(deviceId = "harmony-1"), transport))
        val harmonySessions = listOf(
            ReadingSessionRecord("s-1", "local:fp1", "fp1", "龙族", "2026-11-27", 300, 1000L, 301000L, "android-1"),
            ReadingSessionRecord("s-2", "local:fp2", "fp2", "三体", "2026-11-27", 600, 500000L, 1100000L, "harmony-1"),
        )
        harmonyCoord.syncReadingSessions(harmonySessions, nowMs = 3000L)

        // Android syncs again: s-1 updated by +120s and s-2 added (+600s) -> total added = 720s
        val pull = coordinator.syncReadingSessions(localSessions, nowMs = 4000L)
        assertEquals(null, pull.error)
        assertFalse(pull.pushedToRemote)
        assertEquals(720, pull.addedDurationSec)
        assertEquals(2, pull.mergedSessions.size)
        assertEquals(900, pull.mergedSessions.sumOf { it.durationSec })

        // Repeat sync does NOT double-count
        val repeat = coordinator.syncReadingSessions(pull.mergedSessions, nowMs = 5000L)
        assertEquals(0, repeat.addedDurationSec)
        assertFalse(repeat.pushedToRemote)

        // Partial failure on stats path doesn't crash settings sync
        transport.failPathSubstring = "/stats/"
        val failedStats = coordinator.syncReadingSessions(pull.mergedSessions, nowMs = 6000L)
        assertTrue(failedStats.error != null)
        val okSettings = coordinator.syncReaderSettings(ReaderSettings(updatedAt = 3000L))
        assertEquals(null, okSettings.error)
    }

    @Test
    fun syncPayloadJson_explicitlyEncodesDefaultFields_forAnnotationsAndSettings() = runBlocking {
        val transport = MockTransport()
        val coordinator = SyncCoordinator(StandardWebDavClient(testConfig(), transport))

        val defaultBm = BookBookmarkRecord(
            id = "bm-def",
            bookId = "local:fp_def",
            bookFingerprint = "fp_def",
            chapterIndex = 0,
            chapterTitle = "序章",
            charOffset = 0,
            cfi = null,
            excerpt = "摘录",
            createdAt = 100L,
            updatedAt = 100L,
            deleted = false,
        )
        val defaultHl = HighlightNoteRecord(
            id = "hl-def",
            bookId = "local:fp_def",
            bookFingerprint = "fp_def",
            chapterIndex = 0,
            chapterTitle = "序章",
            startCharOffset = 0,
            endCharOffset = 10,
            cfiRange = null,
            quoteText = "引用",
            noteText = "",
            color = "yellow",
            createdAt = 100L,
            updatedAt = 100L,
            deleted = false,
        )
        val annRes = coordinator.syncBookAnnotations("local:fp_def", "fp_def", listOf(defaultBm), listOf(defaultHl), nowMs = 200L)
        assertTrue(annRes.pushedToRemote)
        val annJson = transport.files["https://dav.example.test/dav/omni-reader/v1/annotations/fp_def.json"]!!.toString(Charsets.UTF_8)
        assertTrue(annJson.contains("\"deleted\":false"))
        assertTrue(annJson.contains("\"color\":\"yellow\""))
        assertTrue(annJson.contains("\"chapterIndex\":0"))

        val defaultSettings = ReaderSettings(updatedAt = 500L)
        val setRes = coordinator.syncReaderSettings(defaultSettings)
        assertTrue(setRes.pushedToRemote)
        val setJson = transport.files["https://dav.example.test/dav/omni-reader/v1/settings/reader_settings.json"]!!.toString(Charsets.UTF_8)
        assertTrue(setJson.contains("\"theme\":\"sepia\""))
        assertTrue(setJson.contains("\"fontSizeSp\":18.0"))
        assertTrue(setJson.contains("\"dualColumnMode\":\"auto\""))
    }
}
