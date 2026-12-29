package com.omnireader.feature.ui.tts

import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.core.model.TtsVoiceOption
import com.omnireader.core.model.applyTtsSkipRules
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

const val TTS_DEFAULT_MAX_CHUNK_CHARS: Int = 400
const val TTS_MIN_SPEED: Double = 0.5
const val TTS_MAX_SPEED: Double = 2.0
const val TTS_MIN_PITCH: Double = 0.5
const val TTS_MAX_PITCH: Double = 2.0

enum class TtsPlaybackStatus {
    IDLE,
    PLAYING,
    PAUSED,
    ERROR,
}

data class TtsSentence(
    val index: Int,
    val text: String,
    val startCharOffset: Int,
    val endCharOffset: Int,
)

data class TtsChapterPayload(
    val chapterIndex: Int,
    val chapterTitle: String,
    val chapterText: String,
)

fun interface TtsChapterProvider {
    suspend fun loadChapter(chapterIndex: Int): TtsChapterPayload?
}

interface TtsSpeechCallbacks {
    fun onStart(requestId: String)
    fun onComplete(requestId: String)
    fun onStop(requestId: String)
    fun onError(requestId: String, message: String)
}

interface TtsSpeechDriver {
    suspend fun init(): Result<Unit>
    fun setCallbacks(callbacks: TtsSpeechCallbacks)
    suspend fun speak(text: String, requestId: String, speed: Double, pitch: Double): Result<Unit>
    suspend fun stop()
    suspend fun shutdown()
    fun shutdownImmediate() {}
    suspend fun listVoices(): List<TtsVoiceOption> = emptyList()
    suspend fun setVoice(voiceId: String?): Boolean = false
}

interface TtsAudioFocusController {
    fun requestFocus(onFocusLost: () -> Unit): Boolean
    fun abandonFocus()
}

object NoOpAudioFocusController : TtsAudioFocusController {
    override fun requestFocus(onFocusLost: () -> Unit): Boolean = true
    override fun abandonFocus() {}
}

interface TtsSleepTimerScheduler {
    fun schedule(delayMs: Long, onExpired: () -> Unit)
    fun cancel()
}

class CoroutineTtsSleepTimerScheduler(
    private val scope: CoroutineScope,
) : TtsSleepTimerScheduler {
    private var job: Job? = null

    override fun schedule(delayMs: Long, onExpired: () -> Unit) {
        cancel()
        if (delayMs <= 0L) {
            onExpired()
            return
        }
        job = scope.launch(Dispatchers.Main) {
            delay(delayMs)
            onExpired()
        }
    }

    override fun cancel() {
        job?.cancel()
        job = null
    }
}

data class TtsEngineSnapshot(
    val status: TtsPlaybackStatus = TtsPlaybackStatus.IDLE,
    val bookId: String = "",
    val bookTitle: String = "",
    val bookAuthor: String = "",
    val chapterIndex: Int = 0,
    val chapterTitle: String = "",
    val sentenceIndex: Int = 0,
    val totalSentences: Int = 0,
    val currentSentenceText: String = "",
    val currentCharOffset: Int = 0,
    val sentenceStartOffset: Int = 0,
    val sentenceEndOffset: Int = 0,
    val followReading: Boolean = true,
    val backgroundPlaybackEnabled: Boolean = true,
    val speed: Double = 1.0,
    val pitch: Double = 1.0,
    val sleepTimerMinutes: Int = 0,
    val selectedVoiceId: String? = null,
    val errorMessage: String = "",
)

fun clampTtsSpeed(speed: Double): Double {
    val safe = if (speed.isFinite()) speed else 1.0
    val clamped = safe.coerceIn(TTS_MIN_SPEED, TTS_MAX_SPEED)
    return (clamped * 100.0).roundToInt() / 100.0
}

fun clampTtsPitch(pitch: Double): Double {
    val safe = if (pitch.isFinite()) pitch else 1.0
    val clamped = safe.coerceIn(TTS_MIN_PITCH, TTS_MAX_PITCH)
    return (clamped * 100.0).roundToInt() / 100.0
}

