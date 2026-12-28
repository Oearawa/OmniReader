package com.omnireader.feature.ui.notes

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.AllNotesBookGroup
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.Book
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.groupAndFilterAllNotes
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.OmniBreakpoint
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPillSearchBar
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private fun annotationColorToComposeColor(colorWire: String): Color = when (AnnotationColor.fromWireValue(colorWire)) {
    AnnotationColor.YELLOW -> Color(0xFFF3B73F)
    AnnotationColor.BLUE -> Color(0xFF4F93E8)
    AnnotationColor.GREEN -> Color(0xFF4CAF7D)
    AnnotationColor.PINK -> Color(0xFFE66D8E)
}

private fun formatNoteTimestamp(epochMs: Long): String {
    if (epochMs <= 0L) return ""
    return SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(epochMs))
}

@Composable
fun AllNotesScreen(
    notes: List<HighlightNoteRecord>,
    books: List<Book>,
    onBack: () -> Unit,
    onExportMarkdown: () -> Unit,
    onJumpToNote: (HighlightNoteRecord) -> Unit,
    onUpdateNote: (id: String, noteText: String, color: String) -> Unit,
    onDeleteNote: (id: String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    var keyword by remember { mutableStateOf("") }
    var selectedColor by remember { mutableStateOf("all") }
    var selectedBookId by remember { mutableStateOf<String?>(null) }
    var editingNote by remember { mutableStateOf<HighlightNoteRecord?>(null) }

    val groups: List<AllNotesBookGroup> = remember(notes, books, selectedColor, keyword) {
        groupAndFilterAllNotes(
            notes = notes,
            books = books,
            filterColor = selectedColor,
            keyword = keyword,
        )
    }
    val effectiveSelectedBookId = remember(groups, selectedBookId) {
        if (selectedBookId != null && groups.any { it.bookId == selectedBookId }) selectedBookId else null
    }
    val displayedGroups = remember(groups, effectiveSelectedBookId) {
        if (effectiveSelectedBookId == null) groups else groups.filter { it.bookId == effectiveSelectedBookId }
    }
    val totalFilteredCount = remember(groups) { groups.sumOf { it.notes.size } }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(pal.canvas)
            .statusBarsPadding(),
    ) {
        Surface(color = pal.canvas, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = onBack) {
                        WeReadLineIcon(
                            name = WeReadIconName.BACK,
                            contentDescription = "返回",
                            tint = pal.primaryText,
                            size = 20.dp,
                        )
                    }
                    Text(
                        text = "全部笔记",
                        color = pal.primaryText,
                        fontSize = 18.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.weight(1f),
                    )
                    WeReadTonalPillButton(
                        text = "导出 Markdown",
                        palette = pal,
                        leadingIcon = WeReadIconName.EXPORT_MD,
                        active = true,
                        onClick = onExportMarkdown,
                    )
                }

                WeReadPillSearchBar(
                    query = keyword,
                    onQueryChange = { keyword = it },
                    placeholder = "搜索书名、章节、原文或想法…",
                    palette = pal,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                )

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    ColorFilterChip(
                        label = "全部 ($totalFilteredCount)",
                        dotColor = null,
                        selected = selectedColor == "all",
                        onClick = { selectedColor = "all" },
                    )
                    AnnotationColor.entries.forEach { ac ->
                        ColorFilterChip(
                            label = ac.label,
                            dotColor = annotationColorToComposeColor(ac.wireValue),
                            selected = selectedColor == ac.wireValue,
                            onClick = { selectedColor = ac.wireValue },
                        )
                    }
                }
                HorizontalDivider(thickness = 0.5.dp, color = pal.hairline)
            }
        }

        if (groups.isEmpty()) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = if (keyword.isNotBlank() || selectedColor != "all") "没有匹配的划线或笔记" else "暂无划线或笔记",
                    color = pal.secondaryText,
                    fontSize = 14.sp,
                )
            }
        } else {
            BoxWithConstraints(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            ) {
                val layoutSpec = resolveOmniLayoutSpec(maxWidth.value)
                val isSplitPane = layoutSpec.breakpoint == OmniBreakpoint.LG
                if (isSplitPane) {
                    Row(modifier = Modifier.fillMaxSize()) {
                        LazyColumn(
                            modifier = Modifier
                                .weight(layoutSpec.listDetailLeftCols.toFloat())
                                .fillMaxHeight()
                                .background(pal.surface),
                            contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
                            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
                        ) {
                            item(key = "all_books_filter") {
                                AllNotesBookIndexRow(
                                    title = "全部书籍",
                                    subtitle = "${groups.size} 本含笔记",
                                    count = totalFilteredCount,
                                    selected = effectiveSelectedBookId == null,
                                    onClick = { selectedBookId = null },
                                )
                            }
                            items(groups, key = { "idx_${it.bookId}" }) { group ->
                                AllNotesBookIndexRow(
                                    title = group.bookTitle,
                                    subtitle = group.bookAuthor,
                                    count = group.notes.size,
                                    selected = effectiveSelectedBookId == group.bookId,
                                    onClick = { selectedBookId = group.bookId },
                                )
                            }
                        }
                        VerticalDivider(
                            thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                            color = pal.hairline,
                        )
                        Box(
                            modifier = Modifier
                                .weight(layoutSpec.listDetailRightCols.toFloat())
                                .fillMaxHeight(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            LazyColumn(
                                modifier = Modifier
                                    .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                                    .fillMaxSize(),
                                contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
                                verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
                            ) {
                                items(displayedGroups, key = { it.bookId }, contentType = { "all_notes_book_group" }) { group ->
                                    AllNotesBookGroupCard(
                                        group = group,
                                        onJumpToNote = onJumpToNote,
                                        onEditNote = { editingNote = it },
                                        onDeleteNote = onDeleteNote,
                                    )
                                }
                            }
                        }
                    }
                } else {
                    Box(
                        modifier = Modifier.fillMaxSize(),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        LazyColumn(
                            modifier = Modifier
                                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                                .fillMaxSize(),
                            contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
                            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
                        ) {
                            items(groups, key = { it.bookId }, contentType = { "all_notes_book_group" }) { group ->
                                AllNotesBookGroupCard(
                                    group = group,
                                    onJumpToNote = onJumpToNote,
                                    onEditNote = { editingNote = it },
                                    onDeleteNote = onDeleteNote,
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    val targetEdit = editingNote
    if (targetEdit != null) {
        EditHighlightNoteDialog(
            record = targetEdit,
            onDismiss = { editingNote = null },
            onSave = { nextText, nextColor ->
                onUpdateNote(targetEdit.id, nextText, nextColor)
                editingNote = null
            },
        )
    }
}

@Composable
private fun AllNotesBookIndexRow(
    title: String,
    subtitle: String,
    count: Int,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
            .background(if (selected) weReadAccentSoftBg(pal) else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = OmniSpacingTokens.INSET_COMPACT, vertical = OmniSpacingTokens.STACK_TIGHT),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_025)) {
            Text(
                text = title,
                color = if (selected) pal.accent else pal.primaryText,
                fontSize = 14.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (subtitle.isNotBlank()) {
                Text(
                    text = subtitle,
                    color = pal.secondaryText,
                    fontSize = 11.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        Text(
            text = "$count",
            color = if (selected) pal.accent else pal.secondaryText,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

@Composable
private fun ColorFilterChip(
    label: String,
    dotColor: Color?,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Row(
        modifier = Modifier
            .height(32.dp)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(if (selected) weReadAccentSoftBg(pal) else pal.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = if (selected) pal.accent else weReadSubtleBorder(pal),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (dotColor != null) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(dotColor),
            )
        }
        Text(
            text = label,
            color = if (selected) pal.accent else pal.primaryText,
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
        )
    }
}

@Composable
private fun AllNotesBookGroupCard(
    group: AllNotesBookGroup,
    onJumpToNote: (HighlightNoteRecord) -> Unit,
    onEditNote: (HighlightNoteRecord) -> Unit,
    onDeleteNote: (id: String) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Surface(
        color = pal.surface,
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD),
        border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal)),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(14.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = group.bookTitle,
                        color = pal.primaryText,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (group.bookAuthor.isNotBlank()) {
                        Text(
                            text = group.bookAuthor,
                            color = pal.secondaryText,
                            fontSize = 12.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                Text(
                    text = "${group.notes.size} 条",
                    color = pal.accent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
            }

            Spacer(modifier = Modifier.height(10.dp))
            group.notes.forEachIndexed { idx, note ->
                if (idx > 0) {
                    HorizontalDivider(
                        thickness = 0.5.dp,
                        color = pal.hairline,
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                }
                val barColor = annotationColorToComposeColor(note.color)
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .clickable { onJumpToNote(note) }
                        .padding(vertical = 4.dp),
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(IntrinsicSize.Min),
                    ) {
                        Box(
                            modifier = Modifier
                                .width(3.dp)
                                .fillMaxHeight()
                                .clip(RoundedCornerShape(2.dp))
                                .background(barColor),
                        )
                        Spacer(modifier = Modifier.width(10.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = note.chapterTitle.ifBlank { "第 ${note.chapterIndex + 1} 章" },
                                    color = pal.secondaryText,
                                    fontSize = 11.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f),
                                )
                                Spacer(modifier = Modifier.width(8.dp))
                                Text(
                                    text = formatNoteTimestamp(note.updatedAt),
                                    color = pal.secondaryText,
                                    fontSize = 11.sp,
                                )
                            }
                            Spacer(modifier = Modifier.height(4.dp))
                            Text(
                                text = note.quoteText,
                                color = pal.primaryText,
                                fontSize = 13.sp,
                                lineHeight = 19.sp,
                                maxLines = 4,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (note.noteText.isNotBlank()) {
                                Spacer(modifier = Modifier.height(6.dp))
                                Text(
                                    text = "想法：${note.noteText}",
                                    color = pal.accent,
                                    fontSize = 12.sp,
                                    lineHeight = 18.sp,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(pal.controlBg)
                                        .padding(horizontal = 8.dp, vertical = 6.dp),
                                )
                            }
                        }
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                        horizontalArrangement = Arrangement.End,
                    ) {
                        Text(
                            text = "跳转原文",
                            color = pal.accent,
                            fontSize = 12.sp,
                            modifier = Modifier
                                .clickable { onJumpToNote(note) }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                        Text(
                            text = "编辑/换色",
                            color = pal.secondaryText,
                            fontSize = 12.sp,
                            modifier = Modifier
                                .clickable { onEditNote(note) }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                        Text(
                            text = "删除",
                            color = Color(0xFFD9534F),
                            fontSize = 12.sp,
                            modifier = Modifier
                                .clickable { onDeleteNote(note.id) }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun EditHighlightNoteDialog(
    record: HighlightNoteRecord,
    onDismiss: () -> Unit,
    onSave: (noteText: String, color: String) -> Unit,
) {
    var noteText by remember(record.id) { mutableStateOf(record.noteText) }
    var selectedColor by remember(record.id) { mutableStateOf(AnnotationColor.fromWireValue(record.color).wireValue) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("编辑笔记与划线颜色", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = record.quoteText,
                    fontSize = 12.sp,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    AnnotationColor.entries.forEach { ac ->
                        val active = selectedColor == ac.wireValue
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .clip(CircleShape)
                                .background(annotationColorToComposeColor(ac.wireValue))
                                .border(
                                    width = if (active) 2.5.dp else 0.dp,
                                    color = if (active) Color.Black else Color.Transparent,
                                    shape = CircleShape,
                                )
                                .clickable { selectedColor = ac.wireValue },
                        )
                    }
                }
                OutlinedTextField(
                    value = noteText,
                    onValueChange = { noteText = it },
                    label = { Text("想法笔记") },
                    minLines = 2,
                    maxLines = 5,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { onSave(noteText.trim(), selectedColor) }) {
                Text("保存")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("取消")
            }
        },
    )
}
