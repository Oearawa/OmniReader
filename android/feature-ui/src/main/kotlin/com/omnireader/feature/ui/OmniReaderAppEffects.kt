package com.omnireader.feature.ui

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReadingTimerTracker
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.feature.ui.persistence.DebugBookSeeder
import com.omnireader.feature.ui.reader.OmniAuditBridge
import com.omnireader.feature.ui.settings.SettingsSubPage
import kotlinx.coroutines.launch

internal data class OmniReaderAppLaunchers(
    val launchExportBackup: () -> Unit,
    val launchImportBackup: () -> Unit,
    val launchImportSourcesFile: () -> Unit,
    val launchExportNotesFile: (String) -> Unit,
)

@Composable
internal fun rememberOmniReaderAppLaunchers(
    appState: OmniReaderAppState,
): OmniReaderAppLaunchers {
    val exportBackupLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/zip"),
    ) { uri ->
        if (uri != null) {
            appState.exportLocalBackupToUri(uri)
        }
    }

    val importBackupLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument(),
    ) { uri ->
        if (uri != null) {
            appState.importLocalBackupFromUri(uri)
        }
    }


    val exportNotesFileLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("text/markdown"),
    ) { uri ->
        if (uri != null) {
            appState.exportAllNotesToUri(uri)
        }
    }

    return remember(appState) {
        OmniReaderAppLaunchers(
            launchExportBackup = {
                exportBackupLauncher.launch(appState.localBackupManagerLazy.value.defaultBackupFileName())
            },
            launchImportBackup = {
                importBackupLauncher.launch(arrayOf("application/zip", "application/octet-stream"))
            },
            launchImportSourcesFile = {},
            launchExportNotesFile = { fileName ->
                exportNotesFileLauncher.launch(fileName)
            },
        )
    }
}

