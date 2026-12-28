package com.omnireader.feature.ui.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.TocDisplayEntry
import com.omnireader.feature.ui.theme.OmniGlassStyle
import com.omnireader.feature.ui.theme.OmniMorphingPillTabs
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.SegmentedPillOption
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.WeReadPillSearchBar
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.weReadPalette
import com.omnireader.feature.ui.theme.weReadSubtleBorder

@Composable
internal fun TocAndHighlightsSheet(
    palette: WeReadPalette,
    tocTabIndex: Int,
    onSelectTab: (Int) -> Unit,
    tocItems: List<ReaderHudTocItem>,
    onSelectTocIndex: (Int) -> Unit,
    bookmarks: List<BookBookmarkRecord>,
    onSelectBookmark: (BookBookmarkRecord) -> Unit,
    onDeleteBookmark: (BookBookmarkRecord) -> Unit,
    highlightNotes: List<HighlightNoteRecord>,
    onSelectHighlightNote: (HighlightNoteRecord) -> Unit,
    onEditHighlightNote: (HighlightNoteRecord) -> Unit,
    onDeleteHighlightNote: (HighlightNoteRecord) -> Unit,
    onExportAnnotationsMarkdown: (() -> Unit)?,
    legacyHighlights: List<HighlightRecord>,
    onSelectLegacyHighlight: (HighlightRecord) -> Unit,
    onCreateHighlight: (() -> Unit)?,
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
) {
    val sheetPalette = remember(palette, glassStyle) { glassInkPalette(palette, glassStyle) }
    val surfacePalette = remember(palette.isDark, glassStyle) {
        glassCardSurfacePalette(palette.isDark, glassStyle)
    }
    val sheetHeight = if (isSidePane) 460.dp else 396.dp
    val listState = rememberLazyListState()
    var tocFilterQuery by remember { mutableStateOf("") }
    var tocDescending by remember { mutableStateOf(false) }
    val tocDisplayEntries = remember(tocItems, tocFilterQuery, tocDescending) {
        val raw = tocItems.mapIndexed { index, item ->
            TocDisplayEntry(
                id = item.id,
                title = item.title,
                isCurrent = item.isCurrent,
                originalIndex = index,
                isCached = item.isCached,
                isVolume = item.isVolume,
            )
        }
        ReaderUxHelpers.filterAndSortTocEntries(raw, tocFilterQuery, tocDescending)
    }
    val currentDisplayIdx = remember(tocDisplayEntries) {
        ReaderUxHelpers.findCurrentTocDisplayIndex(tocDisplayEntries)
    }
    LaunchedEffect(tocTabIndex, currentDisplayIdx, tocDisplayEntries.size, tocDescending) {
        if (tocTabIndex == 0 && tocDisplayEntries.isNotEmpty() && currentDisplayIdx >= 0) {
            listState.scrollToItem((currentDisplayIdx - 2).coerceAtLeast(0))
        }
    }
    val totalNoteCount = if (highlightNotes.isNotEmpty()) highlightNotes.size else legacyHighlights.size

    ReaderSheetGlassContainer(
        palette = sheetPalette,
        isSidePane = isSidePane,
        glassStyle = glassStyle,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .height(sheetHeight)
                .padding(top = if (isSidePane) OmniSpacingTokens.SPACE_150 else OmniSpacingTokens.SPACE_050),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        horizontal = OmniSpacingTokens.INSET_DEFAULT,
                        vertical = OmniSpacingTokens.SPACE_050 + 2.dp,
                    ),
                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                OmniMorphingPillTabs(
                    options = listOf(
                        SegmentedPillOption("0", "目录 (${tocItems.size})"),
                        SegmentedPillOption("1", "书签 (${bookmarks.size})"),
                        SegmentedPillOption("2", "笔记 ($totalNoteCount)"),
                    ),
                    selectedKey = tocTabIndex.toString(),
                    surfacePalette = surfacePalette,
                    onSelect = { key -> onSelectTab(key.toIntOrNull() ?: 0) },
                    modifier = Modifier.weight(1f),
                )
                if (tocTabIndex == 2 && onExportAnnotationsMarkdown != null && totalNoteCount > 0) {
                    WeReadTonalPillButton(
                        text = "导出",
                        palette = sheetPalette,
                        leadingIcon = WeReadIconName.EXPORT_MD,
                        active = true,
                        onClick = onExportAnnotationsMarkdown,
                    )
                } else if (tocTabIndex == 2 && onCreateHighlight != null) {
                    WeReadTonalPillButton(
                        text = "添加划线",
                        palette = sheetPalette,
                        leadingIcon = WeReadIconName.PLUS,
                        active = true,
                        onClick = onCreateHighlight,
                    )
                }
            }
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = weReadSubtleBorder(sheetPalette))

            when (tocTabIndex) {
                0 -> {
                    Column(modifier = Modifier.fillMaxSize()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(
                                    horizontal = OmniSpacingTokens.INSET_DEFAULT,
                                    vertical = OmniSpacingTokens.STACK_TIGHT,
                                ),
                            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            WeReadPillSearchBar(
                                query = tocFilterQuery,
                                onQueryChange = { tocFilterQuery = it },
                                placeholder = "筛选章节标题…",
                                palette = sheetPalette,
                                modifier = Modifier.weight(1f),
                            )
                            WeReadTonalPillButton(
                                text = if (tocDescending) "倒序" else "正序",
                                palette = sheetPalette,
                                leadingIcon = WeReadIconName.SORT,
                                active = tocDescending,
                                onClick = { tocDescending = !tocDescending },
                            )
                        }
                        if (tocDisplayEntries.isEmpty()) {
                            Box(
                                modifier = Modifier.fillMaxSize(),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = if (tocFilterQuery.isNotBlank()) "未找到匹配章节" else "暂无目录",
                                    color = sheetPalette.secondaryText,
                                    fontSize = 13.sp,
                                )
                            }
                        } else {
                            LazyColumn(
                                state = listState,
                                modifier = Modifier.fillMaxSize(),
                            ) {
                                items(
                                    count = tocDisplayEntries.size,
                                    key = { idx -> "${tocDisplayEntries[idx].originalIndex}_${tocDisplayEntries[idx].id}" },
                                    contentType = { idx -> if (tocDisplayEntries[idx].isVolume) "toc_volume" else "toc_chapter" },
                                ) { idx ->
                                    val entry = tocDisplayEntries[idx]
                                    if (entry.isVolume) {
                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .background(sheetPalette.controlBg)
                                                .padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS, vertical = 9.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Text(
                                                text = entry.title,
                                                color = sheetPalette.secondaryText,
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.Medium,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                    } else {
                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clickable { onSelectTocIndex(entry.originalIndex) }
                                                .padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS, vertical = 13.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Text(
                                                text = entry.title,
                                                color = if (entry.isCurrent) sheetPalette.accent else sheetPalette.primaryText,
                                                fontSize = 14.sp,
                                                fontWeight = if (entry.isCurrent) FontWeight.SemiBold else FontWeight.Normal,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f),
                                            )
                                            if (entry.isCached && !entry.isCurrent) {
                                                Text(
                                                    text = "已缓存",
                                                    color = sheetPalette.secondaryText,
                                                    fontSize = 11.sp,
                                                )
                                            }
                                            if (entry.isCurrent) {
                                                Text(
                                                    text = "当前",
                                                    color = sheetPalette.accent,
                                                    fontSize = 11.sp,
                                                )
                                            }
                                        }
                                    }
                                    HorizontalDivider(
                                        thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                        color = sheetPalette.hairline,
                                        modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS),
                                    )
                                }
                            }
                        }
                    }
                }

                1 -> {
                    if (bookmarks.isEmpty()) {
                        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            Text("暂无书签，点击右上角书签图标即可添加", color = sheetPalette.secondaryText, fontSize = 13.sp)
                        }
                    } else {
                        LazyColumn(modifier = Modifier.fillMaxSize()) {
                            items(bookmarks, key = { it.id }, contentType = { "bookmark" }) { bm ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable { onSelectBookmark(bm) }
                                        .padding(
                                            start = OmniSpacingTokens.INSET_SPACIOUS,
                                            end = OmniSpacingTokens.INSET_COMPACT,
                                            top = OmniSpacingTokens.INSET_COMPACT,
                                            bottom = OmniSpacingTokens.INSET_COMPACT,
                                        ),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                                ) {
                                    Column(
                                        modifier = Modifier.weight(1f),
                                        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
                                    ) {
                                        Text(
                                            text = bm.chapterTitle.ifBlank { "第 ${bm.chapterIndex + 1} 章" },
                                            color = sheetPalette.primaryText,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.Medium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        if (bm.excerpt.isNotBlank()) {
                                            Text(
                                                text = bm.excerpt,
                                                color = sheetPalette.secondaryText,
                                                fontSize = 12.sp,
                                                maxLines = 2,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                        val timeLabel = formatAnnotationTime(bm.updatedAt)
                                        if (timeLabel.isNotEmpty()) {
                                            Text(text = timeLabel, color = sheetPalette.secondaryText, fontSize = 11.sp)
                                        }
                                    }
                                    IconButton(onClick = { onDeleteBookmark(bm) }) {
                                        WeReadLineIcon(
                                            name = WeReadIconName.CLOSE,
                                            tint = sheetPalette.secondaryText,
                                            size = 16.dp,
                                            strokeWidth = 1.6.dp,
                                            contentDescription = "删除书签",
                                        )
                                    }
                                }
                                HorizontalDivider(
                                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = sheetPalette.hairline,
                                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS),
                                )
                            }
                        }
                    }
                }

                else -> {
                    if (highlightNotes.isEmpty() && legacyHighlights.isEmpty()) {
                        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            Text("暂无划线或想法，长按正文段落即可划线记想法", color = sheetPalette.secondaryText, fontSize = 13.sp)
                        }
                    } else if (highlightNotes.isNotEmpty()) {
                        LazyColumn(modifier = Modifier.fillMaxSize()) {
                            items(highlightNotes, key = { it.id }, contentType = { "highlight_note" }) { hl ->
                                val colorOpt = resolveAnnotationColorOption(hl.color)
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable { onSelectHighlightNote(hl) }
                                        .padding(
                                            start = OmniSpacingTokens.INSET_DEFAULT,
                                            end = OmniSpacingTokens.INSET_COMPACT,
                                            top = OmniSpacingTokens.INSET_COMPACT,
                                            bottom = OmniSpacingTokens.INSET_COMPACT,
                                        ),
                                    verticalAlignment = Alignment.Top,
                                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .width(3.dp)
                                            .height(44.dp)
                                            .background(colorOpt.swatchColor, CircleShape),
                                    )
                                    Column(
                                        modifier = Modifier.weight(1f),
                                        verticalArrangement = Arrangement.spacedBy(5.dp),
                                    ) {
                                        Text(
                                            text = hl.quoteText.ifBlank { "划线片段" },
                                            color = sheetPalette.primaryText,
                                            fontSize = 14.sp,
                                            maxLines = 3,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        if (hl.noteText.isNotBlank()) {
                                            Text(
                                                text = "想法：${hl.noteText}",
                                                color = sheetPalette.accent,
                                                fontSize = 13.sp,
                                                maxLines = 3,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                                        ) {
                                            Text(
                                                text = listOfNotNull(
                                                    hl.chapterTitle.ifBlank { null },
                                                    formatAnnotationTime(hl.updatedAt).ifBlank { null },
                                                ).joinToString(" · "),
                                                color = sheetPalette.secondaryText,
                                                fontSize = 11.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f),
                                            )
                                            Text(
                                                text = if (hl.noteText.isBlank()) "写想法" else "编辑",
                                                color = sheetPalette.accent,
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.Medium,
                                                modifier = Modifier
                                                    .clickable { onEditHighlightNote(hl) }
                                                    .padding(horizontal = 4.dp, vertical = 2.dp),
                                            )
                                            Text(
                                                text = "删除",
                                                color = sheetPalette.secondaryText,
                                                fontSize = 12.sp,
                                                modifier = Modifier
                                                    .clickable { onDeleteHighlightNote(hl) }
                                                    .padding(horizontal = 4.dp, vertical = 2.dp),
                                            )
                                        }
                                    }
                                }
                                HorizontalDivider(
                                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = sheetPalette.hairline,
                                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                                )
                            }
                        }
                    } else {
                        LazyColumn(modifier = Modifier.fillMaxSize()) {
                            items(legacyHighlights, key = { it.id }, contentType = { "legacy_highlight" }) { hl ->
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable { onSelectLegacyHighlight(hl) }
                                        .padding(
                                            horizontal = OmniSpacingTokens.INSET_SPACIOUS,
                                            vertical = OmniSpacingTokens.INSET_COMPACT,
                                        ),
                                    verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
                                ) {
                                    Text(
                                        text = hl.quote.ifBlank { "划线片段" },
                                        color = sheetPalette.primaryText,
                                        fontSize = 14.sp,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = hl.locator.chapterTitle?.ifBlank { null } ?: "点击跳转",
                                        color = sheetPalette.secondaryText,
                                        fontSize = 11.sp,
                                    )
                                }
                                HorizontalDivider(
                                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = sheetPalette.hairline,
                                    modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS),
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
fun WeReadSelectionActionBar(
    isDark: Boolean,
    selectedColorWire: String = AnnotationColor.YELLOW.wireValue,
    onPickColor: (String) -> Unit,
    onWriteNote: () -> Unit,
    onLookup: (() -> Unit)? = null,
    onOpenFootnote: (() -> Unit)? = null,
    onCopyQuote: (() -> Unit)? = null,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    selectedCharCount: Int = 0,
    onExpandStart: (() -> Unit)? = null,
    onShrinkStart: (() -> Unit)? = null,
    onShrinkEnd: (() -> Unit)? = null,
    onExpandEnd: (() -> Unit)? = null,
    onSelectSentence: (() -> Unit)? = null,
    onSelectParagraph: (() -> Unit)? = null,
) {
    val palette = weReadPalette(isDark)
    val showRangeControls = onExpandStart != null || onExpandEnd != null || onSelectSentence != null || onSelectParagraph != null
    Surface(
        color = palette.surface,
        shape = RoundedCornerShape(if (showRangeControls) 20.dp else 24.dp),
        shadowElevation = 8.dp,
        modifier = modifier
            .border(0.5.dp, palette.hairline, RoundedCornerShape(if (showRangeControls) 20.dp else 24.dp)),
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                ALL_ANNOTATION_COLOR_OPTIONS.forEach { opt ->
                    val active = opt.wireValue == selectedColorWire
                    Box(
                        modifier = Modifier
                            .size(22.dp)
                            .clip(CircleShape)
                            .background(opt.swatchColor)
                            .border(
                                width = if (active) 2.dp else 0.5.dp,
                                color = if (active) palette.primaryText else palette.hairline,
                                shape = CircleShape,
                            )
                            .clickable { onPickColor(opt.wireValue) }
                            .semantics { contentDescription = "划线${opt.label}" },
                    )
                }
                Box(modifier = Modifier.width(1.dp).height(16.dp).background(palette.hairline))
                Text(
                    text = "写想法",
                    color = palette.accent,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier.clickable(onClick = onWriteNote),
                )
                if (onOpenFootnote != null) {
                    Text(
                        text = "脚注",
                        color = palette.accent,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier.clickable(onClick = onOpenFootnote),
                    )
                }
                if (onLookup != null) {
                    Text(
                        text = "查词",
                        color = palette.primaryText,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier.clickable(onClick = onLookup),
                    )
                }
                if (onCopyQuote != null) {
                    Text(
                        text = "复制",
                        color = palette.primaryText,
                        fontSize = 13.sp,
                        modifier = Modifier.clickable(onClick = onCopyQuote),
                    )
                }
                WeReadLineIcon(
                    name = WeReadIconName.CLOSE,
                    tint = palette.secondaryText,
                    size = 15.dp,
                    strokeWidth = 1.6.dp,
                    contentDescription = "关闭操作栏",
                    modifier = Modifier.clickable(onClick = onDismiss),
                )
            }
            if (showRangeControls) {
                HorizontalDivider(color = palette.hairline, thickness = 0.5.dp)
                Row(
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (onExpandStart != null) {
                        Text(
                            text = "←起",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.controlBg)
                                .clickable(onClick = onExpandStart)
                                .padding(horizontal = 6.dp, vertical = 3.dp),
                        )
                    }
                    if (onShrinkStart != null) {
                        Text(
                            text = "起→",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.controlBg)
                                .clickable(onClick = onShrinkStart)
                                .padding(horizontal = 6.dp, vertical = 3.dp),
                        )
                    }
                    if (selectedCharCount > 0) {
                        Text(
                            text = "${selectedCharCount}字",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                        )
                    }
                    if (onShrinkEnd != null) {
                        Text(
                            text = "←终",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.controlBg)
                                .clickable(onClick = onShrinkEnd)
                                .padding(horizontal = 6.dp, vertical = 3.dp),
                        )
                    }
                    if (onExpandEnd != null) {
                        Text(
                            text = "终→",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.controlBg)
                                .clickable(onClick = onExpandEnd)
                                .padding(horizontal = 6.dp, vertical = 3.dp),
                        )
                    }
                    if (onSelectSentence != null) {
                        Text(
                            text = "整句",
                            color = palette.accent,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.controlBg)
                                .clickable(onClick = onSelectSentence)
                                .padding(horizontal = 7.dp, vertical = 3.dp),
                        )
                    }
                    if (onSelectParagraph != null) {
                        Text(
                            text = "整段",
                            color = palette.accent,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.controlBg)
                                .clickable(onClick = onSelectParagraph)
                                .padding(horizontal = 7.dp, vertical = 3.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun ReaderJumpBackPill(
    label: String,
    isDark: Boolean,
    onJumpBack: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val palette = weReadPalette(isDark)
    Surface(
        color = palette.surface.copy(alpha = 0.94f),
        shape = RoundedCornerShape(999.dp),
        shadowElevation = 6.dp,
        modifier = modifier
            .widthIn(max = 210.dp)
            .border(0.5.dp, palette.hairline, RoundedCornerShape(999.dp)),
    ) {
        Row(
            modifier = Modifier.padding(start = 12.dp, end = 8.dp, top = 7.dp, bottom = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = label,
                color = palette.primaryText,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .weight(1f, fill = false)
                    .clickable(onClick = onJumpBack),
            )
            Box(modifier = Modifier.width(1.dp).height(12.dp).background(palette.hairline))
            WeReadLineIcon(
                name = WeReadIconName.CLOSE,
                tint = palette.secondaryText,
                size = 13.dp,
                strokeWidth = 1.5.dp,
                contentDescription = "关闭返回胶囊",
                modifier = Modifier
                    .clickable(onClick = onDismiss)
                    .padding(2.dp),
            )
        }
    }
}

@Composable
fun ReaderBottomPillsBar(
    jumpBackLabel: String?,
    autoTurnLabel: String?,
    isDark: Boolean,
    onJumpBack: () -> Unit,
    onDismissJumpBack: () -> Unit,
    onToggleAutoTurn: () -> Unit,
    onDismissAutoTurn: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (jumpBackLabel == null && autoTurnLabel == null) return
    Row(
        modifier = modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = when {
            jumpBackLabel != null && autoTurnLabel != null -> Arrangement.SpaceBetween
            jumpBackLabel != null -> Arrangement.Start
            else -> Arrangement.End
        },
    ) {
        if (jumpBackLabel != null) {
            ReaderJumpBackPill(
                label = jumpBackLabel,
                isDark = isDark,
                onJumpBack = onJumpBack,
                onDismiss = onDismissJumpBack,
                modifier = Modifier.weight(1f, fill = false),
            )
        }
        if (jumpBackLabel != null && autoTurnLabel != null) {
            Spacer(modifier = Modifier.width(8.dp))
        }
        if (autoTurnLabel != null) {
            ReaderJumpBackPill(
                label = autoTurnLabel,
                isDark = isDark,
                onJumpBack = onToggleAutoTurn,
                onDismiss = onDismissAutoTurn,
                modifier = Modifier.weight(1f, fill = false),
            )
        }
    }
}

@Composable
fun WeReadAnnotationNoteDialog(
    isDark: Boolean,
    quoteText: String,
    initialNoteText: String,
    initialColorWire: String,
    onDismiss: () -> Unit,
    onConfirm: (noteText: String, colorWire: String) -> Unit,
) {
    val palette = weReadPalette(isDark)
    var draftNote by remember(quoteText, initialNoteText) { mutableStateOf(initialNoteText) }
    var draftColor by remember(quoteText, initialColorWire) {
        mutableStateOf(AnnotationColor.fromWireValue(initialColorWire).wireValue)
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x66000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            color = palette.surface,
            shape = RoundedCornerShape(18.dp),
            shadowElevation = 10.dp,
            modifier = Modifier
                .fillMaxWidth(0.88f)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier.padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = "写想法",
                    color = palette.primaryText,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold,
                )
                Text(
                    text = quoteText,
                    color = palette.secondaryText,
                    fontSize = 13.sp,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(palette.controlBg, RoundedCornerShape(10.dp))
                        .padding(10.dp),
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text("划线色", color = palette.secondaryText, fontSize = 12.sp)
                    ALL_ANNOTATION_COLOR_OPTIONS.forEach { opt ->
                        val active = opt.wireValue == draftColor
                        Box(
                            modifier = Modifier
                                .size(24.dp)
                                .clip(CircleShape)
                                .background(opt.swatchColor)
                                .border(
                                    width = if (active) 2.dp else 0.5.dp,
                                    color = if (active) palette.primaryText else palette.hairline,
                                    shape = CircleShape,
                                )
                                .clickable { draftColor = opt.wireValue },
                        )
                    }
                }
                OutlinedTextField(
                    value = draftNote,
                    onValueChange = { draftNote = it },
                    placeholder = { Text("记录此刻的想法…", color = palette.secondaryText, fontSize = 13.sp) },
                    minLines = 3,
                    maxLines = 6,
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedButton(onClick = onDismiss) {
                        Text("取消")
                    }
                    Spacer(modifier = Modifier.width(10.dp))
                    Button(
                        onClick = { onConfirm(draftNote.trim(), draftColor) },
                        colors = ButtonDefaults.buttonColors(containerColor = palette.accent, contentColor = Color.White),
                    ) {
                        Text("保存")
                    }
                }
            }
        }
    }
}

