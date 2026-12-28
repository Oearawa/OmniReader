package com.omnireader.feature.ui.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.computeContrastRatio
import com.omnireader.core.model.isValidHex6
import com.omnireader.core.model.normalizeHex6
import com.omnireader.feature.ui.theme.WeReadBottomSheetContainer
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import java.util.Locale
import java.util.UUID

private val PRESET_BG_COLORS = listOf("#F5EFE4", "#FFFFFF", "#EAE7DC", "#CBE6CE", "#E6EEF5", "#191A1C", "#121820", "#1F1B18")
private val PRESET_TEXT_COLORS = listOf("#2C261E", "#1F1F1F", "#1E2E22", "#1B2A38", "#D6DCE5", "#A6AAB0", "#E5D9C5", "#C8D6C8")
private val PRESET_SECONDARY_COLORS = listOf("#8A7D6B", "#8C8C8C", "#5E7563", "#64748B", "#7B8494", "#948A7C")
private val PRESET_ACCENT_COLORS = listOf("#1B88EE", "#2F7D57", "#B86B27", "#7C5CFF", "#D9465F", "#3B9EFF")

/**
 * Standalone custom reading theme color editor sheet with live reading preview
 * and WCAG 2.1 contrast ratio soft warning (< 4.5:1).
 */
