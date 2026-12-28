package com.omnireader.feature.ui

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertTrue
import org.junit.Test

class BookshelfStateHolderTest {
    @Test
    fun importingNewEpub_immediatelyRefreshesStateFlowAtIndexZeroWithoutRestart() {
        val holder = BookshelfStateHolder(defaultSampleBooks())
        val before = holder.books.value
        assertEquals(3, before.size)

        val importedEpub = Book(
            bookId = "local:abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789",
            format = BookFormat.EPUB,
            title = "百年孤独",
            author = "加西亚·马尔克斯",
            sourceType = BookOriginType.LOCAL,
            localPath = "/data/user/0/com.omnireader.app/files/books/local_abcdef.epub",
            fileSize = 512000L,
            partialHash = "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789",
            totalChapters = 20,
            addedAt = 1730009999000L,
            lastReadAt = 1730009999000L,
            progressRatio = 0.0,
        )

        holder.addOrUpdateImportedBooks(listOf(importedEpub), nowMs = 1730010000000L)

        val after = holder.books.value
        // Brand-new immutable list reference so Compose recomposes immediately
        assertNotSame(before, after)
        assertEquals(4, after.size)
        assertEquals(importedEpub.bookId, after[0].bookId)
        assertEquals("百年孤独", after[0].title)
    }

    @Test
    fun updatingProgressAndDeletingBook_updatesStateFlowReactively() {
        val holder = BookshelfStateHolder(defaultSampleBooks())
        val targetId = defaultSampleBooks().first().bookId
        val loc = Locator(
            format = BookFormat.TXT,
            progressRatio = 0.42,
            chapterIndex = 1,
            chapterTitle = "第二章 斗气大陆",
            charOffset = 128,
        )

        holder.updateProgress(targetId, loc, updatedAt = 1740000000000L)
        val updated = holder.books.value
        assertEquals(targetId, updated[0].bookId)
        assertEquals(0.42, updated[0].progressRatio, 0.001)
        assertEquals("已读 42% · 第二章 斗气大陆", formatHumanReadableProgress(updated[0]))
        assertFalse(formatHumanReadableProgress(updated[0]).contains("Locator("))

        holder.deleteBook(targetId)
        assertTrue(holder.books.value.none { it.bookId == targetId })
    }

    @Test
    fun reimportingExistingBook_preservesReadingProgressLocatorAndUserMetadata() {
        val existingLocator = Locator(
            format = BookFormat.EPUB,
            progressRatio = 0.08,
            chapterIndex = 3,
            chapterTitle = "第四章",
            epubCfi = "epubcfi(/6/8!/4/2)",
        )
        val existing = Book(
            bookId = "local:dragonraja",
            format = BookFormat.EPUB,
            title = "龙族全套",
            author = "江南",
            coverUri = "/data/covers/dragonraja.jpg",
            sourceType = BookOriginType.LOCAL,
            localPath = "/data/books/local_dragonraja.epub",
            fileSize = 6569465L,
            partialHash = "dragonraja",
            totalChapters = 120,
            addedAt = 1730000000000L,
            lastReadAt = 1730005000000L,
            progressRatio = 0.08,
            currentLocator = existingLocator,
            groupName = "收藏",
            isPinned = true,
        )
        val holder = BookshelfStateHolder(listOf(existing))

        val reimportedFresh = existing.copy(
            title = "龙族全套 (raw-filename-z-lib).epub",
            author = "本地 EPUB",
            coverUri = null,
            addedAt = 1730010000000L,
            lastReadAt = 1730010000000L,
            progressRatio = 0.0,
            currentLocator = Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.0,
                chapterIndex = 0,
                chapterTitle = "序章",
                epubCfi = "epubcfi(/6/2!/4/2)",
            ),
            groupName = null,
            isPinned = false,
        )

        val mergedList = holder.addOrUpdateImportedBooks(listOf(reimportedFresh), nowMs = 1730010000000L)
        assertEquals(1, mergedList.size)
        val merged = mergedList.first()
        assertEquals("龙族全套", merged.title)
        assertEquals("江南", merged.author)
        assertEquals(0.08, merged.progressRatio, 0.0001)
        assertEquals(existingLocator, merged.currentLocator)
        assertEquals("/data/covers/dragonraja.jpg", merged.coverUri)
        assertEquals("收藏", merged.groupName)
        assertTrue(merged.isPinned)
        assertEquals(1730000000000L, merged.addedAt)
        assertEquals(existingLocator, holder.getLatestLocator(existing.bookId))

        // Explicit unpin via updateBookMetadata MUST clear isPinned cleanly
        val unpinned = merged.copy(isPinned = false)
        holder.updateBookMetadata(unpinned)
        assertFalse(holder.books.value.first { it.bookId == existing.bookId }.isPinned)

        // Explicit re-pin via updateBookMetadata MUST set isPinned cleanly
        holder.updateBookMetadata(unpinned.copy(isPinned = true))
        assertTrue(holder.books.value.first { it.bookId == existing.bookId }.isPinned)
    }
}
