package com.omnireader.feature.ui.reader

import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.pdf.viewer.fragment.PdfViewerFragment
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightStyle
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.model.normalizeHighlightTags
import com.omnireader.core.sync.DebouncedSyncUploader
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.pdf.PdfDocumentMeta
import com.omnireader.engine.reader.pdf.PdfPageLayoutMode
import com.omnireader.engine.reader.pdf.PdfPlatformAdapter
import com.omnireader.engine.reader.pdf.PdfReaderEngine
import com.omnireader.engine.reader.pdf.PdfSearchMatch
import com.omnireader.feature.ui.theme.WeReadDarkPalette
import com.omnireader.feature.ui.theme.WeReadLightPalette
import com.omnireader.feature.ui.theme.WeReadPalette
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Android PDF adapter bridging [PdfReaderEngine] to `androidx.pdf.viewer.fragment.PdfViewerFragment`
 * and `android.graphics.pdf.PdfRenderer` for off-main-thread page count metadata.
 */
class AndroidPdfPlatformAdapter(
    private val fragmentProvider: () -> PdfViewerFragment?,
) : PdfPlatformAdapter {
    @Volatile
    var activeFile: File? = null
        private set

    @Volatile
    var totalPages: Int = 1
        private set

    @Volatile
    var currentPageIndex: Int = 0
        private set

    @Volatile
    var currentScrollYRatio: Double = 0.0
        private set

    @Volatile
    var currentLayoutMode: PdfPageLayoutMode = PdfPageLayoutMode.SINGLE
        private set

    @Volatile
    var currentZoomScale: Double = 1.0
        private set

    override suspend fun openDocument(localPath: String, initialPageIndex: Int): PdfDocumentMeta =
        withContext(Dispatchers.IO) {
            val file = File(localPath)
            if (!file.exists()) {
                activeFile = null
                totalPages = 1
                currentPageIndex = 0
                return@withContext PdfDocumentMeta(totalPages = 1)
            }
            val pageCount = runCatching {
                ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                    PdfRenderer(pfd).use { renderer -> renderer.pageCount.coerceAtLeast(1) }
                }
            }.getOrDefault(1)
            activeFile = file
            totalPages = pageCount
            currentPageIndex = initialPageIndex.coerceIn(0, (pageCount - 1).coerceAtLeast(0))
            currentScrollYRatio = 0.0
            PdfDocumentMeta(totalPages = pageCount, title = file.nameWithoutExtension)
        }

    override fun goToPage(pageIndex: Int, scrollYRatio: Double) {
        currentPageIndex = pageIndex.coerceIn(0, (totalPages - 1).coerceAtLeast(0))
        currentScrollYRatio = scrollYRatio.coerceIn(0.0, 1.0)
    }

    override fun setPageLayout(layoutMode: PdfPageLayoutMode) {
        currentLayoutMode = layoutMode
    }

    override fun setZoom(zoomScale: Double) {
        currentZoomScale = zoomScale.coerceIn(0.5, 4.0)
    }

    override suspend fun searchText(query: String): List<PdfSearchMatch> {
        val trimmed = query.trim()
        fragmentProvider()?.isTextSearchActive = trimmed.isNotEmpty()
        if (trimmed.isEmpty()) return emptyList()
        val file = activeFile ?: return emptyList()
        return withContext(Dispatchers.IO) {
            com.omnireader.engine.reader.pdf.PdfTextStreamSearch.searchFile(
                file = file,
                query = trimmed,
                totalPages = totalPages,
            )
        }
    }

    override fun clearSearch() {
        fragmentProvider()?.isTextSearchActive = false
    }

    override fun closeDocument() {
        activeFile = null
        totalPages = 1
        currentPageIndex = 0
        currentScrollYRatio = 0.0
        fragmentProvider()?.documentUri = null
    }
}

