package com.omnireader.core.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
enum class BookFormat {
    TXT,
    EPUB,
    MOBI,
    AZW3,
    FB2,
    PDF,
    WEB,
}

fun BookFormat.isReflowableContainerFormat(): Boolean =
    this == BookFormat.EPUB || this == BookFormat.MOBI || this == BookFormat.AZW3 || this == BookFormat.FB2

@Serializable
enum class BookOriginType {
    LOCAL,
}

@Serializable
enum class SyncPlatform {
    ANDROID,
    HARMONYOS,
}

@Serializable
data class Locator(
    val format: BookFormat,
    val progressRatio: Double,
    val chapterIndex: Int? = null,
    val chapterTitle: String? = null,
    val charOffset: Int? = null,
    val anchorText: String? = null,
    val epubCfi: String? = null,
    val pageIndex: Int? = null,
    val scrollYRatio: Double? = null,
)

@Serializable
data class Book(
    val bookId: String,
    val format: BookFormat,
    val title: String,
    val author: String,
    val coverUri: String? = null,
    val sourceType: BookOriginType,
    val localPath: String? = null,
    val fileSize: Long? = null,
    val partialHash: String? = null,
    val charset: String? = null,
    val bookUrl: String? = null,
    val totalChapters: Int,
    val addedAt: Long,
    val lastReadAt: Long,
    val progressRatio: Double,
    val currentLocator: Locator? = null,
    val groupName: String? = null,
    val inBookshelf: Boolean = true,
    val isPinned: Boolean = false,
    val chapterRegexOverride: String? = null,
)

/**
 * Validates a user-provided TXT chapter splitting regex with length & ReDoS guards.
 * Returns trimmed pattern if safe and compilable, or null otherwise.
 */
fun validateCustomChapterRegex(pattern: String?): String? {
    val trimmed = pattern?.trim().orEmpty()
    if (trimmed.isEmpty() || trimmed.length > 160) return null
    // Guard against nested quantifiers & brace quantifiers causing catastrophic backtracking
    if (Regex("""\([^)]*(?:[+*]|\{\d*,\d*\})[^)]*\)(?:[+*]|\{\d*,\d*\})""").containsMatchIn(trimmed)) return null
    if (Regex("""\(\([^)]*(?:[+*]|\{\d*,\d*\})[^)]*\)\)(?:[+*]|\{\d*,\d*\})""").containsMatchIn(trimmed)) return null
    return runCatching {
        Regex(trimmed)
        trimmed
    }.getOrNull()
}

/**
 * Pure helper for editing local book metadata (title, author, cover URI).
 */
fun applyBookMetadataEdit(
    book: Book,
    newTitle: String,
    newAuthor: String,
    newCoverUri: String?,
): Book {
    val safeTitle = newTitle.trim().ifEmpty { book.title }
    val safeAuthor = newAuthor.trim().ifEmpty { "未知作者" }
    val safeCover = newCoverUri?.trim()?.ifEmpty { null }
    return book.copy(
        title = safeTitle,
        author = safeAuthor,
        coverUri = safeCover,
    )
}

/**
 * Pure GC helper for temporary trial-reading records (`inBookshelf == false`).
 * Strictly protects all `inBookshelf == true` books from eviction, and returns
 * trial records exceeding `maxAgeDays` or `maxTrialCount` (sorted newest first).
 */
fun pruneExpiredTrialBooks(
    books: List<Book>,
    nowMs: Long,
    maxAgeDays: Int = 30,
    maxTrialCount: Int = 50,
): List<Book> {
    val trials = books.filter { !it.inBookshelf }.sortedWith(
        compareByDescending<Book> { it.lastReadAt }
            .thenByDescending { it.addedAt }
            .thenBy { it.bookId },
    )
    if (trials.isEmpty()) return emptyList()
    val maxAgeMs = if (maxAgeDays > 0) maxAgeDays.toLong() * 86_400_000L else Long.MAX_VALUE
    val safeLimit = maxTrialCount.coerceAtLeast(0)
    val evicted = mutableListOf<Book>()
    for ((index, book) in trials.withIndex()) {
        val ageMs = (nowMs - book.lastReadAt).coerceAtLeast(0L)
        val expiredByAge = maxAgeDays > 0 && ageMs > maxAgeMs
        val exceededCount = index >= safeLimit
        if (expiredByAge || exceededCount) {
            evicted.add(book)
        }
    }
    return evicted
}

@Serializable
data class BookmarkRecord(
    val id: String,
    val createdAt: Long,
    val note: String? = null,
    val locator: Locator,
)

@Serializable
data class HighlightRecord(
    val id: String,
    val createdAt: Long,
    val color: String,
    val quote: String,
    val note: String? = null,
    val locator: Locator,
    val endLocator: Locator? = null,
)

@Serializable
data class SyncRecord(
    val schemaVersion: Int = 1,
    val bookId: String,
    val bookTitle: String,
    val bookAuthor: String,
    val format: BookFormat,
    val deviceId: String,
    val deviceName: String,
    val platform: SyncPlatform,
    val updatedAt: Long,
    val locator: Locator,
    val bookmarks: List<BookmarkRecord> = emptyList(),
    val highlights: List<HighlightRecord> = emptyList(),
)

object OmniJson {
    val instance: Json = Json {
        encodeDefaults = false
        explicitNulls = false
        ignoreUnknownKeys = false
    }
}
