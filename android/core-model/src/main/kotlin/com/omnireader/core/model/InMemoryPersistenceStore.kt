package com.omnireader.core.model

/**
 * In-memory [LocalPersistenceStore] backing deterministic offline JVM unit tests.
 */
class InMemoryPersistenceStore : LocalPersistenceStore {
    private val bookMap = linkedMapOf<String, PersistedBookRecord>()
    private val progressMap = linkedMapOf<String, PersistedProgressRecord>()
    private val annotationMap = linkedMapOf<String, PersistedAnnotationRecord>()
    private val bookmarkMap = linkedMapOf<String, BookBookmarkRecord>()
    private val highlightNoteMap = linkedMapOf<String, HighlightNoteRecord>()
    private val sessionMap = linkedMapOf<String, ReadingSessionRecord>()
    private val groupMap = linkedMapOf<String, BookGroupRecord>()
    private val membershipMap = linkedMapOf<String, MutableSet<String>>()
    private val opdsCatalogMap = linkedMapOf<String, OpdsCatalogConfig>()
    private val replaceRuleMap = linkedMapOf<String, ReplaceRuleRecord>()
    private val bookReplacePrefMap = linkedMapOf<String, Boolean>()
    private val customThemeMap = linkedMapOf<String, CustomThemeRecord>()
    private var currentSettings: ReaderSettings = ReaderSettings()

    override val books: BookDao = object : BookDao {
        override suspend fun getAllBooks(): List<PersistedBookRecord> =
            bookMap.values.sortedByDescending { it.lastOpenedAt }

        override suspend fun getBook(bookId: String): PersistedBookRecord? = bookMap[bookId]

        override suspend fun upsertBook(record: PersistedBookRecord) {
            bookMap[record.bookId] = record
        }

        override suspend fun deleteBook(bookId: String) {
            bookMap.remove(bookId)
        }
    }

    override val progress: ProgressDao = object : ProgressDao {
        override suspend fun getProgress(bookId: String): PersistedProgressRecord? = progressMap[bookId]

        override suspend fun getAllProgress(): List<PersistedProgressRecord> = progressMap.values.toList()

        override suspend fun upsertProgress(record: PersistedProgressRecord) {
            progressMap[record.bookId] = record
        }

        override suspend fun markSynced(bookId: String) {
            val existing = progressMap[bookId] ?: return
            progressMap[bookId] = existing.copy(pendingSync = false)
        }

        override suspend fun deleteProgress(bookId: String) {
            progressMap.remove(bookId)
        }
    }

    override val annotations: AnnotationDao = object : AnnotationDao {
        override suspend fun getAnnotationsForBook(bookId: String): List<PersistedAnnotationRecord> =
            annotationMap.values.filter { it.bookId == bookId }.sortedBy { it.createdAt }

        override suspend fun upsertAnnotation(record: PersistedAnnotationRecord) {
            annotationMap[record.id] = record
        }

        override suspend fun deleteAnnotation(id: String) {
            annotationMap.remove(id)
        }

        override suspend fun deleteAnnotationsForBook(bookId: String) {
            annotationMap.entries.removeAll { it.value.bookId == bookId }
        }
    }

    override val bookmarks: BookmarkDao = object : BookmarkDao {
        override suspend fun upsert(record: BookBookmarkRecord) {
            bookmarkMap[record.id] = record
        }

        override suspend fun listActiveByBookId(bookId: String): List<BookBookmarkRecord> =
            bookmarkMap.values
                .filter { it.bookId == bookId && !it.deleted }
                .sortedWith(compareBy<BookBookmarkRecord>({ it.chapterIndex }, { it.charOffset }, { -it.createdAt }))

        override suspend fun listAllByBookId(bookId: String): List<BookBookmarkRecord> =
            bookmarkMap.values
                .filter { it.bookId == bookId }
                .sortedWith(compareBy<BookBookmarkRecord>({ it.chapterIndex }, { it.charOffset }, { -it.createdAt }))

        override suspend fun softDelete(id: String, updatedAt: Long) {
            val existing = bookmarkMap[id] ?: return
            bookmarkMap[id] = existing.copy(deleted = true, updatedAt = updatedAt)
        }

        override suspend fun deleteByBookId(bookId: String) {
            bookmarkMap.entries.removeAll { it.value.bookId == bookId }
        }
    }

