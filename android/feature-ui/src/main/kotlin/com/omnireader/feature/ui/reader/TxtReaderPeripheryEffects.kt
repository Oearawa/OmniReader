package com.omnireader.feature.ui.reader

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.ChineseScriptConverter
import com.omnireader.core.model.Locator
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.ReadingJumpPoint
import com.omnireader.core.model.ReplaceRuleContext
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ReplaceRuleTarget
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.OmniLoadingPillCard
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.txt.TxtReaderEngine
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Applies replace rules and Chinese script conversion transforms to [TxtReaderEngine].
 */
@Composable
internal fun TxtReplaceAndScriptEffect(
    book: Book,
    engine: TxtReaderEngine,
    replaceRules: List<ReplaceRuleRecord>,
    replaceRulesRevision: Long,
    bookReplaceEnabled: Boolean,
    chineseConversionMode: String,
    offscreenCache: AndroidTxtOffscreenSlotCache,
    pageTurnViewRef: NativePageTurnView?,
) {
    LaunchedEffect(book.bookId, replaceRulesRevision, bookReplaceEnabled, chineseConversionMode) {
        val activeRules = if (bookReplaceEnabled) replaceRules.filter { !it.deleted && it.enabled } else emptyList()
        val scriptMode = ChineseScriptConverter.sanitizeMode(chineseConversionMode)
        val hasScriptConversion = scriptMode != ChineseScriptConverter.MODE_OFF
        val contentTransform: ((String) -> String)? = if (activeRules.isEmpty() && !hasScriptConversion) {
            null
        } else {
            val ctx = ReplaceRuleContext(
                bookTitle = book.title,
                bookId = book.bookId,
                sourceId = "",
                target = ReplaceRuleTarget.CONTENT,
            )
            val fn: (String) -> String = { raw ->
                val replaced = if (activeRules.isEmpty()) raw else ReplaceRuleEngine.applyToText(raw, activeRules, ctx, replaceRulesRevision).text
                if (hasScriptConversion) ChineseScriptConverter.convert(replaced, scriptMode) else replaced
            }
            fn
        }
        val titleTransform: ((String) -> String)? = if (activeRules.isEmpty() && !hasScriptConversion) {
            null
        } else {
            val ctx = ReplaceRuleContext(
                bookTitle = book.title,
                bookId = book.bookId,
                sourceId = "",
                target = ReplaceRuleTarget.TITLE,
            )
            val fn: (String) -> String = { raw ->
                val replaced = if (activeRules.isEmpty()) raw else ReplaceRuleEngine.applyToText(raw, activeRules, ctx, replaceRulesRevision).text
                if (hasScriptConversion) ChineseScriptConverter.convert(replaced, scriptMode) else replaced
            }
            fn
        }
        val scriptSalt = when (scriptMode) {
            ChineseScriptConverter.MODE_S2T -> 1_000_000L
            ChineseScriptConverter.MODE_T2S -> 2_000_000L
            else -> 0L
        }
        val effectiveVersion = if (contentTransform == null && titleTransform == null) {
            0L
        } else {
            replaceRulesRevision + (if (bookReplaceEnabled) 1L else 100_000L) + scriptSalt
        }
        val changed = engine.setReplaceRuleTransform(
            effectiveVersion,
            contentTransform,
            titleTransform,
        )
        if (changed && engine.state.value.chapters.isNotEmpty()) {
            offscreenCache.invalidateAll()
            pageTurnViewRef?.resetScrollOffset()
            engine.reloadCurrentChapterForReplaceRules()
        }
    }
}

/**
 * Initial loading & empty/retry fallback overlay for TXT/WEB reader.
 */
