package com.omnireader.feature.ui.reader

import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.engine.reader.txt.BookSearchHit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EpubReaderStateHolderTest {

    @Test
    fun `stale sessionGeneration discards late annotation and search callbacks`() {
        val holder = EpubReaderStateHolder(
            bookId = "book-1",
            initialThemeWire = "sepia",
            hasSyncCoordinator = false,
        )
        val gen1 = holder.currentGeneration()
        val gen2 = holder.nextSessionGeneration()
        assertEquals(2L, gen2)

        val bookmark = BookBookmarkRecord(
            id = "bm-1",
            bookId = "book-1",
            bookFingerprint = "fp-1",
            chapterIndex = 0,
            chapterTitle = "第一章",
            charOffset = 10,
            excerpt = "测试书签",
            createdAt = 100L,
            updatedAt = 100L,
        )
        val highlight = HighlightNoteRecord(
            id = "hl-1",
            bookId = "book-1",
            bookFingerprint = "fp-1",
            chapterIndex = 0,
            chapterTitle = "第一章",
            startCharOffset = 10,
            endCharOffset = 20,
            quoteText = "划线原文",
            noteText = "笔记",
            color = "yellow",
            createdAt = 100L,
            updatedAt = 100L,
        )

        // Stale gen1 must be rejected
        assertFalse(holder.applyLoadedAnnotations(gen1, listOf(bookmark), listOf(highlight)))
        assertTrue(holder.bookmarks.isEmpty())
        assertTrue(holder.highlightNotes.isEmpty())

        // Current gen2 must be accepted
        assertTrue(holder.applyLoadedAnnotations(gen2, listOf(bookmark), listOf(highlight)))
        assertEquals(1, holder.bookmarks.size)
        assertEquals(1, holder.highlightNotes.size)
        assertEquals(1, holder.annotationRevision)

        // Search generation + searchSeq guard
        holder.searchSeq = 5
        holder.isSearching = true
        val hit = BookSearchHit(
            chapterIndex = 0,
            chapterTitle = "第一章",
            charOffset = 0,
            snippet = "测试",
            matchStart = 0,
            matchLength = 2,
            approxChapterRatio = 0.1,
        )
        assertFalse(holder.applySearchResults(gen1, 5, listOf(hit)))
        assertFalse(holder.applySearchResults(gen2, 4, listOf(hit)))
        assertTrue(holder.applySearchResults(gen2, 5, listOf(hit)))
        assertEquals(1, holder.searchResults.size)
        assertTrue(holder.hasSearched)
        assertFalse(holder.isSearching)

        // Dispose invalidates current generation
        holder.dispose()
        assertFalse(holder.isSessionValid(gen2))
        assertFalse(holder.applyLoadedAnnotations(gen2, emptyList(), emptyList()))
    }

    @Test
    fun `dismissTopOverlay pops overlays in priority order`() {
        val holder = EpubReaderStateHolder(
            bookId = "book-2",
            initialThemeWire = "dark",
            hasSyncCoordinator = true,
        )
        assertEquals("sepia", holder.lastDayThemeWire)
        assertFalse(holder.initialSyncDone)

        holder.showHud = true
        holder.activeSheet = ReaderHudSheet.TYPOGRAPHY
        holder.markdownPreview = "# Notes"

        assertTrue(holder.dismissTopOverlay())
        assertNull(holder.markdownPreview)
        assertEquals(ReaderHudSheet.TYPOGRAPHY, holder.activeSheet)

        assertTrue(holder.dismissTopOverlay())
        assertEquals(ReaderHudSheet.NONE, holder.activeSheet)
        assertTrue(holder.showHud)

        assertTrue(holder.dismissTopOverlay())
        assertFalse(holder.showHud)

        assertFalse(holder.dismissTopOverlay())
    }
}