@Composable
internal fun OmniReaderAppEffects(
    appState: OmniReaderAppState,
    allBooks: List<Book>,
    importedBooks: List<Book>,
    importStatusMessage: String?,
    onDismissImportStatus: () -> Unit,
    syncCoordinator: SyncCoordinator?,
    readingTimerTracker: ReadingTimerTracker,
    isDebugBuild: Boolean,
) {
    // Minimal cold-start hydration: only books, ReaderSettings, bookshelf groups,
    // and active custom theme (if custom:<id>) / WebDAV config (if sync enabled).
    LaunchedEffect(appState.credentialStore, appState.persistenceFacade) {
        val hydrated = appState.persistenceFacade.hydrateColdStart()
        appState.bookshelfStateHolder.hydrateFromPersistence(hydrated.books)
        if (isDebugBuild) {
            val seedRes = DebugBookSeeder.seedFromContext(
                context = appState.context,
                isDebugBuild = true,
                persistenceCoordinator = appState.persistenceFacade.coordinator,
            )
            if (seedRes.seededBooks.isNotEmpty()) {
                appState.bookshelfStateHolder.addOrUpdateImportedBooks(seedRes.seededBooks)
            }
        }
        appState.readerSettings = hydrated.settings
        appState.refreshBookshelfGroupsOnly()
        if (hydrated.settings.theme.startsWith("custom:")) {
            appState.ensureCustomThemesLoaded()
        }
        if (hydrated.settings.featureModules.syncAndBackupEnabled) {
            appState.webDavConfig = appState.credentialStore.load()
        }
    }

    // Proactive background cover backfill for existing local EPUB/PDF/MOBI/AZW3/FB2 books missing covers
    val attemptedCoverBackfillIds = remember { mutableSetOf<String>() }
    LaunchedEffect(allBooks) {
        val candidates = allBooks.filter { book ->
            if (book.bookId in attemptedCoverBackfillIds) return@filter false
            if (book.format == BookFormat.TXT || book.format == BookFormat.WEB) return@filter false
            val localPath = book.localPath?.takeIf { it.isNotBlank() } ?: return@filter false
            val existingCover = book.coverUri?.trim()
            val needsCover = existingCover.isNullOrEmpty() || (
                !existingCover.startsWith("http://", ignoreCase = true) &&
                    !existingCover.startsWith("https://", ignoreCase = true) &&
                    !java.io.File(existingCover.removePrefix("file://")).isFile
                )
            needsCover && java.io.File(localPath).isFile
        }
        if (candidates.isEmpty()) return@LaunchedEffect
        val coversDir = java.io.File(appState.context.filesDir, "covers")
        for (book in candidates) {
            attemptedCoverBackfillIds.add(book.bookId)
            val localPath = book.localPath ?: continue
            val extracted = com.omnireader.feature.ui.reader.EpubCoverCache.extractAndCacheCoverForBook(
                coversDir = coversDir,
                bookId = book.bookId,
                format = book.format,
                bookFile = java.io.File(localPath),
            )
            if (!extracted.isNullOrBlank() && extracted != book.coverUri) {
                appState.bookshelfStateHolder.updateCoverUri(book.bookId, extracted)
                runCatching {
                    appState.persistenceFacade.coordinator.upsertBook(book.copy(coverUri = extracted))
                }
            }
        }
    }

    // Lazy-load per-book replace toggle, replace rules, and custom themes on reader entry
    LaunchedEffect(
        appState.activeBook?.bookId,
        appState.readerSettings.featureModules.statsAndCustomStylingEnabled,
    ) {
        val currentBook = appState.activeBook ?: return@LaunchedEffect
        val bid = currentBook.bookId
        val fm = appState.readerSettings.featureModules
        appState.ensureReplaceRulesLoaded()
        if (!appState.bookReplaceEnabledMap.containsKey(bid)) {
            val enabled = appState.persistenceFacade.isBookReplaceEnabled(bid)
            appState.bookReplaceEnabledMap = appState.bookReplaceEnabledMap + (bid to enabled)
        }
        if (fm.statsAndCustomStylingEnabled || appState.readerSettings.theme.startsWith("custom:")) {
            appState.ensureCustomThemesLoaded()
        }
    }

    LaunchedEffect(appState.showReplaceRulesSheet) {
        if (appState.showReplaceRulesSheet) {
            appState.ensureReplaceRulesLoaded()
        }
    }

    // Feature module safeguards: hide disabled destinations/subpages/sheets without deleting user data
    LaunchedEffect(appState.readerSettings.featureModules, appState.selectedDestination, appState.settingsSubPage) {
        val fm = appState.readerSettings.featureModules
        if (appState.selectedDestination == TopLevelDestination.EXPLORE) {
            appState.selectedDestination = TopLevelDestination.BOOKSHELF
        }
        appState.showQuickImportSourceDialog = false
        appState.showTrialHistoryDialog = false
        if (!fm.ttsEnabled) {
            appState.showTtsVoiceSheet = false
        }
        if (!fm.syncAndBackupEnabled) {
            if (appState.settingsSubPage == SettingsSubPage.WEBDAV_SYNC) {
                appState.settingsSubPage = SettingsSubPage.NONE
            }
            appState.showBackupDialog = false
        }
        if (!fm.transferAndOpdsEnabled) {
            appState.showLanTransfer = false
            appState.showOpdsCatalog = false
        }
        if (!fm.statsAndCustomStylingEnabled) {
            appState.showReadingStatsSheet = false
        }
    }

    LaunchedEffect(importedBooks.size) {
        if (importedBooks.isNotEmpty()) {
            appState.bookshelfStateHolder.addOrUpdateImportedBooks(importedBooks)
        }
    }

    // Background async EPUB cover extraction & backfill for existing shelf books
    LaunchedEffect(allBooks.size) {
        appState.maintenanceController.backfillMissingEpubCovers(allBooks)
    }

    LaunchedEffect(importStatusMessage) {
        if (!importStatusMessage.isNullOrBlank()) {
            appState.snackbarHostState.showSnackbar(importStatusMessage)
            onDismissImportStatus()
        }
    }

    // Silent auto-sync on startup & ON_RESUME (skipped when syncAndBackupEnabled == false)
    val lifecycleOwner = LocalLifecycleOwner.current
    val latestSyncEnabled by rememberUpdatedState(appState.readerSettings.featureModules.syncAndBackupEnabled)
    LaunchedEffect(syncCoordinator, appState.webDavConfig, appState.readerSettings.featureModules.syncAndBackupEnabled) {
        if (!appState.readerSettings.featureModules.syncAndBackupEnabled) return@LaunchedEffect
        val cfg = appState.webDavConfig
        val coordinator = syncCoordinator
        if (cfg != null && coordinator != null && cfg.baseUrl.isNotBlank()) {
            coordinator.triggerSilentAutoSyncIfEligible(System.currentTimeMillis()) {
                appState.runFullCloudSync(coordinator, cfg, readingTimerTracker).errors.isEmpty()
            }
        }
    }
    DisposableEffect(lifecycleOwner, syncCoordinator, appState.webDavConfig) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME && latestSyncEnabled) {
                val cfg = appState.webDavConfig
                val coordinator = syncCoordinator
                if (cfg != null && coordinator != null && cfg.baseUrl.isNotBlank()) {
                    appState.scope.launch {
                        coordinator.triggerSilentAutoSyncIfEligible(System.currentTimeMillis()) {
                            appState.runFullCloudSync(coordinator, cfg, readingTimerTracker).errors.isEmpty()
                        }
                    }
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    if (isDebugBuild) {
        val pendingAuditJump by OmniAuditBridge.jumpFlow.collectAsState()
        LaunchedEffect(pendingAuditJump?.seq, allBooks.size) {
            val req = pendingAuditJump ?: return@LaunchedEffect
            val nextSettings = appState.readerSettings.copy(
                dualColumnMode = when (req.columnCount) {
                    1 -> "single"
                    2 -> "double"
                    else -> appState.readerSettings.dualColumnMode
                },
                pageTurnMode = req.mode.ifBlank { appState.readerSettings.pageTurnMode },
                theme = req.theme.ifBlank { appState.readerSettings.theme },
            ).clamped()
            if (nextSettings != appState.readerSettings) {
                appState.updateReaderSettings(nextSettings)
            }
            val currentOpen = appState.activeBook
            val targetBook = if (req.book.isNotBlank()) {
                allBooks.firstOrNull { it.title.contains(req.book, ignoreCase = true) }
                    ?: allBooks.firstOrNull { it.bookId.contains(req.book, ignoreCase = true) }
            } else {
                currentOpen
            } ?: return@LaunchedEffect

            appState.activeDialogDismiss = null
            appState.showAllNotesPage = false
            val overrideLoc = if (req.chapter >= 0 || req.charOffset >= 0) {
                Locator(
                    format = targetBook.format,
                    progressRatio = targetBook.progressRatio,
                    chapterIndex = if (req.chapter >= 0) req.chapter else (targetBook.currentLocator?.chapterIndex ?: 0),
                    charOffset = if (req.charOffset >= 0) req.charOffset else (targetBook.currentLocator?.charOffset ?: 0),
                    chapterTitle = targetBook.currentLocator?.chapterTitle.orEmpty(),
                )
            } else {
                null
            }
            if (currentOpen?.bookId != targetBook.bookId || overrideLoc != null) {
                appState.openBookWithRestoredProgress(targetBook, overrideLoc)
            }
            OmniAuditBridge.consumeJump(req.seq)
        }
    }

    val dismissStatsCallback = remember(appState) { { appState.showReadingStatsSheet = false } }
    LaunchedEffect(appState.showReadingStatsSheet) {
        if (appState.showReadingStatsSheet) {
            appState.activeDialogDismiss = dismissStatsCallback
        } else if (appState.activeDialogDismiss === dismissStatsCallback) {
            appState.activeDialogDismiss = null
        }
    }

    BackHandler(enabled = true) {
        appState.handleBackPress(readingTimerTracker)
    }
}
