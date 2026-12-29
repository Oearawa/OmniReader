package com.omnireader.feature.ui.reader

import android.graphics.Paint
import android.graphics.Typeface
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderTapAction
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ScreenLayoutPolicy
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.core.sync.DebouncedSyncUploader
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.feature.ui.tts.TtsChapterProvider
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TxtReaderScreen(
    book: Book,
    engine: TxtReaderEngine,
    defaultDualColumn: Boolean,
    initialPageTurnMode: String = "slide",
    initialReaderSettings: ReaderSettings = ReaderSettings(pageTurnMode = initialPageTurnMode),
    onPageTurnModeChanged: (String) -> Unit = {},
    onUpdateReaderSettings: (ReaderSettings) -> Unit = {},
    fallbackSampleText: String? = null,
    syncCoordinator: SyncCoordinator? = null,
    webDavConfig: WebDavConfig? = null,
    persistenceCoordinator: AppStatePersistenceCoordinator? = null,
    replaceRules: List<ReplaceRuleRecord> = emptyList(),
    replaceRulesRevision: Long = 0L,
    bookReplaceEnabled: Boolean = true,
    onOpenReplaceRulesClick: (() -> Unit)? = null,
    customThemes: List<CustomThemeRecord> = emptyList(),
    onUpsertCustomTheme: ((CustomThemeRecord) -> Unit)? = null,
    onDeleteCustomTheme: ((String) -> Unit)? = null,
    onBookMetadataUpdated: (Book) -> Unit = {},
    onPromoteToBookshelf: () -> Unit = {},
    onSaveProgress: (Locator) -> Unit = {},
    onFlushProgress: (Locator) -> Unit = {},
    onRegisterOverlayDismiss: ((() -> Boolean)?) -> Unit = {},
    onStartTts: (
        chapterIndex: Int,
        chapterTitle: String,
        chapterText: String,
        charOffset: Int,
        provider: TtsChapterProvider,
    ) -> Unit = { _, _, _, _, _ -> },
    isTtsPlaying: Boolean = false,
    ttsFollowChapterIndex: Int = -1,
    ttsFollowCharOffset: Int = -1,
    ttsHighlightChapterIndex: Int = -1,
    ttsHighlightStartOffset: Int = -1,
    ttsHighlightEndOffset: Int = -1,
    onBack: () -> Unit,
) {
    val state by engine.state.collectAsState()
    val locator by engine.currentLocator.collectAsState()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val density = LocalDensity.current
    val configuration = LocalConfiguration.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val safeDrawingInsets = WindowInsets.safeDrawing.asPaddingValues()
    val safeTopPx = with(density) { safeDrawingInsets.calculateTopPadding().toPx() }.coerceAtLeast(0f)
    val safeBottomPx = with(density) { safeDrawingInsets.calculateBottomPadding().toPx() }.coerceAtLeast(0f)

    var viewportSize by remember { mutableStateOf(IntSize.Zero) }
    var showHud by remember { mutableStateOf(false) }
    var activeSheet by remember { mutableStateOf(ReaderHudSheet.NONE) }
    val periphery = rememberTxtReaderPeripheryState(book)
    var isAppResumed by remember(lifecycleOwner) {
        mutableStateOf(lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    LaunchedEffect(ttsFollowChapterIndex, ttsFollowCharOffset, state.chapters.size) {
        if (ttsFollowChapterIndex < 0 || ttsFollowCharOffset < 0 || state.chapters.isEmpty()) return@LaunchedEffect
        val curState = engine.state.value
        val curPages = curState.activePages
        val inCurrentSpread = curState.currentChapterIndex == ttsFollowChapterIndex &&
            curPages.isNotEmpty() &&
            ttsFollowCharOffset >= curPages.first().startCharOffset &&
            ttsFollowCharOffset < curPages.last().endCharOffset
        if (!inCurrentSpread) {
            engine.goToChapter(ttsFollowChapterIndex, ttsFollowCharOffset)
        }
    }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> isAppResumed = true
                Lifecycle.Event.ON_PAUSE, Lifecycle.Event.ON_STOP -> isAppResumed = false
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    fun handleRequestBack() {
        if (book.format == BookFormat.WEB && !periphery.isBookInShelf) {
            showHud = false
            activeSheet = ReaderHudSheet.NONE
            periphery.showTrialShelfDialog = true
        } else {
            onBack()
        }
    }
    var lastDayThemeWire by remember(book.bookId) {
        mutableStateOf(if (initialReaderSettings.theme != "dark") initialReaderSettings.theme else "sepia")
    }
    var pageTurnMode by remember(initialReaderSettings.pageTurnMode, initialPageTurnMode) {
        val raw = if (initialReaderSettings.pageTurnMode.isNotBlank()) initialReaderSettings.pageTurnMode else initialPageTurnMode
        mutableStateOf(PageTurnMode.fromWireValue(raw))
    }
    var themePalette by remember(initialReaderSettings.theme) {
        mutableStateOf(TxtThemePalette.fromWireValue(initialReaderSettings.theme))
    }
    var currentSettings by remember(book.bookId, initialReaderSettings) {
        mutableStateOf(initialReaderSettings.clamped())
    }
    var initialSyncDone by remember(book.bookId) { mutableStateOf(syncCoordinator == null || webDavConfig == null) }
    var hasUserNavigated by remember(book.bookId) { mutableStateOf(false) }
    var settledInitialPos by remember(book.bookId) { mutableStateOf<Pair<Int, Int>?>(null) }

    // Three-slot offscreen Bitmap cache & native View page turn host (zero Compose recomposition during drag/fling)
    val offscreenCache = remember { AndroidTxtOffscreenSlotCache() }
    val fontManager = remember(context) { AndroidCustomFontManager(context) }
    var pageTurnViewRef by remember { mutableStateOf<NativePageTurnView?>(null) }
    LaunchedEffect(ttsHighlightChapterIndex, ttsHighlightStartOffset, ttsHighlightEndOffset) {
        offscreenCache.setTtsHighlight(
            chapterIndex = ttsHighlightChapterIndex,
            startCharOffset = ttsHighlightStartOffset,
            endCharOffset = ttsHighlightEndOffset,
        )
        pageTurnViewRef?.invalidate()
    }
    val latestOnSaveProgress by rememberUpdatedState(onSaveProgress)
    val latestOnFlushProgress by rememberUpdatedState(onFlushProgress)
    val latestBookTitle by rememberUpdatedState(book.title)

    val fontImportLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument(),
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val imported = fontManager.importFromUri(uri)
                periphery.customFonts = fontManager.listFonts()
                if (imported != null) {
                    val safe = currentSettings.copy(fontFamily = "custom:${imported.fontId}").clamped()
                    currentSettings = safe
                    onUpdateReaderSettings(safe)
                    periphery.boundaryNotice = "已导入字体：${imported.displayName}"
                } else {
                    periphery.boundaryNotice = "仅支持有效的 .ttf / .otf 字体文件"
                }
            }
        }
    }

    var customFontsLoaded by remember(fontManager) { mutableStateOf(false) }
    LaunchedEffect(
        fontManager,
        activeSheet,
        currentSettings.featureModules.statsAndCustomStylingEnabled,
    ) {
        if (
            !customFontsLoaded &&
            currentSettings.featureModules.statsAndCustomStylingEnabled &&
            activeSheet == ReaderHudSheet.TYPOGRAPHY
        ) {
            periphery.customFonts = fontManager.listFonts()
            customFontsLoaded = true
        }
    }

    TxtReplaceAndScriptEffect(
        book = book,
        engine = engine,
        replaceRules = replaceRules,
        replaceRulesRevision = replaceRulesRevision,
        bookReplaceEnabled = bookReplaceEnabled,
        chineseConversionMode = currentSettings.chineseConversionMode,
        offscreenCache = offscreenCache,
        pageTurnViewRef = pageTurnViewRef,
    )

    val bookFingerprint = book.partialHash?.takeIf { it.isNotBlank() } ?: book.bookId
    val latestHasOverlay by rememberUpdatedState(
        periphery.hasTapDismissableOverlay(showHud, activeSheet),
    )

    LaunchedEffect(book.bookId, persistenceCoordinator) {
        if (persistenceCoordinator != null) {
            periphery.bookmarks = persistenceCoordinator.loadBookmarks(book.bookId)
            periphery.highlightNotes = persistenceCoordinator.loadHighlights(book.bookId)
            periphery.annotationRevision++
        }
    }

    LaunchedEffect(periphery.searchPulseChapter, periphery.searchPulseRange) {
        if (periphery.searchPulseRange != null) {
            delay(1450L)
            periphery.searchPulseRange = null
            periphery.searchPulseChapter = -1
            periphery.annotationRevision++
        }
    }

    val activeCustomTheme = remember(currentSettings.theme, customThemes) {
        resolveActiveCustomTheme(currentSettings.theme, customThemes)
    }
    val resolvedTxtColors = remember(currentSettings.theme, customThemes) {
        resolveTxtThemeColors(currentSettings.theme, customThemes)
    }
    LaunchedEffect(activeCustomTheme, currentSettings.theme) {
        themePalette = TxtThemePalette.fromWireValue(currentSettings.theme)
        offscreenCache.setCustomTheme(activeCustomTheme)
        pageTurnViewRef?.invalidate()
    }
    SystemBarsAppearanceEffect(
        isDarkTheme = resolvedTxtColors.isDark,
        hideSystemBars = shouldHideScrollSystemBars(
            pageTurnMode = pageTurnMode.wireValue,
            hudVisible = showHud || activeSheet != ReaderHudSheet.NONE,
        ),
        keepScreenOn = currentSettings.keepScreenOn,
    )
    fun persistSettingsUpdate(updated: ReaderSettings) {
        val safe = updated.clamped()
        currentSettings = safe
        onUpdateReaderSettings(safe)
        onPageTurnModeChanged(safe.pageTurnMode)
    }



    fun resolveWebTargetLocator(remote: Locator): Locator =
        resolveTxtWebTargetLocator(book, state.chapters.map { it.title }, remote)

    val (authoritativeWidthDp, authoritativeHeightDp) = ScreenLayoutPolicy.resolveAuthoritativeViewportDp(
        measuredWidthPx = viewportSize.width,
        measuredHeightPx = viewportSize.height,
        density = density.density,
        configWidthDp = configuration.screenWidthDp.toDouble(),
        configHeightDp = configuration.screenHeightDp.toDouble(),
    )
    val layoutSpec = ScreenLayoutPolicy.resolveReaderLayoutSpec(
        viewportWidthDp = authoritativeWidthDp,
        viewportHeightDp = authoritativeHeightDp,
        dualColumnMode = currentSettings.dualColumnMode,
        pageTurnMode = pageTurnMode.wireValue,
        fontSizeSp = currentSettings.fontSizeSp,
        lineHeightMultiplier = currentSettings.lineHeightMultiplier,
        horizontalMarginDp = currentSettings.horizontalMarginDp ?: 24.0,
        paragraphSpacingEm = currentSettings.paragraphSpacingEm,
        firstLineIndent = currentSettings.firstLineIndent,
        fontFamily = currentSettings.fontFamily,
        themeSignature = themePalette.wireValue,
        safeTopPx = safeTopPx,
        safeBottomPx = safeBottomPx,
    )
    val canUseDualColumn = layoutSpec.canUseDualColumn
    val targetColumnCount = layoutSpec.effectiveColumnCount
    val uploader = remember(syncCoordinator) {
        syncCoordinator?.let { DebouncedSyncUploader(it, debounceMs = 1500L) }
    }

    fun buildCurrentSyncRecord(updatedAtOverride: Long? = null): SyncRecord? =
        buildTxtSyncRecord(book, webDavConfig, engine.currentLocator.value, updatedAtOverride)

    fun buildInitialSyncRecord(): SyncRecord? =
        buildInitialTxtSyncRecord(book, webDavConfig, engine.currentLocator.value)

    fun showBoundaryHint(msg: String) {
        periphery.boundaryNotice = msg
    }

    LaunchedEffect(periphery.boundaryNotice) {
        if (periphery.boundaryNotice != null) {
            delay(1400L)
            periphery.boundaryNotice = null
        }
    }

    TxtReaderLifecycleEffects(
        context = context,
        lifecycleOwner = lifecycleOwner,
        scope = scope,
        book = book,
        engine = engine,
        volumeKeyTurn = currentSettings.volumeKeyTurn,
        volumeKeyInvert = currentSettings.volumeKeyInvert,
        isTtsPlaying = isTtsPlaying,
        isAppResumed = isAppResumed,
        hasBlockingOverlayProvider = { periphery.hasBlockingOverlay(showHud, activeSheet) },
        onMarkUserNavigated = { hasUserNavigated = true },
        auditReady = state.pages.isNotEmpty() && !state.isLoading,
        currentChapterIndex = state.currentChapterIndex,
        currentPageIndex = state.currentPageIndex,
        totalPages = state.pages.size,
        columnCount = state.typography.columnCount,
        pageTurnMode = pageTurnMode,
        themePalette = themePalette,
        viewportSize = viewportSize,
        safeTopPx = safeTopPx,
        safeBottomPx = safeBottomPx,
        pageTurnViewRef = pageTurnViewRef,
        onRegisterOverlayDismiss = onRegisterOverlayDismiss,
        dismissTopOverlay = {
            periphery.dismissTopOverlay(
                showHud = showHud,
                activeSheet = activeSheet,
                onClearHud = { showHud = false },
                onClearSheet = { activeSheet = ReaderHudSheet.NONE },
            )
        },
        hasUserNavigatedProvider = { hasUserNavigated },
        hasConflictPromptProvider = { periphery.conflictPrompt != null },
        onFlushProgress = { latestOnFlushProgress(it) },
        buildSyncRecordNow = { buildCurrentSyncRecord() },
        uploader = uploader,
    )

    var onlineRetryTick by remember(book.bookId) { mutableStateOf(0) }
    var isInitialOpening by remember(book.bookId, onlineRetryTick) { mutableStateOf(true) }

    LaunchedEffect(state.currentChapterIndex, state.currentChapterText, state.pages.size) {
        if (state.currentChapterText.isNotBlank() && state.pages.isNotEmpty()) {
            periphery.chapterError = null
        }
    }

    // Open book with saved Locator so first frame lands directly on restored chapter/offset
    LaunchedEffect(book.bookId, book.localPath, onlineRetryTick) {
        offscreenCache.invalidateAll()
        pageTurnViewRef?.resetScrollOffset()
        periphery.chapterError = null
        isInitialOpening = true
        try {
            if (book.format == BookFormat.WEB) {
                periphery.chapterError = "当前版本仅支持本地书籍阅读"
            } else if (!book.localPath.isNullOrBlank()) {
                engine.open(book, book.currentLocator)
                val safeRegex = com.omnireader.core.model.validateCustomChapterRegex(book.chapterRegexOverride)
                if (safeRegex != null) {
                    engine.reloadWithCharset(
                        charsetName = book.charset,
                        overrideRules = com.omnireader.engine.reader.txt.TxtChapterRules.withCustomPattern(safeRegex),
                    )
                }
            } else if (fallbackSampleText != null) {
                engine.openWithRawText(book, fallbackSampleText, book.currentLocator)
            } else {
                engine.open(book, book.currentLocator)
            }
        } catch (err: Throwable) {
            periphery.chapterError = "加载失败：${err.message?.takeIf { it.isNotBlank() } ?: "请重试"}"
        } finally {
            isInitialOpening = false
        }

        if (syncCoordinator != null && webDavConfig != null) {
            val localRecord = buildInitialSyncRecord()
            when (val outcome = syncCoordinator.syncBook(localRecord, book.bookId)) {
                is SyncOutcome.PromptRemoteJump -> periphery.conflictPrompt = outcome
                is SyncOutcome.AppliedRemoteSilent -> {
                    val target = resolveWebTargetLocator(outcome.remoteRecord.locator)
                    settledInitialPos = (target.chapterIndex ?: 0) to (target.charOffset ?: 0)
                    offscreenCache.invalidateAll()
                    pageTurnViewRef?.resetScrollOffset()
                    engine.goTo(target)
                    latestOnSaveProgress(target)
                }
                else -> Unit
            }
        }
        initialSyncDone = true
    }

    // Persist reading progress locally on every page/chapter/offset change + schedule WebDAV upload
    LaunchedEffect(locator?.chapterIndex, locator?.charOffset, locator?.progressRatio, initialSyncDone) {
        val loc = locator ?: return@LaunchedEffect
        val pos = (loc.chapterIndex ?: 0) to (loc.charOffset ?: 0)
        if (!hasUserNavigated) {
            if (!initialSyncDone || state.pages.isEmpty()) {
                settledInitialPos = pos
                return@LaunchedEffect
            }
            if (settledInitialPos == null || settledInitialPos == pos) {
                settledInitialPos = pos
                return@LaunchedEffect
            }
            hasUserNavigated = true
        }
        if (state.pages.isNotEmpty()) {
            latestOnSaveProgress(loc)
        }
        val record = buildCurrentSyncRecord()
        if (record != null && periphery.conflictPrompt == null) {
            uploader?.scheduleUpload(record)
        }
    }

    DisposableEffect(book.bookId) {
        onDispose {
            offscreenCache.release()
            if (hasUserNavigated) {
                engine.currentLocator.value?.let { latestOnFlushProgress(it) }
                val finalRecord = buildCurrentSyncRecord()
                if (finalRecord != null && periphery.conflictPrompt == null) {
                    uploader?.flushNow(finalRecord)
                }
            }
            uploader?.close()
            kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.Dispatchers.IO + kotlinx.coroutines.SupervisorJob()).launch {
                engine.close()
            }
        }
    }

    val textSizePx = with(density) { currentSettings.fontSizeSp.toFloat().sp.toPx() }
    val resolvedTypeface = remember(currentSettings.fontFamily, periphery.customFonts) {
        fontManager.resolveTypefaceSync(currentSettings.fontFamily, periphery.customFonts)
    }
    val measurePaint = remember(textSizePx, resolvedTypeface) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = textSizePx
            typeface = resolvedTypeface
        }
    }
    // Bind drawing paint to the engine's actually paginated typography so body text
    // never renders at the new font size against stale line breaks while updateLayout runs.
    val committedFontSizeSp = if (state.pages.isNotEmpty() && state.typography.fontSizeSp > 0f) {
        state.typography.fontSizeSp
    } else {
        currentSettings.fontSizeSp.toFloat()
    }
    val committedFontFamily = if (state.pages.isNotEmpty() && state.typography.fontFamilyKey.isNotBlank()) {
        state.typography.fontFamilyKey
    } else {
        currentSettings.fontFamily
    }
    val committedTextSizePx = with(density) { committedFontSizeSp.sp.toPx() }
    val committedTypeface = remember(committedFontFamily, periphery.customFonts) {
        fontManager.resolveTypefaceSync(committedFontFamily, periphery.customFonts)
    }
    val bodyPaint = remember(committedTextSizePx, resolvedTxtColors.textInt, committedTypeface) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = committedTextSizePx
            color = resolvedTxtColors.textInt
            typeface = committedTypeface
        }
    }
    val metaPaint = remember(density, resolvedTxtColors.metaInt) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = with(density) { 12.sp.toPx() }
            color = resolvedTxtColors.metaInt
        }
    }
    val latestBodyPaint by rememberUpdatedState(bodyPaint)
    val reanchoredHighlights = remember(periphery.highlightNotes, state.currentChapterIndex, state.currentChapterText) {
        reanchorChapterHighlights(state.currentChapterText, periphery.highlightNotes, state.currentChapterIndex)
    }
    val latestHighlights by rememberUpdatedState(reanchoredHighlights)
    val measurer = remember(measurePaint) { AndroidTextMeasurer(measurePaint) }

    // Re-paginate only when unified layoutSignature, viewport, or measurer changes
    LaunchedEffect(
        layoutSpec.layoutSignature,
        viewportSize,
        measurer,
    ) {
        val configSquare = configuration.screenWidthDp == configuration.screenHeightDp
        val orientationMatchesConfig = configSquare ||
            ((viewportSize.width >= viewportSize.height) == (configuration.screenWidthDp >= configuration.screenHeightDp))
        if (viewportSize.width > 0 && viewportSize.height > 0 && orientationMatchesConfig) {
            val horizontalMarginDp = (currentSettings.horizontalMarginDp ?: 24.0).toFloat().coerceIn(12f, 40f)
            val horizontalMarginPx = with(density) { horizontalMarginDp.dp.toPx() }
            val minSpineMarginPx = with(density) { 8.dp.toPx() }
            val effectiveTypography = state.typography.copy(
                fontSizeSp = currentSettings.fontSizeSp.toFloat(),
                lineSpacingMultiplier = currentSettings.lineHeightMultiplier.toFloat(),
                paragraphSpacingPx = with(density) { currentSettings.paragraphSpacingDp.toFloat().dp.toPx() },
                firstLineIndentEm = if (currentSettings.firstLineIndent) 2 else 0,
                paddingHorizontalPx = horizontalMarginPx,
                paddingVerticalPx = with(density) { 28.dp.toPx() },
                columnGutterPx = com.omnireader.engine.reader.txt.resolveSymmetricDualColumnGutter(horizontalMarginPx, minSpineMarginPx),
                columnCount = targetColumnCount,
                fontFamilyKey = currentSettings.fontFamily,
                safeTopPx = safeTopPx,
                safeBottomPx = safeBottomPx,
            )
            engine.updateLayout(
                viewportWidthPx = viewportSize.width.toFloat(),
                viewportHeightPx = viewportSize.height.toFloat(),
                measurer = measurer,
                typography = effectiveTypography,
            )
            offscreenCache.invalidateAll()
            pageTurnViewRef?.resetScrollOffset()
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(resolvedTxtColors.bgInt)),
    ) {
        val errorMsg = state.errorMessage
        if (errorMsg != null) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(text = errorMsg, color = MaterialTheme.colorScheme.error)
                    Spacer(modifier = Modifier.height(12.dp))
                    Button(onClick = onBack) { Text("返回书架") }
                }
            }
        } else {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { viewCtx ->
                    NativePageTurnView(viewCtx).apply {
                        val scrollStreamCache = AndroidScrollStreamCache()
                        hasOverlayProvider = { latestHasOverlay }
                        scrollContextProvider = {
                            scrollStreamCache.buildContext(
                                engine = engine,
                                bookTitle = latestBookTitle,
                                bodyPaint = latestBodyPaint,
                                highlights = latestHighlights,
                            )
                        }
                        onScrollSyncPage = { pageIdx ->
                            hasUserNavigated = true
                            engine.syncScrollPageIndex(pageIdx)
                            engine.currentLocator.value?.let { latestOnSaveProgress(it) }
                        }
                        onScrollCrossChapterSync = { forward ->
                            if (engine.stepScrollChapterSync(forward)) {
                                hasUserNavigated = true
                                engine.currentLocator.value?.let { latestOnSaveProgress(it) }
                                scrollStreamCache.buildContext(
                                    engine = engine,
                                    bookTitle = latestBookTitle,
                                    bodyPaint = latestBodyPaint,
                                    highlights = latestHighlights,
                                )
                            } else {
                                null
                            }
                        }
                        onViewportChanged = { w, h ->
                            if (abs(w - viewportSize.width) > 1 || abs(h - viewportSize.height) > 1) {
                                viewportSize = IntSize(w, h)
                            }
                        }
                        onDismissOverlayOnDrag = {
                            if (activeSheet != ReaderHudSheet.NONE) {
                                activeSheet = ReaderHudSheet.NONE
                            }
                            if (showHud) {
                                showHud = false
                            }
                        }
                        onTapPoint = { xPx, yPx ->
                            val curState = engine.state.value
                            val hlHit = hitTestHighlightOnSpread(
                                snapshot = curState.frameSlots.current,
                                highlights = latestHighlights,
                                typography = curState.typography,
                                viewportWidthPx = width.toFloat(),
                                tapXPx = xPx,
                                tapYPx = yPx,
                            )
                            if (hlHit != null) {
                                showHud = false
                                activeSheet = ReaderHudSheet.NONE
                                periphery.editingHighlightTarget = hlHit
                                true
                            } else {
                                false
                            }
                        }
                        onTapAction = { action ->
                            when (action) {
                                ReaderTapAction.DISMISS_OVERLAY -> {
                                    if (periphery.longPressedParagraph != null) {
                                        periphery.longPressedParagraph = null
                                        periphery.isDraggingSelection = false
                                    } else if (activeSheet != ReaderHudSheet.NONE) {
                                        activeSheet = ReaderHudSheet.NONE
                                    } else {
                                        showHud = false
                                    }
                                }
                                ReaderTapAction.TOGGLE_HUD -> showHud = true
                                else -> Unit
                            }
                        }
                        onBoundaryHit = { isFirst ->
                            val curState = engine.state.value
                            val atRealBoundary = if (isFirst) {
                                curState.currentChapterIndex <= 0 && curState.currentPageIndex <= 0
                            } else {
                                (curState.chapters.isEmpty() || curState.currentChapterIndex >= curState.chapters.lastIndex) &&
                                    (curState.pages.isEmpty() || curState.currentPageIndex + curState.typography.columnCount >= curState.pages.size)
                            }
                            if (atRealBoundary) {
                                showBoundaryHint(if (isFirst) "已是第一页" else "已是最后一页")
                            } else {
                                periphery.chapterError = null
                                periphery.boundaryNotice = null
                                hasUserNavigated = true
                                scope.launch {
                                    if (isFirst) engine.previousPage() else engine.nextPage()
                                }
                            }
                        }
                        onLongPressPoint = { xPx, yPx ->
                            val curState = engine.state.value
                            val target = hitTestWordOrPhraseOnSpread(
                                snapshot = curState.frameSlots.current,
                                chapterText = curState.currentChapterText,
                                typography = curState.typography,
                                viewportWidthPx = width.toFloat(),
                                tapXPx = xPx,
                                tapYPx = yPx,
                            )
                            if (target != null) {
                                showHud = false
                                activeSheet = ReaderHudSheet.NONE
                                val anchorIdx = hitTestCharOffsetOnSpread(
                                    snapshot = curState.frameSlots.current,
                                    chapterText = curState.currentChapterText,
                                    typography = curState.typography,
                                    viewportWidthPx = width.toFloat(),
                                    tapXPx = xPx,
                                    tapYPx = yPx,
                                )
                                periphery.selectionAnchorOffset = if (anchorIdx >= 0) anchorIdx else target.startCharOffset
                                periphery.isDraggingSelection = true
                                periphery.longPressedParagraph = target
                            }
                        }
                        var lastAutoNextPageMs = 0L
                        onLongPressMovePoint = { xPx, yPx ->
                            val curState = engine.state.value
                            val anchorIdx = periphery.selectionAnchorOffset
                            if (anchorIdx >= 0) {
                                val hitIdx = hitTestCharOffsetOnSpread(
                                    snapshot = curState.frameSlots.current,
                                    chapterText = curState.currentChapterText,
                                    typography = curState.typography,
                                    viewportWidthPx = width.toFloat(),
                                    tapXPx = xPx,
                                    tapYPx = yPx,
                                )
                                if (hitIdx >= 0) {
                                    val updated = buildSelectionTargetFromOffsets(
                                        snapshot = curState.frameSlots.current,
                                        chapterText = curState.currentChapterText,
                                        anchorOffset = anchorIdx,
                                        currentOffset = hitIdx,
                                        anchorXPx = xPx,
                                        anchorYPx = yPx,
                                    )
                                    if (updated != null) {
                                        val nowMs = System.currentTimeMillis()
                                        val edgeZonePx = 44f * resources.displayMetrics.density
                                        if (hitIdx >= anchorIdx &&
                                            nowMs - lastAutoNextPageMs >= 750L &&
                                            shouldAutoTurnNextPageForSelection(
                                                snapshot = curState.frameSlots.current,
                                                chapterText = curState.currentChapterText,
                                                typography = curState.typography,
                                                viewportWidthPx = width.toFloat(),
                                                viewportHeightPx = height.toFloat(),
                                                pointerXPx = xPx,
                                                pointerYPx = yPx,
                                                edgeZonePx = edgeZonePx,
                                            )
                                        ) {
                                            lastAutoNextPageMs = nowMs
                                            periphery.longPressedParagraph = extendSelectionToNextPage(
                                                updated,
                                                curState.currentChapterText,
                                                curState.frameSlots.current,
                                            )
                                            scope.launch { engine.nextPage() }
                                        } else {
                                            periphery.longPressedParagraph = updated
                                        }
                                    }
                                }
                            }
                        }
                        onLongPressEnd = {
                            lastAutoNextPageMs = 0L
                            periphery.isDraggingSelection = false
                        }
                        onCommitTurnSync = { forward ->
                            val step = engine.stepPageSync(forward)
                            when (step.status) {
                                com.omnireader.engine.reader.txt.SyncStepStatus.STEPPED -> {
                                    hasUserNavigated = true
                                    engine.currentLocator.value?.let { latestOnSaveProgress(it) }
                                    step.frameSlots
                                }
                                com.omnireader.engine.reader.txt.SyncStepStatus.NEEDS_ASYNC_LOAD -> {
                                    periphery.chapterError = null
                                    scope.launch {
                                        if (forward) engine.nextPage() else engine.previousPage()
                                    }
                                    null
                                }
                                com.omnireader.engine.reader.txt.SyncStepStatus.AT_BOUNDARY -> null
                            }
                        }
                        liveSlotsProvider = { engine.state.value.frameSlots }
                        onScrollShiftSync = { forward ->
                            val step = engine.stepPageSync(forward)
                            when (step.status) {
                                com.omnireader.engine.reader.txt.SyncStepStatus.STEPPED -> {
                                    hasUserNavigated = true
                                    engine.currentLocator.value?.let { latestOnSaveProgress(it) }
                                    step.frameSlots
                                }
                                com.omnireader.engine.reader.txt.SyncStepStatus.NEEDS_ASYNC_LOAD -> {
                                    periphery.chapterError = null
                                    scope.launch {
                                        if (forward) engine.nextPage() else engine.previousPage()
                                    }
                                    null
                                }
                                com.omnireader.engine.reader.txt.SyncStepStatus.AT_BOUNDARY -> null
                            }
                        }
                        pageTurnViewRef = this
                    }
                },
                update = { view ->
                    pageTurnViewRef = view
                    view.leftTapNextPage = currentSettings.leftTapNextPage
                    offscreenCache.setAnnotationRenderState(
                        highlights = reanchoredHighlights,
                        searchPulseChapter = periphery.searchPulseChapter,
                        searchPulseStart = periphery.searchPulseRange?.first ?: -1,
                        searchPulseEnd = periphery.searchPulseRange?.last ?: -1,
                        revision = periphery.annotationRevision,
                    )
                    view.bind(
                        cache = offscreenCache,
                        slots = state.frameSlots,
                        typography = state.typography,
                        theme = themePalette,
                        mode = pageTurnMode,
                        bodyPaint = bodyPaint,
                        metaPaint = metaPaint,
                    )
                    if (OmniAuditBridge.enabled) {
                        view.syncAuditScrub(OmniAuditBridge.scrubFlow.value)
                        view.syncAuditDragPath(OmniAuditBridge.dragPathFlow.value)
                    }
                },
            )
            TxtLoadingAndEmptyOverlay(
                book = book,
                isInitialOpening = isInitialOpening,
                isEngineLoading = state.isLoading,
                hasPages = state.pages.isNotEmpty() && viewportSize.width > 0 && viewportSize.height > 0,
                chapterError = periphery.chapterError,
                resolvedTxtColors = resolvedTxtColors,
                onRetry = { onlineRetryTick++ },
                onBack = onBack,
            )
        }

        TxtReaderOverlaysHost(
            context = context,
            scope = scope,
            book = book,
            bookFingerprint = bookFingerprint,
            engine = engine,
            state = state,
            locator = locator,
            periphery = periphery,
            offscreenCache = offscreenCache,
            pageTurnViewRef = pageTurnViewRef,
            viewportSize = viewportSize,
            persistenceCoordinator = persistenceCoordinator,
            webDavConfig = webDavConfig,
            fontManager = fontManager,
            fontImportLauncher = fontImportLauncher,
            currentSettings = currentSettings,
            themePalette = themePalette,
            activeCustomTheme = activeCustomTheme,
            resolvedTxtColors = resolvedTxtColors,
            customThemes = customThemes,
            targetColumnCount = targetColumnCount,
            canUseDualColumn = canUseDualColumn,
            pageTurnMode = pageTurnMode,
            showHud = showHud,
            activeSheet = activeSheet,
            lastDayThemeWire = lastDayThemeWire,
            isInitialOpening = isInitialOpening,
            isAppResumed = isAppResumed,
            onShowHudChange = { showHud = it },
            onActiveSheetChange = { activeSheet = it },
            onThemePaletteChange = { themePalette = it },
            onLastDayThemeWireChange = { lastDayThemeWire = it },
            onPageTurnModeChange = { pageTurnMode = it },
            onAcceptRemoteConflict = { pendingConflict ->
                val target = resolveWebTargetLocator(pendingConflict.locator)
                periphery.conflictPrompt = null
                settledInitialPos = (target.chapterIndex ?: 0) to (target.charOffset ?: 0)
                hasUserNavigated = false
                offscreenCache.invalidateAll()
                pageTurnViewRef?.resetScrollOffset()
                scope.launch { engine.goTo(target) }
            },
            onBookMetadataUpdated = onBookMetadataUpdated,
            persistSettingsUpdate = ::persistSettingsUpdate,
            showBoundaryHint = ::showBoundaryHint,
            handleRequestBack = ::handleRequestBack,
            onPromoteToBookshelf = onPromoteToBookshelf,
            onUpsertCustomTheme = onUpsertCustomTheme,
            onDeleteCustomTheme = onDeleteCustomTheme,
            onOpenReplaceRulesClick = onOpenReplaceRulesClick,
            onStartTts = onStartTts,
            onSaveProgress = { latestOnSaveProgress(it) },
            onBack = onBack,
        )
    }
}
