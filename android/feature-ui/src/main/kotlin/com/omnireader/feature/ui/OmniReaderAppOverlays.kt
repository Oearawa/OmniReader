package com.omnireader.feature.ui

import androidx.compose.foundation.layout.BoxScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import com.omnireader.core.model.Book
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.feature.ui.reader.BookImportProgress
import com.omnireader.feature.ui.theme.WeReadPalette
import kotlinx.coroutines.launch

@Composable
internal fun BoxScope.OmniReaderAppOverlays(
    appState: OmniReaderAppState,
    launchers: OmniReaderAppLaunchers,
    lazyTtsController: LazyTtsController,
    allBooks: List<Book>,
    trialHistoryBooks: List<Book>,
    isAppDark: Boolean,
    appPalette: WeReadPalette,
    importProgress: BookImportProgress? = null,
) {
    val openingBook = appState.activeBook
    val activeCustomIsDark = remember(appState.readerSettings.theme, appState.customThemes) {
        resolveActiveCustomTheme(appState.readerSettings.theme, appState.customThemes)?.isDark == true
    }
    val isReaderDark = if (openingBook != null) {
        appState.readerSettings.theme == "dark" || activeCustomIsDark
    } else {
        isAppDark
    }

    OmniReaderModalDialogsHost(
        scope = appState.scope,
        snackbarHostState = appState.snackbarHostState,
        persistenceCoordinator = appState.persistenceFacade.coordinator,
        maintenanceController = appState.maintenanceController,
        bookOpeningGuard = appState.bookOpeningGuard,
        appPalette = appPalette,
        openingBook = openingBook,
        allBooks = allBooks,
        trialHistoryBooks = trialHistoryBooks,
        readerSettings = appState.readerSettings,
        isReaderDark = isReaderDark,
        showAllNotesPage = appState.showAllNotesPage,
        allNotesSnapshot = appState.allNotesSnapshot,
        onNotesUpdated = { appState.allNotesSnapshot = it },
        onDismissAllNotes = { appState.showAllNotesPage = false },
        onExportAllNotesMarkdown = { appState.launchAllBooksNotesExport(allBooks) },
        onOpenBookAtLocator = { targetBook, jumpLocator ->
            appState.openBookWithRestoredProgress(targetBook, overrideLocator = jumpLocator)
        },
        showTrialHistoryDialog = appState.showTrialHistoryDialog,
        onRequestClearTrialHistory = { appState.showClearTrialHistoryConfirm = true },
        onPromoteToBookshelf = { item -> appState.promoteBookToBookshelf(item) },
        onDismissTrialHistory = { appState.showTrialHistoryDialog = false },
        showClearTrialHistoryConfirm = appState.showClearTrialHistoryConfirm,
        onDismissClearTrialHistoryConfirm = { appState.showClearTrialHistoryConfirm = false },
        showQuickImportSourceDialog = appState.showQuickImportSourceDialog,
        quickImportSourceJson = appState.quickImportSourceJson,
        onQuickImportSourceJsonChange = { appState.quickImportSourceJson = it },
        onConfirmQuickImportSource = {},
        onImportSourceFromFile = launchers.launchImportSourcesFile,
        onDismissQuickImportSource = { appState.showQuickImportSourceDialog = false },
        blockedWebBookPrompt = appState.blockedWebBookPrompt,
        onDismissBlockedWebBookPrompt = { appState.blockedWebBookPrompt = null },
        lazyTtsController = lazyTtsController,
        replaceRules = appState.replaceRules,
        replaceRulesRevision = appState.replaceRulesRevision,
        bookReplaceEnabledMap = appState.bookReplaceEnabledMap,
        onTtsVoicesLoaded = { appState.ttsVoices = it },
        onUpdateSpeechRate = { nextSpeed ->
            appState.updateReaderSettings(appState.readerSettings.copy(ttsSpeechRate = nextSpeed))
        },
        onOpenTtsVoiceSheet = { appState.showTtsVoiceSheet = true },
        isOpeningBook = appState.isOpeningBook,
        openingStageMessage = appState.openingStageMessage,
        onCancelOpeningBook = {
            appState.isOpeningBook = false
            appState.openingStageMessage = ""
        },
        importProgress = importProgress,
    )

    OmniReaderGlobalSheets(
        context = appState.context,
        scope = appState.scope,
        snackbarHostState = appState.snackbarHostState,
        persistenceFacade = appState.persistenceFacade,
        persistenceCoordinator = appState.persistenceFacade.coordinator,
        bookshelfStateHolder = appState.bookshelfStateHolder,
        featureModules = appState.readerSettings.featureModules,
        openingBook = openingBook,
        allBooks = allBooks,
        isReaderDark = isReaderDark,
        lazyTtsController = lazyTtsController,
        showTtsVoiceSheet = appState.showTtsVoiceSheet,
        ttsVoices = appState.ttsVoices,
        ttsSkipConfig = appState.ttsSkipConfig,
        onTtsSkipConfigChange = { appState.ttsSkipConfig = it },
        onDismissTtsVoiceSheet = { appState.showTtsVoiceSheet = false },
        exportAllNotesMarkdown = appState.exportAllNotesMarkdown,
        onClearExportAllNotesMarkdown = { appState.exportAllNotesMarkdown = null },
        onLaunchExportNotesFile = launchers.launchExportNotesFile,
        showBackupDialog = appState.showBackupDialog,
        backupPreview = appState.backupPreview,
        backupBusy = appState.backupBusy,
        backupStatusMessage = appState.backupStatusMessage,
        onExportBackup = launchers.launchExportBackup,
        onImportBackup = launchers.launchImportBackup,
        onDismissBackupDialog = { appState.showBackupDialog = false },
        showLanTransfer = appState.showLanTransfer,
        onDismissLanTransfer = { appState.showLanTransfer = false },
        onRefreshBookshelfGroupsAndBackup = { appState.refreshBookshelfGroupsAndBackup() },
        onOpenBook = { book -> appState.openBookWithRestoredProgress(book) },
        showReadingStatsSheet = appState.showReadingStatsSheet,
        readingStatsSnapshot = appState.readingStatsSnapshot,
        readingSessions = appState.readingSessions,
        notesStats = remember(appState.allNotesSnapshot, allBooks) {
            com.omnireader.core.model.computeNotesStatsSnapshot(
                notes = appState.allNotesSnapshot,
                books = allBooks,
            )
        },
        onOpenNotesManager = { appState.openNotesManagerForBook(null) },
        onOpenNotesForBook = { bookId -> appState.openNotesManagerForBook(bookId) },
        onLaunchAllBooksNotesExport = { appState.launchAllBooksNotesExport(allBooks) },
        onDismissReadingStatsSheet = { appState.showReadingStatsSheet = false },
        showReplaceRulesSheet = appState.showReplaceRulesSheet,
        replaceRules = appState.replaceRules,
        bookReplaceEnabledMap = appState.bookReplaceEnabledMap,
        onUpdateReplaceRulesState = { nextRules ->
            appState.replaceRules = nextRules
            appState.replaceRulesRevision++
        },
        onToggleBookReplaceEnabled = { bookId, enabled ->
            appState.bookReplaceEnabledMap = appState.bookReplaceEnabledMap + (bookId to enabled)
            appState.replaceRulesRevision++
            appState.scope.launch { appState.persistenceFacade.setBookReplaceEnabled(bookId, enabled) }
        },
        onDismissReplaceRulesSheet = { appState.showReplaceRulesSheet = false },
    )
}