@Composable
fun PdfReaderScreen(
    book: Book,
    engine: PdfReaderEngine,
    defaultDoublePage: Boolean,
    readerSettings: ReaderSettings = ReaderSettings(),
    onUpdateReaderSettings: (ReaderSettings) -> Unit = {},
    syncCoordinator: SyncCoordinator? = null,
    webDavConfig: WebDavConfig? = null,
    persistenceCoordinator: AppStatePersistenceCoordinator? = null,
    onSaveProgress: (Locator) -> Unit = {},
    onFlushProgress: (Locator) -> Unit = {},
    onRegisterOverlayDismiss: ((() -> Boolean)?) -> Unit = {},
    isTtsPlaying: Boolean = false,
    onBack: () -> Unit,
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val state by engine.state.collectAsState()
    val locator by engine.currentLocator.collectAsState()
    val scope = rememberCoroutineScope()
    val focusRequester = remember { FocusRequester() }
    val latestOnSaveProgress by rememberUpdatedState(onSaveProgress)
    val latestOnFlushProgress by rememberUpdatedState(onFlushProgress)

    var hudVisible by remember { mutableStateOf(false) }
    var activePanel by remember { mutableStateOf(PdfHudPanel.NONE) }
    var showSearchBar by remember { mutableStateOf(false) }
    var searchInput by remember { mutableStateOf("") }
    var displayFilter by remember { mutableStateOf(PdfDisplayFilter.NORMAL) }
    var windowBrightness by remember { mutableFloatStateOf(0.55f) }
    var isFitWidthActive by remember { mutableStateOf(true) }
    var scrubPageNumber by remember { mutableIntStateOf(1) }
    var isScrubbingPage by remember { mutableStateOf(false) }
    var conflictPrompt by remember { mutableStateOf<SyncOutcome.PromptRemoteJump?>(null) }
    var pdfFragmentRef by remember { mutableStateOf<PdfViewerFragment?>(null) }
    var pdfNotes by remember(book.bookId) { mutableStateOf<List<HighlightNoteRecord>>(emptyList()) }
    var creatingPdfNote by remember(book.bookId) { mutableStateOf(false) }
    var editingPdfNote by remember(book.bookId) { mutableStateOf<HighlightNoteRecord?>(null) }
    var initialSyncDone by remember(book.bookId) { mutableStateOf(syncCoordinator == null || webDavConfig == null) }
    var hasUserNavigated by remember(book.bookId) { mutableStateOf(false) }
    var settledInitialPage by remember(book.bookId) { mutableStateOf<Int?>(null) }

    val adapter = remember { AndroidPdfPlatformAdapter(fragmentProvider = { pdfFragmentRef }) }
    val uploader = remember(syncCoordinator) {
        syncCoordinator?.let { DebouncedSyncUploader(it, debounceMs = 1500L) }
    }
    val hudPalette: WeReadPalette = if (displayFilter == PdfDisplayFilter.NIGHT) WeReadDarkPalette else WeReadLightPalette

    fun buildCurrentSyncRecord(updatedAtOverride: Long? = null): SyncRecord? {
        val cfg = webDavConfig ?: return null
        val loc = engine.currentLocator.value ?: return null
        return SyncRecord(
            schemaVersion = 1,
            bookId = book.bookId,
            bookTitle = book.title,
            bookAuthor = book.author,
            format = book.format,
            deviceId = cfg.deviceId,
            deviceName = cfg.deviceName,
            platform = SyncPlatform.ANDROID,
            updatedAt = updatedAtOverride ?: System.currentTimeMillis(),
            locator = loc,
        )
    }

    fun buildInitialSyncRecord(): SyncRecord? {
        val hasLocalProgress = book.currentLocator != null &&
            (book.progressRatio > 0.0 || book.lastReadAt > book.addedAt)
        return if (hasLocalProgress) buildCurrentSyncRecord(updatedAtOverride = book.lastReadAt) else null
    }

    LaunchedEffect(defaultDoublePage) {
        engine.setLayoutMode(if (defaultDoublePage) PdfPageLayoutMode.DOUBLE else PdfPageLayoutMode.SINGLE)
    }

    LaunchedEffect(book.bookId, persistenceCoordinator) {
        if (persistenceCoordinator != null) {
            pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
        }
    }

    LaunchedEffect(book.bookId, book.localPath) {
        engine.attachAdapter(adapter)
        engine.open(book, book.currentLocator)

        if (syncCoordinator != null && webDavConfig != null) {
            val localRec = buildInitialSyncRecord()
            when (val outcome = syncCoordinator.syncBook(localRec, book.bookId)) {
                is SyncOutcome.PromptRemoteJump -> conflictPrompt = outcome
                is SyncOutcome.AppliedRemoteSilent -> {
                    settledInitialPage = outcome.remoteRecord.locator.pageIndex ?: 0
                    engine.goTo(outcome.remoteRecord.locator)
                    latestOnSaveProgress(outcome.remoteRecord.locator)
                }
                else -> Unit
            }
        }
        initialSyncDone = true
    }

    LaunchedEffect(state.currentPageIndex) {
        if (!isScrubbingPage) {
            scrubPageNumber = state.displayPageNumber
        }
    }

    LaunchedEffect(locator?.pageIndex, locator?.scrollYRatio, locator?.progressRatio, initialSyncDone) {
        val loc = locator ?: return@LaunchedEffect
        val pageIdx = loc.pageIndex ?: 0
        if (!hasUserNavigated) {
            if (!initialSyncDone) {
                settledInitialPage = pageIdx
                return@LaunchedEffect
            }
            if (settledInitialPage == null || settledInitialPage == pageIdx) {
                settledInitialPage = pageIdx
                return@LaunchedEffect
            }
            hasUserNavigated = true
        }
        latestOnSaveProgress(loc)
        val rec = buildCurrentSyncRecord()
        if (rec != null && conflictPrompt == null) {
            uploader?.scheduleUpload(rec)
        }
    }

    DisposableEffect(Unit) {
        onRegisterOverlayDismiss {
            when {
                editingPdfNote != null -> {
                    editingPdfNote = null
                    true
                }
                creatingPdfNote -> {
                    creatingPdfNote = false
                    true
                }
                showSearchBar -> {
                    showSearchBar = false
                    searchInput = ""
                    engine.clearSearch()
                    true
                }
                activePanel != PdfHudPanel.NONE -> {
                    activePanel = PdfHudPanel.NONE
                    true
                }
                hudVisible -> {
                    hudVisible = false
                    true
                }
                else -> false
            }
        }
        onDispose {
            setWindowBrightness(context, -1f)
            onRegisterOverlayDismiss(null)
        }
    }

    DisposableEffect(lifecycleOwner, book.bookId) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP && hasUserNavigated) {
                engine.currentLocator.value?.let { latestOnFlushProgress(it) }
                val finalRec = buildCurrentSyncRecord()
                if (finalRec != null && conflictPrompt == null) {
                    uploader?.flushNow(finalRec)
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    DisposableEffect(book.bookId) {
        onDispose {
            if (hasUserNavigated) {
                engine.currentLocator.value?.let { latestOnFlushProgress(it) }
                val finalRec = buildCurrentSyncRecord()
                if (finalRec != null && conflictPrompt == null) {
                    uploader?.flushNow(finalRec)
                }
            }
            uploader?.close()
            CoroutineScope(Dispatchers.IO + SupervisorJob()).launch {
                engine.close()
            }
        }
    }

    SystemBarsAppearanceEffect(
        isDarkTheme = displayFilter == PdfDisplayFilter.NIGHT,
        keepScreenOn = readerSettings.keepScreenOn,
    )
    val latestPdfVolumeKeyTurn by rememberUpdatedState(readerSettings.volumeKeyTurn)
    val latestPdfVolumeKeyInvert by rememberUpdatedState(readerSettings.volumeKeyInvert)
    val latestIsTtsPlaying by rememberUpdatedState(isTtsPlaying)
    val latestPdfBlockingOverlay by rememberUpdatedState(
        hudVisible || activePanel != PdfHudPanel.NONE || showSearchBar || conflictPrompt != null,
    )
    DisposableEffect(Unit) {
        val handler = VolumeKeyHandlerRegistration(
            canIntercept = {
                shouldInterceptVolumeKey(
                    volumeKeyTurnEnabled = latestPdfVolumeKeyTurn,
                    isTtsPlaying = latestIsTtsPlaying,
                    hasBlockingOverlay = latestPdfBlockingOverlay,
                    isAppForeground = lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED),
                )
            },
            invertDirection = { latestPdfVolumeKeyInvert },
            onTurn = { forward ->
                hasUserNavigated = true
                if (forward) engine.nextPage() else engine.previousPage()
                true
            },
        )
        ReaderVolumeKeyBridge.register(handler)
        onDispose {
            ReaderVolumeKeyBridge.unregister(handler)
        }
    }

    val latestHudVisible by rememberUpdatedState(hudVisible)
    val latestActivePanel by rememberUpdatedState(activePanel)
    val latestShowSearch by rememberUpdatedState(showSearchBar)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(displayFilter.canvasBg)
            .focusRequester(focusRequester)
            .focusable()
            .onPreviewKeyEvent { keyEvent ->
                if (keyEvent.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when {
                    keyEvent.isCtrlPressed && keyEvent.key == Key.F -> {
                        showSearchBar = !showSearchBar
                        pdfFragmentRef?.isTextSearchActive = showSearchBar
                        if (showSearchBar) hudVisible = true
                        true
                    }
                    keyEvent.isCtrlPressed && (keyEvent.key == Key.Equals || keyEvent.key == Key.Plus) -> {
                        isFitWidthActive = false
                        engine.zoomIn()
                        true
                    }
                    keyEvent.isCtrlPressed && keyEvent.key == Key.Minus -> {
                        isFitWidthActive = false
                        engine.zoomOut()
                        true
                    }
                    keyEvent.isCtrlPressed && keyEvent.key == Key.Zero -> {
                        isFitWidthActive = true
                        engine.resetZoom()
                        true
                    }
                    keyEvent.key == Key.DirectionRight || keyEvent.key == Key.DirectionDown || keyEvent.key == Key.PageDown -> {
                        engine.nextPage()
                        true
                    }
                    keyEvent.key == Key.DirectionLeft || keyEvent.key == Key.DirectionUp || keyEvent.key == Key.PageUp -> {
                        engine.previousPage()
                        true
                    }
                    keyEvent.key == Key.Escape -> {
                        when {
                            showSearchBar -> {
                                showSearchBar = false
                                searchInput = ""
                                engine.clearSearch()
                                true
                            }
                            activePanel != PdfHudPanel.NONE -> {
                                activePanel = PdfHudPanel.NONE
                                true
                            }
                            hudVisible -> {
                                hudVisible = false
                                true
                            }
                            else -> false
                        }
                    }
                    else -> false
                }
            },
    ) {
        // Pure fullscreen PDF viewport (never squeezed or rebuilt when toggling HUD/panels)
        val localPath = book.localPath
        val localFile = remember(localPath) { localPath?.let { File(it) }?.takeIf { it.exists() } }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .then(
                    if (localFile == null) {
                        Modifier.pointerInput(Unit) {
                            awaitPointerEventScope {
                                var downX = 0f
                                var downY = 0f
                                var downTime = 0L
                                var eligibleCenterTap = false
                                while (true) {
                                    val event = awaitPointerEvent(PointerEventPass.Initial)
                                    val changes = event.changes
                                    if (changes.size != 1) {
                                        eligibleCenterTap = false
                                        continue
                                    }
                                    val ch = changes[0]
                                    val w = size.width.toFloat().coerceAtLeast(1f)
                                    val h = size.height.toFloat().coerceAtLeast(1f)
                                    if (ch.pressed && !ch.previousPressed) {
                                        downX = ch.position.x
                                        downY = ch.position.y
                                        downTime = System.currentTimeMillis()
                                        val xRatio = downX / w
                                        val yRatio = downY / h
                                        eligibleCenterTap = xRatio in 0.22f..0.78f && yRatio in 0.16f..0.84f
                                    } else if (ch.pressed && eligibleCenterTap) {
                                        if (abs(ch.position.x - downX) > 22f || abs(ch.position.y - downY) > 22f) {
                                            eligibleCenterTap = false
                                        }
                                    } else if (!ch.pressed && ch.previousPressed && eligibleCenterTap) {
                                        val dt = System.currentTimeMillis() - downTime
                                        if (dt <= 340L && !latestShowSearch) {
                                            if (latestActivePanel != PdfHudPanel.NONE) {
                                                activePanel = PdfHudPanel.NONE
                                            } else {
                                                hudVisible = !latestHudVisible
                                            }
                                        }
                                        eligibleCenterTap = false
                                    }
                                }
                            }
                        }
                    } else {
                        Modifier
                    },
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (localFile != null) {
                PdfRendererPageView(
                    file = localFile,
                    pageIndex = state.currentPageIndex,
                    layoutMode = state.layoutMode,
                    zoomScale = state.zoomScale.toFloat(),
                    onZoomChange = { nextZoom -> engine.setZoom(nextZoom.toDouble()) },
                    onTapZone = { zone ->
                        when {
                            latestShowSearch -> Unit
                            latestActivePanel != PdfHudPanel.NONE -> activePanel = PdfHudPanel.NONE
                            zone == -1 -> {
                                hasUserNavigated = true
                                engine.previousPage()
                            }
                            zone == 1 -> {
                                hasUserNavigated = true
                                engine.nextPage()
                            }
                            else -> hudVisible = !latestHudVisible
                        }
                    },
                    modifier = Modifier.fillMaxSize(),
                )
            } else {
                val previewText = if (displayFilter == PdfDisplayFilter.NIGHT) WeReadDarkPalette.primaryText else WeReadLightPalette.primaryText
                val previewMeta = if (displayFilter == PdfDisplayFilter.NIGHT) WeReadDarkPalette.secondaryText else WeReadLightPalette.secondaryText
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(24.dp),
                ) {
                    Text(book.title, style = MaterialTheme.typography.headlineSmall, color = previewText)
                    Text(
                        "当前页：第 ${state.displayPageNumber} / ${state.totalPages} 页 · ${(state.scrollYRatio * 100).roundToInt()}%",
                        color = previewText,
                    )
                    Text(
                        "版面：${if (state.layoutMode == PdfPageLayoutMode.DOUBLE) "双页" else "单页"} · 缩放 ${(state.zoomScale * 100).roundToInt()}%",
                        style = MaterialTheme.typography.bodyMedium,
                        color = previewMeta,
                    )
                    Spacer(modifier = Modifier.height(6.dp))
                    Text(
                        "请从书架导入本地 PDF 文件",
                        style = MaterialTheme.typography.bodySmall,
                        color = previewMeta,
                    )
                }
            }
        }

        // Non-interactive eye-care / night display filter veil above PDF content
        if (displayFilter != PdfDisplayFilter.NORMAL) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(displayFilter.overlayTint),
            )
        }

        // Non-intrusive top sync conflict comparison card (Local vs Remote)
        val pendingConflict = conflictPrompt
        if (pendingConflict != null && !hudVisible) {
            val conflictSummary = remember(pendingConflict, state.currentPageIndex, state.totalPages, book.lastReadAt) {
                val localProgress = if (state.totalPages > 1) {
                    state.currentPageIndex.toDouble() / (state.totalPages - 1).toDouble()
                } else 0.0
                com.omnireader.core.model.ReaderUxHelpers.buildSyncConflictSummary(
                    localDeviceName = webDavConfig?.deviceName.orEmpty().ifBlank { "本机" },
                    localChapterLabel = "第 ${state.currentPageIndex + 1} 页",
                    localProgress = localProgress,
                    localUpdatedAtMs = book.lastReadAt ?: System.currentTimeMillis(),
                    remoteRecord = pendingConflict.remoteRecord,
                    remoteChapterLabelOverride = "第 ${(pendingConflict.locator.pageIndex ?: 0) + 1} 页",
                )
            }
            SyncConflictComparisonCard(
                summary = conflictSummary,
                onAcceptRemote = {
                    val target = pendingConflict.locator
                    conflictPrompt = null
                    scope.launch { engine.goTo(target) }
                },
                onKeepLocal = { conflictPrompt = null },
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            )
        }

        // Top WeRead-style minimalist overlay bar + floating search bar
        PdfReaderTopBar(
            visible = hudVisible || activePanel != PdfHudPanel.NONE || showSearchBar,
            bookTitle = book.title,
            currentPageIndex = state.currentPageIndex,
            displayPageNumber = state.displayPageNumber,
            totalPages = state.totalPages,
            showSearchBar = showSearchBar,
            searchInput = searchInput,
            searchMatchCount = state.searchMatches.size,
            currentSearchMatchIndex = state.currentSearchMatchIndex,
            hudPalette = hudPalette,
            onBack = onBack,
            onToggleSearchBar = {
                showSearchBar = !showSearchBar
                pdfFragmentRef?.isTextSearchActive = showSearchBar
            },
            onSearchInputChange = { searchInput = it },
            onSearchSubmit = { scope.launch { engine.search(searchInput) } },
            onPreviousSearchMatch = { engine.previousSearchMatch() },
            onNextSearchMatch = { engine.nextSearchMatch() },
            onCloseSearchBar = {
                showSearchBar = false
                searchInput = ""
                engine.clearSearch()
            },
            modifier = Modifier.align(Alignment.TopCenter),
        )

        // Bottom WeRead-style minimalist control dock & sub-panels
        PdfReaderBottomDock(
            visible = hudVisible || activePanel != PdfHudPanel.NONE,
            activePanel = activePanel,
            displayPageNumber = state.displayPageNumber,
            totalPages = state.totalPages,
            isScrubbingPage = isScrubbingPage,
            scrubPageNumber = scrubPageNumber,
            zoomScale = state.zoomScale,
            isFitWidthActive = isFitWidthActive,
            layoutMode = state.layoutMode,
            windowBrightness = windowBrightness,
            displayFilter = displayFilter,
            hudPalette = hudPalette,
            onScrubChange = { raw ->
                isScrubbingPage = true
                scrubPageNumber = raw.roundToInt().coerceIn(1, state.totalPages.coerceAtLeast(1))
            },
            onScrubCommit = {
                val targetIdx = (scrubPageNumber - 1).coerceIn(0, (state.totalPages - 1).coerceAtLeast(0))
                isScrubbingPage = false
                val ratio = if (state.totalPages <= 1) {
                    1.0
                } else {
                    (targetIdx.toDouble() / (state.totalPages - 1).toDouble()).coerceIn(0.0, 1.0)
                }
                scope.launch {
                    engine.goTo(
                        Locator(
                            format = BookFormat.PDF,
                            progressRatio = ratio,
                            pageIndex = targetIdx,
                            scrollYRatio = 0.0,
                        ),
                    )
                }
            },
            onPreviousPage = {
                isScrubbingPage = false
                engine.previousPage()
            },
            onNextPage = {
                isScrubbingPage = false
                engine.nextPage()
            },
            onZoomOut = {
                isFitWidthActive = false
                engine.zoomOut()
            },
            onZoomIn = {
                isFitWidthActive = false
                engine.zoomIn()
            },
            onResetZoom = {
                isFitWidthActive = true
                engine.resetZoom()
            },
            onSetLayoutMode = { engine.setLayoutMode(it) },
            onBrightnessChange = { b ->
                val clamped = b.coerceIn(0.1f, 1.0f)
                windowBrightness = clamped
                setWindowBrightness(context, clamped)
            },
            onSelectDisplayFilter = { displayFilter = it },
            onTogglePanel = { panel ->
                activePanel = if (activePanel == panel) PdfHudPanel.NONE else panel
            },
            pdfNotes = pdfNotes,
            currentPageIndex = state.currentPageIndex,
            onAddNoteForCurrentPage = {
                creatingPdfNote = true
            },
            onJumpToNotePage = { targetPageIdx ->
                val clamped = targetPageIdx.coerceIn(0, (state.totalPages - 1).coerceAtLeast(0))
                val ratio = if (state.totalPages <= 1) 1.0 else (clamped.toDouble() / (state.totalPages - 1).toDouble()).coerceIn(0.0, 1.0)
                hasUserNavigated = true
                activePanel = PdfHudPanel.NONE
                hudVisible = false
                scope.launch {
                    engine.goTo(Locator(format = BookFormat.PDF, progressRatio = ratio, pageIndex = clamped, scrollYRatio = 0.0))
                }
            },
            onEditPdfNote = { note -> editingPdfNote = note },
            onDeletePdfNote = { note ->
                val now = System.currentTimeMillis()
                scope.launch {
                    if (persistenceCoordinator != null) {
                        persistenceCoordinator.deleteHighlight(note.id, now)
                        pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
                    } else {
                        pdfNotes = pdfNotes.filterNot { it.id == note.id }
                    }
                }
            },
            modifier = Modifier.align(Alignment.BottomCenter),
        )

        val currentPageNotesCount = remember(pdfNotes, state.currentPageIndex) {
            pdfNotes.count { !it.deleted && it.chapterIndex == state.currentPageIndex }
        }
        if (!hudVisible && activePanel == PdfHudPanel.NONE && currentPageNotesCount > 0) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .statusBarsPadding()
                    .padding(top = 12.dp, end = 14.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .background(hudPalette.surface.copy(alpha = 0.92f))
                    .clickable {
                        hudVisible = true
                        activePanel = PdfHudPanel.NOTES
                    }
                    .padding(horizontal = 10.dp, vertical = 5.dp),
            ) {
                Text(
                    text = "本页 $currentPageNotesCount 条批注",
                    color = hudPalette.accent,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }

        if (creatingPdfNote) {
            val pageLabel = "第 ${state.currentPageIndex + 1} 页"
            WeReadAnnotationNoteDialog(
                isDark = displayFilter == PdfDisplayFilter.NIGHT,
                quoteText = "《${book.title}》 · $pageLabel",
                initialNoteText = "",
                initialColorWire = AnnotationColor.YELLOW.wireValue,
                initialStyleWire = HighlightStyle.MARKER.wireValue,
                onDismiss = { creatingPdfNote = false },
                onConfirm = { noteText, colorWire ->
                    val now = System.currentTimeMillis()
                    val rec = HighlightNoteRecord(
                        id = UUID.randomUUID().toString(),
                        bookId = book.bookId,
                        bookFingerprint = book.partialHash?.takeIf { it.isNotBlank() } ?: book.bookId,
                        chapterIndex = state.currentPageIndex,
                        chapterTitle = pageLabel,
                        startCharOffset = 0,
                        endCharOffset = 0,
                        cfiRange = "pdf:page=${state.currentPageIndex + 1}",
                        quoteText = noteText.trim().ifBlank { "${pageLabel}批注" }.take(120),
                        noteText = noteText.trim(),
                        color = AnnotationColor.fromWireValue(colorWire).wireValue,
                        style = HighlightStyle.MARKER.wireValue,
                        createdAt = now,
                        updatedAt = now,
                    )
                    creatingPdfNote = false
                    scope.launch {
                        if (persistenceCoordinator != null) {
                            persistenceCoordinator.upsertHighlight(rec)
                            pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
                        } else {
                            pdfNotes = pdfNotes + rec
                        }
                    }
                },
                onConfirmFull = { noteText, colorWire, styleWire, tags ->
                    val now = System.currentTimeMillis()
                    val rec = HighlightNoteRecord(
                        id = UUID.randomUUID().toString(),
                        bookId = book.bookId,
                        bookFingerprint = book.partialHash?.takeIf { it.isNotBlank() } ?: book.bookId,
                        chapterIndex = state.currentPageIndex,
                        chapterTitle = pageLabel,
                        startCharOffset = 0,
                        endCharOffset = 0,
                        cfiRange = "pdf:page=${state.currentPageIndex + 1}",
                        quoteText = noteText.trim().ifBlank { "${pageLabel}批注" }.take(120),
                        noteText = noteText.trim(),
                        color = AnnotationColor.fromWireValue(colorWire).wireValue,
                        style = HighlightStyle.fromWireValue(styleWire).wireValue,
                        tags = normalizeHighlightTags(tags),
                        createdAt = now,
                        updatedAt = now,
                    )
                    creatingPdfNote = false
                    scope.launch {
                        if (persistenceCoordinator != null) {
                            persistenceCoordinator.upsertHighlight(rec)
                            pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
                        } else {
                            pdfNotes = pdfNotes + rec
                        }
                    }
                },
            )
        }

        val targetEditNote = editingPdfNote
        if (targetEditNote != null) {
            WeReadAnnotationNoteDialog(
                isDark = displayFilter == PdfDisplayFilter.NIGHT,
                quoteText = targetEditNote.quoteText,
                initialNoteText = targetEditNote.noteText,
                initialColorWire = targetEditNote.color,
                initialStyleWire = targetEditNote.style,
                initialTags = targetEditNote.tags,
                onDismiss = { editingPdfNote = null },
                onConfirm = { noteText, colorWire ->
                    val now = System.currentTimeMillis()
                    editingPdfNote = null
                    scope.launch {
                        if (persistenceCoordinator != null) {
                            persistenceCoordinator.updateHighlightNoteAndColor(targetEditNote.id, noteText.trim(), colorWire, now)
                            pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
                        } else {
                            pdfNotes = pdfNotes.map { if (it.id == targetEditNote.id) it.copy(noteText = noteText.trim(), color = colorWire, updatedAt = now) else it }
                        }
                    }
                },
                onConfirmFull = { noteText, colorWire, styleWire, tags ->
                    val now = System.currentTimeMillis()
                    editingPdfNote = null
                    scope.launch {
                        if (persistenceCoordinator != null) {
                            persistenceCoordinator.updateHighlightNoteAndColor(targetEditNote.id, noteText.trim(), colorWire, now, styleWire, tags)
                            pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
                        } else {
                            pdfNotes = pdfNotes.map { if (it.id == targetEditNote.id) it.copy(noteText = noteText.trim(), color = colorWire, style = styleWire, tags = normalizeHighlightTags(tags), updatedAt = now) else it }
                        }
                    }
                },
                onDelete = {
                    val now = System.currentTimeMillis()
                    editingPdfNote = null
                    scope.launch {
                        if (persistenceCoordinator != null) {
                            persistenceCoordinator.deleteHighlight(targetEditNote.id, now)
                            pdfNotes = persistenceCoordinator.loadHighlights(book.bookId)
                        } else {
                            pdfNotes = pdfNotes.filterNot { it.id == targetEditNote.id }
                        }
                    }
                },
            )
        }
    }
}
