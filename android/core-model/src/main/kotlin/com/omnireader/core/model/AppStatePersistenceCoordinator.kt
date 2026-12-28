package com.omnireader.core.model

import kotlinx.serialization.encodeToString

data class HydratedAppState(
    val books: List<Book>,
    val settings: ReaderSettings,
    val pendingSyncBookIds: Set<String>,
)

/**
 * Pure Kotlin coordinator orchestrating cold-start hydration, idempotent book/progress/annotation
 * persistence, settings clamping, and cascading book deletion.
 */
class AppStatePersistenceCoordinator(
    private val store: LocalPersistenceStore,
    private val cleanupHandler: BookFileCleanupHandler = NoOpBookFileCleanupHandler,
) {
    suspend fun hydrateColdStart(): HydratedAppState {
        val persistedBooks = store.books.getAllBooks()
        val progressByBook = store.progress.getAllProgress().associateBy { it.bookId }
        val pendingIds = progressByBook.values.filter { it.pendingSync }.map { it.bookId }.toSet()

        val hydratedBooks = persistedBooks.map { rec ->
            val prog = progressByBook[rec.bookId]
            val locator = prog?.let {
                runCatching { OmniJson.instance.decodeFromString<Locator>(it.locatorJson) }.getOrNull()
            }
            val derivedPartialHash = if (rec.bookId.startsWith("local:") && rec.bookId.length == 70) {
                val hex = rec.bookId.substring(6)
                if (hex.all { ch -> ch in '0'..'9' || ch in 'a'..'f' }) hex else null
            } else {
                null
            }
            Book(
                bookId = rec.bookId,
                format = rec.format,
                title = rec.title,
                author = rec.author,
                coverUri = rec.coverPath,
                sourceType = rec.sourceType,
                localPath = rec.localPath,
                partialHash = derivedPartialHash,
                bookUrl = rec.bookUrl,
                totalChapters = rec.totalChapters,
                addedAt = rec.addedAt,
                lastReadAt = maxOf(rec.lastOpenedAt, prog?.updatedAt ?: 0L),
                progressRatio = locator?.progressRatio ?: rec.progressRatio,
                currentLocator = locator,
                inBookshelf = rec.inBookshelf,
                isPinned = rec.isPinned,
                chapterRegexOverride = rec.chapterRegexOverride,
            )
        }.sortedByDescending { it.lastReadAt }

        val hydratedSettings = store.settings.loadSettings().clamped()
        return HydratedAppState(
            books = hydratedBooks,
            settings = hydratedSettings,
            pendingSyncBookIds = pendingIds,
        )
    }

    suspend fun upsertBook(
        book: Book,
        isManagedCopy: Boolean = false,
        allowClearMetadata: Boolean = false,
    ) {
        val existing = store.books.getBook(book.bookId)
        val record = PersistedBookRecord(
            bookId = book.bookId,
            sourceType = book.sourceType,
            format = book.format,
            title = book.title,
            author = book.author,
            localPath = book.localPath ?: existing?.localPath,
            isManagedCopy = isManagedCopy || (existing?.isManagedCopy == true),
            sourceUrl = existing?.sourceUrl,
            bookUrl = book.bookUrl ?: existing?.bookUrl,
            coverPath = if (allowClearMetadata) book.coverUri else (book.coverUri ?: existing?.coverPath),
            totalChapters = maxOf(book.totalChapters, existing?.totalChapters ?: 0),
            addedAt = existing?.addedAt ?: book.addedAt,
            lastOpenedAt = maxOf(book.lastReadAt, existing?.lastOpenedAt ?: 0L),
            progressRatio = book.currentLocator?.progressRatio ?: book.progressRatio,
            inBookshelf = book.inBookshelf || (existing?.inBookshelf == true),
            isPinned = book.isPinned,
            chapterRegexOverride = if (allowClearMetadata) {
                book.chapterRegexOverride
            } else {
                book.chapterRegexOverride ?: existing?.chapterRegexOverride
            },
        )
        store.books.upsertBook(record)
        val loc = book.currentLocator
        if (loc != null) {
            saveReadingProgress(book.bookId, loc, deviceId = "", updatedAt = book.lastReadAt, pendingSync = false)
        }
    }

    suspend fun saveReadingProgress(
        bookId: String,
        locator: Locator,
        deviceId: String = "",
        updatedAt: Long = System.currentTimeMillis(),
        pendingSync: Boolean = true,
    ) {
        val locatorJson = OmniJson.instance.encodeToString(locator)
        store.progress.upsertProgress(
            PersistedProgressRecord(
                bookId = bookId,
                locatorJson = locatorJson,
                updatedAt = updatedAt,
                deviceId = deviceId,
                pendingSync = pendingSync,
            ),
        )
        val existing = store.books.getBook(bookId)
        if (existing != null) {
            store.books.upsertBook(
                existing.copy(
                    lastOpenedAt = maxOf(existing.lastOpenedAt, updatedAt),
                    progressRatio = locator.progressRatio,
                ),
            )
        }
    }

    suspend fun loadReadingProgress(bookId: String): Locator? {
        val rec = store.progress.getProgress(bookId) ?: return null
        return runCatching { OmniJson.instance.decodeFromString<Locator>(rec.locatorJson) }.getOrNull()
    }

    suspend fun markProgressSynced(bookId: String) {
        store.progress.markSynced(bookId)
    }

    suspend fun saveAnnotation(record: PersistedAnnotationRecord) {
        store.annotations.upsertAnnotation(record)
    }

    suspend fun getAnnotations(bookId: String): List<PersistedAnnotationRecord> =
        store.annotations.getAnnotationsForBook(bookId)

    suspend fun loadBookmarks(bookId: String): List<BookBookmarkRecord> =
        store.bookmarks.listActiveByBookId(bookId)

    suspend fun upsertBookmark(record: BookBookmarkRecord) {
        store.bookmarks.upsert(record)
    }

    suspend fun deleteBookmark(id: String, updatedAt: Long = System.currentTimeMillis()) {
        store.bookmarks.softDelete(id, updatedAt)
    }

    suspend fun toggleBookmark(
        bookId: String,
        bookFingerprint: String,
        chapterIndex: Int,
        chapterTitle: String,
        charOffset: Int,
        cfi: String?,
        excerpt: String,
        pageStartCharOffset: Int = charOffset,
        pageEndCharOffset: Int = charOffset + 200,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean {
        val active = store.bookmarks.listActiveByBookId(bookId)
        val existingOnPage = active.firstOrNull { bm ->
            if (!cfi.isNullOrBlank() && !bm.cfi.isNullOrBlank()) {
                bm.chapterIndex == chapterIndex && bm.cfi == cfi
            } else {
                bm.chapterIndex == chapterIndex && bm.charOffset in pageStartCharOffset..pageEndCharOffset
            }
        }
        return if (existingOnPage != null) {
            store.bookmarks.softDelete(existingOnPage.id, nowMs)
            false
        } else {
            val id = "bm-${bookId.hashCode().toUInt()}-${chapterIndex}-$charOffset-$nowMs"
            store.bookmarks.upsert(
                BookBookmarkRecord(
                    id = id,
                    bookId = bookId,
                    bookFingerprint = bookFingerprint,
                    chapterIndex = chapterIndex,
                    chapterTitle = chapterTitle,
                    charOffset = charOffset.coerceAtLeast(0),
                    cfi = cfi,
                    excerpt = excerpt,
                    createdAt = nowMs,
                    updatedAt = nowMs,
                    deleted = false,
                ),
            )
            true
        }
    }

    suspend fun loadHighlights(bookId: String): List<HighlightNoteRecord> =
        store.highlightNotes.listActiveByBookId(bookId)

    suspend fun loadAllActiveHighlights(books: List<Book>): List<HighlightNoteRecord> {
        val all = mutableListOf<HighlightNoteRecord>()
        for (book in books) {
            all.addAll(store.highlightNotes.listActiveByBookId(book.bookId))
        }
        return all
    }

    suspend fun upsertHighlight(record: HighlightNoteRecord) {
        store.highlightNotes.upsert(record)
    }

    suspend fun updateHighlightNoteAndColor(
        id: String,
        noteText: String,
        color: String,
        updatedAt: Long = System.currentTimeMillis(),
        style: String? = null,
        tags: List<String>? = null,
    ) {
        store.highlightNotes.updateNoteAndColor(id, noteText, color, updatedAt, style, tags)
    }

    suspend fun deleteHighlight(id: String, updatedAt: Long = System.currentTimeMillis()) {
        store.highlightNotes.softDelete(id, updatedAt)
    }

    suspend fun exportAnnotationsMarkdown(bookTitle: String, bookId: String): String {
        val highlights = store.highlightNotes.listActiveByBookId(bookId)
        val bookmarks = store.bookmarks.listActiveByBookId(bookId)
        return formatAnnotationsMarkdown(bookTitle, highlights, bookmarks)
    }

    suspend fun listAllBookmarksForSync(bookId: String): List<BookBookmarkRecord> =
        store.bookmarks.listAllByBookId(bookId)

    suspend fun listAllHighlightNotesForSync(bookId: String): List<HighlightNoteRecord> =
        store.highlightNotes.listAllByBookId(bookId)

    suspend fun mergeRemoteBookmarks(bookId: String, remote: List<BookBookmarkRecord>): List<BookBookmarkRecord> {
        val local = store.bookmarks.listAllByBookId(bookId)
        val merged = mergeBookmarks(local, remote)
        for (item in merged) {
            store.bookmarks.upsert(item.copy(bookId = bookId))
        }
        return merged
    }

    suspend fun mergeRemoteHighlightNotes(bookId: String, remote: List<HighlightNoteRecord>): List<HighlightNoteRecord> {
        val local = store.highlightNotes.listAllByBookId(bookId)
        val merged = mergeHighlightNotes(local, remote)
        for (item in merged) {
            store.highlightNotes.upsert(item.copy(bookId = bookId))
        }
        return merged
    }

    suspend fun recordReadingSession(record: ReadingSessionRecord) {
        if (record.durationSec <= 0) return
        store.readingStats.upsertSession(record)
    }

    suspend fun listAllReadingSessions(): List<ReadingSessionRecord> =
        store.readingStats.listAllSessions()

    suspend fun mergeRemoteReadingSessions(remote: List<ReadingSessionRecord>): List<ReadingSessionRecord> {
        val local = store.readingStats.listAllSessions()
        val merged = mergeReadingSessions(local, remote)
        for (item in merged) {
            store.readingStats.upsertSession(item)
        }
        return merged
    }

    suspend fun getReadingStatsSnapshot(todayDateKey: String = epochMsToLocalDateKey(System.currentTimeMillis())): ReadingStatsSnapshot {
        val sessions = store.readingStats.listAllSessions()
        return computeReadingStatsSnapshot(sessions, todayDateKey)
    }

    suspend fun getBookTotalReadingSec(bookId: String, bookFingerprint: String = ""): Int =
        store.readingStats.getBookTotalDurationSec(bookId, bookFingerprint)

    suspend fun saveReaderSettings(settings: ReaderSettings): ReaderSettings {
        val clamped = settings.clamped()
        store.settings.saveSettings(clamped)
        return clamped
    }

    suspend fun loadReaderSettings(): ReaderSettings = store.settings.loadSettings().clamped()

    suspend fun listActiveBookGroups(): List<BookGroupRecord> =
        store.bookGroups.listActiveGroups()

    suspend fun upsertBookGroup(group: BookGroupRecord) {
        store.bookGroups.upsertGroup(group)
    }

    suspend fun deleteBookGroup(groupId: String, updatedAt: Long = System.currentTimeMillis()) {
        store.bookGroups.softDeleteGroup(groupId, updatedAt)
    }

    suspend fun listAllBookGroupMemberships(): Map<String, List<String>> =
        store.bookGroups.listAllBookGroupMemberships()

    suspend fun setBookGroups(bookId: String, groupIds: List<String>) {
        store.bookGroups.setBookGroups(bookId, groupIds)
    }

    suspend fun addBooksToGroup(bookIds: List<String>, groupId: String) {
        if (isReservedStatusGroupId(groupId)) {
            for (bookId in bookIds) {
                if (bookId.isBlank()) continue
                val existing = store.bookGroups.listBookGroupIds(bookId)
                val updated = existing.filterNot { isReservedStatusGroupId(it) } + groupId
                store.bookGroups.setBookGroups(bookId, updated)
            }
        } else {
            store.bookGroups.addBooksToGroup(bookIds, groupId)
        }
    }

    suspend fun listActiveReplaceRules(): List<ReplaceRuleRecord> =
        store.replaceRules.listActive()

    suspend fun upsertReplaceRule(rule: ReplaceRuleRecord) {
        store.replaceRules.upsert(rule)
    }

    suspend fun upsertReplaceRules(rules: List<ReplaceRuleRecord>) {
        store.replaceRules.upsertAll(rules)
    }

    suspend fun setReplaceRuleEnabled(id: String, enabled: Boolean, updatedAt: Long = System.currentTimeMillis()) {
        store.replaceRules.setEnabled(id, enabled, updatedAt)
    }

    suspend fun softDeleteReplaceRule(id: String, updatedAt: Long = System.currentTimeMillis()) {
        store.replaceRules.softDelete(id, updatedAt)
    }

    suspend fun isBookReplaceEnabled(bookId: String): Boolean =
        store.replaceRules.isBookReplaceEnabled(bookId)

    suspend fun setBookReplaceEnabled(bookId: String, enabled: Boolean) {
        store.replaceRules.setBookReplaceEnabled(bookId, enabled)
    }

    suspend fun listActiveCustomThemes(): List<CustomThemeRecord> =
        store.customThemes.listActive()

    suspend fun upsertCustomTheme(record: CustomThemeRecord) {
        store.customThemes.upsert(record)
    }

    suspend fun softDeleteCustomTheme(themeId: String, updatedAt: Long = System.currentTimeMillis()) {
        store.customThemes.softDelete(themeId, updatedAt)
    }

    /**
     * Cascading book deletion: removes bookshelf row, reading progress, annotations/highlights,
     * group memberships, and cleans up any managed sandbox copy & EPUB extracted cache.
     */
    suspend fun deleteBookCompletely(bookId: String): Boolean {
        val existing = store.books.getBook(bookId)
        store.annotations.deleteAnnotationsForBook(bookId)
        store.bookmarks.deleteByBookId(bookId)
        store.highlightNotes.deleteByBookId(bookId)
        store.progress.deleteProgress(bookId)
        store.bookGroups.removeBookMemberships(bookId)
        store.replaceRules.deleteBookReplacePref(bookId)
        store.books.deleteBook(bookId)
        cleanupHandler.cleanupBookFiles(
            bookId = bookId,
            localPath = existing?.localPath,
            isManagedCopy = existing?.isManagedCopy == true,
        )
        return existing != null
    }
}
