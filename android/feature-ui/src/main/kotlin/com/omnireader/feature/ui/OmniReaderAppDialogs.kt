package com.omnireader.feature.ui

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.Book
import com.omnireader.core.model.epochMsToLocalDateKey
import com.omnireader.feature.ui.reader.BookImportProgress
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.OmniLoadingIndicator
import com.omnireader.feature.ui.theme.OmniLoadingPillCard
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.OmniGlassDialog
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniGlassCardFill
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import kotlin.math.roundToInt

@Composable
internal fun TrialHistoryDialog(
    trialHistoryBooks: List<Book>,
    appPalette: WeReadPalette,
    onRequestClearAll: () -> Unit,
    onOpenBook: (Book) -> Unit,
    onPromoteToBookshelf: (Book) -> Unit,
    onDeleteTrialBook: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val surfacePalette = omniSurfacePalette(appPalette.isDark)
    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
        modifier = Modifier.fillMaxWidth(0.92f),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "浏览历史 (${trialHistoryBooks.size})",
                    color = appPalette.primaryText,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                )
                if (trialHistoryBooks.isNotEmpty()) {
                    TextButton(onClick = onRequestClearAll) {
                        Text("清空历史", color = appPalette.danger, fontSize = 13.sp)
                    }
                }
            }
            if (trialHistoryBooks.isEmpty()) {
                Text(
                    text = "暂无浏览记录（近 30 天最多保留 50 本）",
                    fontSize = 13.sp,
                    color = appPalette.secondaryText,
                )
            } else {
                LazyColumn(
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 360.dp),
                ) {
                    items(
                        items = trialHistoryBooks,
                        key = { it.bookId },
                        contentType = { "trial_history_item" },
                    ) { item ->
                        val pct = (item.progressRatio * 100.0).toInt().coerceIn(0, 100)
                        val chLabel = item.currentLocator?.chapterIndex?.let { "第 ${it + 1} 章 · " }.orEmpty()
                        val dateLabel = if (item.lastReadAt > 0L) epochMsToLocalDateKey(item.lastReadAt) else ""
                        Surface(
                            shape = RoundedCornerShape(10.dp),
                            color = omniGlassCardFill(appPalette.isDark),
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { onOpenBook(item) },
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = item.title,
                                        color = appPalette.primaryText,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Medium,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = "${item.author.ifBlank { "未知" }} · ${chLabel}$pct%${if (dateLabel.isNotEmpty()) " · $dateLabel" else ""}",
                                        color = appPalette.secondaryText,
                                        fontSize = 11.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                WeReadTonalPillButton(
                                    text = "书架",
                                    palette = appPalette,
                                    leadingIcon = WeReadIconName.PLUS,
                                    active = true,
                                    onClick = { onPromoteToBookshelf(item) },
                                )
                                TextButton(
                                    onClick = { onDeleteTrialBook(item.bookId) },
                                    contentPadding = PaddingValues(horizontal = 6.dp, vertical = 2.dp),
                                ) {
                                    Text("删除", color = appPalette.secondaryText, fontSize = 12.sp)
                                }
                            }
                        }
                    }
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                WeReadTonalPillButton(
                    text = "关闭",
                    palette = appPalette,
                    active = true,
                    onClick = onDismiss,
                )
            }
        }
    }
}

@Composable
internal fun ClearTrialHistoryConfirmDialog(
    count: Int,
    appPalette: WeReadPalette,
    onConfirmClear: () -> Unit,
    onDismiss: () -> Unit,
) {
    val surfacePalette = omniSurfacePalette(appPalette.isDark)
    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
        modifier = Modifier.fillMaxWidth(0.86f),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("清空浏览历史", color = appPalette.primaryText, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            Text("清空全部 $count 条浏览记录及缓存？书架书籍不受影响。", color = appPalette.secondaryText, fontSize = 14.sp)
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                TextButton(onClick = onDismiss) {
                    Text("取消", color = appPalette.secondaryText)
                }
                TextButton(onClick = onConfirmClear) {
                    Text("清空", color = appPalette.danger)
                }
            }
        }
    }
}

