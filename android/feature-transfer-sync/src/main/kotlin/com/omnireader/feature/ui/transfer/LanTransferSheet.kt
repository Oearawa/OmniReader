package com.omnireader.feature.ui.transfer

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.omnireader.core.model.Book
import com.omnireader.core.model.LanTransferRecord
import com.omnireader.core.model.LanTransferStatus
import com.omnireader.feature.ui.reader.EpubCoverCache
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OmniGlassDialog
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import java.io.File

@Composable
fun LanTransferSheet(
    existingBooksProvider: suspend () -> List<Book>,
    onBookImported: suspend (Book, Boolean) -> Unit,
    onCopyAddress: (String) -> Unit,
    onOpenBookById: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)
    val glassStyle = remember(pal.isDark) {
        resolveReaderGlassStyle(if (pal.isDark) "#1B1C20" else "#FCFBFA", pal.isDark)
    }
    var records by remember { mutableStateOf<List<LanTransferRecord>>(emptyList()) }
    var serverState by remember { mutableStateOf(LanServerState()) }
    var copyFeedback by remember { mutableStateOf<String?>(null) }

    val server = remember(context) {
        LanTransferServer(
            booksDir = File(context.filesDir, "books"),
            existingBooksProvider = existingBooksProvider,
            onBookImported = onBookImported,
            coverExtractor = { bookId, file -> EpubCoverCache.extractAndCacheCover(context, bookId, file.absolutePath) },
            onRecordAdded = { rec ->
                records = listOf(rec) + records.filterNot { it.bookId == rec.bookId && it.receivedAt == rec.receivedAt }
            },
        )
    }

    DisposableEffect(server) {
        serverState = server.start()
        onDispose {
            server.stop()
        }
    }

    OmniGlassDialog(
        onDismissRequest = {
            server.stop()
            onDismiss()
        },
        surfacePalette = surfacePal,
        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_SHEET),
        modifier = Modifier
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .fillMaxWidth(0.94f)
            .widthIn(max = 560.dp)
            .heightIn(max = 680.dp),
    ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = OmniSpacingTokens.INSET_SPACIOUS, vertical = 18.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                // Header
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                    ) {
                        WeReadLineIcon(
                            name = WeReadIconName.WIFI_TRANSFER,
                            tint = surfacePal.accent,
                            size = 20.dp,
                        )
                        Text(
                            text = "Wi-Fi 传书",
                            color = surfacePal.inkPrimary,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                        )
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                    ) {
                        // Status capsule
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                .background(
                                    if (serverState.running) {
                                        if (pal.isDark) Color(0xFF1A3321) else Color(0xFFE7F7EE)
                                    } else {
                                        surfacePal.paperCanvas
                                    },
                                )
                                .padding(horizontal = 10.dp, vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(if (serverState.running) Color(0xFF14A44D) else surfacePal.inkSecondary),
                            )
                            Text(
                                text = if (serverState.running) "运行中" else "已停止",
                                color = if (serverState.running) {
                                    if (pal.isDark) Color(0xFF5CDB7A) else Color(0xFF0E8A44)
                                } else {
                                    surfacePal.inkSecondary
                                },
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                        IconButton(
                            onClick = {
                                server.stop()
                                onDismiss()
                            },
                            modifier = Modifier.size(32.dp),
                        ) {
                            WeReadLineIcon(
                                name = WeReadIconName.CLOSE,
                                tint = surfacePal.inkSecondary,
                                size = 18.dp,
                                contentDescription = "关闭",
                            )
                        }
                    }
                }

                // Monospace IP/Port & Service Toggle Card
                OmniGroupedCard(
                    surfacePalette = surfacePal,
                    contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(
                            text = "请在电脑或同一 Wi-Fi 设备浏览器中访问",
                            color = surfacePal.inkSecondary,
                            fontSize = 12.sp,
                        )
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                .background(surfacePal.paperCanvas)
                                .border(
                                    width = OmniShapeTokens.BORDER_WIDTH,
                                    color = surfacePal.inkHairline,
                                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                )
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                        ) {
                            Text(
                                text = if (serverState.running) serverState.serverUrl else (serverState.errorMessage ?: "服务未启动"),
                                color = if (serverState.running) surfacePal.accent else surfacePal.danger,
                                fontSize = 18.sp,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Button(
                                onClick = {
                                    if (serverState.running) {
                                        onCopyAddress(serverState.serverUrl)
                                        copyFeedback = "已复制：${serverState.serverUrl}"
                                    }
                                },
                                enabled = serverState.running,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                colors = ButtonDefaults.buttonColors(containerColor = surfacePal.accent),
                                modifier = Modifier.weight(1f),
                            ) {
                                WeReadLineIcon(
                                    name = WeReadIconName.COPY,
                                    tint = Color.White,
                                    size = 15.dp,
                                )
                                Spacer(modifier = Modifier.size(6.dp))
                                Text("复制地址", fontSize = 13.sp)
                            }
                            OutlinedButton(
                                onClick = {
                                    serverState = if (serverState.running) {
                                        server.stop()
                                    } else {
                                        server.start()
                                    }
                                },
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                            ) {
                                Text(
                                    text = if (serverState.running) "停止服务" else "启动服务",
                                    color = surfacePal.inkPrimary,
                                    fontSize = 13.sp,
                                )
                            }
                        }
                        val feedback = copyFeedback
                        if (!feedback.isNullOrBlank()) {
                            Text(
                                text = feedback,
                                color = surfacePal.accent,
                                fontSize = 11.sp,
                                fontFamily = FontFamily.Monospace,
                            )
                        }
                    }
                }

                // Setup steps card
                OmniGroupedCard(
                    surfacePalette = surfacePal,
                    contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
                ) {
                    Text(
                        text = "同一 Wi-Fi 下用电脑浏览器打开上方地址即可传书（支持 EPUB / MOBI / AZW3 / FB2 / TXT / PDF），关闭本页自动停止服务",
                        color = surfacePal.inkSecondary,
                        fontSize = 11.sp,
                        lineHeight = 17.sp,
                    )
                }

                // Received list
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
                ) {
                    Text(
                        text = "本次已接收（${records.size}）",
                        color = surfacePal.inkPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    if (records.isEmpty()) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(vertical = 20.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = "等待浏览器上传电子书...",
                                color = surfacePal.inkSecondary,
                                fontSize = 13.sp,
                            )
                        }
                    } else {
                        LazyColumn(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 200.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            items(records, key = { "${it.bookId}_${it.receivedAt}" }, contentType = { "lan_transfer_record" }) { rec ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                        .background(surfacePal.paperSurface)
                                        .border(
                                            width = OmniShapeTokens.BORDER_WIDTH,
                                            color = surfacePal.inkHairline,
                                            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                        )
                                        .padding(horizontal = 12.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = rec.fileName,
                                            color = surfacePal.inkPrimary,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Medium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        Text(
                                            text = "${rec.format} · ${formatFileSizeBrief(rec.sizeBytes)} · " +
                                                if (rec.status == LanTransferStatus.DUPLICATE) "已在书架" else "已入架",
                                            color = surfacePal.inkSecondary,
                                            fontSize = 11.sp,
                                        )
                                    }
                                    TextButton(
                                        onClick = {
                                            server.stop()
                                            onDismiss()
                                            onOpenBookById(rec.bookId)
                                        },
                                    ) {
                                        Text("立即阅读", color = surfacePal.accent, fontSize = 12.sp)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
}

private fun formatFileSizeBrief(sizeBytes: Long): String = when {
    sizeBytes >= 1024L * 1024L -> String.format("%.2f MB", sizeBytes / (1024.0 * 1024.0))
    sizeBytes >= 1024L -> String.format("%.1f KB", sizeBytes / 1024.0)
    else -> "$sizeBytes B"
}
