package com.omnireader.feature.ui

import android.content.Context
import android.net.Uri
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.feature.ui.reader.BUILT_IN_EDITORIAL_PRESET_THEMES
import com.omnireader.feature.ui.reader.mergeBuiltInAndUserCustomThemes
import com.omnireader.core.model.GlobalBackAction
import com.omnireader.core.model.GlobalBackCoordinator
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingTimerTracker
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.STATUS_GROUP_FINISHED
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.core.model.TtsVoiceOption
import com.omnireader.core.model.computeReadingStatsSnapshot
import com.omnireader.core.model.epochMsToLocalDateKey
import com.omnireader.core.model.isReservedStatusGroupId
import com.omnireader.core.model.resolveBookEffectiveStatus
import com.omnireader.core.sync.FullSyncSummary
import com.omnireader.core.sync.StandardWebDavClient
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.SyncCredentialStore
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.feature.ui.common.BookOpeningGuard
import com.omnireader.feature.ui.persistence.AndroidPersistenceFacade
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import com.omnireader.feature.ui.persistence.BackupPreviewCounts
import com.omnireader.feature.ui.persistence.LocalBackupManager
import com.omnireader.feature.ui.reader.AndroidCustomFontManager
import com.omnireader.feature.ui.settings.AppCacheManager
import com.omnireader.feature.ui.settings.SettingsOverviewStats
import com.omnireader.feature.ui.settings.SettingsSubPage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File

/**
 * Cohesive top-level state holder & domain orchestrator for [OmniReaderApp].
 * Groups bookshelf/opening, replace-rules, sync/backup/export,
 * settings/stats/custom-themes, and navigation/back coordination outside the root Composable.
 */