@Composable
fun CustomThemeEditorSheet(
    palette: WeReadPalette,
    editingTheme: CustomThemeRecord?,
    onSaveAndApply: (CustomThemeRecord) -> Unit,
    onDelete: ((String) -> Unit)? = null,
    onDismiss: () -> Unit,
) {
    var name by remember(editingTheme?.themeId) {
        mutableStateOf(editingTheme?.name ?: "暖杏护眼")
    }
    var bgHexInput by remember(editingTheme?.themeId) {
        mutableStateOf(editingTheme?.backgroundHex ?: "#F7F1E3")
    }
    var textHexInput by remember(editingTheme?.themeId) {
        mutableStateOf(editingTheme?.textHex ?: "#2C261E")
    }
    var secondaryHexInput by remember(editingTheme?.themeId) {
        mutableStateOf(editingTheme?.secondaryTextHex ?: "#7A6F60")
    }
    var accentHexInput by remember(editingTheme?.themeId) {
        mutableStateOf(editingTheme?.accentHex ?: "#1B88EE")
    }
    var isDark by remember(editingTheme?.themeId) {
        mutableStateOf(editingTheme?.isDark ?: false)
    }

    val safeBgHex = normalizeHex6(bgHexInput, "#F5EFE4")
    val safeTextHex = normalizeHex6(textHexInput, "#2C261E")
    val safeSecHex = normalizeHex6(secondaryHexInput, "#8A7D6B")
    val safeAccentHex = normalizeHex6(accentHexInput, "#1B88EE")

    val previewBgColor = Color(parseHex6ColorOrFallback(safeBgHex, TxtThemePalette.SEPIA.bgInt))
    val previewTextColor = Color(parseHex6ColorOrFallback(safeTextHex, TxtThemePalette.SEPIA.textInt))
    val previewSecColor = Color(parseHex6ColorOrFallback(safeSecHex, TxtThemePalette.SEPIA.metaInt))
    val previewAccentColor = Color(parseHex6ColorOrFallback(safeAccentHex, android.graphics.Color.parseColor("#1B88EE")))

    val contrastRatio = remember(safeTextHex, safeBgHex) {
        computeContrastRatio(safeTextHex, safeBgHex)
    }
    val lowContrast = contrastRatio < 4.5
    val contrastText = String.format(Locale.US, "%.2f:1", contrastRatio)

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
                    .imePadding()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 20.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = if (editingTheme == null) "新建自定义主题" else "编辑自定义主题",
                        color = palette.primaryText,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "取消",
                        color = palette.secondaryText,
                        fontSize = 14.sp,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(role = Role.Button, onClick = onDismiss)
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }

                // Live reading preview card
                Surface(
                    shape = RoundedCornerShape(14.dp),
                    color = previewBgColor,
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(0.75.dp, palette.hairline, RoundedCornerShape(14.dp)),
                ) {
                    Column(
                        modifier = Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = "第一章 · 实时预览",
                                color = previewSecColor,
                                fontSize = 11.sp,
                                maxLines = 1,
                            )
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(previewAccentColor.copy(alpha = 0.16f))
                                    .padding(horizontal = 8.dp, vertical = 2.dp),
                            ) {
                                Text(
                                    text = "强调色示例",
                                    color = previewAccentColor,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }
                        Text(
                            text = "风起青萍之末，云卷云舒间，纸页上的墨色应当温润而清晰，让长时间阅读依然从容舒适。",
                            color = previewTextColor,
                            fontSize = 15.sp,
                            lineHeight = 23.sp,
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = "对比度 $contrastText",
                                color = if (lowContrast) Color(0xFFD97706) else Color(0xFF16A34A),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Medium,
                            )
                            Text(
                                text = if (lowContrast) "对比度偏低" else "对比度良好",
                                color = if (lowContrast) Color(0xFFD97706) else previewSecColor,
                                fontSize = 11.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }

                // Theme name input
                OutlinedTextField(
                    value = name,
                    onValueChange = { if (it.length <= 20) name = it },
                    label = { Text("主题名称") },
                    singleLine = true,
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

                ColorPickerSection(
                    label = "背景色",
                    value = bgHexInput,
                    presets = PRESET_BG_COLORS,
                    palette = palette,
                    onValueChange = { bgHexInput = it },
                )

                ColorPickerSection(
                    label = "正文色",
                    value = textHexInput,
                    presets = PRESET_TEXT_COLORS,
                    palette = palette,
                    onValueChange = { textHexInput = it },
                )

                ColorPickerSection(
                    label = "辅助色（页眉/页脚）",
                    value = secondaryHexInput,
                    presets = PRESET_SECONDARY_COLORS,
                    palette = palette,
                    onValueChange = { secondaryHexInput = it },
                )

                ColorPickerSection(
                    label = "强调色（高亮/选中）",
                    value = accentHexInput,
                    presets = PRESET_ACCENT_COLORS,
                    palette = palette,
                    onValueChange = { accentHexInput = it },
                )

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "深色主题模式",
                            color = palette.primaryText,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                        )
                        Text(
                            text = "深色界面与插图降亮",
                            color = palette.secondaryText,
                            fontSize = 11.sp,
                        )
                    }
                    Switch(
                        checked = isDark,
                        onCheckedChange = { isDark = it },
                        colors = SwitchDefaults.colors(checkedTrackColor = palette.accent),
                    )
                }

                HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)

                val allValid = isValidHex6(bgHexInput) &&
                    isValidHex6(textHexInput) &&
                    isValidHex6(secondaryHexInput) &&
                    isValidHex6(accentHexInput)

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (editingTheme != null && onDelete != null) {
                        WeReadTonalPillButton(
                            text = "删除",
                            palette = palette,
                            onClick = { onDelete(editingTheme.themeId) },
                        )
                    }
                    Spacer(modifier = Modifier.weight(1f))
                    WeReadPrimaryPillButton(
                        text = "保存并应用",
                        palette = palette,
                        enabled = allValid && name.isNotBlank(),
                        onClick = {
                            val now = System.currentTimeMillis()
                            val themeId = editingTheme?.themeId
                                ?: "theme_${UUID.randomUUID().toString().replace("-", "").take(12)}"
                            val record = CustomThemeRecord(
                                themeId = themeId,
                                name = name.trim().ifBlank { "自定义主题" },
                                backgroundHex = safeBgHex,
                                textHex = safeTextHex,
                                secondaryTextHex = safeSecHex,
                                accentHex = safeAccentHex,
                                isDark = isDark,
                                createdAt = editingTheme?.createdAt ?: now,
                                updatedAt = now,
                                deleted = false,
                            )
                            onSaveAndApply(record)
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun ColorPickerSection(
    label: String,
    value: String,
    presets: List<String>,
    palette: WeReadPalette,
    onValueChange: (String) -> Unit,
) {
    val valid = isValidHex6(value)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(text = label, color = palette.primaryText, fontSize = 13.sp, fontWeight = FontWeight.Medium)
            Text(
                text = if (valid) normalizeHex6(value, value) else "格式需为 #RRGGBB",
                color = if (valid) palette.secondaryText else Color(0xFFDC2626),
                fontSize = 11.sp,
            )
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            presets.forEach { hex ->
                val selected = normalizeHex6(value, "").equals(hex, ignoreCase = true)
                val color = Color(parseHex6ColorOrFallback(hex, android.graphics.Color.GRAY))
                Box(
                    modifier = Modifier
                        .size(24.dp)
                        .clip(CircleShape)
                        .background(color)
                        .border(
                            width = if (selected) 2.2.dp else 0.75.dp,
                            color = if (selected) palette.accent else palette.hairline,
                            shape = CircleShape,
                        )
                        .clickable(role = Role.Button) { onValueChange(hex) }
                        .semantics { contentDescription = "$label $hex" },
                )
            }
            Spacer(modifier = Modifier.width(4.dp))
            Box(
                modifier = Modifier
                    .width(92.dp)
                    .height(34.dp)
                    .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL))
                    .background(palette.controlBg)
                    .border(
                        width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                        color = if (valid) weReadSubtleBorder(palette) else Color(0xFFDC2626),
                        shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_CONTROL),
                    )
                    .padding(horizontal = 10.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                BasicTextField(
                    value = value,
                    onValueChange = { next ->
                        if (next.length <= 7) onValueChange(next.uppercase(Locale.US))
                    },
                    singleLine = true,
                    textStyle = TextStyle(
                        color = palette.primaryText,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                    ),
                    cursorBrush = SolidColor(palette.accent),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}
