package com.omnireader.feature.ui

import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.InMemoryPersistenceStore
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BookshelfAndTrialHistoryTest {

    @Test
    fun bookshelfOverflowMenuHasAtMostFourItemsAndNoMovedOutEntries() {
        val movedOut = setOf(
            "导入本地书籍",
            "本地备份与还原",
            "Wi-Fi 传书",
            "OPDS 书库",
            "替换净化",
            "导出全部笔记（Markdown）",
        )

        val localOnly = buildBookshelfOverflowMenuItems(sortBy = "recent")
        assertEquals(3, localOnly.size)
        assertEquals(listOf("group_manage", "batch_manage", "all_notes"), localOnly.map { it.id })
        assertTrue(localOnly.none { it.label in movedOut })

        val byTitle = buildBookshelfOverflowMenuItems(sortBy = "title")
        assertEquals(3, byTitle.size)
        assertEquals(listOf("group_manage", "batch_manage", "all_notes"), byTitle.map { it.id })
        assertTrue(byTitle.none { it.label in movedOut })
    }


    @Test
    fun bugfix_trialReadingInBookshelfIsolationPromotionAndLegacyDefault() = runBlocking {
        val store = InMemoryPersistenceStore()
        val coordinator = AppStatePersistenceCoordinator(store)

        // 1. Explore「立即阅读」creates trial book with inBookshelf = false
        val trialBook = Book(
            bookId = "web:trial_001",
            format = BookFormat.WEB,
            title = "剑来",
            author = "烽火戏诸侯",
            sourceType = BookOriginType.LOCAL,
            bookUrl = "https://src.test/book/jianlai",
            totalChapters = 100,
            addedAt = 1000L,
            lastReadAt = 2000L,
            progressRatio = 0.25,
            inBookshelf = false,
        )
        coordinator.upsertBook(trialBook, isManagedCopy = false)
        val hydrated1 = coordinator.hydrateColdStart()
        val visible1 = hydrated1.books.filter { it.inBookshelf }
        assertTrue(visible1.isEmpty())
        assertEquals(0, visible1.count { it.progressRatio > 0.0 && it.progressRatio < 0.99 })

        // 2. Promoting via「加入书架」upgrades in-place to inBookshelf = true with zero duplicates
        coordinator.upsertBook(trialBook.copy(inBookshelf = true), isManagedCopy = false)
        val hydrated2 = coordinator.hydrateColdStart()
        assertEquals(1, hydrated2.books.size)
        val visible2 = hydrated2.books.filter { it.inBookshelf }
        assertEquals(1, visible2.size)
        assertEquals(1, visible2.count { it.progressRatio > 0.0 && it.progressRatio < 0.99 })

        // 3. Legacy Book JSON without `inBookshelf` defaults to true
        val legacyJson = """{"bookId":"local:legacy01","format":"TXT","title":"旧书","author":"作者","sourceType":"LOCAL","totalChapters":10,"addedAt":1,"lastReadAt":2,"progressRatio":0.5}"""
        val decodedLegacy = com.omnireader.core.model.OmniJson.instance.decodeFromString<Book>(legacyJson)
        assertTrue(decodedLegacy.inBookshelf)
    }

    @Test
    fun p1a_trialHistoryGcProtectsInBookshelfAndEvictsExpiredOrOverLimit() {
        val now = 1_765_000_000_000L
        val dayMs = 86_400_000L
        val shelfBooks = (1..5).map { idx ->
            Book(
                bookId = "shelf-$idx",
                format = BookFormat.TXT,
                title = "在架书$idx",
                author = "作者",
                sourceType = BookOriginType.LOCAL,
                totalChapters = 1,
                addedAt = now - 90 * dayMs,
                lastReadAt = now - 90 * dayMs,
                progressRatio = 0.0,
                inBookshelf = true,
            )
        }
        val trialRecent = (1..55).map { idx ->
            Book(
                bookId = "trial-$idx",
                format = BookFormat.WEB,
                title = "试读书$idx",
                author = "作者",
                sourceType = BookOriginType.LOCAL,
                totalChapters = 1,
                addedAt = now - idx * 1000L,
                lastReadAt = now - idx * 1000L,
                progressRatio = 0.0,
                inBookshelf = false,
            )
        }
        val trialExpired = Book(
            bookId = "trial-expired",
            format = BookFormat.WEB,
            title = "超期试读",
            author = "作者",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 1,
            addedAt = now - 35 * dayMs,
            lastReadAt = now - 35 * dayMs,
            progressRatio = 0.0,
            inBookshelf = false,
        )
        val evicted = com.omnireader.core.model.pruneExpiredTrialBooks(
            books = shelfBooks + trialRecent + trialExpired,
            nowMs = now,
            maxAgeDays = 30,
            maxTrialCount = 50,
        )
        val evictedIds = evicted.map { it.bookId }.toSet()
        // 55 recent trials + 1 expired = 56 trials -> 6 evicted (expired + 5 oldest recent)
        assertEquals(6, evicted.size)
        assertTrue("trial-expired" in evictedIds)
        assertTrue("trial-55" in evictedIds)
        assertFalse("trial-1" in evictedIds)
        for (sb in shelfBooks) {
            assertFalse("${sb.bookId} must never be evicted", sb.bookId in evictedIds)
        }
    }

    @Test
    fun p1a_isPinnedSortPriority_legacyDefaults_andMetadataEditPersistence() = runBlocking {
        val store = InMemoryPersistenceStore()
        val coordinator = AppStatePersistenceCoordinator(store)

        val rec1 = com.omnireader.core.model.PersistedBookRecord(
            bookId = "b1",
            format = BookFormat.TXT,
            title = "普通新书",
            author = "甲",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 1,
            addedAt = 100L,
            lastOpenedAt = 9000L,
            progressRatio = 0.0,
            isPinned = false,
        )
        val rec2 = com.omnireader.core.model.PersistedBookRecord(
            bookId = "b2",
            format = BookFormat.TXT,
            title = "置顶旧书",
            author = "乙",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 1,
            addedAt = 100L,
            lastOpenedAt = 1000L,
            progressRatio = 0.45,
            isPinned = true,
        )
        val sorted = com.omnireader.core.model.filterAndSortBooks(
            books = listOf(rec1, rec2),
            filterState = com.omnireader.core.model.BookshelfFilterState(sortBy = "recent"),
            groupMembershipMap = emptyMap(),
        )
        assertEquals("b2", sorted.first().bookId)

        // Legacy JSON missing isPinned defaults cleanly to false
        val legacyJson = """{"bookId":"legacy","format":"TXT","title":"老书","author":"丙","sourceType":"LOCAL","totalChapters":1,"addedAt":10,"lastReadAt":20,"progressRatio":0.3}"""
        val decodedBook = com.omnireader.core.model.OmniJson.instance.decodeFromString<Book>(legacyJson)
        assertFalse(decodedBook.isPinned)
        assertTrue(decodedBook.inBookshelf)

        val legacyBackupItem = com.omnireader.core.model.OmniJson.instance.decodeFromString<com.omnireader.core.model.BackupBookItem>(
            """{"bookId":"legacy","format":"TXT","title":"老书","author":"丙","addedAt":10,"lastOpenedAt":20,"progressRatio":0.3}""",
        )
        assertFalse(legacyBackupItem.isPinned)
        assertTrue(legacyBackupItem.inBookshelf)

        // Metadata edit preserves progress and inBookshelf
        val loc = com.omnireader.core.model.Locator(format = BookFormat.TXT, progressRatio = 0.45, chapterIndex = 4, charOffset = 120)
        val initial = Book(
            bookId = "b2",
            format = BookFormat.TXT,
            title = "置顶旧书",
            author = "乙",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 10,
            addedAt = 100L,
            lastReadAt = 1000L,
            progressRatio = 0.45,
            currentLocator = loc,
            inBookshelf = true,
            isPinned = true,
        )
        coordinator.upsertBook(initial)
        val edited = initial.copy(title = "修订书名", author = "修订作者")
        coordinator.upsertBook(edited)
        val reloaded = store.books.getBook("b2")!!
        assertEquals("修订书名", reloaded.title)
        assertEquals("修订作者", reloaded.author)
        assertTrue(reloaded.isPinned)
        assertTrue(reloaded.inBookshelf)
        assertEquals(0.45, reloaded.progressRatio, 0.001)
    }
}