@Stable
internal class OmniReaderAppState(
    val context: Context,
    val scope: CoroutineScope,
    val snackbarHostState: SnackbarHostState,
    val bookshelfStateHolder: BookshelfStateHolder,
    val credentialStore: SyncCredentialStore,
    val persistenceFacade: AndroidPersistenceFacade,
    val localBackupManagerLazy: Lazy<LocalBackupManager>,
    val syncAndBackupCoordinator: AppSyncAndBackupCoordinator,
    val maintenanceController: BookshelfMaintenanceController,
    val backCoordinator: GlobalBackCoordinator,
    val bookOpeningGuard: BookOpeningGuard,
) {
    // Navigation & active book
    var selectedDestination by mutableStateOf(TopLevelDestination.BOOKSHELF)
    var settingsSubPage by mutableStateOf(SettingsSubPage.NONE)
    var activeBook by mutableStateOf<Book?>(null)
    var isOpeningBook by mutableStateOf(false)
    var openingStageMessage by mutableStateOf("")
    var activeDialogDismiss by mutableStateOf<(() -> Unit)?>(null)
    var activeReaderOverlayDismiss by mutableStateOf<(() -> Boolean)?>(null)

    // Core settings & WebDAV
    var readerSettings by mutableStateOf(ReaderSettings())
    var webDavConfig by mutableStateOf<WebDavConfig?>(null)
    var cacheSizeBytes by mutableStateOf(0L)

    // Bookshelf groups, filter & updates
    var bookshelfFilterState by mutableStateOf(BookshelfFilterState())
    var bookGroups by mutableStateOf<List<BookGroupRecord>>(emptyList())
    var groupMemberships by mutableStateOf<Map<String, List<String>>>(emptyMap())
    var unreadUpdatesByBookId by mutableStateOf<Map<String, Int>>(emptyMap())
    var isRefreshingUpdates by mutableStateOf(false)

    // Replace rules
    var replaceRules by mutableStateOf<List<ReplaceRuleRecord>>(emptyList())
    var replaceRulesRevision by mutableStateOf(1L)
    var bookReplaceEnabledMap by mutableStateOf<Map<String, Boolean>>(emptyMap())
    var sourcesRevision by mutableStateOf(0)
    var showReplaceRulesSheet by mutableStateOf(false)
    var showQuickImportSourceDialog by mutableStateOf(false)
    var quickImportSourceJson by mutableStateOf("")
    var showTrialHistoryDialog by mutableStateOf(false)
    var showClearTrialHistoryConfirm by mutableStateOf(false)
    var blockedWebBookPrompt by mutableStateOf<Book?>(null)

    // Stats & custom styling
    var showReadingStatsSheet by mutableStateOf(false)
    var readingStatsSnapshot by mutableStateOf(
        computeReadingStatsSnapshot(emptyList(), epochMsToLocalDateKey(System.currentTimeMillis())),
    )
    var readingSessions by mutableStateOf<List<ReadingSessionRecord>>(emptyList())
    var customThemes by mutableStateOf<List<CustomThemeRecord>>(BUILT_IN_EDITORIAL_PRESET_THEMES)

    // TTS UI state
    var showTtsVoiceSheet by mutableStateOf(false)
    var ttsVoices by mutableStateOf<List<TtsVoiceOption>>(emptyList())
    var ttsSkipConfig by mutableStateOf(TtsSkipRuleConfig())

    // Backup, transfer & notes overlays
    var backupPreview by mutableStateOf(BackupPreviewCounts(0, 0, 0, 0, 0))
    var backupBusy by mutableStateOf(false)
    var backupStatusMessage by mutableStateOf<String?>(null)
    var showBackupDialog by mutableStateOf(false)
    var showLanTransfer by mutableStateOf(false)
    var exportAllNotesMarkdown by mutableStateOf<String?>(null)
    var showAllNotesPage by mutableStateOf(false)
    var allNotesSnapshot by mutableStateOf<List<HighlightNoteRecord>>(emptyList())
    var notesInitialBookId by mutableStateOf<String?>(null)

    // Idempotent lazy-load flags
    private var replaceRulesLoaded = false
    private var sourceHealthLoaded = false
    private var customThemesLoaded = false

    val currentMonthPrefix: String = epochMsToLocalDateKey(System.currentTimeMillis()).take(7)

    fun syncCoordinatorForConfig(cfg: WebDavConfig?): SyncCoordinator? =
        cfg?.let { SyncCoordinator(StandardWebDavClient(it)) }

    fun visibleDestinations(): List<TopLevelDestination> =
        resolveVisibleTopLevelDestinations(readerSettings.featureModules)

    fun buildSettingsOverview(
        visibleShelfBooks: List<Book>,
    ): SettingsOverviewStats {
        val monthDurationSec = readingSessions
            .filter { it.dateKey.startsWith(currentMonthPrefix) }
            .sumOf { it.durationSec }
        val readingCount = visibleShelfBooks.count {
            resolveBookEffectiveStatus(it.progressRatio, groupMemberships[it.bookId].orEmpty()) == "reading"
        }
        val finishedCount = visibleShelfBooks.count {
            resolveBookEffectiveStatus(it.progressRatio, groupMemberships[it.bookId].orEmpty()) == "finished"
        }
        return SettingsOverviewStats(
            totalDurationSec = readingStatsSnapshot.totalDurationSec,
            monthDurationSec = monthDurationSec,
            readingBooksCount = readingCount,
            finishedBooksCount = finishedCount,
            notesCount = if (allNotesSnapshot.isNotEmpty()) allNotesSnapshot.size else backupPreview.highlights,
        )
    }

    // ---- Lazy loaders ----

    suspend fun ensureReplaceRulesLoaded() {
        if (!replaceRulesLoaded) {
            replaceRules = persistenceFacade.listActiveReplaceRules()
            replaceRulesLoaded = true
        }
    }

    suspend fun ensureCustomThemesLoaded() {
        if (!customThemesLoaded) {
            customThemes = mergeBuiltInAndUserCustomThemes(persistenceFacade.listActiveCustomThemes())
            customThemesLoaded = true
        }
    }

    suspend fun refreshReadingStats() {
        val snap = persistenceFacade.getReadingStatsSnapshot()
        val allSess = persistenceFacade.listAllReadingSessions()
        readingStatsSnapshot = snap
        readingSessions = allSess
    }

    suspend fun refreshAllNotesSnapshot(books: List<Book>) {
        allNotesSnapshot = withContext(Dispatchers.IO) {
            persistenceFacade.coordinator.loadAllActiveHighlights(books)
        }
    }

    fun openNotesManagerForBook(bookId: String? = null) {
        notesInitialBookId = bookId
        selectedDestination = TopLevelDestination.SETTINGS
        settingsSubPage = SettingsSubPage.NOTES_MANAGER
    }

    suspend fun refreshBookshelfGroupsOnly() {
        val snap = maintenanceController.refreshBookshelfGroupsOnly()
        bookshelfFilterState = snap.filterState
        bookGroups = snap.bookGroups
        groupMemberships = snap.groupMemberships
    }

    suspend fun refreshBookshelfGroupsAndBackup() {
        val snap = maintenanceController.refreshBookshelfGroupsAndBackup()
        bookshelfFilterState = snap.filterState
        bookGroups = snap.bookGroups
        groupMemberships = snap.groupMemberships
        backupPreview = snap.backupPreview
    }

    suspend fun gcExpiredTrialBooks() {
        maintenanceController.gcExpiredTrialBooks()
    }

    // ---- Settings & custom themes ----

    fun updateReaderSettings(next: ReaderSettings) {
        val updated = next.copy(updatedAt = maxOf(next.updatedAt, System.currentTimeMillis())).clamped()
        readerSettings = updated
        scope.launch {
            persistenceFacade.saveReaderSettings(updated)
        }
    }

    fun updateReaderPageTurnMode(modeWireValue: String) {
        updateReaderSettings(readerSettings.copy(pageTurnMode = modeWireValue))
    }

    fun upsertCustomTheme(themeRec: CustomThemeRecord) {
        scope.launch {
            persistenceFacade.upsertCustomTheme(themeRec)
            customThemes = mergeBuiltInAndUserCustomThemes(persistenceFacade.listActiveCustomThemes())
            customThemesLoaded = true
        }
    }

    fun deleteCustomTheme(themeId: String) {
        scope.launch {
            persistenceFacade.softDeleteCustomTheme(themeId)
            customThemes = mergeBuiltInAndUserCustomThemes(persistenceFacade.listActiveCustomThemes())
            if (readerSettings.theme == "custom:$themeId") {
                updateReaderSettings(readerSettings.copy(theme = "sepia"))
            }
        }
    }

    // ---- Navigation & back ----

    fun selectDestination(dest: TopLevelDestination) {
        activeDialogDismiss = null
        selectedDestination = dest
        if (dest == TopLevelDestination.SETTINGS) {
            settingsSubPage = SettingsSubPage.NONE
            scope.launch {
                cacheSizeBytes = AppCacheManager.computeCacheSizeBytes(context)
                refreshBookshelfGroupsAndBackup()
                val fm = readerSettings.featureModules
                ensureReplaceRulesLoaded()
                if (fm.statsAndCustomStylingEnabled) {
                    refreshReadingStats()
                }
                if (fm.syncAndBackupEnabled && webDavConfig == null) {
                    webDavConfig = credentialStore.load()
                }
            }
        }
        if (dest == TopLevelDestination.SETTINGS && settingsSubPage == SettingsSubPage.NONE) {
            notesInitialBookId = null
        }
    }

    fun handleBackPress(readingTimerTracker: ReadingTimerTracker) {
        if (isOpeningBook) {
            bookOpeningGuard.cancel()
            isOpeningBook = false
            openingStageMessage = ""
            return
        }
        if (blockedWebBookPrompt != null) {
            blockedWebBookPrompt = null
            return
        }
        if (exportAllNotesMarkdown != null) {
            exportAllNotesMarkdown = null
            return
        }
        if (showTtsVoiceSheet) {
            showTtsVoiceSheet = false
            return
        }
        val dialogClose = activeDialogDismiss
        if (dialogClose != null) {
            backCoordinator.handleBackPress(
                hasActiveDialog = true,
                hasReaderOverlay = false,
                isReaderOpen = activeBook != null,
                isFocusMode = false,
                activeTab = selectedDestination.name,
            )
            dialogClose()
            return
        }
        if (activeReaderOverlayDismiss?.invoke() == true) {
            backCoordinator.handleBackPress(
                hasActiveDialog = false,
                hasReaderOverlay = true,
                isReaderOpen = activeBook != null,
                isFocusMode = false,
                activeTab = selectedDestination.name,
            )
            return
        }
        if (activeBook == null && showAllNotesPage) {
            showAllNotesPage = false
            return
        }
        if (activeBook == null && selectedDestination == TopLevelDestination.SETTINGS && settingsSubPage != SettingsSubPage.NONE) {
            settingsSubPage = SettingsSubPage.NONE
            return
        }
        val decision = backCoordinator.handleBackPress(
            hasActiveDialog = false,
            hasReaderOverlay = false,
            isReaderOpen = activeBook != null,
            isFocusMode = false,
            activeTab = selectedDestination.name,
        )
        when (decision.action) {
            GlobalBackAction.CLOSE_READER, GlobalBackAction.EXIT_FOCUS_MODE -> {
                // Active readers flush progress in onDispose only when hasUserNavigated is true;
                // do not stamp lastReadAt = now here when a book was merely opened and closed.
                activeBook = null
            }
            GlobalBackAction.SWITCH_TO_BOOKSHELF -> {
                selectedDestination = TopLevelDestination.BOOKSHELF
            }
            GlobalBackAction.PROMPT_EXIT -> {
                scope.launch { snackbarHostState.showSnackbar("再按一次退出境阅") }
            }
            GlobalBackAction.EXIT_APP -> {
                findHostActivity(context)?.finish()
            }
            else -> Unit
        }
    }

    // ---- Bookshelf & opening ----

    fun saveBookProgress(
        book: Book,
        locator: Locator,
        updatedAt: Long = System.currentTimeMillis(),
        pendingSync: Boolean = true,
        readingTimerTracker: ReadingTimerTracker? = null,
    ) {
        readingTimerTracker?.onUserInteraction()
        val latestBook = bookshelfStateHolder.books.value.firstOrNull { it.bookId == book.bookId } ?: book
        bookshelfStateHolder.updateProgress(latestBook.bookId, locator, updatedAt)
        val shouldAutoArchiveFinished = locator.progressRatio >= 0.995 &&
            !groupMemberships[latestBook.bookId].orEmpty().contains(STATUS_GROUP_FINISHED)
        if (shouldAutoArchiveFinished) {
            val existingGroups = groupMemberships[latestBook.bookId].orEmpty()
            val updatedGroups = existingGroups.filterNot { isReservedStatusGroupId(it) } + STATUS_GROUP_FINISHED
            groupMemberships = groupMemberships + (latestBook.bookId to updatedGroups)
        }
        val deviceId = webDavConfig?.deviceId.orEmpty()
        scope.launch {
            persistenceFacade.upsertBook(
                latestBook.copy(
                    currentLocator = locator,
                    progressRatio = locator.progressRatio,
                    lastReadAt = updatedAt,
                ),
            )
            persistenceFacade.saveReadingProgress(
                bookId = book.bookId,
                locator = locator,
                deviceId = deviceId,
                updatedAt = updatedAt,
                pendingSync = pendingSync,
            )
            if (shouldAutoArchiveFinished) {
                runCatching {
                    persistenceFacade.coordinator.addBooksToGroup(listOf(latestBook.bookId), STATUS_GROUP_FINISHED)
                }
                snackbarHostState.showSnackbar("《${latestBook.title}》已读完，已自动归档")
            }
        }
    }

    fun openBookWithRestoredProgress(book: Book, overrideLocator: Locator? = null) {
        if (shouldBlockWebBookOpen(book, readerSettings.featureModules)) {
            blockedWebBookPrompt = book
            return
        }
        val stage = if (book.format == BookFormat.WEB) {
            "正在加载《${book.title}》目录与正文…"
        } else {
            "正在打开《${book.title}》…"
        }
        if (!bookOpeningGuard.beginOpen(book.title, stage)) return
        val gen = bookOpeningGuard.getGeneration()
        isOpeningBook = true
        openingStageMessage = bookOpeningGuard.openingStageMessage
        scope.launch {
            try {
                val hydratedBook = withTimeout(8_000L) {
                    val saved = overrideLocator ?: (
                        withTimeoutOrNull(2_500L) {
                            persistenceFacade.loadReadingProgress(book.bookId)
                        }
                            ?: bookshelfStateHolder.getLatestLocator(book.bookId)
                            ?: book.currentLocator
                        )
                    if (saved != null) {
                        book.copy(currentLocator = saved, progressRatio = saved.progressRatio)
                    } else {
                        book
                    }
                }
                if (bookOpeningGuard.isActiveGeneration(gen)) {
                    activeBook = hydratedBook
                    bookOpeningGuard.markReady(gen)
                }
            } catch (err: Throwable) {
                if (bookOpeningGuard.isActiveGeneration(gen)) {
                    val msg = err.message ?: "打开书籍失败"
                    bookOpeningGuard.markError(msg, gen)
                    snackbarHostState.showSnackbar("打开《${book.title}》失败：$msg")
                }
            } finally {
                if (!bookOpeningGuard.isOpeningBook || bookOpeningGuard.getGeneration() == gen) {
                    if (bookOpeningGuard.isActiveGeneration(gen)) {
                        bookOpeningGuard.markError("打开书籍超时", gen)
                    }
                    isOpeningBook = false
                    openingStageMessage = ""
                }
            }
        }
    }

    fun promoteBookToBookshelf(targetBook: Book) {
        val promoted = targetBook.copy(inBookshelf = true)
        bookshelfStateHolder.updateBookMetadata(promoted)
        if (activeBook?.bookId == promoted.bookId) {
            activeBook = promoted
        }
        scope.launch {
            persistenceFacade.upsertBook(promoted, isManagedCopy = false)
            snackbarHostState.showSnackbar("已将《${promoted.title}》加入书架")
        }
    }

    // ---- Sync, backup & notes export ----

    suspend fun runFullCloudSync(
        coordinator: SyncCoordinator,
        cfg: WebDavConfig,
        readingTimerTracker: ReadingTimerTracker? = null,
    ): FullSyncSummary {
        ensureReplaceRulesLoaded()
        return syncAndBackupCoordinator.runFullCloudSync(
            coordinator = coordinator,
            cfg = cfg,
            currentReaderSettings = readerSettings,
            currentGroupMemberships = groupMemberships,
            onBookGroupsUpdated = { bookGroups = it },
            onGroupMembershipsUpdated = { groupMemberships = it },
            onSourcesUpdated = { sourcesRevision++ },
            onReplaceRulesUpdated = { replaceRules = it },
            onSaveRemoteBookProgress = { b, loc, updatedAt, pendingSync ->
                saveBookProgress(
                    book = b,
                    locator = loc,
                    updatedAt = updatedAt,
                    pendingSync = pendingSync,
                    readingTimerTracker = readingTimerTracker,
                )
            },
            onReaderSettingsMerged = { readerSettings = it },
            onReadingStatsRefreshed = {
                if (readerSettings.featureModules.statsAndCustomStylingEnabled) {
                    refreshReadingStats()
                }
            },
        )
    }

    fun exportLocalBackupToUri(uri: Uri) {
        scope.launch {
            backupBusy = true
            backupStatusMessage = "正在打包备份..."
            syncAndBackupCoordinator.exportLocalBackup(uri).onSuccess { (preview, msg) ->
                backupPreview = preview
                backupStatusMessage = msg
            }.onFailure { err ->
                backupStatusMessage = "导出失败：${err.message ?: "未知错误"}"
            }
            backupBusy = false
        }
    }

    fun importLocalBackupFromUri(uri: Uri) {
        scope.launch {
            backupBusy = true
            backupStatusMessage = "正在校验并还原备份..."
            syncAndBackupCoordinator.importLocalBackup(uri).onSuccess { snap ->
                readerSettings = snap.settings
                customThemes = mergeBuiltInAndUserCustomThemes(snap.customThemes)
                customThemesLoaded = true
                replaceRules = snap.replaceRules
                replaceRulesLoaded = true
                if (snap.restoredSourceCount > 0) {
                    sourcesRevision++
                }
                refreshBookshelfGroupsAndBackup()
                readingStatsSnapshot = snap.readingStatsSnapshot
                readingSessions = snap.readingSessions
                backupStatusMessage = snap.statusMessage
            }.onFailure { err ->
                backupStatusMessage = "恢复失败：${err.message ?: "无效备份文件"}"
            }
            backupBusy = false
        }
    }

    fun launchAllBooksNotesExport(allBooks: List<Book>) {
        scope.launch {
            val md = syncAndBackupCoordinator.collectAllBooksNotesMarkdown(allBooks)
            if (!md.contains("## 《")) {
                snackbarHostState.showSnackbar("暂无可导出的书签或笔记")
            } else {
                exportAllNotesMarkdown = md
            }
        }
    }

    fun exportAllNotesToUri(uri: Uri) {
        val md = exportAllNotesMarkdown ?: return
        scope.launch {
            syncAndBackupCoordinator.writeMarkdownToUri(uri, md).onSuccess {
                exportAllNotesMarkdown = null
                snackbarHostState.showSnackbar("全部笔记已导出为 Markdown 文件")
            }.onFailure { err ->
                snackbarHostState.showSnackbar("导出失败：${err.message ?: "未知错误"}")
            }
        }
    }
}

