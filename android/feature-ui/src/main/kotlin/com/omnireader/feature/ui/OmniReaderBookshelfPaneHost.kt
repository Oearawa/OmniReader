package com.omnireader.feature.ui

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.core.model.FeatureModuleConfig
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReadingStatsSnapshot
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Hosts [BookshelfPane] wiring (group CRUD, online update checks, pin/edit/delete, single-book sync)
 * extracted from [OmniReaderApp] to keep the top-level shell concise and below DEX register pressure.
 */
@Composable
internal fun OmniReaderBookshelfPaneHost(
    scope: CoroutineScope,
    snackbarHostState: SnackbarHostState,
    sqliteStore: AndroidSqlitePersistenceStore,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    bookshelfStateHolder: BookshelfStateHolder,
    syncAndBackupCoordinator: AppSyncAndBackupCoordinator,
    maintenanceController: BookshelfMaintenanceController,
    visibleShelfBooks: List<Book>,
    allBooks: List<Book>,
    activeBook: Book?,
    readingStatsSnapshot: ReadingStatsSnapshot,
    syncCoordinator: SyncCoordinator?,
    webDavConfig: WebDavConfig?,
    bookshelfFilterState: BookshelfFilterState,
    featureModules: FeatureModuleConfig = FeatureModuleConfig(),
    bookGroups: List<BookGroupRecord>,
    groupMemberships: Map<String, List<String>>,
    unreadUpdatesByBookId: Map<String, Int>,
    isRefreshingUpdates: Boolean,
    onImportTxtClick: (() -> Unit)?,
    onOpenBook: (Book) -> Unit,
    onSaveBookProgress: (Book, Locator, Long, Boolean) -> Unit,
    onUpdateFilterState: (BookshelfFilterState) -> Unit,
    onRefreshReadingStats: suspend () -> Unit,
    onShowReadingStatsSheet: () -> Unit,
    onRegisterDialogDismiss: ((() -> Unit)?) -> Unit,
    onRefreshBookshelfGroupsAndBackup: suspend () -> Unit,
    onUnreadUpdatesChange: (Map<String, Int>) -> Unit,
    onIsRefreshingUpdatesChange: (Boolean) -> Unit,
    onOpenAllNotesLoaded: (List<HighlightNoteRecord>) -> Unit,
    onOpenTrialHistory: () -> Unit,
    onOpenLanTransfer: () -> Unit = {},
    onOpenOpdsCatalog: () -> Unit = {},
    onClearActiveBook: () -> Unit,
) {
    BookshelfPane(
        modifier = Modifier.fillMaxSize(),
        books = visibleShelfBooks,
        todayDurationSec = readingStatsSnapshot.todayDurationSec,
        streakDays = readingStatsSnapshot.streakDays,
        persistenceCoordinator = persistenceCoordinator,
        onOpenReadingStats = {
            scope.launch {
                onRefreshReadingStats()
                onShowReadingStatsSheet()
            }
        },
        onImportClick = onImportTxtClick,
        onSelectBook = onOpenBook,
        onSyncSingleBook = if (featureModules.syncAndBackupEnabled && syncCoordinator != null && webDavConfig != null) {
            { targetBook ->
                scope.launch {
                    val msg = syncAndBackupCoordinator.syncSingleBook(
                        coordinator = syncCoordinator,
                        cfg = webDavConfig,
                        targetBook = targetBook,
                    ) { b, loc, updatedAt, pending ->
                        onSaveBookProgress(b, loc, updatedAt, pending)
                    }
                    snackbarHostState.showSnackbar(msg)
                }
            }
        } else {
            null
        },
        onRegisterDialogDismiss = onRegisterDialogDismiss,
        filterState = bookshelfFilterState,
        bookGroups = bookGroups,
        groupMemberships = groupMemberships,
        bookDurationsSec = readingStatsSnapshot.bookRankings.associate { it.bookId to it.totalDurationSec },
        onUpdateFilterState = { next ->
            onUpdateFilterState(next)
            scope.launch { sqliteStore.saveBookshelfFilterState(next) }
        },
        onCreateGroup = { name ->
            scope.launch {
                val now = System.currentTimeMillis()
                persistenceCoordinator.upsertBookGroup(
                    BookGroupRecord(
                        groupId = "grp_$now",
                        name = name,
                        sortOrder = bookGroups.size,
                        createdAt = now,
                        updatedAt = now,
                        deleted = false,
                    ),
                )
                onRefreshBookshelfGroupsAndBackup()
            }
        },
        onCreateGroupAndAssign = { name, bookIds ->
            scope.launch {
                val now = System.currentTimeMillis()
                val newGroupId = "grp_$now"
                persistenceCoordinator.upsertBookGroup(
                    BookGroupRecord(
                        groupId = newGroupId,
                        name = name,
                        sortOrder = bookGroups.size,
                        createdAt = now,
                        updatedAt = now,
                        deleted = false,
                    ),
                )
                for (bid in bookIds) {
                    val cur = groupMemberships[bid].orEmpty()
                    persistenceCoordinator.setBookGroups(bid, (cur + newGroupId).distinct())
                }
                onRefreshBookshelfGroupsAndBackup()
            }
        },
        onRenameGroup = { gid, name ->
            scope.launch {
                val old = bookGroups.firstOrNull { it.groupId == gid } ?: return@launch
                persistenceCoordinator.upsertBookGroup(
                    old.copy(name = name, updatedAt = System.currentTimeMillis()),
                )
                onRefreshBookshelfGroupsAndBackup()
            }
        },
        onDeleteGroup = { gid ->
            scope.launch {
                persistenceCoordinator.deleteBookGroup(gid)
                if (bookshelfFilterState.groupId == gid) {
                    val reset = bookshelfFilterState.copy(groupId = null)
                    onUpdateFilterState(reset)
                    sqliteStore.saveBookshelfFilterState(reset)
                }
                onRefreshBookshelfGroupsAndBackup()
            }
        },
        onAssignBooksToGroup = { bookIds, gid ->
            scope.launch {
                persistenceCoordinator.addBooksToGroup(bookIds, gid)
                onRefreshBookshelfGroupsAndBackup()
            }
        },
        unreadUpdatesByBookId = emptyMap(),
        isRefreshingUpdates = false,
        transferAndOpdsEnabled = featureModules.transferAndOpdsEnabled,
        onOpenLanTransfer = if (featureModules.transferAndOpdsEnabled) onOpenLanTransfer else null,
        onOpenOpdsCatalog = if (featureModules.transferAndOpdsEnabled) onOpenOpdsCatalog else null,
        onCheckOnlineUpdates = {},
        onOpenAllNotes = {
            scope.launch {
                val loaded = withContext(Dispatchers.IO) {
                    persistenceCoordinator.loadAllActiveHighlights(allBooks)
                }
                onOpenAllNotesLoaded(loaded)
            }
        },
        onOpenTrialHistory = onOpenTrialHistory,
        onTogglePinBook = { target ->
            val updated = target.copy(isPinned = !target.isPinned)
            bookshelfStateHolder.updateBookMetadata(updated)
            scope.launch {
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.upsertBook(updated, isManagedCopy = false)
                }
                snackbarHostState.showSnackbar(
                    if (updated.isPinned) "已置顶《${updated.title}》" else "已取消置顶《${updated.title}》",
                )
            }
        },
        onUpdateBookInfo = { target, newTitle, newAuthor, newCoverUri, newChapterRegex ->
            val updated = com.omnireader.core.model.applyBookMetadataEdit(
                book = target,
                newTitle = newTitle,
                newAuthor = newAuthor,
                newCoverUri = newCoverUri,
            ).copy(chapterRegexOverride = newChapterRegex)
            bookshelfStateHolder.updateBookMetadata(updated)
            scope.launch {
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.upsertBook(
                        book = updated,
                        isManagedCopy = false,
                        allowClearMetadata = true,
                    )
                }
                snackbarHostState.showSnackbar("已更新《${updated.title}》信息")
            }
        },
        cachedChapterCountProvider = { 0 },
        onDeleteBook = { book ->
            bookshelfStateHolder.deleteBook(book.bookId)
            if (activeBook?.bookId == book.bookId) {
                onClearActiveBook()
            }
            scope.launch(Dispatchers.IO) {
                val existing = sqliteStore.deleteBookRowsInTransaction(book.bookId)
                if (existing != null && existing.isManagedCopy && !existing.localPath.isNullOrBlank()) {
                    runCatching { java.io.File(existing.localPath).delete() }
                }
                persistenceCoordinator.deleteBookCompletely(book.bookId)
                withContext(Dispatchers.Main) {
                    onUnreadUpdatesChange(emptyMap())
                }
            }
        },
    )
}
