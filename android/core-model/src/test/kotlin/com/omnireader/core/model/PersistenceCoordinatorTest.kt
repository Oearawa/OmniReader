package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

private class RecordingCleanupHandler : BookFileCleanupHandler {
    val cleanedUp = mutableListOf<Triple<String, String?, Boolean>>()
    override suspend fun cleanupBookFiles(bookId: String, localPath: String?, isManagedCopy: Boolean) {
        cleanedUp.add(Triple(bookId, localPath, isManagedCopy))
    }
}

class PersistenceCoordinatorTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun loadReaderSettingsVectors(): File {
        val candidates = listOf(
            File("../../shared/test-vectors/reader_settings.vectors.json"),
            File("../shared/test-vectors/reader_settings.vectors.json"),
            File("shared/test-vectors/reader_settings.vectors.json"),
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("Could not locate shared/test-vectors/reader_settings.vectors.json")
    }

    @Test
    fun readerSettings_clampsSharedVectorBoundaries() {
        val root = json.parseToJsonElement(loadReaderSettingsVectors().readText(Charsets.UTF_8)).jsonObject
        for (item in root["clampingCases"]!!.jsonArray) {
            val obj = item.jsonObject
            val input = obj["input"]!!.jsonObject
            val expected = obj["expected"]!!.jsonObject

            val raw = ReaderSettings(
                theme = input["theme"]!!.jsonPrimitive.content,
                fontSizeSp = input["fontSizeSp"]!!.jsonPrimitive.double,
                lineHeightMultiplier = input["lineHeightMultiplier"]!!.jsonPrimitive.double,
                letterSpacingEm = input["letterSpacingEm"]!!.jsonPrimitive.double,
                paragraphSpacingDp = input["paragraphSpacingDp"]!!.jsonPrimitive.double,
                pageTurnMode = input["pageTurnMode"]!!.jsonPrimitive.content,
                dualColumnMode = input["dualColumnMode"]!!.jsonPrimitive.content,
                ttsSpeechRate = input["ttsSpeechRate"]!!.jsonPrimitive.double,
            )
            val clamped = raw.clamped()
            assertEquals(expected["theme"]!!.jsonPrimitive.content, clamped.theme)
            assertEquals(expected["fontSizeSp"]!!.jsonPrimitive.double, clamped.fontSizeSp, 0.001)
            assertEquals(expected["lineHeightMultiplier"]!!.jsonPrimitive.double, clamped.lineHeightMultiplier, 0.001)
            assertEquals(expected["letterSpacingEm"]!!.jsonPrimitive.double, clamped.letterSpacingEm, 0.001)
            assertEquals(expected["paragraphSpacingDp"]!!.jsonPrimitive.double, clamped.paragraphSpacingDp, 0.001)
            assertEquals(expected["pageTurnMode"]!!.jsonPrimitive.content, clamped.pageTurnMode)
            assertEquals(expected["dualColumnMode"]!!.jsonPrimitive.content, clamped.dualColumnMode)
            assertEquals(expected["ttsSpeechRate"]!!.jsonPrimitive.double, clamped.ttsSpeechRate, 0.001)
        }
    }

