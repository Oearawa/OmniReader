package com.omnireader.feature.ui.tts

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.TtsSkipRuleConfig
import com.omnireader.core.model.TtsVoiceOption
import com.omnireader.core.model.applyTtsSkipRules
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.OmniHardwareBlurModalOverlay
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadPalette

private const val SAMPLE_TTS_PREVIEW_TEXT =
    "①注：日文中的双关注释。\n第一章 启程（注：修订版）\n访问 https://example.com\n=========\n主角推开石门。"

private data class SkipPresetItem(
    val label: String,
    val pattern: String,
)

private val TTS_SKIP_PRESETS = listOf(
    SkipPresetItem("①注：脚注行", "^[①②③④⑤⑥⑦⑧⑨⑩]\\s*注[:：].*"),
    SkipPresetItem("PS / 作者说", "^(?:PS|P\\.S\\.|作者有话说|作者说)[:：].*"),
    SkipPresetItem("求票 / 广告", "^.*(?:求月票|求推荐票|本章完|未完待续).*$"),
    SkipPresetItem("【方括号】", "【[^】]*】"),
)

private val TTS_PITCH_PRESETS = listOf(
    0.85 to "低沉",
    1.0 to "自然",
    1.15 to "清亮",
    1.25 to "轻快",
)

/**
 * Single-layer frosted-glass TTS system voice selector & narration skip-rule sheet.
 */
