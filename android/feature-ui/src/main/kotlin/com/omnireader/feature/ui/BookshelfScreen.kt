package com.omnireader.feature.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.runtime.DisposableEffect
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.core.model.PersistedBookRecord
import com.omnireader.core.model.filterAndSortBooks
import com.omnireader.feature.ui.reader.EpubCoverCache
import com.omnireader.feature.ui.stats.formatReadingDuration
import androidx.compose.animation.core.snap
import com.omnireader.feature.ui.theme.EditorialPaperCover
import com.omnireader.feature.ui.theme.BookMorphOrigin
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGlassBottomSheet
import com.omnireader.feature.ui.theme.OmniGlassDialog
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSlidingNumber
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.OmniSurfacePalette
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPillSearchBar
import com.omnireader.feature.ui.theme.omniGlassCardFill
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

private val SPINE_CREASE_WIDTH = 3.dp
private val COVER_PROGRESS_HEIGHT = 2.5.dp

data class BookshelfOverflowMenuItemSpec(
    val id: String,
    val label: String,
    val checked: Boolean = false,
)

fun buildBookshelfOverflowMenuItems(
    sortBy: String = "recent",
): List<BookshelfOverflowMenuItemSpec> = listOf(
    BookshelfOverflowMenuItemSpec("group_manage", "分组管理"),
    BookshelfOverflowMenuItemSpec("batch_manage", "批量管理"),
    BookshelfOverflowMenuItemSpec("all_notes", "全部笔记"),
)

/**
 * Selects the hero book for the "Recently Reading" editorial card.
 * Prioritizes pinned books, then books with active reading history (`lastReadAt > 0` or `progressRatio > 0`),
 * then most recent `lastReadAt`, falling back to `books.firstOrNull()`.
 */
