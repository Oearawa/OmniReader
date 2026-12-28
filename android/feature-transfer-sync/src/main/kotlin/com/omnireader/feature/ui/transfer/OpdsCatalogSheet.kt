package com.omnireader.feature.ui.transfer

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.omnireader.core.model.Book
import com.omnireader.core.model.OpdsAcquisitionLink
import com.omnireader.core.model.OpdsCatalogConfig
import com.omnireader.core.model.OpdsCatalogDao
import com.omnireader.core.model.OpdsEntry
import com.omnireader.core.model.OpdsFeed
import com.omnireader.feature.ui.reader.EpubCoverCache
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGlassDialog
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniListSkeleton
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

@Composable
fun OpdsCatalogSheet(
    catalogDao: OpdsCatalogDao,
    existingBooksProvider: suspend () -> List<Book>,
    onBookImported: suspend (Book, Boolean) -> Unit,
    onOpenBook: (Book) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val glassStyle = remember(pal.isDark) {
        resolveReaderGlassStyle(if (pal.isDark) "#1B1C20" else "#FCFBFA", pal.isDark)
    }
    val scope = rememberCoroutineScope()
    val service = remember { OpdsCatalogService() }

    var catalogs by remember { mutableStateOf<List<OpdsCatalogConfig>>(emptyList()) }
    var editingCatalog by remember { mutableStateOf<OpdsCatalogConfig?>(null) }
    var showAddDialog by remember { mutableStateOf(false) }

    var activeCatalog by remember { mutableStateOf<OpdsCatalogConfig?>(null) }
    var feedStack by remember { mutableStateOf<List<OpdsFeed>>(emptyList()) }
    var loadingFeed by remember { mutableStateOf(false) }
    var feedError by remember { mutableStateOf<String?>(null) }
    var searchQuery by remember { mutableStateOf("") }

    var downloadingKeys by remember { mutableStateOf<Set<String>>(emptySet()) }
    var importedBooksByEntryId by remember { mutableStateOf<Map<String, Book>>(emptyMap()) }
    var statusBanner by remember { mutableStateOf<String?>(null) }
    var feedJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    var feedRequestGen by remember { mutableStateOf(0) }

    suspend fun reloadCatalogs() {
        catalogs = catalogDao.listAll()
    }

    LaunchedEffect(Unit) {
        reloadCatalogs()
    }

    fun openFeedUrl(catalog: OpdsCatalogConfig, url: String, pushToStack: Boolean) {
        feedJob?.cancel()
        val gen = ++feedRequestGen
        feedJob = scope.launch {
            loadingFeed = true
            feedError = null
            when (val res = service.fetchFeed(catalog, url)) {
                is OpdsFeedLoadResult.Success -> {
                    if (gen != feedRequestGen) return@launch
                    feedStack = if (pushToStack) feedStack + res.feed else listOf(res.feed)
                }
                is OpdsFeedLoadResult.Failure -> {
                    if (gen != feedRequestGen) return@launch
                    feedError = res.message
                }
            }
            if (gen == feedRequestGen) {
                loadingFeed = false
            }
        }
    }

    fun appendNextPage(catalog: OpdsCatalogConfig, nextUrl: String) {
        feedJob?.cancel()
        val gen = ++feedRequestGen
        feedJob = scope.launch {
            loadingFeed = true
            feedError = null
            when (val res = service.fetchFeed(catalog, nextUrl)) {
                is OpdsFeedLoadResult.Success -> {
                    if (gen != feedRequestGen) return@launch
                    val cur = feedStack.lastOrNull()
                    if (cur != null) {
                        val existingIds = cur.entries.mapTo(HashSet()) { "${it.id}_${it.title}" }
                        val dedupedNew = res.feed.entries.filter { existingIds.add("${it.id}_${it.title}") }
                        val merged = cur.copy(
                            nextPageUrl = res.feed.nextPageUrl,
                            entries = cur.entries + dedupedNew,
                        )
                        feedStack = feedStack.dropLast(1) + merged
                    }
                }
                is OpdsFeedLoadResult.Failure -> {
                    if (gen != feedRequestGen) return@launch
                    feedError = res.message
                }
            }
            if (gen == feedRequestGen) {
                loadingFeed = false
            }
        }
    }

    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePal,
        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_SHEET),
        modifier = Modifier
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .fillMaxWidth(0.95f)
            .fillMaxHeight(0.88f)
            .widthIn(max = 680.dp),
    ) {
            Column(
                modifier = Modifier
                    .fillMaxSize(),
            ) {
                // Top Bar
                Surface(color = surfacePal.paperSurface, modifier = Modifier.fillMaxWidth()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.weight(1f),
                        ) {
                            if (activeCatalog != null) {
                                IconButton(
                                    onClick = {
                                        if (feedStack.size > 1) {
                                            feedStack = feedStack.dropLast(1)
                                            feedError = null
                                        } else {
                                            activeCatalog = null
                                            feedStack = emptyList()
                                            feedError = null
                                            searchQuery = ""
                                        }
                                    },
                                    modifier = Modifier.size(32.dp),
                                ) {
                                    WeReadLineIcon(
                                        name = WeReadIconName.BACK,
                                        tint = surfacePal.inkPrimary,
                                        size = 18.dp,
                                        contentDescription = "返回上一级",
                                    )
                                }
                            } else {
                                WeReadLineIcon(
                                    name = WeReadIconName.OPDS_CATALOG,
                                    tint = surfacePal.accent,
                                    size = 20.dp,
                                )
                            }
                            val currentActiveCatalog = activeCatalog
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = if (currentActiveCatalog == null) {
                                        "OPDS 书库"
                                    } else {
                                        feedStack.lastOrNull()?.title ?: currentActiveCatalog.name
                                    },
                                    color = surfacePal.inkPrimary,
                                    fontSize = 17.sp,
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                if (currentActiveCatalog != null) {
                                    Text(
                                        text = currentActiveCatalog.name,
                                        color = surfacePal.inkSecondary,
                                        fontSize = 11.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                        }

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            if (activeCatalog == null) {
                                WeReadPrimaryPillButton(
                                    text = "添加书库",
                                    palette = pal,
                                    leadingIcon = WeReadIconName.PLUS,
                                    onClick = {
                                        editingCatalog = null
                                        showAddDialog = true
                                    },
                                )
                            }
                            IconButton(onClick = onDismiss, modifier = Modifier.size(32.dp)) {
                                WeReadLineIcon(
                                    name = WeReadIconName.CLOSE,
                                    tint = surfacePal.inkSecondary,
                                    size = 18.dp,
                                    contentDescription = "关闭",
                                )
                            }
                        }
                    }
                }
                HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = surfacePal.inkHairline)

                val bannerText = statusBanner
                if (!bannerText.isNullOrBlank()) {
                    Text(
                        text = bannerText,
                        color = surfacePal.accent,
                        fontSize = 12.sp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(weReadAccentSoftBg(pal))
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                }

                val currentCatalog = activeCatalog
                if (currentCatalog == null) {
                    // Catalog List View
                    if (catalogs.isEmpty()) {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(28.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                Text("暂无 OPDS 书库", color = surfacePal.inkPrimary, fontSize = 16.sp, fontWeight = FontWeight.Medium)
                                Text(
                                    text = "支持 Calibre-Web、Komga、Kavita 等书库",
                                    color = surfacePal.inkSecondary,
                                    fontSize = 13.sp,
                                )
                            }
                        }
                    } else {
                        LazyColumn(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            items(catalogs, key = { it.catalogId }, contentType = { "opds_catalog" }) { cat ->
                                OmniGroupedCard(
                                    surfacePalette = surfacePal,
                                    contentPadding = PaddingValues(14.dp),
                                    modifier = Modifier.omniPressable {
                                        activeCatalog = cat
                                        feedStack = emptyList()
                                        searchQuery = ""
                                        openFeedUrl(cat, cat.baseUrl, pushToStack = false)
                                    },
                                ) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                    ) {
                                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                            Text(
                                                text = cat.name,
                                                color = surfacePal.inkPrimary,
                                                fontSize = 15.sp,
                                                fontWeight = FontWeight.Medium,
                                            )
                                            Text(
                                                text = cat.baseUrl,
                                                color = surfacePal.inkSecondary,
                                                fontSize = 12.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                        Row {
                                            TextButton(
                                                onClick = {
                                                    editingCatalog = cat
                                                    showAddDialog = true
                                                },
                                            ) {
                                                Text("编辑", color = surfacePal.accent, fontSize = 12.sp)
                                            }
                                            TextButton(
                                                onClick = {
                                                    scope.launch {
                                                        catalogDao.deleteById(cat.catalogId)
                                                        reloadCatalogs()
                                                    }
                                                },
                                            ) {
                                                Text("删除", color = surfacePal.danger, fontSize = 12.sp)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else {
                    // Feed Browsing View
                    val currentFeed = feedStack.lastOrNull()
                    val searchTemplate = currentFeed?.searchTemplateUrl
                    if (!searchTemplate.isNullOrBlank()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(surfacePal.paperSurface)
                                .padding(horizontal = 14.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            OutlinedTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it },
                                placeholder = { Text("在当前书库中搜索...", fontSize = 13.sp) },
                                singleLine = true,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                modifier = Modifier.weight(1f),
                            )
                            Button(
                                onClick = {
                                    if (searchQuery.isNotBlank()) {
                                        scope.launch {
                                            loadingFeed = true
                                            feedError = null
                                            when (val res = service.searchFeed(currentCatalog, searchTemplate, searchQuery)) {
                                                is OpdsFeedLoadResult.Success -> feedStack = feedStack + res.feed
                                                is OpdsFeedLoadResult.Failure -> feedError = res.message
                                            }
                                            loadingFeed = false
                                        }
                                    }
                                },
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                colors = ButtonDefaults.buttonColors(containerColor = surfacePal.accent),
                            ) {
                                Text("搜索", fontSize = 13.sp)
                            }
                        }
                    }

                    if (loadingFeed && currentFeed == null) {
                        OmniListSkeleton(
                            surfacePalette = surfacePal,
                            rowCount = 5,
                            showThumbnail = false,
                            statusMessage = "正在加载书库目录…",
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                        )
                    } else if (feedError != null && currentFeed == null) {
                        val currentFeedError = feedError.orEmpty()
                        Box(modifier = Modifier.fillMaxSize().padding(24.dp), contentAlignment = Alignment.Center) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Text(currentFeedError, color = surfacePal.danger, fontSize = 14.sp)
                                OutlinedButton(onClick = { openFeedUrl(currentCatalog, currentCatalog.baseUrl, pushToStack = false) }) {
                                    Text("重试")
                                }
                            }
                        }
                    } else if (currentFeed != null) {
                        LazyColumn(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            items(currentFeed.entries, key = { "${it.id}_${it.title}" }, contentType = { "opds_entry" }) { entry ->
                                val navUrl = entry.navigationUrl
                                if (entry.isNavigation && !navUrl.isNullOrBlank()) {
                                    OmniGroupedCard(
                                        surfacePalette = surfacePal,
                                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 14.dp),
                                        modifier = Modifier.omniPressable {
                                            openFeedUrl(currentCatalog, navUrl, pushToStack = true)
                                        },
                                    ) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                        ) {
                                            Column(modifier = Modifier.weight(1f)) {
                                                Text(entry.title, color = surfacePal.inkPrimary, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                                                if (entry.summary.isNotBlank()) {
                                                    Text(
                                                        text = entry.summary,
                                                        color = surfacePal.inkSecondary,
                                                        fontSize = 12.sp,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis,
                                                    )
                                                }
                                            }
                                            WeReadLineIcon(
                                                name = WeReadIconName.CHEVRON_RIGHT,
                                                tint = surfacePal.inkSecondary,
                                                size = 18.dp,
                                                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                                            )
                                        }
                                    }
                                } else {
                                    OpdsBookEntryCard(
                                        entry = entry,
                                        downloadingKeys = downloadingKeys,
                                        importedBook = importedBooksByEntryId[entry.id],
                                        onDownload = { link ->
                                            val key = "${entry.id}::${link.href}"
                                            if (key in downloadingKeys) return@OpdsBookEntryCard
                                            downloadingKeys = downloadingKeys + key
                                            scope.launch {
                                                val res = service.downloadAndImportBook(
                                                    catalog = currentCatalog,
                                                    entry = entry,
                                                    link = link,
                                                    booksDir = File(context.filesDir, "books"),
                                                    existingBooksProvider = existingBooksProvider,
                                                    upsertBook = onBookImported,
                                                    coverExtractor = { bookId, f ->
                                                        EpubCoverCache.extractAndCacheCover(context, bookId, f.absolutePath)
                                                    },
                                                )
                                                downloadingKeys = downloadingKeys - key
                                                when (res) {
                                                    is OpdsDownloadImportResult.Imported -> {
                                                        importedBooksByEntryId = importedBooksByEntryId + (entry.id to res.book)
                                                        statusBanner = if (res.alreadyOnBookshelf) {
                                                            "已在书架：${res.book.title}"
                                                        } else {
                                                            "已下载并入架：${res.book.title}"
                                                        }
                                                    }
                                                    is OpdsDownloadImportResult.Failure -> {
                                                        statusBanner = res.message
                                                    }
                                                }
                                            }
                                        },
                                        onOpenBook = { book ->
                                            onDismiss()
                                            onOpenBook(book)
                                        },
                                    )
                                }
                            }

                            val nextUrl = currentFeed.nextPageUrl
                            if (!nextUrl.isNullOrBlank()) {
                                item {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(vertical = 8.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        OutlinedButton(
                                            onClick = { appendNextPage(currentCatalog, nextUrl) },
                                            enabled = !loadingFeed,
                                            shape = RoundedCornerShape(999.dp),
                                        ) {
                                            Text(if (loadingFeed) "正在加载..." else "加载下一页", color = pal.accent)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

    if (showAddDialog) {
        OpdsCatalogEditDialog(
            initial = editingCatalog,
            onDismiss = { showAddDialog = false },
            onSave = { name, baseUrl, user, pass ->
                val now = System.currentTimeMillis()
                val saved = OpdsCatalogConfig(
                    catalogId = editingCatalog?.catalogId ?: "opds-${UUID.randomUUID().toString().take(8)}",
                    name = name.trim(),
                    baseUrl = baseUrl.trim(),
                    username = user.trim().ifBlank { null },
                    password = pass.ifBlank { null },
                    createdAt = editingCatalog?.createdAt ?: now,
                    updatedAt = now,
                )
                showAddDialog = false
                scope.launch {
                    catalogDao.upsert(saved)
                    reloadCatalogs()
                }
            },
        )
    }
}

@Composable
private fun OpdsBookEntryCard(
    entry: OpdsEntry,
    downloadingKeys: Set<String>,
    importedBook: Book?,
    onDownload: (OpdsAcquisitionLink) -> Unit,
    onOpenBook: (Book) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    OmniGroupedCard(
        surfacePalette = surfacePal,
        contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
        ) {
            // Minimal paper-style cover placeholder
            Box(
                modifier = Modifier
                    .width(56.dp)
                    .height(78.dp)
                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_COVER))
                    .background(Color(0xFFF3EFE6))
                    .border(OmniShapeTokens.HAIRLINE_WIDTH, surfacePal.inkHairline, RoundedCornerShape(OmniShapeTokens.RADIUS_COVER))
                    .padding(6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = entry.title.take(6),
                    color = Color(0xFF4A4238),
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.SPACE_050),
            ) {
                Text(
                    text = entry.title,
                    color = surfacePal.inkPrimary,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                if (entry.author.isNotBlank()) {
                    Text(
                        text = entry.author,
                        color = surfacePal.inkSecondary,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (entry.summary.isNotBlank()) {
                    Text(
                        text = entry.summary,
                        color = surfacePal.inkSecondary,
                        fontSize = 11.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Spacer(modifier = Modifier.height(2.dp))
                Row(
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (importedBook != null) {
                        Button(
                            onClick = { onOpenBook(importedBook) },
                            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFF14A44D)),
                        ) {
                            Text("已入架 · 阅读", fontSize = 12.sp)
                        }
                    } else {
                        entry.acquisitions.take(3).forEach { link ->
                            val key = "${entry.id}::${link.href}"
                            val busy = key in downloadingKeys
                            OutlinedButton(
                                onClick = { onDownload(link) },
                                enabled = !busy,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            ) {
                                Text(
                                    text = if (busy) "下载中..." else "下载 ${link.format.uppercase()}",
                                    color = surfacePal.accent,
                                    fontSize = 12.sp,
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
private fun OpdsCatalogEditDialog(
    initial: OpdsCatalogConfig?,
    onDismiss: () -> Unit,
    onSave: (name: String, baseUrl: String, username: String, password: String) -> Unit,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    var name by remember(initial) { mutableStateOf(initial?.name.orEmpty()) }
    var baseUrl by remember(initial) { mutableStateOf(initial?.baseUrl ?: "http://") }
    var username by remember(initial) { mutableStateOf(initial?.username.orEmpty()) }
    var password by remember(initial) { mutableStateOf(initial?.password.orEmpty()) }
    val valid = name.isNotBlank() && (baseUrl.startsWith("http://", true) || baseUrl.startsWith("https://", true))

    OmniGlassDialog(
        onDismissRequest = onDismiss,
        surfacePalette = surfacePal,
        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
        modifier = Modifier
            .fillMaxWidth(0.92f)
            .widthIn(max = 440.dp),
    ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(OmniSpacingTokens.INSET_SPACIOUS),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(
                    text = if (initial == null) "添加 OPDS 书库" else "编辑 OPDS 书库",
                    color = surfacePal.inkPrimary,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                )
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("书库名称") },
                    placeholder = { Text("例如：家庭 Calibre") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = baseUrl,
                    onValueChange = { baseUrl = it },
                    label = { Text("OPDS 地址") },
                    placeholder = { Text("http://198.51.100.10:8083/opds") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        keyboardType = KeyboardType.Uri,
                        autoCorrectEnabled = false,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = username,
                    onValueChange = { username = it },
                    label = { Text("账号（可选）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = password,
                    onValueChange = { password = it },
                    label = { Text("密码（可选）") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(onClick = onDismiss) {
                        Text("取消", color = surfacePal.inkSecondary)
                    }
                    Spacer(modifier = Modifier.width(OmniSpacingTokens.INLINE_DEFAULT))
                    Button(
                        onClick = { onSave(name, baseUrl, username, password) },
                        enabled = valid,
                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                        colors = ButtonDefaults.buttonColors(containerColor = surfacePal.accent),
                    ) {
                        Text("保存", color = Color.White)
                    }
                }
            }
    }
}
