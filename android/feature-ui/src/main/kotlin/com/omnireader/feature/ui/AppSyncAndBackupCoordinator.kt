package com.omnireader.feature.ui

import android.content.Context
import android.net.Uri
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingStatsSnapshot
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.sync.FullSyncSummary
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.core.sync.secondsToRoundedMinutes
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import com.omnireader.feature.ui.persistence.BackupPreviewCounts
import com.omnireader.feature.ui.persistence.LocalBackupManager
import com.omnireader.feature.ui.reader.BookNotesExportItem
import com.omnireader.feature.ui.reader.formatAllBooksAnnotationsMarkdown
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class BackupImportUiSnapshot(
    val books: List<Book>,
    val settings: ReaderSettings,
    val customThemes: List<CustomThemeRecord>,
    val replaceRules: List<ReplaceRuleRecord>,
    val restoredSourceCount: Int,
    val readingStatsSnapshot: ReadingStatsSnapshot,
    val readingSessions: List<ReadingSessionRecord>,
    val statusMessage: String,
)

/**
 * Orchestrates WebDAV cloud sync, local backup archive export/restore,
 * and cross-book Markdown notes export outside the root Compose shell.
 */
class AppSyncAndBackupCoordinator(
    private val context: Context,
    private val bookshelfStateHolder: BookshelfStateHolder,
    private val persistenceCoordinator: AppStatePersistenceCoordinator,
    private val sqliteStore: AndroidSqlitePersistenceStore,
    private val localBackupManagerProvider: () -> LocalBackupManager,
) {
    private val localBackupManager: LocalBackupManager get() = localBackupManagerProvider()
    suspend fun runFullCloudSync(
        coordinator: SyncCoordinator,
        cfg: WebDavConfig,
        currentReaderSettings: ReaderSettings,
        currentGroupMemberships: Map<String, List<String>>,
        onBookGroupsUpdated: (List<BookGroupRecord>) -> Unit,
        onGroupMembershipsUpdated: (Map<String, List<String>>) -> Unit,
        onSourcesUpdated: () -> Unit,
        onReplaceRulesUpdated: (List<ReplaceRuleRecord>) -> Unit,
        onSaveRemoteBookProgress: (Book, Locator, Long, Boolean) -> Unit,
        onReaderSettingsMerged: (ReaderSettings) -> Unit,
        onReadingStatsRefreshed: suspend () -> Unit,
    ): FullSyncSummary {
        var progressSyncedCount = 0
        var annotationsTotalCount = 0
        var settingsUpdated = false
        var statsAddedMinutes = 0
        val errorMsgs = mutableListOf<String>()

        val syncedGroups = coordinator.syncBookGroups(
            withContext(Dispatchers.IO) { sqliteStore.bookGroups.listAllGroups() },
        )
        withContext(Dispatchers.IO) {
            for (g in syncedGroups) {
                persistenceCoordinator.upsertBookGroup(g)
            }
        }
        onBookGroupsUpdated(withContext(Dispatchers.IO) { persistenceCoordinator.listActiveBookGroups() })

        onGroupMembershipsUpdated(
            withContext(Dispatchers.IO) { persistenceCoordinator.listAllBookGroupMemberships() },
        )

        val mergedRules = coordinator.syncReplaceRules(
            withContext(Dispatchers.IO) { sqliteStore.replaceRules.listAll() },
        )
        withContext(Dispatchers.IO) { persistenceCoordinator.upsertReplaceRules(mergedRules) }
        onReplaceRulesUpdated(withContext(Dispatchers.IO) { persistenceCoordinator.listActiveReplaceRules() })

        val snapshotBooks = bookshelfStateHolder.books.value
        if (cfg.syncProgress) {
            for (book in snapshotBooks) {
                val hasLocalProgress = book.currentLocator != null &&
                    (book.progressRatio > 0.0 || book.lastReadAt > book.addedAt)
                val loc = book.currentLocator
                val rec = if (hasLocalProgress && loc != null) {
                    SyncRecord(
                        schemaVersion = 1,
                        bookId = book.bookId,
                        bookTitle = book.title,
                        bookAuthor = book.author,
                        format = book.format,
                        deviceId = cfg.deviceId,
                        deviceName = cfg.deviceName,
                        platform = SyncPlatform.ANDROID,
                        updatedAt = book.lastReadAt,
                        locator = loc,
                    )
                } else {
                    null
                }
                when (val outcome = coordinator.syncBook(rec, book.bookId)) {
                    is SyncOutcome.PushedLocal -> {
                        withContext(Dispatchers.IO) {
                            persistenceCoordinator.markProgressSynced(book.bookId)
                        }
                        progressSyncedCount++
                    }
                    is SyncOutcome.AppliedRemoteSilent -> {
                        onSaveRemoteBookProgress(
                            book,
                            outcome.remoteRecord.locator,
                            outcome.remoteRecord.updatedAt,
                            false,
                        )
                        progressSyncedCount++
                    }
                    is SyncOutcome.PromptRemoteJump -> {
                        onSaveRemoteBookProgress(
                            book,
                            outcome.remoteRecord.locator,
                            outcome.remoteRecord.updatedAt,
                            false,
                        )
                        progressSyncedCount++
                    }
                    is SyncOutcome.Error -> errorMsgs.add(outcome.message)
                    else -> Unit
                }
            }
        }

        if (cfg.syncAnnotations) {
            for (book in snapshotBooks) {
                val localBm = withContext(Dispatchers.IO) {
                    persistenceCoordinator.listAllBookmarksForSync(book.bookId)
                }
                val localHl = withContext(Dispatchers.IO) {
                    persistenceCoordinator.listAllHighlightNotesForSync(book.bookId)
                }
                val res = coordinator.syncBookAnnotations(
                    bookId = book.bookId,
                    bookFingerprint = book.partialHash.orEmpty(),
                    localBookmarks = localBm,
                    localHighlights = localHl,
                )
                val resError = res.error
                if (resError != null) {
                    errorMsgs.add(resError)
                } else {
                    withContext(Dispatchers.IO) {
                        persistenceCoordinator.mergeRemoteBookmarks(book.bookId, res.mergedBookmarks)
                        persistenceCoordinator.mergeRemoteHighlightNotes(book.bookId, res.mergedHighlights)
                    }
                    val activeCount = res.mergedBookmarks.count { !it.deleted } +
                        res.mergedHighlights.count { !it.deleted }
                    annotationsTotalCount += activeCount
                }
            }
        }

        if (cfg.syncSettings) {
            val sRes = coordinator.syncReaderSettings(currentReaderSettings)
            val sResError = sRes.error
            if (sResError != null) {
                errorMsgs.add(sResError)
            } else if (sRes.updatedLocal) {
                onReaderSettingsMerged(sRes.mergedSettings)
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.saveReaderSettings(sRes.mergedSettings)
                }
                settingsUpdated = true
            }
        }

        if (cfg.syncStats) {
            val localSessions = withContext(Dispatchers.IO) {
                persistenceCoordinator.listAllReadingSessions()
            }
            val stRes = coordinator.syncReadingSessions(localSessions)
            val stResError = stRes.error
            if (stResError != null) {
                errorMsgs.add(stResError)
            } else {
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.mergeRemoteReadingSessions(stRes.mergedSessions)
                }
                statsAddedMinutes = secondsToRoundedMinutes(stRes.addedDurationSec)
                onReadingStatsRefreshed()
            }
        }

        return FullSyncSummary(
            progressSyncedCount = progressSyncedCount,
            annotationsTotalCount = annotationsTotalCount,
            settingsUpdated = settingsUpdated,
            statsAddedMinutes = statsAddedMinutes,
            errors = errorMsgs,
        )
    }

    suspend fun syncSingleBook(
        coordinator: SyncCoordinator,
        cfg: WebDavConfig,
        targetBook: Book,
        onSaveRemoteBookProgress: (Book, Locator, Long, Boolean) -> Unit,
    ): String {
        val loc = targetBook.currentLocator
        val rec = if (loc != null && (targetBook.progressRatio > 0.0 || targetBook.lastReadAt > targetBook.addedAt)) {
            SyncRecord(
                schemaVersion = 1,
                bookId = targetBook.bookId,
                bookTitle = targetBook.title,
                bookAuthor = targetBook.author,
                format = targetBook.format,
                deviceId = cfg.deviceId,
                deviceName = cfg.deviceName,
                platform = SyncPlatform.ANDROID,
                updatedAt = targetBook.lastReadAt,
                locator = loc,
            )
        } else {
            null
        }
        return when (val out = coordinator.syncBook(rec, targetBook.bookId)) {
            is SyncOutcome.PushedLocal -> {
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.markProgressSynced(targetBook.bookId)
                }
                "已上传《${targetBook.title}》进度"
            }
            is SyncOutcome.AppliedRemoteSilent -> {
                onSaveRemoteBookProgress(targetBook, out.remoteRecord.locator, out.remoteRecord.updatedAt, false)
                "已同步《${targetBook.title}》最新进度"
            }
            is SyncOutcome.PromptRemoteJump -> {
                onSaveRemoteBookProgress(targetBook, out.remoteRecord.locator, out.remoteRecord.updatedAt, false)
                "已同步《${targetBook.title}》最新进度（来自 ${out.deviceName}）"
            }
            is SyncOutcome.Error -> "同步失败：${out.message}"
            else -> "《${targetBook.title}》已是最新"
        }
    }

    suspend fun exportLocalBackup(uri: Uri): Result<Pair<BackupPreviewCounts, String>> = runCatching {
        val manifest = localBackupManager.exportBackupToUri(uri)
        val preview = withContext(Dispatchers.IO) { localBackupManager.collectPreviewCounts() }
        val message = "导出成功：${manifest.counts.books} 本书 · ${manifest.counts.groups} 个分组 · ${manifest.counts.fonts} 个字体"
        preview to message
    }

    suspend fun importLocalBackup(uri: Uri): Result<BackupImportUiSnapshot> = runCatching {
        val summary = localBackupManager.importBackupFromUri(uri)
        val hydrated = withContext(Dispatchers.IO) { persistenceCoordinator.hydrateColdStart() }
        bookshelfStateHolder.hydrateFromPersistence(hydrated.books)
        val replaceRules = withContext(Dispatchers.IO) { persistenceCoordinator.listActiveReplaceRules() }
        val customThemes = withContext(Dispatchers.IO) { persistenceCoordinator.listActiveCustomThemes() }
        val snap = withContext(Dispatchers.IO) { persistenceCoordinator.getReadingStatsSnapshot() }
        val sessions = withContext(Dispatchers.IO) { persistenceCoordinator.listAllReadingSessions() }
        val msg =
            "已还原：匹配书籍 ${summary.matchedBooks} 本 · 新增 ${summary.addedBooks} 本 · 分组 ${summary.mergedGroups} 个 · 书签笔记 ${summary.mergedAnnotations} 条 · 时长 +${summary.addedDurationSec / 60} 分钟 · 字体 ${summary.restoredFonts} 个"
        BackupImportUiSnapshot(
            books = hydrated.books,
            settings = hydrated.settings,
            customThemes = customThemes,
            replaceRules = replaceRules,
            restoredSourceCount = 0,
            readingStatsSnapshot = snap,
            readingSessions = sessions,
            statusMessage = msg,
        )
    }

    suspend fun collectAllBooksNotesMarkdown(books: List<Book>): String {
        val items = withContext(Dispatchers.IO) {
            books.map { b ->
                BookNotesExportItem(
                    bookId = b.bookId,
                    bookTitle = b.title,
                    bookAuthor = b.author,
                    bookmarks = persistenceCoordinator.loadBookmarks(b.bookId),
                    highlights = persistenceCoordinator.loadHighlights(b.bookId),
                )
            }
        }
        val dateStr = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date())
        return formatAllBooksAnnotationsMarkdown(items, dateStr)
    }

    suspend fun writeMarkdownToUri(uri: Uri, markdown: String): Result<Unit> = runCatching {
        withContext(Dispatchers.IO) {
            val os = context.contentResolver.openOutputStream(uri)
                ?: throw java.io.IOException("无法打开目标文件输出流")
            os.use { stream ->
                stream.write(markdown.toByteArray(Charsets.UTF_8))
                stream.flush()
            }
        }
        Unit
    }
}
