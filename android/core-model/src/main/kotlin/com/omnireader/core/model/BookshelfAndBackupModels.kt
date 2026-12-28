package com.omnireader.core.model

import kotlinx.serialization.Serializable
import java.text.Collator
import java.util.Locale

@Serializable
data class BookGroupRecord(
    val groupId: String,
    val name: String,
    val sortOrder: Int = 0,
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
    val deleted: Boolean = false,
)

@Serializable
data class BookshelfFilterState(
    val statusFilter: String = "all",
    val formatFilter: String = "ALL",
    val groupId: String? = null,
    val sortBy: String = "recent",
    val viewMode: String = "grid",
)

@Serializable
data class BackupFontFileEntry(
    val fontId: String,
    val archivePath: String,
    val format: String,
)

@Serializable
data class BackupCounts(
    val books: Int = 0,
    val groups: Int = 0,
    val bookmarks: Int = 0,
    val highlights: Int = 0,
    val sessions: Int = 0,
    val fonts: Int = 0,
)

@Serializable
data class LocalBackupManifest(
    val schemaVersion: Int = 1,
    val appFormat: String = "omni-reader-backup/v1",
    val exportedAt: Long = 0L,
    val platform: String = "ANDROID",
    val counts: BackupCounts = BackupCounts(),
    val fontFiles: List<BackupFontFileEntry> = emptyList(),
)

@Serializable
data class BackupBookItem(
    val bookId: String,
    val sourceType: BookOriginType = BookOriginType.LOCAL,
    val format: BookFormat = BookFormat.TXT,
    val title: String,
    val author: String = "",
    val localPath: String? = null,
    val isManagedCopy: Boolean = false,
    val sourceUrl: String? = null,
    val bookUrl: String? = null,
    val coverPath: String? = null,
    val totalChapters: Int = 0,
    val addedAt: Long = 0L,
    val lastOpenedAt: Long = 0L,
    val progressRatio: Double = 0.0,
    val partialHash: String = "",
    val groupIds: List<String> = emptyList(),
    val inBookshelf: Boolean = true,
    val isPinned: Boolean = false,
    val chapterRegexOverride: String? = null,
)

@Serializable
data class BackupFontMetadata(
    val fontId: String,
    val displayName: String,
    val format: String,
    val fileSizeBytes: Long = 0L,
    val importedAt: Long = 0L,
    val archivePath: String,
)

@Serializable
data class BackupBundlePayload(
    val manifest: LocalBackupManifest,
    val books: List<BackupBookItem> = emptyList(),
    val groups: List<BookGroupRecord> = emptyList(),
    val bookmarks: List<BookBookmarkRecord> = emptyList(),
    val highlights: List<HighlightNoteRecord> = emptyList(),
    val sessions: List<ReadingSessionRecord> = emptyList(),
    val readerSettings: ReaderSettings? = null,
    val customFonts: List<BackupFontMetadata> = emptyList(),
    val replaceRules: List<ReplaceRuleRecord> = emptyList(),
    val customThemes: List<CustomThemeRecord> = emptyList(),
    val progress: List<PersistedProgressRecord> = emptyList(),
)

data class BackupRestoreSummary(
    val matchedBooks: Int,
    val addedBooks: Int,
    val mergedGroups: Int,
    val mergedAnnotations: Int,
    val addedDurationSec: Int,
    val restoredFonts: Int,
)

interface BookGroupDao {
    suspend fun listAllGroups(): List<BookGroupRecord>
    suspend fun listActiveGroups(): List<BookGroupRecord>
    suspend fun upsertGroup(group: BookGroupRecord)
    suspend fun softDeleteGroup(groupId: String, updatedAt: Long)
    suspend fun listBookGroupIds(bookId: String): List<String>
    suspend fun listAllBookGroupMemberships(): Map<String, List<String>>
    suspend fun setBookGroups(bookId: String, groupIds: List<String>)
    suspend fun addBooksToGroup(bookIds: List<String>, groupId: String)
    suspend fun removeBookMemberships(bookId: String)
}

const val STATUS_GROUP_PREFIX = "__status__:"
const val STATUS_GROUP_READING = "${STATUS_GROUP_PREFIX}reading"
const val STATUS_GROUP_UNREAD = "${STATUS_GROUP_PREFIX}unread"
const val STATUS_GROUP_FINISHED = "${STATUS_GROUP_PREFIX}finished"