internal fun resolveRecentHeroBook(books: List<Book>): Book? {
    if (books.isEmpty()) return null
    return books.sortedWith(
        compareByDescending<Book> { it.isPinned }
            .thenByDescending { it.lastReadAt > 0L || it.progressRatio > 0.0 }
            .thenByDescending { it.lastReadAt },
    ).firstOrNull()
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun BookshelfHeaderBar(
    bookCount: Int,
    searchExpanded: Boolean,
    searchQuery: String,
    sortBy: String = "recent",
    transferAndOpdsEnabled: Boolean = true,
    selectionMode: Boolean = false,
    selectedCount: Int = 0,
    allSelected: Boolean = false,
    horizontalPadding: Dp = OmniSpacingTokens.SPACE_200,
    onToggleSelectAll: () -> Unit = {},
    onExitSelectionMode: () -> Unit = {},
    onEnterSelectionMode: () -> Unit = {},
    onOpenGroupManager: () -> Unit = {},
    onSelectSortBy: (String) -> Unit = {},
    onCheckOnlineUpdates: () -> Unit = {},
    onOpenAllNotes: () -> Unit = {},
    onOpenTrialHistory: () -> Unit = {},
    onOpenLanTransfer: (() -> Unit)? = null,
    onOpenOpdsCatalog: (() -> Unit)? = null,
    onToggleSearch: () -> Unit,
    onSearchQueryChange: (String) -> Unit,
    onImportClick: (() -> Unit)?,
) {
    val pal = LocalWeReadPalette.current
    val reduceMotion = LocalOmniReduceMotion.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    var addMenuExpanded by remember { mutableStateOf(false) }
    var moreExpanded by remember { mutableStateOf(false) }
    val showAddMenu = transferAndOpdsEnabled && (onOpenLanTransfer != null || onOpenOpdsCatalog != null)
    val overflowItems = remember(sortBy) {
        buildBookshelfOverflowMenuItems(
            sortBy = sortBy,
        )
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                start = horizontalPadding,
                end = horizontalPadding,
                top = OmniSpacingTokens.SPACE_100,
                bottom = OmniSpacingTokens.SPACE_050,
            ),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
    ) {
        if (selectionMode) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
                ) {
                    Text(
                        text = "已选",
                        color = surfacePalette.inkPrimary,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    OmniSlidingNumber(
                        valueText = "$selectedCount",
                        color = surfacePalette.inkPrimary,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                        reduceMotion = reduceMotion,
                    )
                    Text(
                        text = "本",
                        color = surfacePalette.inkPrimary,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    TextButton(onClick = onToggleSelectAll) {
                        Text(if (allSelected) "取消全选" else "全选", color = surfacePalette.accent, fontSize = 14.sp)
                    }
                    TextButton(onClick = onExitSelectionMode) {
                        Text("完成", color = surfacePalette.inkPrimary, fontSize = 14.sp)
                    }
                }
            }
        } else {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    verticalAlignment = Alignment.Bottom,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = "书架",
                        color = surfacePalette.inkPrimary,
                        fontSize = 26.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "$bookCount 本",
                        color = surfacePalette.inkSecondary,
                        fontSize = 12.sp,
                        modifier = Modifier.padding(bottom = 4.dp),
                    )
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = onToggleSearch) {
                        WeReadLineIcon(
                            name = if (searchExpanded) WeReadIconName.CLOSE else WeReadIconName.SEARCH,
                            contentDescription = if (searchExpanded) "关闭搜索" else "搜索书架",
                            tint = surfacePalette.inkPrimary,
                            size = 20.dp,
                            strokeWidth = 1.75.dp,
                        )
                    }
                    if (onImportClick != null || showAddMenu) {
                        IconButton(
                            onClick = {
                                if (showAddMenu) {
                                    addMenuExpanded = true
                                } else {
                                    onImportClick?.invoke()
                                }
                            },
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.PLUS,
                                contentDescription = "添加书籍",
                                tint = surfacePalette.inkPrimary,
                                size = 21.dp,
                                strokeWidth = 1.8.dp,
                            )
                        }
                    }
                    IconButton(onClick = { moreExpanded = true }) {
                        WeReadLineIcon(
                            name = WeReadIconName.MORE,
                            contentDescription = "书架管理",
                            tint = surfacePalette.inkPrimary,
                            size = 20.dp,
                            strokeWidth = 1.75.dp,
                        )
                    }
                }
            }
        }

        if (addMenuExpanded && showAddMenu) {
            OmniGlassBottomSheet(
                onDismissRequest = { addMenuExpanded = false },
                surfacePalette = surfacePalette,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp)
                        .padding(top = 6.dp, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Text(
                        text = "添加书籍",
                        color = surfacePalette.inkPrimary,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(omniGlassCardFill(surfacePalette.isDark))
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = surfacePalette.inkHairline,
                                shape = RoundedCornerShape(14.dp),
                            ),
                    ) {
                        var hasPrev = false
                        if (onImportClick != null) {
                            BookshelfSheetActionRow(
                                icon = WeReadIconName.BOOK_OPEN,
                                title = "导入本地书籍",
                                subtitle = "支持 EPUB、TXT、PDF、MOBI、AZW3、FB2",
                                surfacePalette = surfacePalette,
                                onClick = {
                                    addMenuExpanded = false
                                    onImportClick()
                                },
                            )
                            hasPrev = true
                        }
                        if (onOpenLanTransfer != null) {
                            if (hasPrev) {
                                HorizontalDivider(
                                    modifier = Modifier.padding(start = 64.dp),
                                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = surfacePalette.inkHairline,
                                )
                            }
                            BookshelfSheetActionRow(
                                icon = WeReadIconName.WIFI_TRANSFER,
                                title = "Wi-Fi 传书",
                                subtitle = "同一局域网内通过浏览器无线传书",
                                surfacePalette = surfacePalette,
                                onClick = {
                                    addMenuExpanded = false
                                    onOpenLanTransfer()
                                },
                            )
                            hasPrev = true
                        }
                        if (onOpenOpdsCatalog != null) {
                            if (hasPrev) {
                                HorizontalDivider(
                                    modifier = Modifier.padding(start = 64.dp),
                                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = surfacePalette.inkHairline,
                                )
                            }
                            BookshelfSheetActionRow(
                                icon = WeReadIconName.OPDS_CATALOG,
                                title = "OPDS 书库",
                                subtitle = "连接 Calibre 或自建在线书库下载",
                                surfacePalette = surfacePalette,
                                onClick = {
                                    addMenuExpanded = false
                                    onOpenOpdsCatalog()
                                },
                            )
                        }
                    }
                }
            }
        }

        if (moreExpanded) {
            OmniGlassBottomSheet(
                onDismissRequest = { moreExpanded = false },
                surfacePalette = surfacePalette,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp)
                        .padding(top = 6.dp, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Text(
                        text = "书架管理",
                        color = surfacePalette.inkPrimary,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(omniGlassCardFill(surfacePalette.isDark))
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = surfacePalette.inkHairline,
                                shape = RoundedCornerShape(14.dp),
                            ),
                    ) {
                        overflowItems.forEachIndexed { idx, item ->
                            val (iconName, subtitle) = when (item.id) {
                                "group_manage" -> WeReadIconName.FOLDER to "新建、重命名或整理书架自定义分组"
                                "batch_manage" -> WeReadIconName.CHECK_BOX to "多选书籍以批量移入分组或移出书架"
                                else -> WeReadIconName.HIGHLIGHT_NOTE to "汇总查看与导出全书架的划线与想法"
                            }
                            BookshelfSheetActionRow(
                                icon = iconName,
                                title = item.label,
                                subtitle = subtitle,
                                surfacePalette = surfacePalette,
                                onClick = {
                                    moreExpanded = false
                                    when (item.id) {
                                        "group_manage" -> onOpenGroupManager()
                                        "batch_manage" -> onEnterSelectionMode()
                                        "all_notes" -> onOpenAllNotes()
                                    }
                                },
                            )
                            if (idx < overflowItems.lastIndex) {
                                HorizontalDivider(
                                    modifier = Modifier.padding(start = 64.dp),
                                    thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = surfacePalette.inkHairline,
                                )
                            }
                        }
                    }
                }
            }
        }

        val searchMotionMs = OmniMotion.resolveMotionDurationMs(
            baseMs = OmniMotion.SHEET_EXIT_MS,
            reduceMotion = reduceMotion,
        )
        AnimatedVisibility(
            visible = searchExpanded,
            enter = if (searchMotionMs == 0) {
                EnterTransition.None
            } else {
                fadeIn(animationSpec = tween(searchMotionMs, easing = FastOutSlowInEasing)) +
                    expandHorizontally(
                        animationSpec = tween(searchMotionMs, easing = FastOutSlowInEasing),
                        expandFrom = Alignment.End,
                    ) +
                    expandVertically(animationSpec = tween(searchMotionMs, easing = FastOutSlowInEasing))
            },
            exit = if (searchMotionMs == 0) {
                ExitTransition.None
            } else {
                fadeOut(animationSpec = tween(searchMotionMs, easing = FastOutSlowInEasing)) +
                    shrinkHorizontally(
                        animationSpec = tween(searchMotionMs, easing = FastOutSlowInEasing),
                        shrinkTowards = Alignment.End,
                    ) +
                    shrinkVertically(animationSpec = tween(searchMotionMs, easing = FastOutSlowInEasing))
            },
        ) {
            WeReadPillSearchBar(
                query = searchQuery,
                onQueryChange = onSearchQueryChange,
                placeholder = "搜索书名或作者",
                palette = pal,
            )
        }
    }
}

