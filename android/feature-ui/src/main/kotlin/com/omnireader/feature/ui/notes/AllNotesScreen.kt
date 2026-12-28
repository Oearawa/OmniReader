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
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.Book
import com.omnireader.core.model.DailyReviewCandidate
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightStyle
import com.omnireader.core.model.NoteTagSummary
import com.omnireader.core.model.NotesBookWorkspaceGroup
import com.omnireader.core.model.NotesKindFilter
import com.omnireader.core.model.NotesSortOrder
import com.omnireader.core.model.collectAvailableNoteTags
import com.omnireader.core.model.filterAndGroupNotesForWorkspace
import com.omnireader.core.model.formatBookNotesExportMarkdown
import com.omnireader.core.model.normalizeHighlightTags
import com.omnireader.core.model.pickDailyReviewCandidates
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.OmniBreakpoint
import com.omnireader.feature.ui.theme.OmniEmptyStateCard
import com.omnireader.feature.ui.theme.OmniFilterPill
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPillSearchBar
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private enum class NotesViewMode(val label: String) {
    BY_BOOK("按书籍"),
    ALL_ITEMS("全部条目"),
}

private fun annotationColorToComposeColor(colorWire: String): Color = when (AnnotationColor.fromWireValue(colorWire)) {
    AnnotationColor.YELLOW -> Color(0xFFF3B73F)
    AnnotationColor.BLUE -> Color(0xFF4F93E8)
    AnnotationColor.GREEN -> Color(0xFF4CAF7D)
    AnnotationColor.PINK -> Color(0xFFE66D8E)
    AnnotationColor.PURPLE -> Color(0xFF9C7CF4)
}

private fun formatNoteTimestamp(epochMs: Long): String {
    if (epochMs <= 0L) return ""
    return SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(epochMs))
}

private fun formatNoteDateShort(epochMs: Long): String {
    if (epochMs <= 0L) return ""
    return SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date(epochMs))
}

