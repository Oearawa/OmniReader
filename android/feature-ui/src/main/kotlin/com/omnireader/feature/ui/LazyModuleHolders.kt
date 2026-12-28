package com.omnireader.feature.ui

import android.content.Context
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.FeatureModuleConfig
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.feature.ui.persistence.AndroidPersistenceFacade
import com.omnireader.feature.ui.tts.AndroidAudioFocusController
import com.omnireader.feature.ui.tts.AndroidTtsDriver
import com.omnireader.feature.ui.tts.TtsMediaCommandDispatcher
import com.omnireader.feature.ui.tts.TtsMediaSessionController
import com.omnireader.feature.ui.tts.TtsPlaybackEngine
import com.omnireader.feature.ui.tts.TtsPlaybackServiceController
import com.omnireader.feature.ui.tts.TtsSleepTimerController
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

internal fun resolveVisibleTopLevelDestinations(
    featureModules: FeatureModuleConfig,
): List<TopLevelDestination> = buildList {
    add(TopLevelDestination.BOOKSHELF)
    if (featureModules.statsAndCustomStylingEnabled) {
        add(TopLevelDestination.STATS)
    }
    add(TopLevelDestination.SETTINGS)
}

internal fun reconcileActiveDestination(
    current: TopLevelDestination,
    featureModules: FeatureModuleConfig,
): TopLevelDestination = when {
    current == TopLevelDestination.EXPLORE -> TopLevelDestination.BOOKSHELF
    !featureModules.statsAndCustomStylingEnabled && current == TopLevelDestination.STATS -> TopLevelDestination.BOOKSHELF
    else -> current
}

internal fun shouldBlockWebBookOpen(
    book: Book,
    featureModules: FeatureModuleConfig,
): Boolean = book.format == BookFormat.WEB

/**
 * Pure JVM-testable idempotent lazy gate used for lazy module initialization verification.
 */
internal class LazyModuleInitGate<T>(
    private val initializer: () -> T,
) {
    @Volatile
    private var cached: T? = null
    private val lock = Any()

    val isInitialized: Boolean
        get() = cached != null

    fun peek(): T? = cached

    fun ensureInitialized(): T {
        val existing = cached
        if (existing != null) return existing
        return synchronized(lock) {
            val second = cached
            if (second != null) {
                second
            } else {
                val created = initializer()
                cached = created
                created
            }
        }
    }

    fun resetForRelease(onRelease: (T) -> Unit = {}) {
        val prev = synchronized(lock) {
            val current = cached
            cached = null
            current
        }
        if (prev != null) {
            onRelease(prev)
        }
    }
}


/**
 * Lazy holder for TTS playback subsystem (`TtsPlaybackEngine`, `AndroidTtsDriver`,
 * `TtsSleepTimerController`, `TtsMediaSessionController`).
 * Prevents instantiating Android TextToSpeech binder / MediaSession at app cold start.
 */
internal class LazyTtsController(
    private val context: Context,
    private val scope: CoroutineScope,
    private val persistenceFacade: AndroidPersistenceFacade,
    private val snackbarHostState: SnackbarHostState,
) {
    private var engine: TtsPlaybackEngine? = null
    private var sleepTimer: TtsSleepTimerController? = null
    private var mediaController: TtsMediaSessionController? = null
    private var commandDispatcher: TtsMediaCommandDispatcher? = null
    private var pendingPreprocessor: ((bookId: String, bookTitle: String, rawText: String) -> String)? = null

    var isInitialized: Boolean by mutableStateOf(false)
        private set

    fun peekEngine(): TtsPlaybackEngine? = engine

    fun peekSleepTimer(): TtsSleepTimerController? = sleepTimer

    fun peekMediaController(): TtsMediaSessionController? = mediaController

    fun peekCommandDispatcher(): TtsMediaCommandDispatcher? = commandDispatcher

    fun ensureInitialized(
        initialSpeechRate: Double,
        onSkipConfigLoaded: (TtsSkipRuleConfig) -> Unit = {},
    ): TtsPlaybackEngine {
        val existing = engine
        if (existing != null) return existing

        val createdEngine = TtsPlaybackEngine(
            driver = AndroidTtsDriver(context),
            scope = scope,
            audioFocusController = AndroidAudioFocusController(context),
        )
        val createdSleepTimer = TtsSleepTimerController(
            scope = scope,
            onTimerExpired = { msg ->
                createdEngine.requestPauseImmediate()
                scope.launch {
                    snackbarHostState.showSnackbar(msg)
                }
            },
        )
        val createdDispatcher = TtsMediaCommandDispatcher(
            onPlay = { scope.launch { createdEngine.resume() } },
            onPause = { scope.launch { createdEngine.pause() } },
            onStop = {
                createdSleepTimer.clear()
                scope.launch { createdEngine.stop() }
            },
            onNext = { scope.launch { createdEngine.nextChapter() } },
            onPrevious = { scope.launch { createdEngine.previousChapter() } },
        )
        val createdMediaController = TtsMediaSessionController(
            context = context,
            dispatcher = createdDispatcher,
        )
        createdEngine.setChapterCompletedListener { completedCh ->
            createdSleepTimer.onChapterCompleted(completedCh)
        }
        createdEngine.setSpeed(initialSpeechRate)
        pendingPreprocessor?.let { createdEngine.setTextPreprocessor(it) }

        engine = createdEngine
        sleepTimer = createdSleepTimer
        commandDispatcher = createdDispatcher
        mediaController = createdMediaController
        isInitialized = true

        scope.launch {
            val savedSkip = persistenceFacade.loadTtsSkipRuleConfig()
            onSkipConfigLoaded(savedSkip)
            createdEngine.setSkipRuleConfig(savedSkip)
            val savedVoice = persistenceFacade.loadTtsVoiceId()
            if (!savedVoice.isNullOrBlank()) {
                createdEngine.setVoiceId(savedVoice)
            }
        }
        return createdEngine
    }

    fun setSpeedIfInitialized(speed: Double) {
        engine?.setSpeed(speed)
    }

    fun setTextPreprocessor(preprocessor: ((bookId: String, bookTitle: String, rawText: String) -> String)?) {
        pendingPreprocessor = preprocessor
        engine?.setTextPreprocessor(preprocessor)
    }

    fun pauseOrStopIfInitialized() {
        val activeEngine = engine ?: return
        sleepTimer?.clear()
        activeEngine.requestPauseImmediate()
        scope.launch {
            activeEngine.stop()
        }
        mediaController?.release()
        TtsPlaybackServiceController.stop(context)
    }

    fun shutdownIfInitialized() {
        val activeEngine = engine ?: return
        activeEngine.setChapterCompletedListener(null)
        sleepTimer?.clear()
        mediaController?.release()
        TtsPlaybackServiceController.stop(context)
        activeEngine.shutdownImmediate()
        engine = null
        sleepTimer = null
        mediaController = null
        commandDispatcher = null
        isInitialized = false
    }
}