@Composable
private fun BookshelfSheetActionRow(
    icon: WeReadIconName,
    title: String,
    subtitle: String,
    surfacePalette: OmniSurfacePalette,
    onClick: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(38.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(weReadAccentSoftBg(pal)),
            contentAlignment = Alignment.Center,
        ) {
            WeReadLineIcon(
                name = icon,
                tint = surfacePalette.accent,
                size = 19.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = title,
                color = surfacePalette.inkPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = surfacePalette.inkSecondary,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        WeReadLineIcon(
            name = WeReadIconName.CHEVRON_RIGHT,
            tint = surfacePalette.inkMuted,
            size = 16.dp,
            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun BookshelfPane(
    modifier: Modifier,
    books: List<Book>,
    todayDurationSec: Int = 0,
    streakDays: Int = 0,
    persistenceCoordinator: AppStatePersistenceCoordinator? = null,
    onOpenReadingStats: () -> Unit = {},
    onImportClick: (() -> Unit)?,
    onSelectBook: (Book) -> Unit,
    onSyncSingleBook: ((Book) -> Unit)? = null,
    onRegisterDialogDismiss: ((() -> Unit)?) -> Unit = {},
    filterState: BookshelfFilterState = BookshelfFilterState(),
    bookGroups: List<BookGroupRecord> = emptyList(),
    groupMemberships: Map<String, List<String>> = emptyMap(),
    bookDurationsSec: Map<String, Int> = emptyMap(),
    onUpdateFilterState: (BookshelfFilterState) -> Unit = {},
    onCreateGroup: (String) -> Unit = {},
    onCreateGroupAndAssign: ((String, List<String>) -> Unit)? = null,
    onRenameGroup: (String, String) -> Unit = { _, _ -> },
    onDeleteGroup: (String) -> Unit = {},
    onAssignBooksToGroup: (List<String>, String) -> Unit = { _, _ -> },
    unreadUpdatesByBookId: Map<String, Int> = emptyMap(),
    isRefreshingUpdates: Boolean = false,
    transferAndOpdsEnabled: Boolean = true,
    onCheckOnlineUpdates: () -> Unit = {},
    onOpenAllNotes: () -> Unit = {},
    onOpenTrialHistory: () -> Unit = {},
    onOpenLanTransfer: (() -> Unit)? = null,
    onOpenOpdsCatalog: (() -> Unit)? = null,
    onTogglePinBook: (Book) -> Unit = {},
    onUpdateBookInfo: (Book, String, String, String?, String?) -> Unit = { _, _, _, _, _ -> },
    cachedChapterCountProvider: (suspend (Book) -> Int)? = null,
    onDeleteBook: (Book) -> Unit = {},
) {
    val pal = LocalWeReadPalette.current
    val launchState = LocalBookMorphLaunchState.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    var searchExpanded by remember { mutableStateOf(false) }
    var searchQuery by remember { mutableStateOf("") }
    var actionSheetBook by remember { mutableStateOf<Book?>(null) }
    var detailsBook by remember { mutableStateOf<Book?>(null) }
    var deleteConfirmBook by remember { mutableStateOf<Book?>(null) }
    var selectionMode by remember { mutableStateOf(false) }
    var selectedBookIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var showGroupManager by remember { mutableStateOf(false) }
    var showAssignGroupDialog by remember { mutableStateOf(false) }
    var showBatchDeleteConfirm by remember { mutableStateOf(false) }

    val filteredBooks = remember(books, searchExpanded, searchQuery, filterState, groupMemberships) {
        val persisted = books.map { b ->
            PersistedBookRecord(
                bookId = b.bookId,
                sourceType = b.sourceType,
                format = b.format,
                title = b.title,
                author = b.author,
                localPath = b.localPath,
                isManagedCopy = false,
                sourceUrl = null,
                bookUrl = b.bookUrl,
                coverPath = b.coverUri,
                totalChapters = b.totalChapters,
                addedAt = b.addedAt,
                lastOpenedAt = b.lastReadAt,
                progressRatio = b.progressRatio,
                isPinned = b.isPinned,
                chapterRegexOverride = b.chapterRegexOverride,
            )
        }
        val orderedIds = filterAndSortBooks(persisted, filterState, groupMemberships).map { it.bookId }
        val byId = books.associateBy { it.bookId }
        val base = orderedIds.mapNotNull { byId[it] }
        val q = searchQuery.trim()
        if (!searchExpanded || q.isEmpty()) {
            base
        } else {
            base.filter {
                it.title.contains(q, ignoreCase = true) || it.author.contains(q, ignoreCase = true)
            }
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            onRegisterDialogDismiss(null)
        }
    }

    LaunchedEffect(
        actionSheetBook,
        detailsBook,
        deleteConfirmBook,
        selectionMode,
        showGroupManager,
        showAssignGroupDialog,
        showBatchDeleteConfirm,
    ) {
        when {
            showBatchDeleteConfirm -> onRegisterDialogDismiss { showBatchDeleteConfirm = false }
            showAssignGroupDialog -> onRegisterDialogDismiss { showAssignGroupDialog = false }
            showGroupManager -> onRegisterDialogDismiss { showGroupManager = false }
            deleteConfirmBook != null -> onRegisterDialogDismiss { deleteConfirmBook = null }
            detailsBook != null -> onRegisterDialogDismiss { detailsBook = null }
            actionSheetBook != null -> onRegisterDialogDismiss { actionSheetBook = null }
            selectionMode -> onRegisterDialogDismiss {
                selectionMode = false
                selectedBookIds = emptySet()
            }
            else -> onRegisterDialogDismiss(null)
        }
    }

    deleteConfirmBook?.let { target ->
        OmniGlassDialog(
            onDismissRequest = { deleteConfirmBook = null },
            surfacePalette = surfacePalette,
            modifier = Modifier
                .fillMaxWidth(0.86f)
                .padding(vertical = 8.dp),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("移出书架", fontWeight = FontWeight.SemiBold, fontSize = 17.sp, color = surfacePalette.inkPrimary)
                Text("移出《${target.title}》并清除进度与笔记？", fontSize = 14.sp, color = surfacePalette.inkSecondary)
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                ) {
                    TextButton(onClick = { deleteConfirmBook = null }) {
                        Text("取消", color = surfacePalette.inkSecondary)
                    }
                    TextButton(onClick = {
                        deleteConfirmBook = null
                        onDeleteBook(target)
                    }) {
                        Text("移除", color = surfacePalette.danger)
                    }
                }
            }
        }
    }

    detailsBook?.let { target ->
        BookshelfDetailsDialog(
            target = target,
            surfacePalette = surfacePalette,
            persistenceCoordinator = persistenceCoordinator,
            cachedChapterCountProvider = cachedChapterCountProvider,
            onSave = { newTitle, newAuthor, newCoverUri, newChapterRegex ->
                onUpdateBookInfo(target, newTitle, newAuthor, newCoverUri, newChapterRegex)
                detailsBook = null
            },
            onDismiss = { detailsBook = null },
        )
    }

    if (showGroupManager) {
        GroupManagerDialog(
            groups = bookGroups,
            onCreateGroup = onCreateGroup,
            onRenameGroup = onRenameGroup,
            onDeleteGroup = onDeleteGroup,
            onDismiss = { showGroupManager = false },
        )
    }

    if (showAssignGroupDialog) {
        AssignGroupsDialog(
            groups = bookGroups,
            onSelectGroup = { gid ->
                onAssignBooksToGroup(selectedBookIds.toList(), gid)
                showAssignGroupDialog = false
                selectionMode = false
                selectedBookIds = emptySet()
            },
            onCreateAndAssign = { name ->
                val targets = selectedBookIds.toList()
                if (onCreateGroupAndAssign != null) {
                    onCreateGroupAndAssign(name, targets)
                } else {
                    onCreateGroup(name)
                }
                showAssignGroupDialog = false
                selectionMode = false
                selectedBookIds = emptySet()
            },
            onDismiss = { showAssignGroupDialog = false },
        )
    }

    if (showBatchDeleteConfirm) {
        OmniGlassDialog(
            onDismissRequest = { showBatchDeleteConfirm = false },
            surfacePalette = surfacePalette,
            modifier = Modifier
                .fillMaxWidth(0.86f)
                .padding(vertical = 8.dp),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("批量移出书架", fontWeight = FontWeight.SemiBold, fontSize = 17.sp, color = surfacePalette.inkPrimary)
                Text("移出选中的 ${selectedBookIds.size} 本书并清除进度与笔记？", fontSize = 14.sp, color = surfacePalette.inkSecondary)
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                ) {
                    TextButton(onClick = { showBatchDeleteConfirm = false }) {
                        Text("取消", color = surfacePalette.inkSecondary)
                    }
                    TextButton(onClick = {
                        val targets = books.filter { it.bookId in selectedBookIds }
                        showBatchDeleteConfirm = false
                        selectionMode = false
                        selectedBookIds = emptySet()
                        targets.forEach(onDeleteBook)
                    }) {
                        Text("移除", color = surfacePalette.danger)
                    }
                }
            }
        }
    }

    val screenWidthDp = LocalConfiguration.current.screenWidthDp.toFloat()
    val contentWidthDp = remember(screenWidthDp) {
        if (screenWidthDp >= 600f) (screenWidthDp - 76f).coerceAtLeast(320f) else screenWidthDp
    }
    val layoutSpec = remember(contentWidthDp) { resolveOmniLayoutSpec(contentWidthDp) }
    val pageMargin = layoutSpec.pageMarginDp.dp
    val gutter = layoutSpec.gutterDp.dp

    val reduceMotion = LocalOmniReduceMotion.current
    var refreshPulseTrigger by remember { mutableStateOf(0) }
    var refreshPulseActive by remember { mutableStateOf(false) }
    LaunchedEffect(refreshPulseTrigger, reduceMotion) {
        if (refreshPulseTrigger <= 0) return@LaunchedEffect
        if (reduceMotion) {
            refreshPulseActive = false
            return@LaunchedEffect
        }
        refreshPulseActive = true
        kotlinx.coroutines.delay(160L)
        refreshPulseActive = false
    }
    val refreshContentAlpha by animateFloatAsState(
        targetValue = if (refreshPulseActive) 0.52f else 1f,
        animationSpec = if (reduceMotion) {
            snap()
        } else {
            tween(
                durationMillis = if (refreshPulseActive) 150 else 220,
                easing = FastOutSlowInEasing,
            )
        },
        label = "bookshelfRefreshAlpha",
    )
    val refreshContentScale by animateFloatAsState(
        targetValue = if (refreshPulseActive) 0.985f else 1f,
        animationSpec = if (reduceMotion) {
            snap()
        } else {
            tween(
                durationMillis = if (refreshPulseActive) 150 else 220,
                easing = FastOutSlowInEasing,
            )
        },
        label = "bookshelfRefreshScale",
    )

    // Avoid BoxWithConstraints (SubcomposeLayout) inside SharedTransitionLayout so Compose
    // LookaheadScope propagates sharedBounds target coordinates cleanly to BookCard covers.
    Box(modifier = modifier.background(surfacePalette.paperCanvas)) {

        Column(modifier = Modifier.fillMaxSize()) {
            BookshelfHeaderBar(
                bookCount = books.size,
                searchExpanded = searchExpanded,
                searchQuery = searchQuery,
                sortBy = filterState.sortBy,
                transferAndOpdsEnabled = transferAndOpdsEnabled,
                selectionMode = selectionMode,
                selectedCount = selectedBookIds.size,
                allSelected = filteredBooks.isNotEmpty() && filteredBooks.all { it.bookId in selectedBookIds },
                horizontalPadding = pageMargin,
                onToggleSelectAll = {
                    selectedBookIds = if (filteredBooks.all { it.bookId in selectedBookIds }) {
                        emptySet()
                    } else {
                        filteredBooks.map { it.bookId }.toSet()
                    }
                },
                onExitSelectionMode = {
                    selectionMode = false
                    selectedBookIds = emptySet()
                },
                onEnterSelectionMode = {
                    selectionMode = true
                    selectedBookIds = emptySet()
                },
                onOpenGroupManager = { showGroupManager = true },
                onSelectSortBy = { nextSort ->
                    onUpdateFilterState(filterState.copy(sortBy = nextSort))
                },
                onCheckOnlineUpdates = onCheckOnlineUpdates,
                onOpenAllNotes = onOpenAllNotes,
                onOpenTrialHistory = onOpenTrialHistory,
                onOpenLanTransfer = onOpenLanTransfer,
                onOpenOpdsCatalog = onOpenOpdsCatalog,
                onToggleSearch = {
                    searchExpanded = !searchExpanded
                    if (!searchExpanded) searchQuery = ""
                },
                onSearchQueryChange = { searchQuery = it },
                onImportClick = onImportClick,
            )
            if (!selectionMode) {
                BookshelfFilterStrip(
                    filterState = filterState,
                    groups = bookGroups,
                    onUpdateFilter = onUpdateFilterState,
                    onOpenGroupManager = { showGroupManager = true },
                    horizontalStartPadding = pageMargin,
                    horizontalEndPadding = (pageMargin - 8.dp).coerceAtLeast(4.dp),
                )
            }
            PullToRefreshBox(
                isRefreshing = refreshPulseActive,
                onRefresh = {
                    refreshPulseTrigger++
                },
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .clipToBounds(),
            ) {
                val clearFilterAction = {
                    searchQuery = ""
                    searchExpanded = false
                    onUpdateFilterState(
                        filterState.copy(statusFilter = "all", groupId = null, formatFilter = "ALL"),
                    )
                }

                if (filterState.viewMode == "list") {
                    LazyColumn(
                        contentPadding = PaddingValues(
                            start = pageMargin,
                            end = pageMargin,
                            top = OmniSpacingTokens.SPACE_050,
                            bottom = OmniSpacingTokens.STACK_SECTION,
                        ),
                        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
                        modifier = Modifier
                            .fillMaxSize()
                            .graphicsLayer {
                                alpha = refreshContentAlpha
                                scaleX = refreshContentScale
                                scaleY = refreshContentScale
                            },
                    ) {
                        if (filteredBooks.isEmpty()) {
                            item(key = "bookshelf_empty", contentType = "bookshelf_empty") {
                                BookshelfEmptyStateCard(
                                    hasAnyBooks = books.isNotEmpty(),
                                    searchActive = searchExpanded && searchQuery.isNotBlank(),
                                    onImportClick = onImportClick,
                                    onClearFilter = clearFilterAction,
                                )
                            }
                        } else {
                            items(filteredBooks, key = { it.bookId }, contentType = { "bookshelf_list_row" }) { book ->
                                val isSelected = book.bookId in selectedBookIds
                                BookshelfListRow(
                                    book = book,
                                    durationSec = bookDurationsSec[book.bookId] ?: 0,
                                    unreadUpdateCount = unreadUpdatesByBookId[book.bookId] ?: 0,
                                    selectionMode = selectionMode,
                                    selected = isSelected,
                                    onClick = {
                                        if (selectionMode) {
                                            selectedBookIds = if (isSelected) selectedBookIds - book.bookId else selectedBookIds + book.bookId
                                        } else {
                                            onSelectBook(book)
                                        }
                                    },
                                    onLongClick = {
                                        if (!selectionMode) {
                                            actionSheetBook = book
                                        }
                                    },
                                )
                            }
                        }
                    }
                } else {
                    val cols = layoutSpec.bookshelfColumns
                    LazyVerticalGrid(
                        columns = GridCells.Fixed(cols),
                        contentPadding = PaddingValues(
                            start = pageMargin,
                            end = pageMargin,
                            top = OmniSpacingTokens.SPACE_050,
                            bottom = OmniSpacingTokens.STACK_SECTION,
                        ),
                        horizontalArrangement = Arrangement.spacedBy(gutter),
                        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_200),
                        modifier = Modifier
                            .fillMaxSize()
                            .graphicsLayer {
                                alpha = refreshContentAlpha
                                scaleX = refreshContentScale
                                scaleY = refreshContentScale
                            },
                    ) {
                        if (filteredBooks.isEmpty()) {
                            item(
                                key = "bookshelf_empty",
                                contentType = "bookshelf_empty",
                                span = { GridItemSpan(maxLineSpan) },
                            ) {
                                BookshelfEmptyStateCard(
                                    hasAnyBooks = books.isNotEmpty(),
                                    searchActive = searchExpanded && searchQuery.isNotBlank(),
                                    onImportClick = onImportClick,
                                    onClearFilter = clearFilterAction,
                                )
                            }
                        } else {
                            items(filteredBooks, key = { it.bookId }, contentType = { "bookshelf_grid_card" }) { book ->
                                val isSelected = book.bookId in selectedBookIds
                                BookCard(
                                    book = book,
                                    unreadUpdateCount = unreadUpdatesByBookId[book.bookId] ?: 0,
                                    selectionMode = selectionMode,
                                    selected = isSelected,
                                    onClick = {
                                        if (selectionMode) {
                                            selectedBookIds = if (isSelected) selectedBookIds - book.bookId else selectedBookIds + book.bookId
                                        } else {
                                            onSelectBook(book)
                                        }
                                    },
                                    onOpenActionSheet = { actionSheetBook = book },
                                )
                            }
                        }
                    }
                }
            }
            if (selectionMode) {
                BookshelfMultiSelectBar(
                    selectedCount = selectedBookIds.size,
                    onMoveToGroup = { showAssignGroupDialog = true },
                    onRemoveSelected = { showBatchDeleteConfirm = true },
                )
            }
        }

        actionSheetBook?.let { target ->
            BookActionSheetOverlay(
                target = target,
                surfacePalette = surfacePalette,
                hasSingleSync = onSyncSingleBook != null,
                onDismiss = { actionSheetBook = null },
                onDetails = {
                    actionSheetBook = null
                    detailsBook = target
                },
                onTogglePin = {
                    actionSheetBook = null
                    onTogglePinBook(target)
                },
                onSyncSingle = {
                    actionSheetBook = null
                    onSyncSingleBook?.invoke(target)
                },
                onMoveToGroup = {
                    actionSheetBook = null
                    selectedBookIds = setOf(target.bookId)
                    showAssignGroupDialog = true
                },
                onBatchManage = {
                    actionSheetBook = null
                    selectionMode = true
                    selectedBookIds = setOf(target.bookId)
                },
                onDelete = {
                    actionSheetBook = null
                    deleteConfirmBook = target
                },
            )
        }
    }
}

