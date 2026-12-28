package com.omnireader.feature.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.omnireader.core.model.STATUS_GROUP_FINISHED
import com.omnireader.core.model.STATUS_GROUP_READING
import com.omnireader.core.model.STATUS_GROUP_UNREAD
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.feature.ui.persistence.BackupPreviewCounts
import com.omnireader.feature.ui.reader.EpubCoverCache
import com.omnireader.feature.ui.theme.BookMorphOrigin
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGlassBottomSheet
import com.omnireader.feature.ui.theme.OmniGlassDialog
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniMorphingPillTabs
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.SegmentedPillOption
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniGlassCardFill
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import kotlin.math.roundToInt

private const val MAX_MORPHING_FILTER_TABS = 5

@Composable
fun BookshelfFilterStrip(
    filterState: BookshelfFilterState,
    groups: List<BookGroupRecord>,
    onUpdateFilter: (BookshelfFilterState) -> Unit,
    onOpenGroupManager: () -> Unit,
    horizontalStartPadding: Dp = OmniSpacingTokens.SPACE_200,
    horizontalEndPadding: Dp = OmniSpacingTokens.SPACE_100,
) {
    val pal = LocalWeReadPalette.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    var sortFormatMenuExpanded by remember { mutableStateOf(false) }

    val statusOptions = remember {
        listOf(
            SegmentedPillOption("all", "全部"),
            SegmentedPillOption("reading", "在读"),
            SegmentedPillOption("unread", "未读"),
            SegmentedPillOption("finished", "已读完"),
        )
    }
    val allOptions = remember(statusOptions, groups) {
        statusOptions + groups.map { SegmentedPillOption("grp:${it.groupId}", it.name) }
    }
    val selectedKey = if (filterState.groupId != null) {
        "grp:${filterState.groupId}"
    } else {
        filterState.statusFilter
    }
    val useScrollableChips = allOptions.size > MAX_MORPHING_FILTER_TABS

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = horizontalStartPadding, end = horizontalEndPadding, bottom = OmniSpacingTokens.SPACE_050),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_TIGHT),
    ) {
        if (useScrollableChips) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                statusOptions.forEach { option ->
                    val active = filterState.groupId == null && filterState.statusFilter == option.key
                    FilterCapsuleChip(
                        label = option.label,
                        active = active,
                        onClick = {
                            onUpdateFilter(filterState.copy(statusFilter = option.key, groupId = null))
                        },
                    )
                }
                groups.forEach { grp ->
                    val active = filterState.groupId == grp.groupId
                    FilterCapsuleChip(
                        label = grp.name,
                        active = active,
                        onClick = {
                            onUpdateFilter(
                                if (active) filterState.copy(groupId = null)
                                else filterState.copy(statusFilter = "all", groupId = grp.groupId),
                            )
                        },
                    )
                }
            }
        } else {
            OmniMorphingPillTabs(
                options = allOptions,
                selectedKey = selectedKey,
                surfacePalette = surfacePalette,
                onSelect = { key ->
                    if (key.startsWith("grp:")) {
                        val gid = key.removePrefix("grp:")
                        onUpdateFilter(
                            if (filterState.groupId == gid) filterState.copy(groupId = null)
                            else filterState.copy(statusFilter = "all", groupId = gid),
                        )
                    } else {
                        onUpdateFilter(filterState.copy(statusFilter = key, groupId = null))
                    }
                },
                modifier = Modifier.weight(1f),
            )
        }

        val hasActiveFilterOrSort = filterState.formatFilter != "ALL" || filterState.sortBy != "recent"
        Box {
            IconButton(
                onClick = { sortFormatMenuExpanded = true },
                modifier = Modifier.size(38.dp),
            ) {
                WeReadLineIcon(
                    name = WeReadIconName.SORT,
                    contentDescription = "筛选与排序",
                    tint = if (hasActiveFilterOrSort) surfacePalette.accent else surfacePalette.inkSecondary,
                    size = 18.dp,
                    strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                )
            }
            if (hasActiveFilterOrSort) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(top = 7.dp, end = 7.dp)
                        .size(6.dp)
                        .clip(CircleShape)
                        .background(surfacePalette.accent),
                )
            }
        }
    }

    if (sortFormatMenuExpanded) {
        val canReset = filterState.viewMode != "grid" ||
            filterState.sortBy != "recent" ||
            filterState.formatFilter != "ALL"
        val sortOptions = remember {
            listOf(
                "recent" to "最近阅读",
                "added" to "最近导入",
                "title" to "按书名",
                "progress" to "阅读进度",
            )
        }
        val formatRows = remember {
            listOf(
                listOf("ALL" to "全部", "EPUB" to "EPUB", "MOBI" to "MOBI", "AZW3" to "AZW3"),
                listOf("FB2" to "FB2", "TXT" to "TXT", "PDF" to "PDF", "WEB" to "网文"),
            )
        }
        OmniGlassBottomSheet(
            onDismissRequest = { sortFormatMenuExpanded = false },
            surfacePalette = surfacePalette,
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .padding(top = 6.dp, bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "筛选与排序",
                        color = surfacePalette.inkPrimary,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "重置",
                        color = if (canReset) surfacePalette.accent else surfacePalette.inkMuted,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .clickable(enabled = canReset) {
                                onUpdateFilter(
                                    filterState.copy(
                                        viewMode = "grid",
                                        sortBy = "recent",
                                        formatFilter = "ALL",
                                    ),
                                )
                            }
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }

                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "视图方式",
                        color = surfacePalette.inkSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        val isList = filterState.viewMode == "list"
                        FilterSheetOptionCard(
                            label = "网格视图",
                            icon = WeReadIconName.VIEW_GRID,
                            selected = !isList,
                            surfacePalette = surfacePalette,
                            modifier = Modifier.weight(1f),
                            onClick = { onUpdateFilter(filterState.copy(viewMode = "grid")) },
                        )
                        FilterSheetOptionCard(
                            label = "列表视图",
                            icon = WeReadIconName.VIEW_LIST,
                            selected = isList,
                            surfacePalette = surfacePalette,
                            modifier = Modifier.weight(1f),
                            onClick = { onUpdateFilter(filterState.copy(viewMode = "list")) },
                        )
                    }
                }

                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "排序方式",
                        color = surfacePalette.inkSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        sortOptions.chunked(2).forEach { rowItems ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                rowItems.forEach { (key, label) ->
                                    FilterSheetSortCard(
                                        label = label,
                                        selected = filterState.sortBy == key,
                                        surfacePalette = surfacePalette,
                                        modifier = Modifier.weight(1f),
                                        onClick = { onUpdateFilter(filterState.copy(sortBy = key)) },
                                    )
                                }
                            }
                        }
                    }
                }

                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "格式筛选",
                        color = surfacePalette.inkSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        formatRows.forEach { rowItems ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                rowItems.forEach { (key, label) ->
                                    val active = filterState.formatFilter == key
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(36.dp)
                                            .clip(RoundedCornerShape(10.dp))
                                            .background(if (active) weReadAccentSoftBg(pal) else omniGlassCardFill(surfacePalette.isDark))
                                            .border(
                                                width = if (active) 1.2.dp else OmniShapeTokens.HAIRLINE_WIDTH,
                                                color = if (active) surfacePalette.accent else surfacePalette.inkHairline,
                                                shape = RoundedCornerShape(10.dp),
                                            )
                                            .clickable { onUpdateFilter(filterState.copy(formatFilter = key)) },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            text = label,
                                            color = if (active) surfacePalette.accent else surfacePalette.inkPrimary,
                                            fontSize = 12.sp,
                                            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                                            maxLines = 1,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                WeReadPrimaryPillButton(
                    text = "完成",
                    palette = pal,
                    onClick = { sortFormatMenuExpanded = false },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

@Composable
private fun FilterSheetOptionCard(
    label: String,
    icon: WeReadIconName,
    selected: Boolean,
    surfacePalette: com.omnireader.feature.ui.theme.OmniSurfacePalette,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Row(
        modifier = modifier
            .height(44.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(if (selected) weReadAccentSoftBg(pal) else omniGlassCardFill(surfacePalette.isDark))
            .border(
                width = if (selected) 1.2.dp else OmniShapeTokens.HAIRLINE_WIDTH,
                color = if (selected) surfacePalette.accent else surfacePalette.inkHairline,
                shape = RoundedCornerShape(12.dp),
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        WeReadLineIcon(
            name = icon,
            tint = if (selected) surfacePalette.accent else surfacePalette.inkSecondary,
            size = 16.dp,
            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
        )
        Spacer(modifier = Modifier.width(6.dp))
        Text(
            text = label,
            color = if (selected) surfacePalette.accent else surfacePalette.inkPrimary,
            fontSize = 13.sp,
            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
        )
    }
}

@Composable
private fun FilterSheetSortCard(
    label: String,
    selected: Boolean,
    surfacePalette: com.omnireader.feature.ui.theme.OmniSurfacePalette,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Row(
        modifier = modifier
            .height(42.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(if (selected) weReadAccentSoftBg(pal) else omniGlassCardFill(surfacePalette.isDark))
            .border(
                width = if (selected) 1.2.dp else OmniShapeTokens.HAIRLINE_WIDTH,
                color = if (selected) surfacePalette.accent else surfacePalette.inkHairline,
                shape = RoundedCornerShape(12.dp),
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            color = if (selected) surfacePalette.accent else surfacePalette.inkPrimary,
            fontSize = 13.sp,
            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
        )
        if (selected) {
            WeReadLineIcon(
                name = WeReadIconName.CHECK,
                tint = surfacePalette.accent,
                size = 14.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
    }
}

@Composable
private fun FilterCapsuleChip(
    label: String,
    active: Boolean,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    Box(
        modifier = Modifier
            .height(32.dp)
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
            .background(if (active) weReadAccentSoftBg(pal) else surfacePalette.paperSurface)
            .border(
                width = OmniShapeTokens.BORDER_WIDTH,
                color = if (active) surfacePalette.accent else surfacePalette.inkHairline,
                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
            )
            .omniPressable(onClick = onClick)
            .padding(horizontal = 13.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = if (active) surfacePalette.accent else surfacePalette.inkSecondary,
            fontSize = 12.sp,
            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
        )
    }
}

@Composable
internal fun BookshelfEmptyStateCard(
    hasAnyBooks: Boolean,
    searchActive: Boolean,
    onImportClick: (() -> Unit)?,
    onClearFilter: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val pal = LocalWeReadPalette.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    val title = when {
        !hasAnyBooks -> "书架还是空的"
        searchActive -> "未找到匹配的书籍"
        else -> "当前筛选下暂无书籍"
    }
    val subtitle = when {
        !hasAnyBooks -> "支持 TXT / EPUB / MOBI / AZW3 / FB2 / PDF"
        searchActive -> "换个书名或作者试试"
        else -> "切换分组或重置筛选"
    }
    OmniGroupedCard(
        surfacePalette = surfacePalette,
        modifier = modifier,
        contentPadding = PaddingValues(OmniSpacingTokens.INSET_SPACIOUS),
    ) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
        ) {
            WeReadLineIcon(
                name = WeReadIconName.BOOKSHELF,
                tint = surfacePalette.inkMuted,
                size = 32.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
            Text(
                text = title,
                color = surfacePalette.inkPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                text = subtitle,
                color = surfacePalette.inkSecondary,
                fontSize = 12.sp,
            )
            Spacer(modifier = Modifier.height(4.dp))
            if (!hasAnyBooks && onImportClick != null) {
                WeReadPrimaryPillButton(
                    text = "导入书籍",
                    palette = pal,
                    leadingIcon = WeReadIconName.PLUS,
                    onClick = onImportClick,
                )
            } else if (hasAnyBooks) {
                WeReadTonalPillButton(
                    text = "查看全部书籍",
                    palette = pal,
                    active = true,
                    onClick = onClearFilter,
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun BookshelfListRow(
    book: Book,
    durationSec: Int,
    unreadUpdateCount: Int = 0,
    selectionMode: Boolean,
    selected: Boolean,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val launchState = LocalBookMorphLaunchState.current
    val cachedBitmap = remember(book.coverUri) { EpubCoverCache.peekCoverBitmap(book.coverUri) }
    var coverBitmap by remember(book.bookId, book.coverUri) { mutableStateOf(cachedBitmap) }
    LaunchedEffect(book.coverUri) {
        if (coverBitmap != null || book.coverUri.isNullOrBlank()) return@LaunchedEffect
        coverBitmap = EpubCoverCache.loadCoverBitmap(book.coverUri)
    }

    val pct = (book.progressRatio.coerceIn(0.0, 1.0) * 100).roundToInt()
    val durMin = durationSec / 60
    val durationLabel = if (durMin >= 60) "${durMin / 60}小时${durMin % 60}分" else if (durMin > 0) "${durMin}分钟" else ""

    Surface(
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
        color = pal.surface,
        border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, if (selected) pal.accent else weReadSubtleBorder(pal)),
        modifier = Modifier
            .fillMaxWidth()
            .combinedClickable(
                onClick = {
                    if (!selectionMode) {
                        launchState?.recordLaunch(book.bookId, BookMorphOrigin.LIST)
                    }
                    onClick()
                },
                onLongClick = onLongClick,
            ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (selectionMode) {
                SelectionCircleBadge(selected = selected)
            }
    val listCoverShape = RoundedCornerShape(OmniShapeTokens.RADIUS_COVER)
    Box(
        modifier = Modifier
            .omniBookCoverSharedBounds(
                bookId = book.bookId,
                clipShape = listCoverShape,
                slotOrigin = BookMorphOrigin.LIST,
            )
            .width(46.dp)
            .aspectRatio(0.75f)
            .clip(listCoverShape)
            .border(OmniShapeTokens.HAIRLINE_WIDTH, weReadSubtleBorder(pal), listCoverShape)
            .background(Color(0xFFF3EFE6)),
        contentAlignment = Alignment.Center,
    ) {
                val bmp = coverBitmap
                if (bmp != null) {
                    Image(
                        bitmap = bmp,
                        contentDescription = book.title,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                    )
                } else {
                    Text(
                        text = book.title.take(4),
                        color = Color(0xFF4A4235),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 2,
                        modifier = Modifier.padding(4.dp),
                    )
                }
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (book.isPinned) {
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                                .background(weReadAccentSoftBg(pal))
                                .padding(horizontal = 6.dp, vertical = 1.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(2.dp),
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.PIN,
                                tint = pal.accent,
                                size = 9.dp,
                                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                            )
                            Text(
                                text = "置顶",
                                color = pal.accent,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                    }
                    Text(
                        text = book.title,
                        color = pal.primaryText,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = book.author.ifBlank { "未知作者" },
                        color = pal.secondaryText,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    Text(
                        text = book.format.name,
                        color = pal.accent,
                        fontSize = 10.sp,
                        modifier = Modifier
                            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                            .background(weReadAccentSoftBg(pal))
                            .padding(horizontal = 6.dp, vertical = 1.dp),
                    )
                    if (unreadUpdateCount > 0) {
                        Text(
                            text = "更新 $unreadUpdateCount 章",
                            color = Color.White,
                            fontSize = 10.sp,
                            modifier = Modifier
                                .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                                .background(pal.accent)
                                .padding(horizontal = 6.dp, vertical = 1.dp),
                        )
                    }
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(3.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(pal.hairline),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth(book.progressRatio.toFloat().coerceIn(0f, 1f))
                                .height(3.dp)
                                .background(pal.accent),
                        )
                    }
                    Text(
                        text = if (durationLabel.isNotEmpty()) "$pct% · $durationLabel" else "$pct%",
                        color = pal.secondaryText,
                        fontSize = 11.sp,
                    )
                }
            }
        }
    }
}

@Composable
fun SelectionCircleBadge(selected: Boolean) {
    val pal = LocalWeReadPalette.current
    Box(
        modifier = Modifier
            .size(22.dp)
            .clip(CircleShape)
            .background(if (selected) pal.accent else Color(0x99FFFFFF))
            .border(1.5.dp, if (selected) pal.accent else Color(0xFF9CA3AF), CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        if (selected) {
            WeReadLineIcon(
                name = WeReadIconName.CHECK,
                tint = Color.White,
                size = 12.dp,
                strokeWidth = 2.1.dp,
            )
        }
    }
}

@Composable
fun BookshelfMultiSelectBar(
    selectedCount: Int,
    onMoveToGroup: () -> Unit,
    onRemoveSelected: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Surface(
        color = pal.surface,
        shadowElevation = 8.dp,
        border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal)),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(horizontal = 20.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            WeReadTonalPillButton(
                text = "移入分组",
                palette = pal,
                leadingIcon = WeReadIconName.FOLDER,
                active = selectedCount > 0,
                enabled = selectedCount > 0,
                onClick = onMoveToGroup,
                modifier = Modifier.weight(1f),
            )
            WeReadPrimaryPillButton(
                text = "移出书架 ($selectedCount)",
                palette = pal,
                leadingIcon = WeReadIconName.DELETE,
                enabled = selectedCount > 0,
                fillColor = pal.danger,
                onClick = onRemoveSelected,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

@Composable
fun GroupManagerDialog(
    groups: List<BookGroupRecord>,
    onCreateGroup: (String) -> Unit,
    onRenameGroup: (String, String) -> Unit,
    onDeleteGroup: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    var newName by remember { mutableStateOf("") }
    var editingGroupId by remember { mutableStateOf<String?>(null) }
    var editingName by remember { mutableStateOf("") }

    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    val fieldColors = OutlinedTextFieldDefaults.colors(
        focusedTextColor = surfacePalette.inkPrimary,
        unfocusedTextColor = surfacePalette.inkPrimary,
        focusedContainerColor = surfacePalette.paperCanvas,
        unfocusedContainerColor = surfacePalette.paperCanvas,
        focusedBorderColor = surfacePalette.accent,
        unfocusedBorderColor = surfacePalette.inkHairline,
        cursorColor = surfacePalette.accent,
    )

    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
        modifier = Modifier
            .fillMaxWidth(0.90f)
            .imePadding(),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("书架分组管理", fontWeight = FontWeight.SemiBold, fontSize = 17.sp, color = surfacePalette.inkPrimary)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = newName,
                    onValueChange = { newName = it },
                    placeholder = { Text("新建分组名称", fontSize = 13.sp, color = pal.secondaryText) },
                    singleLine = true,
                    shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
                    colors = fieldColors,
                    modifier = Modifier.weight(1f),
                )
                WeReadTonalPillButton(
                    text = "新建",
                    palette = pal,
                    active = newName.trim().isNotEmpty(),
                    enabled = newName.trim().isNotEmpty(),
                    onClick = {
                        onCreateGroup(newName.trim())
                        newName = ""
                    },
                )
            }
            if (groups.isEmpty()) {
                Text("暂无自定义分组", color = pal.secondaryText, fontSize = 13.sp)
            } else {
                groups.forEach { g ->
                    if (editingGroupId == g.groupId) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            OutlinedTextField(
                                value = editingName,
                                onValueChange = { editingName = it },
                                singleLine = true,
                                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
                                colors = fieldColors,
                                modifier = Modifier.weight(1f),
                            )
                            WeReadTonalPillButton(
                                text = "保存",
                                palette = pal,
                                active = true,
                                onClick = {
                                    if (editingName.trim().isNotEmpty()) {
                                        onRenameGroup(g.groupId, editingName.trim())
                                    }
                                    editingGroupId = null
                                },
                            )
                        }
                    } else {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(g.name, color = pal.primaryText, fontSize = 14.sp, modifier = Modifier.weight(1f))
                            TextButton(onClick = {
                                editingGroupId = g.groupId
                                editingName = g.name
                            }) {
                                Text("重命名", color = pal.accent, fontSize = 12.sp)
                            }
                            TextButton(onClick = { onDeleteGroup(g.groupId) }) {
                                Text("删除", color = pal.danger, fontSize = 12.sp)
                            }
                        }
                    }
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                WeReadTonalPillButton(text = "完成", palette = pal, active = true, onClick = onDismiss)
            }
        }
    }
}

@Composable
fun AssignGroupsDialog(
    groups: List<BookGroupRecord>,
    onSelectGroup: (String) -> Unit,
    onCreateAndAssign: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    var quickName by remember { mutableStateOf("") }
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    val fieldColors = OutlinedTextFieldDefaults.colors(
        focusedTextColor = surfacePalette.inkPrimary,
        unfocusedTextColor = surfacePalette.inkPrimary,
        focusedContainerColor = omniGlassCardFill(surfacePalette.isDark),
        unfocusedContainerColor = omniGlassCardFill(surfacePalette.isDark),
        focusedBorderColor = surfacePalette.accent,
        unfocusedBorderColor = surfacePalette.inkHairline,
        cursorColor = surfacePalette.accent,
    )
    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
        modifier = Modifier
            .fillMaxWidth(0.90f)
            .imePadding(),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text("移入分组", fontWeight = FontWeight.SemiBold, fontSize = 17.sp, color = surfacePalette.inkPrimary)
            Text("默认分组", color = pal.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.Medium)
            val defaultStatusGroups = listOf(
                STATUS_GROUP_READING to "在读",
                STATUS_GROUP_UNREAD to "未读",
                STATUS_GROUP_FINISHED to "已读完",
            )
            defaultStatusGroups.forEach { (statusGid, statusLabel) ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .clickable { onSelectGroup(statusGid) }
                        .padding(horizontal = 10.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(statusLabel, color = pal.primaryText, fontSize = 14.sp, modifier = Modifier.weight(1f))
                    Text("移入", color = pal.accent, fontSize = 13.sp)
                }
            }
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            Text("自定义分组", color = pal.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.Medium)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = quickName,
                    onValueChange = { quickName = it },
                    placeholder = { Text("新分组名称", fontSize = 13.sp, color = pal.secondaryText) },
                    singleLine = true,
                    shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
                    colors = fieldColors,
                    modifier = Modifier.weight(1f),
                )
                WeReadTonalPillButton(
                    text = "创建并移入",
                    palette = pal,
                    active = quickName.trim().isNotEmpty(),
                    enabled = quickName.trim().isNotEmpty(),
                    onClick = {
                        onCreateAndAssign(quickName.trim())
                        quickName = ""
                    },
                )
            }
            groups.forEach { g ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .clickable { onSelectGroup(g.groupId) }
                        .padding(horizontal = 10.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(g.name, color = pal.primaryText, fontSize = 14.sp, modifier = Modifier.weight(1f))
                    Text("移入", color = pal.accent, fontSize = 13.sp)
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                TextButton(onClick = onDismiss) { Text("取消", color = pal.secondaryText) }
            }
        }
    }
}

@Composable
fun LocalBackupCard(
    preview: BackupPreviewCounts,
    busy: Boolean,
    statusMessage: String?,
    onExportBackup: () -> Unit,
    onImportBackup: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Surface(
        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CARD),
        color = pal.surface,
        border = BorderStroke(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, weReadSubtleBorder(pal)),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                WeReadLineIcon(
                    name = WeReadIconName.BACKUP,
                    tint = pal.accent,
                    size = 18.dp,
                )
                Text(
                    text = "本地备份与还原",
                    color = pal.primaryText,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                )
            }
            Text(
                text = "书籍 ${preview.books} · 分组 ${preview.groups} · 笔记 ${preview.annotations} · 统计 ${preview.sessions} · 字体 ${preview.fonts}",
                color = pal.secondaryText,
                fontSize = 12.sp,
            )
            if (!statusMessage.isNullOrBlank()) {
                Text(
                    text = statusMessage,
                    color = pal.accent,
                    fontSize = 12.sp,
                )
            }
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                WeReadPrimaryPillButton(
                    text = "导出完整备份",
                    palette = pal,
                    leadingIcon = WeReadIconName.BACKUP,
                    enabled = !busy,
                    onClick = onExportBackup,
                    modifier = Modifier.fillMaxWidth(),
                )
                WeReadTonalPillButton(
                    text = "从备份恢复",
                    palette = pal,
                    leadingIcon = WeReadIconName.REFRESH,
                    enabled = !busy,
                    onClick = onImportBackup,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

@Composable
fun LocalBackupRestoreDialog(
    preview: BackupPreviewCounts,
    busy: Boolean,
    statusMessage: String?,
    onExportBackup: () -> Unit,
    onImportBackup: () -> Unit,
    onDismiss: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
        modifier = Modifier.fillMaxWidth(0.90f),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("本地备份与还原", fontWeight = FontWeight.SemiBold, fontSize = 17.sp, color = pal.primaryText)
            LocalBackupCard(
                preview = preview,
                busy = busy,
                statusMessage = statusMessage,
                onExportBackup = onExportBackup,
                onImportBackup = onImportBackup,
            )
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                WeReadTonalPillButton(text = "关闭", palette = pal, active = true, onClick = onDismiss)
            }
        }
    }
}
