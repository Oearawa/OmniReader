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
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.NotesStatsSnapshot
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingStatsSnapshot
import androidx.compose.foundation.layout.PaddingValues
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.OmniEmptyStateCard
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniMetricCell
import com.omnireader.feature.ui.theme.OmniSectionHeader
import com.omnireader.feature.ui.theme.WeReadBottomSheetContainer
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.omniSurfacePalette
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
    val surfacePal = omniSurfacePalette(pal.isDark)
    val todayMins = if (todayDurationSec <= 0) 0 else max(1, (todayDurationSec / 60.0).roundToInt())
    val summaryText = "今日已读 $todayMins 分钟 · 连续 $streakDays 天"

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .border(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, surfacePal.inkHairline, RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL))
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL))
            .clickable(role = Role.Button, onClick = onClick),
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
        color = surfacePal.paperSurface,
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
                        .background(if (todayDurationSec > 0) surfacePal.accent else surfacePal.inkSecondary.copy(alpha = 0.5f)),
                )
                Text(
                    text = summaryText,
                    color = surfacePal.inkPrimary,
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
                    color = surfacePal.accent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
                WeReadLineIcon(
                    name = WeReadIconName.CHEVRON_RIGHT,
                    tint = surfacePal.accent,
                    size = 14.dp,
                    strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                )
            }
        }
    }
}

@Composable
fun ReadingStatsTabScreen(
    snapshot: ReadingStatsSnapshot,
    bookProgressByKey: Map<String, Double>,
    onOpenBook: (String) -> Unit,
    sessions: List<ReadingSessionRecord> = emptyList(),
    notesStats: NotesStatsSnapshot = NotesStatsSnapshot(),
    onOpenNotesManager: (() -> Unit)? = null,
    onOpenNotesForBook: ((String) -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(surfacePal.paperCanvas),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = "统计",
                    color = surfacePal.inkPrimary,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Bold,
                )
                Text(
                    text = "闲置或切后台自动暂停计时",
                    color = surfacePal.inkSecondary,
                    fontSize = 12.sp,
                )
            }
            ReadingStatsBodyContent(
                snapshot = snapshot,
                bookProgressByKey = bookProgressByKey,
                onOpenBook = onOpenBook,
                sessions = sessions,
                notesStats = notesStats,
                onOpenNotesManager = onOpenNotesManager,
                onOpenNotesForBook = onOpenNotesForBook,
            )
            Spacer(modifier = Modifier.height(16.dp))
        }
    }
}

@Composable
fun ReadingStatsModalSheet(
    snapshot: ReadingStatsSnapshot,
    bookProgressByKey: Map<String, Double>,
    onOpenBook: (String) -> Unit,
    sessions: List<ReadingSessionRecord> = emptyList(),
    notesStats: NotesStatsSnapshot = NotesStatsSnapshot(),
    onOpenNotesManager: (() -> Unit)? = null,
    onOpenNotesForBook: ((String) -> Unit)? = null,
    onExportAllNotes: (() -> Unit)? = null,
    onDismiss: () -> Unit,
) {
    val pal = LocalWeReadPalette.current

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
                    ReadingStatsBodyContent(
                        snapshot = snapshot,
                        bookProgressByKey = bookProgressByKey,
                        onOpenBook = onOpenBook,
                        sessions = sessions,
                        notesStats = notesStats,
                        onOpenNotesManager = onOpenNotesManager,
                        onOpenNotesForBook = onOpenNotesForBook,
                    )
                    Spacer(modifier = Modifier.height(4.dp))
                }
            }
        }
    }
}