@Composable
private fun SpineCreaseOverlay(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .width(SPINE_CREASE_WIDTH)
            .fillMaxHeight()
            .background(
                Brush.horizontalGradient(
                    colors = listOf(
                        Color(0x28000000),
                        Color(0x10FFFFFF),
                        Color.Transparent,
                    ),
                ),
            ),
    )
}

@Composable
private fun BookshelfDetailsDialog(
    target: Book,
    surfacePalette: OmniSurfacePalette,
    persistenceCoordinator: AppStatePersistenceCoordinator?,
    cachedChapterCountProvider: (suspend (Book) -> Int)?,
    onSave: (String, String, String?, String?) -> Unit,
    onDismiss: () -> Unit,
) {
    val pct = (target.progressRatio * 100).roundToInt().coerceIn(0, 100)
    var bookReadSec by remember(target.bookId) { mutableStateOf(0) }
    var bookmarkCount by remember(target.bookId) { mutableStateOf(0) }
    var noteCount by remember(target.bookId) { mutableStateOf(0) }
    var cachedChapterCount by remember(target.bookId) { mutableStateOf(0) }
    var editTitle by remember(target.bookId) { mutableStateOf(target.title) }
    var editAuthor by remember(target.bookId) { mutableStateOf(target.author) }
    var editCoverUri by remember(target.bookId) { mutableStateOf(target.coverUri.orEmpty()) }
    var editChapterRegex by remember(target.bookId) { mutableStateOf(target.chapterRegexOverride.orEmpty()) }
    var titleError by remember(target.bookId) { mutableStateOf(false) }
    var regexError by remember(target.bookId) { mutableStateOf(false) }

    LaunchedEffect(target.bookId, persistenceCoordinator) {
        if (persistenceCoordinator != null) {
            val sec = withContext(Dispatchers.IO) {
                persistenceCoordinator.getBookTotalReadingSec(target.bookId, target.partialHash.orEmpty())
            }
            val bms = withContext(Dispatchers.IO) {
                persistenceCoordinator.loadBookmarks(target.bookId).size
            }
            val hls = withContext(Dispatchers.IO) {
                persistenceCoordinator.loadHighlights(target.bookId).size
            }
            bookReadSec = sec
            bookmarkCount = bms
            noteCount = hls
        }
        if (target.format == BookFormat.WEB && cachedChapterCountProvider != null) {
            cachedChapterCount = runCatching { cachedChapterCountProvider(target) }.getOrDefault(0)
        }
    }
    val lastReadLabel = remember(target.lastReadAt) {
        if (target.lastReadAt <= 0L) "暂无"
        else SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault()).format(Date(target.lastReadAt))
    }
    val sourceOrPathLabel = remember(target.bookId, target.bookUrl, target.localPath) {
        val localPath = target.localPath
        when {
            target.format == BookFormat.WEB -> target.bookUrl ?: "远程来源"
            !localPath.isNullOrBlank() -> localPath
            else -> "本地存储"
        }
    }
    val sizeOrCacheLabel = remember(target.format, target.fileSize, target.totalChapters, cachedChapterCount) {
        if (target.format == BookFormat.WEB) {
            "已缓存 $cachedChapterCount / ${target.totalChapters} 章"
        } else {
            val bytes = target.fileSize ?: 0L
            when {
                bytes <= 0L -> "未知大小"
                bytes < 1024L -> "${bytes} B"
                bytes < 1024L * 1024L -> "${String.format(Locale.getDefault(), "%.1f", bytes / 1024.0)} KB"
                else -> "${String.format(Locale.getDefault(), "%.2f", bytes / (1024.0 * 1024.0))} MB"
            }
        }
    }
    val fieldColors = OutlinedTextFieldDefaults.colors(
        focusedTextColor = surfacePalette.inkPrimary,
        unfocusedTextColor = surfacePalette.inkPrimary,
        focusedContainerColor = surfacePalette.paperCanvas,
        unfocusedContainerColor = surfacePalette.paperCanvas,
        focusedBorderColor = surfacePalette.accent,
        unfocusedBorderColor = surfacePalette.inkHairline,
        cursorColor = surfacePalette.accent,
    )

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
        containerColor = surfacePalette.paperSurface,
        titleContentColor = surfacePalette.inkPrimary,
        textContentColor = surfacePalette.inkPrimary,
        title = { Text("书籍信息与详情", fontWeight = FontWeight.SemiBold, fontSize = 17.sp) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    value = editTitle,
                    onValueChange = {
                        editTitle = it
                        if (titleError && it.trim().isNotEmpty()) titleError = false
                    },
                    label = { Text("书名") },
                    isError = titleError,
                    singleLine = true,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                    colors = fieldColors,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (titleError) {
                    Text("书名不能为空", fontSize = 11.sp, color = surfacePalette.danger)
                }
                OutlinedTextField(
                    value = editAuthor,
                    onValueChange = { editAuthor = it },
                    label = { Text("作者") },
                    singleLine = true,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                    colors = fieldColors,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = editCoverUri,
                    onValueChange = { editCoverUri = it },
                    label = { Text("封面地址（留空默认）") },
                    singleLine = true,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                    colors = fieldColors,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (target.format == BookFormat.TXT) {
                    OutlinedTextField(
                        value = editChapterRegex,
                        onValueChange = {
                            editChapterRegex = it
                            if (regexError) regexError = false
                        },
                        label = { Text("自定义分章规则（留空默认）") },
                        isError = regexError,
                        singleLine = true,
                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                        colors = fieldColors,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (regexError) {
                        Text("分章规则语法无效或复杂度过高", fontSize = 11.sp, color = surfacePalette.danger)
                    }
                }
                Text("格式：${target.format.name} · $sizeOrCacheLabel", fontSize = 12.sp, color = surfacePalette.inkPrimary)
                Text(
                    text = if (target.format == BookFormat.WEB) "来源地址：$sourceOrPathLabel" else "存储路径：$sourceOrPathLabel",
                    fontSize = 12.sp,
                    color = surfacePalette.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Text("阅读进度：已读 $pct% · 累计 ${formatReadingDuration(bookReadSec)}", fontSize = 12.sp, color = surfacePalette.accent)
                Text(
                    "书签与标注：$bookmarkCount 条书签 · $noteCount 条划线 · 最近阅读 $lastReadLabel",
                    fontSize = 11.sp,
                    color = surfacePalette.inkSecondary,
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val trimmedTitle = editTitle.trim()
                    if (trimmedTitle.isEmpty()) {
                        titleError = true
                        return@TextButton
                    }
                    val rawRegex = editChapterRegex.trim()
                    val safeRegex = if (rawRegex.isEmpty()) {
                        null
                    } else {
                        com.omnireader.core.model.validateCustomChapterRegex(rawRegex) ?: run {
                            regexError = true
                            return@TextButton
                        }
                    }
                    val trimmedAuthor = editAuthor.trim().ifBlank { "未知作者" }
                    val trimmedCover = editCoverUri.trim().ifEmpty { null }
                    onSave(trimmedTitle, trimmedAuthor, trimmedCover, safeRegex)
                },
            ) {
                Text("保存", color = surfacePalette.accent, fontWeight = FontWeight.Medium)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = surfacePalette.inkSecondary)
            }
        },
    )
}

