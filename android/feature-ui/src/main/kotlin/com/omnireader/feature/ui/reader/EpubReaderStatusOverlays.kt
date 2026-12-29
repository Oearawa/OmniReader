package com.omnireader.feature.ui.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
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
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.OmniLoadingPillCard
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import kotlinx.coroutines.delay

@Composable
internal fun EpubReaderLoadingOverlay(
    themeBgColor: Color,
    purifiedThemePalette: TxtThemePalette,
    isExtracting: Boolean,
    onBack: () -> Unit,
) {
    var showSlowLoadPill by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(450L)
        showSlowLoadPill = true
    }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(themeBgColor),
    ) {
        if (showSlowLoadPill) {
            OmniLoadingPillCard(
                message = if (isExtracting) "正在解析书籍资源…" else "正在排版章节…",
                surfacePalette = omniSurfacePalette(purifiedThemePalette == TxtThemePalette.DARK),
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

@Composable
internal fun EpubReaderEmptyFallbackView(
    book: Book,
    errorMessage: String? = null,
    onBack: () -> Unit,
) {
    Box(
        modifier = Modifier.fillMaxSize().background(Color(0xFFF6F1E3)),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.padding(24.dp),
        ) {
            Text(book.title, style = MaterialTheme.typography.headlineSmall)
            if (book.author.isNotBlank()) {
                Text(book.author, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Text(
                text = errorMessage?.takeIf { it.isNotBlank() }
                    ?: "请先从书架导入本地书籍",
                style = MaterialTheme.typography.bodySmall,
                color = if (!errorMessage.isNullOrBlank()) {
                    MaterialTheme.colorScheme.error
                } else {
                    MaterialTheme.colorScheme.onSurfaceVariant
                },
            )
            Button(onClick = onBack) { Text("返回书架") }
        }
    }
}

@Composable
internal fun BoxScope.EpubReaderSyncConflictBanner(
    pendingConflict: SyncOutcome.PromptRemoteJump,
    currentChapterTitle: String,
    currentSpineIndex: Int,
    localProgress: Double,
    localUpdatedAtMs: Long,
    webDavConfig: WebDavConfig?,
    onAcceptRemote: () -> Unit,
    onKeepLocal: () -> Unit,
) {
    val conflictSummary = remember(pendingConflict, currentChapterTitle, currentSpineIndex, localProgress, localUpdatedAtMs) {
        val localLabel = currentChapterTitle.ifBlank { "第 ${currentSpineIndex + 1} 章" }
        ReaderUxHelpers.buildSyncConflictSummary(
            localDeviceName = webDavConfig?.deviceName.orEmpty().ifBlank { "本机" },
            localChapterLabel = localLabel,
            localProgress = localProgress,
            localUpdatedAtMs = localUpdatedAtMs,
            remoteRecord = pendingConflict.remoteRecord,
        )
    }
    SyncConflictComparisonCard(
        summary = conflictSummary,
        onAcceptRemote = onAcceptRemote,
        onKeepLocal = onKeepLocal,
        modifier = Modifier
            .align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(horizontal = 16.dp, vertical = 12.dp),
    )
}

@Composable
internal fun BoxScope.EpubReaderNoticePill(
    notice: String,
    showHud: Boolean = false,
    hasOpenSheet: Boolean = false,
    hasBottomPills: Boolean = false,
    isDark: Boolean = false,
    bgHex: String = if (isDark) "#14161A" else "#F6F5F1",
) {
    val glassStyle = remember(bgHex, isDark) { resolveReaderGlassStyle(bgHex, isDark) }
    val placementModifier = if (showHud && hasOpenSheet) {
        Modifier
            .align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(top = 68.dp)
    } else {
        val bottomPad = when {
            showHud -> 96.dp
            hasBottomPills -> 84.dp
            else -> 40.dp
        }
        Modifier
            .align(Alignment.BottomCenter)
            .navigationBarsPadding()
            .padding(bottom = bottomPad)
    }
    OmniGlassSurface(
        glassStyle = glassStyle,
        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
        enableBackdropBlur = true,
        shadowElevation = if (isDark) 8.dp else 6.dp,
        modifier = placementModifier.padding(horizontal = 20.dp),
    ) {
        Text(
            text = notice,
            color = glassStyle.inkPrimary,
            style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
        )
    }
}