@Composable
internal fun BoxScope.TxtLoadingAndEmptyOverlay(
    book: Book,
    isInitialOpening: Boolean,
    isEngineLoading: Boolean,
    hasPages: Boolean,
    chapterError: String?,
    resolvedTxtColors: ResolvedTxtThemeColors,
    onRetry: () -> Unit,
    onBack: () -> Unit,
) {
    val reduceMotion = LocalOmniReduceMotion.current
    val showLoading = (isInitialOpening || isEngineLoading) && !hasPages && chapterError == null
    AnimatedVisibility(
        visible = showLoading,
        enter = EnterTransition.None,
        exit = if (reduceMotion) {
            ExitTransition.None
        } else {
            fadeOut(animationSpec = tween(durationMillis = 180, easing = FastOutSlowInEasing))
        },
        modifier = Modifier.fillMaxSize(),
    ) {
        var showSlowLoadPill by remember(book.bookId) { mutableStateOf(false) }
        LaunchedEffect(book.bookId) {
            showSlowLoadPill = false
            delay(450L)
            showSlowLoadPill = true
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(resolvedTxtColors.bgInt)),
        ) {
            if (showSlowLoadPill) {
                OmniLoadingPillCard(
                    message = if (book.format == BookFormat.WEB) "正在加载目录与正文…" else "正在排版章节…",
                    surfacePalette = omniSurfacePalette(resolvedTxtColors.isDark),
                    modifier = Modifier.align(Alignment.Center),
                )
                OutlinedButton(
                    onClick = onBack,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .statusBarsPadding()
                        .padding(16.dp),
                ) {
                    Text("返回")
                }
            }
        }
    }
    if (!hasPages && !isInitialOpening && !isEngineLoading) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(resolvedTxtColors.bgInt))
                .padding(24.dp),
            contentAlignment = Alignment.Center,
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Text(
                    text = chapterError ?: "章节正文为空，请重试",
                    style = MaterialTheme.typography.bodyMedium,
                    color = Color(resolvedTxtColors.metaInt),
                )
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Button(onClick = onRetry) {
                        Text("重试加载")
                    }
                    OutlinedButton(onClick = onBack) {
                        Text("返回", color = Color(resolvedTxtColors.textInt))
                    }
                }
            }
        }
    }
}

/**
 * Boundary notice pill + non-intrusive top sync conflict comparison card for TXT reader.
 */
@Composable
internal fun BoxScope.TxtNoticeAndConflictOverlay(
    boundaryNotice: String?,
    pendingConflict: SyncOutcome.PromptRemoteJump?,
    showHud: Boolean,
    book: Book,
    currentChapterIndex: Int,
    chapterTitles: List<String>,
    currentProgressRatio: Double,
    webDavConfig: WebDavConfig?,
    onAcceptRemote: (SyncOutcome.PromptRemoteJump) -> Unit,
    onKeepLocal: () -> Unit,
) {
    if (boundaryNotice != null) {
        Surface(
            color = Color(0xCC1F2937),
            shape = RoundedCornerShape(18.dp),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = 36.dp),
        ) {
            Text(
                text = boundaryNotice,
                color = Color.White,
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            )
        }
    }

    if (pendingConflict != null && !showHud) {
        val conflictSummary = remember(
            pendingConflict,
            currentChapterIndex,
            chapterTitles,
            currentProgressRatio,
            book.lastReadAt,
        ) {
            val localChapter = chapterTitles.getOrNull(currentChapterIndex)
                ?: "第 ${currentChapterIndex + 1} 章"
            ReaderUxHelpers.buildSyncConflictSummary(
                localDeviceName = webDavConfig?.deviceName.orEmpty().ifBlank { "本机" },
                localChapterLabel = localChapter,
                localProgress = currentProgressRatio,
                localUpdatedAtMs = book.lastReadAt,
                remoteRecord = pendingConflict.remoteRecord,
            )
        }
        SyncConflictComparisonCard(
            summary = conflictSummary,
            onAcceptRemote = { onAcceptRemote(pendingConflict) },
            onKeepLocal = onKeepLocal,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(horizontal = 16.dp, vertical = 12.dp),
        )
    }
}

