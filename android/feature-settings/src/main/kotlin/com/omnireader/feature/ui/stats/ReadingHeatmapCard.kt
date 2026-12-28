package com.omnireader.feature.ui.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.ReadingHeatmapCell
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.buildMonthlyReadingHeatmap
import com.omnireader.core.model.buildReadingHeatmap
import com.omnireader.core.model.epochMsToLocalDateKey
import com.omnireader.core.model.listBooksForDate
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniSurfacePalette
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniSurfacePalette
import java.util.Calendar

private val WEEKDAY_HEADERS = listOf("一", "二", "三", "四", "五", "六", "日")

private fun heatmapScale(surfacePal: OmniSurfacePalette): List<Color> {
    val emptyCell = if (surfacePal.isDark) surfacePal.paperElevated else surfacePal.paperCanvas
    val accent = surfacePal.accent
    return listOf(
        emptyCell,
        accent.copy(alpha = if (surfacePal.isDark) 0.28f else 0.22f),
        accent.copy(alpha = if (surfacePal.isDark) 0.50f else 0.44f),
        accent.copy(alpha = if (surfacePal.isDark) 0.74f else 0.72f),
        accent,
    )
}

private fun heatmapCellColor(level: Int, surfacePal: OmniSurfacePalette): Color {
    val scale = heatmapScale(surfacePal)
    return scale[level.coerceIn(0, scale.lastIndex)]
}

private fun firstDayWeekdayOffsetMonday(year: Int, month: Int): Int {
    val cal = Calendar.getInstance()
    cal.set(year, month - 1, 1, 12, 0, 0)
    // Calendar.SUNDAY=1, MONDAY=2 .. SATURDAY=7 -> Monday=0 .. Sunday=6
    val dow = cal.get(Calendar.DAY_OF_WEEK)
    return if (dow == Calendar.SUNDAY) 6 else dow - Calendar.MONDAY
}

/**
 * WeRead-style reading calendar heatmap card supporting:
 * - Rolling 12-week overview (84 days)
 * - Monthly calendar view with `<` / `>` month switching
 * - Interactive cell tap showing daily duration & clickable book breakdown
 */