    @Test
    fun coldStartHydration_restoresBooksProgressSourcesAnnotationsAndSettings() = runBlocking {
        val store = InMemoryPersistenceStore()
        val cleanup = RecordingCleanupHandler()
        val session1 = AppStatePersistenceCoordinator(store, cleanup)

        val localBook = Book(
            bookId = "local:abc123",
            format = BookFormat.TXT,
            title = "斗破苍穹",
            author = "天蚕土豆",
            sourceType = BookOriginType.LOCAL,
            localPath = "/sandbox/books/abc123.txt",
            totalChapters = 100,
            addedAt = 1_000L,
            lastReadAt = 2_000L,
            progressRatio = 0.0,
        )
        session1.upsertBook(localBook, isManagedCopy = true)
        // Re-importing same bookId must be idempotent (no duplicate bookshelf item)
        session1.upsertBook(localBook.copy(title = "斗破苍穹（精校）"), isManagedCopy = true)

        val loc = Locator(
            format = BookFormat.TXT,
            progressRatio = 0.42,
            chapterIndex = 12,
            chapterTitle = "第十二章 斗气大陆",
            charOffset = 310,
            anchorText = "萧炎抬头望向夜空",
        )
        session1.saveReadingProgress(localBook.bookId, loc, deviceId = "dev-android", updatedAt = 5_000L, pendingSync = true)

        session1.saveAnnotation(
            PersistedAnnotationRecord(
                id = "hl_01",
                bookId = localBook.bookId,
                type = AnnotationType.HIGHLIGHT,
                locatorJson = OmniJson.instance.encodeToString(Locator.serializer(), loc),
                selectedText = "萧炎抬头望向夜空",
                note = "精彩段落",
                createdAt = 6_000L,
            ),
        )

        session1.saveReaderSettings(
            ReaderSettings(theme = "dark", fontSizeSp = 22.0, ttsSpeechRate = 1.5),
        )

        // Simulate cold start with a brand-new Coordinator instance on the same backing store
        val session2 = AppStatePersistenceCoordinator(store, cleanup)
        val hydrated = session2.hydrateColdStart()

        assertEquals(1, hydrated.books.size)
        assertEquals("斗破苍穹（精校）", hydrated.books.first().title)
        assertEquals(12, hydrated.books.first().currentLocator?.chapterIndex)
        assertEquals(310, hydrated.books.first().currentLocator?.charOffset)
        assertTrue(localBook.bookId in hydrated.pendingSyncBookIds)

        assertEquals("dark", hydrated.settings.theme)
        assertEquals(22.0, hydrated.settings.fontSizeSp, 0.001)
        assertEquals(1.5, hydrated.settings.ttsSpeechRate, 0.001)

        val annotations = session2.getAnnotations(localBook.bookId)
        assertEquals(1, annotations.size)
        assertEquals("精彩段落", annotations.first().note)

        // Mark synced clears pendingSync flag
        session2.markProgressSynced(localBook.bookId)
        assertFalse(localBook.bookId in session2.hydrateColdStart().pendingSyncBookIds)

        // Cascading delete removes book, progress, annotations, and triggers managed file cleanup
        val deleted = session2.deleteBookCompletely(localBook.bookId)
        assertTrue(deleted)
        assertTrue(session2.hydrateColdStart().books.isEmpty())
        assertNull(store.progress.getProgress(localBook.bookId))
        assertTrue(session2.getAnnotations(localBook.bookId).isEmpty())
        assertEquals(1, cleanup.cleanedUp.size)
        assertEquals(Triple(localBook.bookId, "/sandbox/books/abc123.txt", true), cleanup.cleanedUp.first())
    }

    @Test
    fun `reader settings green theme publishing typography clamping and legacy 9-field json compatibility`() {
        val legacyJson = """
            {
              "schemaVersion": 1,
              "theme": "sepia",
              "fontSizeSp": 18,
              "lineHeightMultiplier": 1.6,
              "letterSpacingEm": 0.02,
              "paragraphSpacingDp": 12,
              "pageTurnMode": "cover",
              "dualColumnMode": "auto",
              "ttsSpeechRate": 1.0
            }
        """.trimIndent()
        val decodedLegacy = OmniJson.instance.decodeFromString(ReaderSettings.serializer(), legacyJson).clamped()
        assertEquals("sepia", decodedLegacy.theme)
        assertEquals("slide", decodedLegacy.pageTurnMode)
        assertEquals(24.0, decodedLegacy.horizontalMarginDp, 0.001)
        assertEquals(0.5, decodedLegacy.paragraphSpacingEm, 0.001)
        assertTrue(decodedLegacy.firstLineIndent)
        assertEquals("system", decodedLegacy.fontFamily)

        val customClamped = ReaderSettings(
            theme = "green",
            fontSizeSp = 20.0,
            lineHeightMultiplier = 1.7,
            horizontalMarginDp = 64.0,
            paragraphSpacingEm = 0.05,
            firstLineIndent = false,
            fontFamily = "kai",
        ).clamped()
        assertEquals("green", customClamped.theme)
        assertEquals(40.0, customClamped.horizontalMarginDp, 0.001)
        assertEquals(0.2, customClamped.paragraphSpacingEm, 0.001)
        assertFalse(customClamped.firstLineIndent)
        assertEquals("kai", customClamped.fontFamily)

        val invalidTheme = ReaderSettings(theme = "neon", fontFamily = "comic").clamped()
        assertEquals("sepia", invalidTheme.theme)
        assertEquals("system", invalidTheme.fontFamily)
    }
}