private data class FlatNoteEntry(
    val note: HighlightNoteRecord,
    val bookTitle: String,
    val bookAuthor: String,
)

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
    initialBookId: String? = null,
    showTopBackButton: Boolean = true,
    applyStatusBarsPadding: Boolean = true,
    onCopyText: (label: String, text: String) -> Unit = { _, _ -> },
    onExportBookMarkdown: (bookTitle: String, markdown: String) -> Unit = { _, _ -> },
    onDeleteAllNotesForBook: (bookId: String, noteIds: List<String>) -> Unit = { _, ids ->
        ids.forEach(onDeleteNote)
    },
) {
    val pal = LocalWeReadPalette.current
    var keyword by remember { mutableStateOf("") }
    var selectedColor by remember { mutableStateOf("all") }
    var selectedTag by remember { mutableStateOf<String?>(null) }
    var kindFilter by remember { mutableStateOf(NotesKindFilter.ALL) }
    var sortOrder by remember { mutableStateOf(NotesSortOrder.RECENT) }
    var viewMode by remember { mutableStateOf(NotesViewMode.BY_BOOK) }
    var selectedBookId by remember(initialBookId) { mutableStateOf(initialBookId) }
    var reviewIndex by remember { mutableStateOf(0) }
    var quoteCardTarget by remember { mutableStateOf<FlatNoteEntry?>(null) }
    var editingNote by remember { mutableStateOf<HighlightNoteRecord?>(null) }
    var pendingDeleteNote by remember { mutableStateOf<HighlightNoteRecord?>(null) }
    var pendingClearBook by remember { mutableStateOf<NotesBookWorkspaceGroup?>(null) }

    LaunchedEffect(initialBookId) {
        if (!initialBookId.isNullOrBlank()) {
            selectedBookId = initialBookId
            viewMode = NotesViewMode.BY_BOOK
        }
    }

    val availableTags: List<NoteTagSummary> = remember(notes) { collectAvailableNoteTags(notes) }
    val dailyReviewCandidates: List<DailyReviewCandidate> = remember(notes, books) {
        pickDailyReviewCandidates(notes = notes, books = books)
    }

    val allActiveGroups = remember(notes, books) {
        filterAndGroupNotesForWorkspace(
            notes = notes,
            books = books,
            filterColor = "all",
            kindFilter = NotesKindFilter.ALL,
            sortOrder = NotesSortOrder.RECENT,
        )
    }
    val totalAllNotes = remember(allActiveGroups) { allActiveGroups.sumOf { it.totalCount } }
    val totalAllThoughts = remember(allActiveGroups) { allActiveGroups.sumOf { it.thoughtCount } }

    val groups: List<NotesBookWorkspaceGroup> = remember(notes, books, selectedColor, selectedTag, kindFilter, sortOrder, keyword) {
        filterAndGroupNotesForWorkspace(
            notes = notes,
            books = books,
            filterColor = selectedColor,
            kindFilter = kindFilter,
            sortOrder = sortOrder,
            keyword = keyword,
            tagFilter = selectedTag,
        )
    }

    val effectiveSelectedBookId = remember(groups, selectedBookId) {
        if (selectedBookId != null && groups.any { it.bookId == selectedBookId }) selectedBookId else null
    }
    val selectedBookGroup = remember(groups, effectiveSelectedBookId) {
        if (effectiveSelectedBookId == null) null else groups.firstOrNull { it.bookId == effectiveSelectedBookId }
    }
    val totalFilteredCount = remember(groups) { groups.sumOf { it.totalCount } }

    val flatEntries = remember(groups, sortOrder) {
        val list = ArrayList<FlatNoteEntry>()
        for (g in groups) {
            for (n in g.notes) {
                list.add(FlatNoteEntry(n, g.bookTitle, g.bookAuthor))
            }
        }
        when (sortOrder) {
            NotesSortOrder.CHAPTER -> list.sortedWith(
                compareBy<FlatNoteEntry>({ it.bookTitle }, { it.note.chapterIndex }, { it.note.startCharOffset }),
            )
            NotesSortOrder.RECENT, NotesSortOrder.BOOK_COUNT -> list.sortedWith(
                compareByDescending<FlatNoteEntry> { it.note.updatedAt }
                    .thenBy { it.bookTitle },
            )
        }
    }

    val rootModifier = if (applyStatusBarsPadding) {
        modifier
            .fillMaxSize()
            .background(pal.canvas)
            .statusBarsPadding()
    } else {
        modifier
            .fillMaxSize()
            .background(pal.canvas)
    }

    Box(modifier = rootModifier) {
    Column(modifier = Modifier.fillMaxSize()) {
        // Header + Summary + View Mode + Search + Filter Bar
        Surface(color = pal.canvas, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .padding(
                            start = if (showTopBackButton) 8.dp else 16.dp,
                            end = 16.dp,
                            top = 4.dp,
                            bottom = 2.dp,
                        ),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (showTopBackButton) {
                        IconButton(onClick = onBack) {
                            WeReadLineIcon(
                                name = WeReadIconName.BACK,
                                contentDescription = "返回",
                                tint = pal.primaryText,
                                size = 20.dp,
                            )
                        }
                    }
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "笔记",
                            color = pal.primaryText,
                            fontSize = if (showTopBackButton) 18.sp else 20.sp,
                            fontWeight = FontWeight.Bold,
                        )
                        Text(
                            text = "共 $totalAllNotes 条 · $totalAllThoughts 条想法 · ${allActiveGroups.size} 本书",
                            color = pal.secondaryText,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    WeReadTonalPillButton(
                        text = "导出全部",
                        palette = pal,
                        leadingIcon = WeReadIconName.EXPORT_MD,
                        active = totalAllNotes > 0,
                        onClick = onExportMarkdown,
                    )
                }

                // Segmented View Mode + Sort Chip Row
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                            .background(pal.controlBg)
                            .border(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal), RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                            .padding(2.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        NotesViewMode.entries.forEach { mode ->
                            val active = viewMode == mode
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                                    .background(if (active) pal.surface else Color.Transparent)
                                    .clickable {
                                        viewMode = mode
                                        if (mode == NotesViewMode.ALL_ITEMS) {
                                            selectedBookId = null
                                        }
                                    }
                                    .padding(horizontal = 12.dp, vertical = 5.dp),
                            ) {
                                Text(
                                    text = mode.label,
                                    color = if (active) pal.accent else pal.secondaryText,
                                    fontSize = 12.sp,
                                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                                )
                            }
                        }
                    }
                    Spacer(modifier = Modifier.weight(1f))
                    NotesFilterChip(
                        label = "排序：${sortOrder.label}",
                        dotColor = null,
                        selected = sortOrder != NotesSortOrder.RECENT,
                        onClick = {
                            sortOrder = when (sortOrder) {
                                NotesSortOrder.RECENT -> NotesSortOrder.CHAPTER
                                NotesSortOrder.CHAPTER -> NotesSortOrder.BOOK_COUNT
                                NotesSortOrder.BOOK_COUNT -> NotesSortOrder.RECENT
                            }
                        },
                    )
                }

                WeReadPillSearchBar(
                    query = keyword,
                    onQueryChange = { keyword = it },
                    placeholder = "搜索书名、作者、章节、原文或想法…",
                    palette = pal,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                )

                // Combined Kind + Color Filter Strip
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    NotesKindFilter.entries.forEach { kf ->
                        val chipLabel = if (kf == NotesKindFilter.ALL) "全部 ($totalFilteredCount)" else kf.label
                        NotesFilterChip(
                            label = chipLabel,
                            dotColor = null,
                            selected = kindFilter == kf,
                            onClick = { kindFilter = kf },
                        )
                    }
                    Box(
                        modifier = Modifier
                            .width(1.dp)
                            .height(16.dp)
                            .background(pal.hairline)
                            .padding(horizontal = 2.dp),
                    )
                    AnnotationColor.entries.forEach { ac ->
                        val selected = selectedColor == ac.wireValue
                        NotesFilterChip(
                            label = ac.label,
                            dotColor = annotationColorToComposeColor(ac.wireValue),
                            selected = selected,
                            onClick = {
                                selectedColor = if (selected) "all" else ac.wireValue
                            },
                        )
                    }
                }
                if (availableTags.isNotEmpty()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(start = 16.dp, end = 16.dp, bottom = 8.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        availableTags.forEach { tagItem ->
                            val isSelected = selectedTag == tagItem.tag
                            NotesFilterChip(
                                label = "#${tagItem.tag} (${tagItem.count})",
                                dotColor = null,
                                selected = isSelected,
                                onClick = {
                                    selectedTag = if (isSelected) null else tagItem.tag
                                },
                            )
                        }
                    }
                }
                HorizontalDivider(thickness = 0.5.dp, color = pal.hairline)
            }
        }

        if (dailyReviewCandidates.isNotEmpty() && keyword.isBlank() && selectedColor == "all" && selectedTag == null && kindFilter == NotesKindFilter.ALL && selectedBookGroup == null) {
            val safeIdx = ((reviewIndex % dailyReviewCandidates.size) + dailyReviewCandidates.size) % dailyReviewCandidates.size
            val reviewItem = dailyReviewCandidates[safeIdx]
            DailyReviewBannerCard(
                candidate = reviewItem,
                currentIndex = safeIdx,
                totalCount = dailyReviewCandidates.size,
                onNext = { reviewIndex += 1 },
                onJumpToNote = { onJumpToNote(reviewItem.note) },
                onShareCard = {
                    quoteCardTarget = FlatNoteEntry(reviewItem.note, reviewItem.bookTitle, reviewItem.bookAuthor)
                },
            )
        }

        if (groups.isEmpty()) {
            val surfacePal = omniSurfacePalette(pal.isDark)
            val hasFilters = keyword.isNotBlank() || selectedColor != "all" || selectedTag != null || kindFilter != NotesKindFilter.ALL
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(24.dp),
                contentAlignment = Alignment.Center,
            ) {
                OmniEmptyStateCard(
                    title = if (hasFilters) "没有匹配的划线或想法" else "暂无笔记",
                    subtitle = if (hasFilters) "试试清除关键词或切换筛选条件" else "在阅读器中选中文本即可添加划线与想法",
                    surfacePalette = surfacePal,
                    actionLabel = if (hasFilters) "清除筛选" else null,
                    onAction = if (hasFilters) {
                        {
                            keyword = ""
                            selectedColor = "all"
                            selectedTag = null
                            kindFilter = NotesKindFilter.ALL
                        }
                    } else {
                        null
                    },
                    modifier = Modifier.widthIn(max = 360.dp),
                )
            }
        } else {
            BoxWithConstraints(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            ) {
                val layoutSpec = resolveOmniLayoutSpec(maxWidth.value)
                val isSplitPane = layoutSpec.breakpoint == OmniBreakpoint.LG && viewMode == NotesViewMode.BY_BOOK

                val buildBookMarkdown: (NotesBookWorkspaceGroup) -> String = { grp ->
                    formatBookNotesExportMarkdown(
                        bookTitle = grp.bookTitle,
                        bookAuthor = grp.bookAuthor,
                        highlights = grp.notes,
                    )
                }

                val copySingleNote: (HighlightNoteRecord, String) -> Unit = { note, bookTitle ->
                    val text = buildString {
                        append("「").append(note.quoteText.trim()).append("」")
                        if (note.noteText.isNotBlank()) {
                            append("\n想法：").append(note.noteText.trim())
                        }
                        append("\n—— 《").append(bookTitle).append("》")
                        if (note.chapterTitle.isNotBlank()) {
                            append(" · ").append(note.chapterTitle)
                        }
                    }
                    onCopyText("读书笔记", text)
                }

                if (viewMode == NotesViewMode.ALL_ITEMS) {
                    Box(
                        modifier = Modifier.fillMaxSize(),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        LazyColumn(
                            modifier = Modifier
                                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                                .fillMaxSize(),
                            contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
                            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
                        ) {
                            items(flatEntries, key = { it.note.id }, contentType = { "flat_note_entry" }) { entry ->
                                NoteItemCard(
                                    note = entry.note,
                                    bookBadgeTitle = entry.bookTitle,
                                    onJumpToNote = onJumpToNote,
                                    onShareCard = { quoteCardTarget = entry },
                                    onCopyNote = { copySingleNote(entry.note, entry.bookTitle) },
                                    onEditNote = { editingNote = entry.note },
                                    onRequestDelete = { pendingDeleteNote = entry.note },
                                )
                            }
                        }
                    }
                } else if (isSplitPane) {
                    val activeGroup = selectedBookGroup ?: groups.first()
                    Row(modifier = Modifier.fillMaxSize()) {
                        LazyColumn(
                            modifier = Modifier
                                .weight(layoutSpec.listDetailLeftCols.toFloat())
                                .fillMaxHeight()
                                .background(pal.surface),
                            contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
                            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
                        ) {
                            items(groups, key = { "idx_${it.bookId}" }) { group ->
                                AllNotesBookIndexRow(
                                    group = group,
                                    selected = activeGroup.bookId == group.bookId,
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
                            BookNotesDetailList(
                                group = activeGroup,
                                showBackToBooks = false,
                                onBackToBooks = {},
                                onCopyBookMarkdown = {
                                    onCopyText("${activeGroup.bookTitle} 笔记", buildBookMarkdown(activeGroup))
                                },
                                onExportBookMarkdown = {
                                    onExportBookMarkdown(activeGroup.bookTitle, buildBookMarkdown(activeGroup))
                                },
                                onClearBookNotes = { pendingClearBook = activeGroup },
                                onJumpToNote = onJumpToNote,
                                onShareCard = { quoteCardTarget = FlatNoteEntry(it, activeGroup.bookTitle, activeGroup.bookAuthor) },
                                onCopyNote = { copySingleNote(it, activeGroup.bookTitle) },
                                onEditNote = { editingNote = it },
                                onRequestDelete = { pendingDeleteNote = it },
                            )
                        }
                    }
                } else {
                    // Compact / medium phone: drill-down between Book Overview List and Per-Book Detail
                    val activeGroup = selectedBookGroup
                    if (activeGroup != null) {
                        Box(
                            modifier = Modifier.fillMaxSize(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            BookNotesDetailList(
                                group = activeGroup,
                                showBackToBooks = true,
                                onBackToBooks = { selectedBookId = null },
                                onCopyBookMarkdown = {
                                    onCopyText("${activeGroup.bookTitle} 笔记", buildBookMarkdown(activeGroup))
                                },
                                onExportBookMarkdown = {
                                    onExportBookMarkdown(activeGroup.bookTitle, buildBookMarkdown(activeGroup))
                                },
                                onClearBookNotes = { pendingClearBook = activeGroup },
                                onJumpToNote = onJumpToNote,
                                onShareCard = { quoteCardTarget = FlatNoteEntry(it, activeGroup.bookTitle, activeGroup.bookAuthor) },
                                onCopyNote = { copySingleNote(it, activeGroup.bookTitle) },
                                onEditNote = { editingNote = it },
                                onRequestDelete = { pendingDeleteNote = it },
                            )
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
                                verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
                            ) {
                                items(groups, key = { it.bookId }, contentType = { "book_summary_card" }) { group ->
                                    BookNotesSummaryCard(
                                        group = group,
                                        onOpenBookNotes = { selectedBookId = group.bookId },
                                        onCopyBookMarkdown = {
                                            onCopyText("${group.bookTitle} 笔记", buildBookMarkdown(group))
                                        },
                                        onExportBookMarkdown = {
                                            onExportBookMarkdown(group.bookTitle, buildBookMarkdown(group))
                                        },
                                        onClearBookNotes = { pendingClearBook = group },
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    val cardTarget = quoteCardTarget
    if (cardTarget != null) {
        NoteQuoteCardSheet(
            note = cardTarget.note,
            bookTitle = cardTarget.bookTitle,
            bookAuthor = cardTarget.bookAuthor,
            onCopyShareText = { text -> onCopyText("金句卡片文案", text) },
            onDismiss = { quoteCardTarget = null },
        )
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

    val targetDelete = pendingDeleteNote
    if (targetDelete != null) {
        AlertDialog(
            onDismissRequest = { pendingDeleteNote = null },
            title = { Text("删除此条笔记？", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
            text = {
                Text(
                    text = targetDelete.quoteText.take(80),
                    fontSize = 13.sp,
                    color = pal.secondaryText,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        onDeleteNote(targetDelete.id)
                        pendingDeleteNote = null
                    },
                ) {
                    Text("删除", color = Color(0xFFD9534F), fontWeight = FontWeight.SemiBold)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingDeleteNote = null }) {
                    Text("取消")
                }
            },
        )
    }

    val targetClear = pendingClearBook
    if (targetClear != null) {
        AlertDialog(
            onDismissRequest = { pendingClearBook = null },
            title = { Text("清空《${targetClear.bookTitle}》的全部笔记？", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
            text = {
                Text(
                    text = "将删除当前筛选下的 ${targetClear.totalCount} 条划线与想法（同步后将传播至其他设备）。",
                    fontSize = 13.sp,
                    color = pal.secondaryText,
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val ids = targetClear.notes.map { it.id }
                        onDeleteAllNotesForBook(targetClear.bookId, ids)
                        pendingClearBook = null
                        if (selectedBookId == targetClear.bookId) {
                            selectedBookId = null
                        }
                    },
                ) {
                    Text("清空", color = Color(0xFFD9534F), fontWeight = FontWeight.SemiBold)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingClearBook = null }) {
                    Text("取消")
                }
            },
        )
    }
}

@Composable
private fun BookNotesDetailList(
    group: NotesBookWorkspaceGroup,
    showBackToBooks: Boolean,
    onBackToBooks: () -> Unit,
    onCopyBookMarkdown: () -> Unit,
    onExportBookMarkdown: () -> Unit,
    onClearBookNotes: () -> Unit,
    onJumpToNote: (HighlightNoteRecord) -> Unit,
    onShareCard: (HighlightNoteRecord) -> Unit,
    onCopyNote: (HighlightNoteRecord) -> Unit,
    onEditNote: (HighlightNoteRecord) -> Unit,
    onRequestDelete: (HighlightNoteRecord) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    LazyColumn(
        modifier = Modifier
            .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
            .fillMaxSize(),
        contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
    ) {
        item(key = "book_detail_header_${group.bookId}") {
            Surface(
                color = pal.surface,
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD),
                border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal)),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(
                    modifier = Modifier.fillMaxWidth().padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (showBackToBooks) {
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .clickable(onClick = onBackToBooks)
                                .padding(end = 8.dp, top = 2.dp, bottom = 2.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.BACK,
                                tint = pal.accent,
                                size = 15.dp,
                            )
                            Text("返回书籍列表", color = pal.accent, fontSize = 12.sp, fontWeight = FontWeight.Medium)
                        }
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                text = group.bookTitle,
                                color = pal.primaryText,
                                fontSize = 17.sp,
                                fontWeight = FontWeight.Bold,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = buildString {
                                    if (group.bookAuthor.isNotBlank()) append(group.bookAuthor).append(" · ")
                                    append("${group.totalCount} 条笔记")
                                    if (group.thoughtCount > 0) append("（${group.thoughtCount} 想法）")
                                },
                                color = pal.secondaryText,
                                fontSize = 12.sp,
                            )
                        }
                    }
                    MiniColorDistributionBar(
                        colorCounts = group.colorCounts,
                        total = group.totalCount,
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        NotesActionPill(label = "复制本书", color = pal.accent, onClick = onCopyBookMarkdown)
                        NotesActionPill(label = "导出 Markdown", color = pal.accent, onClick = onExportBookMarkdown)
                        Spacer(modifier = Modifier.weight(1f))
                        NotesActionPill(label = "清空本书", color = Color(0xFFD9534F), onClick = onClearBookNotes)
                    }
                }
            }
        }

        items(group.notes, key = { it.id }, contentType = { "book_detail_note_card" }) { note ->
            NoteItemCard(
                note = note,
                bookBadgeTitle = null,
                onJumpToNote = onJumpToNote,
                onShareCard = { onShareCard(note) },
                onCopyNote = { onCopyNote(note) },
                onEditNote = { onEditNote(note) },
                onRequestDelete = { onRequestDelete(note) },
            )
        }
    }
}

@Composable
private fun BookNotesSummaryCard(
    group: NotesBookWorkspaceGroup,
    onOpenBookNotes: () -> Unit,
    onCopyBookMarkdown: () -> Unit,
    onExportBookMarkdown: () -> Unit,
    onClearBookNotes: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val previewNote = group.notes.firstOrNull()
    Surface(
        color = pal.surface,
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD),
        border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal)),
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD))
            .clickable(onClick = onOpenBookNotes),
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                // Book monogram spine badge
                Box(
                    modifier = Modifier
                        .size(width = 40.dp, height = 52.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(weReadAccentSoftBg(pal))
                        .border(0.5.dp, pal.accent.copy(alpha = 0.25f), RoundedCornerShape(6.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = group.bookTitle.take(1).ifBlank { "书" },
                        color = pal.accent,
                        fontSize = 18.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(
                        text = group.bookTitle,
                        color = pal.primaryText,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = buildString {
                            if (group.bookAuthor.isNotBlank()) append(group.bookAuthor).append(" · ")
                            append("更新于 ${formatNoteDateShort(group.latestUpdatedAt)}")
                        },
                        color = pal.secondaryText,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            text = "${group.totalCount} 条划线",
                            color = pal.accent,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        if (group.thoughtCount > 0) {
                            Text(
                                text = "${group.thoughtCount} 条想法",
                                color = pal.secondaryText,
                                fontSize = 12.sp,
                            )
                        }
                    }
                }
                WeReadLineIcon(
                    name = WeReadIconName.CHEVRON_RIGHT,
                    tint = pal.secondaryText,
                    size = 16.dp,
                )
            }

            MiniColorDistributionBar(
                colorCounts = group.colorCounts,
                total = group.totalCount,
            )

            if (previewNote != null) {
                Text(
                    text = if (previewNote.noteText.isNotBlank()) "想法：${previewNote.noteText}" else previewNote.quoteText,
                    color = pal.secondaryText,
                    fontSize = 12.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(6.dp))
                        .background(pal.controlBg)
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "复制",
                    color = pal.accent,
                    fontSize = 12.sp,
                    modifier = Modifier.clickable(onClick = onCopyBookMarkdown).padding(vertical = 2.dp),
                )
                Text(
                    text = "导出 MD",
                    color = pal.accent,
                    fontSize = 12.sp,
                    modifier = Modifier.clickable(onClick = onExportBookMarkdown).padding(vertical = 2.dp),
                )
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = "清空本书",
                    color = Color(0xFFD9534F),
                    fontSize = 12.sp,
                    modifier = Modifier.clickable(onClick = onClearBookNotes).padding(vertical = 2.dp),
                )
            }
        }
    }
}

