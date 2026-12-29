package com.omnireader.feature.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.sync.FullSyncSummary
import com.omnireader.core.sync.StandardWebDavClient
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.SyncCredentialStore
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.feature.ui.notes.AllNotesScreen
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import com.omnireader.feature.ui.persistence.BackupPreviewCounts
import com.omnireader.feature.ui.persistence.LocalBackupManager
import com.omnireader.feature.ui.reader.copyTextToClipboard
import com.omnireader.feature.ui.settings.AppCacheManager
import com.omnireader.feature.ui.settings.SettingsCategoryNavRail
import com.omnireader.feature.ui.settings.displayTitle
import com.omnireader.feature.ui.settings.toSettingsSubPage
import com.omnireader.feature.ui.settings.toSplitCategoryOrNull
import com.omnireader.feature.ui.settings.SettingsOverviewStats
import com.omnireader.feature.ui.settings.SettingsScreen
import com.omnireader.feature.ui.settings.SUPPORT_AUTHOR_AFDIAN_URL
import com.omnireader.feature.ui.settings.SettingsSplitCategory
import com.omnireader.feature.ui.settings.SettingsSplitDetailPane
import com.omnireader.feature.ui.settings.SettingsSubPage
import com.omnireader.feature.ui.settings.SettingsSubPageScaffold
import com.omnireader.feature.ui.settings.SupportAuthorContent
import com.omnireader.feature.ui.settings.resolveSettingsPaneLayout
import com.omnireader.feature.ui.sync.WebDavSyncPanel
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.SettingsSubPageTransitionMode
import com.omnireader.feature.ui.theme.omniSurfacePalette
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.roundToInt