@Composable
private fun BookActionSheetOverlay(
    target: Book,
    surfacePalette: OmniSurfacePalette,
    hasSingleSync: Boolean,
    onDismiss: () -> Unit,
    onDetails: () -> Unit,
    onTogglePin: () -> Unit,
    onSyncSingle: () -> Unit,
    onMoveToGroup: () -> Unit,
    onBatchManage: () -> Unit,
    onDelete: () -> Unit,
) {
    val sheetPalette = remember(surfacePalette) { surfacePalette.toWeReadPalette() }
    OmniGlassBottomSheet(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePalette,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 8.dp),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = target.title,
                    color = surfacePalette.inkPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Text(
                    text = target.format.name,
                    color = surfacePalette.accent,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier
                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                        .background(surfacePalette.accent.copy(alpha = 0.12f))
                        .padding(horizontal = 7.dp, vertical = 2.dp),
                )
            }
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            BookActionSheetRow(label = "书籍详情与编辑", color = surfacePalette.inkPrimary, onClick = onDetails)
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            BookActionSheetRow(
                label = if (target.isPinned) "取消置顶" else "置顶本书",
                color = surfacePalette.accent,
                onClick = onTogglePin,
            )
            if (hasSingleSync) {
                HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
                BookActionSheetRow(label = "同步本书进度", color = surfacePalette.accent, onClick = onSyncSingle)
            }
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            BookActionSheetRow(label = "移入分组", color = surfacePalette.inkPrimary, onClick = onMoveToGroup)
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            BookActionSheetRow(label = "批量管理", color = surfacePalette.inkPrimary, onClick = onBatchManage)
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            BookActionSheetRow(label = "移出书架", color = surfacePalette.danger, onClick = onDelete)
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePalette.inkHairline)
            BookActionSheetRow(label = "取消", color = surfacePalette.inkSecondary, onClick = onDismiss)
        }
    }
}

