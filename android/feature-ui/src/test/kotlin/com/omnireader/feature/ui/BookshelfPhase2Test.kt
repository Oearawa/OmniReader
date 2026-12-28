package com.omnireader.feature.ui

import androidx.compose.ui.graphics.Color
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.feature.ui.theme.OmniBreakpoint
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BookshelfPhase2Test {

    private fun sampleBook(
        id: String,
        title: String = "书-$id",
        lastReadAt: Long = 0L,
        progressRatio: Double = 0.0,
        isPinned: Boolean = false,
    ): Book = Book(
        bookId = id,
        format = BookFormat.TXT,
        title = title,
        author = "作者",
        sourceType = BookOriginType.LOCAL,
        totalChapters = 10,
        addedAt = 1_000L,
        lastReadAt = lastReadAt,
        progressRatio = progressRatio,
        isPinned = isPinned,
    )

    @Test
    fun resolveRecentHeroBook_handlesEmptyPinnedActiveAndFallback() {
        assertNull(resolveRecentHeroBook(emptyList()))

        val unreadFirst = sampleBook("first", lastReadAt = 0L, progressRatio = 0.0)
        val unreadSecond = sampleBook("second", lastReadAt = 0L, progressRatio = 0.0)
        assertEquals("first", resolveRecentHeroBook(listOf(unreadFirst, unreadSecond))?.bookId)

        val progressOnly = sampleBook("prog", lastReadAt = 0L, progressRatio = 0.22)
        assertEquals("prog", resolveRecentHeroBook(listOf(unreadFirst, progressOnly))?.bookId)

        val recentOlder = sampleBook("old", lastReadAt = 5_000L, progressRatio = 0.4)
        val recentNewer = sampleBook("new", lastReadAt = 9_000L, progressRatio = 0.1)
        assertEquals("new", resolveRecentHeroBook(listOf(unreadFirst, recentOlder, recentNewer))?.bookId)

        val pinnedBook = sampleBook("pin", lastReadAt = 2_000L, progressRatio = 0.05, isPinned = true)
        assertEquals("pin", resolveRecentHeroBook(listOf(recentNewer, pinnedBook))?.bookId)
    }

    @Test
    fun resolveOmniLayoutSpec_bookshelfColumnsAcrossAllTargetWidths() {
        val w280 = resolveOmniLayoutSpec(280f)
        assertEquals(OmniBreakpoint.SM, w280.breakpoint)
        assertEquals(2, w280.bookshelfColumns)
        assertEquals(16, w280.pageMarginDp)
        assertEquals(12, w280.gutterDp)

        val w390 = resolveOmniLayoutSpec(390f)
        assertEquals(OmniBreakpoint.SM, w390.breakpoint)
        assertEquals(3, w390.bookshelfColumns)
        assertEquals(16, w390.pageMarginDp)
        assertEquals(12, w390.gutterDp)

        val w600 = resolveOmniLayoutSpec(600f)
        assertEquals(OmniBreakpoint.MD, w600.breakpoint)
        assertEquals(4, w600.bookshelfColumns)
        assertEquals(24, w600.pageMarginDp)
        assertEquals(16, w600.gutterDp)

        val w720 = resolveOmniLayoutSpec(720f)
        assertEquals(OmniBreakpoint.MD, w720.breakpoint)
        assertEquals(4, w720.bookshelfColumns)
        assertEquals(24, w720.pageMarginDp)
        assertEquals(16, w720.gutterDp)

        val w840 = resolveOmniLayoutSpec(840f)
        assertEquals(OmniBreakpoint.LG, w840.breakpoint)
        assertEquals(6, w840.bookshelfColumns)
        assertEquals(32, w840.pageMarginDp)
        assertEquals(20, w840.gutterDp)

        val w1080 = resolveOmniLayoutSpec(1080f)
        assertEquals(OmniBreakpoint.LG, w1080.breakpoint)
        assertEquals(6, w1080.bookshelfColumns)
        assertEquals(32, w1080.pageMarginDp)
        assertEquals(20, w1080.gutterDp)
    }

    @Test
    fun omniSurfacePalette_matchesPaperCanvasHexesForLightAndDark() {
        val light = omniSurfacePalette(isDark = false)
        assertFalse(light.isDark)
        assertEquals(Color(0xFFF6F5F1), light.paperCanvas)
        assertEquals(Color(0xFFFFFFFF), light.paperSurface)

        val dark = omniSurfacePalette(isDark = true)
        assertTrue(dark.isDark)
        assertEquals(Color(0xFF111214), dark.paperCanvas)
        assertEquals(Color(0xFF1B1C20), dark.paperSurface)
    }

    @Test
    fun buildBookshelfOverflowMenuItems_preservesExpectedEntriesAndCheckState() {
        val recentLocal = buildBookshelfOverflowMenuItems(sortBy = "recent")
        assertEquals(3, recentLocal.size)
        assertEquals(listOf("group_manage", "batch_manage", "all_notes"), recentLocal.map { it.id })

        val titleSort = buildBookshelfOverflowMenuItems(sortBy = "title")
        assertEquals(3, titleSort.size)
        assertEquals(listOf("group_manage", "batch_manage", "all_notes"), titleSort.map { it.id })
    }
}