@Composable
fun WeReadMarkdownPreviewDialog(
    isDark: Boolean,
    markdownText: String,
    onCopyAgain: () -> Unit,
    onDismiss: () -> Unit,
) {
    val palette = weReadPalette(isDark)
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x66000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            color = palette.surface,
            shape = RoundedCornerShape(18.dp),
            shadowElevation = 10.dp,
            modifier = Modifier
                .fillMaxWidth(0.9f)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier.padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "导出笔记 Markdown",
                        color = palette.primaryText,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Text(
                        text = "已复制到剪贴板",
                        color = palette.accent,
                        fontSize = 12.sp,
                    )
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(220.dp)
                        .background(palette.controlBg, RoundedCornerShape(10.dp))
                        .padding(12.dp)
                        .verticalScroll(rememberScrollState()),
                ) {
                    Text(
                        text = markdownText,
                        color = palette.primaryText,
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedButton(onClick = onCopyAgain) {
                        Text("复制全文")
                    }
                    Spacer(modifier = Modifier.width(10.dp))
                    Button(
                        onClick = onDismiss,
                        colors = ButtonDefaults.buttonColors(containerColor = palette.accent, contentColor = Color.White),
                    ) {
                        Text("关闭")
                    }
                }
            }
        }
    }
}

@Composable
fun AllBooksNotesExportModal(
    markdown: String,
    onCopyAll: () -> Unit,
    onExportFile: () -> Unit,
    onDismiss: () -> Unit,
) {
    val palette = LocalWeReadPalette.current
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x66000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            color = palette.surface,
            shape = RoundedCornerShape(18.dp),
            modifier = Modifier
                .fillMaxWidth(0.9f)
                .widthIn(max = 540.dp)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier.padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = "全部笔记归档（Markdown）",
                    color = palette.primaryText,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 120.dp, max = 300.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.controlBg)
                        .padding(12.dp)
                        .verticalScroll(rememberScrollState()),
                ) {
                    Text(
                        text = markdown,
                        color = palette.primaryText,
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(38.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(palette.controlBg)
                            .clickable(onClick = onCopyAll),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("复制全部", color = palette.primaryText, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                    }
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(38.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(palette.accent)
                            .clickable(onClick = onExportFile),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("导出 .md 文件", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                    }
                }
            }
        }
    }
}