/**
 * Splits chapter text into speech-friendly sentences bounded by [maxChunkLength] (<= 400 chars),
 * preserving exact character offsets for progress synchronization.
 */
object TtsSentenceSplitter {
    private fun isSentenceDelimiter(ch: Char): Boolean =
        ch == '。' || ch == '！' || ch == '？' || ch == '；' ||
            ch == '.' || ch == '!' || ch == '?' || ch == ';' ||
            ch == '…' || ch == '\n'

    private fun isClosingQuote(ch: Char): Boolean =
        ch == '”' || ch == '’' || ch == '"' || ch == '\'' ||
            ch == '」' || ch == '』' || ch == '）' || ch == ')'

    fun split(chapterText: String, maxChunkLength: Int = TTS_DEFAULT_MAX_CHUNK_CHARS): List<TtsSentence> {
        val safeMax = maxChunkLength.coerceAtLeast(16)
        val result = mutableListOf<TtsSentence>()
        val len = chapterText.length
        var pos = 0

        while (pos < len) {
            while (pos < len && chapterText[pos].isWhitespace()) {
                pos++
            }
            if (pos >= len) break

            val start = pos
            var end = pos
            while (end < len && (end - start) < safeMax) {
                val ch = chapterText[end]
                end++
                if (isSentenceDelimiter(ch)) {
                    // Do not split on decimal points (e.g., 3.14) or consecutive ASCII dots (...)
                    if (ch == '.') {
                        val prevIsDigit = end - 2 >= start && chapterText[end - 2].isDigit()
                        val nextIsDigit = end < len && chapterText[end].isDigit()
                        val nextIsDot = end < len && chapterText[end] == '.'
                        if ((prevIsDigit && nextIsDigit) || nextIsDot) {
                            continue
                        }
                    }
                    while (end < len && (end - start) < safeMax && isClosingQuote(chapterText[end])) {
                        end++
                    }
                    break
                }
            }

            var trimmedEnd = end
            while (trimmedEnd > start && chapterText[trimmedEnd - 1].isWhitespace()) {
                trimmedEnd--
            }
            if (trimmedEnd > start) {
                result.add(
                    TtsSentence(
                        index = result.size,
                        text = chapterText.substring(start, trimmedEnd),
                        startCharOffset = start,
                        endCharOffset = trimmedEnd,
                    ),
                )
            }
            pos = end
        }
        return result
    }
}

/**
 * Pure Kotlin TTS playback state machine decoupled from Android platform APIs,
 * aligned with HarmonyOS `TtsPlaybackEngine.ets` + sleep timer and audio focus handling.
 */