@Composable
private fun ReadingStatsBodyContent(
    snapshot: ReadingStatsSnapshot,
    bookProgressByKey: Map<String, Double>,
    onOpenBook: (String) -> Unit,
    sessions: List<ReadingSessionRecord> = emptyList(),
    notesStats: NotesStatsSnapshot = NotesStatsSnapshot(),
    onOpenNotesManager: (() -> Unit)? = null,
    onOpenNotesForBook: ((String) -> Unit)? = null,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val defaultSelected = (snapshot.last7Days.size - 1).coerceAtLeast(0)
    var selectedBarIdx by remember(snapshot.last7Days) { mutableIntStateOf(defaultSelected) }
    val safeSelectedIdx = selectedBarIdx.coerceIn(0, max(0, snapshot.last7Days.size - 1))
    val selectedBar = snapshot.last7Days.getOrNull(safeSelectedIdx)

                // 2x2 KPI Summary inside grouped card
                OmniGroupedCard(surfacePalette = surfacePal) {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            OmniMetricCell(
                                label = "今日阅读",
                                value = formatReadingDuration(snapshot.todayDurationSec),
                                surfacePalette = surfacePal,
                                highlight = snapshot.todayDurationSec > 0,
                                modifier = Modifier.weight(1f),
                            )
                            OmniMetricCell(
                                label = "本周阅读",
                                value = formatReadingDuration(snapshot.weekDurationSec),
                                surfacePalette = surfacePal,
                                modifier = Modifier.weight(1f),
                            )
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            OmniMetricCell(
                                label = "累计阅读",
                                value = formatReadingDuration(snapshot.totalDurationSec),
                                surfacePalette = surfacePal,
                                modifier = Modifier.weight(1f),
                            )
                            OmniMetricCell(
                                label = "连续天数",
                                value = "${snapshot.streakDays} 天",
                                surfacePalette = surfacePal,
                                highlight = snapshot.streakDays > 0,
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }

                // 7-day rounded bar chart card
                OmniGroupedCard(surfacePalette = surfacePal) {
                    Column(
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = "近 7 日分布",
                                color = surfacePal.inkPrimary,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                            if (selectedBar != null) {
                                Text(
                                    text = "${selectedBar.dateKey} · ${formatReadingDuration(selectedBar.durationSec)}",
                                    color = surfacePal.accent,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }

                        val bars = snapshot.last7Days
                        val maxSec = max(60, bars.maxOfOrNull { it.durationSec } ?: 60)
                        val accentColor = surfacePal.accent
                        val mutedColor = surfacePal.accent.copy(alpha = 0.28f)
                        val emptyColor = surfacePal.inkHairline
                        val hairlineColor = surfacePal.inkHairline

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
                    OmniSectionHeader(
                        title = "书籍阅读排行",
                        surfacePalette = surfacePal,
                    )
                    if (snapshot.bookRankings.isEmpty()) {
                        OmniEmptyStateCard(
                            title = "暂无阅读记录",
                            subtitle = "开始阅读书籍后，这里会自动统计每本书的累计时长与进度",
                            surfacePalette = surfacePal,
                        )
                    } else {
                        val topBooks = snapshot.bookRankings.take(8)
                        OmniGroupedCard(
                            surfacePalette = surfacePal,
                            contentPadding = PaddingValues(0.dp),
                        ) {
                            topBooks.forEachIndexed { idx, rank ->
                                if (idx > 0) {
                                    HorizontalDivider(thickness = 0.5.dp, color = surfacePal.inkHairline)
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
                                        color = if (idx < 3) surfacePal.accent else surfacePal.inkSecondary,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Bold,
                                    )
                                    Column(
                                        modifier = Modifier.weight(1f),
                                        verticalArrangement = Arrangement.spacedBy(2.dp),
                                    ) {
                                        Text(
                                            text = rank.bookTitle,
                                            color = surfacePal.inkPrimary,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.Medium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        Text(
                                            text = "进度 $pct%",
                                            color = surfacePal.inkSecondary,
                                            fontSize = 11.sp,
                                        )
                                    }
                                    Text(
                                        text = formatReadingDuration(rank.totalDurationSec),
                                        color = surfacePal.inkPrimary,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium,
                                    )
                                }
                            }
                        }
                    }
                }
                NotesStatsSection(
                    notesStats = notesStats,
                    onOpenNotesManager = onOpenNotesManager,
                    onOpenNotesForBook = onOpenNotesForBook,
                )
}

private fun statsNoteColorDot(colorWire: String): Color = when (AnnotationColor.fromWireValue(colorWire)) {
    AnnotationColor.YELLOW -> Color(0xFFF3B73F)
    AnnotationColor.BLUE -> Color(0xFF4F93E8)
    AnnotationColor.GREEN -> Color(0xFF4CAF7D)
    AnnotationColor.PINK -> Color(0xFFE66D8E)
    AnnotationColor.PURPLE -> Color(0xFF9C7CF4)
}

@Composable
private fun NotesStatsSection(
    notesStats: NotesStatsSnapshot,
    onOpenNotesManager: (() -> Unit)?,
    onOpenNotesForBook: ((String) -> Unit)?,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        OmniSectionHeader(
            title = "笔记统计",
            surfacePalette = surfacePal,
            trailingText = if (onOpenNotesManager != null) "管理笔记 ›" else null,
            onTrailingClick = onOpenNotesManager,
        )

        // 2x2 Notes KPI Grid inside grouped card
        OmniGroupedCard(surfacePalette = surfacePal) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    OmniMetricCell(
                        label = "累计笔记",
                        value = "${notesStats.totalNotesCount} 条",
                        surfacePalette = surfacePal,
                        highlight = notesStats.totalNotesCount > 0,
                        modifier = Modifier.weight(1f),
                    )
                    OmniMetricCell(
                        label = "想法批注",
                        value = "${notesStats.thoughtsCount} 条",
                        surfacePalette = surfacePal,
                        modifier = Modifier.weight(1f),
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    OmniMetricCell(
                        label = "涉及书籍",
                        value = "${notesStats.annotatedBooksCount} 本",
                        surfacePalette = surfacePal,
                        modifier = Modifier.weight(1f),
                    )
                    OmniMetricCell(
                        label = "近 7 日新增",
                        value = "${notesStats.weekNotesCount} 条",
                        surfacePalette = surfacePal,
                        highlight = notesStats.weekNotesCount > 0,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }

        // 4-color highlight distribution card
        if (notesStats.totalNotesCount > 0 && notesStats.colorDistribution.isNotEmpty()) {
            OmniGroupedCard(surfacePalette = surfacePal) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "划线颜色分布",
                        color = surfacePal.inkPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(8.dp)
                            .clip(RoundedCornerShape(4.dp))
                            .background(surfacePal.inkHairline),
                        horizontalArrangement = Arrangement.spacedBy(1.dp),
                    ) {
                        notesStats.colorDistribution.forEach { item ->
                            if (item.count > 0) {
                                Box(
                                    modifier = Modifier
                                        .weight(item.count.toFloat())
                                        .height(8.dp)
                                        .background(statsNoteColorDot(item.color)),
                                )
                            }
                        }
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        notesStats.colorDistribution.forEach { item ->
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(7.dp)
                                        .clip(CircleShape)
                                        .background(statsNoteColorDot(item.color)),
                                )
                                Text(
                                    text = "${item.label} ${item.count}",
                                    color = surfacePal.inkSecondary,
                                    fontSize = 11.sp,
                                )
                            }
                        }
                    }
                }
            }
        }

        // 7-day note activity bars
        if (notesStats.last7Days.isNotEmpty()) {
            OmniGroupedCard(surfacePalette = surfacePal) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = "近 7 日笔记活跃",
                            color = surfacePal.inkPrimary,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Text(
                            text = "今日 ${notesStats.todayNotesCount} 条",
                            color = surfacePal.accent,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                    val maxCount = max(1, notesStats.last7Days.maxOfOrNull { it.count } ?: 1)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(68.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.Bottom,
                    ) {
                        notesStats.last7Days.forEachIndexed { idx, bar ->
                            Column(
                                modifier = Modifier.weight(1f),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                val heightDp = if (bar.count <= 0) 4.dp else (44f * bar.count / maxCount).coerceAtLeast(8f).dp
                                Box(
                                    modifier = Modifier
                                        .size(width = 12.dp, height = heightDp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(
                                            when {
                                                idx == notesStats.last7Days.lastIndex && bar.count > 0 -> surfacePal.accent
                                                bar.count > 0 -> surfacePal.accent.copy(alpha = 0.36f)
                                                else -> surfacePal.inkHairline
                                            },
                                        ),
                                )
                                Text(
                                    text = if (idx == notesStats.last7Days.lastIndex) "今日" else bar.label,
                                    color = surfacePal.inkSecondary,
                                    fontSize = 10.sp,
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                }
            }
        }

        // Top annotated books ranking
        if (notesStats.topBooks.isNotEmpty()) {
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(0.dp),
            ) {
                notesStats.topBooks.take(5).forEachIndexed { idx, rank ->
                    if (idx > 0) {
                        HorizontalDivider(thickness = 0.5.dp, color = surfacePal.inkHairline)
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(enabled = onOpenNotesForBook != null) {
                                onOpenNotesForBook?.invoke(rank.bookId)
                            }
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text(
                            text = "${idx + 1}",
                            color = if (idx < 3) surfacePal.accent else surfacePal.inkSecondary,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                        )
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                text = rank.bookTitle,
                                color = surfacePal.inkPrimary,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (rank.thoughtCount > 0) {
                                Text(
                                    text = "${rank.thoughtCount} 条想法",
                                    color = surfacePal.inkSecondary,
                                    fontSize = 11.sp,
                                )
                            }
                        }
                        Text(
                            text = "${rank.totalCount} 条",
                            color = surfacePal.accent,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
            }
        }
    }
}