fun isReservedStatusGroupId(groupId: String): Boolean =
    groupId == STATUS_GROUP_READING ||
        groupId == STATUS_GROUP_UNREAD ||
        groupId == STATUS_GROUP_FINISHED

fun resolveBookEffectiveStatus(
    progressRatio: Double,
    bookGroupIds: List<String> = emptyList(),
): String = when {
    bookGroupIds.contains(STATUS_GROUP_FINISHED) -> "finished"
    bookGroupIds.contains(STATUS_GROUP_READING) -> "reading"
    bookGroupIds.contains(STATUS_GROUP_UNREAD) -> "unread"
    progressRatio >= 0.995 -> "finished"
    progressRatio > 0.0 -> "reading"
    else -> "unread"
}

fun filterAndSortBooks(
    books: List<PersistedBookRecord>,
    filterState: BookshelfFilterState,
    groupMembershipMap: Map<String, List<String>> = emptyMap(),
): List<PersistedBookRecord> {
    val filtered = books.filter { book ->
        val groups = groupMembershipMap[book.bookId].orEmpty()
        val effectiveStatus = resolveBookEffectiveStatus(book.progressRatio, groups)
        val statusOk = when (filterState.statusFilter) {
            "reading" -> effectiveStatus == "reading"
            "finished" -> effectiveStatus == "finished"
            "unread" -> effectiveStatus == "unread"
            else -> true
        }
        if (!statusOk) return@filter false
        val formatOk = filterState.formatFilter == "ALL" ||
            book.format.name.equals(filterState.formatFilter, ignoreCase = true)
        if (!formatOk) return@filter false
        val targetGroup = filterState.groupId
        if (!targetGroup.isNullOrBlank()) {
            if (!groups.contains(targetGroup)) return@filter false
        }
        true
    }
    val collator = Collator.getInstance(Locale.SIMPLIFIED_CHINESE)
    return filtered.sortedWith { a, b ->
        val pinCmp = b.isPinned.compareTo(a.isPinned)
        if (pinCmp != 0) return@sortedWith pinCmp
        val cmp = when (filterState.sortBy) {
            "added" -> b.addedAt.compareTo(a.addedAt)
            "title" -> collator.compare(a.title, b.title)
            "progress" -> b.progressRatio.compareTo(a.progressRatio)
            else -> b.lastOpenedAt.compareTo(a.lastOpenedAt)
        }
        if (cmp != 0) cmp else a.bookId.compareTo(b.bookId)
    }
}

fun mergeBookGroups(
    localGroups: List<BookGroupRecord>,
    remoteGroups: List<BookGroupRecord>,
): List<BookGroupRecord> {
    val byId = LinkedHashMap<String, BookGroupRecord>()
    fun upsert(item: BookGroupRecord) {
        if (item.groupId.isBlank()) return
        val existing = byId[item.groupId]
        if (existing == null) {
            byId[item.groupId] = item
        } else if (item.updatedAt > existing.updatedAt) {
            byId[item.groupId] = item
        } else if (item.updatedAt == existing.updatedAt && item.deleted && !existing.deleted) {
            byId[item.groupId] = item
        }
    }
    localGroups.forEach(::upsert)
    remoteGroups.forEach(::upsert)
    return byId.values.sortedWith(compareBy<BookGroupRecord> { it.sortOrder }.thenBy { it.groupId })
}

private val BACKUP_ALLOWED_ROOT_JSON = setOf(
    "manifest.json",
    "books.json",
    "groups.json",
    "bookmarks.json",
    "highlight_notes.json",
    "reading_sessions.json",
    "reader_settings.json",
    "custom_fonts.json",
    "replace_rules.json",
    "custom_themes.json",
    "progress.json",
)

private val BACKUP_FONT_ENTRY_REGEX = Regex("^fonts/[a-zA-Z0-9_-]{1,64}\\.(ttf|otf)$", RegexOption.IGNORE_CASE)

fun validateBackupEntryPath(entryPath: String): Boolean {
    if (entryPath.isEmpty() || entryPath.length > 200) return false
    if (entryPath.startsWith("/") || entryPath.startsWith("\\") ||
        entryPath.contains("\\") || entryPath.contains("..") || entryPath.contains('\u0000')
    ) {
        return false
    }
    if (entryPath in BACKUP_ALLOWED_ROOT_JSON) return true
    return BACKUP_FONT_ENTRY_REGEX.matches(entryPath)
}
