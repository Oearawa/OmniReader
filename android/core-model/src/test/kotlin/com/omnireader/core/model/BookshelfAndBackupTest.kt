package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BookshelfAndBackupTest {

    @Test
    fun filterAndSortBooks_handlesAllStatusesFormatsGroupsAndSorts() {
        val books = listOf(
            PersistedBookRecord("b1", BookOriginType.LOCAL, BookFormat.EPUB, "龙族", "江南", null, false, null, null, null, 10, 1000L, 3000L, 0.45),
            PersistedBookRecord("b2", BookOriginType.LOCAL, BookFormat.TXT, "三体", "刘慈欣", null, false, null, null, null, 20, 4000L, 0L, 0.0),
            PersistedBookRecord("b3", BookOriginType.LOCAL, BookFormat.EPUB, "百年孤独", "马尔克斯", null, false, null, null, null, 30, 2000L, 2000L, 0.996),
            PersistedBookRecord("b4", BookOriginType.LOCAL, BookFormat.PDF, "设计模式", "GoF", null, false, null, null, null, 40, 3000L, 5000L, 0.20),
        )
        val memberships = mapOf(
            "b1" to listOf("grp-novel"),
            "b2" to listOf("grp-novel", "grp-scifi"),
        )

        val readingRecent = filterAndSortBooks(
            books,
            BookshelfFilterState(statusFilter = "reading", formatFilter = "ALL", sortBy = "recent"),
            memberships,
        )
        assertEquals(listOf("b4", "b1"), readingRecent.map { it.bookId })

        val unreadAdded = filterAndSortBooks(
            books,
            BookshelfFilterState(statusFilter = "unread", formatFilter = "ALL", sortBy = "added"),
            memberships,
        )
        assertEquals(listOf("b2"), unreadAdded.map { it.bookId })

        val finishedEpub = filterAndSortBooks(
            books,
            BookshelfFilterState(statusFilter = "finished", formatFilter = "EPUB", sortBy = "progress"),
            memberships,
        )
        assertEquals(listOf("b3"), finishedEpub.map { it.bookId })

        val groupTitle = filterAndSortBooks(
            books,
            BookshelfFilterState(statusFilter = "all", formatFilter = "ALL", groupId = "grp-novel", sortBy = "title"),
            memberships,
        )
        assertEquals(listOf("b1", "b2"), groupTitle.map { it.bookId })
    }

    @Test
    fun mergeBookGroups_and_zipPathValidation_workDeterministically() {
        val local = listOf(
            BookGroupRecord("g-1", "玄幻", 0, 100L, 200L, false),
            BookGroupRecord("g-2", "科幻", 1, 100L, 200L, false),
        )
        val remote = listOf(
            BookGroupRecord("g-1", "奇幻玄幻", 0, 100L, 500L, false),
            BookGroupRecord("g-2", "科幻", 1, 100L, 600L, true),
            BookGroupRecord("g-3", "历史", 2, 400L, 400L, false),
        )
        val merged = mergeBookGroups(local, remote)
        assertEquals(listOf("g-1", "g-2", "g-3"), merged.map { it.groupId })
        assertEquals("奇幻玄幻", merged.first { it.groupId == "g-1" }.name)
        assertTrue(merged.first { it.groupId == "g-2" }.deleted)

        assertTrue(validateBackupEntryPath("manifest.json"))
        assertTrue(validateBackupEntryPath("fonts/ariblk_01.ttf"))
        assertFalse(validateBackupEntryPath("../etc/passwd"))
        assertFalse(validateBackupEntryPath("fonts/../../evil.ttf"))
        assertFalse(validateBackupEntryPath("/abs/path.json"))
        assertFalse(validateBackupEntryPath("fonts/evil.sh"))
    }

    @Test
    fun backupCodec_roundTrip_preservesLocalFileUri_andMergesWithoutDataLoss() = runBlocking {
        val sourceStore = InMemoryPersistenceStore()
        sourceStore.books.upsertBook(
            PersistedBookRecord("remote-99", BookOriginType.LOCAL, BookFormat.EPUB, "龙族", "江南", "/other/dragon.epub", true, null, null, null, 12, 100L, 5000L, 0.65),
        )
        sourceStore.bookGroups.upsertGroup(BookGroupRecord("g-3", "历史", 0, 100L, 100L, false))
        sourceStore.bookGroups.setBookGroups("remote-99", listOf("g-3"))
        sourceStore.bookmarks.upsert(
            BookBookmarkRecord("bm-1", "remote-99", "fp_dragon", 2, "Ch2", 30, null, "书签1", 100L, 200L, false),
        )
        sourceStore.highlightNotes.upsert(
            HighlightNoteRecord("hl-1", "remote-99", "fp_dragon", 2, "Ch2", 0, 10, null, "引用", "批注", "blue", 100L, 200L, false),
        )
        sourceStore.readingStats.upsertSession(
            ReadingSessionRecord("s-backup", "remote-99", "fp_dragon", "龙族", "2026-11-28", 300, 1000L, 301000L, "harmony-1"),
        )
        sourceStore.settings.saveSettings(ReaderSettings(theme = "sepia", fontSizeSp = 22.0, dualColumnMode = "double", updatedAt = 5000L))

        val bundle = BackupArchiveCodec.buildBackupBundle(
            store = sourceStore,
            partialHashesByBookId = mapOf("remote-99" to "fp_dragon"),
            customFonts = listOf(BackupFontMetadata("ariblk", "ArialBlack", "ttf", 4L, 100L, "fonts/ariblk.ttf")),
            nowMs = 9000L,
            platform = "HARMONYOS",
        )
        val entries = BackupArchiveCodec.encodeBackupEntries(bundle, mapOf("fonts/ariblk.ttf" to byteArrayOf(0, 1, 0, 0)))
        val decoded = BackupArchiveCodec.decodeAndValidateBackupEntries(entries)

        val targetStore = InMemoryPersistenceStore()
        targetStore.books.upsertBook(
            PersistedBookRecord("local-1", BookOriginType.LOCAL, BookFormat.EPUB, "龙族", "江南", "/local/dragon.epub", true, null, null, null, 12, 50L, 1000L, 0.25),
        )
        targetStore.books.upsertBook(
            PersistedBookRecord("local-extra", BookOriginType.LOCAL, BookFormat.TXT, "本地新书", "作者", "/local/extra.txt", true, null, null, null, 5, 60L, 60L, 0.0),
        )
        targetStore.bookGroups.upsertGroup(BookGroupRecord("g-1", "玄幻", 0, 50L, 50L, false))
        targetStore.bookGroups.setBookGroups("local-1", listOf("g-1"))
        targetStore.settings.saveSettings(ReaderSettings(theme = "light", dualColumnMode = "single", updatedAt = 1000L))

        var restoredFontName = ""
        val summary = BackupArchiveCodec.restoreBackupIntoStore(
            store = targetStore,
            decoded = decoded,
            localPartialHashesByBookId = mapOf("local-1" to "fp_dragon"),
            isLocalFileValid = { it == "/local/dragon.epub" },
            onRestoreFont = { meta, _ ->
                restoredFontName = meta.displayName
                true
            },
        )

        assertEquals(1, summary.matchedBooks)
        assertEquals(0, summary.addedBooks)
        assertEquals(2, summary.mergedGroups)
        assertEquals(2, summary.mergedAnnotations)
        assertEquals(300, summary.addedDurationSec)
        assertEquals(1, summary.restoredFonts)
        assertEquals("ArialBlack", restoredFontName)

        val mergedBook = targetStore.books.getBook("local-1")!!
        assertEquals("/local/dragon.epub", mergedBook.localPath)
        assertEquals(0.65, mergedBook.progressRatio, 0.001)
        assertEquals(listOf("g-1", "g-3"), targetStore.bookGroups.listBookGroupIds("local-1"))
        assertTrue(targetStore.books.getBook("local-extra") != null)
        assertEquals("single", targetStore.settings.loadSettings().dualColumnMode)
        assertEquals("sepia", targetStore.settings.loadSettings().theme)
    }

    @Test
    fun backupProgressJson_roundTripRestoresExactLocatorAndRespectsLww() = runBlocking {
        val src = InMemoryPersistenceStore()
        src.books.upsertBook(
            PersistedBookRecord("remote-1", BookOriginType.LOCAL, BookFormat.TXT, "三体", "刘慈欣", "/src/santi.txt", true, null, null, null, 20, 100L, 5000L, 0.5),
        )
        src.progress.upsertProgress(
            PersistedProgressRecord(
                bookId = "remote-1",
                locatorJson = """{"format":"TXT","progressRatio":0.5,"chapterIndex":5,"charOffset":1234}""",
                updatedAt = 8000L,
                deviceId = "dev-src",
                pendingSync = false,
            ),
        )
        val bundle = BackupArchiveCodec.buildBackupBundle(
            store = src,
            partialHashesByBookId = mapOf("remote-1" to "fp_santi"),
            customFonts = emptyList(),
            nowMs = 9000L,
            platform = "ANDROID",
        )
        val entries = BackupArchiveCodec.encodeBackupEntries(bundle, emptyMap())
        assertTrue("progress.json must be exported", entries.containsKey("progress.json"))
        val decoded = BackupArchiveCodec.decodeAndValidateBackupEntries(entries)

        val dst = InMemoryPersistenceStore()
        dst.books.upsertBook(
            PersistedBookRecord("local-1", BookOriginType.LOCAL, BookFormat.TXT, "三体", "刘慈欣", "/dst/santi.txt", true, null, null, null, 20, 50L, 1000L, 0.1),
        )
        dst.progress.upsertProgress(
            PersistedProgressRecord(
                bookId = "local-1",
                locatorJson = """{"format":"TXT","progressRatio":0.1,"chapterIndex":1,"charOffset":20}""",
                updatedAt = 2000L,
                deviceId = "dev-dst",
                pendingSync = false,
            ),
        )
        BackupArchiveCodec.restoreBackupIntoStore(
            store = dst,
            decoded = decoded,
            localPartialHashesByBookId = mapOf("local-1" to "fp_santi"),
            isLocalFileValid = { true },
            onRestoreFont = { _, _ -> false },
        )
        val restored = requireNotNull(dst.progress.getProgress("local-1"))
        assertEquals(8000L, restored.updatedAt)
        assertTrue(restored.locatorJson.contains("1234"))
    }
}