/**
 * Auto-turn timer loop and bottom jump-back / auto-turn status pills for TXT reader.
 */
@Composable
internal fun BoxScope.TxtAutoTurnAndPillsOverlay(
    book: Book,
    engine: TxtReaderEngine,
    scope: CoroutineScope,
    currentSettings: ReaderSettings,
    pageTurnMode: PageTurnMode,
    isDark: Boolean,
    isAutoTurnBlocked: Boolean,
    showBottomPills: Boolean,
    jumpBackStack: List<ReadingJumpPoint>,
    onJumpBackStackChange: (List<ReadingJumpPoint>) -> Unit,
    offscreenCache: AndroidTxtOffscreenSlotCache,
    pageTurnViewRef: NativePageTurnView?,
    onClearOnlineError: () -> Unit,
    onSaveProgress: (Locator) -> Unit,
    onShowBoundaryHint: (String) -> Unit,
    onPersistSettingsUpdate: (ReaderSettings) -> Unit,
) {
    val autoTurnSec = ReaderUxHelpers.clampAutoTurnIntervalSec(currentSettings.autoTurnIntervalSec)
    var autoTurnPaused by remember(book.bookId, autoTurnSec) { mutableStateOf(false) }

    LaunchedEffect(book.bookId, autoTurnSec, isAutoTurnBlocked, autoTurnPaused) {
        if (autoTurnSec <= 0 || autoTurnPaused || isAutoTurnBlocked) {
            return@LaunchedEffect
        }
        while (true) {
            delay(autoTurnSec * 1000L)
            val beforeState = engine.state.value
            val beforeKey = Triple(
                beforeState.currentChapterIndex,
                beforeState.currentSpreadNumber,
                engine.currentLocator.value?.charOffset ?: 0,
            )
            engine.nextPage()
            val afterState = engine.state.value
            val afterKey = Triple(
                afterState.currentChapterIndex,
                afterState.currentSpreadNumber,
                engine.currentLocator.value?.charOffset ?: 0,
            )
            engine.currentLocator.value?.let { onSaveProgress(it) }
            if (beforeKey == afterKey) {
                autoTurnPaused = true
                onShowBoundaryHint("已到达末尾，已停止自动翻页")
                break
            }
        }
    }

    val topJumpPoint = jumpBackStack.lastOrNull()
    ReaderBottomPillsBar(
        jumpBackLabel = if (showBottomPills && topJumpPoint != null) {
            "↩ ${ReaderUxHelpers.formatJumpBackLabel(topJumpPoint)}"
        } else {
            null
        },
        autoTurnLabel = if (showBottomPills && autoTurnSec > 0) {
            if (autoTurnPaused) "⏸ 自动翻页已暂停" else "▶ 自动翻页 ${autoTurnSec}s"
        } else {
            null
        },
        isDark = isDark,
        onJumpBack = {
            val popRes = ReaderUxHelpers.popJumpPoint(jumpBackStack)
            onJumpBackStackChange(popRes.remaining)
            val target = popRes.point ?: return@ReaderBottomPillsBar
            offscreenCache.invalidateAll()
            pageTurnViewRef?.resetScrollOffset()
            onClearOnlineError()
            scope.launch {
                engine.goToChapter(target.chapterIndex, target.charOffset)
            }
        },
        onDismissJumpBack = { onJumpBackStackChange(emptyList()) },
        onToggleAutoTurn = { autoTurnPaused = !autoTurnPaused },
        onDismissAutoTurn = {
            autoTurnPaused = true
            onPersistSettingsUpdate(currentSettings.copy(autoTurnIntervalSec = 0))
        },
        modifier = Modifier
            .align(Alignment.BottomCenter)
            .navigationBarsPadding()
            .padding(
                start = 12.dp,
                end = 12.dp,
                bottom = if (pageTurnMode == PageTurnMode.SCROLL) 12.dp else 34.dp,
            ),
    )
}
