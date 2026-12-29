package com.omnireader.feature.ui.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.engine.reader.txt.BookSearchHit
import com.omnireader.feature.ui.theme.OmniGlassStyle
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.WeReadPillSearchBar
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.weReadPalette
import com.omnireader.feature.ui.theme.weReadSubtleBorder

@Composable
internal fun BookSearchSheet(
    palette: WeReadPalette,
    query: String,
    onQueryChange: (String) -> Unit,
    onExecuteSearch: (String) -> Unit,
    results: List<BookSearchHit>,
    isSearching: Boolean,
    hasSearched: Boolean,
    onSelectSearchHit: (BookSearchHit) -> Unit,
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
) {
    val sheetPalette = remember(palette, glassStyle) { glassInkPalette(palette, glassStyle) }
    val sheetHeight = if (isSidePane) 480.dp else 420.dp
    ReaderSheetGlassContainer(
        palette = sheetPalette,
        isSidePane = isSidePane,
        glassStyle = glassStyle,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .height(sheetHeight)
                .padding(top = if (isSidePane) OmniSpacingTokens.SPACE_200 else OmniSpacingTokens.SPACE_050),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
            ) {
                WeReadPillSearchBar(
                    query = query,
                    onQueryChange = onQueryChange,
                    placeholder = "搜索书中内容",
                    palette = sheetPalette,
                    glassMode = true,
                    onSubmit = { onExecuteSearch(query) },
                    modifier = Modifier.weight(1f),
                )
                WeReadPrimaryPillButton(
                    text = "搜索",
                    palette = sheetPalette,
                    onClick = { onExecuteSearch(query) },
                )
            }

            val statusLabel = when {
                isSearching -> "正在全文检索…"
                !hasSearched && query.isBlank() -> "输入关键词搜索全书章节"
                hasSearched && results.isEmpty() -> "未找到匹配内容"
                results.size >= 500 -> "已显示前 500 处结果"
                else -> "共 ${results.size} 处结果"
            }
            Text(
                text = statusLabel,
                color = sheetPalette.secondaryText,
                fontSize = 12.sp,
                modifier = Modifier.padding(
                    horizontal = OmniSpacingTokens.INSET_DEFAULT,
                    vertical = OmniSpacingTokens.SPACE_100,
                ),
            )
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = sheetPalette.hairline)

            if (results.isEmpty()) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        text = if (isSearching) "正在搜索…" else if (hasSearched) "未找到匹配内容" else "支持中英文全文搜索与跳转",
                        color = sheetPalette.secondaryText,
                        fontSize = 13.sp,
                    )
                }
            } else {
                LazyColumn(modifier = Modifier.fillMaxSize()) {
                    items(
                        count = results.size,
                        key = { idx -> "${results[idx].chapterIndex}_${results[idx].charOffset}_$idx" },
                        contentType = { "search_hit" },
                    ) { idx ->
                        val hit = results[idx]
                        val showChapterHeader = idx == 0 || results[idx - 1].chapterIndex != hit.chapterIndex
                        if (showChapterHeader) {
                            Text(
                                text = hit.chapterTitle,
                                color = sheetPalette.secondaryText,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .background(sheetPalette.controlBg.copy(alpha = 0.55f))
                                    .padding(
                                        horizontal = OmniSpacingTokens.INSET_DEFAULT,
                                        vertical = OmniSpacingTokens.SPACE_050 + 2.dp,
                                    ),
                            )
                        }
                        val annotated = buildAnnotatedString {
                            val sStart = hit.matchStart.coerceIn(0, hit.snippet.length)
                            val sEnd = (hit.matchStart + hit.matchLength).coerceIn(sStart, hit.snippet.length)
                            append(hit.snippet.substring(0, sStart))
                            if (sEnd > sStart) {
                                withStyle(SpanStyle(color = sheetPalette.accent, fontWeight = FontWeight.SemiBold)) {
                                    append(hit.snippet.substring(sStart, sEnd))
                                }
                            }
                            append(hit.snippet.substring(sEnd))
                        }
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { onSelectSearchHit(hit) }
                                .padding(
                                    horizontal = OmniSpacingTokens.INSET_DEFAULT,
                                    vertical = OmniSpacingTokens.INSET_COMPACT,
                                ),
                        ) {
                            Text(
                                text = annotated,
                                color = sheetPalette.primaryText,
                                fontSize = 14.sp,
                                lineHeight = 20.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        HorizontalDivider(
                            thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                            color = sheetPalette.hairline,
                            modifier = Modifier.padding(horizontal = OmniSpacingTokens.INSET_DEFAULT),
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun WeReadLookupSheet(
    isDark: Boolean,
    result: LookupResult,
    onSaveToNote: () -> Unit,
    onCopyDefinition: () -> Unit,
    onDismiss: () -> Unit,
) {
    val palette = weReadPalette(isDark)
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x66000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Surface(
            color = palette.surface,
            shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp),
            modifier = Modifier
                .fillMaxWidth()
                .widthIn(max = 560.dp)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp, vertical = 18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.weight(1f),
                    ) {
                        Text(
                            text = result.normalizedQuery.ifBlank { result.rawQuery },
                            color = palette.primaryText,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.accent.copy(alpha = 0.12f))
                                .padding(horizontal = 6.dp, vertical = 2.dp),
                        ) {
                            Text(
                                text = if (result.source == "online") "在线查询" else "离线释义",
                                color = palette.accent,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                    }
                    WeReadLineIcon(
                        name = WeReadIconName.CLOSE,
                        tint = palette.secondaryText,
                        size = 18.dp,
                        contentDescription = "关闭查词",
                        modifier = Modifier.clickable(onClick = onDismiss),
                    )
                }

                HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)

                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (result.definitions.isEmpty()) {
                        Text(
                            text = result.summary,
                            color = palette.secondaryText,
                            fontSize = 14.sp,
                        )
                    } else {
                        result.definitions.forEach { def ->
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top,
                            ) {
                                if (def.partOfSpeech.isNotBlank()) {
                                    Text(
                                        text = def.partOfSpeech,
                                        color = palette.accent,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Medium,
                                    )
                                }
                                Text(
                                    text = def.meaning,
                                    color = palette.primaryText,
                                    fontSize = 14.sp,
                                    lineHeight = 20.sp,
                                )
                            }
                        }
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(40.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(palette.controlBg)
                            .clickable(onClick = onCopyDefinition),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("复制释义", color = palette.primaryText, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                    }
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(40.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(palette.accent)
                            .clickable(onClick = onSaveToNote),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("记入笔记", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                    }
                }
            }
        }
    }
}