@Composable
private fun MiniColorDistributionBar(
    colorCounts: Map<String, Int>,
    total: Int,
) {
    if (total <= 0) return
    val pal = LocalWeReadPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(4.dp)
            .clip(RoundedCornerShape(2.dp))
            .background(pal.controlBg),
        horizontalArrangement = Arrangement.spacedBy(1.dp),
    ) {
        AnnotationColor.entries.forEach { ac ->
            val count = colorCounts[ac.wireValue] ?: 0
            if (count > 0) {
                Box(
                    modifier = Modifier
                        .weight(count.toFloat())
                        .fillMaxHeight()
                        .background(annotationColorToComposeColor(ac.wireValue)),
                )
            }
        }
    }
}

@Composable
private fun AllNotesBookIndexRow(
    group: NotesBookWorkspaceGroup,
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
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = group.bookTitle,
                color = if (selected) pal.accent else pal.primaryText,
                fontSize = 14.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = "${group.totalCount} 条" + if (group.thoughtCount > 0) " · ${group.thoughtCount} 想法" else "",
                color = pal.secondaryText,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun NotesFilterChip(
    label: String,
    dotColor: Color?,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    OmniFilterPill(
        label = label,
        selected = selected,
        surfacePalette = omniSurfacePalette(pal.isDark),
        leadingDotColor = dotColor,
        onClick = onClick,
    )
}

@Composable
private fun NotesActionPill(
    label: String,
    color: Color,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(pal.controlBg)
            .border(0.5.dp, weReadSubtleBorder(pal), RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 5.dp),
    ) {
        Text(
            text = label,
            color = color,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

@Composable
private fun DailyReviewBannerCard(
    candidate: DailyReviewCandidate,
    currentIndex: Int,
    totalCount: Int,
    onNext: () -> Unit,
    onJumpToNote: () -> Unit,
    onShareCard: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val accentBar = annotationColorToComposeColor(candidate.note.color)
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            color = pal.surface,
            shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD),
            border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, pal.accent.copy(alpha = 0.28f)),
            modifier = Modifier
                .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD))
                .clickable(onClick = onJumpToNote),
        ) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = "每日回顾",
                        color = pal.accent,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "${currentIndex + 1}/$totalCount",
                        color = pal.secondaryText,
                        fontSize = 11.sp,
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    if (totalCount > 1) {
                        Text(
                            text = "换一条",
                            color = pal.accent,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                                .background(weReadAccentSoftBg(pal))
                                .clickable(onClick = onNext)
                                .padding(horizontal = 10.dp, vertical = 3.dp),
                        )
                    }
                }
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
                            .background(accentBar),
                    )
                    Spacer(modifier = Modifier.width(10.dp))
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            text = candidate.note.quoteText,
                            color = pal.primaryText,
                            fontSize = 13.sp,
                            lineHeight = 20.sp,
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (candidate.note.noteText.isNotBlank()) {
                            Text(
                                text = "想法：${candidate.note.noteText.trim()}",
                                color = pal.secondaryText,
                                fontSize = 12.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(
                        text = "《${candidate.bookTitle}》",
                        color = pal.secondaryText,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Text(
                        text = "金句卡",
                        color = pal.accent,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier
                            .clickable(onClick = onShareCard)
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    )
                    Text(
                        text = "跳转原文",
                        color = pal.accent,
                        fontSize = 12.sp,
                        modifier = Modifier
                            .clickable(onClick = onJumpToNote)
                            .padding(horizontal = 4.dp, vertical = 2.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun NoteItemCard(
    note: HighlightNoteRecord,
    bookBadgeTitle: String?,
    onJumpToNote: (HighlightNoteRecord) -> Unit,
    onShareCard: () -> Unit,
    onCopyNote: () -> Unit,
    onEditNote: () -> Unit,
    onRequestDelete: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val barColor = annotationColorToComposeColor(note.color)
    val styleEnum = HighlightStyle.fromWireValue(note.style)
    val noteTags = remember(note.tags) { normalizeHighlightTags(note.tags) }
    var expanded by remember(note.id) { mutableStateOf(false) }
    val isLongQuote = note.quoteText.length > 120

    Surface(
        color = pal.surface,
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD),
        border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal)),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { onJumpToNote(note) }
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (!bookBadgeTitle.isNullOrBlank()) {
                Text(
                    text = "《$bookBadgeTitle》",
                    color = pal.accent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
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
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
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
                        if (styleEnum != HighlightStyle.MARKER) {
                            Spacer(modifier = Modifier.width(6.dp))
                            Text(
                                text = styleEnum.label,
                                color = barColor,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(4.dp))
                                    .background(barColor.copy(alpha = 0.14f))
                                    .padding(horizontal = 5.dp, vertical = 1.dp),
                            )
                        }
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = formatNoteTimestamp(note.updatedAt),
                            color = pal.secondaryText,
                            fontSize = 11.sp,
                        )
                    }
                    Text(
                        text = note.quoteText,
                        color = pal.primaryText,
                        fontSize = 13.sp,
                        lineHeight = 20.sp,
                        maxLines = if (expanded) Int.MAX_VALUE else 4,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (isLongQuote) {
                        Text(
                            text = if (expanded) "收起" else "展开全文",
                            color = pal.accent,
                            fontSize = 11.sp,
                            modifier = Modifier.clickable { expanded = !expanded },
                        )
                    }
                }
            }

            if (note.noteText.isNotBlank()) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(pal.controlBg)
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = "想法",
                        color = pal.accent,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Text(
                        text = note.noteText,
                        color = pal.primaryText,
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                    )
                }
            }

            if (noteTags.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    noteTags.forEach { tag ->
                        Text(
                            text = "#$tag",
                            color = pal.accent,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                                .background(weReadAccentSoftBg(pal))
                                .padding(horizontal = 8.dp, vertical = 2.dp),
                        )
                    }
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "跳转原文",
                    color = pal.accent,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clickable { onJumpToNote(note) }
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
                Text(
                    text = "金句卡",
                    color = pal.accent,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clickable(onClick = onShareCard)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
                Text(
                    text = "复制",
                    color = pal.secondaryText,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clickable(onClick = onCopyNote)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
                Text(
                    text = "编辑",
                    color = pal.secondaryText,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clickable(onClick = onEditNote)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
                Text(
                    text = "删除",
                    color = Color(0xFFD9534F),
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clickable(onClick = onRequestDelete)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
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
                    minLines = 3,
                    maxLines = 6,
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
