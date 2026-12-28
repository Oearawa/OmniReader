package com.omnireader.feature.ui.stats

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingStatsSnapshot
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.WeReadBottomSheetContainer
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import kotlin.math.max
import kotlin.math.roundToInt

fun formatReadingDuration(sec: Int): String {
    if (sec <= 0) return "0 分钟"
    if (sec < 60) return "${sec} 秒"
    val totalMinutes = sec / 60
    if (totalMinutes < 60) return "${totalMinutes} 分钟"
    val hours = totalMinutes / 60
    val remMinutes = totalMinutes % 60
    return if (remMinutes == 0) "${hours} 小时" else "${hours} 小时 ${remMinutes} 分钟"
}

@Composable
fun BookshelfReadingStatsStrip(
    todayDurationSec: Int,
    streakDays: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val todayMins = if (todayDurationSec <= 0) 0 else max(1, (todayDurationSec / 60.0).roundToInt())
    val summaryText = "今日已读 $todayMins 分钟 · 连续 $streakDays 天"

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .border(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal), RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL))
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL))
            .clickable(role = Role.Button, onClick = onClick),
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
        color = pal.surface,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(if (todayDurationSec > 0) pal.accent else pal.secondaryText.copy(alpha = 0.5f)),
                )
                Text(
                    text = summaryText,
                    color = pal.primaryText,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = "阅读统计",
                    color = pal.accent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
                WeReadLineIcon(
                    name = WeReadIconName.CHEVRON_RIGHT,
                    tint = pal.accent,
                    size = 14.dp,
                    strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                )
            }
        }
    }
}

