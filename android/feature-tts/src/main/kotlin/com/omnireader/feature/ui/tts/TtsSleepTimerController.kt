package com.omnireader.feature.ui.tts

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.ceil

enum class TtsSleepTimerMode(val wire: String, val label: String, val minutes: Int) {
    OFF("off", "关闭", 0),
    MINUTES_15("minutes_15", "15 分钟", 15),
    MINUTES_30("minutes_30", "30 分钟", 30),
    MINUTES_60("minutes_60", "60 分钟", 60),
    END_OF_CHAPTER("end_of_chapter", "读完本章", 0),
}

data class TtsSleepTimerState(
    val mode: TtsSleepTimerMode = TtsSleepTimerMode.OFF,
    val remainingSec: Int = 0,
    val targetEndMs: Long = 0L,
    val stopAfterChapterIndex: Int = -1,
)

data class TtsSleepTimerTickResult(
    val state: TtsSleepTimerState,
    val shouldPause: Boolean,
)

data class PageCharRange(
    val pageIndex: Int,
    val startCharOffset: Int,
    val endCharOffset: Int,
)

data class SentencePageLocation(
    val pageIndex: Int,
    val highlightStart: Int,
    val highlightEnd: Int,
)

fun tickSleepTimer(
    state: TtsSleepTimerState,
    nowMs: Long,
    currentChapterIndex: Int,
    chapterJustCompleted: Boolean = false,
): TtsSleepTimerTickResult {
    if (state.mode == TtsSleepTimerMode.OFF) {
        return TtsSleepTimerTickResult(TtsSleepTimerState(), shouldPause = false)
    }
    if (state.mode == TtsSleepTimerMode.END_OF_CHAPTER) {
        val targetCh = state.stopAfterChapterIndex
        if (chapterJustCompleted && (targetCh < 0 || currentChapterIndex >= targetCh)) {
            return TtsSleepTimerTickResult(TtsSleepTimerState(), shouldPause = true)
        }
        return TtsSleepTimerTickResult(state, shouldPause = false)
    }
    val remainingMs = (state.targetEndMs - nowMs).coerceAtLeast(0L)
    if (remainingMs <= 0L) {
        return TtsSleepTimerTickResult(TtsSleepTimerState(), shouldPause = true)
    }
    val remainingSec = ceil(remainingMs / 1000.0).toInt()
    return TtsSleepTimerTickResult(
        state = state.copy(remainingSec = remainingSec),
        shouldPause = false,
    )
}

fun locateSentenceOnPages(
    pageRanges: List<PageCharRange>,
    sentenceStart: Int,
    sentenceEnd: Int,
): SentencePageLocation {
    if (pageRanges.isEmpty()) return SentencePageLocation(0, 0, 0)
    val sStart = sentenceStart.coerceAtLeast(0)
    val sEnd = sentenceEnd.coerceAtLeast(sStart)
    for (p in pageRanges) {
        if (sStart < p.endCharOffset && sEnd > p.startCharOffset) {
            return SentencePageLocation(
                pageIndex = p.pageIndex,
                highlightStart = maxOf(p.startCharOffset, sStart),
                highlightEnd = minOf(p.endCharOffset, sEnd),
            )
        }
    }
    val last = pageRanges.last()
    if (sStart >= last.endCharOffset) {
        return SentencePageLocation(last.pageIndex, last.startCharOffset, last.endCharOffset)
    }
    val first = pageRanges.first()
    return SentencePageLocation(first.pageIndex, first.startCharOffset, first.endCharOffset)
}

fun formatSleepTimerShortLabel(state: TtsSleepTimerState): String = when (state.mode) {
    TtsSleepTimerMode.OFF -> "定时"
    TtsSleepTimerMode.END_OF_CHAPTER -> "本章末停"
    else -> {
        val sec = state.remainingSec.coerceAtLeast(0)
        val mm = sec / 60
        val ss = sec % 60
        String.format("%02d:%02d", mm, ss)
    }
}

/**
 * Isolated TTS sleep timer controller whose 1-second tick stream is observed only by `TtsFloatingBar`,
 * preventing any recomposition of the underlying reader canvas.
 */
class TtsSleepTimerController(
    private val scope: CoroutineScope? = null,
    private val nowMsProvider: () -> Long = { System.currentTimeMillis() },
    private val onTimerExpired: (String) -> Unit = {},
) {
    private val _state = MutableStateFlow(TtsSleepTimerState())
    val state: StateFlow<TtsSleepTimerState> = _state.asStateFlow()

    private var tickerJob: Job? = null
    private var currentChapterIndex: Int = 0

    fun setMode(mode: TtsSleepTimerMode, chapterIndex: Int = currentChapterIndex) {
        currentChapterIndex = chapterIndex
        stopTicker()
        val now = nowMsProvider()
        val next = when (mode) {
            TtsSleepTimerMode.OFF -> TtsSleepTimerState()
            TtsSleepTimerMode.END_OF_CHAPTER -> TtsSleepTimerState(
                mode = mode,
                remainingSec = 0,
                targetEndMs = 0L,
                stopAfterChapterIndex = chapterIndex,
            )
            else -> TtsSleepTimerState(
                mode = mode,
                remainingSec = mode.minutes * 60,
                targetEndMs = now + mode.minutes * 60_000L,
                stopAfterChapterIndex = -1,
            )
        }
        _state.value = next
        if (mode != TtsSleepTimerMode.OFF && mode != TtsSleepTimerMode.END_OF_CHAPTER) {
            startTicker()
        }
    }

    fun onTick(chapterIndex: Int = currentChapterIndex, chapterJustCompleted: Boolean = false): Boolean {
        currentChapterIndex = chapterIndex
        val result = tickSleepTimer(
            state = _state.value,
            nowMs = nowMsProvider(),
            currentChapterIndex = chapterIndex,
            chapterJustCompleted = chapterJustCompleted,
        )
        _state.value = result.state
        if (result.shouldPause) {
            stopTicker()
            onTimerExpired("定时关闭已到，已暂停朗读")
        }
        return result.shouldPause
    }

    fun onChapterCompleted(completedChapterIndex: Int): Boolean =
        onTick(chapterIndex = completedChapterIndex, chapterJustCompleted = true)

    fun clear() {
        stopTicker()
        _state.value = TtsSleepTimerState()
    }

    private fun startTicker() {
        val activeScope = scope ?: return
        tickerJob = activeScope.launch(Dispatchers.Main) {
            while (isActive && _state.value.mode != TtsSleepTimerMode.OFF && _state.value.mode != TtsSleepTimerMode.END_OF_CHAPTER) {
                delay(1000L)
                if (onTick(currentChapterIndex, false)) break
            }
        }
    }

    private fun stopTicker() {
        tickerJob?.cancel()
        tickerJob = null
    }
}