@Composable
internal fun OmniReaderSettingsRouter(
    context: Context,
    scope: CoroutineScope,
    snackbarHostState: SnackbarHostState,
    sqliteStore: AndroidSqlitePersistenceStore,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    bookshelfStateHolder: BookshelfStateHolder,
    localBackupManagerProvider: () -> LocalBackupManager,
    credentialStore: SyncCredentialStore,
    settingsSubPage: SettingsSubPage,
    onSettingsSubPageChange: (SettingsSubPage) -> Unit,
    settingsOverview: SettingsOverviewStats,
    readerSettings: ReaderSettings,
    replaceRuleCount: Int,
    webDavConfig: WebDavConfig?,
    onWebDavConfigChange: (WebDavConfig) -> Unit,
    syncCoordinator: SyncCoordinator?,
    cacheSizeBytes: Long,
    onCacheSizeBytesChange: (Long) -> Unit,
    appVersionName: String,
    allBooks: List<Book>,
    onSetActiveBook: (Book) -> Unit,
    backupPreview: BackupPreviewCounts,
    onBackupPreviewChange: (BackupPreviewCounts) -> Unit,
    backupBusy: Boolean,
    backupStatusMessage: String?,
    onUpdateSettings: (ReaderSettings) -> Unit,
    onRefreshReadingStats: suspend () -> Unit,
    onShowReadingStatsSheet: () -> Unit,
    onOpenTtsSettings: () -> Unit = {},
    onShowReplaceRulesSheet: () -> Unit,
    onShowLanTransfer: () -> Unit,
    onImportLocalBooks: () -> Unit = {},
    onShowBackupDialog: () -> Unit,
    onExportAllNotes: () -> Unit,
    onOpenAllNotesLoaded: (List<HighlightNoteRecord>) -> Unit,
    notesSnapshot: List<HighlightNoteRecord> = emptyList(),
    notesInitialBookId: String? = null,
    onNotesUpdated: (List<HighlightNoteRecord>) -> Unit = {},
    onExportBookMarkdown: (bookTitle: String, markdown: String) -> Unit = { _, _ -> },
    onOpenBookAtLocator: (Book, Locator) -> Unit = { _, _ -> },
    onLaunchImportSourcesFile: () -> Unit,
    onExportBackup: () -> Unit,
    onImportBackup: () -> Unit,
    onRunFullCloudSync: suspend (SyncCoordinator, WebDavConfig) -> FullSyncSummary,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val featureModules = readerSettings.featureModules
    val webDavConfigured = webDavConfig != null && webDavConfig.baseUrl.isNotBlank()
    val cacheSizeLabel = AppCacheManager.formatBytes(cacheSizeBytes)
    val appVersionLabel = "v$appVersionName"

    val openReadingStatsAction = {
        if (featureModules.statsAndCustomStylingEnabled) {
            scope.launch {
                onRefreshReadingStats()
                onShowReadingStatsSheet()
            }
        }
        Unit
    }
    val openLocalBackupAction = {
        if (featureModules.syncAndBackupEnabled) {
            scope.launch {
                onBackupPreviewChange(
                    withContext(Dispatchers.IO) { localBackupManagerProvider().collectPreviewCounts() },
                )
            }
            onShowBackupDialog()
        }
    }
    val openAllNotesAction = {
        scope.launch {
            val loaded = withContext(Dispatchers.IO) {
                persistenceCoordinator.loadAllActiveHighlights(allBooks)
            }
            onOpenAllNotesLoaded(loaded)
        }
        Unit
    }
    val clearCacheAction = {
        scope.launch {
            val freed = AppCacheManager.clearAllCache(context)
            onCacheSizeBytesChange(AppCacheManager.computeCacheSizeBytes(context))
            snackbarHostState.showSnackbar(
                if (freed > 0L) "已清理 ${AppCacheManager.formatBytes(freed)} 缓存"
                else "暂无可清理缓存",
            )
        }
        Unit
    }

    val renderNotesBody: @Composable () -> Unit = {
        LaunchedEffect(allBooks.size) {
            val loaded = withContext(Dispatchers.IO) {
                persistenceCoordinator.loadAllActiveHighlights(allBooks)
            }
            onNotesUpdated(loaded)
        }
        OmniReaderAllNotesOverlay(
            scope = scope,
            snackbarHostState = snackbarHostState,
            persistenceCoordinator = persistenceCoordinator,
            notes = notesSnapshot,
            allBooks = allBooks,
            initialBookId = notesInitialBookId,
            showTopBackButton = false,
            applyStatusBarsPadding = false,
            onNotesUpdated = onNotesUpdated,
            onExportMarkdown = onExportAllNotes,
            onExportBookMarkdown = onExportBookMarkdown,
            onCopyText = { label, text ->
                copyTextToClipboard(context, label, text)
                scope.launch { snackbarHostState.showSnackbar("已复制到剪贴板") }
            },
            onOpenBookAtLocator = onOpenBookAtLocator,
            onDismiss = { onSettingsSubPageChange(SettingsSubPage.NONE) },
        )
    }

    val renderWebDavBody: @Composable ((@Composable () -> Unit)?) -> Unit = { splitToolsSection ->
        WebDavSyncPanel(
            credentialStore = credentialStore,
            onConfigSaved = onWebDavConfigChange,
            backupSection = {
                LocalBackupCard(
                    preview = backupPreview,
                    busy = backupBusy,
                    statusMessage = backupStatusMessage,
                    onExportBackup = onExportBackup,
                    onImportBackup = onImportBackup,
                )
            },
            toolsSection = splitToolsSection,
            onSyncNowClick = { freshCfg ->
                val cfg = freshCfg.takeIf { it.baseUrl.isNotBlank() }
                    ?: webDavConfig
                    ?: return@WebDavSyncPanel "请先保存 WebDAV 配置"
                val coordinator = if (syncCoordinator != null && cfg == webDavConfig) {
                    syncCoordinator
                } else {
                    SyncCoordinator(StandardWebDavClient(cfg))
                }
                onRunFullCloudSync(coordinator, cfg).formatSummaryText()
            },
            showHeader = false,
            modifier = Modifier.fillMaxSize(),
        )
    }

    val openSupportAuthorInBrowser: () -> Unit = {
        val opened = runCatching {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(SUPPORT_AUTHOR_AFDIAN_URL)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }.isSuccess
        if (!opened) {
            scope.launch { snackbarHostState.showSnackbar("未能打开浏览器，请复制链接后手动访问") }
        }
    }

    val copySupportAuthorLink: () -> Unit = {
        copyTextToClipboard(context, "爱发电链接", SUPPORT_AUTHOR_AFDIAN_URL)
        scope.launch { snackbarHostState.showSnackbar("已复制爱发电链接") }
    }

    val reduceMotion = LocalOmniReduceMotion.current

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
    ) {
        val layout = resolveSettingsPaneLayout(maxWidth.value)
        val transitionMode = OmniMotion.resolveSubPageTransitionMode(
            isSplitPane = layout.isSplitPane,
            reduceMotion = reduceMotion,
        )
        if (!layout.isSplitPane) {
            AnimatedContent(
                targetState = settingsSubPage,
                modifier = Modifier.fillMaxSize(),
                label = "OmniSettingsSubPageStack",
                transitionSpec = {
                    if (transitionMode != SettingsSubPageTransitionMode.STACK_PUSH || initialState == targetState) {
                        (EnterTransition.None togetherWith ExitTransition.None)
                            .using(SizeTransform(clip = true))
                    } else {
                        val enterMs = OmniMotion.resolveMotionDurationMs(
                            baseMs = OmniMotion.PAGE_PUSH_ENTER_MS,
                            reduceMotion = reduceMotion,
                        )
                        val exitMs = OmniMotion.resolveMotionDurationMs(
                            baseMs = OmniMotion.PAGE_PUSH_EXIT_MS,
                            reduceMotion = reduceMotion,
                        )
                        val isPush = initialState == SettingsSubPage.NONE && targetState != SettingsSubPage.NONE
                        val isPop = initialState != SettingsSubPage.NONE && targetState == SettingsSubPage.NONE
                        when {
                            isPush -> ContentTransform(
                                targetContentEnter = slideInHorizontally(
                                    animationSpec = tween(enterMs, easing = FastOutSlowInEasing),
                                    initialOffsetX = { fullWidth -> fullWidth },
                                ) + fadeIn(animationSpec = tween(enterMs, easing = FastOutSlowInEasing)),
                                initialContentExit = slideOutHorizontally(
                                    animationSpec = tween(enterMs, easing = FastOutSlowInEasing),
                                    targetOffsetX = { fullWidth ->
                                        -(fullWidth * OmniMotion.PAGE_PARALLAX_RATIO).roundToInt()
                                    },
                                ) + fadeOut(animationSpec = tween(enterMs, easing = FastOutSlowInEasing)),
                                targetContentZIndex = 1f,
                            ).using(SizeTransform(clip = true))

                            isPop -> ContentTransform(
                                targetContentEnter = slideInHorizontally(
                                    animationSpec = tween(exitMs, easing = FastOutSlowInEasing),
                                    initialOffsetX = { fullWidth ->
                                        -(fullWidth * OmniMotion.PAGE_PARALLAX_RATIO).roundToInt()
                                    },
                                ) + fadeIn(animationSpec = tween(exitMs, easing = FastOutSlowInEasing)),
                                initialContentExit = slideOutHorizontally(
                                    animationSpec = tween(exitMs, easing = FastOutSlowInEasing),
                                    targetOffsetX = { fullWidth -> fullWidth },
                                ) + fadeOut(animationSpec = tween(exitMs, easing = FastOutSlowInEasing)),
                                targetContentZIndex = 0f,
                            ).using(SizeTransform(clip = true))

                            else -> (fadeIn(animationSpec = tween(exitMs, easing = FastOutSlowInEasing))
                                togetherWith fadeOut(animationSpec = tween(exitMs, easing = FastOutSlowInEasing)))
                                .using(SizeTransform(clip = true))
                        }
                    }
                },
            ) { currentSubPage ->
                val activeCat = currentSubPage.toSplitCategoryOrNull()
                if (activeCat == null) {
                    SettingsScreen(
                        overview = settingsOverview,
                        readerSettings = readerSettings,
                        webDavConfigured = webDavConfigured,
                        cacheSizeLabel = cacheSizeLabel,
                        appVersionLabel = appVersionLabel,
                        onSelectCategory = { cat -> onSettingsSubPageChange(cat.toSettingsSubPage()) },
                        onOpenReadingStats = openReadingStatsAction,
                        onOpenAllNotes = openAllNotesAction,
                        modifier = Modifier.fillMaxSize(),
                    )
                } else {
                    SettingsSubPageScaffold(
                        title = activeCat.displayTitle(featureModules.syncAndBackupEnabled),
                        onBack = { onSettingsSubPageChange(SettingsSubPage.NONE) },
                    ) {
                        SettingsSplitDetailPane(
                            activeCategory = activeCat,
                            overview = settingsOverview,
                            readerSettings = readerSettings,
                            replaceRuleCount = replaceRuleCount,
                            cacheSizeLabel = cacheSizeLabel,
                            appVersionLabel = appVersionLabel,
                            onUpdateSettings = onUpdateSettings,
                            onOpenReadingStats = openReadingStatsAction,
                            onOpenTtsSettings = onOpenTtsSettings,
                            onOpenReplaceRules = onShowReplaceRulesSheet,
                            onOpenLanTransfer = onShowLanTransfer,
                            onImportLocalBooks = onImportLocalBooks,
                            onOpenSyncBackup = { onSettingsSubPageChange(SettingsSubPage.WEBDAV_SYNC) },
                            onOpenAllNotes = openAllNotesAction,
                            onExportAllNotes = onExportAllNotes,
                            onClearCache = clearCacheAction,
                            onOpenSupportAuthorBrowser = openSupportAuthorInBrowser,
                            onCopySupportAuthorLink = copySupportAuthorLink,
                            renderWebDavBody = renderWebDavBody,
                            renderNotesBody = renderNotesBody,
                            showHeader = false,
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                }
            }
        } else {
            var localCategory by rememberSaveable { mutableStateOf(SettingsSplitCategory.READING_INTERACTION) }
            LaunchedEffect(localCategory) {
                if (localCategory == SettingsSplitCategory.SOURCES_CONTENT) {
                    localCategory = SettingsSplitCategory.READING_INTERACTION
                }
            }
            val activeCategory = settingsSubPage.toSplitCategoryOrNull() ?: localCategory
            Row(modifier = Modifier.fillMaxSize()) {
                SettingsCategoryNavRail(
                    activeCategory = activeCategory,
                    overview = settingsOverview,
                    readerSettings = readerSettings,
                    webDavConfigured = webDavConfigured,
                    cacheSizeLabel = cacheSizeLabel,
                    appVersionLabel = appVersionLabel,
                    onSelectCategory = { nextCategory ->
                        localCategory = nextCategory
                        onSettingsSubPageChange(nextCategory.toSettingsSubPage())
                    },
                    modifier = Modifier
                        .width(layout.leftPaneWidthDp.dp)
                        .fillMaxHeight(),
                )
                Box(
                    modifier = Modifier
                        .width(OmniShapeTokens.HAIRLINE_WIDTH)
                        .fillMaxHeight()
                        .background(surfacePal.inkHairline),
                )
                SettingsSplitDetailPane(
                    activeCategory = activeCategory,
                    overview = settingsOverview,
                    readerSettings = readerSettings,
                    replaceRuleCount = replaceRuleCount,
                    cacheSizeLabel = cacheSizeLabel,
                    appVersionLabel = appVersionLabel,
                    onUpdateSettings = onUpdateSettings,
                    onOpenReadingStats = openReadingStatsAction,
                    onOpenTtsSettings = onOpenTtsSettings,
                    onOpenReplaceRules = onShowReplaceRulesSheet,
                    onOpenLanTransfer = onShowLanTransfer,
                    onImportLocalBooks = onImportLocalBooks,
                    onOpenSyncBackup = {
                        localCategory = SettingsSplitCategory.SYNC_BACKUP_NOTES
                        onSettingsSubPageChange(SettingsSubPage.WEBDAV_SYNC)
                    },
                    onOpenAllNotes = openAllNotesAction,
                    onExportAllNotes = onExportAllNotes,
                    onClearCache = clearCacheAction,
                    onOpenSupportAuthorBrowser = openSupportAuthorInBrowser,
                    onCopySupportAuthorLink = copySupportAuthorLink,
                    renderWebDavBody = renderWebDavBody,
                    renderNotesBody = renderNotesBody,
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight(),
                )
            }
        }
    }
}

@Composable
internal fun OmniReaderAllNotesOverlay(
    scope: CoroutineScope,
    snackbarHostState: SnackbarHostState,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    notes: List<HighlightNoteRecord>,
    allBooks: List<Book>,
    onNotesUpdated: (List<HighlightNoteRecord>) -> Unit,
    onExportMarkdown: () -> Unit,
    onOpenBookAtLocator: (Book, Locator) -> Unit,
    onDismiss: () -> Unit,
    initialBookId: String? = null,
    showTopBackButton: Boolean = true,
    applyStatusBarsPadding: Boolean = true,
    onCopyText: (label: String, text: String) -> Unit = { _, _ -> },
    onExportBookMarkdown: (bookTitle: String, markdown: String) -> Unit = { _, _ -> },
) {
    AllNotesScreen(
        notes = notes,
        books = allBooks,
        initialBookId = initialBookId,
        showTopBackButton = showTopBackButton,
        applyStatusBarsPadding = applyStatusBarsPadding,
        onBack = onDismiss,
        onExportMarkdown = onExportMarkdown,
        onCopyText = onCopyText,
        onExportBookMarkdown = onExportBookMarkdown,
        onDeleteAllNotesForBook = { _, noteIds ->
            scope.launch {
                withContext(Dispatchers.IO) {
                    val now = System.currentTimeMillis()
                    for (id in noteIds) {
                        persistenceCoordinator.deleteHighlight(id, now)
                    }
                }
                onNotesUpdated(
                    withContext(Dispatchers.IO) {
                        persistenceCoordinator.loadAllActiveHighlights(allBooks)
                    },
                )
                snackbarHostState.showSnackbar("已清空 ${noteIds.size} 条笔记")
            }
        },
        onJumpToNote = { note ->
            val targetBook = allBooks.firstOrNull { it.bookId == note.bookId }
            if (targetBook == null) {
                scope.launch { snackbarHostState.showSnackbar("该书籍已从书架移除，无法打开原文") }
            } else {
                scope.launch {
                    val localPath = targetBook.localPath
                    val localExists = if (targetBook.sourceType == BookOriginType.LOCAL) {
                        !localPath.isNullOrBlank() && withContext(Dispatchers.IO) { File(localPath).exists() }
                    } else {
                        true
                    }
                    if (!localExists) {
                        snackbarHostState.showSnackbar("本地文件不存在，无法打开《${targetBook.title}》")
                    } else {
                        onDismiss()
                        val jumpLocator = Locator(
                            format = targetBook.format,
                            chapterIndex = note.chapterIndex,
                            chapterTitle = note.chapterTitle,
                            charOffset = note.startCharOffset,
                            progressRatio = targetBook.progressRatio,
                            epubCfi = note.cfiRange,
                            anchorText = note.quoteText.take(32),
                        )
                        onOpenBookAtLocator(targetBook, jumpLocator)
                    }
                }
            }
        },
        onUpdateNote = { id, nextText, nextColor ->
            scope.launch {
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.updateHighlightNoteAndColor(id, nextText, nextColor)
                }
                onNotesUpdated(
                    withContext(Dispatchers.IO) {
                        persistenceCoordinator.loadAllActiveHighlights(allBooks)
                    },
                )
            }
        },
        onDeleteNote = { id ->
            scope.launch {
                withContext(Dispatchers.IO) {
                    persistenceCoordinator.deleteHighlight(id)
                }
                onNotesUpdated(
                    withContext(Dispatchers.IO) {
                        persistenceCoordinator.loadAllActiveHighlights(allBooks)
                    },
                )
            }
        },
        modifier = Modifier.fillMaxSize(),
    )
}
