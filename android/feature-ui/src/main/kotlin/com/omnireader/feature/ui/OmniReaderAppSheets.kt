package com.omnireader.feature.ui

import android.content.Context
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.FeatureModuleConfig
import com.omnireader.core.model.NotesStatsSnapshot
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingStatsSnapshot
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.core.model.TtsVoiceOption
import com.omnireader.feature.ui.persistence.AndroidPersistenceFacade
import com.omnireader.feature.ui.persistence.BackupPreviewCounts
import com.omnireader.feature.ui.reader.AllBooksNotesExportModal
import com.omnireader.feature.ui.reader.copyTextToClipboard
import com.omnireader.feature.ui.source.ReplaceRulesSheet
import com.omnireader.feature.ui.stats.ReadingStatsModalSheet
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.transfer.LanTransferSheet
import com.omnireader.feature.ui.tts.TtsVoiceAndSkipSheet
import com.omnireader.feature.ui.tts.launchAndroidTtsSettings
import com.omnireader.feature.ui.tts.launchAndroidTtsVoiceInstall
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
internal fun OmniReaderGlobalSheets(
    context: Context,
    scope: CoroutineScope,
    snackbarHostState: SnackbarHostState,
    persistenceFacade: AndroidPersistenceFacade,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    bookshelfStateHolder: BookshelfStateHolder,
    featureModules: FeatureModuleConfig,
    openingBook: Book?,
    allBooks: List<Book>,
    isReaderDark: Boolean,
    lazyTtsController: LazyTtsController,
    showTtsVoiceSheet: Boolean,
    ttsVoices: List<TtsVoiceOption>,
    ttsSkipConfig: TtsSkipRuleConfig,
    onTtsSkipConfigChange: (TtsSkipRuleConfig) -> Unit,
    onDismissTtsVoiceSheet: () -> Unit,
    exportAllNotesMarkdown: String?,
    onClearExportAllNotesMarkdown: () -> Unit,
    onLaunchExportNotesFile: (String) -> Unit,
    showBackupDialog: Boolean,
    backupPreview: BackupPreviewCounts,
    backupBusy: Boolean,
    backupStatusMessage: String?,
    onExportBackup: () -> Unit,
    onImportBackup: () -> Unit,
    onDismissBackupDialog: () -> Unit,
    showLanTransfer: Boolean,
    onDismissLanTransfer: () -> Unit,
    onRefreshBookshelfGroupsAndBackup: suspend () -> Unit,
    onOpenBook: (Book) -> Unit,
    showReadingStatsSheet: Boolean,
    readingStatsSnapshot: ReadingStatsSnapshot,
    readingSessions: List<ReadingSessionRecord>,
    notesStats: NotesStatsSnapshot = NotesStatsSnapshot(),
    onOpenNotesManager: (() -> Unit)? = null,
    onOpenNotesForBook: ((String) -> Unit)? = null,
    onLaunchAllBooksNotesExport: () -> Unit,
    onDismissReadingStatsSheet: () -> Unit,
    showReplaceRulesSheet: Boolean,
    replaceRules: List<ReplaceRuleRecord>,
    bookReplaceEnabledMap: Map<String, Boolean>,
    onUpdateReplaceRulesState: (List<ReplaceRuleRecord>) -> Unit,
    onToggleBookReplaceEnabled: (String, Boolean) -> Unit,
    onDismissReplaceRulesSheet: () -> Unit,
) {
    val reduceMotion = LocalOmniReduceMotion.current
    val isWideScreen = LocalConfiguration.current.screenWidthDp >= 640
    val sheetEnterMs = OmniMotion.resolveMotionDurationMs(OmniMotion.SHEET_ENTER_MS, reduceMotion)
    val sheetExitMs = OmniMotion.resolveMotionDurationMs(OmniMotion.SHEET_EXIT_MS, reduceMotion)
    val dialogEnterScale = OmniMotion.resolveDialogEnterScale(reduceMotion)
    val overlayEnter = when {
        sheetEnterMs == 0 -> EnterTransition.None
        isWideScreen -> fadeIn(tween(sheetEnterMs, easing = FastOutSlowInEasing)) +
            scaleIn(tween(sheetEnterMs, easing = FastOutSlowInEasing), initialScale = dialogEnterScale)
        else -> fadeIn(tween(sheetEnterMs, easing = FastOutSlowInEasing)) +
            slideInVertically(tween(sheetEnterMs, easing = FastOutSlowInEasing)) { it / 6 }
    }
    val overlayExit = when {
        sheetExitMs == 0 -> ExitTransition.None
        isWideScreen -> fadeOut(tween(sheetExitMs, easing = FastOutSlowInEasing)) +
            scaleOut(tween(sheetExitMs, easing = FastOutSlowInEasing), targetScale = dialogEnterScale)
        else -> fadeOut(tween(sheetExitMs, easing = FastOutSlowInEasing)) +
            slideOutVertically(tween(sheetExitMs, easing = FastOutSlowInEasing)) { it / 6 }
    }

    if (showTtsVoiceSheet && featureModules.ttsEnabled) {
        val activeTtsEngine = lazyTtsController.peekEngine()
        if (activeTtsEngine != null) {
            val ttsSnap by activeTtsEngine.snapshot.collectAsState()
            var voiceFeedback by remember { mutableStateOf("") }
            TtsVoiceAndSkipSheet(
                voices = ttsVoices,
                selectedVoiceId = ttsSnap.selectedVoiceId,
                skipConfig = ttsSkipConfig,
                isDark = isReaderDark,
                currentPitch = ttsSnap.pitch,
                backgroundPlaybackEnabled = ttsSnap.backgroundPlaybackEnabled,
                currentSentencePreview = ttsSnap.currentSentenceText,
                statusFeedback = voiceFeedback,
                onSelectVoice = { vid ->
                    scope.launch {
                        val applied = activeTtsEngine.setVoiceId(vid)
                        persistenceFacade.saveTtsVoiceId(if (applied) vid else null)
                        voiceFeedback = "已使用系统默认音色"
                    }
                },
                onSelectPitch = { nextPitch ->
                    activeTtsEngine.setPitch(nextPitch)
                    voiceFeedback = "已调整音调为 ${String.format("%.2f", nextPitch)}x"
                },
                onToggleBackgroundPlayback = { enabled ->
                    activeTtsEngine.setBackgroundPlaybackEnabled(enabled)
                    voiceFeedback = if (enabled) "已开启后台播放" else "已关闭后台播放（切后台自动暂停）"
                },
                onPreviewVoice = { vid ->
                    scope.launch {
                        val ok = activeTtsEngine.previewVoice(vid)
                        if (ok) {
                            persistenceFacade.saveTtsVoiceId(vid)
                            voiceFeedback = "正在试听所选音色"
                        } else {
                            voiceFeedback = "该音色无法试听，已回退系统默认"
                        }
                    }
                },
                onDownloadVoicePack = {
                    val launched = launchAndroidTtsVoiceInstall(context)
                    voiceFeedback = if (launched) "已打开系统语音包下载" else "无法打开系统语音包设置"
                },
                onOpenSystemTtsSettings = {
                    val launched = launchAndroidTtsSettings(context)
                    voiceFeedback = if (launched) "已打开系统语音引擎设置" else "无法打开系统语音设置"
                },
                onSaveSkipConfig = { cfg ->
                    onTtsSkipConfigChange(cfg)
                    activeTtsEngine.setSkipRuleConfig(cfg)
                    scope.launch { persistenceFacade.saveTtsSkipRuleConfig(cfg) }
                },
                onDismiss = onDismissTtsVoiceSheet,
            )
        }
    }

    if (exportAllNotesMarkdown != null && openingBook == null) {
        AllBooksNotesExportModal(
            markdown = exportAllNotesMarkdown,
            onCopyAll = {
                copyTextToClipboard(context, "OmniReader 全部笔记", exportAllNotesMarkdown)
                onClearExportAllNotesMarkdown()
                scope.launch { snackbarHostState.showSnackbar("已复制全部笔记到剪贴板") }
            },
            onExportFile = {
                val stamp = SimpleDateFormat("yyyyMMdd_HHmm", Locale.getDefault()).format(Date())
                onLaunchExportNotesFile("OmniReader_Notes_$stamp.md")
            },
            onDismiss = onClearExportAllNotesMarkdown,
        )
    }

    if (showBackupDialog && openingBook == null && featureModules.syncAndBackupEnabled) {
        LocalBackupRestoreDialog(
            preview = backupPreview,
            busy = backupBusy,
            statusMessage = backupStatusMessage,
            onExportBackup = onExportBackup,
            onImportBackup = onImportBackup,
            onDismiss = onDismissBackupDialog,
        )
    }

    if (showLanTransfer && openingBook == null && featureModules.transferAndOpdsEnabled) {
        LanTransferSheet(
            existingBooksProvider = { bookshelfStateHolder.books.value },
            onBookImported = { book, isManagedCopy ->
                val merged = bookshelfStateHolder.addOrUpdateImportedBooks(listOf(book)).firstOrNull() ?: book
                persistenceCoordinator.upsertBook(merged, isManagedCopy = isManagedCopy)
                onRefreshBookshelfGroupsAndBackup()
            },
            onCopyAddress = { addr ->
                copyTextToClipboard(context, "OmniReader Wi-Fi 传书地址", addr)
                scope.launch { snackbarHostState.showSnackbar("已复制地址：$addr") }
            },
            onOpenBookById = { bookId ->
                val found = bookshelfStateHolder.books.value.firstOrNull { it.bookId == bookId }
                if (found != null) {
                    onOpenBook(found)
                }
            },
            onDismiss = onDismissLanTransfer,
        )
    }

    AnimatedVisibility(
        visible = showReadingStatsSheet && openingBook == null && featureModules.statsAndCustomStylingEnabled,
        modifier = Modifier.fillMaxSize(),
        label = "OmniReadingStatsOverlay",
        enter = overlayEnter,
        exit = overlayExit,
    ) {
        val progressMap = remember(allBooks) { buildBookProgressByKeyMap(allBooks) }
        ReadingStatsModalSheet(
            snapshot = readingStatsSnapshot,
            bookProgressByKey = progressMap,
            sessions = readingSessions,
            notesStats = notesStats,
            onOpenBook = { targetBookId ->
                val found = allBooks.firstOrNull { it.bookId == targetBookId }
                if (found != null) {
                    onDismissReadingStatsSheet()
                    onOpenBook(found)
                }
            },
            onOpenNotesManager = if (onOpenNotesManager != null) {
                {
                    onDismissReadingStatsSheet()
                    onOpenNotesManager()
                }
            } else {
                null
            },
            onOpenNotesForBook = if (onOpenNotesForBook != null) {
                { bookId ->
                    onDismissReadingStatsSheet()
                    onOpenNotesForBook(bookId)
                }
            } else {
                null
            },
            onDismiss = onDismissReadingStatsSheet,
        )
    }

    AnimatedVisibility(
        visible = showReplaceRulesSheet,
        modifier = Modifier.fillMaxSize(),
        label = "OmniReplaceRulesOverlay",
        enter = overlayEnter,
        exit = overlayExit,
    ) {
        val ctxBook = openingBook
        ReplaceRulesSheet(
            rules = replaceRules,
            currentBookId = ctxBook?.bookId,
            currentBookTitle = ctxBook?.title.orEmpty(),
            bookReplaceEnabled = if (ctxBook != null) (bookReplaceEnabledMap[ctxBook.bookId] ?: true) else true,
            onToggleBookReplaceEnabled = if (ctxBook != null) {
                { enabled -> onToggleBookReplaceEnabled(ctxBook.bookId, enabled) }
            } else {
                null
            },
            onUpsertRule = { rule ->
                scope.launch {
                    persistenceCoordinator.upsertReplaceRule(rule)
                    onUpdateReplaceRulesState(persistenceCoordinator.listActiveReplaceRules())
                }
            },
            onToggleRuleEnabled = { id, enabled ->
                scope.launch {
                    persistenceCoordinator.setReplaceRuleEnabled(id, enabled)
                    onUpdateReplaceRulesState(persistenceCoordinator.listActiveReplaceRules())
                }
            },
            onDeleteRule = { id ->
                scope.launch {
                    persistenceCoordinator.softDeleteReplaceRule(id)
                    onUpdateReplaceRulesState(persistenceCoordinator.listActiveReplaceRules())
                }
            },
            onImportRules = { imported ->
                scope.launch {
                    persistenceCoordinator.upsertReplaceRules(imported)
                    onUpdateReplaceRulesState(persistenceCoordinator.listActiveReplaceRules())
                }
            },
            onExportJson = { json ->
                copyTextToClipboard(context, "OmniReader 替换净化规则", json)
            },
            onDismiss = onDismissReplaceRulesSheet,
        )
    }
}

private fun buildBookProgressByKeyMap(books: List<Book>): Map<String, Double> = buildMap {
    for (b in books) {
        put(b.bookId, b.progressRatio)
        val fp = b.partialHash.orEmpty()
        if (fp.isNotBlank()) put(fp, b.progressRatio)
    }
}
