package com.omnireader.feature.ui.reader

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import com.omnireader.core.model.Book
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.EpubReaderState
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TxtReaderState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * Syncs EPUB reader state to [OmniAuditBridge] when debug audit mode is enabled.
 */
@Composable
internal fun EpubAuditBridgeEffect(
    book: Book,
    state: EpubReaderState,
    purifiedEngine: TxtReaderEngine,
    purifiedState: TxtReaderState,
    purifiedViewRef: NativePageTurnView?,
    authoritativeWidthDp: Double,
    authoritativeHeightDp: Double,
    safeTopPx: Float,
    safeBottomPx: Float,
    safeInsetLeftPx: Int,
    safeInsetRightPx: Int,
) {
    val auditScrubState by OmniAuditBridge.scrubFlow.collectAsState()
    val auditDragPath by OmniAuditBridge.dragPathFlow.collectAsState()
    val auditReady = purifiedState.pages.isNotEmpty() && !purifiedState.isLoading
    LaunchedEffect(
        auditReady,
        book.title,
        purifiedState.currentChapterIndex,
        purifiedState.currentPageIndex,
        purifiedState.pages.size,
        purifiedState.typography.columnCount,
        state.renderConfig.pageTurnMode,
        state.renderConfig.themeWire,
        authoritativeWidthDp,
        authoritativeHeightDp,
        auditScrubState.seq,
        auditDragPath?.seq ?: 0,
    ) {
        if (OmniAuditBridge.enabled) {
            val loc = purifiedEngine.currentLocator.value
            val vw = purifiedViewRef?.width ?: 0
            val vh = purifiedViewRef?.height ?: 0
            OmniAuditBridge.updateMeta(
                AuditStateMeta(
                    ready = auditReady,
                    platform = "android",
                    book = book.title,
                    chapter = purifiedState.currentChapterIndex,
                    pageIndex = purifiedState.currentPageIndex,
                    totalPages = purifiedState.pages.size.coerceAtLeast(1),
                    charOffset = loc?.charOffset ?: 0,
                    columnCount = purifiedState.typography.columnCount,
                    mode = state.renderConfig.pageTurnMode,
                    theme = state.renderConfig.themeWire.ifBlank { state.renderConfig.theme.wireValue },
                    viewport = "${vw}x${vh}",
                    safeArea = "${safeTopPx.toInt()},${safeBottomPx.toInt()},$safeInsetLeftPx,$safeInsetRightPx",
                ),
            )
            purifiedViewRef?.syncAuditScrub(auditScrubState)
            purifiedViewRef?.syncAuditDragPath(auditDragPath)
        }
    }
}

/**
 * Resolves active `custom:<fontId>` directly from disk without enumerating all fonts,
 * and lazily enumerates the font manifest only when the typography sheet opens.
 */
@Composable
internal fun EpubCustomFontEffect(
    fontManager: AndroidCustomFontManager,
    engine: EpubReaderEngine,
    state: EpubReaderState,
    customFonts: List<CustomFontRecord>,
    onCustomFontsLoaded: (List<CustomFontRecord>) -> Unit,
    activeSheet: ReaderHudSheet,
    customStylingEnabled: Boolean,
) {
    LaunchedEffect(fontManager, state.renderConfig.fontFamily) {
        val activeFamily = state.renderConfig.fontFamily
        if (activeFamily.startsWith("custom:") && state.renderConfig.customFontUrl.isBlank()) {
            val fontSpec = fontManager.resolveVirtualFontSpecSync(activeFamily, customFonts)
            if (fontSpec != null) {
                engine.updateRenderConfig(
                    state.renderConfig.copy(
                        customFontUrl = fontSpec.first,
                        customFontFormat = fontSpec.second,
                    ),
                )
            }
        }
    }

    var customFontsLoaded by remember(fontManager) { mutableStateOf(false) }
    LaunchedEffect(fontManager, activeSheet, customStylingEnabled) {
        if (!customFontsLoaded && customStylingEnabled && activeSheet == ReaderHudSheet.TYPOGRAPHY) {
            onCustomFontsLoaded(fontManager.listFonts())
            customFontsLoaded = true
        }
    }
}

/**
 * Registers hardware volume-key page turning for [EpubReaderScreen].
 */
@Composable
internal fun EpubVolumeKeyEffect(
    readerSettings: ReaderSettings,
    isTtsPlaying: Boolean,
    isAppResumed: Boolean,
    hasBlockingOverlay: Boolean,
    purifiedViewRef: NativePageTurnView?,
    purifiedEngine: TxtReaderEngine,
    scope: CoroutineScope,
    onMarkUserNavigated: () -> Unit,
) {
    val latestVolumeKeyTurn by rememberUpdatedState(readerSettings.volumeKeyTurn)
    val latestVolumeKeyInvert by rememberUpdatedState(readerSettings.volumeKeyInvert)
    val latestIsTtsPlaying by rememberUpdatedState(isTtsPlaying)
    val latestIsAppResumed by rememberUpdatedState(isAppResumed)
    val latestPurifiedViewRef by rememberUpdatedState(purifiedViewRef)
    val latestBlockingOverlay by rememberUpdatedState(hasBlockingOverlay)

    DisposableEffect(Unit) {
        val handler = VolumeKeyHandlerRegistration(
            canIntercept = {
                shouldInterceptVolumeKey(
                    volumeKeyTurnEnabled = latestVolumeKeyTurn,
                    isTtsPlaying = latestIsTtsPlaying,
                    hasBlockingOverlay = latestBlockingOverlay,
                    isAppForeground = latestIsAppResumed,
                )
            },
            invertDirection = { latestVolumeKeyInvert },
            onTurn = { forward ->
                onMarkUserNavigated()
                val view = latestPurifiedViewRef
                if (view != null) {
                    view.turnPage(forward)
                } else {
                    scope.launch {
                        if (forward) purifiedEngine.nextPage() else purifiedEngine.previousPage()
                    }
                }
                true
            },
        )
        ReaderVolumeKeyBridge.register(handler)
        onDispose {
            ReaderVolumeKeyBridge.unregister(handler)
        }
    }
}

/**
 * Delegates replace rules and Chinese script conversion to [TxtReplaceAndScriptEffect] on the EPUB purified engine.
 */
@Composable
internal fun EpubReplaceAndScriptEffect(
    book: Book,
    purifiedEngine: TxtReaderEngine,
    replaceRules: List<ReplaceRuleRecord>,
    replaceRulesRevision: Long,
    bookReplaceEnabled: Boolean,
    chineseConversionMode: String,
    purifiedOffscreenCache: AndroidTxtOffscreenSlotCache,
    purifiedViewRef: NativePageTurnView?,
) {
    TxtReplaceAndScriptEffect(
        book = book,
        engine = purifiedEngine,
        replaceRules = replaceRules,
        replaceRulesRevision = replaceRulesRevision,
        bookReplaceEnabled = bookReplaceEnabled,
        chineseConversionMode = chineseConversionMode,
        offscreenCache = purifiedOffscreenCache,
        pageTurnViewRef = purifiedViewRef,
    )
}
