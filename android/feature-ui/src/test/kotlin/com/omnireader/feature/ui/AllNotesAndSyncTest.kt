package com.omnireader.feature.ui

import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.BackupArchiveCodec
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.DecodedBackupArchive
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.InMemoryPersistenceStore
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.PersistedBookRecord
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingTimerTracker
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.groupAndFilterAllNotes
import com.omnireader.core.model.mergeBookGroups
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AllNotesAndSyncTest {

    @Test
    fun benchmarkUpgrade_readingTimer180sIdleAndBackgroundFlushNoWakeup() {
        var now = 1_000_000L
        val flushed = mutableListOf<ReadingSessionRecord>()
        val tracker = ReadingTimerTracker(
            clockMs = { now },
            dateKeyProvider = { "2026-12-10" },
            onFlush = { flushed.add(it) },
        )
        tracker.startSession("book-1", "fp-1", "三体", "dev-1")
        now += 30_000L
        tracker.onBackground()
        assertTrue(tracker.isBackgroundedNow())

        // Stale background flush calling onUserInteraction must NOT wake up timer
        now += 120_000L
        tracker.onUserInteraction()
        assertTrue(tracker.isBackgroundedNow())
        assertEquals(30, flushed.last().durationSec)

        // Foreground resumes, then 300s idle caps active increment at 180s
        tracker.onForeground()
        assertFalse(tracker.isBackgroundedNow())
        now += 300_000L
        tracker.onUserInteraction()
        val afterIdle = tracker.flushIfNeeded(force = true)
        assertEquals(210, afterIdle?.durationSec)
    }

    @Test
    fun p0_backupBookItemPreservesInBookshelf_andLegacyDefaultsTrue() = runBlocking {
        val store1 = InMemoryPersistenceStore()
        val trialRec = PersistedBookRecord(
            bookId = "web:trial_bk",
            sourceType = BookOriginType.LOCAL,
            format = BookFormat.WEB,
            title = "试读书",
            author = "作者",
            addedAt = 1000L,
            lastOpenedAt = 1000L,
            inBookshelf = false,
        )
        store1.books.upsertBook(trialRec)
        val bundle = BackupArchiveCodec.buildBackupBundle(
            store = store1,
            nowMs = 1000L,
        )
        assertFalse(bundle.books.first().inBookshelf)

        val store2 = InMemoryPersistenceStore()
        BackupArchiveCodec.restoreBackupIntoStore(
            store2,
            DecodedBackupArchive(
                bundle = bundle,
                fontBytesByPath = emptyMap(),
            ),
        )
        assertFalse(store2.books.getBook("web:trial_bk")!!.inBookshelf)

        val legacyItemJson = """{"bookId":"local:old","title":"老书"}"""
        val decodedLegacy = OmniJson.instance.decodeFromString<com.omnireader.core.model.BackupBookItem>(legacyItemJson)
        assertTrue(decodedLegacy.inBookshelf)
    }

    @Test
    fun p1a_webDavGroupsAndReplaceRulesMerge_andSilentAutoSyncThrottleAndSingleFlight() = runBlocking {
        // 1. BookGroups and ReplaceRules deterministic merge
        val g1 = BookGroupRecord(groupId = "g1", name = "玄幻", sortOrder = 0, deleted = false, updatedAt = 1000L)
        val g2 = BookGroupRecord(groupId = "g1", name = "玄幻精选", sortOrder = 0, deleted = false, updatedAt = 2000L)
        val mergedGroups = mergeBookGroups(listOf(g1), listOf(g2))
        assertEquals("玄幻精选", mergedGroups.single().name)

        val rLocal = ReplaceRuleRecord(id = "r1", name = "规则1", pattern = "a", updatedAt = 3000L)
        val rRemote = ReplaceRuleRecord(id = "r1", name = "规则1旧", pattern = "b", updatedAt = 1000L)
        val mergedRules = ReplaceRuleEngine.mergeReplaceRules(listOf(rLocal), listOf(rRemote))
        assertEquals("规则1", mergedRules.single().name)

        // 3. Silent auto-sync 5-min throttle & single-flight
        val coord = com.omnireader.core.sync.SyncCoordinator(null)
        var calls = 0
        assertTrue(coord.triggerSilentAutoSyncIfEligible(nowMs = 1_000_000L) {
            calls++
            true
        })
        assertEquals(1, calls)
        // Within 5 min -> throttled
        assertFalse(coord.triggerSilentAutoSyncIfEligible(nowMs = 1_100_000L) {
            calls++
            true
        })
        assertEquals(1, calls)
        // After 5 min -> executes again
        assertTrue(coord.triggerSilentAutoSyncIfEligible(nowMs = 1_305_000L) {
            calls++
            true
        })
        assertEquals(2, calls)
    }

    @Test
    fun p1b_allNotesGroupFilterEditAndDelete_worksAcrossBooks() = runBlocking {
        val store = InMemoryPersistenceStore()
        val coordinator = AppStatePersistenceCoordinator(store)
        val b1 = Book(
            bookId = "b1",
            format = BookFormat.TXT,
            title = "三体",
            author = "刘慈欣",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 10,
            addedAt = 100L,
            lastReadAt = 100L,
            progressRatio = 0.2,
        )
        val b2 = Book(
            bookId = "b2",
            format = BookFormat.EPUB,
            title = "明朝那些事儿",
            author = "当年明月",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 20,
            addedAt = 200L,
            lastReadAt = 200L,
            progressRatio = 0.5,
        )
        coordinator.upsertBook(b1)
        coordinator.upsertBook(b2)

        coordinator.upsertHighlight(
            HighlightNoteRecord(
                id = "n1",
                bookId = "b1",
                bookFingerprint = "fp1",
                chapterIndex = 1,
                chapterTitle = "第一章 科学边界",
                startCharOffset = 10,
                endCharOffset = 30,
                quoteText = "物理学从来就没有存在过",
                noteText = "震撼开篇",
                color = "yellow",
                createdAt = 1000L,
                updatedAt = 1000L,
            ),
        )
        coordinator.upsertHighlight(
            HighlightNoteRecord(
                id = "n2",
                bookId = "b2",
                bookFingerprint = "fp2",
                chapterIndex = 3,
                chapterTitle = "第三章 洪武大帝",
                startCharOffset = 40,
                endCharOffset = 80,
                quoteText = "成功只有一个，就是按照自己的方式去度过人生",
                noteText = "经典总结",
                color = "blue",
                createdAt = 2000L,
                updatedAt = 3000L,
            ),
        )
        coordinator.upsertHighlight(
            HighlightNoteRecord(
                id = "n_del",
                bookId = "b1",
                bookFingerprint = "fp1",
                chapterIndex = 2,
                chapterTitle = "第二章",
                startCharOffset = 0,
                endCharOffset = 5,
                quoteText = "已删除划线",
                noteText = "",
                color = "pink",
                createdAt = 5000L,
                updatedAt = 5000L,
                deleted = true,
            ),
        )

        val allActive = coordinator.loadAllActiveHighlights(listOf(b1, b2))
        assertEquals(2, allActive.size)

        // Groups ordered by latest updatedAt descending: b2 (3000) before b1 (1000)
        val grouped = groupAndFilterAllNotes(allActive, listOf(b1, b2))
        assertEquals(2, grouped.size)
        assertEquals("b2", grouped[0].bookId)
        assertEquals("b1", grouped[1].bookId)

        // Color filter
        val blueOnly = groupAndFilterAllNotes(allActive, listOf(b1, b2), filterColor = "blue")
        assertEquals(1, blueOnly.size)
        assertEquals("n2", blueOnly[0].notes[0].id)

        // Keyword search across bookTitle / quote / note
        val byBookTitle = groupAndFilterAllNotes(allActive, listOf(b1, b2), keyword = "三体")
        assertEquals(1, byBookTitle.size)
        assertEquals("n1", byBookTitle[0].notes[0].id)
        val byNote = groupAndFilterAllNotes(allActive, listOf(b1, b2), keyword = "经典总结")
        assertEquals(1, byNote.size)
        assertEquals("n2", byNote[0].notes[0].id)

        // In-place edit note & color, then soft delete
        coordinator.updateHighlightNoteAndColor("n1", "修改后的想法", "green", updatedAt = 4000L)
        val afterEdit = groupAndFilterAllNotes(
            coordinator.loadAllActiveHighlights(listOf(b1, b2)),
            listOf(b1, b2),
            filterColor = "green",
        )
        assertEquals(1, afterEdit.size)
        assertEquals("修改后的想法", afterEdit[0].notes[0].noteText)

        coordinator.deleteHighlight("n1", updatedAt = 4500L)
        val afterDel = groupAndFilterAllNotes(
            coordinator.loadAllActiveHighlights(listOf(b1, b2)),
            listOf(b1, b2),
        )
        assertEquals(1, afterDel.size)
        assertEquals("b2", afterDel[0].bookId)
    }

    @Test
    fun phase3_legacyBackupAndSettingsMissingNewFields_deserializeAndMigrateWithoutDataLoss() = runBlocking {
        // Legacy archive entries missing inBookshelf, isPinned, preloadChapterCount
        val legacyEntries = linkedMapOf<String, ByteArray>(
            "manifest.json" to """{"schemaVersion":1,"appFormat":"omni-reader-backup/v1","exportedAt":1730000000000,"platform":"ANDROID"}""".toByteArray(Charsets.UTF_8),
            "books.json" to """[{"bookId":"local:legacy_1","sourceType":"LOCAL","format":"TXT","title":"老版本本地书","author":"旧作者","addedAt":1000,"lastOpenedAt":2000,"progressRatio":0.4}]""".toByteArray(Charsets.UTF_8),
            "reader_settings.json" to """{"schemaVersion":1,"theme":"sepia","fontSizeSp":18.0,"lineHeightMultiplier":1.7,"letterSpacingEm":0.02,"paragraphSpacingDp":10.0,"pageTurnMode":"slide","dualColumnMode":"auto","ttsSpeechRate":1.0}""".toByteArray(Charsets.UTF_8),
        )
        val decodedLegacy = BackupArchiveCodec.decodeAndValidateBackupEntries(legacyEntries)
        assertEquals(1, decodedLegacy.bundle.books.size)
        assertTrue(decodedLegacy.bundle.books.first().inBookshelf)
        assertFalse(decodedLegacy.bundle.books.first().isPinned)
        assertEquals(5, decodedLegacy.bundle.readerSettings!!.clamped().preloadChapterCount)

        // Restore into an already-upgraded store containing pinned book, trial book, and preloadChapterCount=9
        val store = InMemoryPersistenceStore()
        store.books.upsertBook(
            PersistedBookRecord(
                bookId = "local:upgraded_pinned",
                sourceType = BookOriginType.LOCAL,
                format = BookFormat.TXT,
                title = "新版置顶书籍",
                author = "作者X",
                addedAt = 5000L,
                lastOpenedAt = 6000L,
                progressRatio = 0.75,
                inBookshelf = true,
                isPinned = true,
            ),
        )
        store.books.upsertBook(
            PersistedBookRecord(
                bookId = "local:upgraded_trial",
                sourceType = BookOriginType.LOCAL,
                format = BookFormat.TXT,
                title = "新版试读书",
                author = "作者Y",
                addedAt = 5500L,
                lastOpenedAt = 5500L,
                progressRatio = 0.1,
                inBookshelf = false,
                isPinned = false,
            ),
        )
        store.settings.saveSettings(ReaderSettings(preloadChapterCount = 9, updatedAt = 9000L))

        val summary = BackupArchiveCodec.restoreBackupIntoStore(store, decodedLegacy)
        assertEquals(1, summary.addedBooks)

        // Legacy imported book defaults cleanly without clobbering existing upgraded fields
        val importedLegacy = store.books.getBook("local:legacy_1")!!
        assertTrue(importedLegacy.inBookshelf)
        assertFalse(importedLegacy.isPinned)

        val preservedPinned = store.books.getBook("local:upgraded_pinned")!!
        assertTrue(preservedPinned.isPinned)
        assertTrue(preservedPinned.inBookshelf)

        val preservedTrial = store.books.getBook("local:upgraded_trial")!!
        assertFalse(preservedTrial.inBookshelf)

        // Round-trip re-export preserves all upgraded fields together with migrated legacy record
        val reExportedBundle = BackupArchiveCodec.buildBackupBundle(store = store, nowMs = 10_000L)
        val reDecoded = BackupArchiveCodec.decodeAndValidateBackupEntries(
            BackupArchiveCodec.encodeBackupEntries(reExportedBundle),
        )
        assertEquals(3, reDecoded.bundle.books.size)
        assertTrue(reDecoded.bundle.books.first { it.bookId == "local:upgraded_pinned" }.isPinned)
        assertFalse(reDecoded.bundle.books.first { it.bookId == "local:upgraded_trial" }.inBookshelf)
        assertEquals(9, reDecoded.bundle.readerSettings!!.preloadChapterCount)
    }

    @Test
    fun backupRestore_prefersBackupChapterRegexOverrideOverLocalRecord() = runBlocking {
        val store = InMemoryPersistenceStore()
        store.books.upsertBook(
            PersistedBookRecord(
                bookId = "local:regex_book",
                sourceType = BookOriginType.LOCAL,
                format = BookFormat.TXT,
                title = "正则测试书",
                author = "作者",
                localPath = "/tmp/regex.txt",
                isManagedCopy = true,
                totalChapters = 10,
                addedAt = 1000L,
                lastOpenedAt = 2000L,
                progressRatio = 0.2,
                inBookshelf = true,
                isPinned = false,
                chapterRegexOverride = "^OLD_REGEX$",
            ),
        )

        val backupStore = InMemoryPersistenceStore()
        backupStore.books.upsertBook(
            PersistedBookRecord(
                bookId = "local:regex_book",
                sourceType = BookOriginType.LOCAL,
                format = BookFormat.TXT,
                title = "正则测试书",
                author = "作者",
                localPath = "/tmp/regex.txt",
                isManagedCopy = true,
                totalChapters = 10,
                addedAt = 1000L,
                lastOpenedAt = 3000L,
                progressRatio = 0.5,
                inBookshelf = true,
                isPinned = true,
                chapterRegexOverride = "^第[0-9]+回",
            ),
        )

        val bundle = BackupArchiveCodec.buildBackupBundle(store = backupStore, nowMs = 5000L)
        val decoded = BackupArchiveCodec.decodeAndValidateBackupEntries(
            BackupArchiveCodec.encodeBackupEntries(bundle),
        )
        BackupArchiveCodec.restoreBackupIntoStore(store = store, decoded = decoded)

        val restored = store.books.getBook("local:regex_book")
        assertTrue(restored != null)
        assertEquals("^第[0-9]+回", restored?.chapterRegexOverride)
        assertEquals(true, restored?.isPinned)
    }
}