@Composable
internal fun rememberOmniReaderAppState(
    context: Context,
    bookshelfStateHolder: BookshelfStateHolder,
    credentialStore: SyncCredentialStore,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    sqliteStoreOverride: AndroidSqlitePersistenceStore?,
): OmniReaderAppState {
    val scope = rememberCoroutineScope()
    val snackbarHostState = remember { SnackbarHostState() }
    val backCoordinator = remember { GlobalBackCoordinator() }
    val bookOpeningGuard = remember { BookOpeningGuard() }
    val sqliteStore = remember(context, sqliteStoreOverride) {
        sqliteStoreOverride ?: AndroidSqlitePersistenceStore(context)
    }
    val persistenceFacade = remember(persistenceCoordinator, sqliteStore) {
        AndroidPersistenceFacade(persistenceCoordinator, sqliteStore)
    }
    val customFontManagerLazy = remember(context) { lazy { AndroidCustomFontManager(context) } }
    val localBackupManagerLazy = remember(context, sqliteStore, customFontManagerLazy) {
        lazy { LocalBackupManager(context, sqliteStore, customFontManagerLazy.value) }
    }
    val syncAndBackupCoordinator = remember(
        context,
        bookshelfStateHolder,
        persistenceCoordinator,
        sqliteStore,
        localBackupManagerLazy,
    ) {
        AppSyncAndBackupCoordinator(
            context = context,
            bookshelfStateHolder = bookshelfStateHolder,
            persistenceCoordinator = persistenceCoordinator,
            sqliteStore = sqliteStore,
            localBackupManagerProvider = { localBackupManagerLazy.value },
        )
    }
    val maintenanceController = remember(
        context,
        bookshelfStateHolder,
        persistenceCoordinator,
        sqliteStore,
        localBackupManagerLazy,
    ) {
        BookshelfMaintenanceController(
            context = context,
            bookshelfStateHolder = bookshelfStateHolder,
            persistenceCoordinator = persistenceCoordinator,
            sqliteStore = sqliteStore,
            localBackupManagerProvider = { localBackupManagerLazy.value },
        )
    }

    return remember(
        context,
        bookshelfStateHolder,
        credentialStore,
        persistenceFacade,
    ) {
        OmniReaderAppState(
            context = context,
            scope = scope,
            snackbarHostState = snackbarHostState,
            bookshelfStateHolder = bookshelfStateHolder,
            credentialStore = credentialStore,
            persistenceFacade = persistenceFacade,
            localBackupManagerLazy = localBackupManagerLazy,
            syncAndBackupCoordinator = syncAndBackupCoordinator,
            maintenanceController = maintenanceController,
            backCoordinator = backCoordinator,
            bookOpeningGuard = bookOpeningGuard,
        )
    }
}
