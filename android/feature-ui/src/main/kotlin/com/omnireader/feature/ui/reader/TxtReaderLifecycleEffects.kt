package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.unit.IntSize
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.Locator
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.sync.DebouncedSyncUploader
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.txt.TxtReaderEngine
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

internal fun resolveTxtWebTargetLocator(
    book: Book,
    chapterTitles: List<String>,
    remote: Locator,
): Locator = remote

internal fun buildTxtSyncRecord(
    book: Book,
    webDavConfig: WebDavConfig?,
    locator: Locator?,
    updatedAtOverride: Long? = null,
): SyncRecord? {
    val cfg = webDavConfig ?: return null
    val loc = locator ?: return null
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

internal fun buildInitialTxtSyncRecord(
    book: Book,
    webDavConfig: WebDavConfig?,
    locator: Locator?,
): SyncRecord? {
    val hasLocalProgress = book.currentLocator != null &&
        (book.progressRatio > 0.0 || book.lastReadAt > book.addedAt)
    return if (hasLocalProgress) {
        buildTxtSyncRecord(book, webDavConfig, locator, updatedAtOverride = book.lastReadAt)
    } else {
        null
    }
}

@Composable
internal fun TxtReaderLifecycleEffects(
    context: Context,
    lifecycleOwner: LifecycleOwner,
    scope: CoroutineScope,
    book: Book,
    engine: TxtReaderEngine,
    volumeKeyTurn: Boolean,
    volumeKeyInvert: Boolean = false,
    isTtsPlaying: Boolean = false,
    isAppResumed: Boolean = true,
    hasBlockingOverlayProvider: () -> Boolean = { false },
    onMarkUserNavigated: () -> Unit,
    auditReady: Boolean,
    currentChapterIndex: Int,
    currentPageIndex: Int,
    totalPages: Int,
    columnCount: Int,
    pageTurnMode: PageTurnMode,
    themePalette: TxtThemePalette,
    viewportSize: IntSize,
    safeTopPx: Float,
    safeBottomPx: Float,
    pageTurnViewRef: NativePageTurnView?,
    onRegisterOverlayDismiss: ((() -> Boolean)?) -> Unit,
    dismissTopOverlay: () -> Boolean,
    hasUserNavigatedProvider: () -> Boolean,
    hasConflictPromptProvider: () -> Boolean,
    onFlushProgress: (Locator) -> Unit,
    buildSyncRecordNow: () -> SyncRecord?,
    uploader: DebouncedSyncUploader?,
) {
    val latestVolumeKeyTurn by androidx.compose.runtime.rememberUpdatedState(volumeKeyTurn)
    val latestVolumeKeyInvert by androidx.compose.runtime.rememberUpdatedState(volumeKeyInvert)
    val latestIsTtsPlaying by androidx.compose.runtime.rememberUpdatedState(isTtsPlaying)
    val latestIsAppResumed by androidx.compose.runtime.rememberUpdatedState(isAppResumed)
    val latestHasBlockingOverlay by androidx.compose.runtime.rememberUpdatedState(hasBlockingOverlayProvider)
    val latestPageTurnView by androidx.compose.runtime.rememberUpdatedState(pageTurnViewRef)
    val latestOnMarkNavigated by androidx.compose.runtime.rememberUpdatedState(onMarkUserNavigated)
    DisposableEffect(Unit) {
        val handler = VolumeKeyHandlerRegistration(
            canIntercept = {
                shouldInterceptVolumeKey(
                    volumeKeyTurnEnabled = latestVolumeKeyTurn,
                    isTtsPlaying = latestIsTtsPlaying,
                    hasBlockingOverlay = latestHasBlockingOverlay(),
                    isAppForeground = latestIsAppResumed,
                )
            },
            invertDirection = { latestVolumeKeyInvert },
            onTurn = { forward ->
                latestOnMarkNavigated()
                val view = latestPageTurnView
                if (view != null) {
                    view.turnPage(forward)
                } else {
                    scope.launch {
                        if (forward) engine.nextPage() else engine.previousPage()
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

    val auditScrubState by OmniAuditBridge.scrubFlow.collectAsState()
    val auditDragPath by OmniAuditBridge.dragPathFlow.collectAsState()
    LaunchedEffect(
        auditReady,
        book.title,
        currentChapterIndex,
        currentPageIndex,
        totalPages,
        columnCount,
        pageTurnMode,
        themePalette,
        viewportSize,
        auditScrubState.seq,
        auditDragPath?.seq ?: 0,
    ) {
        if (OmniAuditBridge.enabled) {
            val loc = engine.currentLocator.value
            OmniAuditBridge.updateMeta(
                AuditStateMeta(
                    ready = auditReady,
                    platform = "android",
                    book = book.title,
                    chapter = currentChapterIndex,
                    pageIndex = currentPageIndex,
                    totalPages = totalPages.coerceAtLeast(1),
                    charOffset = loc?.charOffset ?: 0,
                    columnCount = columnCount,
                    mode = pageTurnMode.wireValue,
                    theme = themePalette.wireValue,
                    viewport = "${viewportSize.width}x${viewportSize.height}",
                    safeArea = "${safeTopPx.toInt()},${safeBottomPx.toInt()},0,0",
                ),
            )
            pageTurnViewRef?.syncAuditScrub(auditScrubState)
            pageTurnViewRef?.syncAuditDragPath(auditDragPath)
        }
    }

    DisposableEffect(Unit) {
        onRegisterOverlayDismiss(dismissTopOverlay)
        onDispose {
            setWindowBrightness(context, -1f)
            onRegisterOverlayDismiss(null)
        }
    }

    DisposableEffect(lifecycleOwner, book.bookId) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP && hasUserNavigatedProvider()) {
                engine.currentLocator.value?.let { onFlushProgress(it) }
                val finalRec = buildSyncRecordNow()
                if (finalRec != null && !hasConflictPromptProvider()) {
                    uploader?.flushNow(finalRec)
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }
}