@Composable
fun ReadingStatsModalSheet(
    snapshot: ReadingStatsSnapshot,
    bookProgressByKey: Map<String, Double>,
    onOpenBook: (String) -> Unit,
    sessions: List<ReadingSessionRecord> = emptyList(),
    onExportAllNotes: (() -> Unit)? = null,
    onDismiss: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val defaultSelected = (snapshot.last7Days.size - 1).coerceAtLeast(0)
    var selectedBarIdx by remember(snapshot.last7Days) { mutableIntStateOf(defaultSelected) }
    val safeSelectedIdx = selectedBarIdx.coerceIn(0, max(0, snapshot.last7Days.size - 1))
    val selectedBar = snapshot.last7Days.getOrNull(safeSelectedIdx)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x66000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.BottomCenter,
    ) {
        WeReadBottomSheetContainer(
            palette = pal,
            modifier = Modifier
                .statusBarsPadding()
                .displayCutoutPadding()
                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding(),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = "阅读时长统计",
                            color = pal.primaryText,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = "闲置或切后台自动暂停计时",
                            color = pal.secondaryText,
                            fontSize = 12.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Text(
                        text = "关闭",
                        color = pal.accent,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(role = Role.Button, onClick = onDismiss)
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }
                HorizontalDivider(thickness = 0.5.dp, color = pal.hairline)

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 20.dp, vertical = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    // 2x2 KPI Summary Cards
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    StatsKpiCard(
                        title = "今日阅读",
                        value = formatReadingDuration(snapshot.todayDurationSec),
                        highlight = snapshot.todayDurationSec > 0,
                        modifier = Modifier.weight(1f),
                    )
                    StatsKpiCard(
                        title = "本周阅读",
                        value = formatReadingDuration(snapshot.weekDurationSec),
                        highlight = false,
                        modifier = Modifier.weight(1f),
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    StatsKpiCard(
                        title = "累计阅读",
                        value = formatReadingDuration(snapshot.totalDurationSec),
                        highlight = false,
                        modifier = Modifier.weight(1f),
                    )
                    StatsKpiCard(
                        title = "连续天数",
                        value = "${snapshot.streakDays} 天",
                        highlight = snapshot.streakDays > 0,
                        modifier = Modifier.weight(1f),
                    )
                }

                // 7-day rounded bar chart card
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(0.5.dp, pal.hairline, RoundedCornerShape(14.dp)),
                    shape = RoundedCornerShape(14.dp),
                    color = pal.controlBg,
                ) {
                    Column(
                        modifier = Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = "近 7 日分布",
                                color = pal.primaryText,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                            if (selectedBar != null) {
                                Text(
                                    text = "${selectedBar.dateKey} · ${formatReadingDuration(selectedBar.durationSec)}",
                                    color = pal.accent,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }

                        val bars = snapshot.last7Days
                        val maxSec = max(60, bars.maxOfOrNull { it.durationSec } ?: 60)
                        val accentColor = pal.accent
                        val mutedColor = pal.accent.copy(alpha = 0.25f)
                        val emptyColor = pal.hairline
                        val hairlineColor = pal.hairline

                        Canvas(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(110.dp)
                                .pointerInput(bars) {
                                    detectTapGestures { offset ->
                                        if (bars.isNotEmpty() && size.width > 0) {
                                            val slotW = size.width.toFloat() / bars.size
                                            val tapped = (offset.x / slotW).toInt().coerceIn(0, bars.size - 1)
                                            selectedBarIdx = tapped
                                        }
                                    }
                                },
                        ) {
                            val count = max(1, bars.size)
                            val slotWidth = size.width / count
                            val barWidth = (slotWidth * 0.42f).coerceIn(10f, 36f)
                            val chartBottom = size.height - 6f
                            val maxBarHeight = (chartBottom - 10f).coerceAtLeast(16f)

                            drawLine(
                                color = hairlineColor,
                                start = Offset(0f, chartBottom),
                                end = Offset(size.width, chartBottom),
                                strokeWidth = 1f,
                            )

                            for (idx in bars.indices) {
                                val bar = bars[idx]
                                val ratio = (bar.durationSec.toFloat() / maxSec.toFloat()).coerceIn(0f, 1f)
                                val barHeight = if (bar.durationSec <= 0) 6f else (maxBarHeight * ratio).coerceAtLeast(10f)
                                val left = idx * slotWidth + (slotWidth - barWidth) / 2f
                                val top = chartBottom - barHeight
                                val barColor = when {
                                    idx == safeSelectedIdx -> accentColor
                                    bar.durationSec > 0 -> mutedColor
                                    else -> emptyColor
                                }
                                drawRoundRect(
                                    color = barColor,
                                    topLeft = Offset(left, top),
                                    size = Size(barWidth, barHeight),
                                    cornerRadius = CornerRadius(barWidth / 2f, barWidth / 2f),
                                )
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            bars.forEachIndexed { idx, bar ->
                                val isSel = idx == safeSelectedIdx
                                val label = if (idx == bars.lastIndex) "今日" else bar.label
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clickable(role = Role.Tab) { selectedBarIdx = idx },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = label,
                                        color = if (isSel) pal.accent else pal.secondaryText,
                                        fontSize = 10.sp,
                                        fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                        maxLines = 1,
                                    )
                                }
                            }
                        }
                    }
                }

                // Calendar heatmap card (12-week overview & monthly switcher)
                ReadingHeatmapCard(
                    sessions = sessions,
                    onOpenBook = onOpenBook,
                )

                // Book reading duration leaderboard
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = "书籍阅读排行",
                        color = pal.primaryText,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                    if (snapshot.bookRankings.isEmpty()) {
                        Text(
                            text = "暂无阅读记录",
                            color = pal.secondaryText,
                            fontSize = 13.sp,
                            modifier = Modifier.padding(vertical = 8.dp),
                        )
                    } else {
                        val topBooks = snapshot.bookRankings.take(8)
                        Surface(
                            modifier = Modifier
                                .fillMaxWidth()
                                .border(0.5.dp, pal.hairline, RoundedCornerShape(14.dp)),
                            shape = RoundedCornerShape(14.dp),
                            color = pal.surface,
                        ) {
                            Column {
                                topBooks.forEachIndexed { idx, rank ->
                                    if (idx > 0) {
                                        HorizontalDivider(thickness = 0.5.dp, color = pal.hairline)
                                    }
                                    val ratio = bookProgressByKey[rank.bookKey]
                                        ?: bookProgressByKey[rank.bookId]
                                        ?: 0.0
                                    val pct = (ratio * 100.0).roundToInt().coerceIn(0, 100)
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clickable(role = Role.Button) { onOpenBook(rank.bookId) }
                                            .padding(horizontal = 14.dp, vertical = 11.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    ) {
                                        Text(
                                            text = "${idx + 1}",
                                            color = if (idx < 3) pal.accent else pal.secondaryText,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Bold,
                                        )
                                        Column(
                                            modifier = Modifier.weight(1f),
                                            verticalArrangement = Arrangement.spacedBy(2.dp),
                                        ) {
                                            Text(
                                                text = rank.bookTitle,
                                                color = pal.primaryText,
                                                fontSize = 14.sp,
                                                fontWeight = FontWeight.Medium,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            Text(
                                                text = "进度 $pct%",
                                                color = pal.secondaryText,
                                                fontSize = 11.sp,
                                            )
                                        }
                                        Text(
                                            text = formatReadingDuration(rank.totalDurationSec),
                                            color = pal.primaryText,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Medium,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                if (onExportAllNotes != null) {
                    Spacer(modifier = Modifier.height(6.dp))
                    WeReadTonalPillButton(
                        text = "导出全部笔记（Markdown）",
                        palette = pal,
                        leadingIcon = WeReadIconName.EXPORT_MD,
                        active = true,
                        onClick = onExportAllNotes,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                    Spacer(modifier = Modifier.height(4.dp))
                }
            }
        }
    }
}

@Composable
private fun StatsKpiCard(
    title: String,
    value: String,
    highlight: Boolean,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    Surface(
        modifier = modifier.border(0.5.dp, pal.hairline, RoundedCornerShape(12.dp)),
        shape = RoundedCornerShape(12.dp),
        color = pal.controlBg,
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = title,
                color = pal.secondaryText,
                fontSize = 11.sp,
            )
            Text(
                text = value,
                color = if (highlight) pal.accent else pal.primaryText,
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
