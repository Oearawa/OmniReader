package com.omnireader.feature.ui

import android.content.Context
import android.net.Uri
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.core.model.pruneExpiredTrialBooks
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import com.omnireader.feature.ui.persistence.BackupPreviewCounts
import com.omnireader.feature.ui.persistence.LocalBackupManager
import com.omnireader.feature.ui.reader.EpubCoverCache
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

data class BookshelfGroupsOnlySnapshot(
    val filterState: BookshelfFilterState,
    val bookGroups: List<BookGroupRecord>,
    val groupMemberships: Map<String, List<String>>,
)

data class BookshelfGroupsAndBackupSnapshot(
    val filterState: BookshelfFilterState,
    val bookGroups: List<BookGroupRecord>,
    val groupMemberships: Map<String, List<String>>,
    val backupPreview: BackupPreviewCounts,
    val unreadUpdatesByBookId: Map<String, Int>,
)

/**
 * Handles background bookshelf maintenance tasks: trial history GC/deletion,
 * EPUB cover extraction, and backup preview loading.
 */
class BookshelfMaintenanceController(
    private val context: Context,
    private val bookshelfStateHolder: BookshelfStateHolder,
    private val persistenceCoordinator: AppStatePersistenceCoordinator,
    private val sqliteStore: AndroidSqlitePersistenceStore,
    private val localBackupManagerProvider: () -> LocalBackupManager,
) {
    private val localBackupManager: LocalBackupManager get() = localBackupManagerProvider()

    suspend fun refreshBookshelfGroupsOnly(): BookshelfGroupsOnlySnapshot {
        val loadedFilter = withContext(Dispatchers.IO) { sqliteStore.loadBookshelfFilterState() }
        val loadedGroups = withContext(Dispatchers.IO) { persistenceCoordinator.listActiveBookGroups() }
        val loadedMem = withContext(Dispatchers.IO) { persistenceCoordinator.listAllBookGroupMemberships() }
        return BookshelfGroupsOnlySnapshot(
            filterState = loadedFilter,
            bookGroups = loadedGroups,
            groupMemberships = loadedMem,
        )
    }
    suspend fun refreshBookshelfGroupsAndBackup(): BookshelfGroupsAndBackupSnapshot {
        val loadedFilter = withContext(Dispatchers.IO) { sqliteStore.loadBookshelfFilterState() }
        val loadedGroups = withContext(Dispatchers.IO) { persistenceCoordinator.listActiveBookGroups() }
        val loadedMem = withContext(Dispatchers.IO) { persistenceCoordinator.listAllBookGroupMemberships() }
        val preview = withContext(Dispatchers.IO) { localBackupManager.collectPreviewCounts() }
        return BookshelfGroupsAndBackupSnapshot(
            filterState = loadedFilter,
            bookGroups = loadedGroups,
            groupMemberships = loadedMem,
            backupPreview = preview,
            unreadUpdatesByBookId = emptyMap(),
        )
    }

    suspend fun gcExpiredTrialBooks(): Int {
        val currentBooks = bookshelfStateHolder.books.value
        val evicted = pruneExpiredTrialBooks(currentBooks, System.currentTimeMillis())
        if (evicted.isEmpty()) return 0
        for (item in evicted) {
            bookshelfStateHolder.deleteBook(item.bookId)
            withContext(Dispatchers.IO) {
                runCatching {
                    persistenceCoordinator.deleteBookCompletely(item.bookId)
                }
            }
        }
        return evicted.size
    }

    suspend fun deleteTrialBook(bookId: String) {
        bookshelfStateHolder.deleteBook(bookId)
        withContext(Dispatchers.IO) {
            persistenceCoordinator.deleteBookCompletely(bookId)
        }
    }

    suspend fun clearTrialHistory(targets: List<Book>) {
        for (t in targets) {
            bookshelfStateHolder.deleteBook(t.bookId)
        }
        withContext(Dispatchers.IO) {
            for (t in targets) {
                persistenceCoordinator.deleteBookCompletely(t.bookId)
            }
        }
    }

    suspend fun backfillMissingEpubCovers(books: List<Book>) {
        val candidates = books.filter { book ->
            val coverUri = book.coverUri
            book.format == BookFormat.EPUB &&
                !book.localPath.isNullOrBlank() &&
                (coverUri.isNullOrBlank() || !File(coverUri).isFile)
        }
        for (book in candidates) {
            val epubPath = book.localPath ?: continue
            val coverPath = EpubCoverCache.extractAndCacheCover(
                context = context,
                bookId = book.bookId,
                epubPath = epubPath,
            )
            if (!coverPath.isNullOrBlank()) {
                bookshelfStateHolder.updateCoverUri(book.bookId, coverPath)
                persistenceCoordinator.upsertBook(book.copy(coverUri = coverPath), isManagedCopy = false)
            }
        }
    }


    suspend fun readUriUtf8Text(uri: Uri): String? = withContext(Dispatchers.IO) {
        runCatching {
            context.contentResolver.openInputStream(uri)?.use { stream ->
                stream.bufferedReader(Charsets.UTF_8).readText()
            }
        }.getOrNull()
    }
}
