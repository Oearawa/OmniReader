package com.omnireader.feature.ui.reader

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import com.omnireader.feature.ui.theme.LocalWeReadPalette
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
import com.omnireader.core.model.HighlightStyle
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.normalizeHighlightTags
import com.omnireader.core.model.TocDisplayEntry
import com.omnireader.feature.ui.theme.OmniGlassStyle
import com.omnireader.feature.ui.theme.OmniGlassSurface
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
import com.omnireader.feature.ui.theme.omniGlassCardFill
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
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
    val quietControlBg = if (sheetPalette.isDark) Color(0x1AFFFFFF) else Color(0x0A000000)
    val subtleDivider = if (sheetPalette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
    val sheetHeight = if (isSidePane) 460.dp else 396.dp
    val listState = rememberLazyListState()
    var tocFilterQuery by remember { mutableStateOf("") }
    var tocDescending by remember { mutableStateOf(false) }
    var notesKindFilter by remember { mutableStateOf("all") }
    var notesColorFilter by remember { mutableStateOf("all") }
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
                    glassMode = true,
                    modifier = Modifier.weight(1f),
                )
                if (tocTabIndex == 2 && onExportAnnotationsMarkdown != null && totalNoteCount > 0) {
                    WeReadTonalPillButton(
                        text = "导出",
                        palette = sheetPalette,
                        leadingIcon = WeReadIconName.EXPORT_MD,
                        active = true,
                        glassMode = true,
                        onClick = onExportAnnotationsMarkdown,
                    )
                } else if (tocTabIndex == 2 && onCreateHighlight != null) {
                    WeReadTonalPillButton(
                        text = "添加划线",
                        palette = sheetPalette,
                        leadingIcon = WeReadIconName.PLUS,
                        active = true,
                        glassMode = true,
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
                                glassMode = true,
                                modifier = Modifier.weight(1f),
                            )
                            WeReadTonalPillButton(
                                text = if (tocDescending) "倒序" else "正序",
                                palette = sheetPalette,
                                leadingIcon = WeReadIconName.SORT,
                                active = tocDescending,
                                glassMode = true,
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
                                                .background(quietControlBg)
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
                            Text("暂无划线或想法，长按正文即可划线记想法", color = sheetPalette.secondaryText, fontSize = 13.sp)
                        }
                    } else if (highlightNotes.isNotEmpty()) {
                        val filteredNotes = remember(highlightNotes, notesKindFilter, notesColorFilter) {
                            highlightNotes.filter { hl ->
                                val kindOk = when (notesKindFilter) {
                                    "thoughts" -> hl.noteText.isNotBlank()
                                    "highlights" -> hl.noteText.isBlank()
                                    else -> true
                                }
                                val colorOk = notesColorFilter == "all" ||
                                    AnnotationColor.fromWireValue(hl.color).wireValue == notesColorFilter
                                kindOk && colorOk
                            }
                        }
                        Column(modifier = Modifier.fillMaxSize()) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = OmniSpacingTokens.INSET_DEFAULT, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                listOf("all" to "全部", "thoughts" to "想法", "highlights" to "仅划线").forEach { (k, lbl) ->
                                    val sel = notesKindFilter == k
                                    Text(
                                        text = lbl,
                                        color = if (sel) sheetPalette.accent else sheetPalette.secondaryText,
                                        fontSize = 11.sp,
                                        fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Normal,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(999.dp))
                                            .background(if (sel) weReadAccentSoftBg(sheetPalette) else quietControlBg)
                                            .border(
                                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                                color = if (sel) sheetPalette.accent else subtleDivider,
                                                shape = RoundedCornerShape(999.dp),
                                            )
                                            .clickable { notesKindFilter = k }
                                            .padding(horizontal = 9.dp, vertical = 4.dp),
                                    )
                                }
                                Spacer(modifier = Modifier.weight(1f))
                                ALL_ANNOTATION_COLOR_OPTIONS.forEach { opt ->
                                    val sel = notesColorFilter == opt.wireValue
                                    Box(
                                        modifier = Modifier
                                            .size(18.dp)
                                            .clip(CircleShape)
                                            .background(opt.swatchColor)
                                            .border(
                                                width = if (sel) 2.dp else 0.5.dp,
                                                color = if (sel) sheetPalette.primaryText else sheetPalette.hairline,
                                                shape = CircleShape,
                                            )
                                            .clickable { notesColorFilter = if (sel) "all" else opt.wireValue },
                                    )
                                }
                            }
                            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = sheetPalette.hairline)
                            if (filteredNotes.isEmpty()) {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Text("当前筛选下暂无笔记", color = sheetPalette.secondaryText, fontSize = 13.sp)
                                }
                            } else {
                                LazyColumn(modifier = Modifier.fillMaxSize()) {
                                    items(
                                        count = filteredNotes.size,
                                        key = { idx -> filteredNotes[idx].id },
                                        contentType = { "highlight_note" },
                                    ) { idx ->
                                        val hl = filteredNotes[idx]
                                        val prev = if (idx > 0) filteredNotes[idx - 1] else null
                                        val showChapterHeader = prev == null || prev.chapterIndex != hl.chapterIndex
                                        val colorOpt = resolveAnnotationColorOption(hl.color)
                                        val styleLabel = HighlightStyle.fromWireValue(hl.style).label
                                        if (showChapterHeader) {
                                            Row(
                                                modifier = Modifier
                                                    .fillMaxWidth()
                                                    .background(quietControlBg)
                                                    .padding(horizontal = OmniSpacingTokens.INSET_DEFAULT, vertical = 5.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                            ) {
                                                Text(
                                                    text = hl.chapterTitle.ifBlank { "第 ${hl.chapterIndex + 1} 章" },
                                                    color = sheetPalette.secondaryText,
                                                    fontSize = 11.sp,
                                                    fontWeight = FontWeight.Medium,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                            }
                                        }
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
                                                if (hl.tags.isNotEmpty()) {
                                                    Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                                                        hl.tags.take(4).forEach { tag ->
                                                            Text(
                                                                text = "#$tag",
                                                                color = sheetPalette.accent,
                                                                fontSize = 10.sp,
                                                                modifier = Modifier
                                                                    .clip(RoundedCornerShape(6.dp))
                                                                    .background(sheetPalette.accent.copy(alpha = 0.12f))
                                                                    .padding(horizontal = 6.dp, vertical = 2.dp),
                                                            )
                                                        }
                                                    }
                                                }
                                                Row(
                                                    modifier = Modifier.fillMaxWidth(),
                                                    verticalAlignment = Alignment.CenterVertically,
                                                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                                                ) {
                                                    Text(
                                                        text = listOfNotNull(
                                                            styleLabel,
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
private fun SelectionActionIconItem(
    icon: WeReadIconName,
    label: String,
    tint: Color,
    onClick: () -> Unit,
) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier
            .clip(RoundedCornerShape(10.dp))
            .clickable(onClick = onClick)
            .widthIn(min = 50.dp)
            .padding(horizontal = 6.dp, vertical = 7.dp),
    ) {
        WeReadLineIcon(
            name = icon,
            tint = tint,
            size = 19.dp,
            strokeWidth = 1.65.dp,
            contentDescription = label,
        )
        Text(
            text = label,
            color = tint,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            softWrap = false,
        )
    }
}

@Composable
private fun SelectionStyleGlyphButton(
    style: HighlightStyle,
    isActive: Boolean,
    isDark: Boolean,
    surfaceColor: Color,
    borderColor: Color,
    inkPrimary: Color,
    accentColor: Color,
    onClick: () -> Unit,
) {
    val activeBg = if (style == HighlightStyle.MARKER && isActive) {
        Color(0xFFE7B85D)
    } else if (isActive) {
        if (isDark) Color(0xFF3A3C42) else Color(0xFFEAECEF)
    } else {
        surfaceColor
    }
    val activeBorder = if (isActive) {
        if (style == HighlightStyle.MARKER) Color(0xFFE7B85D) else accentColor.copy(alpha = 0.6f)
    } else {
        borderColor
    }
    val glyphColor = if (style == HighlightStyle.MARKER && isActive) {
        Color(0xFF1A1918)
    } else {
        inkPrimary
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(38.dp)
            .shadow(elevation = 8.dp, shape = CircleShape, clip = false)
            .clip(CircleShape)
            .background(activeBg)
            .border(width = if (isActive) 1.dp else 0.5.dp, color = activeBorder, shape = CircleShape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = "线型${style.label}" },
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            if (style == HighlightStyle.MARKER) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(width = 18.dp, height = 18.dp)
                        .clip(RoundedCornerShape(3.dp))
                        .background(if (isActive) Color.Transparent else if (isDark) Color(0x33E7B85D) else Color(0x4DE7B85D)),
                ) {
                    Text(
                        text = "A",
                        color = glyphColor,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        lineHeight = 14.sp,
                    )
                }
            } else {
                Text(
                    text = "A",
                    color = glyphColor,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    lineHeight = 14.sp,
                )
                Canvas(modifier = Modifier.size(width = 14.dp, height = 4.dp)) {
                    if (style == HighlightStyle.UNDERLINE) {
                        drawLine(
                            color = glyphColor,
                            start = Offset(0f, size.height * 0.55f),
                            end = Offset(size.width, size.height * 0.55f),
                            strokeWidth = 1.6.dp.toPx(),
                            cap = StrokeCap.Round,
                        )
                    } else {
                        val path = Path().apply {
                            val midY = size.height * 0.55f
                            val amp = size.height * 0.38f
                            moveTo(0f, midY)
                            cubicTo(size.width * 0.16f, midY - amp, size.width * 0.34f, midY + amp, size.width * 0.5f, midY)
                            cubicTo(size.width * 0.66f, midY - amp, size.width * 0.84f, midY + amp, size.width, midY)
                        }
                        drawPath(
                            path = path,
                            color = glyphColor,
                            style = Stroke(width = 1.4.dp.toPx(), cap = StrokeCap.Round),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SelectionRangeChip(
    label: String,
    textColor: Color,
    bgColor: Color,
    onClick: () -> Unit,
) {
    Text(
        text = label,
        color = textColor,
        fontSize = 11.sp,
        fontWeight = FontWeight.Medium,
        maxLines = 1,
        softWrap = false,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .background(bgColor)
            .clickable(onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    )
}

@Composable
fun WeReadSelectionActionBar(
    isDark: Boolean,
    selectedColorWire: String = AnnotationColor.YELLOW.wireValue,
    selectedStyleWire: String = HighlightStyle.MARKER.wireValue,
    onPickColor: (String) -> Unit,
    onPickStyle: ((String) -> Unit)? = null,
    onWriteNote: () -> Unit,
    onLookup: (() -> Unit)? = null,
    onOpenFootnote: (() -> Unit)? = null,
    onCopyQuote: (() -> Unit)? = null,
    onDeleteExisting: (() -> Unit)? = null,
    existingNotePreview: String = "",
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    selectedCharCount: Int = 0,
    onExpandStart: (() -> Unit)? = null,
    onShrinkStart: (() -> Unit)? = null,
    onShrinkEnd: (() -> Unit)? = null,
    onExpandEnd: (() -> Unit)? = null,
    onSelectSentence: (() -> Unit)? = null,
    onSelectParagraph: (() -> Unit)? = null,
    onExtendNextPage: (() -> Unit)? = null,
    glassStyle: OmniGlassStyle? = null,
) {
    val palette = weReadPalette(isDark)
    val menuBg = if (isDark) Color(0xF226272B) else Color(0xF7FFFFFF)
    val menuBorder = if (isDark) Color(0x24FFFFFF) else Color(0x141A1918)
    val inkPrimary = if (isDark) Color(0xFFECEEF2) else Color(0xFF1F1E1C)
    val inkSecondary = if (isDark) Color(0xFFA9ADB7) else Color(0xFF6B6862)
    val chipFill = if (isDark) Color(0x1FFFFFFF) else Color(0xFFF1F0EC)
    val showRangeControls = onExpandStart != null || onExpandEnd != null || onSelectSentence != null || onSelectParagraph != null || onExtendNextPage != null
    val normalizedStyle = HighlightStyle.fromWireValue(selectedStyleWire).wireValue
    var rangeExpanded by remember { mutableStateOf(false) }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = modifier
            .widthIn(max = 368.dp)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = {},
            ),
    ) {
        // Tier 1: Primary iconic action bar
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier
                .shadow(elevation = 12.dp, shape = RoundedCornerShape(18.dp), clip = false)
                .clip(RoundedCornerShape(18.dp))
                .background(menuBg)
                .border(0.5.dp, menuBorder, RoundedCornerShape(18.dp)),
        ) {
            if (existingNotePreview.isNotBlank()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(onClick = onWriteNote)
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = "想法：${existingNotePreview.trim()}",
                        color = palette.accent,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                }
                HorizontalDivider(color = menuBorder, thickness = 0.5.dp)
            }
            Row(
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                if (onCopyQuote != null) {
                    SelectionActionIconItem(
                        icon = WeReadIconName.COPY,
                        label = "复制",
                        tint = inkPrimary,
                        onClick = onCopyQuote,
                    )
                }
                SelectionActionIconItem(
                    icon = WeReadIconName.HIGHLIGHT_NOTE,
                    label = if (existingNotePreview.isNotBlank()) "编辑" else "写想法",
                    tint = inkPrimary,
                    onClick = onWriteNote,
                )
                if (onLookup != null) {
                    SelectionActionIconItem(
                        icon = WeReadIconName.SEARCH,
                        label = "查词",
                        tint = inkPrimary,
                        onClick = onLookup,
                    )
                }
                if (onOpenFootnote != null) {
                    SelectionActionIconItem(
                        icon = WeReadIconName.INFO,
                        label = "脚注",
                        tint = inkPrimary,
                        onClick = onOpenFootnote,
                    )
                }
                if (onDeleteExisting != null) {
                    SelectionActionIconItem(
                        icon = WeReadIconName.DELETE,
                        label = "删除",
                        tint = Color(0xFFE5484D),
                        onClick = onDeleteExisting,
                    )
                }
                if (showRangeControls) {
                    SelectionActionIconItem(
                        icon = WeReadIconName.SLIDERS,
                        label = "范围",
                        tint = if (rangeExpanded) palette.accent else inkPrimary,
                        onClick = { rangeExpanded = !rangeExpanded },
                    )
                }
            }
        }

        // Tier 2: Detached style glyph circles + color swatch capsule
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (onPickStyle != null) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    HighlightStyle.entries.forEach { st ->
                        SelectionStyleGlyphButton(
                            style = st,
                            isActive = st.wireValue == normalizedStyle,
                            isDark = isDark,
                            surfaceColor = menuBg,
                            borderColor = menuBorder,
                            inkPrimary = inkPrimary,
                            accentColor = palette.accent,
                            onClick = { onPickStyle(st.wireValue) },
                        )
                    }
                }
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier
                    .height(38.dp)
                    .shadow(elevation = 8.dp, shape = RoundedCornerShape(19.dp), clip = false)
                    .clip(RoundedCornerShape(19.dp))
                    .background(menuBg)
                    .border(0.5.dp, menuBorder, RoundedCornerShape(19.dp))
                    .padding(horizontal = 12.dp),
            ) {
                ALL_ANNOTATION_COLOR_OPTIONS.forEach { opt ->
                    val active = opt.wireValue == selectedColorWire
                    val checkTint = if (opt.wireValue == AnnotationColor.YELLOW.wireValue) Color(0xFF1A1918) else Color.White
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(22.dp)
                            .clip(CircleShape)
                            .background(opt.swatchColor)
                            .clickable { onPickColor(opt.wireValue) }
                            .semantics { contentDescription = "划线${opt.label}" },
                    ) {
                        if (active) {
                            WeReadLineIcon(
                                name = WeReadIconName.CHECK,
                                tint = checkTint,
                                size = 13.dp,
                                strokeWidth = 2.2.dp,
                                contentDescription = null,
                            )
                        }
                    }
                }
            }
        }

        // Tier 3: Collapsible single-line range adjustment pill
        if (showRangeControls && rangeExpanded) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .shadow(elevation = 8.dp, shape = RoundedCornerShape(14.dp), clip = false)
                    .clip(RoundedCornerShape(14.dp))
                    .background(menuBg)
                    .border(0.5.dp, menuBorder, RoundedCornerShape(14.dp))
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            ) {
                if (onExpandStart != null) {
                    SelectionRangeChip("←起", inkSecondary, chipFill, onExpandStart)
                }
                if (onShrinkStart != null) {
                    SelectionRangeChip("起→", inkSecondary, chipFill, onShrinkStart)
                }
                if (selectedCharCount > 0) {
                    Text(
                        text = "${selectedCharCount}字",
                        color = inkSecondary,
                        fontSize = 11.sp,
                        maxLines = 1,
                        softWrap = false,
                        modifier = Modifier.padding(horizontal = 2.dp),
                    )
                }
                if (onShrinkEnd != null) {
                    SelectionRangeChip("←终", inkSecondary, chipFill, onShrinkEnd)
                }
                if (onExpandEnd != null) {
                    SelectionRangeChip("终→", inkSecondary, chipFill, onExpandEnd)
                }
                if (onSelectSentence != null) {
                    SelectionRangeChip("整句", palette.accent, chipFill, onSelectSentence)
                }
                if (onSelectParagraph != null) {
                    SelectionRangeChip("整段", palette.accent, chipFill, onSelectParagraph)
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
    glassStyle: OmniGlassStyle? = null,
    modifier: Modifier = Modifier,
) {
    val effectiveGlass = remember(isDark, glassStyle) {
        glassStyle ?: resolveReaderGlassStyle(
            if (isDark) "#1B1C20" else "#F5EFE4",
            isDark,
        )
    }
    OmniGlassSurface(
        glassStyle = effectiveGlass,
        shape = RoundedCornerShape(999.dp),
        enableBackdropBlur = false,
        shadowElevation = 4.dp,
        modifier = modifier.widthIn(max = 210.dp),
    ) {
        Row(
            modifier = Modifier.padding(start = 12.dp, end = 8.dp, top = 7.dp, bottom = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = label,
                color = effectiveGlass.inkPrimary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .weight(1f, fill = false)
                    .clickable(onClick = onJumpBack),
            )
            Box(
                modifier = Modifier
                    .width(0.5.dp)
                    .height(12.dp)
                    .background(effectiveGlass.strokeOuter),
            )
            WeReadLineIcon(
                name = WeReadIconName.CLOSE,
                tint = effectiveGlass.inkSecondary,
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
    glassStyle: OmniGlassStyle? = null,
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
                glassStyle = glassStyle,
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
                glassStyle = glassStyle,
                modifier = Modifier.weight(1f, fill = false),
            )
        }
    }
}

private val PRESET_NOTE_TAGS = listOf("金句", "观点", "疑问", "人物", "待查")

@Composable
fun WeReadAnnotationNoteDialog(
    isDark: Boolean,
    quoteText: String,
    initialNoteText: String,
    initialColorWire: String,
    initialStyleWire: String = HighlightStyle.MARKER.wireValue,
    initialTags: List<String> = emptyList(),
    onDismiss: () -> Unit,
    onConfirm: (noteText: String, colorWire: String) -> Unit,
    onConfirmFull: ((noteText: String, colorWire: String, styleWire: String, tags: List<String>) -> Unit)? = null,
    onDelete: (() -> Unit)? = null,
) {
    val palette = weReadPalette(isDark)
    var draftNote by remember(quoteText, initialNoteText) { mutableStateOf(initialNoteText) }
    var draftColor by remember(quoteText, initialColorWire) {
        mutableStateOf(AnnotationColor.fromWireValue(initialColorWire).wireValue)
    }
    var draftStyle by remember(quoteText, initialStyleWire) {
        mutableStateOf(HighlightStyle.fromWireValue(initialStyleWire).wireValue)
    }
    var selectedTags by remember(quoteText, initialTags) {
        mutableStateOf(normalizeHighlightTags(initialTags))
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x4D000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Surface(
            color = palette.surface,
            shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp),
            shadowElevation = 12.dp,
            modifier = Modifier
                .fillMaxWidth()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier.padding(horizontal = 18.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                // 顶部拖拽指示条
                Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Box(
                        modifier = Modifier
                            .width(36.dp)
                            .height(4.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(palette.hairline),
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = if (initialNoteText.isBlank()) "写想法" else "编辑想法",
                        color = palette.primaryText,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f),
                    )
                    if (onDelete != null) {
                        Text(
                            text = "删除",
                            color = Color(0xFFE5484D),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clickable(onClick = onDelete)
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                }
                // 左侧彩色竖条原文引用
                val colorOption = resolveAnnotationColorOption(draftColor)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.controlBg)
                        .padding(10.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .width(3.dp)
                            .height(38.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(colorOption.swatchColor),
                    )
                    Text(
                        text = quoteText,
                        color = palette.secondaryText,
                        fontSize = 13.sp,
                        maxLines = 3,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                }
                // 线型 + 划线色同行紧凑排布
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    HighlightStyle.entries.forEach { st ->
                        val active = st.wireValue == draftStyle
                        Text(
                            text = st.label,
                            color = if (active) palette.accent else palette.secondaryText,
                            fontSize = 12.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                            modifier = Modifier
                                .clip(RoundedCornerShape(8.dp))
                                .background(if (active) weReadAccentSoftBg(palette) else palette.controlBg)
                                .clickable { draftStyle = st.wireValue }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                    Spacer(modifier = Modifier.weight(1f))
                    ALL_ANNOTATION_COLOR_OPTIONS.forEach { opt ->
                        val active = opt.wireValue == draftColor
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
                                .clickable { draftColor = opt.wireValue },
                        )
                    }
                }
                // 快捷标签选择
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text("标签", color = palette.secondaryText, fontSize = 12.sp)
                    PRESET_NOTE_TAGS.forEach { tag ->
                        val active = selectedTags.contains(tag)
                        Text(
                            text = "#$tag",
                            color = if (active) palette.accent else palette.secondaryText,
                            fontSize = 11.sp,
                            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .background(if (active) weReadAccentSoftBg(palette) else palette.controlBg)
                                .clickable {
                                    selectedTags = if (active) {
                                        selectedTags - tag
                                    } else {
                                        normalizeHighlightTags(selectedTags + tag)
                                    }
                                }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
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
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "${draftNote.trim().length} 字",
                        color = palette.secondaryText,
                        fontSize = 11.sp,
                        modifier = Modifier.weight(1f),
                    )
                    OutlinedButton(onClick = onDismiss) {
                        Text("取消")
                    }
                    Spacer(modifier = Modifier.width(10.dp))
                    Button(
                        onClick = {
                            val trimmed = draftNote.trim()
                            if (onConfirmFull != null) {
                                onConfirmFull(trimmed, draftColor, draftStyle, selectedTags)
                            } else {
                                onConfirm(trimmed, draftColor)
                            }
                        },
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
