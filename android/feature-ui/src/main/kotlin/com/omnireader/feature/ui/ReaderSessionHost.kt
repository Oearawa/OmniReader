package com.omnireader.feature.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.windowsizeclass.WindowWidthSizeClass
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingTimerTracker
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.core.model.isReflowableContainerFormat
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.EpubEngine
import com.omnireader.engine.reader.PdfEngine
import com.omnireader.engine.reader.ReaderEngineRouter
import com.omnireader.engine.reader.TxtEngine
import com.omnireader.feature.ui.persistence.AndroidPersistenceFacade
import com.omnireader.feature.ui.reader.EpubReaderScreen
import com.omnireader.feature.ui.reader.PdfReaderScreen
import com.omnireader.feature.ui.reader.TxtReaderScreen
import com.omnireader.feature.ui.tts.TtsFloatingBar
import com.omnireader.feature.ui.tts.TtsPlaybackEngine
import com.omnireader.feature.ui.tts.TtsPlaybackServiceController
import com.omnireader.feature.ui.tts.TtsPlaybackStatus
import com.omnireader.feature.ui.tts.TtsSleepTimerController
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal data class ReaderSessionControllers(
    val readingTimerTracker: ReadingTimerTracker,
    val lazyTtsController: LazyTtsController,
)

@Composable
internal fun rememberReaderSessionControllers(
    activeBook: Book?,
    webDavConfig: WebDavConfig?,
    readerSettings: ReaderSettings,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    persistenceFacade: AndroidPersistenceFacade,
    snackbarHostState: SnackbarHostState,
    onRefreshReadingStats: suspend () -> Unit,
): ReaderSessionControllers {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lifecycleOwner = LocalLifecycleOwner.current

    val readingTimerTracker = remember(persistenceCoordinator) {
        ReadingTimerTracker(
            onFlush = { record ->
                scope.launch(Dispatchers.IO) {
                    persistenceCoordinator.recordReadingSession(record)
                }
            },
        )
    }

    DisposableEffect(lifecycleOwner, readingTimerTracker) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE || event == Lifecycle.Event.ON_STOP) {
                readingTimerTracker.onBackground()
            } else if (event == Lifecycle.Event.ON_RESUME || event == Lifecycle.Event.ON_START) {
                readingTimerTracker.onForeground()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            readingTimerTracker.stopAndFlush()
        }
    }

    var hadActiveBook by remember { mutableStateOf(false) }
    val latestStatsEnabled by rememberUpdatedState(readerSettings.featureModules.statsAndCustomStylingEnabled)
    LaunchedEffect(activeBook?.bookId) {
        if (activeBook == null) {
            if (hadActiveBook) {
                readingTimerTracker.stopAndFlush()
                if (latestStatsEnabled) {
                    onRefreshReadingStats()
                }
                hadActiveBook = false
            }
        } else {
            hadActiveBook = true
            val deviceId = webDavConfig?.deviceId?.ifBlank { "android-default" } ?: "android-default"
            readingTimerTracker.startSession(
                bookId = activeBook.bookId,
                bookFingerprint = activeBook.partialHash.orEmpty(),
                bookTitle = activeBook.title,
                deviceId = deviceId,
            )
            while (true) {
                delay(60_000L)
                readingTimerTracker.flushIfNeeded(false)
            }
        }
    }

    val lazyTtsController = remember(context, persistenceFacade) {
        LazyTtsController(
            context = context,
            scope = scope,
            persistenceFacade = persistenceFacade,
            snackbarHostState = snackbarHostState,
        )
    }

    DisposableEffect(lifecycleOwner, lazyTtsController) {
        val ttsBgObserver = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) {
                val tts = lazyTtsController.peekEngine()
                val snap = tts?.getSnapshot()
                if (tts != null && snap != null && snap.status == TtsPlaybackStatus.PLAYING && !snap.backgroundPlaybackEnabled) {
                    scope.launch { tts.pause() }
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(ttsBgObserver)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(ttsBgObserver)
        }
    }

    if (lazyTtsController.isInitialized) {
        val activeEngine = lazyTtsController.peekEngine()
        val mediaController = lazyTtsController.peekMediaController()
        val commandDispatcher = lazyTtsController.peekCommandDispatcher()
        if (activeEngine != null && mediaController != null && commandDispatcher != null) {
            val ttsSnapForMedia by activeEngine.snapshot.collectAsState()
            LaunchedEffect(
                ttsSnapForMedia.status,
                ttsSnapForMedia.bookTitle,
                ttsSnapForMedia.chapterTitle,
                ttsSnapForMedia.speed,
                ttsSnapForMedia.backgroundPlaybackEnabled,
            ) {
                if (
                    ttsSnapForMedia.status == TtsPlaybackStatus.PLAYING ||
                    ttsSnapForMedia.status == TtsPlaybackStatus.PAUSED
                ) {
                    mediaController.start(
                        ttsSnapForMedia.bookTitle,
                        ttsSnapForMedia.chapterTitle,
                        ttsSnapForMedia.bookAuthor,
                    )
                    mediaController.updatePlaybackState(ttsSnapForMedia.status, ttsSnapForMedia.speed)
                    if (ttsSnapForMedia.backgroundPlaybackEnabled) {
                        TtsPlaybackServiceController.startOrUpdate(
                            context = context,
                            bookTitle = ttsSnapForMedia.bookTitle,
                            chapterTitle = ttsSnapForMedia.chapterTitle,
                            isPlaying = ttsSnapForMedia.status == TtsPlaybackStatus.PLAYING,
                            mediaToken = mediaController.sessionToken(),
                            dispatcher = commandDispatcher,
                        )
                    } else {
                        TtsPlaybackServiceController.stop(context)
                    }
                } else if (
                    ttsSnapForMedia.status == TtsPlaybackStatus.IDLE ||
                    ttsSnapForMedia.status == TtsPlaybackStatus.ERROR
                ) {
                    mediaController.release()
                    TtsPlaybackServiceController.stop(context)
                }
            }
        }
    }

    LaunchedEffect(readerSettings.ttsSpeechRate) {
        lazyTtsController.setSpeedIfInitialized(readerSettings.ttsSpeechRate)
    }

    LaunchedEffect(readerSettings.featureModules.ttsEnabled) {
        if (!readerSettings.featureModules.ttsEnabled) {
            lazyTtsController.pauseOrStopIfInitialized()
        }
    }

    DisposableEffect(lazyTtsController) {
        onDispose {
            lazyTtsController.shutdownIfInitialized()
        }
    }

    return remember(readingTimerTracker, lazyTtsController) {
        ReaderSessionControllers(
            readingTimerTracker = readingTimerTracker,
            lazyTtsController = lazyTtsController,
        )
    }
}

