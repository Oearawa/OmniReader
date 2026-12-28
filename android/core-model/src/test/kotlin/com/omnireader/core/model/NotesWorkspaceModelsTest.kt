package com.omnireader.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

class NotesWorkspaceModelsTest {
    private fun epochAt(year: Int, month1Based: Int, day: Int, hour: Int = 12): Long {
        val cal = Calendar.getInstance()
        cal.set(year, month1Based - 1, day, hour, 0, 0)
        cal.set(Calendar.MILLISECOND, 0)
        return cal.timeInMillis
    }

    @Test
    fun filterAndGroupNotesForWorkspace_supportsKindColorSortAndBookScope() {
        val b1 = Book(
            bookId = "b1",
            format = BookFormat.TXT,
            title = "三体",
            author = "刘慈欣",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 3,
            addedAt = 1000L,
            lastReadAt = 2000L,
            progressRatio = 0.5,
        )
        val b2 = Book(
            bookId = "b2",
            format = BookFormat.EPUB,
            title = "人类简史",
            author = "赫拉利",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 5,
            addedAt = 1000L,
            lastReadAt = 3000L,
            progressRatio = 0.2,
        )
        val notes = listOf(
            HighlightNoteRecord("n1", "b1", "fp1", 2, "第三章", 10, 30, null, "给岁月以文明", "震撼", "blue", 1000L, 3000L, false),
            HighlightNoteRecord("n2", "b1", "fp1", 0, "第一章", 5, 20, null, "不要回答", "", "yellow", 900L, 1500L, false),
            HighlightNoteRecord("n3", "b2", "fp2", 1, "认知革命", 0, 18, null, "虚构的故事", "很有启发", "blue", 2000L, 4000L, false),
            HighlightNoteRecord("n4", "b2", "fp2", 2, "农业革命", 0, 12, null, "已删除", "x", "pink", 2500L, 5000L, true),
        )

        val recent = filterAndGroupNotesForWorkspace(notes, listOf(b1, b2))
        assertEquals(2, recent.size)
        assertEquals("b2", recent[0].bookId)
        assertEquals("b1", recent[1].bookId)
        assertEquals(2, recent[1].totalCount)
        assertEquals(1, recent[1].thoughtCount)
        assertEquals(1, recent[1].highlightOnlyCount)

        val thoughtsOnly = filterAndGroupNotesForWorkspace(
            notes = notes,
            books = listOf(b1, b2),
            kindFilter = NotesKindFilter.THOUGHTS,
        )
        assertEquals(2, thoughtsOnly.sumOf { it.totalCount })

        val chapterSorted = filterAndGroupNotesForWorkspace(
            notes = notes,
            books = listOf(b1, b2),
            sortOrder = NotesSortOrder.CHAPTER,
            bookIdFilter = "b1",
        )
        assertEquals(1, chapterSorted.size)
        assertEquals(listOf("n2", "n1"), chapterSorted[0].notes.map { it.id })

        val byCount = filterAndGroupNotesForWorkspace(
            notes = notes,
            books = listOf(b1, b2),
            sortOrder = NotesSortOrder.BOOK_COUNT,
        )
        assertEquals("b1", byCount[0].bookId)
    }

    @Test
    fun computeNotesStatsSnapshot_aggregatesCountsColorsTrendAndTopBooks() {
        val b1 = Book(
            bookId = "b1",
            format = BookFormat.TXT,
            title = "三体",
            author = "刘慈欣",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 3,
            addedAt = 1000L,
            lastReadAt = 2000L,
            progressRatio = 0.5,
        )
        val b2 = Book(
            bookId = "b2",
            format = BookFormat.EPUB,
            title = "沙丘",
            author = "赫伯特",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 4,
            addedAt = 1000L,
            lastReadAt = 2000L,
            progressRatio = 0.3,
        )
        val today = epochAt(2026, 12, 28)
        val twoDaysAgo = epochAt(2026, 12, 26)
        val tenDaysAgo = epochAt(2026, 12, 18)

        val notes = listOf(
            HighlightNoteRecord("n1", "b1", "", 0, "c1", 0, 10, null, "q1", "想法1", "yellow", today, today, false),
            HighlightNoteRecord("n2", "b1", "", 1, "c2", 0, 10, null, "q2", "", "blue", twoDaysAgo, twoDaysAgo, false),
            HighlightNoteRecord("n3", "b2", "", 0, "c1", 0, 10, null, "q3", "想法2", "green", tenDaysAgo, tenDaysAgo, false),
            HighlightNoteRecord("n4", "b2", "", 0, "c1", 0, 10, null, "deleted", "x", "pink", today, today, true),
        )

        val stats = computeNotesStatsSnapshot(notes, listOf(b1, b2), todayDateKey = "2026-12-28")
        assertEquals(3, stats.totalNotesCount)
        assertEquals(2, stats.thoughtsCount)
        assertEquals(1, stats.highlightOnlyCount)
        assertEquals(2, stats.annotatedBooksCount)
        assertEquals(1, stats.todayNotesCount)
        assertEquals(2, stats.weekNotesCount)
        assertEquals(7, stats.last7Days.size)
        assertEquals("b1", stats.topBooks[0].bookId)
        assertEquals(2, stats.topBooks[0].totalCount)
        assertEquals(1, stats.colorDistribution.first { it.color == "blue" }.count)
    }

    @Test
    fun formatBookNotesExportMarkdown_includesFrontmatterAndThoughts() {
        val md = formatBookNotesExportMarkdown(
            bookTitle = "三体",
            bookAuthor = "刘慈欣",
            highlights = listOf(
                HighlightNoteRecord("n1", "b1", "", 0, "第一章", 0, 10, null, "给岁月以文明", "经典句子", "blue", 100L, 100L, false),
            ),
            exportedDateLabel = "2026-12-28",
            includeFrontmatter = true,
        )
        assertTrue(md.contains("---"))
        assertTrue(md.contains("title: \"三体\""))
        assertTrue(md.contains("author: \"刘慈欣\""))
        assertTrue(md.contains("highlights: 1"))
        assertTrue(md.contains("thoughts: 1"))
        assertTrue(md.contains("> **想法**：经典句子"))
        assertTrue(md.contains("_海蓝_"))
    }
}