@Composable
internal fun BookActionSheetRow(
    label: String,
    color: Color,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 15.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = color,
            fontSize = 15.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

internal fun formatHumanReadableProgress(book: Book): String {
    val pct = (book.progressRatio * 100).toInt().coerceIn(0, 100)
    val loc = book.currentLocator
    val chapterIdx = loc?.chapterIndex
    val pageIdx = loc?.pageIndex
    val chapterPart = when {
        !loc?.chapterTitle.isNullOrBlank() -> loc?.chapterTitle
        chapterIdx != null -> "第 ${chapterIdx + 1} 章"
        pageIdx != null -> "第 ${pageIdx + 1} 页"
        else -> null
    }
    if (pct <= 0 && chapterPart == null) {
        return "尚未开始阅读"
    }
    return if (chapterPart != null) {
        "已读 $pct% · $chapterPart"
    } else {
        "已读 $pct%"
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun BookCard(
    book: Book,
    unreadUpdateCount: Int = 0,
    selectionMode: Boolean = false,
    selected: Boolean = false,
    onClick: () -> Unit,
    onOpenActionSheet: () -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val launchState = LocalBookMorphLaunchState.current
    val surfacePalette = remember(pal.isDark) { omniSurfacePalette(pal.isDark) }
    val cachedBitmap = remember(book.coverUri) { EpubCoverCache.peekCoverBitmap(book.coverUri) }
    var coverBitmap by remember(book.bookId, book.coverUri) { mutableStateOf(cachedBitmap) }
    var decodedAsynchronously by remember(book.bookId, book.coverUri) { mutableStateOf(false) }

    LaunchedEffect(book.coverUri) {
        if (coverBitmap != null || book.coverUri.isNullOrBlank()) return@LaunchedEffect
        val loaded = EpubCoverCache.loadCoverBitmap(book.coverUri)
        if (loaded != null) {
            decodedAsynchronously = true
            coverBitmap = loaded
        }
    }

    val reduceMotion = LocalOmniReduceMotion.current
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = OmniMotion.resolvePressScale(pressed = isPressed, reduceMotion = reduceMotion),
        animationSpec = if (reduceMotion) {
            snap()
        } else {
            spring(
                dampingRatio = OmniMotion.PRESS_SPRING_DAMPING,
                stiffness = OmniMotion.PRESS_SPRING_STIFFNESS,
            )
        },
        label = "bookCardPressScale",
    )
    val coverShape = RoundedCornerShape(OmniShapeTokens.RADIUS_COVER)
    val pct = (book.progressRatio * 100).roundToInt().coerceIn(0, 100)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .combinedClickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = {
                    if (!selectionMode) {
                        launchState?.recordLaunch(book.bookId, BookMorphOrigin.GRID)
                    }
                    onClick()
                },
                onLongClick = onOpenActionSheet,
            ),
    ) {
        Box(
            modifier = Modifier
                .omniBookCoverSharedBounds(
                    bookId = book.bookId,
                    clipShape = coverShape,
                    slotOrigin = BookMorphOrigin.GRID,
                )
                .fillMaxWidth()
                .aspectRatio(0.75f)
                .shadow(elevation = 2.dp, shape = coverShape, clip = false)
                .clip(coverShape)
                .border(OmniShapeTokens.HAIRLINE_WIDTH, surfacePalette.inkHairline, coverShape)
                .background(surfacePalette.paperSurface),
        ) {
            EditorialPaperCover(
                bookId = book.bookId,
                title = book.title,
                author = book.author,
                formatBadge = book.format.name,
                modifier = Modifier.fillMaxSize(),
            )
            val loadedBmp = coverBitmap
            val coverAlpha by animateFloatAsState(
                targetValue = if (loadedBmp != null) 1f else 0f,
                animationSpec = if (reduceMotion || !decodedAsynchronously) {
                    snap()
                } else {
                    tween(durationMillis = OmniMotion.MICRO_MS)
                },
                label = "bookCoverAlpha",
            )
            if (loadedBmp != null) {
                Image(
                    bitmap = loadedBmp,
                    contentDescription = book.title,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { alpha = coverAlpha },
                )
            }

            SpineCreaseOverlay(modifier = Modifier.align(Alignment.CenterStart))

            if (book.isPinned && !selectionMode) {
                Row(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(5.dp)
                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                        .background(Color(0xCC1C1E22))
                        .padding(horizontal = 5.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.PIN,
                        tint = Color.White,
                        size = 8.dp,
                        strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                    )
                    Text(
                        text = "置顶",
                        color = Color.White,
                        fontSize = 8.5.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                    )
                }
            }

            if (selectionMode) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp),
                ) {
                    SelectionCircleBadge(selected = selected)
                }
            }

            if (book.progressRatio > 0.0) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .height(COVER_PROGRESS_HEIGHT)
                        .background(Color(0x33000000)),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(book.progressRatio.toFloat().coerceIn(0f, 1f))
                            .fillMaxHeight()
                            .background(surfacePalette.accent),
                    )
                }
            }
        }

        Spacer(modifier = Modifier.height(7.dp))
        Text(
            text = book.title,
            color = surfacePalette.inkPrimary,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            lineHeight = 17.sp,
            maxLines = 2,
            minLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        Spacer(modifier = Modifier.height(2.dp))
        Text(
            text = if (pct > 0) "已读 $pct%" else "未读",
            color = surfacePalette.inkSecondary,
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}