@Composable
internal fun ReaderSessionHost(
    openingBook: Book,
    windowWidthSizeClass: WindowWidthSizeClass,
    engineRouter: ReaderEngineRouter,
    readerSettings: ReaderSettings,
    syncCoordinator: SyncCoordinator?,
    webDavConfig: WebDavConfig?,
    persistenceCoordinator: AppStatePersistenceCoordinator,
    replaceRules: List<ReplaceRuleRecord> = emptyList(),
    replaceRulesRevision: Long = 0L,
    bookReplaceEnabled: Boolean = true,
    onOpenReplaceRulesClick: (() -> Unit)? = null,
    customThemes: List<CustomThemeRecord> = emptyList(),
    onUpsertCustomTheme: ((CustomThemeRecord) -> Unit)? = null,
    onDeleteCustomTheme: ((String) -> Unit)? = null,
    fallbackSampleText: String,
    readingTimerTracker: ReadingTimerTracker,
    lazyTtsController: LazyTtsController,
    onTtsSkipConfigLoaded: (TtsSkipRuleConfig) -> Unit = {},
    onUpdatePageTurnMode: (String) -> Unit,
    onUpdateReaderSettings: (ReaderSettings) -> Unit,
    onBookMetadataUpdated: (Book) -> Unit = {},
    onPromoteToBookshelf: (Book) -> Unit = {},
    onSaveProgress: (Book, Locator) -> Unit,
    onRegisterOverlayDismiss: ((() -> Boolean)?) -> Unit,
    onBack: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val featureModules = readerSettings.featureModules
    val initializedEngine = if (lazyTtsController.isInitialized) lazyTtsController.peekEngine() else null
    val ttsSnapshot = initializedEngine?.snapshot?.collectAsState()?.value
    val isTtsPlaying = featureModules.ttsEnabled && ttsSnapshot?.status == TtsPlaybackStatus.PLAYING
    val activeTtsForBook = featureModules.ttsEnabled &&
        ttsSnapshot != null &&
        (ttsSnapshot.status == TtsPlaybackStatus.PLAYING || ttsSnapshot.status == TtsPlaybackStatus.PAUSED) &&
        ttsSnapshot.bookId == openingBook.bookId
    val activeTtsFollow = activeTtsForBook &&
        ttsSnapshot?.status == TtsPlaybackStatus.PLAYING &&
        ttsSnapshot.followReading
    val ttsFollowChapterIndex = if (activeTtsFollow) ttsSnapshot!!.chapterIndex else -1
    val ttsFollowCharOffset = if (activeTtsFollow) ttsSnapshot!!.sentenceStartOffset else -1
    val ttsHighlightChapterIndex = if (activeTtsForBook) ttsSnapshot!!.chapterIndex else -1
    val ttsHighlightStartOffset = if (activeTtsForBook) ttsSnapshot!!.sentenceStartOffset else -1
    val ttsHighlightEndOffset = if (activeTtsForBook) ttsSnapshot!!.sentenceEndOffset else -1
    val effectiveUpsertCustomTheme = if (featureModules.statsAndCustomStylingEnabled) onUpsertCustomTheme else null
    val effectiveDeleteCustomTheme = if (featureModules.statsAndCustomStylingEnabled) onDeleteCustomTheme else null
    val effectiveOpenReplaceRules = onOpenReplaceRulesClick
    val effectiveReplaceRules = replaceRules
    val effectiveSyncCoordinator = if (featureModules.syncAndBackupEnabled) syncCoordinator else null

    Box(
        modifier = Modifier
            .fillMaxSize()
            .pointerInput(openingBook.bookId) {
                awaitPointerEventScope {
                    while (true) {
                        awaitPointerEvent(PointerEventPass.Initial)
                        readingTimerTracker.onUserInteraction()
                    }
                }
            },
    ) {
        if (openingBook.format == BookFormat.TXT || openingBook.format == BookFormat.WEB) {
            val txtEngine = remember(engineRouter) {
                (engineRouter.engineFor(BookFormat.TXT) as TxtEngine).delegate
            }
            TxtReaderScreen(
                book = openingBook,
                engine = txtEngine,
                defaultDualColumn = windowWidthSizeClass == WindowWidthSizeClass.Expanded,
                initialPageTurnMode = readerSettings.pageTurnMode,
                initialReaderSettings = readerSettings,
                onPageTurnModeChanged = onUpdatePageTurnMode,
                onUpdateReaderSettings = onUpdateReaderSettings,
                fallbackSampleText = fallbackSampleText,
                syncCoordinator = effectiveSyncCoordinator,
                webDavConfig = if (featureModules.syncAndBackupEnabled) webDavConfig else null,
                persistenceCoordinator = persistenceCoordinator,
                replaceRules = effectiveReplaceRules,
                replaceRulesRevision = replaceRulesRevision,
                bookReplaceEnabled = bookReplaceEnabled,
                onOpenReplaceRulesClick = effectiveOpenReplaceRules,
                customThemes = customThemes,
                onUpsertCustomTheme = effectiveUpsertCustomTheme,
                onDeleteCustomTheme = effectiveDeleteCustomTheme,
                onBookMetadataUpdated = onBookMetadataUpdated,
                onPromoteToBookshelf = { onPromoteToBookshelf(openingBook) },
                onSaveProgress = { loc -> onSaveProgress(openingBook, loc) },
                onFlushProgress = { loc -> onSaveProgress(openingBook, loc) },
                onRegisterOverlayDismiss = onRegisterOverlayDismiss,
                onStartTts = { chIdx, chTitle, chText, chOffset, provider ->
                    if (!featureModules.ttsEnabled) return@TxtReaderScreen
                    val engine = lazyTtsController.ensureInitialized(
                        initialSpeechRate = readerSettings.ttsSpeechRate,
                        onSkipConfigLoaded = onTtsSkipConfigLoaded,
                    )
                    engine.setChapterProvider(provider)
                    scope.launch {
                        engine.startChapter(
                            bookId = openingBook.bookId,
                            bookTitle = openingBook.title,
                            bookAuthor = openingBook.author,
                            chapterIndex = chIdx,
                            chapterTitle = chTitle,
                            chapterText = chText,
                            startCharOffset = chOffset,
                        )
                    }
                },
                isTtsPlaying = isTtsPlaying,
                ttsFollowChapterIndex = ttsFollowChapterIndex,
                ttsFollowCharOffset = ttsFollowCharOffset,
                ttsHighlightChapterIndex = ttsHighlightChapterIndex,
                ttsHighlightStartOffset = ttsHighlightStartOffset,
                ttsHighlightEndOffset = ttsHighlightEndOffset,
                onBack = onBack,
            )
        } else if (openingBook.format == BookFormat.PDF) {
            val pdfEngine = remember(engineRouter) {
                (engineRouter.engineFor(BookFormat.PDF) as PdfEngine).delegate
            }
            PdfReaderScreen(
                book = openingBook,
                engine = pdfEngine,
                defaultDoublePage = windowWidthSizeClass == WindowWidthSizeClass.Expanded,
                readerSettings = readerSettings,
                onUpdateReaderSettings = onUpdateReaderSettings,
                syncCoordinator = effectiveSyncCoordinator,
                webDavConfig = if (featureModules.syncAndBackupEnabled) webDavConfig else null,
                persistenceCoordinator = persistenceCoordinator,
                onSaveProgress = { loc -> onSaveProgress(openingBook, loc) },
                onFlushProgress = { loc -> onSaveProgress(openingBook, loc) },
                onRegisterOverlayDismiss = onRegisterOverlayDismiss,
                isTtsPlaying = isTtsPlaying,
                onBack = onBack,
            )
        } else if (openingBook.format.isReflowableContainerFormat()) {
            val epubEngine = remember(engineRouter) {
                (engineRouter.engineFor(openingBook.format) as EpubEngine).delegate
            }
            EpubReaderScreen(
                book = openingBook,
                engine = epubEngine,
                defaultDualColumn = windowWidthSizeClass == WindowWidthSizeClass.Expanded,
                readerSettings = readerSettings,
                onUpdateReaderSettings = onUpdateReaderSettings,
                syncCoordinator = effectiveSyncCoordinator,
                webDavConfig = if (featureModules.syncAndBackupEnabled) webDavConfig else null,
                persistenceCoordinator = persistenceCoordinator,
                replaceRules = effectiveReplaceRules,
                replaceRulesRevision = replaceRulesRevision,
                bookReplaceEnabled = bookReplaceEnabled,
                onOpenReplaceRulesClick = effectiveOpenReplaceRules,
                customThemes = customThemes,
                onUpsertCustomTheme = effectiveUpsertCustomTheme,
                onDeleteCustomTheme = effectiveDeleteCustomTheme,
                onBookMetadataUpdated = onBookMetadataUpdated,
                onSaveProgress = { loc -> onSaveProgress(openingBook, loc) },
                onFlushProgress = { loc -> onSaveProgress(openingBook, loc) },
                onRegisterOverlayDismiss = onRegisterOverlayDismiss,
                onStartTts = { chIdx, chTitle, chText, chOffset, provider ->
                    if (!featureModules.ttsEnabled) return@EpubReaderScreen
                    val engine = lazyTtsController.ensureInitialized(
                        initialSpeechRate = readerSettings.ttsSpeechRate,
                        onSkipConfigLoaded = onTtsSkipConfigLoaded,
                    )
                    engine.setChapterProvider(provider)
                    scope.launch {
                        engine.startChapter(
                            bookId = openingBook.bookId,
                            bookTitle = openingBook.title,
                            bookAuthor = openingBook.author,
                            chapterIndex = chIdx,
                            chapterTitle = chTitle,
                            chapterText = chText,
                            startCharOffset = chOffset,
                        )
                    }
                },
                isTtsPlaying = isTtsPlaying,
                ttsFollowChapterIndex = ttsFollowChapterIndex,
                ttsFollowCharOffset = ttsFollowCharOffset,
                ttsHighlightChapterIndex = ttsHighlightChapterIndex,
                ttsHighlightStartOffset = ttsHighlightStartOffset,
                ttsHighlightEndOffset = ttsHighlightEndOffset,
                onBack = onBack,
            )
        }
    }
}

