package com.omnireader.feature.ui.tts

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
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
import com.omnireader.feature.ui.theme.WeReadBottomSheetContainer
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.weReadPalette
import com.omnireader.feature.ui.theme.weReadSubtleBorder

private const val SAMPLE_TTS_PREVIEW_TEXT =
    "第一章 启程（注：修订版）\n正文访问 https://example.com 了解更多。\n=========\n主角推开石门。"

/**
 * Standalone TTS system voice selector & narration skip-rule sheet.
 */
@Composable
fun TtsVoiceAndSkipSheet(
    voices: List<TtsVoiceOption>,
    selectedVoiceId: String?,
    skipConfig: TtsSkipRuleConfig,
    isDark: Boolean = false,
    onSelectVoice: (String?) -> Unit,
    onSaveSkipConfig: (TtsSkipRuleConfig) -> Unit,
    onDismiss: () -> Unit,
) {
    val palette = weReadPalette(isDark)
    var skipBracketed by remember(skipConfig) { mutableStateOf(skipConfig.skipBracketedNotes) }
    var skipUrls by remember(skipConfig) { mutableStateOf(skipConfig.skipUrlsAndEmails) }
    var skipSymbols by remember(skipConfig) { mutableStateOf(skipConfig.skipSymbolOnlyLines) }
    var customPatternsText by remember(skipConfig) {
        mutableStateOf(skipConfig.customSkipPatterns.joinToString("\n"))
    }

    val draftConfig = remember(skipBracketed, skipUrls, skipSymbols, customPatternsText) {
        TtsSkipRuleConfig(
            skipBracketedNotes = skipBracketed,
            skipUrlsAndEmails = skipUrls,
            skipSymbolOnlyLines = skipSymbols,
            customSkipPatterns = customPatternsText
                .lines()
                .map { it.trim() }
                .filter { it.isNotEmpty() },
        )
    }
    val previewResult = remember(draftConfig) {
        applyTtsSkipRules(SAMPLE_TTS_PREVIEW_TEXT, draftConfig)
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x66000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            )
            .statusBarsPadding()
            .padding(top = 12.dp),
        contentAlignment = Alignment.BottomCenter,
    ) {
        WeReadBottomSheetContainer(
            palette = palette,
            modifier = Modifier.clickable(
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
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "听书音色与跳过规则",
                        color = palette.primaryText,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "关闭",
                        color = palette.accent,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(role = Role.Button, onClick = onDismiss)
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 20.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {

                // Section 1: System Voices
                Text(
                    text = "系统音色",
                    color = palette.primaryText,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                )
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = palette.controlBg,
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(0.5.dp, palette.hairline, RoundedCornerShape(12.dp)),
                ) {
                    Column {
                        VoiceOptionRow(
                            title = "系统默认音色",
                            subtitle = "使用系统默认语音",
                            selected = selectedVoiceId.isNullOrBlank(),
                            palette = palette,
                            onClick = { onSelectVoice(null) },
                        )
                        if (voices.isEmpty()) {
                            HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)
                            Text(
                                text = "暂无其他可选音色，将使用系统默认语音",
                                color = palette.secondaryText,
                                fontSize = 12.sp,
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            )
                        } else {
                            voices.take(12).forEach { voice ->
                                HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)
                                val tag = if (voice.isNetworkRequired) "在线" else "离线"
                                VoiceOptionRow(
                                    title = voice.displayName,
                                    subtitle = "${voice.locale} · $tag",
                                    selected = selectedVoiceId == voice.voiceId,
                                    palette = palette,
                                    onClick = { onSelectVoice(voice.voiceId) },
                                )
                            }
                        }
                    }
                }

                HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)

                // Section 2: Skip Rules (TTS-only)
                Text(
                    text = "朗读跳过规则",
                    color = palette.primaryText,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                )

                SkipToggleRow(
                    title = "跳过括号内注释/旁白",
                    subtitle = "（…）(…)【…】[…]",
                    checked = skipBracketed,
                    palette = palette,
                    onCheckedChange = { skipBracketed = it },
                )
                SkipToggleRow(
                    title = "跳过网址与邮箱",
                    subtitle = "http(s)://、www.、邮箱",
                    checked = skipUrls,
                    palette = palette,
                    onCheckedChange = { skipUrls = it },
                )
                SkipToggleRow(
                    title = "跳过纯符号分割线",
                    subtitle = "===、---、*** 等符号行",
                    checked = skipSymbols,
                    palette = palette,
                    onCheckedChange = { skipSymbols = it },
                )

                OutlinedTextField(
                    value = customPatternsText,
                    onValueChange = { customPatternsText = it },
                    label = { Text("自定义跳过正则（每行一条）") },
                    placeholder = { Text("例如：PS[:：].*") },
                    minLines = 2,
                    maxLines = 4,
                    shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedTextColor = palette.primaryText,
                        unfocusedTextColor = palette.primaryText,
                        focusedContainerColor = palette.controlBg,
                        unfocusedContainerColor = palette.controlBg,
                        focusedBorderColor = palette.accent,
                        unfocusedBorderColor = weReadSubtleBorder(palette),
                        focusedLabelColor = palette.accent,
                        unfocusedLabelColor = palette.secondaryText,
                        cursorColor = palette.accent,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )

                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = palette.controlBg,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(
                            text = "朗读过滤预览",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                        )
                        Text(
                            text = previewResult.ifBlank { "（过滤后无内容）" },
                            color = palette.primaryText,
                            fontSize = 12.sp,
                            lineHeight = 18.sp,
                        )
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                ) {
                    WeReadPrimaryPillButton(
                        text = "保存规则",
                        palette = palette,
                        onClick = {
                            onSaveSkipConfig(draftConfig)
                            onDismiss()
                        },
                    )
                }
                Spacer(modifier = Modifier.height(6.dp))
                }
            }
        }
    }
}

@Composable
private fun VoiceOptionRow(
    title: String,
    subtitle: String,
    selected: Boolean,
    palette: com.omnireader.feature.ui.theme.WeReadPalette,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = if (selected) palette.accent else palette.primaryText,
                fontSize = 13.sp,
                fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = palette.secondaryText,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (selected) {
            WeReadLineIcon(
                name = WeReadIconName.CHECK,
                tint = palette.accent,
                size = 15.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
    }
}

@Composable
private fun SkipToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    palette: com.omnireader.feature.ui.theme.WeReadPalette,
    onCheckedChange: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = palette.primaryText,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
            )
            Text(
                text = subtitle,
                color = palette.secondaryText,
                fontSize = 11.sp,
            )
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(checkedTrackColor = palette.accent),
        )
    }
}
