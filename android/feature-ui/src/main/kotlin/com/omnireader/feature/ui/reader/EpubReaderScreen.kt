package com.omnireader.feature.ui.reader

import android.annotation.SuppressLint
import android.graphics.Paint
import android.util.Log
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawing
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingJumpPoint
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ScreenLayoutPolicy
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.core.sync.DebouncedSyncUploader
import com.omnireader.core.sync.SyncCoordinator
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.epub.EpubCfi
import com.omnireader.engine.reader.epub.EpubCustomThemeColors
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.EpubRenderConfig
import com.omnireader.engine.reader.epub.EpubTheme
import com.omnireader.engine.reader.epub.NoOpEpubWebBridge
import com.omnireader.engine.reader.txt.ChapterContentSource
import com.omnireader.engine.reader.txt.RenderedImageBlock
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TypographyConfig
import com.omnireader.feature.ui.tts.TtsChapterProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.ceil

@SuppressLint("SetJavaScriptEnabled")
private const val EPUB_LOG_TAG = "OmniEpubHost"

@Composable
fun EpubReaderScreen(
    book: Book,
    engine: EpubReaderEngine,
    defaultDualColumn: Boolean,
    readerSettings: ReaderSettings = ReaderSettings(),
    onUpdateReaderSettings: (ReaderSettings) -> Unit = {},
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
    val context = LocalContext.current
    val density = LocalDensity.current
    val configuration = LocalConfiguration.current
    val layoutDirection = LocalLayoutDirection.current
    val safeDrawingPadding = WindowInsets.safeDrawing.asPaddingValues()
    val safeInsetLeftPx = ceil(safeDrawingPadding.calculateLeftPadding(layoutDirection).value.toDouble())
        .toInt()
        .coerceAtLeast(0)
    val safeInsetRightPx = ceil(safeDrawingPadding.calculateRightPadding(layoutDirection).value.toDouble())
        .toInt()
        .coerceAtLeast(0)
    val safeTopPx = with(density) { safeDrawingPadding.calculateTopPadding().toPx() }.coerceAtLeast(0f)
    val safeBottomPx = with(density) { safeDrawingPadding.calculateBottomPadding().toPx() }.coerceAtLeast(0f)
    val screenWidthDp = configuration.screenWidthDp.toDouble()
    val screenHeightDp = configuration.screenHeightDp.toDouble()
    val lifecycleOwner = LocalLifecycleOwner.current
    val state by engine.state.collectAsState()
    val locator by engine.currentLocator.collectAsState()
    val purifiedEngine = remember(book.bookId) { TxtReaderEngine() }
    val purifiedState by purifiedEngine.state.collectAsState()
    val purifiedLocator by purifiedEngine.currentLocator.collectAsState()
    val purifiedOffscreenCache = remember(book.bookId) { AndroidTxtOffscreenSlotCache() }
    var purifiedViewRef by remember(book.bookId) { mutableStateOf<NativePageTurnView?>(null) }
    LaunchedEffect(ttsHighlightChapterIndex, ttsHighlightStartOffset, ttsHighlightEndOffset) {
        purifiedOffscreenCache.setTtsHighlight(
            chapterIndex = ttsHighlightChapterIndex,
            startCharOffset = ttsHighlightStartOffset,
            endCharOffset = ttsHighlightEndOffset,
        )
        purifiedViewRef?.invalidate()
    }
    LaunchedEffect(ttsFollowChapterIndex, ttsFollowCharOffset, purifiedState.chapters.size) {
        if (ttsFollowChapterIndex < 0 || ttsFollowCharOffset < 0 || purifiedState.chapters.isEmpty()) return@LaunchedEffect
        val curState = purifiedEngine.state.value
        val curPages = curState.activePages
        val inCurrentSpread = curState.currentChapterIndex == ttsFollowChapterIndex &&
            curPages.isNotEmpty() &&
            ttsFollowCharOffset >= curPages.first().startCharOffset &&
            ttsFollowCharOffset < curPages.last().endCharOffset
        if (!inCurrentSpread) {
            purifiedOffscreenCache.invalidateAll()
            purifiedViewRef?.resetScrollOffset()
            purifiedEngine.goToChapter(ttsFollowChapterIndex, ttsFollowCharOffset)
        }
    }
    var purifiedViewportSize by remember(book.bookId) { mutableStateOf(IntSize.Zero) }
    val (authoritativeWidthDp, authoritativeHeightDp) = ScreenLayoutPolicy.resolveAuthoritativeViewportDp(
        measuredWidthPx = purifiedViewportSize.width,
        measuredHeightPx = purifiedViewportSize.height,
        density = density.density,
        configWidthDp = screenWidthDp,
        configHeightDp = screenHeightDp,
    )
    val layoutSpec = ScreenLayoutPolicy.resolveReaderLayoutSpec(
        viewportWidthDp = authoritativeWidthDp,
        viewportHeightDp = authoritativeHeightDp,
        dualColumnMode = readerSettings.dualColumnMode,
        pageTurnMode = state.renderConfig.pageTurnMode,
        fontSizeSp = state.renderConfig.fontSizePx.toDouble(),
        lineHeightMultiplier = state.renderConfig.lineHeight,
        horizontalMarginDp = state.renderConfig.marginPx.toDouble(),
        paragraphSpacingEm = state.renderConfig.paragraphSpacingEm,
        firstLineIndent = state.renderConfig.firstLineIndent,
        fontFamily = state.renderConfig.fontFamily,
        themeSignature = state.renderConfig.themeWire.ifBlank { state.renderConfig.theme.wireValue },
        safeTopPx = safeTopPx,
        safeBottomPx = safeBottomPx,
        safeLeftPx = safeInsetLeftPx,
        safeRightPx = safeInsetRightPx,
    )
    val canUseDualColumn = layoutSpec.canUseDualColumn
    val effectiveColumnCount = layoutSpec.effectiveColumnCount
    var activePurifiedSource by remember(book.bookId) { mutableStateOf<ChapterContentSource?>(null) }
    var readerNotice by remember { mutableStateOf<String?>(null) }
    val holder = remember(book.bookId) {
        EpubReaderStateHolder(
            bookId = book.bookId,
            initialThemeWire = readerSettings.theme,
            hasSyncCoordinator = syncCoordinator != null && webDavConfig != null,
        )
    }
    val fontManager = remember(context) { AndroidCustomFontManager(context) }
    val customFontsState = holder.customFontsState
    var customFonts by customFontsState
    var extractedDir by remember(book.bookId, book.localPath) { mutableStateOf<File?>(null) }
    val illustrationCache = remember(book.bookId) { EpubIllustrationBitmapCache(extractedRootProvider = { extractedDir }) }
    var illustrationRefreshTick by remember(book.bookId) { mutableStateOf(0) }
    var lightboxImage by remember(book.bookId) { mutableStateOf<RenderedImageBlock?>(null) }
    var jumpBackStack by remember(book.bookId) { mutableStateOf<List<ReadingJumpPoint>>(emptyList()) }
    val scope = rememberCoroutineScope()
    val latestOnSaveProgress by rememberUpdatedState(onSaveProgress)
    val latestOnFlushProgress by rememberUpdatedState(onFlushProgress)
    val latestReaderSettings by rememberUpdatedState(readerSettings)
    val latestOnUpdateReaderSettings by rememberUpdatedState(onUpdateReaderSettings)

    LaunchedEffect(purifiedEngine, illustrationCache) {
        purifiedEngine.setImageAspectRatioProvider { illustrationCache.getAspectRatio(it) }
        purifiedOffscreenCache.setIllustrationCache(illustrationCache)
    }

    EpubReplaceAndScriptEffect(
        book = book,
        purifiedEngine = purifiedEngine,
        replaceRules = replaceRules,
        replaceRulesRevision = replaceRulesRevision,
        bookReplaceEnabled = bookReplaceEnabled,
        chineseConversionMode = readerSettings.chineseConversionMode,
        purifiedOffscreenCache = purifiedOffscreenCache,
        purifiedViewRef = purifiedViewRef,
    )

    LaunchedEffect(readerNotice) {
        if (readerNotice != null) {
            delay(1600L)
            readerNotice = null
        }
    }

    EpubAuditBridgeEffect(
        book = book,
        state = state,
        purifiedEngine = purifiedEngine,
        purifiedState = purifiedState,
        purifiedViewRef = purifiedViewRef,
        authoritativeWidthDp = authoritativeWidthDp,
        authoritativeHeightDp = authoritativeHeightDp,
        safeTopPx = safeTopPx,
        safeBottomPx = safeBottomPx,
        safeInsetLeftPx = safeInsetLeftPx,
        safeInsetRightPx = safeInsetRightPx,
    )

    fun showNoticeHint(msg: String) {
        readerNotice = msg
    }

    val fontImportLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument(),
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val imported = fontManager.importFromUri(uri)
                val updatedFonts = fontManager.listFonts()
                customFonts = updatedFonts
                if (imported != null) {
                    val fontSpec = fontManager.resolveVirtualFontSpecSync("custom:${imported.fontId}", updatedFonts)
                    val nextCfg = state.renderConfig.copy(
                        fontFamily = "custom:${imported.fontId}",
                        customFontUrl = fontSpec?.first ?: "",
                        customFontFormat = fontSpec?.second ?: "",
                    )
                    engine.updateRenderConfig(nextCfg)
                    latestOnUpdateReaderSettings(
                        latestReaderSettings.copy(fontFamily = nextCfg.fontFamily).clamped(),
                    )
                    showNoticeHint("已导入字体：${imported.displayName}")
                } else {
                    showNoticeHint("仅支持有效的 .ttf / .otf 字体文件")
                }
            }
        }
    }

    EpubCustomFontEffect(
        fontManager = fontManager,
        engine = engine,
        state = state,
        customFonts = customFonts,
        onCustomFontsLoaded = { customFonts = it },
        activeSheet = holder.activeSheetState.value,
        customStylingEnabled = readerSettings.featureModules.statsAndCustomStylingEnabled,
    )

    fun mapSettingsToRenderConfig(settings: ReaderSettings, currentFlow: String): EpubRenderConfig {
        val fontSpec = fontManager.resolveVirtualFontSpecSync(settings.fontFamily, customFonts)
        return EpubRenderConfig.fromReaderSettings(
            settings = settings,
            defaultDualColumn = ScreenLayoutPolicy.supportsDualColumn(authoritativeWidthDp, authoritativeHeightDp),
            currentFlow = currentFlow,
            safeInsetLeftPx = safeInsetLeftPx,
            safeInsetRightPx = safeInsetRightPx,
            customThemes = customThemes,
        ).copy(
            columnCount = ScreenLayoutPolicy.resolveEffectiveColumnCount(
                widthVp = authoritativeWidthDp,
                heightVp = authoritativeHeightDp,
                dualColumnMode = settings.dualColumnMode,
            ),
            safeInsetLeftPx = safeInsetLeftPx,
            safeInsetRightPx = safeInsetRightPx,
            customFontUrl = fontSpec?.first ?: "",
            customFontFormat = fontSpec?.second ?: "",
        )
    }

    fun applyAndPersistConfig(updated: EpubRenderConfig, explicitDualColumnMode: String? = null) {
        val nextDualMode = explicitDualColumnMode ?: latestReaderSettings.dualColumnMode
        val enforcedCols = ScreenLayoutPolicy.resolveEffectiveColumnCount(
            widthVp = authoritativeWidthDp,
            heightVp = authoritativeHeightDp,
            dualColumnMode = nextDualMode,
        )
        val fontSpec = fontManager.resolveVirtualFontSpecSync(updated.fontFamily, customFonts)
        val coerced = updated.copy(
            columnCount = enforcedCols,
            safeInsetLeftPx = safeInsetLeftPx,
            safeInsetRightPx = safeInsetRightPx,
            customFontUrl = fontSpec?.first ?: "",
            customFontFormat = fontSpec?.second ?: "",
        )
        val prevCfg = state.renderConfig
        val geometryChanged =
            prevCfg.fontSizePx != coerced.fontSizePx ||
                prevCfg.lineHeight != coerced.lineHeight ||
                prevCfg.marginPx != coerced.marginPx ||
                prevCfg.paragraphSpacingEm != coerced.paragraphSpacingEm ||
                prevCfg.firstLineIndent != coerced.firstLineIndent ||
                prevCfg.fontFamily != coerced.fontFamily ||
                prevCfg.columnCount != coerced.columnCount ||
                prevCfg.pageTurnMode != coerced.pageTurnMode
        engine.updateRenderConfig(coerced)
        if (!geometryChanged) {
            purifiedViewRef?.invalidate()
        }
        latestOnUpdateReaderSettings(
            latestReaderSettings.copy(
                theme = coerced.themeWire.ifBlank { coerced.theme.wireValue },
                fontSizeSp = coerced.fontSizePx.toDouble(),
                lineHeightMultiplier = coerced.lineHeight,
                horizontalMarginDp = coerced.marginPx.toDouble(),
                paragraphSpacingEm = coerced.paragraphSpacingEm,
                firstLineIndent = coerced.firstLineIndent,
                fontFamily = coerced.fontFamily,
                pageTurnMode = coerced.pageTurnMode,
                typographyMode = "purified",
                dualColumnMode = nextDualMode,
            ).clamped(),
        )
    }

    var isExtracting by remember(book.bookId, book.localPath) { mutableStateOf(false) }
    val showHudState = holder.showHudState
    var showHud by showHudState
    val activeSheetState = holder.activeSheetState
    var activeSheet by activeSheetState
    val lastDayThemeWireState = holder.lastDayThemeWireState
    var lastDayThemeWire by lastDayThemeWireState
    val windowBrightnessState = holder.windowBrightnessState
    var windowBrightness by windowBrightnessState
    var conflictPrompt by remember { mutableStateOf<SyncOutcome.PromptRemoteJump?>(null) }
    var initialSyncDone by remember(book.bookId) { mutableStateOf(syncCoordinator == null || webDavConfig == null) }
    var settledInitialCfi by remember(book.bookId) { mutableStateOf<String?>(null) }
    val hasUserNavigatedState = holder.hasUserNavigatedState
    var hasUserNavigated by hasUserNavigatedState

    val bookFingerprint = book.partialHash?.takeIf { it.isNotBlank() } ?: book.bookId
    val bookmarksState = holder.bookmarksState
    var bookmarks by bookmarksState
    val highlightNotesState = holder.highlightNotesState
    var highlightNotes by highlightNotesState
    val annotationRevisionState = holder.annotationRevisionState
    var annotationRevision by annotationRevisionState
    val searchPulseChapterState = holder.searchPulseChapterState
    var searchPulseChapter by searchPulseChapterState
    val searchPulseRangeState = holder.searchPulseRangeState
    var searchPulseRange by searchPulseRangeState
    var activeFootnotePopup by remember(book.bookId) { mutableStateOf<com.omnireader.core.model.EpubFootnoteEntry?>(null) }
    var currentChapterRawHtml by remember(book.bookId) { mutableStateOf("") }
    var isAppResumed by remember(lifecycleOwner) {
        mutableStateOf(lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    val editingHighlightTargetState = holder.editingHighlightTargetState
    var editingHighlightTarget by editingHighlightTargetState
    val searchQueryState = holder.searchQueryState
    var searchQuery by searchQueryState
    val searchResultsState = holder.searchResultsState
    var searchResults by searchResultsState
    val isSearchingState = holder.isSearchingState
    var isSearching by isSearchingState
    val hasSearchedState = holder.hasSearchedState
    var hasSearched by hasSearchedState
    val searchSeqState = holder.searchSeqState
    var searchSeq by searchSeqState
    val markdownPreviewState = holder.markdownPreviewState
    var markdownPreview by markdownPreviewState

    fun toLegacyHighlights(notes: List<HighlightNoteRecord>): List<HighlightRecord> =
        buildEpubLegacyHighlights(notes)

    LaunchedEffect(book.bookId, persistenceCoordinator) {
        if (persistenceCoordinator != null) {
            val sessionGen = holder.currentGeneration()
            val loadedBm = persistenceCoordinator.loadBookmarks(book.bookId)
            val loadedHl = persistenceCoordinator.loadHighlights(book.bookId)
            if (holder.applyLoadedAnnotations(sessionGen, loadedBm, loadedHl)) {
                val legacyCfiHighlights = toLegacyHighlights(loadedHl)
                if (legacyCfiHighlights.isNotEmpty()) {
                    engine.restoreHighlights(legacyCfiHighlights)
                }
            }
        }
    }

    LaunchedEffect(searchPulseChapter, searchPulseRange) {
        if (searchPulseRange != null) {
            delay(1450L)
            searchPulseRange = null
            searchPulseChapter = -1
            annotationRevision++
        }
    }

    val lruManager = remember(context) { EpubExtractedCache.createLruManager(context.cacheDir) }
    val safeCacheKey = remember(book.bookId) { EpubExtractedCache.sanitizeBookId(book.bookId) }
    val webBridge = remember { NoOpEpubWebBridge() }
    val uploader = remember(syncCoordinator) {
        syncCoordinator?.let { DebouncedSyncUploader(it, debounceMs = 1500L) }
    }

    fun currentActiveLocator(): Locator? = purifiedLocator ?: locator

    fun buildCurrentSyncRecord(updatedAtOverride: Long? = null): SyncRecord? =
        buildEpubSyncRecord(
            book = book,
            webDavConfig = webDavConfig,
            activeLocator = currentActiveLocator(),
            highlights = engine.state.value.highlights,
            updatedAtOverride = updatedAtOverride,
        )

    fun buildInitialSyncRecord(): SyncRecord? {
        val hasLocalProgress = book.currentLocator != null &&
            (book.progressRatio > 0.0 || book.lastReadAt > book.addedAt)
        return if (hasLocalProgress) buildCurrentSyncRecord(updatedAtOverride = book.lastReadAt) else null
    }

    LaunchedEffect(effectiveColumnCount, safeInsetLeftPx, safeInsetRightPx, readerSettings.dualColumnMode) {
        if (
            state.renderConfig.columnCount != effectiveColumnCount ||
            state.renderConfig.safeInsetLeftPx != safeInsetLeftPx ||
            state.renderConfig.safeInsetRightPx != safeInsetRightPx
        ) {
            engine.updateRenderConfig(
                state.renderConfig.copy(
                    columnCount = effectiveColumnCount,
                    safeInsetLeftPx = safeInsetLeftPx,
                    safeInsetRightPx = safeInsetRightPx,
                ),
            )
        }
    }

    var loadErrorMessage by remember(book.bookId) { mutableStateOf<String?>(null) }

    LaunchedEffect(book.bookId, book.localPath) {
        loadErrorMessage = null
        val initialCfg = mapSettingsToRenderConfig(latestReaderSettings, engine.state.value.renderConfig.flow)
        engine.updateRenderConfig(initialCfg)

        val localFile = book.localPath?.let { File(it) }?.takeIf { it.isFile }
        var unpackErrorMessage: String? = null
        val localExtractedDir = if (localFile != null) {
            isExtracting = true
            val dir = withContext(Dispatchers.IO) {
                runCatching {
                    EpubExtractedCache.extractIfNeeded(
                        epubFile = localFile,
                        cacheDir = context.cacheDir,
                        bookId = book.bookId,
                        lruManager = lruManager,
                        format = book.format,
                        fallbackTitle = book.title,
                    )
                }.onFailure { err ->
                    unpackErrorMessage = err.message ?: "无法解析该电子书文件"
                }.getOrNull()
            }
            extractedDir = dir
            isExtracting = false
            dir
        } else {
            extractedDir = null
            null
        }

        if (unpackErrorMessage != null && localExtractedDir == null) {
            val formattedErr = "${book.format.name} 加载失败：$unpackErrorMessage"
            loadErrorMessage = formattedErr
            readerNotice = formattedErr
        }

        var effectiveBook = book
        engine.attachBridge(webBridge)
        engine.updateRenderConfig(initialCfg)
        if (book.format == BookFormat.EPUB) {
            engine.open(book, book.currentLocator)
        } else {
            val extractedPkg = if (localExtractedDir != null) {
                withContext(Dispatchers.IO) {
                    runCatching { EpubExtractedCache.parsePackageFromExtractedDir(localExtractedDir) }.getOrNull()
                }
            } else {
                null
            }
            if (extractedPkg != null && localExtractedDir != null) {
                val resolvedTitle = extractedPkg.title.trim().ifEmpty { book.title }
                val resolvedAuthor = extractedPkg.author.trim().ifEmpty { book.author }
                val cachedCover = if (book.coverUri.isNullOrBlank()) {
                    withContext(Dispatchers.IO) {
                        EpubExtractedCache.cacheCoverFromExtractedDir(
                            filesDir = context.filesDir,
                            bookId = book.bookId,
                            extractedDir = localExtractedDir,
                            pkg = extractedPkg,
                        )
                    }
                } else {
                    book.coverUri
                }
                val needsMetaBackfill = resolvedTitle != book.title ||
                    resolvedAuthor != book.author ||
                    (!cachedCover.isNullOrBlank() && cachedCover != book.coverUri) ||
                    (extractedPkg.spine.size > book.totalChapters)
                if (needsMetaBackfill) {
                    val updatedBook = book.copy(
                        title = resolvedTitle,
                        author = resolvedAuthor,
                        coverUri = cachedCover ?: book.coverUri,
                        totalChapters = maxOf(book.totalChapters, extractedPkg.spine.size),
                    )
                    effectiveBook = updatedBook
                    persistenceCoordinator?.upsertBook(updatedBook)
                    onBookMetadataUpdated(updatedBook)
                }
            }
            engine.openWithPackage(effectiveBook, extractedPkg, effectiveBook.currentLocator)
        }

        val (spineTitles, structuredSource) = buildEpubStructuredChapterSource(
            book = effectiveBook,
            pkg = engine.state.value.epubPackage,
            localExtractedDir = localExtractedDir,
        )
        activePurifiedSource = structuredSource
        if (spineTitles.isNotEmpty()) {
            purifiedEngine.openWithStructuredChapters(effectiveBook, spineTitles, structuredSource, effectiveBook.currentLocator)
        } else if (loadErrorMessage == null) {
            loadErrorMessage = "未能解析 ${book.format.name} 章节结构，请重试或返回书架"
        }

        if (syncCoordinator != null && webDavConfig != null) {
            val localRec = buildInitialSyncRecord()
            when (val outcome = syncCoordinator.syncBook(localRec, book.bookId)) {
                is SyncOutcome.PromptRemoteJump -> conflictPrompt = outcome
                is SyncOutcome.AppliedRemoteSilent -> {
                    settledInitialCfi =
                        "${outcome.remoteRecord.locator.chapterIndex ?: 0}:${outcome.remoteRecord.locator.charOffset ?: 0}"
                    engine.goTo(outcome.remoteRecord.locator)
                    if (spineTitles.isNotEmpty()) {
                        purifiedOffscreenCache.invalidateAll()
                        purifiedViewRef?.resetScrollOffset()
                        purifiedEngine.goTo(outcome.remoteRecord.locator)
                    }
                    latestOnSaveProgress(outcome.remoteRecord.locator)
                }
                else -> Unit
            }
        }
        initialSyncDone = true
    }

    LaunchedEffect(
        locator?.epubCfi,
        locator?.chapterIndex,
        locator?.progressRatio,
        purifiedLocator?.chapterIndex,
        purifiedLocator?.charOffset,
        purifiedState.currentSpreadNumber,
        purifiedState.pages.size,
        purifiedState.totalSpreads,
        initialSyncDone,
        state.isLoading,
        purifiedState.isLoading,
    ) {
        val loc = (purifiedLocator ?: locator) ?: return@LaunchedEffect
        val key = "${loc.chapterIndex ?: 0}:${loc.charOffset ?: 0}"
        val activeLoading = state.isLoading || purifiedState.isLoading || purifiedState.pages.isEmpty()
        if (purifiedState.pages.isNotEmpty()) {
            val zeroBasedPage = (purifiedState.currentSpreadNumber - 1).coerceAtLeast(0)
            val fracFormatted = String.format(java.util.Locale.US, "%.4f", loc.progressRatio)
            Log.d(
                EPUB_LOG_TAG,
                "onRelocate(spine=${loc.chapterIndex ?: 0}, page=$zeroBasedPage/${purifiedState.totalSpreads}, frac=$fracFormatted, title=${loc.chapterTitle.orEmpty()})",
            )
        }
        if (!hasUserNavigated) {
            if (!initialSyncDone || activeLoading) {
                settledInitialCfi = key
                return@LaunchedEffect
            }
            if (settledInitialCfi == null || settledInitialCfi == key) {
                settledInitialCfi = key
                return@LaunchedEffect
            }
            hasUserNavigated = true
        }
        // Debounce DB persistence so rapid page turns coalesce into a single write;
        // ON_STOP and onDispose still flush immediately.
        delay(350L)
        latestOnSaveProgress(loc)
        val rec = buildCurrentSyncRecord()
        if (rec != null && conflictPrompt == null) {
            uploader?.scheduleUpload(rec)
        }
    }

    val resolvedEpubColors = remember(state.renderConfig.themeWire, customThemes) {
        resolveTxtThemeColors(state.renderConfig.themeWire, customThemes)
    }
    val purifiedThemePalette = TxtThemePalette.fromWireValue(state.renderConfig.theme.wireValue)
    val purifiedPageTurnMode = PageTurnMode.fromWireValue(state.renderConfig.pageTurnMode)
    val purifiedTextSizePx = with(density) { state.renderConfig.fontSizePx.toFloat().sp.toPx() }
    val purifiedResolvedTypeface = remember(state.renderConfig.fontFamily, customFonts) {
        fontManager.resolveTypefaceSync(state.renderConfig.fontFamily, customFonts)
    }
    val purifiedMeasurePaint = remember(purifiedTextSizePx, purifiedResolvedTypeface) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = purifiedTextSizePx
            typeface = purifiedResolvedTypeface
        }
    }
    // Bind drawing paint to the engine's actually paginated typography so body text
    // never renders at the new font size against stale line breaks while updateLayout runs.
    val committedFontSizeSp = if (purifiedState.pages.isNotEmpty() && purifiedState.typography.fontSizeSp > 0f) {
        purifiedState.typography.fontSizeSp
    } else {
        state.renderConfig.fontSizePx.toFloat()
    }
    val committedFontFamily = if (purifiedState.pages.isNotEmpty() && purifiedState.typography.fontFamilyKey.isNotBlank()) {
        purifiedState.typography.fontFamilyKey
    } else {
        state.renderConfig.fontFamily
    }
    val committedTextSizePx = with(density) { committedFontSizeSp.sp.toPx() }
    val committedTypeface = remember(committedFontFamily, customFonts) {
        fontManager.resolveTypefaceSync(committedFontFamily, customFonts)
    }
    val purifiedBodyPaint = remember(committedTextSizePx, resolvedEpubColors.textInt, committedTypeface) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = committedTextSizePx
            color = resolvedEpubColors.textInt
            typeface = committedTypeface
        }
    }
    val purifiedMetaPaint = remember(density, resolvedEpubColors.metaInt) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = with(density) { 12.sp.toPx() }
            color = resolvedEpubColors.metaInt
        }
    }
    val purifiedMeasurer = remember(purifiedMeasurePaint) { AndroidTextMeasurer(purifiedMeasurePaint) }

    LaunchedEffect(
        layoutSpec.layoutSignature,
        purifiedViewportSize,
        purifiedMeasurer,
    ) {
        val configSquare = configuration.screenWidthDp == configuration.screenHeightDp
        val orientationMatchesConfig = configSquare ||
            ((purifiedViewportSize.width >= purifiedViewportSize.height) == (configuration.screenWidthDp >= configuration.screenHeightDp))
        if (purifiedViewportSize.width > 0 && purifiedViewportSize.height > 0 && orientationMatchesConfig) {
            val paraDp = (state.renderConfig.fontSizePx * state.renderConfig.paragraphSpacingEm).toFloat()
            val horizontalMarginPx = with(density) { state.renderConfig.marginPx.toFloat().coerceIn(12f, 40f).dp.toPx() }
            val minSpineMarginPx = with(density) { 8.dp.toPx() }
            val cfg = TypographyConfig(
                fontSizeSp = state.renderConfig.fontSizePx.toFloat(),
                lineSpacingMultiplier = state.renderConfig.lineHeight.toFloat(),
                paragraphSpacingPx = with(density) { paraDp.dp.toPx() },
                firstLineIndentEm = if (state.renderConfig.firstLineIndent) 2 else 0,
                paddingHorizontalPx = horizontalMarginPx,
                paddingVerticalPx = with(density) { 28.dp.toPx() },
                columnGutterPx = com.omnireader.engine.reader.txt.resolveSymmetricDualColumnGutter(horizontalMarginPx, minSpineMarginPx),
                columnCount = effectiveColumnCount,
                fontFamilyKey = state.renderConfig.fontFamily,
                safeTopPx = safeTopPx,
                safeBottomPx = safeBottomPx,
            )
            purifiedEngine.updateLayout(
                viewportWidthPx = purifiedViewportSize.width.toFloat(),
                viewportHeightPx = purifiedViewportSize.height.toFloat(),
                measurer = purifiedMeasurer,
                typography = cfg,
            )
            purifiedOffscreenCache.invalidateAll()
            purifiedViewRef?.resetScrollOffset()
        }
    }

    LaunchedEffect(
        purifiedState.frameSlots.current,
        purifiedState.frameSlots.prev,
        purifiedState.frameSlots.next,
        purifiedState.pages,
        state.renderConfig.pageTurnMode,
        extractedDir,
    ) {
        if (extractedDir == null) return@LaunchedEffect
        val decoded = if (state.renderConfig.pageTurnMode == "scroll") {
            val allScrollImages = purifiedState.pages.flatMap { it.images } +
                listOfNotNull(purifiedState.frameSlots.prev, purifiedState.frameSlots.next)
                    .flatMap { it.pages }
                    .flatMap { it.images }
            decodeEpubImagesList(allScrollImages, illustrationCache)
        } else {
            decodeEpubFrameSlotIllustrations(purifiedState.frameSlots, illustrationCache)
        }
        if (decoded.anyDecoded || decoded.aspectChanged) {
            // Run repagination + cache invalidation on screen scope so a neighbor slot
            // update cannot cancel repaginateForUpdatedImages() mid-flight.
            scope.launch {
                purifiedOffscreenCache.setIllustrationCache(illustrationCache)
                if (decoded.aspectChanged) {
                    purifiedEngine.repaginateForUpdatedImages()
                }
                purifiedOffscreenCache.invalidateAll()
                illustrationRefreshTick++
                purifiedViewRef?.invalidate()
            }
        }
    }

    DisposableEffect(Unit) {
        onRegisterOverlayDismiss {
            when {
                lightboxImage != null -> {
                    lightboxImage = null
                    true
                }
                activeFootnotePopup != null -> {
                    activeFootnotePopup = null
                    true
                }
                holder.lookupTarget != null -> {
                    holder.lookupTarget = null
                    true
                }
                markdownPreview != null -> {
                    markdownPreview = null
                    true
                }
                editingHighlightTarget != null -> {
                    editingHighlightTarget = null
                    true
                }
                holder.creatingNoteTarget != null -> {
                    holder.creatingNoteTarget = null
                    true
                }
                holder.longPressedParagraph != null -> {
                    holder.longPressedParagraph = null
                    holder.isDraggingSelection = false
                    true
                }
                activeSheet != ReaderHudSheet.NONE -> {
                    activeSheet = ReaderHudSheet.NONE
                    true
                }
                showHud -> {
                    showHud = false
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
            when (event) {
                Lifecycle.Event.ON_RESUME -> isAppResumed = true
                Lifecycle.Event.ON_PAUSE -> isAppResumed = false
                Lifecycle.Event.ON_STOP -> {
                    isAppResumed = false
                    if (hasUserNavigated) {
                        currentActiveLocator()?.let { latestOnFlushProgress(it) }
                        val finalRec = buildCurrentSyncRecord()
                        if (finalRec != null && conflictPrompt == null) {
                            uploader?.flushNow(finalRec)
                        }
                    }
                }
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    DisposableEffect(book.bookId) {
        onDispose {
            holder.dispose()
            if (hasUserNavigated) {
                currentActiveLocator()?.let { latestOnFlushProgress(it) }
                val finalRec = buildCurrentSyncRecord()
                if (finalRec != null && conflictPrompt == null) {
                    uploader?.flushNow(finalRec)
                }
            }
            uploader?.close()
            illustrationCache.clear()
            purifiedOffscreenCache.release()
            lruManager.unpin(safeCacheKey)
            kotlinx.coroutines.CoroutineScope(Dispatchers.IO + kotlinx.coroutines.SupervisorJob()).launch {
                purifiedEngine.close()
                engine.close()
            }
        }
    }

    val activeCustomTheme = remember(state.renderConfig.themeWire, customThemes) {
        resolveActiveCustomTheme(state.renderConfig.themeWire, customThemes)
    }
    LaunchedEffect(activeCustomTheme) {
        purifiedOffscreenCache.setCustomTheme(activeCustomTheme)
        purifiedViewRef?.invalidate()
    }
    LaunchedEffect(readerSettings.theme, customThemes) {
        val currentCfg = engine.state.value.renderConfig
        val mapped = mapSettingsToRenderConfig(readerSettings, currentCfg.flow)
        val matchedCustom = resolveActiveCustomTheme(mapped.themeWire, customThemes)
        purifiedOffscreenCache.setCustomTheme(matchedCustom)
        if (mapped.themeWire != currentCfg.themeWire || mapped.customThemeColors != currentCfg.customThemeColors) {
            engine.updateRenderConfig(
                currentCfg.copy(
                    theme = mapped.theme,
                    themeWire = mapped.themeWire,
                    customThemeColors = mapped.customThemeColors,
                ),
            )
        }
        purifiedViewRef?.invalidate()
    }
    val themeBgColor = Color(resolvedEpubColors.bgInt)
    val themeBgColorInt = resolvedEpubColors.bgInt
    SystemBarsAppearanceEffect(
        isDarkTheme = resolvedEpubColors.isDark,
        hideSystemBars = shouldHideScrollSystemBars(
            pageTurnMode = state.renderConfig.pageTurnMode,
            hudVisible = showHud || activeSheet != ReaderHudSheet.NONE,
        ),
        keepScreenOn = readerSettings.keepScreenOn,
    )
    EpubVolumeKeyEffect(
        readerSettings = readerSettings,
        isTtsPlaying = isTtsPlaying,
        isAppResumed = isAppResumed,
        hasBlockingOverlay = showHud ||
            activeSheet != ReaderHudSheet.NONE ||
            holder.longPressedParagraph != null ||
            holder.lookupTarget != null ||
            holder.creatingNoteTarget != null ||
            editingHighlightTarget != null ||
            markdownPreview != null ||
            lightboxImage != null ||
            activeFootnotePopup != null ||
            conflictPrompt != null,
        purifiedViewRef = purifiedViewRef,
        purifiedEngine = purifiedEngine,
        scope = scope,
        onMarkUserNavigated = { hasUserNavigated = true },
    )

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(themeBgColor)
            .focusable()
            .onPreviewKeyEvent { keyEvent ->
                if (keyEvent.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (keyEvent.key) {
                    Key.DirectionRight, Key.DirectionDown, Key.PageDown, Key.Spacebar -> {
                        scope.launch { purifiedEngine.nextPage() }
                        true
                    }
                    Key.DirectionLeft, Key.DirectionUp, Key.PageUp -> {
                        scope.launch { purifiedEngine.previousPage() }
                        true
                    }
                    else -> false
                }
            },
    ) {
        val reduceMotion = LocalOmniReduceMotion.current
        val showEpubLoadingVeil = (
            isExtracting ||
                purifiedState.pages.isEmpty() ||
                purifiedViewportSize.width <= 0 ||
                purifiedViewportSize.height <= 0
            ) &&
            state.errorMessage == null &&
            loadErrorMessage == null
        if (!isExtracting && purifiedState.chapters.isNotEmpty()) {
            val reanchoredHighlights = remember(highlightNotes, purifiedState.currentChapterIndex, purifiedState.currentChapterText) {
                reanchorChapterHighlights(purifiedState.currentChapterText, highlightNotes, purifiedState.currentChapterIndex)
            }
            EpubPurifiedReaderPane(
                purifiedEngine = purifiedEngine,
                purifiedState = purifiedState,
                purifiedOffscreenCache = purifiedOffscreenCache,
                illustrationCache = illustrationCache,
                illustrationRefreshTick = illustrationRefreshTick,
                purifiedThemePalette = purifiedThemePalette,
                purifiedPageTurnMode = purifiedPageTurnMode,
                purifiedBodyPaint = purifiedBodyPaint,
                purifiedMetaPaint = purifiedMetaPaint,
                highlightNotes = reanchoredHighlights,
                searchPulseChapter = searchPulseChapter,
                searchPulseRange = searchPulseRange,
                annotationRevision = annotationRevision,
                leftTapNextPage = readerSettings.leftTapNextPage,
                hasOverlay = showHud ||
                    activeSheet != ReaderHudSheet.NONE ||
                    lightboxImage != null ||
                    activeFootnotePopup != null ||
                    holder.lookupTarget != null ||
                    holder.longPressedParagraph != null ||
                    editingHighlightTarget != null ||
                    holder.creatingNoteTarget != null ||
                    markdownPreview != null,
                viewportSize = purifiedViewportSize,
                onViewportSizeChanged = { purifiedViewportSize = it },
                onViewRefChanged = { purifiedViewRef = it },
                onDismissOverlayOnDragCallback = {
                    if (activeSheet != ReaderHudSheet.NONE) activeSheet = ReaderHudSheet.NONE
                    if (showHud) showHud = false
                },
                onOpenLightbox = { hit ->
                    showHud = false
                    activeSheet = ReaderHudSheet.NONE
                    lightboxImage = hit
                },
                onTapHighlight = { hlHit ->
                    showHud = false
                    activeSheet = ReaderHudSheet.NONE
                    editingHighlightTarget = hlHit
                },
                onDismissOverlayTap = {
                    if (holder.longPressedParagraph != null) {
                        holder.longPressedParagraph = null
                        holder.isDraggingSelection = false
                    } else if (activeSheet != ReaderHudSheet.NONE) {
                        activeSheet = ReaderHudSheet.NONE
                    } else {
                        showHud = false
                    }
                },
                onToggleHudTap = { showHud = true },
                onBoundaryHitCallback = { isFirst ->
                    val curState = purifiedEngine.state.value
                    val atRealBoundary = if (isFirst) {
                        curState.currentChapterIndex <= 0 && curState.currentPageIndex <= 0
                    } else {
                        (curState.chapters.isEmpty() || curState.currentChapterIndex >= curState.chapters.lastIndex) &&
                            (curState.pages.isEmpty() || curState.currentPageIndex + curState.typography.columnCount >= curState.pages.size)
                    }
                    if (atRealBoundary) {
                        showNoticeHint(if (isFirst) "已是第一页" else "已是最后一页")
                    } else {
                        hasUserNavigated = true
                        scope.launch {
                            if (isFirst) purifiedEngine.previousPage() else purifiedEngine.nextPage()
                        }
                    }
                },
                onLongPressParagraph = { target ->
                    showHud = false
                    activeSheet = ReaderHudSheet.NONE
                    holder.longPressedParagraph = target
                },
                onLongPressDragStateChange = { dragging ->
                    holder.isDraggingSelection = dragging
                },
                onUserNavigated = { hasUserNavigated = true },
            )
        } else if (!showEpubLoadingVeil) {
            EpubReaderEmptyFallbackView(
                book = book,
                errorMessage = loadErrorMessage ?: state.errorMessage,
                onBack = onBack,
            )
        }

        AnimatedVisibility(
            visible = showEpubLoadingVeil,
            enter = EnterTransition.None,
            exit = if (reduceMotion) {
                ExitTransition.None
            } else {
                fadeOut(animationSpec = tween(durationMillis = 180, easing = FastOutSlowInEasing))
            },
            modifier = Modifier.fillMaxSize(),
        ) {
            EpubReaderLoadingOverlay(
                themeBgColor = themeBgColor,
                purifiedThemePalette = purifiedThemePalette,
                isExtracting = isExtracting,
                onBack = onBack,
            )
        }

        EpubReaderOverlaysHost(
            context = context,
            scope = scope,
            book = book,
            bookFingerprint = bookFingerprint,
            engine = engine,
            state = state,
            locator = locator,
            purifiedEngine = purifiedEngine,
            purifiedState = purifiedState,
            purifiedLocator = purifiedLocator,
            purifiedOffscreenCache = purifiedOffscreenCache,
            purifiedViewRef = purifiedViewRef,
            purifiedViewportSize = purifiedViewportSize,
            extractedDir = extractedDir,
            activePurifiedSource = activePurifiedSource,
            holder = holder,
            persistenceCoordinator = persistenceCoordinator,
            webDavConfig = webDavConfig,
            fontManager = fontManager,
            fontImportLauncher = fontImportLauncher,
            readerSettings = readerSettings,
            onUpdateReaderSettings = onUpdateReaderSettings,
            resolvedEpubColors = resolvedEpubColors,
            canUseDualColumn = canUseDualColumn,
            customThemes = customThemes,
            isAppResumed = isAppResumed,
            readerNotice = readerNotice,
            activeFootnotePopup = activeFootnotePopup,
            onActiveFootnotePopupChange = { activeFootnotePopup = it },
            lightboxImage = lightboxImage,
            onLightboxImageChange = { lightboxImage = it },
            jumpBackStack = jumpBackStack,
            onJumpBackStackChange = { jumpBackStack = it },
            toLegacyHighlights = ::toLegacyHighlights,
            applyAndPersistConfig = ::applyAndPersistConfig,
            showNoticeHint = ::showNoticeHint,
            onSaveProgress = { latestOnSaveProgress(it) },
            onUpsertCustomTheme = onUpsertCustomTheme,
            onDeleteCustomTheme = onDeleteCustomTheme,
            onOpenReplaceRulesClick = onOpenReplaceRulesClick,
            onStartTts = onStartTts,
            onBack = onBack,
        )
    }
}
