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
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadPalette
import kotlin.math.roundToInt

private val SPEED_PRESETS = listOf(0.75, 1.0, 1.25, 1.5, 2.0)
private val SLEEP_TIMER_PRESETS = listOf(0, 15, 30, 60)

/**
 * Single-layer frosted-glass floating TTS playback bar,
 * visually aligned with Reader HUD sheets and HarmonyOS `TtsFloatingBar.ets`.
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
    onToggleBackgroundPlayback: (() -> Unit)? = null,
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
        resolveReaderGlassStyle(if (isDark) "#14161A" else "#F6F5F1", isDark)
    }
    val quietFill = if (isDark) Color(0x18FFFFFF) else Color(0x0B000000)
    val accentPillBg = if (isDark) Color(0x283B9EFF) else Color(0x181B88EE)
    val errorTint = Color(0xFFDC2626)

    val nextSpeed = remember(snapshot.speed) {
        SPEED_PRESETS.firstOrNull { it > snapshot.speed + 0.05 } ?: SPEED_PRESETS.first()
    }
    val nextTimerMinutes = remember(snapshot.sleepTimerMinutes) {
        val idx = SLEEP_TIMER_PRESETS.indexOf(snapshot.sleepTimerMinutes)
        if (idx >= 0) SLEEP_TIMER_PRESETS[(idx + 1) % SLEEP_TIMER_PRESETS.size] else SLEEP_TIMER_PRESETS[1]
    }

    val shape = RoundedCornerShape(if (collapsed) OmniShapeTokens.RADIUS_PILL else OmniShapeTokens.RADIUS_SHEET)
    Box(
        modifier = modifier
            .navigationBarsPadding()
            .padding(horizontal = 16.dp, vertical = 18.dp)
            .offset { IntOffset(offsetX.roundToInt(), offsetY.roundToInt()) },
    ) {
        OmniGlassSurface(
            glassStyle = glassStyle,
            shape = shape,
            enableBackdropBlur = true,
            shadowElevation = if (isDark) 12.dp else 10.dp,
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
                    modifier = Modifier.padding(start = 14.dp, end = 8.dp, top = 7.dp, bottom = 7.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .size(7.dp)
                            .clip(CircleShape)
                            .background(
                                when (snapshot.status) {
                                    TtsPlaybackStatus.PLAYING -> pal.accent
                                    TtsPlaybackStatus.ERROR -> errorTint
                                    else -> glassStyle.inkSecondary
                                },
                            ),
                    )
                    Text(
                        text = when (snapshot.status) {
                            TtsPlaybackStatus.PLAYING -> "听书中"
                            TtsPlaybackStatus.PAUSED -> "已暂停"
                            TtsPlaybackStatus.ERROR -> "朗读异常"
                            TtsPlaybackStatus.IDLE -> ""
                        },
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (snapshot.status == TtsPlaybackStatus.ERROR) errorTint else glassStyle.inkPrimary,
                    )
                    if (snapshot.status != TtsPlaybackStatus.ERROR) {
                        val isPlaying = snapshot.status == TtsPlaybackStatus.PLAYING
                        TtsIconCircleButton(
                            iconName = if (isPlaying) WeReadIconName.PAUSE else WeReadIconName.PLAY,
                            tint = pal.accent,
                            bg = accentPillBg,
                            contentDesc = if (isPlaying) "暂停" else "播放",
                            onClick = onTogglePlayPause,
                        )
                    }
                    TtsIconCircleButton(
                        iconName = WeReadIconName.CHEVRON_UP,
                        tint = glassStyle.inkSecondary,
                        bg = quietFill,
                        contentDesc = "展开",
                        onClick = { collapsed = false },
                    )
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .widthIn(max = 392.dp)
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    // Tier 1: Draggable header with title, sentence counter, collapse & close
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .pointerInput(Unit) {
                                detectDragGestures { change, dragAmount ->
                                    change.consume()
                                    offsetX += dragAmount.x
                                    offsetY += dragAmount.y
                                }
                            },
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            modifier = Modifier
                                .size(7.dp)
                                .clip(CircleShape)
                                .background(
                                    when (snapshot.status) {
                                        TtsPlaybackStatus.PLAYING -> pal.accent
                                        TtsPlaybackStatus.ERROR -> errorTint
                                        else -> glassStyle.inkSecondary
                                    },
                                ),
                        )
                        Text(
                            text = "${snapshot.bookTitle} · ${snapshot.chapterTitle}".trim(' ', '·'),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = glassStyle.inkPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        if (snapshot.status != TtsPlaybackStatus.ERROR && snapshot.totalSentences > 0) {
                            Text(
                                text = "${snapshot.sentenceIndex + 1}/${snapshot.totalSentences}",
                                fontSize = 11.sp,
                                color = glassStyle.inkSecondary,
                                maxLines = 1,
                            )
                        }
                        TtsIconCircleButton(
                            iconName = WeReadIconName.CHEVRON_DOWN,
                            tint = glassStyle.inkSecondary,
                            bg = quietFill,
                            contentDesc = "收起",
                            onClick = { collapsed = true },
                        )
                        TtsIconCircleButton(
                            iconName = WeReadIconName.CLOSE,
                            tint = glassStyle.inkSecondary,
                            bg = quietFill,
                            contentDesc = "关闭",
                            onClick = onClose,
                        )
                    }

                    // Tier 2: Current sentence preview
                    Text(
                        text = if (snapshot.status == TtsPlaybackStatus.ERROR) {
                            snapshot.errorMessage.ifBlank { "语音引擎不可用" }
                        } else {
                            snapshot.currentSentenceText.ifBlank { "准备朗读…" }
                        },
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                        color = if (snapshot.status == TtsPlaybackStatus.ERROR) errorTint else glassStyle.inkSecondary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.fillMaxWidth(),
                    )

                    // Tier 3: Primary playback transport row
                    if (snapshot.status != TtsPlaybackStatus.ERROR) {
                        val isPlaying = snapshot.status == TtsPlaybackStatus.PLAYING
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            TtsCapsuleButton(
                                label = "上句",
                                bg = quietFill,
                                fg = glassStyle.inkPrimary,
                                heightDp = 34,
                                modifier = Modifier.weight(1f),
                                onClick = onPreviousSentence,
                            )
                            Box(
                                modifier = Modifier
                                    .weight(1.35f)
                                    .height(34.dp)
                                    .omniPressable(onClick = onTogglePlayPause)
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(accentPillBg)
                                    .semantics { contentDescription = if (isPlaying) "暂停" else "继续" },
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
                                        strokeWidth = 1.9.dp,
                                    )
                                    Text(
                                        text = if (isPlaying) "暂停" else "继续",
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = pal.accent,
                                        maxLines = 1,
                                    )
                                }
                            }
                            TtsCapsuleButton(
                                label = "下句",
                                bg = quietFill,
                                fg = glassStyle.inkPrimary,
                                heightDp = 34,
                                modifier = Modifier.weight(1f),
                                onClick = onNextSentence,
                            )
                            Box(
                                modifier = Modifier
                                    .weight(1.1f)
                                    .height(34.dp)
                                    .omniPressable(onClick = onNextChapter)
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(quietFill)
                                    .semantics { contentDescription = "下一章" },
                                contentAlignment = Alignment.Center,
                            ) {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text("下章", fontSize = 12.sp, color = glassStyle.inkPrimary, maxLines = 1)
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

                    HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)

                    // Tier 4: Utility controls (speed, settings, follow, timer)
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        TtsCapsuleButton(
                            label = "${snapshot.speed}x",
                            bg = quietFill,
                            fg = glassStyle.inkPrimary,
                            heightDp = 30,
                            modifier = Modifier.weight(1f),
                            onClick = { onCycleSpeed(nextSpeed) },
                        )
                        if (onOpenVoiceAndSkipSheet != null) {
                            TtsCapsuleButton(
                                label = "设置",
                                bg = quietFill,
                                fg = glassStyle.inkPrimary,
                                heightDp = 30,
                                modifier = Modifier.weight(1f),
                                onClick = onOpenVoiceAndSkipSheet,
                            )
                        }
                        if (onToggleFollowReading != null) {
                            val activeFollow = snapshot.followReading || showBackToReading
                            TtsCapsuleButton(
                                label = if (showBackToReading && onBackToReading != null) {
                                    "回朗读"
                                } else if (snapshot.followReading) {
                                    "跟随中"
                                } else {
                                    "跟随"
                                },
                                bg = if (activeFollow) accentPillBg else quietFill,
                                fg = if (activeFollow) pal.accent else glassStyle.inkSecondary,
                                heightDp = 30,
                                modifier = Modifier.weight(1f),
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
                            bg = if (timerActive) accentPillBg else quietFill,
                            fg = if (timerActive) pal.accent else glassStyle.inkPrimary,
                            heightDp = 30,
                            modifier = Modifier.weight(1f),
                            onClick = {
                                if (onSelectSleepTimerMode != null) {
                                    showTimerMenu = !showTimerMenu
                                } else {
                                    onCycleSleepTimer(nextTimerMinutes)
                                }
                            },
                        )
                    }

                    if (showTimerMenu && onSelectSleepTimerMode != null) {
                        HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            TtsSleepTimerMode.entries.forEach { mode ->
                                val selected = timerState.mode == mode
                                TtsCapsuleButton(
                                    label = mode.label,
                                    bg = if (selected) accentPillBg else quietFill,
                                    fg = if (selected) pal.accent else glassStyle.inkPrimary,
                                    heightDp = 28,
                                    modifier = Modifier.weight(1f),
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
private fun TtsIconCircleButton(
    iconName: WeReadIconName,
    tint: Color,
    bg: Color,
    contentDesc: String,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(28.dp)
            .omniPressable(onClick = onClick)
            .clip(CircleShape)
            .background(bg)
            .semantics { contentDescription = contentDesc },
        contentAlignment = Alignment.Center,
    ) {
        WeReadLineIcon(
            name = iconName,
            tint = tint,
            size = 13.dp,
            strokeWidth = 1.8.dp,
        )
    }
}

@Composable
private fun TtsCapsuleButton(
    label: String,
    bg: Color,
    fg: Color,
    heightDp: Int = 30,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Box(
        modifier = modifier
            .height(heightDp.dp)
            .omniPressable(onClick = onClick)
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
            .background(bg)
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
