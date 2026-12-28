package com.omnireader.feature.ui

import com.omnireader.core.model.Book
import com.omnireader.core.model.Locator
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.max

/**
 * Single reactive source of truth for the Android bookshelf.
 * Every import, progress update, or deletion produces a new immutable List<Book>
 * sorted descending by most recent activity (`max(lastReadAt, addedAt)`),
 * ensuring Compose recomposes immediately without app restart.
 */
class BookshelfStateHolder(
    private val defaultBooks: List<Book> = emptyList(),
) {
    private val deletedBookIds = mutableSetOf<String>()
    private val bookMap = linkedMapOf<String, Book>()
    private val latestLocators = mutableMapOf<String, Locator>()

    private val _books = MutableStateFlow<List<Book>>(emptyList())
    val books: StateFlow<List<Book>> = _books.asStateFlow()

    init {
        for (book in defaultBooks) {
            bookMap[book.bookId] = book
            book.currentLocator?.let { latestLocators[book.bookId] = it }
        }
        emitSortedSnapshot()
    }

    fun hydrateFromPersistence(persistedBooks: List<Book>) {
        for (book in persistedBooks) {
            if (book.bookId in deletedBookIds) continue
            val existing = bookMap[book.bookId]
            val merged = if (existing != null && existing.lastReadAt > book.lastReadAt && existing.localPath != null) {
                existing
            } else {
                book
            }
            bookMap[book.bookId] = merged
            merged.currentLocator?.let { latestLocators[book.bookId] = it }
        }
        emitSortedSnapshot()
    }

    fun addOrUpdateImportedBooks(
        imported: List<Book>,
        nowMs: Long = System.currentTimeMillis(),
    ): List<Book> {
        if (imported.isEmpty()) return emptyList()
        var tick = nowMs
        val mergedResults = mutableListOf<Book>()
        // Reverse iterate so the first item in `imported` gets the newest timestamp and sits at index 0
        for (book in imported.asReversed()) {
            deletedBookIds.remove(book.bookId)
            val existing = bookMap[book.bookId]
            val existingLocator = latestLocators[book.bookId] ?: existing?.currentLocator
            val keepExistingProgress = existing != null &&
                existing.progressRatio > 0.0 &&
                book.progressRatio <= 0.0
            val mergedProgress = if (keepExistingProgress && existing != null) {
                existing.progressRatio
            } else {
                max(existing?.progressRatio ?: 0.0, book.progressRatio)
            }
            val mergedLocator = if (keepExistingProgress) {
                existingLocator ?: book.currentLocator
            } else {
                book.currentLocator ?: existingLocator
            }
            val isPlaceholderAuthor = book.author.isBlank() ||
                book.author.startsWith("本地") ||
                book.author == "未知作者"
            val preserveExistingMetadata = existing != null &&
                existing.title.isNotBlank() &&
                (keepExistingProgress || isPlaceholderAuthor)
            val mergedTitle = if (preserveExistingMetadata && existing != null) {
                existing.title
            } else {
                book.title
            }
            val mergedAuthor = if (
                preserveExistingMetadata &&
                existing != null &&
                existing.author.isNotBlank() &&
                !existing.author.startsWith("本地") &&
                existing.author != "未知作者"
            ) {
                existing.author
            } else {
                book.author
            }
            val stamped = book.copy(
                title = mergedTitle,
                author = mergedAuthor,
                coverUri = book.coverUri?.takeIf { it.isNotBlank() } ?: existing?.coverUri,
                totalChapters = max(existing?.totalChapters ?: 0, book.totalChapters),
                addedAt = if (existing != null && existing.addedAt > 0L) existing.addedAt else max(book.addedAt, tick),
                lastReadAt = max(existing?.lastReadAt ?: 0L, max(book.lastReadAt, tick)),
                progressRatio = mergedProgress,
                currentLocator = mergedLocator,
                groupName = book.groupName?.takeIf { it.isNotBlank() } ?: existing?.groupName,
                isPinned = book.isPinned || (existing?.isPinned == true),
                chapterRegexOverride = book.chapterRegexOverride?.takeIf { it.isNotBlank() } ?: existing?.chapterRegexOverride,
            )
            bookMap[book.bookId] = stamped
            stamped.currentLocator?.let { latestLocators[book.bookId] = it }
            mergedResults.add(stamped)
            tick += 1L
        }
        emitSortedSnapshot()
        return mergedResults.asReversed()
    }

    fun addOrUpdateWebBook(
        webBook: Book,
        nowMs: Long = System.currentTimeMillis(),
    ) {
        addOrUpdateImportedBooks(listOf(webBook), nowMs)
    }

    /**
     * Applies an explicit user metadata edit (e.g. pin/unpin, rename, cover/author edit)
     * directly without running duplicate-import merge guards that intentionally preserve old flags.
     */
    fun updateBookMetadata(updated: Book) {
        deletedBookIds.remove(updated.bookId)
        bookMap[updated.bookId] = updated
        updated.currentLocator?.let { latestLocators[updated.bookId] = it }
        emitSortedSnapshot()
    }

    fun updateProgress(
        bookId: String,
        locator: Locator,
        updatedAt: Long = System.currentTimeMillis(),
    ) {
        latestLocators[bookId] = locator
        val existing = bookMap[bookId] ?: return
        bookMap[bookId] = existing.copy(
            currentLocator = locator,
            progressRatio = locator.progressRatio,
            lastReadAt = max(existing.lastReadAt, updatedAt),
        )
        emitSortedSnapshot()
    }

    fun deleteBook(bookId: String) {
        deletedBookIds.add(bookId)
        bookMap.remove(bookId)
        latestLocators.remove(bookId)
        emitSortedSnapshot()
    }

    fun updateCoverUri(bookId: String, coverUri: String) {
        val existing = bookMap[bookId] ?: return
        if (existing.coverUri == coverUri) return
        bookMap[bookId] = existing.copy(coverUri = coverUri)
        emitSortedSnapshot()
    }

    fun getLatestLocator(bookId: String): Locator? =
        latestLocators[bookId] ?: bookMap[bookId]?.currentLocator

    private fun emitSortedSnapshot() {
        val sorted = bookMap.values
            .filterNot { it.bookId in deletedBookIds }
            .sortedWith(
                compareByDescending<Book> { max(it.lastReadAt, it.addedAt) }
                    .thenBy { it.bookId },
            )
            .toList()
        _books.value = sorted
    }
}