@Composable
fun ReadingHeatmapCard(
    sessions: List<ReadingSessionRecord>,
    onOpenBook: (String) -> Unit,
    todayDateKey: String = epochMsToLocalDateKey(System.currentTimeMillis()),
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    var monthlyMode by remember { mutableStateOf(false) }

    val initialYear = remember(todayDateKey) {
        todayDateKey.take(4).toIntOrNull() ?: Calendar.getInstance().get(Calendar.YEAR)
    }
    val initialMonth = remember(todayDateKey) {
        todayDateKey.drop(5).take(2).toIntOrNull() ?: (Calendar.getInstance().get(Calendar.MONTH) + 1)
    }
    var viewYear by remember(initialYear) { mutableIntStateOf(initialYear) }
    var viewMonth by remember(initialMonth) { mutableIntStateOf(initialMonth) }

    val rollingSummary = remember(sessions, todayDateKey) {
        buildReadingHeatmap(sessions, endDateKey = todayDateKey, daysCount = 84)
    }
    val monthlySummary = remember(sessions, viewYear, viewMonth) {
        buildMonthlyReadingHeatmap(sessions, year = viewYear, month1To12 = viewMonth)
    }
    val activeSummary = if (monthlyMode) monthlySummary else rollingSummary

    var selectedDateKey by remember(monthlyMode, viewYear, viewMonth, todayDateKey) {
        mutableStateOf(
            activeSummary.cells.lastOrNull { it.durationSec > 0 }?.dateKey
                ?: activeSummary.cells.lastOrNull()?.dateKey
                ?: todayDateKey,
        )
    }
    val selectedCell = remember(activeSummary, selectedDateKey) {
        activeSummary.cells.firstOrNull { it.dateKey == selectedDateKey }
    }
    val selectedDayBooks = remember(sessions, selectedDateKey) {
        listBooksForDate(sessions, selectedDateKey)
    }

    OmniGroupedCard(
        surfacePalette = surfacePal,
        modifier = modifier,
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // Header + View Toggle
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "阅读日历热力图",
                    color = surfacePal.inkPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                )
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                        .background(if (surfacePal.isDark) surfacePal.paperElevated else surfacePal.paperCanvas)
                        .border(
                            WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                            surfacePal.inkHairline,
                            RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
                        )
                        .padding(2.dp),
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    HeatmapModeChip(
                        label = "近 12 周",
                        selected = !monthlyMode,
                        surfacePal = surfacePal,
                        onClick = { monthlyMode = false },
                    )
                    HeatmapModeChip(
                        label = "按月",
                        selected = monthlyMode,
                        surfacePal = surfacePal,
                        onClick = { monthlyMode = true },
                    )
                }
            }

            // Summary metrics
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "活跃 ${activeSummary.totalActiveDays} 天 · 最长连续 ${activeSummary.longestStreakDays} 天",
                    color = surfacePal.inkSecondary,
                    fontSize = 11.sp,
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("少", color = surfacePal.inkSecondary, fontSize = 10.sp)
                    heatmapScale(surfacePal).forEach { c ->
                        Box(
                            modifier = Modifier
                                .size(9.dp)
                                .clip(RoundedCornerShape(2.dp))
                                .background(c),
                        )
                    }
                    Text("多", color = surfacePal.inkSecondary, fontSize = 10.sp)
                }
            }

            if (!monthlyMode) {
                // 12-week overview: 12 columns x 7 rows
                val weeks = remember(rollingSummary.cells) {
                    rollingSummary.cells.chunked(7)
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    weeks.forEach { colCells ->
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            colCells.forEach { cell ->
                                val isSel = cell.dateKey == selectedDateKey
                                Box(
                                    modifier = Modifier
                                        .size(16.dp)
                                        .clip(RoundedCornerShape(4.dp))
                                        .background(heatmapCellColor(cell.level, surfacePal))
                                        .border(
                                            width = if (isSel) 1.6.dp else 0.dp,
                                            color = if (isSel) surfacePal.inkPrimary else Color.Transparent,
                                            shape = RoundedCornerShape(4.dp),
                                        )
                                        .clickable(role = Role.Button) { selectedDateKey = cell.dateKey }
                                        .semantics {
                                            contentDescription = "${cell.dateKey} ${formatReadingDuration(cell.durationSec)}"
                                        },
                                )
                            }
                        }
                    }
                }
            } else {
                // Monthly calendar with < / > switching
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    WeReadTonalPillButton(
                        text = "上月",
                        palette = pal,
                        leadingIcon = WeReadIconName.CHEVRON_LEFT,
                        active = true,
                        onClick = {
                            if (viewMonth == 1) {
                                viewYear -= 1
                                viewMonth = 12
                            } else {
                                viewMonth -= 1
                            }
                        },
                    )
                    Text(
                        text = "${viewYear}年${viewMonth}月",
                        color = pal.primaryText,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    WeReadTonalPillButton(
                        text = "下月",
                        palette = pal,
                        trailingIcon = WeReadIconName.CHEVRON_RIGHT,
                        active = true,
                        onClick = {
                            if (viewMonth == 12) {
                                viewYear += 1
                                viewMonth = 1
                            } else {
                                viewMonth += 1
                            }
                        },
                    )
                }

                Row(modifier = Modifier.fillMaxWidth()) {
                    WEEKDAY_HEADERS.forEach { wd ->
                        Text(
                            text = wd,
                            color = pal.secondaryText,
                            fontSize = 10.sp,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.weight(1f),
                        )
                    }
                }

                val leadingBlanks = remember(viewYear, viewMonth) {
                    firstDayWeekdayOffsetMonday(viewYear, viewMonth)
                }
                val paddedCells: List<ReadingHeatmapCell?> = remember(monthlySummary.cells, leadingBlanks) {
                    List(leadingBlanks) { null } + monthlySummary.cells
                }
                val rows = remember(paddedCells) { paddedCells.chunked(7) }

                Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    rows.forEach { rowCells ->
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            for (i in 0 until 7) {
                                val cell = rowCells.getOrNull(i)
                                if (cell == null) {
                                    Spacer(modifier = Modifier.weight(1f).height(28.dp))
                                } else {
                                    val isSel = cell.dateKey == selectedDateKey
                                    val dayNum = cell.dateKey.takeLast(2).toIntOrNull()?.toString() ?: ""
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(28.dp)
                                            .clip(RoundedCornerShape(6.dp))
                                            .background(heatmapCellColor(cell.level, surfacePal))
                                            .border(
                                                width = if (isSel) 1.5.dp else 0.dp,
                                                color = if (isSel) surfacePal.inkPrimary else Color.Transparent,
                                                shape = RoundedCornerShape(6.dp),
                                            )
                                            .clickable(role = Role.Button) { selectedDateKey = cell.dateKey },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            text = dayNum,
                                            color = if (cell.level >= 3) Color.White else surfacePal.inkPrimary,
                                            fontSize = 11.sp,
                                            fontWeight = if (isSel) FontWeight.Bold else FontWeight.Normal,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Selected day detail + book breakdown
            HorizontalDivider(thickness = 0.5.dp, color = surfacePal.inkHairline)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = selectedDateKey,
                    color = surfacePal.inkPrimary,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
                Text(
                    text = formatReadingDuration(selectedCell?.durationSec ?: 0),
                    color = if ((selectedCell?.durationSec ?: 0) > 0) surfacePal.accent else surfacePal.inkSecondary,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
            if (selectedDayBooks.isEmpty()) {
                Text(
                    text = "当日暂无阅读记录",
                    color = surfacePal.inkSecondary,
                    fontSize = 11.sp,
                )
            } else {
                val rowBg = if (surfacePal.isDark) surfacePal.paperElevated else surfacePal.paperCanvas
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    selectedDayBooks.take(4).forEach { rank ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(8.dp))
                                .background(rowBg)
                                .clickable(role = Role.Button) { onOpenBook(rank.bookId) }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = rank.bookTitle,
                                color = surfacePal.inkPrimary,
                                fontSize = 12.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f),
                            )
                            Text(
                                text = formatReadingDuration(rank.durationSec),
                                color = surfacePal.accent,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HeatmapModeChip(
    label: String,
    selected: Boolean,
    surfacePal: OmniSurfacePalette,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(if (selected) surfacePal.accent else Color.Transparent)
            .clickable(role = Role.Tab, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = if (selected) Color.White else surfacePal.inkSecondary,
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
        )
    }
}
