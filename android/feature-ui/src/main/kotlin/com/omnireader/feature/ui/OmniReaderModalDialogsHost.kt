package com.omnireader.feature.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReplaceRuleContext
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ReplaceRuleTarget
import com.omnireader.core.model.TtsVoiceOption
import com.omnireader.feature.ui.common.BookOpeningGuard
import com.omnireader.feature.ui.reader.BookImportProgress
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.WeReadPalette
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * Hosts top-level modal dialogs, lazy TTS floating bar + rule preprocessor, and the book-opening overlay
 * extracted from [OmniReaderApp].
 */
@Composable
internal fun BoxScope.OmniReaderModalDialogsHost(
    scope: CoroutineScope,
    snackbarHostState: SnackbarHostState,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    maintenanceController: BookshelfMaintenanceController,
    bookOpeningGuard: BookOpeningGuard,
    appPalette: WeReadPalette,
    openingBook: Book?,
    allBooks: List<Book>,
    trialHistoryBooks: List<Book>,
    readerSettings: ReaderSettings,
    isReaderDark: Boolean,
    showAllNotesPage: Boolean,
    allNotesSnapshot: List<HighlightNoteRecord>,
    onNotesUpdated: (List<HighlightNoteRecord>) -> Unit,
    onDismissAllNotes: () -> Unit,
    onExportAllNotesMarkdown: () -> Unit,
    onOpenBookAtLocator: (Book, Locator?) -> Unit,
    showTrialHistoryDialog: Boolean,
    onRequestClearTrialHistory: () -> Unit,
    onPromoteToBookshelf: (Book) -> Unit,
    onDismissTrialHistory: () -> Unit,
    showClearTrialHistoryConfirm: Boolean,
    onDismissClearTrialHistoryConfirm: () -> Unit,
    showQuickImportSourceDialog: Boolean,
    quickImportSourceJson: String,
    onQuickImportSourceJsonChange: (String) -> Unit,
    onConfirmQuickImportSource: (String) -> Unit,
    onImportSourceFromFile: () -> Unit,
    onDismissQuickImportSource: () -> Unit,
    blockedWebBookPrompt: Book?,
    onDismissBlockedWebBookPrompt: () -> Unit,
    lazyTtsController: LazyTtsController,
    replaceRules: List<ReplaceRuleRecord>,
    replaceRulesRevision: Long,
    bookReplaceEnabledMap: Map<String, Boolean>,
    onTtsVoicesLoaded: (List<TtsVoiceOption>) -> Unit,
    onUpdateSpeechRate: (Double) -> Unit,
    onOpenTtsVoiceSheet: () -> Unit,
    isOpeningBook: Boolean,
    openingStageMessage: String,
    onCancelOpeningBook: () -> Unit,
    importProgress: BookImportProgress? = null,
) {
    val featureModules = readerSettings.featureModules
    val reduceMotion = LocalOmniReduceMotion.current
    val pushEnterMs = OmniMotion.resolveMotionDurationMs(OmniMotion.PAGE_PUSH_ENTER_MS, reduceMotion)
    val pushExitMs = OmniMotion.resolveMotionDurationMs(OmniMotion.PAGE_PUSH_EXIT_MS, reduceMotion)
    val sheetEnterMs = OmniMotion.resolveMotionDurationMs(OmniMotion.SHEET_ENTER_MS, reduceMotion)
    val sheetExitMs = OmniMotion.resolveMotionDurationMs(OmniMotion.SHEET_EXIT_MS, reduceMotion)

    AnimatedVisibility(
        visible = showAllNotesPage && openingBook == null,
        modifier = Modifier.fillMaxSize(),
        label = "OmniAllNotesPushTransition",
        enter = if (pushEnterMs == 0) {
            EnterTransition.None
        } else {
            slideInHorizontally(
                animationSpec = tween(durationMillis = pushEnterMs, easing = FastOutSlowInEasing),
                initialOffsetX = { it },
            ) + fadeIn(animationSpec = tween(durationMillis = pushEnterMs, easing = FastOutSlowInEasing))
        },
        exit = if (pushExitMs == 0) {
            ExitTransition.None
        } else {
            slideOutHorizontally(
                animationSpec = tween(durationMillis = pushExitMs, easing = FastOutSlowInEasing),
                targetOffsetX = { it },
            ) + fadeOut(animationSpec = tween(durationMillis = pushExitMs, easing = FastOutSlowInEasing))
        },
    ) {
        OmniReaderAllNotesOverlay(
            scope = scope,
            snackbarHostState = snackbarHostState,
            persistenceCoordinator = persistenceCoordinator,
            notes = allNotesSnapshot,
            allBooks = allBooks,
            onNotesUpdated = onNotesUpdated,
            onExportMarkdown = onExportAllNotesMarkdown,
            onOpenBookAtLocator = { targetBook, jumpLocator ->
                onOpenBookAtLocator(targetBook, jumpLocator)
            },
            onDismiss = onDismissAllNotes,
        )
    }

    if (showTrialHistoryDialog) {
        TrialHistoryDialog(
            trialHistoryBooks = trialHistoryBooks,
            appPalette = appPalette,
            onRequestClearAll = onRequestClearTrialHistory,
            onOpenBook = { item ->
                onDismissTrialHistory()
                onOpenBookAtLocator(item, null)
            },
            onPromoteToBookshelf = onPromoteToBookshelf,
            onDeleteTrialBook = { bookId ->
                scope.launch { maintenanceController.deleteTrialBook(bookId) }
            },
            onDismiss = onDismissTrialHistory,
        )
    }

    if (showClearTrialHistoryConfirm) {
        ClearTrialHistoryConfirmDialog(
            count = trialHistoryBooks.size,
            appPalette = appPalette,
            onConfirmClear = {
                val targets = trialHistoryBooks
                onDismissClearTrialHistoryConfirm()
                scope.launch {
                    maintenanceController.clearTrialHistory(targets)
                    snackbarHostState.showSnackbar("已清空浏览历史")
                }
            },
            onDismiss = onDismissClearTrialHistoryConfirm,
        )
    }

    if (showQuickImportSourceDialog) {
        QuickImportSourceDialog(
            jsonText = quickImportSourceJson,
            appPalette = appPalette,
            onJsonTextChange = onQuickImportSourceJsonChange,
            onConfirmImport = { payload ->
                onDismissQuickImportSource()
                onConfirmQuickImportSource(payload)
            },
            onImportFromFile = {
                onDismissQuickImportSource()
                onImportSourceFromFile()
            },
            onDismiss = onDismissQuickImportSource,
        )
    }

    if (blockedWebBookPrompt != null) {
        AlertDialog(
            onDismissRequest = onDismissBlockedWebBookPrompt,
            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
            containerColor = appPalette.surface,
            titleContentColor = appPalette.primaryText,
            textContentColor = appPalette.primaryText,
            title = {
                Text(
                    text = "暂不支持打开",
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 17.sp,
                )
            },
            text = {
                Text(
                    text = "《${blockedWebBookPrompt.title}》为非本地书籍。当前版本仅支持本地书籍阅读。",
                    fontSize = 14.sp,
                    color = appPalette.secondaryText,
                )
            },
            confirmButton = {
                TextButton(onClick = onDismissBlockedWebBookPrompt) {
                    Text("知道了", color = appPalette.accent, fontWeight = FontWeight.SemiBold)
                }
            },
        )
    }

    if (featureModules.ttsEnabled && lazyTtsController.isInitialized) {
        val activeEngine = lazyTtsController.peekEngine()
        val activeSleepTimer = lazyTtsController.peekSleepTimer()
        if (activeEngine != null && activeSleepTimer != null) {
            TtsFloatingBarHost(
                ttsEngine = activeEngine,
                ttsSpeechRate = readerSettings.ttsSpeechRate,
                sleepTimerController = activeSleepTimer,
                isDark = isReaderDark,
                onUpdateSpeechRate = onUpdateSpeechRate,
                onOpenVoiceAndSkipSheet = {
                    onOpenTtsVoiceSheet()
                    scope.launch {
                        onTtsVoicesLoaded(activeEngine.listAvailableVoices())
                    }
                },
                modifier = Modifier.align(Alignment.BottomCenter),
            )
        }
    }

    LaunchedEffect(
        replaceRules,
        replaceRulesRevision,
        bookReplaceEnabledMap,
    ) {
        val activeRules = replaceRules.filter { !it.deleted && it.enabled }
        val rev = replaceRulesRevision
        val enabledMap = bookReplaceEnabledMap
        lazyTtsController.setTextPreprocessor { bid, bTitle, rawText ->
            val bookEnabled = enabledMap[bid] ?: true
            if (!bookEnabled || activeRules.isEmpty()) {
                rawText
            } else {
                ReplaceRuleEngine.applyToText(
                    text = rawText,
                    rules = activeRules,
                    context = ReplaceRuleContext(
                        bookTitle = bTitle,
                        bookId = bid,
                        target = ReplaceRuleTarget.CONTENT,
                    ),
                    revision = rev,
                ).text
            }
        }
    }

    var showDelayedOpeningOverlay by remember { mutableStateOf(false) }
    LaunchedEffect(isOpeningBook) {
        if (!isOpeningBook) {
            showDelayedOpeningOverlay = false
        } else {
            delay(OmniMotion.BOOK_OPENING_OVERLAY_DELAY_MS.toLong())
            showDelayedOpeningOverlay = true
        }
    }

    AnimatedVisibility(
        visible = isOpeningBook && showDelayedOpeningOverlay,
        modifier = Modifier.fillMaxSize(),
        label = "OmniBookOpeningTransition",
        enter = if (sheetEnterMs == 0) {
            EnterTransition.None
        } else {
            fadeIn(animationSpec = tween(durationMillis = sheetEnterMs, easing = FastOutSlowInEasing))
        },
        exit = if (sheetExitMs == 0) {
            ExitTransition.None
        } else {
            fadeOut(animationSpec = tween(durationMillis = sheetExitMs, easing = FastOutSlowInEasing))
        },
    ) {
        BookOpeningOverlay(
            stageMessage = openingStageMessage,
            appPalette = appPalette,
            onCancel = {
                bookOpeningGuard.cancel("用户取消打开")
                onCancelOpeningBook()
            },
        )
    }

    AnimatedVisibility(
        visible = importProgress != null,
        modifier = Modifier.fillMaxSize(),
        label = "OmniBookImportProgressTransition",
        enter = if (sheetEnterMs == 0) {
            EnterTransition.None
        } else {
            fadeIn(animationSpec = tween(durationMillis = sheetEnterMs, easing = FastOutSlowInEasing))
        },
        exit = if (sheetExitMs == 0) {
            ExitTransition.None
        } else {
            fadeOut(animationSpec = tween(durationMillis = sheetExitMs, easing = FastOutSlowInEasing))
        },
    ) {
        val currentImport = importProgress
        if (currentImport != null) {
            BookImportProgressOverlay(
                progress = currentImport,
                appPalette = appPalette,
            )
        }
    }
}