@Composable
internal fun TtsFloatingBarHost(
    ttsEngine: TtsPlaybackEngine,
    ttsSpeechRate: Double,
    sleepTimerController: TtsSleepTimerController,
    isDark: Boolean,
    onUpdateSpeechRate: (Double) -> Unit,
    onOpenVoiceAndSkipSheet: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val scope = rememberCoroutineScope()
    val ttsSnapshot by ttsEngine.snapshot.collectAsState()
    val latestSpeechRate by rememberUpdatedState(ttsSpeechRate)
    val latestOnUpdate by rememberUpdatedState(onUpdateSpeechRate)

    TtsFloatingBar(
        snapshot = ttsSnapshot,
        onTogglePlayPause = { scope.launch { ttsEngine.togglePlayPause() } },
        onPreviousSentence = { scope.launch { ttsEngine.previousSentence() } },
        onNextSentence = { scope.launch { ttsEngine.nextSentence() } },
        onNextChapter = { scope.launch { ttsEngine.nextChapter() } },
        onCycleSpeed = { nextSpeed ->
            ttsEngine.setSpeed(nextSpeed)
            if (nextSpeed != latestSpeechRate) {
                latestOnUpdate(nextSpeed)
            }
        },
        onCycleSleepTimer = { nextMinutes ->
            ttsEngine.setSleepTimerMinutes(nextMinutes)
        },
        sleepTimerController = sleepTimerController,
        onSelectSleepTimerMode = { mode ->
            sleepTimerController.setMode(mode, ttsSnapshot.chapterIndex)
        },
        onToggleFollowReading = {
            ttsEngine.setFollowReading(!ttsSnapshot.followReading)
        },
        onToggleBackgroundPlayback = {
            ttsEngine.setBackgroundPlaybackEnabled(!ttsSnapshot.backgroundPlaybackEnabled)
        },
        onOpenVoiceAndSkipSheet = onOpenVoiceAndSkipSheet,
        onClose = {
            sleepTimerController.clear()
            scope.launch { ttsEngine.stop() }
        },
        isDark = isDark,
        modifier = modifier,
    )
}
