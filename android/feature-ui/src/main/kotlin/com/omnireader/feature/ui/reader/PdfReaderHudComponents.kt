package com.omnireader.feature.ui.reader

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.ext.SdkExtensions
import android.util.LruCache
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.normalizeHighlightTags
import com.omnireader.engine.reader.pdf.PdfPageLayoutMode
import com.omnireader.feature.ui.theme.WeReadBottomSheetContainer
import com.omnireader.feature.ui.theme.WeReadCapsuleSlider
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.WeReadPillSearchBar
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.roundToInt

internal enum class PdfHudPanel {
    NONE,
    PROGRESS,
    LAYOUT,
    DISPLAY,
    NOTES,
}

internal enum class PdfDisplayFilter(
    val wireValue: String,
    val label: String,
    val overlayTint: Color,
    val canvasBg: Color,
) {
    NORMAL("normal", "默认", Color.Transparent, Color(0xFFF3F4F6)),
    EYE_CARE("eye_care", "护眼", Color(0x28E8D5A7), Color(0xFFF5EFE4)),
    NIGHT("night", "夜间", Color(0x96101216), Color(0xFF141518)),
}

@Composable
internal fun PdfReaderTopBar(
    visible: Boolean,
    bookTitle: String,
    currentPageIndex: Int,
    displayPageNumber: Int,
    totalPages: Int,
    showSearchBar: Boolean,
    searchInput: String,
    searchMatchCount: Int,
    currentSearchMatchIndex: Int,
    hudPalette: WeReadPalette,
    onBack: () -> Unit,
    onToggleSearchBar: () -> Unit,
    onSearchInputChange: (String) -> Unit,
    onSearchSubmit: () -> Unit,
    onPreviousSearchMatch: () -> Unit,
    onNextSearchMatch: () -> Unit,
    onCloseSearchBar: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimatedVisibility(
        visible = visible,
        enter = fadeIn() + slideInVertically { -it },
        exit = fadeOut() + slideOutVertically { -it },
        modifier = modifier,
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Surface(
                color = hudPalette.surface,
                shadowElevation = 4.dp,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = {},
                    ),
            ) {
                Column(modifier = Modifier.fillMaxWidth().statusBarsPadding()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(54.dp)
                            .padding(horizontal = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(CircleShape)
                                .clickable(role = Role.Button, onClick = onBack)
                                .semantics { contentDescription = "返回书架" },
                            contentAlignment = Alignment.Center,
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.BACK,
                                tint = hudPalette.primaryText,
                                size = 21.dp,
                                strokeWidth = 1.75.dp,
                            )
                        }

                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = bookTitle,
                                color = hudPalette.primaryText,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            val pct = (((currentPageIndex + 1).toDouble() / totalPages.coerceAtLeast(1)) * 100.0)
                                .roundToInt()
                                .coerceIn(0, 100)
                            Text(
                                text = "第 $displayPageNumber/$totalPages 页 · $pct%",
                                color = hudPalette.secondaryText,
                                fontSize = 11.sp,
                                maxLines = 1,
                            )
                        }

                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(CircleShape)
                                .clickable(role = Role.Button, onClick = onToggleSearchBar)
                                .semantics { contentDescription = "搜索 PDF" },
                            contentAlignment = Alignment.Center,
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.SEARCH,
                                tint = if (showSearchBar) hudPalette.accent else hudPalette.primaryText,
                                size = 20.dp,
                                strokeWidth = 1.7.dp,
                            )
                        }
                    }

                    if (showSearchBar) {
                        HorizontalDivider(thickness = 0.5.dp, color = hudPalette.hairline)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WeReadPillSearchBar(
                                query = searchInput,
                                onQueryChange = onSearchInputChange,
                                placeholder = "搜索 PDF 正文关键词",
                                palette = hudPalette,
                                onSubmit = onSearchSubmit,
                                modifier = Modifier.weight(1f),
                            )
                            if (searchMatchCount > 0) {
                                Text(
                                    text = "${currentSearchMatchIndex + 1}/$searchMatchCount",
                                    color = hudPalette.secondaryText,
                                    fontSize = 12.sp,
                                )
                                Box(
                                    modifier = Modifier
                                        .size(32.dp)
                                        .clip(CircleShape)
                                        .background(hudPalette.controlBg)
                                        .clickable(onClick = onPreviousSearchMatch),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    WeReadLineIcon(
                                        name = WeReadIconName.CHEVRON_UP,
                                        tint = hudPalette.primaryText,
                                        size = 15.dp,
                                    )
                                }
                                Box(
                                    modifier = Modifier
                                        .size(32.dp)
                                        .clip(CircleShape)
                                        .background(hudPalette.controlBg)
                                        .clickable(onClick = onNextSearchMatch),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    WeReadLineIcon(
                                        name = WeReadIconName.CHEVRON_DOWN,
                                        tint = hudPalette.primaryText,
                                        size = 15.dp,
                                    )
                                }
                            }
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .background(hudPalette.controlBg)
                                    .clickable(onClick = onCloseSearchBar),
                                contentAlignment = Alignment.Center,
                            ) {
                                WeReadLineIcon(
                                    name = WeReadIconName.CLOSE,
                                    tint = hudPalette.secondaryText,
                                    size = 15.dp,
                                )
                            }
                        }
                    }
                    HorizontalDivider(thickness = 0.5.dp, color = hudPalette.hairline)
                }
            }
        }
    }
}