class TtsPlaybackEngine(
    private val driver: TtsSpeechDriver,
    private val scope: CoroutineScope,
    private val audioFocusController: TtsAudioFocusController = NoOpAudioFocusController,
    private val timerScheduler: TtsSleepTimerScheduler = CoroutineTtsSleepTimerScheduler(scope),
    private val maxChunkLength: Int = TTS_DEFAULT_MAX_CHUNK_CHARS,
) {
    private val _snapshot = MutableStateFlow(TtsEngineSnapshot())
    val snapshot: StateFlow<TtsEngineSnapshot> = _snapshot.asStateFlow()

    private var chapterProvider: TtsChapterProvider? = null
    private var progressSyncListener: ((chapterIndex: Int, charOffset: Int, anchorText: String) -> Unit)? = null
    private var textPreprocessor: ((bookId: String, bookTitle: String, rawText: String) -> String)? = null
    private var skipRuleConfig: TtsSkipRuleConfig = TtsSkipRuleConfig()
    private var selectedVoiceId: String? = null

    private var status: TtsPlaybackStatus = TtsPlaybackStatus.IDLE
    private var bookId: String = ""
    private var bookTitle: String = ""
    private var bookAuthor: String = ""
    private var chapterIndex: Int = 0
    private var chapterTitle: String = ""
    private var currentRawChapterText: String = ""
    private var sentences: List<TtsSentence> = emptyList()
    private var sentenceIndex: Int = 0
    private var speed: Double = 1.0
    private var pitch: Double = 1.0
    private var sleepTimerMinutes: Int = 0
    private var errorMessage: String = ""
    private var activeRequestId: String = ""
    private var requestCounter: Long = 0L
    private var sessionGeneration: Long = 0L
    private var initialized: Boolean = false

    init {
        driver.setCallbacks(object : TtsSpeechCallbacks {
            override fun onStart(requestId: String) {
                scope.launch {
                    handleSpeechStart(requestId)
                }
            }

            override fun onComplete(requestId: String) {
                scope.launch {
                    handleSpeechComplete(requestId)
                }
            }

            override fun onStop(requestId: String) {
                scope.launch {
                    handleSpeechStop(requestId)
                }
            }

            override fun onError(requestId: String, message: String) {
                scope.launch {
                    handleSpeechError(requestId, message)
                }
            }
        })
    }

    fun setChapterProvider(provider: TtsChapterProvider?) {
        chapterProvider = provider
    }

    fun setProgressSyncListener(listener: ((chapterIndex: Int, charOffset: Int, anchorText: String) -> Unit)?) {
        progressSyncListener = listener
    }

    fun setTextPreprocessor(preprocessor: ((bookId: String, bookTitle: String, rawText: String) -> String)?) {
        textPreprocessor = preprocessor
    }

    fun getSkipRuleConfig(): TtsSkipRuleConfig = skipRuleConfig

    fun setSkipRuleConfig(config: TtsSkipRuleConfig) {
        skipRuleConfig = config
        if (currentRawChapterText.isNotEmpty() &&
            (status == TtsPlaybackStatus.PLAYING || status == TtsPlaybackStatus.PAUSED)
        ) {
            val prevOffset = sentences.getOrNull(sentenceIndex)?.startCharOffset ?: 0
            val rebuilt = buildAlignedSentences(currentRawChapterText)
            if (rebuilt.isNotEmpty()) {
                sentences = rebuilt
                sentenceIndex = findSentenceIndexForOffset(prevOffset)
                emitState()
                if (status == TtsPlaybackStatus.PLAYING) {
                    scope.launch {
                        sessionGeneration++
                        activeRequestId = ""
                        driver.stop()
                        speakCurrentSentence()
                    }
                }
            }
        }
    }

    suspend fun listAvailableVoices(): List<TtsVoiceOption> {
        if (!initialized) {
            val initRes = driver.init()
            if (initRes.isSuccess) {
                initialized = true
                if (!selectedVoiceId.isNullOrBlank()) {
                    driver.setVoice(selectedVoiceId)
                }
            } else {
                return emptyList()
            }
        }
        return runCatching { driver.listVoices() }.getOrDefault(emptyList())
    }

    suspend fun setVoiceId(voiceId: String?): Boolean {
        val normalized = voiceId?.trim()?.takeIf { it.isNotEmpty() }
        val wasPlaying = status == TtsPlaybackStatus.PLAYING
        selectedVoiceId = normalized
        emitState()
        if (!initialized) {
            return true
        }
        if (wasPlaying) {
            sessionGeneration++
            activeRequestId = ""
            driver.stop()
        }
        val applied = runCatching { driver.setVoice(normalized) }.getOrDefault(false)
        if (!applied && normalized != null) {
            selectedVoiceId = null
            emitState()
        }
        if (wasPlaying) {
            speakCurrentSentence()
        }
        return applied || normalized == null
    }

    suspend fun previewVoice(voiceId: String?, sampleText: String = "境阅听书音色试听，祝您阅读愉快。"): Boolean {
        val ok = setVoiceId(voiceId)
        if (!ok && !voiceId.isNullOrBlank()) return false
        if (status == TtsPlaybackStatus.PLAYING) {
            // Already re-speaking current sentence with the new voice.
            return true
        }
        if (!initialized) {
            val initRes = driver.init()
            if (initRes.isFailure) return false
            initialized = true
            driver.setVoice(selectedVoiceId)
        }
        driver.stop()
        val previewReqId = "omni_tts_preview_${++requestCounter}"
        return driver.speak(sampleText, previewReqId, speed, pitch).isSuccess
    }

    private fun buildAlignedSentences(rawChapterText: String): List<TtsSentence> {
        val prepared = prepareTtsText(rawChapterText)
        val rawSentences = TtsSentenceSplitter.split(prepared, maxChunkLength)
        if (rawSentences.isEmpty() || rawChapterText.isEmpty()) return rawSentences
        val aligned = ArrayList<TtsSentence>(rawSentences.size)
        var cursor = 0
        val rawLen = rawChapterText.length
        for (s in rawSentences) {
            val txt = s.text.trim()
            if (txt.isEmpty()) continue
            val anchor = if (txt.length > 16) txt.substring(0, 16) else txt
            var foundStart = rawChapterText.indexOf(anchor, cursor)
            if (foundStart < 0 && anchor.length > 6) {
                foundStart = rawChapterText.indexOf(anchor.substring(0, 6), cursor)
            }
            val mappedStart: Int
            val mappedEnd: Int
            if (foundStart >= 0) {
                mappedStart = foundStart
                val tailAnchor = if (txt.length > 8) txt.substring(txt.length - 8) else txt
                val tailSearchFrom = (foundStart + (txt.length - tailAnchor.length).coerceAtLeast(0)).coerceAtMost(rawLen)
                val foundTail = rawChapterText.indexOf(tailAnchor, foundStart)
                mappedEnd = if (foundTail >= foundStart && foundTail - foundStart <= txt.length + 64) {
                    (foundTail + tailAnchor.length).coerceAtMost(rawLen)
                } else {
                    (foundStart + txt.length).coerceAtMost(rawLen)
                }
                cursor = mappedEnd.coerceAtMost(rawLen)
            } else {
                val ratio = if (prepared.isNotEmpty()) s.startCharOffset.toDouble() / prepared.length else 0.0
                mappedStart = (ratio * rawLen).toInt().coerceIn(cursor, rawLen)
                mappedEnd = (mappedStart + txt.length).coerceAtMost(rawLen)
                cursor = mappedEnd
            }
            aligned.add(
                TtsSentence(
                    index = aligned.size,
                    text = s.text,
                    startCharOffset = mappedStart,
                    endCharOffset = mappedEnd,
                ),
            )
        }
        return aligned
    }
    private fun prepareTtsText(rawText: String): String {
        val cleaned = stripAllInternalMarkersForTts(ReplaceRuleEngine.stripImageAnchorsForTts(rawText))
        val afterReplace = textPreprocessor?.let { fn ->
            stripAllInternalMarkersForTts(ReplaceRuleEngine.stripImageAnchorsForTts(fn(bookId, bookTitle, cleaned)))
        } ?: cleaned
        return applyTtsSkipRules(afterReplace, skipRuleConfig)
    }

    companion object {
        private val INTERNAL_OMNI_MARKER_REGEX = Regex("\\[\\[OMNI_[A-Z0-9_]+(?::[^\\]]*)?\\]\\]")

        fun stripAllInternalMarkersForTts(raw: String): String {
            if (!raw.contains("[[OMNI_")) return raw
            return INTERNAL_OMNI_MARKER_REGEX.replace(raw, "")
        }
    }

    private var followReading: Boolean = true
    private var backgroundPlaybackEnabled: Boolean = true
    private var chapterCompletedListener: ((Int) -> Unit)? = null

    fun setChapterCompletedListener(listener: ((Int) -> Unit)?) {
        chapterCompletedListener = listener
    }

    fun setFollowReading(enabled: Boolean) {
        if (followReading != enabled) {
            followReading = enabled
            emitState()
        }
    }

    fun setBackgroundPlaybackEnabled(enabled: Boolean) {
        if (backgroundPlaybackEnabled != enabled) {
            backgroundPlaybackEnabled = enabled
            emitState()
        }
    }

    fun getSnapshot(): TtsEngineSnapshot {
        val current = sentences.getOrNull(sentenceIndex)
        return TtsEngineSnapshot(
            status = status,
            bookId = bookId,
            bookTitle = bookTitle,
            bookAuthor = bookAuthor,
            chapterIndex = chapterIndex,
            chapterTitle = chapterTitle,
            sentenceIndex = sentenceIndex,
            totalSentences = sentences.size,
            currentSentenceText = current?.text ?: "",
            currentCharOffset = current?.startCharOffset ?: 0,
            sentenceStartOffset = current?.startCharOffset ?: 0,
            sentenceEndOffset = current?.endCharOffset ?: 0,
            followReading = followReading,
            backgroundPlaybackEnabled = backgroundPlaybackEnabled,
            speed = speed,
            pitch = pitch,
            sleepTimerMinutes = sleepTimerMinutes,
            selectedVoiceId = selectedVoiceId,
            errorMessage = errorMessage,
        )
    }

    fun setSpeed(nextSpeed: Double) {
        val clamped = clampTtsSpeed(nextSpeed)
        val changed = clamped != speed
        speed = clamped
        emitState()
        if (changed && status == TtsPlaybackStatus.PLAYING) {
            scope.launch {
                driver.stop()
                speakCurrentSentence()
            }
        }
    }

    fun setPitch(nextPitch: Double) {
        val clamped = clampTtsPitch(nextPitch)
        val changed = clamped != pitch
        pitch = clamped
        emitState()
        if (changed && status == TtsPlaybackStatus.PLAYING) {
            scope.launch {
                sessionGeneration++
                activeRequestId = ""
                driver.stop()
                speakCurrentSentence()
            }
        }
    }

    fun setSleepTimerMinutes(minutes: Int) {
        val safeMinutes = minutes.coerceIn(0, 180)
        sleepTimerMinutes = safeMinutes
        timerScheduler.cancel()
        if (safeMinutes > 0 && (status == TtsPlaybackStatus.PLAYING || status == TtsPlaybackStatus.PAUSED)) {
            val delayMs = safeMinutes * 60_000L
            timerScheduler.schedule(delayMs) {
                scope.launch {
                    sleepTimerMinutes = 0
                    stop()
                }
            }
        }
        emitState()
    }

    suspend fun startChapter(
        bookId: String,
        bookTitle: String,
        bookAuthor: String,
        chapterIndex: Int,
        chapterTitle: String,
        chapterText: String,
        startCharOffset: Int = 0,
    ) {
        this.bookId = bookId
        this.bookTitle = bookTitle
        this.bookAuthor = bookAuthor
        this.chapterIndex = chapterIndex
        this.chapterTitle = chapterTitle
        this.errorMessage = ""

        if (!initialized) {
            val initResult = driver.init()
            if (initResult.isFailure) {
                sentences = emptyList()
                sentenceIndex = 0
                status = TtsPlaybackStatus.ERROR
                errorMessage = initResult.exceptionOrNull()?.message ?: "TTS 语音引擎初始化失败"
                emitState()
                return
            }
            initialized = true
            val pendingVid = selectedVoiceId
            if (!pendingVid.isNullOrBlank()) {
                val applied = runCatching { driver.setVoice(pendingVid) }.getOrDefault(false)
                if (!applied) {
                    selectedVoiceId = null
                    emitState()
                }
            }
        }

        currentRawChapterText = chapterText
        sentences = buildAlignedSentences(chapterText)
        if (sentences.isEmpty()) {
            sentenceIndex = 0
            status = TtsPlaybackStatus.ERROR
            errorMessage = "当前章节暂无可朗读文本"
            emitState()
            return
        }

        sentenceIndex = findSentenceIndexForOffset(startCharOffset)
        val granted = audioFocusController.requestFocus {
            scope.launch { pause() }
        }
        if (!granted) {
            status = TtsPlaybackStatus.PAUSED
            errorMessage = ""
            emitState()
            return
        }
        speakCurrentSentence()
    }

    /**
     * Synchronously transitions to [TtsPlaybackStatus.PAUSED] and invalidates in-flight chapter loads
     * so synchronous callbacks (such as the END_OF_CHAPTER sleep timer) immediately stop auto-advance.
     */
    fun requestPauseImmediate() {
        if (status != TtsPlaybackStatus.PLAYING) return
        sessionGeneration++
        activeRequestId = ""
        status = TtsPlaybackStatus.PAUSED
        emitState()
        scope.launch {
            driver.stop()
        }
    }

    suspend fun pause() {
        if (status != TtsPlaybackStatus.PLAYING) return
        sessionGeneration++
        activeRequestId = ""
        status = TtsPlaybackStatus.PAUSED
        driver.stop()
        emitState()
    }

    suspend fun resume() {
        if (status != TtsPlaybackStatus.PAUSED || sentences.isEmpty()) return
        val granted = audioFocusController.requestFocus {
            scope.launch { pause() }
        }
        if (!granted) {
            emitState()
            return
        }
        speakCurrentSentence()
    }

    suspend fun togglePlayPause() {
        when (status) {
            TtsPlaybackStatus.PLAYING -> pause()
            TtsPlaybackStatus.PAUSED -> resume()
            else -> Unit
        }
    }

    suspend fun nextSentence() {
        if (sentences.isEmpty()) return
        if (sentenceIndex + 1 < sentences.size) {
            val wasPaused = status == TtsPlaybackStatus.PAUSED
            val gen = ++sessionGeneration
            activeRequestId = ""
            sentenceIndex++
            driver.stop()
            if (gen != sessionGeneration) return
            if (wasPaused) {
                val granted = audioFocusController.requestFocus { scope.launch { pause() } }
                if (!granted || gen != sessionGeneration) {
                    emitState()
                    return
                }
            }
            speakCurrentSentence(expectedGen = gen)
        } else {
            nextChapter()
        }
    }

    suspend fun previousSentence() {
        if (sentences.isEmpty()) return
        if (sentenceIndex > 0) {
            val wasPaused = status == TtsPlaybackStatus.PAUSED
            val gen = ++sessionGeneration
            activeRequestId = ""
            sentenceIndex--
            driver.stop()
            if (gen != sessionGeneration) return
            if (wasPaused) {
                val granted = audioFocusController.requestFocus { scope.launch { pause() } }
                if (!granted || gen != sessionGeneration) {
                    emitState()
                    return
                }
            }
            speakCurrentSentence(expectedGen = gen)
        } else {
            previousChapter()
        }
    }

    suspend fun nextChapter(): Boolean {
        val provider = chapterProvider
        if (provider == null) {
            stop()
            return false
        }
        val wasPaused = status == TtsPlaybackStatus.PAUSED
        val gen = ++sessionGeneration
        activeRequestId = ""
        val next = provider.loadChapter(chapterIndex + 1)
        if (gen != sessionGeneration) return false
        if (next == null) {
            stop()
            return false
        }
        driver.stop()
        if (gen != sessionGeneration) return false
        chapterIndex = next.chapterIndex
        chapterTitle = next.chapterTitle
        currentRawChapterText = next.chapterText
        sentences = buildAlignedSentences(next.chapterText)
        sentenceIndex = 0
        if (sentences.isEmpty()) {
            stop()
            return false
        }
        if (wasPaused) {
            val granted = audioFocusController.requestFocus { scope.launch { pause() } }
            if (!granted) {
                status = TtsPlaybackStatus.PAUSED
                emitState()
                return false
            }
        }
        speakCurrentSentence()
        return true
    }

    suspend fun previousChapter(): Boolean {
        val provider = chapterProvider
        if (provider == null || chapterIndex <= 0) return false
        val wasPaused = status == TtsPlaybackStatus.PAUSED
        val gen = ++sessionGeneration
        activeRequestId = ""
        val prev = provider.loadChapter(chapterIndex - 1)
        if (gen != sessionGeneration || prev == null) return false
        driver.stop()
        if (gen != sessionGeneration) return false
        chapterIndex = prev.chapterIndex
        chapterTitle = prev.chapterTitle
        currentRawChapterText = prev.chapterText
        sentences = buildAlignedSentences(prev.chapterText)
        sentenceIndex = 0
        if (sentences.isEmpty()) {
            stop()
            return false
        }
        if (wasPaused) {
            val granted = audioFocusController.requestFocus { scope.launch { pause() } }
            if (!granted) {
                status = TtsPlaybackStatus.PAUSED
                emitState()
                return false
            }
        }
        speakCurrentSentence()
        return true
    }

    suspend fun stop() {
        sessionGeneration++
        activeRequestId = ""
        status = TtsPlaybackStatus.IDLE
        errorMessage = ""
        sleepTimerMinutes = 0
        timerScheduler.cancel()
        driver.stop()
        audioFocusController.abandonFocus()
        emitState()
    }

    suspend fun shutdown() {
        stop()
        if (initialized) {
            driver.shutdown()
            initialized = false
        } else {
            driver.shutdown()
        }
    }

    /**
     * Synchronous cleanup for Compose `onDispose` so platform TTS service connections
     * are unbound immediately without waiting on a cancelling coroutine scope.
     */
    fun shutdownImmediate() {
        sessionGeneration++
        activeRequestId = ""
        status = TtsPlaybackStatus.IDLE
        errorMessage = ""
        sleepTimerMinutes = 0
        timerScheduler.cancel()
        audioFocusController.abandonFocus()
        initialized = false
        driver.shutdownImmediate()
        emitState()
    }

    fun handleSpeechStart(requestId: String) {
        if (requestId != activeRequestId) return
        status = TtsPlaybackStatus.PLAYING
        emitState()
    }

    suspend fun handleSpeechComplete(requestId: String) {
        if (requestId != activeRequestId || status != TtsPlaybackStatus.PLAYING) return
        if (sentenceIndex + 1 < sentences.size) {
            sentenceIndex++
            speakCurrentSentence()
        } else {
            chapterCompletedListener?.invoke(chapterIndex)
            if (status == TtsPlaybackStatus.PLAYING) {
                nextChapter()
            }
        }
    }

    fun handleSpeechStop(requestId: String) {
        if (requestId != activeRequestId) return
        activeRequestId = ""
    }

    fun handleSpeechError(requestId: String, message: String) {
        if (requestId != activeRequestId) return
        activeRequestId = ""
        status = TtsPlaybackStatus.ERROR
        errorMessage = message.ifBlank { "TTS 语音播报出错" }
        audioFocusController.abandonFocus()
        emitState()
    }

    private fun findSentenceIndexForOffset(charOffset: Int): Int {
        for (i in sentences.indices) {
            if (charOffset <= sentences[i].endCharOffset) return i
        }
        return 0
    }

    private suspend fun speakCurrentSentence(expectedGen: Long = sessionGeneration) {
        if (expectedGen != sessionGeneration) return
        val sentence = sentences.getOrNull(sentenceIndex) ?: return
        requestCounter++
        val reqId = "omni_tts_$requestCounter"
        activeRequestId = reqId
        status = TtsPlaybackStatus.PLAYING
        errorMessage = ""

        progressSyncListener?.invoke(
            chapterIndex,
            sentence.startCharOffset,
            sentence.text.take(24),
        )
        emitState()

        val res = driver.speak(sentence.text, reqId, speed, pitch)
        if (expectedGen != sessionGeneration || reqId != activeRequestId) return
        if (res.isFailure) {
            handleSpeechError(reqId, res.exceptionOrNull()?.message ?: "TTS 朗读失败")
        }
    }

    private fun emitState() {
        _snapshot.value = getSnapshot()
    }
}
