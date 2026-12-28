package com.omnireader.feature.ui.tts

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadPalette
import kotlin.math.roundToInt

private val SPEED_PRESETS = listOf(0.75, 1.0, 1.25, 1.5, 2.0)
private val SLEEP_TIMER_PRESETS = listOf(0, 15, 30, 60)

/**
 * Draggable & collapsible floating mini TTS playback control bar,
 * visually & functionally aligned with WeRead minimalist aesthetic and HarmonyOS `TtsFloatingBar.ets`.
 * Absorbs pointer/click events so touches do not leak into underlying reader tap zones.
 */
@Composable
fun TtsFloatingBar(
    snapshot: TtsEngineSnapshot,
    onTogglePlayPause: () -> Unit,
    onPreviousSentence: () -> Unit,
    onNextSentence: () -> Unit,
    onNextChapter: () -> Unit,
    onCycleSpeed: (Double) -> Unit,
    onCycleSleepTimer: (Int) -> Unit,
    onClose: () -> Unit,
    sleepTimerController: TtsSleepTimerController? = null,
    onSelectSleepTimerMode: ((TtsSleepTimerMode) -> Unit)? = null,
    onToggleFollowReading: (() -> Unit)? = null,
    onOpenVoiceAndSkipSheet: (() -> Unit)? = null,
    showBackToReading: Boolean = false,
    onBackToReading: (() -> Unit)? = null,
    isDark: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val isVisible = snapshot.status == TtsPlaybackStatus.PLAYING ||
        snapshot.status == TtsPlaybackStatus.PAUSED ||
        snapshot.status == TtsPlaybackStatus.ERROR
    if (!isVisible) return

    var collapsed by remember { mutableStateOf(false) }
    var showTimerMenu by remember { mutableStateOf(false) }
    var offsetX by remember { mutableFloatStateOf(0f) }
    var offsetY by remember { mutableFloatStateOf(0f) }
    val timerState by sleepTimerController?.state?.collectAsState()
        ?: remember { mutableStateOf(TtsSleepTimerState()) }

    val pal = weReadPalette(isDark)
    val glassStyle = remember(isDark) {
        resolveReaderGlassStyle(if (isDark) "#111214" else "#F6F5F1", isDark)
    }
    val accentPillBg = if (isDark) Color(0x243B9EFF) else Color(0x141B88EE)
    val errorTint = Color(0xFFDC2626)

    val nextSpeed = remember(snapshot.speed) {
        SPEED_PRESETS.firstOrNull { it > snapshot.speed + 0.05 } ?: SPEED_PRESETS.first()
    }
    val nextTimerMinutes = remember(snapshot.sleepTimerMinutes) {
        val idx = SLEEP_TIMER_PRESETS.indexOf(snapshot.sleepTimerMinutes)
        if (idx >= 0) {
            SLEEP_TIMER_PRESETS[(idx + 1) % SLEEP_TIMER_PRESETS.size]
        } else {
            SLEEP_TIMER_PRESETS[1]
        }
    }

    val shape = RoundedCornerShape(OmniShapeTokens.RADIUS_SHEET)
    Box(
        modifier = modifier
            .navigationBarsPadding()
            .padding(end = OmniSpacingTokens.SPACE_200, bottom = OmniSpacingTokens.SPACE_250)
            .offset { IntOffset(offsetX.roundToInt(), offsetY.roundToInt()) },
    ) {
        OmniGlassSurface(
            glassStyle = glassStyle,
            shape = shape,
            enableBackdropBlur = false,
            shadowElevation = if (isDark) 10.dp else 8.dp,
            modifier = Modifier
                .pointerInput(Unit) {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent(PointerEventPass.Final)
                            event.changes.forEach { it.consume() }
                        }
                    }
                },
        ) {
            if (collapsed) {
                Row(
                    modifier = Modifier.padding(start = 14.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    val label = when (snapshot.status) {
                        TtsPlaybackStatus.PLAYING -> "听书中"
                        TtsPlaybackStatus.PAUSED -> "已暂停"
                        TtsPlaybackStatus.ERROR -> "朗读异常"
                        TtsPlaybackStatus.IDLE -> ""
                    }
                    Text(
                        text = label,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (snapshot.status == TtsPlaybackStatus.ERROR) errorTint else glassStyle.inkPrimary,
                    )
                    if (snapshot.status != TtsPlaybackStatus.ERROR) {
                        val isPlaying = snapshot.status == TtsPlaybackStatus.PLAYING
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .omniPressable(onClick = onTogglePlayPause)
                                .clip(CircleShape)
                                .background(accentPillBg)
                                .semantics { contentDescription = if (isPlaying) "暂停" else "播放" },
                            contentAlignment = Alignment.Center,
                        ) {
                            WeReadLineIcon(
                                name = if (isPlaying) WeReadIconName.PAUSE else WeReadIconName.PLAY,
                                tint = pal.accent,
                                size = 14.dp,
                                strokeWidth = 1.8.dp,
                            )
                        }
                    }
                    Box(
                        modifier = Modifier
                            .height(28.dp)
                            .omniPressable { collapsed = false }
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(pal.controlBg)
                            .semantics { contentDescription = "展开" }
                            .padding(horizontal = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(3.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.CHEVRON_UP,
                                tint = glassStyle.inkSecondary,
                                size = 12.dp,
                                strokeWidth = 1.7.dp,
                            )
                            Text("展开", fontSize = 11.sp, color = glassStyle.inkPrimary)
                        }
                    }
                }
            } else {
                Column(
                    modifier = Modifier
                        .widthIn(min = 292.dp, max = 336.dp)
                        .padding(OmniSpacingTokens.INSET_DEFAULT - 2.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    // Header row (draggable)
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .pointerInput(Unit) {
                                    detectDragGestures { change, dragAmount ->
                                        change.consume()
                                        offsetX += dragAmount.x
                                        offsetY += dragAmount.y
                                    }
                                },
                            verticalArrangement = Arrangement.spacedBy(3.dp),
                        ) {
                            Text(
                                text = "${snapshot.bookTitle} · ${snapshot.chapterTitle}".trim(' ', '·'),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = glassStyle.inkPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = if (snapshot.status == TtsPlaybackStatus.ERROR) {
                                    snapshot.errorMessage.ifBlank { "语音引擎不可用" }
                                } else {
                                    snapshot.currentSentenceText.ifBlank { "准备朗读..." }
                                },
                                fontSize = 11.sp,
                                color = if (snapshot.status == TtsPlaybackStatus.ERROR) errorTint else glassStyle.inkSecondary,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Box(
                            modifier = Modifier
                                .height(28.dp)
                                .omniPressable { collapsed = true }
                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                .background(pal.controlBg)
                                .semantics { contentDescription = "收起" }
                                .padding(horizontal = 10.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(3.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                WeReadLineIcon(
                                    name = WeReadIconName.CHEVRON_DOWN,
                                    tint = glassStyle.inkSecondary,
                                    size = 12.dp,
                                    strokeWidth = 1.7.dp,
                                )
                                Text("收起", fontSize = 11.sp, color = glassStyle.inkPrimary)
                            }
                        }
                    }

                    // Primary playback controls
                    if (snapshot.status != TtsPlaybackStatus.ERROR) {
                        val isPlaying = snapshot.status == TtsPlaybackStatus.PLAYING
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            TtsCapsuleButton(
                                label = "上句",
                                bg = pal.controlBg,
                                fg = glassStyle.inkPrimary,
                                onClick = onPreviousSentence,
                            )
                            Box(
                                modifier = Modifier
                                    .height(32.dp)
                                    .omniPressable(onClick = onTogglePlayPause)
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(accentPillBg)
                                    .padding(horizontal = 14.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    WeReadLineIcon(
                                        name = if (isPlaying) WeReadIconName.PAUSE else WeReadIconName.PLAY,
                                        tint = pal.accent,
                                        size = 13.dp,
                                        strokeWidth = 1.8.dp,
                                    )
                                    Text(
                                        text = if (isPlaying) "暂停" else "继续",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = pal.accent,
                                        maxLines = 1,
                                    )
                                }
                            }
                            TtsCapsuleButton(
                                label = "下句",
                                bg = pal.controlBg,
                                fg = glassStyle.inkPrimary,
                                onClick = onNextSentence,
                            )
                            Spacer(modifier = Modifier.weight(1f))
                            Box(
                                modifier = Modifier
                                    .height(30.dp)
                                    .omniPressable(onClick = onNextChapter)
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(pal.controlBg)
                                    .padding(horizontal = 10.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text("下一章", fontSize = 11.sp, color = glassStyle.inkSecondary, maxLines = 1)
                                    WeReadLineIcon(
                                        name = WeReadIconName.SKIP_NEXT,
                                        tint = glassStyle.inkSecondary,
                                        size = 12.dp,
                                        strokeWidth = 1.7.dp,
                                    )
                                }
                            }
                        }
                    }

                    HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = glassStyle.strokeOuter)

                    // Bottom status & speed / timer / close bar
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = if (snapshot.status != TtsPlaybackStatus.ERROR && snapshot.totalSentences > 0) {
                                "第 ${snapshot.sentenceIndex + 1}/${snapshot.totalSentences} 句"
                            } else {
                                "听书控制"
                            },
                            fontSize = 11.sp,
                            color = glassStyle.inkSecondary,
                            maxLines = 1,
                            modifier = Modifier.weight(1f),
                        )
                        TtsCapsuleButton(
                            label = "${snapshot.speed}x",
                            bg = pal.controlBg,
                            fg = glassStyle.inkPrimary,
                            heightDp = 28,
                            onClick = { onCycleSpeed(nextSpeed) },
                        )
                        if (onOpenVoiceAndSkipSheet != null) {
                            TtsCapsuleButton(
                                label = "音色",
                                bg = if (!snapshot.selectedVoiceId.isNullOrBlank()) accentPillBg else pal.controlBg,
                                fg = if (!snapshot.selectedVoiceId.isNullOrBlank()) pal.accent else glassStyle.inkPrimary,
                                heightDp = 28,
                                onClick = onOpenVoiceAndSkipSheet,
                            )
                        }
                        if (onToggleFollowReading != null) {
                            TtsCapsuleButton(
                                label = if (showBackToReading && onBackToReading != null) "回到朗读" else if (snapshot.followReading) "跟随中" else "跟随",
                                bg = if (snapshot.followReading || showBackToReading) accentPillBg else pal.controlBg,
                                fg = if (snapshot.followReading || showBackToReading) pal.accent else glassStyle.inkSecondary,
                                heightDp = 28,
                                onClick = {
                                    if (showBackToReading && onBackToReading != null) {
                                        onBackToReading()
                                    } else {
                                        onToggleFollowReading()
                                    }
                                },
                            )
                        }
                        val timerActive = timerState.mode != TtsSleepTimerMode.OFF || snapshot.sleepTimerMinutes > 0
                        val timerLabel = if (sleepTimerController != null) {
                            formatSleepTimerShortLabel(timerState)
                        } else if (snapshot.sleepTimerMinutes > 0) {
                            "${snapshot.sleepTimerMinutes}m"
                        } else {
                            "定时"
                        }
                        TtsCapsuleButton(
                            label = timerLabel,
                            bg = if (timerActive) accentPillBg else pal.controlBg,
                            fg = if (timerActive) pal.accent else glassStyle.inkPrimary,
                            heightDp = 28,
                            onClick = {
                                if (onSelectSleepTimerMode != null) {
                                    showTimerMenu = !showTimerMenu
                                } else {
                                    onCycleSleepTimer(nextTimerMinutes)
                                }
                            },
                        )
                        Box(
                            modifier = Modifier
                                .height(28.dp)
                                .omniPressable(onClick = onClose)
                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                .background(pal.controlBg)
                                .semantics { contentDescription = "关闭" }
                                .padding(horizontal = 9.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.CLOSE,
                                tint = glassStyle.inkSecondary,
                                size = 12.dp,
                                strokeWidth = 1.8.dp,
                            )
                        }
                    }
                    if (showTimerMenu && onSelectSleepTimerMode != null) {
                        HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = glassStyle.strokeOuter)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            TtsSleepTimerMode.entries.forEach { mode ->
                                val selected = timerState.mode == mode
                                TtsCapsuleButton(
                                    label = mode.label,
                                    bg = if (selected) accentPillBg else pal.controlBg,
                                    fg = if (selected) pal.accent else glassStyle.inkPrimary,
                                    heightDp = 26,
                                    onClick = {
                                        onSelectSleepTimerMode(mode)
                                        showTimerMenu = false
                                    },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun TtsCapsuleButton(
    label: String,
    bg: Color,
    fg: Color,
    heightDp: Int = 30,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .height(heightDp.dp)
            .omniPressable(onClick = onClick)
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
            .background(bg)
            .padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            fontSize = 11.sp,
            color = fg,
            maxLines = 1,
        )
    }
}