    override val highlightNotes: HighlightNoteDao = object : HighlightNoteDao {
        override suspend fun upsert(record: HighlightNoteRecord) {
            highlightNoteMap[record.id] = record.copy(
                color = AnnotationColor.fromWireValue(record.color).wireValue,
                style = HighlightStyle.fromWireValue(record.style).wireValue,
                tags = normalizeHighlightTags(record.tags),
            )
        }

        override suspend fun listActiveByBookId(bookId: String): List<HighlightNoteRecord> =
            highlightNoteMap.values
                .filter { it.bookId == bookId && !it.deleted }
                .sortedWith(compareBy<HighlightNoteRecord>({ it.chapterIndex }, { it.startCharOffset }, { it.createdAt }))

        override suspend fun listAllByBookId(bookId: String): List<HighlightNoteRecord> =
            highlightNoteMap.values
                .filter { it.bookId == bookId }
                .sortedWith(compareBy<HighlightNoteRecord>({ it.chapterIndex }, { it.startCharOffset }, { it.createdAt }))

        override suspend fun updateNoteAndColor(
            id: String,
            noteText: String,
            color: String,
            updatedAt: Long,
            style: String?,
            tags: List<String>?,
        ) {
            val existing = highlightNoteMap[id] ?: return
            highlightNoteMap[id] = existing.copy(
                noteText = noteText,
                color = AnnotationColor.fromWireValue(color).wireValue,
                style = if (style != null) HighlightStyle.fromWireValue(style).wireValue else existing.style,
                tags = if (tags != null) normalizeHighlightTags(tags) else existing.tags,
                updatedAt = updatedAt,
            )
        }

        override suspend fun softDelete(id: String, updatedAt: Long) {
            val existing = highlightNoteMap[id] ?: return
            highlightNoteMap[id] = existing.copy(deleted = true, updatedAt = updatedAt)
        }

        override suspend fun deleteByBookId(bookId: String) {
            highlightNoteMap.entries.removeAll { it.value.bookId == bookId }
        }
    }

    override val readingStats: ReadingStatsDao = object : ReadingStatsDao {
        override suspend fun upsertSession(record: ReadingSessionRecord) {
            val prev = sessionMap[record.sessionId]
            sessionMap[record.sessionId] = if (prev == null) {
                record
            } else {
                prev.copy(
                    durationSec = maxOf(prev.durationSec, record.durationSec),
                    endedAt = maxOf(prev.endedAt, record.endedAt),
                    bookTitle = record.bookTitle.ifBlank { prev.bookTitle },
                    bookFingerprint = record.bookFingerprint.ifBlank { prev.bookFingerprint },
                )
            }
        }

        override suspend fun listAllSessions(): List<ReadingSessionRecord> =
            sessionMap.values.sortedWith(compareBy<ReadingSessionRecord>({ it.startedAt }, { it.sessionId }))

        override suspend fun listSessionsByDateRange(startDateKey: String, endDateKey: String): List<ReadingSessionRecord> =
            sessionMap.values
                .filter { it.dateKey >= startDateKey && it.dateKey <= endDateKey }
                .sortedWith(compareBy<ReadingSessionRecord>({ it.startedAt }, { it.sessionId }))

        override suspend fun getBookTotalDurationSec(bookId: String, bookFingerprint: String): Int =
            sessionMap.values
                .filter {
                    it.bookId == bookId || (bookFingerprint.isNotBlank() && it.bookFingerprint == bookFingerprint)
                }
                .sumOf { it.durationSec }

        override suspend fun deleteByBookId(bookId: String) {
            sessionMap.entries.removeAll { it.value.bookId == bookId }
        }
    }

    override val bookGroups: BookGroupDao = object : BookGroupDao {
        override suspend fun listAllGroups(): List<BookGroupRecord> =
            groupMap.values.sortedWith(compareBy<BookGroupRecord> { it.sortOrder }.thenBy { it.groupId })

        override suspend fun listActiveGroups(): List<BookGroupRecord> =
            groupMap.values.filter { !it.deleted }.sortedWith(compareBy<BookGroupRecord> { it.sortOrder }.thenBy { it.groupId })

        override suspend fun upsertGroup(group: BookGroupRecord) {
            groupMap[group.groupId] = group
        }

        override suspend fun softDeleteGroup(groupId: String, updatedAt: Long) {
            val existing = groupMap[groupId] ?: return
            groupMap[groupId] = existing.copy(deleted = true, updatedAt = updatedAt)
            membershipMap.values.forEach { it.remove(groupId) }
        }

        override suspend fun listBookGroupIds(bookId: String): List<String> =
            membershipMap[bookId]?.toList()?.sorted() ?: emptyList()

        override suspend fun listAllBookGroupMemberships(): Map<String, List<String>> =
            membershipMap.mapValues { (_, set) -> set.toList().sorted() }

        override suspend fun setBookGroups(bookId: String, groupIds: List<String>) {
            if (groupIds.isEmpty()) membershipMap.remove(bookId)
            else membershipMap[bookId] = groupIds.toMutableSet()
        }

        override suspend fun addBooksToGroup(bookIds: List<String>, groupId: String) {
            for (bid in bookIds) {
                membershipMap.getOrPut(bid) { linkedSetOf() }.add(groupId)
            }
        }

        override suspend fun removeBookMemberships(bookId: String) {
            membershipMap.remove(bookId)
        }
    }