@Composable
fun TtsVoiceAndSkipSheet(
    voices: List<TtsVoiceOption>,
    selectedVoiceId: String?,
    skipConfig: TtsSkipRuleConfig,
    isDark: Boolean = false,
    currentPitch: Double = 1.0,
    backgroundPlaybackEnabled: Boolean = true,
    currentSentencePreview: String = "",
    statusFeedback: String = "",
    onSelectVoice: (String?) -> Unit,
    onSelectPitch: ((Double) -> Unit)? = null,
    onToggleBackgroundPlayback: ((Boolean) -> Unit)? = null,
    onPreviewVoice: ((String?) -> Unit)? = null,
    onDownloadVoicePack: (() -> Unit)? = null,
    onOpenSystemTtsSettings: (() -> Unit)? = null,
    onSaveSkipConfig: (TtsSkipRuleConfig) -> Unit,
    onDismiss: () -> Unit,
) {
    val palette = weReadPalette(isDark)
    val glassStyle = remember(isDark) {
        resolveReaderGlassStyle(if (isDark) "#14161A" else "#F6F5F1", isDark)
    }
    val quietFill = if (isDark) Color(0x18FFFFFF) else Color(0x0B000000)
    val accentFill = if (isDark) Color(0x283B9EFF) else Color(0x161B88EE)
    val activeChipFill = if (isDark) Color(0x2AFFFFFF) else Color(0xD9FFFFFF)
    val errorColor = Color(0xFFDC2626)

    var activeTab by remember { mutableIntStateOf(0) } // 0 = 音色, 1 = 跳过规则
    var skipBracketed by remember(skipConfig) { mutableStateOf(skipConfig.skipBracketedNotes) }
    var skipUrls by remember(skipConfig) { mutableStateOf(skipConfig.skipUrlsAndEmails) }
    var skipSymbols by remember(skipConfig) { mutableStateOf(skipConfig.skipSymbolOnlyLines) }
    var customPatterns by remember(skipConfig) { mutableStateOf(skipConfig.customSkipPatterns) }

    var ruleDraft by remember { mutableStateOf("") }
    var useRegexMode by remember { mutableStateOf(false) }
    var draftError by remember { mutableStateOf<String?>(null) }

    val draftConfig = remember(skipBracketed, skipUrls, skipSymbols, customPatterns) {
        TtsSkipRuleConfig(
            skipBracketedNotes = skipBracketed,
            skipUrlsAndEmails = skipUrls,
            skipSymbolOnlyLines = skipSymbols,
            customSkipPatterns = customPatterns,
        )
    }
    val previewSource = remember(currentSentencePreview) {
        currentSentencePreview.trim().ifBlank { SAMPLE_TTS_PREVIEW_TEXT }
    }
    val previewResult = remember(draftConfig, previewSource) {
        applyTtsSkipRules(previewSource, draftConfig)
    }

    fun tryAddDraftRule() {
        val trimmed = ruleDraft.trim()
        if (trimmed.isEmpty()) {
            draftError = "请输入要跳过的关键词或正则表达式"
            return
        }
        val finalPattern = if (useRegexMode) {
            try {
                Regex(trimmed)
                trimmed
            } catch (err: Throwable) {
                draftError = "正则语法有误：${err.message?.lineSequence()?.firstOrNull() ?: "请检查括号或转义"}"
                return
            }
        } else {
            Regex.escape(trimmed)
        }
        if (finalPattern !in customPatterns) {
            customPatterns = customPatterns + finalPattern
        }
        ruleDraft = ""
        draftError = null
    }

    val sheetShape = RoundedCornerShape(
        topStart = OmniShapeTokens.RADIUS_SHEET,
        topEnd = OmniShapeTokens.RADIUS_SHEET,
    )

    OmniHardwareBlurModalOverlay(
        onDismissRequest = onDismiss,
        blurRadiusDp = 28.dp,
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0x38000000))
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onDismiss,
                )
                .statusBarsPadding()
                .padding(top = 24.dp),
            contentAlignment = Alignment.BottomCenter,
        ) {
            OmniGlassSurface(
                glassStyle = glassStyle,
                shape = sheetShape,
                enableBackdropBlur = true,
                shadowElevation = if (isDark) 16.dp else 12.dp,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 600.dp)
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
                    .imePadding(),
            ) {
                // Drag handle
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 10.dp, bottom = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .width(36.dp)
                            .height(4.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(glassStyle.strokeOuter),
                    )
                }

                // Header with segmented tabs + close
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(quietFill)
                            .padding(3.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        listOf("音色", "跳过规则").forEachIndexed { idx, label ->
                            val selected = activeTab == idx
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(if (selected) activeChipFill else Color.Transparent)
                                    .clickable(role = Role.Tab) { activeTab = idx }
                                    .padding(horizontal = 14.dp, vertical = 6.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = label,
                                    fontSize = 13.sp,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                    color = if (selected) glassStyle.inkPrimary else glassStyle.inkSecondary,
                                )
                            }
                        }
                    }

                    Text(
                        text = "完成",
                        color = palette.accent,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(role = Role.Button, onClick = onDismiss)
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }

                if (statusFeedback.isNotBlank()) {
                    Text(
                        text = statusFeedback,
                        color = palette.accent,
                        fontSize = 12.sp,
                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
                    )
                }

                HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 20.dp, vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (activeTab == 0) {
                        if (onSelectPitch != null) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = "音调质感",
                                    color = glassStyle.inkSecondary,
                                    fontSize = 12.sp,
                                )
                                Text(
                                    text = "${String.format("%.2f", currentPitch)}x",
                                    color = palette.accent,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                TTS_PITCH_PRESETS.forEach { (pitchVal, label) ->
                                    val isCur = kotlin.math.abs(currentPitch - pitchVal) < 0.04
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(34.dp)
                                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                            .background(if (isCur) accentFill else quietFill)
                                            .omniPressable { onSelectPitch(pitchVal) },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            text = label,
                                            fontSize = 12.sp,
                                            fontWeight = if (isCur) FontWeight.SemiBold else FontWeight.Normal,
                                            color = if (isCur) palette.accent else glassStyle.inkPrimary,
                                        )
                                    }
                                }
                            }
                            HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)
                        }

                        // Default system voice only (other ROM-reported voices are omitted as unreliable)
                        GlassVoiceRow(
                            title = "系统默认音色",
                            subtitle = "跟随设备系统默认语音引擎",
                            selected = true,
                            primaryInk = glassStyle.inkPrimary,
                            secondaryInk = glassStyle.inkSecondary,
                            accent = palette.accent,
                            quietFill = quietFill,
                            onSelect = { onSelectVoice(null) },
                            onPreview = onPreviewVoice?.let { fn -> { fn(null) } },
                        )

                        if (onToggleBackgroundPlayback != null) {
                            HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)
                            GlassSkipToggleRow(
                                title = "后台播放",
                                subtitle = "切到后台或息屏时继续听书",
                                checked = backgroundPlaybackEnabled,
                                primaryInk = glassStyle.inkPrimary,
                                secondaryInk = glassStyle.inkSecondary,
                                accent = palette.accent,
                                onCheckedChange = onToggleBackgroundPlayback,
                            )
                        }

                        if (onOpenSystemTtsSettings != null) {
                            HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(38.dp)
                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                        .background(quietFill)
                                        .omniPressable(onClick = onOpenSystemTtsSettings),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = "切换系统语音引擎",
                                        color = glassStyle.inkPrimary,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium,
                                    )
                                }
                                Text(
                                    text = "当前使用系统默认语音引擎。如需切换其他语音引擎（如 Google / 讯飞 / MultiTTS 等），可前往系统语音设置调整；也可使用上方「音调质感」即时调整声音风格。",
                                    color = glassStyle.inkSecondary,
                                    fontSize = 11.sp,
                                    lineHeight = 16.sp,
                                )
                            }
                        }
                    } else {
                        // Built-in skip switches
                        GlassSkipToggleRow(
                            title = "跳过括号内注释/旁白",
                            subtitle = "（注…）(PS…)【作者说…】",
                            checked = skipBracketed,
                            primaryInk = glassStyle.inkPrimary,
                            secondaryInk = glassStyle.inkSecondary,
                            accent = palette.accent,
                            onCheckedChange = { skipBracketed = it },
                        )
                        HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)
                        GlassSkipToggleRow(
                            title = "跳过网址与邮箱",
                            subtitle = "http(s)://、www.、邮箱地址",
                            checked = skipUrls,
                            primaryInk = glassStyle.inkPrimary,
                            secondaryInk = glassStyle.inkSecondary,
                            accent = palette.accent,
                            onCheckedChange = { skipUrls = it },
                        )
                        HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)
                        GlassSkipToggleRow(
                            title = "跳过纯符号分割线",
                            subtitle = "===、---、*** 等分隔行",
                            checked = skipSymbols,
                            primaryInk = glassStyle.inkPrimary,
                            secondaryInk = glassStyle.inkSecondary,
                            accent = palette.accent,
                            onCheckedChange = { skipSymbols = it },
                        )
                        HorizontalDivider(thickness = 0.5.dp, color = glassStyle.strokeOuter)

                        // Quick preset chips
                        Text(
                            text = "常用跳过模板（点击启用/移除）",
                            color = glassStyle.inkSecondary,
                            fontSize = 12.sp,
                        )
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            TTS_SKIP_PRESETS.forEach { preset ->
                                val active = preset.pattern in customPatterns
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                        .background(if (active) accentFill else quietFill)
                                        .omniPressable {
                                            customPatterns = if (active) {
                                                customPatterns.filterNot { it == preset.pattern }
                                            } else {
                                                customPatterns + preset.pattern
                                            }
                                        }
                                        .padding(horizontal = 12.dp, vertical = 7.dp),
                                ) {
                                    Text(
                                        text = if (active) "✓ ${preset.label}" else "+ ${preset.label}",
                                        fontSize = 12.sp,
                                        fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                                        color = if (active) palette.accent else glassStyle.inkPrimary,
                                    )
                                }
                            }
                        }

                        // Structured custom rule input (Keyword vs Regex)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = "自定义跳过规则",
                                color = glassStyle.inkPrimary,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                            )
                            Row(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(quietFill)
                                    .padding(2.dp),
                                horizontalArrangement = Arrangement.spacedBy(2.dp),
                            ) {
                                listOf(false to "关键词", true to "正则").forEach { (isRegex, label) ->
                                    val sel = useRegexMode == isRegex
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                            .background(if (sel) activeChipFill else Color.Transparent)
                                            .clickable {
                                                useRegexMode = isRegex
                                                draftError = null
                                            }
                                            .padding(horizontal = 10.dp, vertical = 4.dp),
                                    ) {
                                        Text(
                                            text = label,
                                            fontSize = 11.sp,
                                            fontWeight = if (sel) FontWeight.Medium else FontWeight.Normal,
                                            color = if (sel) glassStyle.inkPrimary else glassStyle.inkSecondary,
                                        )
                                    }
                                }
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            OutlinedTextField(
                                value = ruleDraft,
                                onValueChange = {
                                    ruleDraft = it
                                    if (draftError != null) draftError = null
                                },
                                placeholder = {
                                    Text(
                                        text = if (useRegexMode) "例如：^第\\d+页$" else "输入不想朗读的词句",
                                        fontSize = 12.sp,
                                        color = glassStyle.inkSecondary,
                                    )
                                },
                                singleLine = true,
                                shape = RoundedCornerShape(12.dp),
                                colors = OutlinedTextFieldDefaults.colors(
                                    focusedTextColor = glassStyle.inkPrimary,
                                    unfocusedTextColor = glassStyle.inkPrimary,
                                    focusedContainerColor = quietFill,
                                    unfocusedContainerColor = quietFill,
                                    focusedBorderColor = palette.accent,
                                    unfocusedBorderColor = glassStyle.strokeOuter,
                                    cursorColor = palette.accent,
                                ),
                                modifier = Modifier.weight(1f),
                            )
                            Box(
                                modifier = Modifier
                                    .height(48.dp)
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(accentFill)
                                    .omniPressable { tryAddDraftRule() }
                                    .padding(horizontal = 14.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = "添加",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = palette.accent,
                                )
                            }
                        }

                        if (draftError != null) {
                            Text(
                                text = draftError.orEmpty(),
                                color = errorColor,
                                fontSize = 11.sp,
                            )
                        }

                        if (customPatterns.isNotEmpty()) {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                customPatterns.forEachIndexed { idx, pat ->
                                    val isInvalid = remember(pat) {
                                        runCatching { Regex(pat) }.isFailure
                                    }
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(10.dp))
                                            .background(quietFill)
                                            .padding(horizontal = 12.dp, vertical = 8.dp),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            text = pat,
                                            color = if (isInvalid) errorColor else glassStyle.inkPrimary,
                                            fontSize = 12.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f),
                                        )
                                        if (isInvalid) {
                                            Text("语法错", color = errorColor, fontSize = 10.sp)
                                        }
                                        Box(
                                            modifier = Modifier
                                                .size(22.dp)
                                                .clip(RoundedCornerShape(11.dp))
                                                .clickable {
                                                    customPatterns = customPatterns.filterIndexed { i, _ -> i != idx }
                                                },
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            WeReadLineIcon(
                                                name = WeReadIconName.CLOSE,
                                                tint = glassStyle.inkSecondary,
                                                size = 12.dp,
                                                strokeWidth = 1.8.dp,
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        // Live filtered preview
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(quietFill)
                                .padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(
                                text = if (currentSentencePreview.isNotBlank()) "当前朗读句过滤预览" else "朗读过滤效果预览",
                                color = glassStyle.inkSecondary,
                                fontSize = 11.sp,
                            )
                            Text(
                                text = previewResult.ifBlank { "（过滤后无内容）" },
                                color = glassStyle.inkPrimary,
                                fontSize = 12.sp,
                                lineHeight = 18.sp,
                            )
                        }

                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(42.dp)
                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                .background(palette.accent)
                                .omniPressable {
                                    onSaveSkipConfig(draftConfig)
                                    onDismiss()
                                },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = "保存并立即应用",
                                color = Color.White,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                    }

                    Spacer(modifier = Modifier.height(6.dp))
                }
            }
        }
    }
    }
}

@Composable
private fun GlassVoiceRow(
    title: String,
    subtitle: String,
    selected: Boolean,
    primaryInk: Color,
    secondaryInk: Color,
    accent: Color,
    quietFill: Color,
    onSelect: () -> Unit,
    onPreview: (() -> Unit)?,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.RadioButton, onClick = onSelect)
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = if (selected) accent else primaryInk,
                fontSize = 14.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = secondaryInk,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (onPreview != null) {
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                    .background(quietFill)
                    .omniPressable(onClick = onPreview)
                    .padding(horizontal = 10.dp, vertical = 5.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "试听",
                    color = primaryInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
        }
        if (selected) {
            WeReadLineIcon(
                name = WeReadIconName.CHECK,
                tint = accent,
                size = 16.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
    }
}

@Composable
private fun GlassSkipToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    primaryInk: Color,
    secondaryInk: Color,
    accent: Color,
    onCheckedChange: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = primaryInk,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
            )
            Text(
                text = subtitle,
                color = secondaryInk,
                fontSize = 11.sp,
            )
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(checkedTrackColor = accent),
        )
    }
}
