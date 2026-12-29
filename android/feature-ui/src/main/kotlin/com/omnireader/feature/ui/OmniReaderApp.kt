package com.omnireader.feature.ui

import android.content.Context
import android.provider.Settings
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.Surface
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.windowsizeclass.WindowWidthSizeClass
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.omnireader.feature.ui.reader.BookImportProgress
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.InMemoryPersistenceStore
import com.omnireader.core.sync.InMemoryCredentialStore
import com.omnireader.core.sync.SyncCredentialStore
import com.omnireader.engine.reader.ReaderEngineRouter
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import com.omnireader.feature.ui.reader.SystemBarsAppearanceEffect
import com.omnireader.feature.ui.reader.resolveTxtThemeColors
import com.omnireader.feature.ui.settings.SettingsSubPage
import com.omnireader.feature.ui.theme.BookMorphOrigin
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.LocalOmniReduceMotionPreference
import com.omnireader.feature.ui.theme.LocalOmniSetReduceMotionPreference
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGlobalThemeHolder
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.omniSurfacePalette
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun OmniReaderApp(
    windowWidthSizeClass: WindowWidthSizeClass,
    importedBooks: List<Book> = emptyList(),
    bookshelfStateHolder: BookshelfStateHolder = remember { BookshelfStateHolder(emptyList()) },
    onImportTxtClick: (() -> Unit)? = null,
    importProgress: BookImportProgress? = null,
    importStatusMessage: String? = null,
    onDismissImportStatus: () -> Unit = {},
    credentialStore: SyncCredentialStore = remember { InMemoryCredentialStore() },
    persistenceCoordinator: AppStatePersistenceCoordinator = remember {
        AppStatePersistenceCoordinator(InMemoryPersistenceStore())
    },
    sqliteStoreOverride: AndroidSqlitePersistenceStore? = null,
    engineRouter: ReaderEngineRouter = remember { ReaderEngineRouter() },
    isDebugBuild: Boolean = false,
    appVersionName: String = "1.3.0",
) {
    val context = LocalContext.current
    val uiPrefs = remember(context) {
        runCatching { context.getSharedPreferences("omni_ui_prefs", Context.MODE_PRIVATE) }.getOrNull()
    }
    var reduceMotionUserPref by remember(uiPrefs) {
        mutableStateOf(uiPrefs?.getBoolean("reduce_motion", false) ?: false)
    }
    val systemAnimationsDisabled = remember(context) {
        runCatching {
            Settings.Global.getFloat(
                context.contentResolver,
                Settings.Global.ANIMATOR_DURATION_SCALE,
                1f,
            ) == 0f
        }.getOrDefault(false)
    }
    val effectiveReduceMotion = OmniMotion.resolveEffectiveReduceMotion(
        userPreference = reduceMotionUserPref,
        systemAnimationsDisabled = systemAnimationsDisabled,
    )
    val setReduceMotionPref: (Boolean) -> Unit = remember(uiPrefs) {
        { enabled ->
            reduceMotionUserPref = enabled
            runCatching { uiPrefs?.edit()?.putBoolean("reduce_motion", enabled)?.apply() }
        }
    }

    val appState = rememberOmniReaderAppState(
        context = context,
        bookshelfStateHolder = bookshelfStateHolder,
        credentialStore = credentialStore,
        persistenceCoordinator = persistenceCoordinator,
        sqliteStoreOverride = sqliteStoreOverride,
    )
    val launchers = rememberOmniReaderAppLaunchers(appState)
    val allBooks by bookshelfStateHolder.books.collectAsState()
    val syncCoordinator = remember(appState.webDavConfig) {
        appState.syncCoordinatorForConfig(appState.webDavConfig)
    }
    val sessionControllers = rememberReaderSessionControllers(
        activeBook = appState.activeBook,
        webDavConfig = appState.webDavConfig,
        readerSettings = appState.readerSettings,
        persistenceCoordinator = appState.persistenceFacade.coordinator,
        persistenceFacade = appState.persistenceFacade,
        snackbarHostState = appState.snackbarHostState,
        onRefreshReadingStats = { appState.refreshReadingStats() },
    )

    OmniReaderAppEffects(
        appState = appState,
        allBooks = allBooks,
        importedBooks = importedBooks,
        importStatusMessage = importStatusMessage,
        onDismissImportStatus = onDismissImportStatus,
        syncCoordinator = syncCoordinator,
        readingTimerTracker = sessionControllers.readingTimerTracker,
        isDebugBuild = isDebugBuild,
    )

    val systemDark = isSystemInDarkTheme()
    val isAppDark = when (appState.readerSettings.darkMode) {
        "dark" -> true
        "light" -> false
        else -> systemDark
    }
    val appThemeId = appState.readerSettings.appTheme
    OmniGlobalThemeHolder.activeThemeId = appThemeId
    val appPalette = omniSurfacePalette(isAppDark, appThemeId).toWeReadPalette()
    val weReadScheme = if (isAppDark) {
        darkColorScheme(
            primary = appPalette.accent,
            onPrimary = Color.White,
            background = appPalette.canvas,
            onBackground = appPalette.primaryText,
            surface = appPalette.surface,
            onSurface = appPalette.primaryText,
            onSurfaceVariant = appPalette.secondaryText,
            outline = appPalette.hairline,
        )
    } else {
        lightColorScheme(
            primary = appPalette.accent,
            onPrimary = Color.White,
            background = appPalette.canvas,
            onBackground = appPalette.primaryText,
            surface = appPalette.surface,
            onSurface = appPalette.primaryText,
            onSurfaceVariant = appPalette.secondaryText,
            outline = appPalette.hairline,
        )
    }

    if (appState.activeBook == null) {
        SystemBarsAppearanceEffect(isDarkTheme = isAppDark)
    }

    val visibleShelfBooks = remember(allBooks) { allBooks.filter { it.inBookshelf } }
    val trialHistoryBooks = remember(allBooks) {
        allBooks.filter { !it.inBookshelf }.sortedByDescending { it.lastReadAt }
    }
    val settingsOverview = remember(
        appState.readingStatsSnapshot.totalDurationSec,
        appState.readingSessions,
        visibleShelfBooks,
        appState.backupPreview,
    ) {
        appState.buildSettingsOverview(visibleShelfBooks)
    }

    val bookMorphLaunchState = remember { BookMorphLaunchState() }

    CompositionLocalProvider(
        LocalWeReadPalette provides appPalette,
        LocalOmniReduceMotion provides effectiveReduceMotion,
        LocalOmniReduceMotionPreference provides reduceMotionUserPref,
        LocalOmniSetReduceMotionPreference provides setReduceMotionPref,
        LocalBookMorphLaunchState provides bookMorphLaunchState,
    ) {
        MaterialTheme(colorScheme = weReadScheme) {
            key(appThemeId) {
            Surface(color = appPalette.canvas, modifier = Modifier.fillMaxSize()) {
                SharedTransitionLayout(modifier = Modifier.fillMaxSize()) {
                Box(modifier = Modifier.fillMaxSize()) {
                    AnimatedContent(
                        targetState = appState.activeBook,
                        contentKey = { it?.bookId ?: "__main_shell__" },
                        modifier = Modifier.fillMaxSize(),
                        transitionSpec = {
                            val fadeMs = OmniMotion.resolveMotionDurationMs(
                                baseMs = OmniMotion.BOOK_MORPH_FADE_MS,
                                reduceMotion = effectiveReduceMotion,
                            )
                            if (fadeMs == 0) {
                                EnterTransition.None togetherWith ExitTransition.None
                            } else if (targetState != null) {
                                fadeIn(
                                    animationSpec = tween(fadeMs, easing = FastOutSlowInEasing),
                                ) togetherWith (
                                    fadeOut(
                                        animationSpec = tween((fadeMs * 0.8f).toInt(), easing = FastOutSlowInEasing),
                                    ) + scaleOut(
                                        targetScale = OmniMotion.SHELF_BG_DEPTH_SCALE,
                                        animationSpec = tween(fadeMs, easing = FastOutSlowInEasing),
                                    )
                                )
                            } else {
                                (
                                    fadeIn(
                                        animationSpec = tween(fadeMs, easing = FastOutSlowInEasing),
                                    ) + scaleIn(
                                        initialScale = OmniMotion.SHELF_BG_DEPTH_SCALE,
                                        animationSpec = tween(fadeMs, easing = FastOutSlowInEasing),
                                    )
                                ) togetherWith fadeOut(
                                    animationSpec = tween((fadeMs * 0.8f).toInt(), easing = FastOutSlowInEasing),
                                )
                            }
                        },
                        label = "OmniBookCoverMorphTransition",
                    ) { openingBook ->
                    CompositionLocalProvider(
                        LocalBookSharedTransitionScope provides this@SharedTransitionLayout,
                        LocalBookAnimatedVisibilityScope provides this@AnimatedContent,
                    ) {
                    if (openingBook != null) {
                        val readerPaperBg = remember(appState.readerSettings.theme, appState.customThemes) {
                            Color(resolveTxtThemeColors(appState.readerSettings.theme, appState.customThemes).bgInt)
                        }
                        var readerMountReady by remember(openingBook.bookId) {
                            mutableStateOf(effectiveReduceMotion)
                        }
                        val sharedScope = this@SharedTransitionLayout
                        LaunchedEffect(openingBook.bookId, effectiveReduceMotion) {
                            if (!readerMountReady) {
                                // Wait for the sharedBounds opening morph to land at final 1:1 full-screen
                                // bounds (capped at 280ms) before mounting ReaderSessionHost so body text
                                // never pops or scales mid-flight.
                                delay(48L)
                                withTimeoutOrNull(240L) {
                                    snapshotFlow { sharedScope.isTransitionActive }.first { !it }
                                }
                                readerMountReady = true
                            }
                        }
                        Box(
                            modifier = Modifier
                                .omniBookCoverSharedBounds(
                                    bookId = openingBook.bookId,
                                    clipShape = RoundedCornerShape(0.dp),
                                )
                                .fillMaxSize()
                                .background(readerPaperBg),
                        ) {
                        if (readerMountReady) {
                        ReaderSessionHost(
                            openingBook = openingBook,
                            windowWidthSizeClass = windowWidthSizeClass,
                            engineRouter = engineRouter,
                            readerSettings = appState.readerSettings,
                            syncCoordinator = syncCoordinator,
                            webDavConfig = appState.webDavConfig,
                            persistenceCoordinator = appState.persistenceFacade.coordinator,
                            replaceRules = appState.replaceRules,
                            replaceRulesRevision = appState.replaceRulesRevision,
                            bookReplaceEnabled = appState.bookReplaceEnabledMap[openingBook.bookId] ?: true,
                            onOpenReplaceRulesClick = { appState.showReplaceRulesSheet = true },
                            customThemes = appState.customThemes,
                            onUpsertCustomTheme = { appState.upsertCustomTheme(it) },
                            onDeleteCustomTheme = { appState.deleteCustomTheme(it) },
                            fallbackSampleText = SAMPLE_TXT_CONTENT,
                            readingTimerTracker = sessionControllers.readingTimerTracker,
                            lazyTtsController = sessionControllers.lazyTtsController,
                            onTtsSkipConfigLoaded = { appState.ttsSkipConfig = it },
                            onUpdatePageTurnMode = { appState.updateReaderPageTurnMode(it) },
                            onUpdateReaderSettings = { appState.updateReaderSettings(it) },
                            onBookMetadataUpdated = { updatedBook ->
                                bookshelfStateHolder.updateBookMetadata(updatedBook)
                                if (appState.activeBook?.bookId == updatedBook.bookId) {
                                    appState.activeBook = updatedBook
                                }
                            },
                            onPromoteToBookshelf = { appState.promoteBookToBookshelf(it) },
                            onSaveProgress = { book, loc ->
                                appState.saveBookProgress(
                                    book = book,
                                    locator = loc,
                                    readingTimerTracker = sessionControllers.readingTimerTracker,
                                )
                            },
                            onRegisterOverlayDismiss = { appState.activeReaderOverlayDismiss = it },
                            onBack = {
                                appState.activeBook = null
                            },
                        )
                        }
                        }
                    } else {
                        val visibleDestinations = remember(appState.readerSettings.featureModules.statsAndCustomStylingEnabled) {
                            appState.visibleDestinations()
                        }
                        WeReadMainShell(
                            selectedDestination = appState.selectedDestination,
                            visibleDestinations = visibleDestinations,
                            onSelectDestination = { appState.selectDestination(it) },
                        ) { contentModifier ->
                            val tabShiftPx = with(LocalDensity.current) {
                                OmniMotion.TAB_SHIFT_DP.dp.roundToPx()
                            }
                            val tabDurationMs = OmniMotion.resolveMotionDurationMs(
                                baseMs = OmniMotion.TAB_SWITCH_MS,
                                reduceMotion = effectiveReduceMotion,
                            )
                            Box(modifier = contentModifier) {
                                AnimatedContent(
                                    targetState = appState.selectedDestination,
                                    modifier = Modifier.fillMaxSize(),
                                    label = "OmniTopLevelTabTransition",
                                    transitionSpec = {
                                        val direction = OmniMotion.resolveTabSlideDirection(
                                            fromIndex = initialState.ordinal,
                                            toIndex = targetState.ordinal,
                                            reduceMotion = effectiveReduceMotion,
                                        )
                                        if (tabDurationMs == 0 || direction == 0) {
                                            (EnterTransition.None togetherWith ExitTransition.None)
                                                .using(SizeTransform(clip = true))
                                        } else {
                                            val enterOffset = direction * tabShiftPx
                                            val exitOffset = -direction * tabShiftPx
                                            (fadeIn(
                                                animationSpec = tween(
                                                    durationMillis = tabDurationMs,
                                                    easing = FastOutSlowInEasing,
                                                ),
                                            ) + slideInHorizontally(
                                                animationSpec = tween(
                                                    durationMillis = tabDurationMs,
                                                    easing = FastOutSlowInEasing,
                                                ),
                                                initialOffsetX = { enterOffset },
                                            )).togetherWith(
                                                fadeOut(
                                                    animationSpec = tween(
                                                        durationMillis = tabDurationMs,
                                                        easing = FastOutSlowInEasing,
                                                    ),
                                                ) + slideOutHorizontally(
                                                    animationSpec = tween(
                                                        durationMillis = tabDurationMs,
                                                        easing = FastOutSlowInEasing,
                                                    ),
                                                    targetOffsetX = { exitOffset },
                                                ),
                                            ).using(SizeTransform(clip = true))
                                        }
                                    },
                                ) { destination ->
                                    when (destination) {
                                    TopLevelDestination.BOOKSHELF -> {
                                        OmniReaderBookshelfPaneHost(
                                            scope = appState.scope,
                                            snackbarHostState = appState.snackbarHostState,
                                            sqliteStore = appState.persistenceFacade.sqliteStore,
                                            persistenceCoordinator = appState.persistenceFacade.coordinator,
                                            bookshelfStateHolder = bookshelfStateHolder,
                                            syncAndBackupCoordinator = appState.syncAndBackupCoordinator,
                                            maintenanceController = appState.maintenanceController,
                                            visibleShelfBooks = visibleShelfBooks,
                                            allBooks = allBooks,
                                            activeBook = appState.activeBook,
                                            readingStatsSnapshot = appState.readingStatsSnapshot,
                                            syncCoordinator = syncCoordinator,
                                            webDavConfig = appState.webDavConfig,
                                            bookshelfFilterState = appState.bookshelfFilterState,
                                            featureModules = appState.readerSettings.featureModules,
                                            bookGroups = appState.bookGroups,
                                            groupMemberships = appState.groupMemberships,
                                            unreadUpdatesByBookId = appState.unreadUpdatesByBookId,
                                            isRefreshingUpdates = appState.isRefreshingUpdates,
                                            onImportTxtClick = onImportTxtClick,
                                            onOpenBook = { appState.openBookWithRestoredProgress(it) },
                                            onSaveBookProgress = { b, loc, updatedAt, pending ->
                                                appState.saveBookProgress(
                                                    book = b,
                                                    locator = loc,
                                                    updatedAt = updatedAt,
                                                    pendingSync = pending,
                                                    readingTimerTracker = sessionControllers.readingTimerTracker,
                                                )
                                            },
                                            onUpdateFilterState = { appState.bookshelfFilterState = it },
                                            onRefreshReadingStats = { appState.refreshReadingStats() },
                                            onShowReadingStatsSheet = { appState.showReadingStatsSheet = true },
                                            onRegisterDialogDismiss = { appState.activeDialogDismiss = it },
                                            onRefreshBookshelfGroupsAndBackup = { appState.refreshBookshelfGroupsAndBackup() },
                                            onUnreadUpdatesChange = { appState.unreadUpdatesByBookId = it },
                                            onIsRefreshingUpdatesChange = { appState.isRefreshingUpdates = it },
                                            onOpenAllNotesLoaded = { loaded ->
                                                appState.allNotesSnapshot = loaded
                                                appState.showAllNotesPage = true
                                            },
                                            onOpenTrialHistory = { appState.showTrialHistoryDialog = true },
                                            onOpenLanTransfer = { appState.showLanTransfer = true },
                                            onClearActiveBook = { appState.activeBook = null },
                                        )
                                    }

                                    TopLevelDestination.STATS -> {
                                        LaunchedEffect(allBooks.size) {
                                            appState.refreshReadingStats()
                                            appState.refreshAllNotesSnapshot(allBooks)
                                        }
                                        val bookProgressByKey = remember(allBooks) {
                                            buildMap {
                                                for (b in allBooks) {
                                                    put(b.bookId, b.progressRatio)
                                                    if (!b.partialHash.isNullOrBlank()) {
                                                        put(b.partialHash!!, b.progressRatio)
                                                    }
                                                }
                                            }
                                        }
                                        val notesStats = remember(appState.allNotesSnapshot, allBooks) {
                                            com.omnireader.core.model.computeNotesStatsSnapshot(
                                                notes = appState.allNotesSnapshot,
                                                books = allBooks,
                                            )
                                        }
                                        com.omnireader.feature.ui.stats.ReadingStatsTabScreen(
                                            snapshot = appState.readingStatsSnapshot,
                                            bookProgressByKey = bookProgressByKey,
                                            sessions = appState.readingSessions,
                                            notesStats = notesStats,
                                            onOpenBook = { targetId ->
                                                allBooks.firstOrNull { it.bookId == targetId }?.let {
                                                    appState.openBookWithRestoredProgress(it)
                                                }
                                            },
                                            onOpenNotesManager = {
                                                appState.openNotesManagerForBook(null)
                                            },
                                            onOpenNotesForBook = { targetBookId ->
                                                appState.openNotesManagerForBook(targetBookId)
                                            },
                                        )
                                    }

                                    TopLevelDestination.EXPLORE -> Unit

                                    TopLevelDestination.SETTINGS -> {
                                        OmniReaderSettingsRouter(
                                            context = context,
                                            scope = appState.scope,
                                            snackbarHostState = appState.snackbarHostState,
                                            sqliteStore = appState.persistenceFacade.sqliteStore,
                                            persistenceCoordinator = appState.persistenceFacade.coordinator,
                                            bookshelfStateHolder = bookshelfStateHolder,
                                            localBackupManagerProvider = { appState.localBackupManagerLazy.value },
                                            credentialStore = credentialStore,
                                            settingsSubPage = appState.settingsSubPage,
                                            onSettingsSubPageChange = { appState.settingsSubPage = it },
                                            settingsOverview = settingsOverview,
                                            readerSettings = appState.readerSettings,
                                            replaceRuleCount = appState.replaceRules.size,
                                            webDavConfig = appState.webDavConfig,
                                            onWebDavConfigChange = { appState.webDavConfig = it },
                                            syncCoordinator = syncCoordinator,
                                            cacheSizeBytes = appState.cacheSizeBytes,
                                            onCacheSizeBytesChange = { appState.cacheSizeBytes = it },
                                            appVersionName = appVersionName,
                                            allBooks = allBooks,
                                            onSetActiveBook = { appState.activeBook = it },
                                            backupPreview = appState.backupPreview,
                                            onBackupPreviewChange = { appState.backupPreview = it },
                                            backupBusy = appState.backupBusy,
                                            backupStatusMessage = appState.backupStatusMessage,
                                            onUpdateSettings = { next ->
                                                appState.updateReaderSettings(next)
                                                sessionControllers.lazyTtsController.setSpeedIfInitialized(next.ttsSpeechRate)
                                            },
                                            onRefreshReadingStats = { appState.refreshReadingStats() },
                                            onShowReadingStatsSheet = { appState.showReadingStatsSheet = true },
                                            onOpenTtsSettings = {
                                                sessionControllers.lazyTtsController.ensureInitialized(
                                                    initialSpeechRate = appState.readerSettings.ttsSpeechRate,
                                                    onSkipConfigLoaded = { appState.ttsSkipConfig = it },
                                                )
                                                appState.showTtsVoiceSheet = true
                                            },
                                            onShowReplaceRulesSheet = { appState.showReplaceRulesSheet = true },
                                            onShowLanTransfer = { appState.showLanTransfer = true },
                                            onImportLocalBooks = { onImportTxtClick?.invoke() },
                                            onShowBackupDialog = { appState.showBackupDialog = true },
                                            onExportAllNotes = { appState.launchAllBooksNotesExport(allBooks) },
                                            onOpenAllNotesLoaded = { loaded ->
                                                appState.allNotesSnapshot = loaded
                                                appState.showAllNotesPage = true
                                            },
                                            notesSnapshot = appState.allNotesSnapshot,
                                            notesInitialBookId = appState.notesInitialBookId,
                                            onNotesUpdated = { appState.allNotesSnapshot = it },
                                            onExportBookMarkdown = { _, md ->
                                                appState.exportAllNotesMarkdown = md
                                            },
                                            onOpenBookAtLocator = { targetBook, jumpLocator ->
                                                appState.openBookWithRestoredProgress(targetBook, overrideLocator = jumpLocator)
                                            },
                                            onLaunchImportSourcesFile = launchers.launchImportSourcesFile,
                                            onExportBackup = launchers.launchExportBackup,
                                            onImportBackup = launchers.launchImportBackup,
                                            onRunFullCloudSync = { coord, cfg ->
                                                appState.runFullCloudSync(coord, cfg, sessionControllers.readingTimerTracker)
                                            },
                                        )
                                    }
                                    }
                                }
                                SnackbarHost(
                                    hostState = appState.snackbarHostState,
                                    modifier = Modifier
                                        .align(Alignment.BottomCenter)
                                        .padding(horizontal = 16.dp, vertical = 12.dp),
                                )
                            }
                        }
                    }
                    }
                    }

                    OmniReaderAppOverlays(
                        appState = appState,
                        launchers = launchers,
                        lazyTtsController = sessionControllers.lazyTtsController,
                        allBooks = allBooks,
                        trialHistoryBooks = trialHistoryBooks,
                        isAppDark = isAppDark,
                        appPalette = appPalette,
                        importProgress = importProgress,
                    )
                }
                }
            }
            }
        }
    }
}