    override val opdsCatalogs: OpdsCatalogDao = object : OpdsCatalogDao {
        override suspend fun listAll(): List<OpdsCatalogConfig> =
            opdsCatalogMap.values.sortedByDescending { it.updatedAt }

        override suspend fun getById(catalogId: String): OpdsCatalogConfig? = opdsCatalogMap[catalogId]

        override suspend fun upsert(catalog: OpdsCatalogConfig) {
            opdsCatalogMap[catalog.catalogId] = catalog
        }

        override suspend fun deleteById(catalogId: String) {
            opdsCatalogMap.remove(catalogId)
        }
    }

    override val replaceRules: ReplaceRuleDao = object : ReplaceRuleDao {
        override suspend fun listAll(): List<ReplaceRuleRecord> =
            replaceRuleMap.values.sortedWith(compareBy<ReplaceRuleRecord>({ it.sortOrder }, { it.id }))

        override suspend fun listActive(): List<ReplaceRuleRecord> =
            replaceRuleMap.values.filter { !it.deleted }.sortedWith(compareBy<ReplaceRuleRecord>({ it.sortOrder }, { it.id }))

        override suspend fun upsert(rule: ReplaceRuleRecord) {
            replaceRuleMap[rule.id] = rule
        }

        override suspend fun upsertAll(rules: List<ReplaceRuleRecord>) {
            for (r in rules) {
                replaceRuleMap[r.id] = r
            }
        }

        override suspend fun setEnabled(id: String, enabled: Boolean, updatedAt: Long) {
            val existing = replaceRuleMap[id] ?: return
            replaceRuleMap[id] = existing.copy(enabled = enabled, updatedAt = updatedAt)
        }

        override suspend fun softDelete(id: String, updatedAt: Long) {
            val existing = replaceRuleMap[id] ?: return
            replaceRuleMap[id] = existing.copy(deleted = true, updatedAt = updatedAt)
        }

        override suspend fun isBookReplaceEnabled(bookId: String): Boolean =
            bookReplacePrefMap[bookId] ?: true

        override suspend fun setBookReplaceEnabled(bookId: String, enabled: Boolean) {
            bookReplacePrefMap[bookId] = enabled
        }

        override suspend fun deleteBookReplacePref(bookId: String) {
            bookReplacePrefMap.remove(bookId)
        }
    }

    override val customThemes: CustomThemeDao = object : CustomThemeDao {
        override suspend fun listAll(): List<CustomThemeRecord> =
            customThemeMap.values.sortedWith(compareBy<CustomThemeRecord>({ it.createdAt }, { it.themeId }))

        override suspend fun listActive(): List<CustomThemeRecord> =
            customThemeMap.values.filter { !it.deleted }.sortedWith(compareBy<CustomThemeRecord>({ it.createdAt }, { it.themeId }))

        override suspend fun getById(themeId: String): CustomThemeRecord? = customThemeMap[themeId]

        override suspend fun upsert(record: CustomThemeRecord) {
            customThemeMap[record.themeId] = record
        }

        override suspend fun upsertAll(records: List<CustomThemeRecord>) {
            for (r in records) {
                customThemeMap[r.themeId] = r
            }
        }

        override suspend fun softDelete(themeId: String, updatedAt: Long) {
            val existing = customThemeMap[themeId] ?: return
            customThemeMap[themeId] = existing.copy(deleted = true, updatedAt = updatedAt)
        }
    }

    override val settings: ReaderSettingsStore = object : ReaderSettingsStore {
        override suspend fun loadSettings(): ReaderSettings = currentSettings.clamped()

        override suspend fun saveSettings(settings: ReaderSettings) {
            currentSettings = settings.clamped()
        }
    }
}