@Composable
internal fun QuickImportSourceDialog(
    jsonText: String,
    appPalette: WeReadPalette,
    onJsonTextChange: (String) -> Unit,
    onConfirmImport: (String) -> Unit,
    onImportFromFile: () -> Unit,
    onDismiss: () -> Unit,
) {
    val surfacePalette = omniSurfacePalette(appPalette.isDark)
    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
        modifier = Modifier.fillMaxWidth(0.92f),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("导入 JSON", color = appPalette.primaryText, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            OutlinedTextField(
                value = jsonText,
                onValueChange = onJsonTextChange,
                placeholder = { Text("粘贴 JSON 内容", fontSize = 13.sp) },
                minLines = 5,
                maxLines = 10,
                modifier = Modifier.fillMaxWidth(),
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(onClick = onImportFromFile) {
                    Text("从文件导入", color = appPalette.accent)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    TextButton(onClick = onDismiss) {
                        Text("取消", color = appPalette.secondaryText)
                    }
                    TextButton(onClick = { onConfirmImport(jsonText) }) {
                        Text("导入", color = appPalette.accent)
                    }
                }
            }
        }
    }
}

@Composable
internal fun BookOpeningOverlay(
    stageMessage: String,
    appPalette: WeReadPalette,
    onCancel: () -> Unit,
) {
    val surfacePalette = omniSurfacePalette(appPalette.isDark)
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.28f))
            .clickable(enabled = true, onClick = {}),
        contentAlignment = Alignment.Center,
    ) {
        OmniLoadingPillCard(
            message = stageMessage.ifBlank { "正在打开书籍…" },
            surfacePalette = surfacePalette,
            cancelLabel = "取消",
            onCancel = onCancel,
            modifier = Modifier.padding(horizontal = 32.dp),
        )
    }
}

@Composable
internal fun BookImportProgressOverlay(
    progress: BookImportProgress,
    appPalette: WeReadPalette,
) {
    val surfacePalette = omniSurfacePalette(appPalette.isDark)
    val glassStyle = resolveReaderGlassStyle(
        bgHex = if (surfacePalette.isDark) "#1B1C20" else "#FFFFFF",
        isDark = surfacePalette.isDark,
    )
    val clamped = progress.fraction.coerceIn(0f, 1f)
    val animatedFraction by animateFloatAsState(
        targetValue = clamped,
        animationSpec = tween(durationMillis = 160, easing = FastOutSlowInEasing),
        label = "omniBookImportProgress",
    )
    val pct = (clamped * 100f).roundToInt().coerceIn(0, 100)
    val counterLabel = if (progress.totalCount > 1) {
        "${progress.currentIndex.coerceIn(1, progress.totalCount)} / ${progress.totalCount} · $pct%"
    } else {
        "$pct%"
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.28f))
            .clickable(enabled = true, onClick = {}),
        contentAlignment = Alignment.Center,
    ) {
        OmniGlassSurface(
            glassStyle = glassStyle,
            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
            shadowElevation = 10.dp,
            modifier = Modifier
                .padding(horizontal = 28.dp)
                .widthIn(min = 260.dp, max = 340.dp)
                .fillMaxWidth(),
        ) {
            Column(
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 18.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        OmniLoadingIndicator(color = surfacePalette.accent)
                        Text(
                            text = "正在导入书籍",
                            color = surfacePalette.inkPrimary,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                    Text(
                        text = counterLabel,
                        color = surfacePalette.accent,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                    )
                }

                if (progress.fileName.isNotBlank()) {
                    Text(
                        text = progress.fileName,
                        color = surfacePalette.inkPrimary,
                        fontSize = 13.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(6.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(surfacePalette.inkHairline),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(animatedFraction.coerceAtLeast(0.03f))
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(999.dp))
                            .background(surfacePalette.accent),
                    )
                }

                Text(
                    text = progress.stage.ifBlank { "正在处理本地文件…" },
                    color = surfacePalette.inkSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
