package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class AnnotationsPersistenceTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun loadAnnotationVectors(): File {
        val candidates = listOf(
            File("../../shared/test-vectors/annotations.vectors.json"),
            File("../shared/test-vectors/annotations.vectors.json"),
            File("shared/test-vectors/annotations.vectors.json"),
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("Could not locate shared/test-vectors/annotations.vectors.json")
    }

    @Test
    fun bookmarkAndHighlightCrud_softDeleteTombstone_andCascadeDelete() = runBlocking {
        val store = InMemoryPersistenceStore()
        val coordinator = AppStatePersistenceCoordinator(store)
        val bookId = "local:book_f020"

        coordinator.upsertBook(
            Book(
                bookId = bookId,
                format = BookFormat.TXT,
                title = "龙族Ⅰ 火之晨曦",
                author = "江南",
                sourceType = BookOriginType.LOCAL,
                totalChapters = 12,
                addedAt = 100L,
                lastReadAt = 200L,
                progressRatio = 0.0,
            ),
        )

        val added = coordinator.toggleBookmark(
            bookId = bookId,
            bookFingerprint = "fp1",
            chapterIndex = 1,
            chapterTitle = "第一幕 卡塞尔之门",
            charOffset = 120,
            cfi = null,
            excerpt = "路明非推开窗，看到雨幕笼罩着整座学院。",
            pageStartCharOffset = 100,
            pageEndCharOffset = 300,
            nowMs = 1000L,
        )
        assertTrue(added)
        assertEquals(1, coordinator.loadBookmarks(bookId).size)

        // Toggling again within same page soft-deletes as tombstone
        val removed = coordinator.toggleBookmark(
            bookId = bookId,
            bookFingerprint = "fp1",
            chapterIndex = 1,
            chapterTitle = "第一幕 卡塞尔之门",
            charOffset = 140,
            cfi = null,
            excerpt = "路明非推开窗",
            pageStartCharOffset = 100,
            pageEndCharOffset = 300,
            nowMs = 2000L,
        )
        assertFalse(removed)
        assertEquals(0, coordinator.loadBookmarks(bookId).size)
        val allWithTombstone = store.bookmarks.listAllByBookId(bookId)
        assertEquals(1, allWithTombstone.size)
        assertTrue(allWithTombstone[0].deleted)
        assertEquals(2000L, allWithTombstone[0].updatedAt)

        // Highlight CRUD + edit note & color
        val hl = HighlightNoteRecord(
            id = "hl-1",
            bookId = bookId,
            bookFingerprint = "fp1",
            chapterIndex = 1,
            chapterTitle = "第一幕 卡塞尔之门",
            startCharOffset = 50,
            endCharOffset = 72,
            quoteText = "你也有过孤独的时候吗？",
            noteText = "",
            color = "yellow",
            createdAt = 3000L,
            updatedAt = 3000L,
            deleted = false,
        )
        coordinator.upsertHighlight(hl)
        coordinator.updateHighlightNoteAndColor(
            id = "hl-1",
            noteText = "青春里的第一声叹息。",
            color = "blue",
            updatedAt = 3500L,
        )
        val loadedHl = coordinator.loadHighlights(bookId)
        assertEquals(1, loadedHl.size)
        assertEquals("blue", loadedHl[0].color)
        assertEquals("青春里的第一声叹息。", loadedHl[0].noteText)
        assertEquals(3500L, loadedHl[0].updatedAt)

        // Soft delete highlight
        coordinator.upsertHighlight(hl.copy(id = "hl-2", startCharOffset = 200, endCharOffset = 220, createdAt = 4000L))
        assertEquals(2, coordinator.loadHighlights(bookId).size)
        coordinator.deleteHighlight("hl-2", updatedAt = 4500L)
        assertEquals(1, coordinator.loadHighlights(bookId).size)
        assertTrue(store.highlightNotes.listAllByBookId(bookId).any { it.id == "hl-2" && it.deleted && it.updatedAt == 4500L })

        // Cascade deletion wipes tombstones too
        assertTrue(coordinator.deleteBookCompletely(bookId))
        assertEquals(0, store.bookmarks.listAllByBookId(bookId).size)
        assertEquals(0, store.highlightNotes.listAllByBookId(bookId).size)
    }

    @Test
    fun formatAnnotationsMarkdown_matchesSharedVectors() {
        val root = json.parseToJsonElement(loadAnnotationVectors().readText(Charsets.UTF_8)).jsonObject
        val mdCases = root["markdownExportCases"]!!.jsonArray
        assertTrue(mdCases.isNotEmpty())
        for (item in mdCases) {
            val obj = item.jsonObject
            val bookTitle = obj["bookTitle"]!!.jsonPrimitive.content
            val expected = obj["expectedMarkdown"]!!.jsonPrimitive.content
            val highlights = obj["highlights"]!!.jsonArray.map {
                json.decodeFromString(HighlightNoteRecord.serializer(), it.toString())
            }
            val bookmarks = obj["bookmarks"]!!.jsonArray.map {
                json.decodeFromString(BookBookmarkRecord.serializer(), it.toString())
            }
            val actual = formatAnnotationsMarkdown(bookTitle, highlights, bookmarks)
            assertEquals(expected, actual)
        }
    }
}