@Composable
internal fun PdfReaderBottomDock(
    visible: Boolean,
    activePanel: PdfHudPanel,
    displayPageNumber: Int,
    totalPages: Int,
    isScrubbingPage: Boolean,
    scrubPageNumber: Int,
    zoomScale: Double,
    isFitWidthActive: Boolean,
    layoutMode: PdfPageLayoutMode,
    windowBrightness: Float,
    displayFilter: PdfDisplayFilter,
    hudPalette: WeReadPalette,
    onScrubChange: (Float) -> Unit,
    onScrubCommit: () -> Unit,
    onPreviousPage: () -> Unit,
    onNextPage: () -> Unit,
    onZoomOut: () -> Unit,
    onZoomIn: () -> Unit,
    onResetZoom: () -> Unit,
    onSetLayoutMode: (PdfPageLayoutMode) -> Unit,
    onBrightnessChange: (Float) -> Unit,
    onSelectDisplayFilter: (PdfDisplayFilter) -> Unit,
    onTogglePanel: (PdfHudPanel) -> Unit,
    modifier: Modifier = Modifier,
    pdfNotes: List<HighlightNoteRecord> = emptyList(),
    currentPageIndex: Int = 0,
    onAddNoteForCurrentPage: () -> Unit = {},
    onJumpToNotePage: (Int) -> Unit = {},
    onEditPdfNote: (HighlightNoteRecord) -> Unit = {},
    onDeletePdfNote: (HighlightNoteRecord) -> Unit = {},
) {
    AnimatedVisibility(
        visible = visible,
        enter = fadeIn() + slideInVertically { it },
        exit = fadeOut() + slideOutVertically { it },
        modifier = modifier,
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            when (activePanel) {
                PdfHudPanel.PROGRESS -> {
                    WeReadBottomSheetContainer(palette = hudPalette) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 18.dp, vertical = 16.dp),
                            verticalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                val displayNum = if (isScrubbingPage) scrubPageNumber else displayPageNumber
                                val pct = ((displayNum.toFloat() / totalPages.coerceAtLeast(1)) * 100f)
                                    .roundToInt()
                                    .coerceIn(0, 100)
                                Text(
                                    text = "页码定位 · 第 $displayNum / $totalPages 页",
                                    color = hudPalette.primaryText,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                                Text(
                                    text = "$pct%",
                                    color = hudPalette.secondaryText,
                                    fontSize = 12.sp,
                                )
                            }
                            WeReadCapsuleSlider(
                                value = (if (isScrubbingPage) scrubPageNumber else displayPageNumber).toFloat(),
                                onValueChange = onScrubChange,
                                palette = hudPalette,
                                valueRange = 1f..totalPages.coerceAtLeast(1).toFloat(),
                                centerPillText = "${if (isScrubbingPage) scrubPageNumber else displayPageNumber}页",
                                onValueChangeFinished = onScrubCommit,
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                PdfCapsuleOptionButton(
                                    label = "上一页",
                                    selected = false,
                                    palette = hudPalette,
                                    onClick = onPreviousPage,
                                )
                                PdfCapsuleOptionButton(
                                    label = "下一页",
                                    selected = false,
                                    palette = hudPalette,
                                    onClick = onNextPage,
                                )
                            }
                        }
                    }
                }

                PdfHudPanel.LAYOUT -> {
                    WeReadBottomSheetContainer(palette = hudPalette) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 18.dp, vertical = 16.dp),
                            verticalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                Text("缩放", color = hudPalette.secondaryText, fontSize = 13.sp, modifier = Modifier.width(42.dp))
                                PdfCapsuleOptionButton(
                                    label = "",
                                    icon = WeReadIconName.MINUS,
                                    selected = false,
                                    palette = hudPalette,
                                    onClick = onZoomOut,
                                    modifier = Modifier.weight(1f),
                                )
                                PdfCapsuleOptionButton(
                                    label = "${(zoomScale * 100).roundToInt()}%",
                                    selected = !isFitWidthActive,
                                    palette = hudPalette,
                                    onClick = onResetZoom,
                                    modifier = Modifier.weight(1f),
                                )
                                PdfCapsuleOptionButton(
                                    label = "",
                                    icon = WeReadIconName.PLUS,
                                    selected = false,
                                    palette = hudPalette,
                                    onClick = onZoomIn,
                                    modifier = Modifier.weight(1f),
                                )
                                PdfCapsuleOptionButton(
                                    label = "适合宽度",
                                    selected = isFitWidthActive,
                                    palette = hudPalette,
                                    onClick = onResetZoom,
                                    modifier = Modifier.weight(1.3f),
                                )
                            }

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                Text("版面", color = hudPalette.secondaryText, fontSize = 13.sp, modifier = Modifier.width(42.dp))
                                PdfCapsuleOptionButton(
                                    label = "单页排版",
                                    selected = layoutMode == PdfPageLayoutMode.SINGLE,
                                    palette = hudPalette,
                                    onClick = { onSetLayoutMode(PdfPageLayoutMode.SINGLE) },
                                    modifier = Modifier.weight(1f),
                                )
                                PdfCapsuleOptionButton(
                                    label = "双页对开",
                                    selected = layoutMode == PdfPageLayoutMode.DOUBLE,
                                    palette = hudPalette,
                                    onClick = { onSetLayoutMode(PdfPageLayoutMode.DOUBLE) },
                                    modifier = Modifier.weight(1f),
                                )
                            }
                        }
                    }
                }

                PdfHudPanel.DISPLAY -> {
                    WeReadBottomSheetContainer(palette = hudPalette) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 18.dp, vertical = 16.dp),
                            verticalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            WeReadCapsuleSlider(
                                value = windowBrightness,
                                onValueChange = onBrightnessChange,
                                palette = hudPalette,
                                valueRange = 0.1f..1.0f,
                                leftIcon = WeReadIconName.SUN_DIM,
                                rightIcon = WeReadIconName.SUN,
                                onLeftClick = { onBrightnessChange(windowBrightness - 0.1f) },
                                onRightClick = { onBrightnessChange(windowBrightness + 0.1f) },
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                PdfDisplayFilter.entries.forEach { mode ->
                                    PdfCapsuleOptionButton(
                                        label = mode.label,
                                        selected = displayFilter == mode,
                                        palette = hudPalette,
                                        onClick = { onSelectDisplayFilter(mode) },
                                        modifier = Modifier.weight(1f),
                                    )
                                }
                            }
                        }
                    }
                }

                PdfHudPanel.NOTES -> {
                    var currentPageOnly by remember { mutableStateOf(false) }
                    val activeNotes = remember(pdfNotes) { pdfNotes.filter { !it.deleted }.sortedBy { it.chapterIndex } }
                    val pageNotes = remember(activeNotes, currentPageIndex) { activeNotes.filter { it.chapterIndex == currentPageIndex } }
                    val shownNotes = if (currentPageOnly) pageNotes else activeNotes
                    WeReadBottomSheetContainer(palette = hudPalette) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 18.dp, vertical = 14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Text(
                                    text = "PDF 批注 (${activeNotes.size})",
                                    color = hudPalette.primaryText,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                                Spacer(modifier = Modifier.weight(1f))
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                                        .background(hudPalette.accent)
                                        .clickable(role = Role.Button, onClick = onAddNoteForCurrentPage)
                                        .padding(horizontal = 12.dp, vertical = 6.dp),
                                ) {
                                    Text(
                                        text = "+ 批注第 ${currentPageIndex + 1} 页",
                                        color = Color.White,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                }
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                PdfCapsuleOptionButton(
                                    label = "全部 (${activeNotes.size})",
                                    selected = !currentPageOnly,
                                    palette = hudPalette,
                                    onClick = { currentPageOnly = false },
                                    modifier = Modifier.weight(1f),
                                )
                                PdfCapsuleOptionButton(
                                    label = "当前页 (${pageNotes.size})",
                                    selected = currentPageOnly,
                                    palette = hudPalette,
                                    onClick = { currentPageOnly = true },
                                    modifier = Modifier.weight(1f),
                                )
                            }
                            if (shownNotes.isEmpty()) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(vertical = 22.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = if (currentPageOnly) "当前页暂无批注，点击右上角添加" else "暂无 PDF 批注，点击右上角记录本页想法",
                                        color = hudPalette.secondaryText,
                                        fontSize = 12.sp,
                                    )
                                }
                            } else {
                                LazyColumn(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .heightIn(max = 260.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    items(shownNotes, key = { it.id }) { note ->
                                        val colorOpt = resolveAnnotationColorOption(note.color)
                                        val noteTags = normalizeHighlightTags(note.tags)
                                        Column(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clip(RoundedCornerShape(10.dp))
                                                .background(hudPalette.controlBg)
                                                .border(0.5.dp, weReadSubtleBorder(hudPalette), RoundedCornerShape(10.dp))
                                                .clickable { onJumpToNotePage(note.chapterIndex) }
                                                .padding(10.dp),
                                            verticalArrangement = Arrangement.spacedBy(4.dp),
                                        ) {
                                            Row(
                                                modifier = Modifier.fillMaxWidth(),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                            ) {
                                                Box(
                                                    modifier = Modifier
                                                        .size(8.dp)
                                                        .clip(CircleShape)
                                                        .background(colorOpt.swatchColor),
                                                )
                                                Text(
                                                    text = "第 ${note.chapterIndex + 1} 页",
                                                    color = hudPalette.accent,
                                                    fontSize = 11.sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                )
                                                if (noteTags.isNotEmpty()) {
                                                    Text(
                                                        text = noteTags.joinToString(" ") { "#$it" },
                                                        color = hudPalette.secondaryText,
                                                        fontSize = 10.sp,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis,
                                                        modifier = Modifier.weight(1f),
                                                    )
                                                } else {
                                                    Spacer(modifier = Modifier.weight(1f))
                                                }
                                                Text(
                                                    text = "编辑",
                                                    color = hudPalette.secondaryText,
                                                    fontSize = 11.sp,
                                                    modifier = Modifier
                                                        .clickable { onEditPdfNote(note) }
                                                        .padding(horizontal = 4.dp),
                                                )
                                                Text(
                                                    text = "删除",
                                                    color = Color(0xFFD9534F),
                                                    fontSize = 11.sp,
                                                    modifier = Modifier
                                                        .clickable { onDeletePdfNote(note) }
                                                        .padding(horizontal = 4.dp),
                                                )
                                            }
                                            if (note.noteText.isNotBlank()) {
                                                Text(
                                                    text = note.noteText,
                                                    color = hudPalette.primaryText,
                                                    fontSize = 13.sp,
                                                    maxLines = 3,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                            } else if (note.quoteText.isNotBlank()) {
                                                Text(
                                                    text = note.quoteText,
                                                    color = hudPalette.primaryText,
                                                    fontSize = 13.sp,
                                                    maxLines = 2,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                PdfHudPanel.NONE -> Unit
            }

            // Persistent WeRead bottom icon bar
            Surface(
                color = hudPalette.surface,
                shadowElevation = 10.dp,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = {},
                    ),
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    HorizontalDivider(thickness = 0.5.dp, color = hudPalette.hairline)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .height(58.dp)
                            .padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceEvenly,
                    ) {
                        PdfHudBottomAction(
                            icon = WeReadIconName.PROGRESS,
                            label = "进度",
                            selected = activePanel == PdfHudPanel.PROGRESS,
                            palette = hudPalette,
                            onClick = { onTogglePanel(PdfHudPanel.PROGRESS) },
                        )
                        PdfHudBottomAction(
                            icon = WeReadIconName.TYPOGRAPHY,
                            label = "版面",
                            selected = activePanel == PdfHudPanel.LAYOUT,
                            palette = hudPalette,
                            onClick = { onTogglePanel(PdfHudPanel.LAYOUT) },
                        )
                        PdfHudBottomAction(
                            icon = if (displayFilter == PdfDisplayFilter.NIGHT) WeReadIconName.SUN else WeReadIconName.THEME,
                            label = "显示",
                            selected = activePanel == PdfHudPanel.DISPLAY,
                            palette = hudPalette,
                            onClick = { onTogglePanel(PdfHudPanel.DISPLAY) },
                        )
                        PdfHudBottomAction(
                            icon = WeReadIconName.HIGHLIGHT_NOTE,
                            label = "批注",
                            selected = activePanel == PdfHudPanel.NOTES,
                            palette = hudPalette,
                            onClick = { onTogglePanel(PdfHudPanel.NOTES) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun PdfCapsuleOptionButton(
    label: String,
    selected: Boolean,
    palette: WeReadPalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: WeReadIconName? = null,
) {
    Box(
        modifier = modifier
            .height(36.dp)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(if (selected) weReadAccentSoftBg(palette) else palette.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = if (selected) palette.accent else weReadSubtleBorder(palette),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (icon != null) {
            WeReadLineIcon(
                name = icon,
                tint = if (selected) palette.accent else palette.primaryText,
                size = 16.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        } else {
            Text(
                text = label,
                color = if (selected) palette.accent else palette.primaryText,
                fontSize = 13.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                maxLines = 1,
            )
        }
    }
}

@Composable
internal fun PdfHudBottomAction(
    icon: WeReadIconName,
    label: String,
    selected: Boolean,
    palette: WeReadPalette,
    onClick: () -> Unit,
) {
    val tint = if (selected) palette.accent else palette.primaryText
    Column(
        modifier = Modifier
            .clip(RoundedCornerShape(10.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        WeReadLineIcon(
            name = icon,
            tint = tint,
            size = 21.dp,
            strokeWidth = 1.65.dp,
        )
        Text(
            text = label,
            color = if (selected) palette.accent else palette.secondaryText,
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
        )
    }
}

internal fun canUseAndroidxPdfViewer(): Boolean {
    return Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
        SdkExtensions.getExtensionVersion(Build.VERSION_CODES.S) >= 13
}

@Composable
internal fun PdfRendererPageView(
    file: File,
    pageIndex: Int,
    layoutMode: PdfPageLayoutMode,
    zoomScale: Float,
    onZoomChange: (Float) -> Unit = {},
    onTapZone: (Int) -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val pageCache = remember(file.absolutePath) {
        // Avoid calling Bitmap.recycle() in entryRemoved because evictions happen on Dispatchers.IO
        // or during onDispose while RenderThread may still hold a frame reference; API 26+ frees
        // native bitmap memory automatically via NativeAllocationRegistry once unreachable.
        LruCache<Int, Bitmap>(6)
    }
    var renderedBitmaps by remember(file.absolutePath, pageIndex, layoutMode) {
        mutableStateOf<List<Bitmap>>(emptyList())
    }
    DisposableEffect(file.absolutePath) {
        onDispose {
            renderedBitmaps = emptyList()
            pageCache.evictAll()
        }
    }
    var panOffset by remember(pageIndex) { mutableStateOf(Offset.Zero) }
    val transformState = rememberTransformableState { zoomChange, panChange, _ ->
        val nextScale = (zoomScale * zoomChange).coerceIn(0.75f, 3.0f)
        onZoomChange(nextScale)
        if (nextScale > 1.02f) {
            panOffset += panChange
        } else {
            panOffset = Offset.Zero
        }
    }
    LaunchedEffect(zoomScale) {
        if (zoomScale <= 1.02f) {
            panOffset = Offset.Zero
        }
    }
    LaunchedEffect(file.absolutePath, pageIndex, layoutMode) {
        val bitmaps = withContext(Dispatchers.IO) {
            runCatching {
                val targetIndices = if (layoutMode == PdfPageLayoutMode.DOUBLE) {
                    listOf(pageIndex.coerceAtLeast(0), pageIndex.coerceAtLeast(0) + 1)
                } else {
                    listOf(pageIndex.coerceAtLeast(0))
                }
                val allCached = targetIndices.mapNotNull { idx -> pageCache.get(idx)?.takeIf { !it.isRecycled } }
                if (allCached.size == targetIndices.size) {
                    return@runCatching allCached
                }
                ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                    PdfRenderer(pfd).use { renderer ->
                        val count = renderer.pageCount
                        if (count <= 0) return@use emptyList()
                        val indices = if (layoutMode == PdfPageLayoutMode.DOUBLE && pageIndex + 1 < count) {
                            listOf(pageIndex.coerceIn(0, count - 1), (pageIndex + 1).coerceIn(0, count - 1))
                        } else {
                            listOf(pageIndex.coerceIn(0, count - 1))
                        }
                        indices.map { idx ->
                            val cached = pageCache.get(idx)?.takeIf { !it.isRecycled }
                            if (cached != null) {
                                cached
                            } else {
                                renderer.openPage(idx).use { page ->
                                    val targetW = (page.width * 2).coerceIn(600, 1800)
                                    val targetH = ((targetW.toFloat() / page.width.coerceAtLeast(1)) * page.height)
                                        .roundToInt()
                                        .coerceIn(600, 2600)
                                    val bmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                                    Canvas(bmp).drawColor(AndroidColor.WHITE)
                                    page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    pageCache.put(idx, bmp)
                                    bmp
                                }
                            }
                        }
                    }
                }
            }.getOrDefault(emptyList())
        }
        renderedBitmaps = bitmaps
    }

    Box(
        modifier = modifier
            .transformable(state = transformState)
            .pointerInput(pageIndex, zoomScale) {
                detectTapGestures { offset ->
                    val w = size.width.toFloat().coerceAtLeast(1f)
                    when {
                        offset.x < w * 0.30f -> onTapZone(-1)
                        offset.x > w * 0.70f -> onTapZone(1)
                        else -> onTapZone(0)
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        if (renderedBitmaps.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer(
                        scaleX = zoomScale.coerceIn(0.75f, 3.0f),
                        scaleY = zoomScale.coerceIn(0.75f, 3.0f),
                        translationX = panOffset.x,
                        translationY = panOffset.y,
                    )
                    .padding(horizontal = 12.dp, vertical = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                renderedBitmaps.forEach { bmp ->
                    if (!bmp.isRecycled) {
                        Image(
                            bitmap = bmp.asImageBitmap(),
                            contentDescription = null,
                            contentScale = ContentScale.Fit,
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxSize(),
                        )
                    }
                }
            }
        }
    }
}
