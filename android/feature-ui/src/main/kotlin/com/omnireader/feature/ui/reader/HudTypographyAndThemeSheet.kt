package com.omnireader.feature.ui.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.engine.reader.epub.EpubTheme
import com.omnireader.feature.ui.theme.OmniGlassStyle
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniMorphingPillTabs
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSlidingNumber
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.OmniSurfacePalette
import com.omnireader.feature.ui.theme.SegmentedPillOption
import com.omnireader.feature.ui.theme.WeReadBottomSheetContainer
import com.omnireader.feature.ui.theme.WeReadCapsuleSlider
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.WeReadSheetDragHandle
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import com.omnireader.feature.ui.theme.weReadSubtleBorder
import kotlin.math.abs
import kotlin.math.roundToInt

internal fun glassInkPalette(
    base: WeReadPalette,
    glassStyle: OmniGlassStyle?,
): WeReadPalette {
    if (glassStyle == null) return base
    return base.copy(
        surface = glassStyle.fillFallback,
        primaryText = glassStyle.inkPrimary,
        secondaryText = glassStyle.inkSecondary,
        hairline = glassStyle.strokeOuter,
    )
}

internal fun glassCardSurfacePalette(
    isDark: Boolean,
    glassStyle: OmniGlassStyle?,
): OmniSurfacePalette {
    val base = omniSurfacePalette(isDark)
    if (glassStyle == null) return base
    return base.copy(
        paperSurface = if (isDark) Color(0xCC23252A) else Color(0xB8FFFFFF),
        inkPrimary = glassStyle.inkPrimary,
        inkSecondary = glassStyle.inkSecondary,
        inkHairline = glassStyle.strokeOuter,
    )
}

@Composable
internal fun ReaderSheetGlassContainer(
    palette: WeReadPalette,
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    if (glassStyle != null) {
        val shape = if (isSidePane) {
            RoundedCornerShape(OmniShapeTokens.RADIUS_SHEET)
        } else {
            RoundedCornerShape(
                topStart = OmniShapeTokens.RADIUS_SHEET,
                topEnd = OmniShapeTokens.RADIUS_SHEET,
            )
        }
        OmniGlassSurface(
            glassStyle = glassStyle,
            shape = shape,
            enableBackdropBlur = false,
            shadowElevation = 0.dp,
            modifier = Modifier
                .fillMaxWidth()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                if (!isSidePane) {
                    HorizontalDivider(
                        thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                        color = glassStyle.strokeOuter,
                    )
                    WeReadSheetDragHandle(palette = palette)
                }
                content()
            }
        }
    } else {
        WeReadBottomSheetContainer(
            palette = palette,
            showDragHandle = !isSidePane,
            content = content,
        )
    }
}

@Composable
internal fun ProgressSheet(
    palette: WeReadPalette,
    chapterTitle: String,
    progressRatio: Double,
    pageIndicatorText: String,
    canPrevChapter: Boolean,
    canNextChapter: Boolean,
    onPrevChapter: () -> Unit,
    onNextChapter: () -> Unit,
    onScrubProgressFraction: (Float) -> Unit,
    tocItems: List<ReaderHudTocItem> = emptyList(),
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
) {
    val sheetPalette = remember(palette, glassStyle) { glassInkPalette(palette, glassStyle) }
    val surfacePalette = remember(palette.isDark, glassStyle) {
        glassCardSurfacePalette(palette.isDark, glassStyle)
    }
    var draftFraction by remember(progressRatio) { mutableStateOf(progressRatio.toFloat().coerceIn(0f, 1f)) }
    var isScrubbing by remember { mutableStateOf(false) }
    val tocTitles = remember(tocItems) { tocItems.map { it.title } }
    val preview = remember(tocTitles, draftFraction, chapterTitle) {
        ReaderUxHelpers.previewChapterAtFraction(
            titles = tocTitles,
            fraction = draftFraction.toDouble(),
            fallbackTitle = chapterTitle.ifBlank { "当前阅读位置" },
        )
    }
    val pct = preview.percent

    ReaderSheetGlassContainer(
        palette = sheetPalette,
        isSidePane = isSidePane,
        glassStyle = glassStyle,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(
                    horizontal = OmniSpacingTokens.INSET_DEFAULT,
                    vertical = if (isSidePane) OmniSpacingTokens.INSET_DEFAULT else OmniSpacingTokens.SPACE_150,
                ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            if (isScrubbing) {
                Surface(
                    color = sheetPalette.accent,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL + 2.dp),
                    shadowElevation = 4.dp,
                    modifier = Modifier.align(Alignment.CenterHorizontally),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp),
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = preview.chapterTitle,
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.widthIn(max = 220.dp),
                        )
                        OmniSlidingNumber(
                            valueText = "$pct%",
                            color = Color.White.copy(alpha = 0.92f),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                        )
                    }
                }
            }

            OmniGroupedCard(
                surfacePalette = surfacePalette,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = if (isScrubbing) preview.chapterTitle else chapterTitle.ifBlank { "当前阅读位置" },
                        color = sheetPalette.primaryText,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(modifier = Modifier.width(OmniSpacingTokens.INLINE_RELAXED))
                    if (pageIndicatorText.isNotBlank() && !isScrubbing) {
                        Text(
                            text = "$pageIndicatorText · ",
                            color = sheetPalette.secondaryText,
                            fontSize = 12.sp,
                        )
                    }
                    OmniSlidingNumber(
                        valueText = "$pct%",
                        color = sheetPalette.accent,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                }

                Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_CARD))

                WeReadCapsuleSlider(
                    value = draftFraction,
                    onValueChange = {
                        isScrubbing = true
                        draftFraction = it
                    },
                    onValueChangeFinished = {
                        isScrubbing = false
                        onScrubProgressFraction(draftFraction)
                    },
                    palette = sheetPalette,
                    valueRange = 0f..1f,
                    centerPillText = "$pct%",
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                CapsuleTextButton(
                    text = "上一章",
                    enabled = canPrevChapter,
                    palette = sheetPalette,
                    onClick = onPrevChapter,
                )
                CapsuleTextButton(
                    text = "下一章",
                    enabled = canNextChapter,
                    palette = sheetPalette,
                    onClick = onNextChapter,
                )
            }
        }
    }
}

@Composable
internal fun ThemeAndBrightnessSheet(
    palette: WeReadPalette,
    windowBrightness: Float,
    onBrightnessChange: (Float) -> Unit,
    activeThemeWire: String,
    onSelectThemeWire: (String) -> Unit,
    customThemes: List<CustomThemeRecord> = emptyList(),
    onOpenCreateCustomTheme: (() -> Unit)? = null,
    onOpenEditCustomTheme: ((CustomThemeRecord) -> Unit)? = null,
    columnCount: Int,
    dualColumnMode: String = "auto",
    canUseDualColumn: Boolean,
    onSelectColumnCount: (Int) -> Unit,
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
) {
    val sheetPalette = remember(palette, glassStyle) { glassInkPalette(palette, glassStyle) }
    val surfacePalette = remember(palette.isDark, glassStyle) {
        glassCardSurfacePalette(palette.isDark, glassStyle)
    }

    ReaderSheetGlassContainer(
        palette = sheetPalette,
        isSidePane = isSidePane,
        glassStyle = glassStyle,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(
                    horizontal = OmniSpacingTokens.INSET_DEFAULT,
                    vertical = if (isSidePane) OmniSpacingTokens.INSET_DEFAULT else OmniSpacingTokens.SPACE_150,
                ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            OmniGroupedCard(
                surfacePalette = surfacePalette,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
            ) {
                Text(
                    text = "阅读主题",
                    color = sheetPalette.secondaryText,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier.padding(bottom = OmniSpacingTokens.STACK_TIGHT),
                )
                WeReadCapsuleSlider(
                    value = windowBrightness,
                    onValueChange = onBrightnessChange,
                    palette = sheetPalette,
                    valueRange = 0.1f..1.0f,
                    leftIcon = WeReadIconName.SUN_DIM,
                    rightIcon = WeReadIconName.SUN,
                    leftContentDescription = "降低亮度",
                    rightContentDescription = "提高亮度",
                    onLeftClick = { onBrightnessChange((windowBrightness - 0.12f).coerceAtLeast(0.1f)) },
                    onRightClick = { onBrightnessChange((windowBrightness + 0.12f).coerceAtMost(1.0f)) },
                )

                Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_CARD))

                val row1Swatches = listOf(
                    Triple(EpubTheme.LIGHT.wireValue, "浅色", Color(0xFFFFFFFF)),
                    Triple(EpubTheme.SEPIA.wireValue, "护眼", Color(0xFFF5EFE4)),
                    Triple(EpubTheme.GREEN.wireValue, "浅绿", Color(0xFFCBE6CE)),
                    Triple(EpubTheme.DARK.wireValue, "深色", Color(0xFF191A1C)),
                )
                val row2Swatches = BUILT_IN_EDITORIAL_PRESET_THEMES.map { preset ->
                    Triple(
                        "custom:${preset.themeId}",
                        preset.name,
                        Color(parseHex6ColorOrFallback(preset.backgroundHex, TxtThemePalette.SEPIA.bgInt)),
                    )
                }
                val swatchRows = listOf(row1Swatches, row2Swatches)
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                ) {
                    swatchRows.forEach { rowItems ->
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                        ) {
                            rowItems.forEach { (wire, label, fillColor) ->
                                val selected = activeThemeWire == wire
                                val matchedPreset = BUILT_IN_EDITORIAL_PRESET_THEMES.firstOrNull { "custom:${it.themeId}" == wire }
                                val isDarkSwatch = wire == EpubTheme.DARK.wireValue || matchedPreset?.isDark == true
                                val textColor = if (matchedPreset != null) {
                                    Color(parseHex6ColorOrFallback(matchedPreset.textHex, TxtThemePalette.SEPIA.textInt))
                                } else if (isDarkSwatch) {
                                    Color(0xFFD0D4DA)
                                } else {
                                    Color(0xFF2C261E)
                                }
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(40.dp)
                                        .omniPressable { onSelectThemeWire(wire) }
                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                        .background(fillColor)
                                        .border(
                                            width = if (selected) 2.dp else OmniShapeTokens.BORDER_WIDTH,
                                            color = if (selected) sheetPalette.accent else weReadSubtleBorder(sheetPalette),
                                            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                        )
                                        .then(
                                            if (selected) {
                                                Modifier.padding(2.dp).border(
                                                    width = 1.dp,
                                                    color = if (sheetPalette.isDark) Color(0x88000000) else Color(0xCCFFFFFF),
                                                    shape = RoundedCornerShape(10.dp),
                                                )
                                            } else {
                                                Modifier
                                            },
                                        )
                                        .semantics { contentDescription = label },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = label,
                                        color = textColor,
                                        fontSize = 12.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                        maxLines = 1,
                                    )
                                }
                            }
                        }
                    }
                }

                val userCustomThemes = customThemes.filter { !it.deleted && !isBuiltInPresetThemeId(it.themeId) }
                if (userCustomThemes.isNotEmpty() || onOpenCreateCustomTheme != null) {
                    Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_TIGHT))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        userCustomThemes.forEach { ct ->
                            val wire = "custom:${ct.themeId}"
                            val selected = activeThemeWire == wire
                            val bgCol = Color(parseHex6ColorOrFallback(ct.backgroundHex, TxtThemePalette.SEPIA.bgInt))
                            val txtCol = Color(parseHex6ColorOrFallback(ct.textHex, TxtThemePalette.SEPIA.textInt))
                            Row(
                                modifier = Modifier
                                    .height(36.dp)
                                    .omniPressable { onSelectThemeWire(wire) }
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                    .background(bgCol)
                                    .border(
                                        width = if (selected) 2.dp else OmniShapeTokens.BORDER_WIDTH,
                                        color = if (selected) sheetPalette.accent else weReadSubtleBorder(sheetPalette),
                                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                    )
                                    .padding(horizontal = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Text(
                                    text = ct.name,
                                    color = txtCol,
                                    fontSize = 12.sp,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                if (onOpenEditCustomTheme != null) {
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                            .clickable(role = Role.Button) { onOpenEditCustomTheme(ct) }
                                            .padding(2.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        WeReadLineIcon(
                                            name = WeReadIconName.EDIT,
                                            tint = txtCol.copy(alpha = 0.8f),
                                            size = 13.dp,
                                            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                                        )
                                    }
                                }
                            }
                        }
                        if (onOpenCreateCustomTheme != null) {
                            WeReadTonalPillButton(
                                text = "自定义",
                                palette = sheetPalette,
                                leadingIcon = WeReadIconName.PLUS,
                                active = true,
                                onClick = onOpenCreateCustomTheme,
                            )
                        }
                    }
                }
            }

            OmniGroupedCard(
                surfacePalette = surfacePalette,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("分栏", color = sheetPalette.secondaryText, fontSize = 13.sp)
                    if (canUseDualColumn) {
                        val selectedKey = when (dualColumnMode.trim().lowercase()) {
                            "single" -> "single"
                            "double" -> "double"
                            else -> "auto"
                        }
                        OmniMorphingPillTabs(
                            options = listOf(
                                SegmentedPillOption("auto", "自动"),
                                SegmentedPillOption("single", "单栏"),
                                SegmentedPillOption("double", "双栏"),
                            ),
                            selectedKey = selectedKey,
                            surfacePalette = surfacePalette,
                            onSelect = { key ->
                                val nextCols = when (key) {
                                    "double" -> 2
                                    "single" -> 1
                                    else -> 0
                                }
                                onSelectColumnCount(nextCols)
                            },
                            modifier = Modifier.weight(1f),
                        )
                    } else {
                        CapsuleChoiceChip(
                            label = "单栏",
                            selected = columnCount == 1,
                            enabled = true,
                            palette = sheetPalette,
                            onClick = { onSelectColumnCount(1) },
                        )
                        CapsuleChoiceChip(
                            label = "双栏(横屏可用)",
                            selected = false,
                            enabled = false,
                            palette = sheetPalette,
                            onClick = {},
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun TypographySheet(
    palette: WeReadPalette,
    fontSizePx: Int,
    onFontSizeChange: (Int) -> Unit,
    horizontalMarginDp: Int,
    onHorizontalMarginChange: (Int) -> Unit,
    lineHeightMultiplier: Double,
    onLineHeightChange: (Double) -> Unit,
    paragraphSpacingEm: Double,
    onParagraphSpacingChange: (Double) -> Unit,
    firstLineIndent: Boolean,
    onFirstLineIndentChange: (Boolean) -> Unit,
    fontFamilyWire: String,
    onFontFamilyChange: (String) -> Unit,
    customFonts: List<CustomFontRecord> = emptyList(),
    onImportCustomFontClick: (() -> Unit)? = null,
    onDeleteCustomFont: ((String) -> Unit)? = null,
    supportsEditorialTypography: Boolean,
    pageTurnLabel: String,
    pageTurnOptions: List<ReaderHudPageTurnOption>,
    onSelectPageTurnOption: (String) -> Unit,
    subPanel: ReaderTypographySubPanel,
    onToggleSubPanel: (ReaderTypographySubPanel) -> Unit,
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
) {
    val sheetPalette = remember(palette, glassStyle) { glassInkPalette(palette, glassStyle) }
    val surfacePalette = remember(palette.isDark, glassStyle) {
        glassCardSurfacePalette(palette.isDark, glassStyle)
    }
    val lhRounded = (lineHeightMultiplier * 10.0).roundToInt() / 10.0

    ReaderSheetGlassContainer(
        palette = sheetPalette,
        isSidePane = isSidePane,
        glassStyle = glassStyle,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(
                    horizontal = OmniSpacingTokens.INSET_DEFAULT,
                    vertical = if (isSidePane) OmniSpacingTokens.INSET_DEFAULT else OmniSpacingTokens.SPACE_150,
                ),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            OmniGroupedCard(
                surfacePalette = surfacePalette,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = OmniSpacingTokens.STACK_TIGHT),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "字号与排版",
                        color = sheetPalette.secondaryText,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        TypographyMetricBadge(
                            prefix = "字号",
                            valueText = "$fontSizePx",
                            palette = sheetPalette,
                        )
                        TypographyMetricBadge(
                            prefix = "边距",
                            valueText = "$horizontalMarginDp",
                            palette = sheetPalette,
                        )
                        TypographyMetricBadge(
                            prefix = "行距",
                            valueText = "$lhRounded",
                            palette = sheetPalette,
                        )
                    }
                }

                WeReadCapsuleSlider(
                    value = fontSizePx.toFloat(),
                    onValueChange = { raw ->
                        val snapped = raw.roundToInt().coerceIn(12, 36)
                        if (snapped != fontSizePx) onFontSizeChange(snapped)
                    },
                    palette = sheetPalette,
                    valueRange = 12f..36f,
                    leftIcon = WeReadIconName.MINUS,
                    rightIcon = WeReadIconName.PLUS,
                    centerPillText = "字号 $fontSizePx",
                    leftContentDescription = "A-",
                    rightContentDescription = "A+",
                    onLeftClick = { onFontSizeChange((fontSizePx - 2).coerceAtLeast(12)) },
                    onRightClick = { onFontSizeChange((fontSizePx + 2).coerceAtMost(36)) },
                )

                Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_TIGHT))

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                ) {
                    WeReadCapsuleSlider(
                        value = horizontalMarginDp.toFloat(),
                        onValueChange = { raw ->
                            val snapped = raw.roundToInt().coerceIn(12, 40)
                            if (snapped != horizontalMarginDp) onHorizontalMarginChange(snapped)
                        },
                        palette = sheetPalette,
                        valueRange = 12f..40f,
                        leftLabel = "小",
                        rightLabel = "大",
                        centerPillText = "边距 $horizontalMarginDp",
                        leftContentDescription = "减小边距",
                        rightContentDescription = "增大边距",
                        onLeftClick = { onHorizontalMarginChange((horizontalMarginDp - 4).coerceAtLeast(12)) },
                        onRightClick = { onHorizontalMarginChange((horizontalMarginDp + 4).coerceAtMost(40)) },
                        modifier = Modifier.weight(1f),
                    )

                    WeReadCapsuleSlider(
                        value = lineHeightMultiplier.toFloat(),
                        onValueChange = { raw ->
                            val snapped = ((raw * 10f).roundToInt() / 10.0).coerceIn(1.3, 2.2)
                            if (abs(snapped - lineHeightMultiplier) >= 0.05) onLineHeightChange(snapped)
                        },
                        palette = sheetPalette,
                        valueRange = 1.3f..2.2f,
                        leftLabel = "紧",
                        rightLabel = "松",
                        centerPillText = "行距 $lhRounded",
                        leftContentDescription = "收紧行距",
                        rightContentDescription = "加宽行距",
                        onLeftClick = { onLineHeightChange((lineHeightMultiplier - 0.2).coerceAtLeast(1.3)) },
                        onRightClick = { onLineHeightChange((lineHeightMultiplier + 0.2).coerceAtMost(2.2)) },
                        modifier = Modifier.weight(1f),
                    )
                }
            }

            OmniGroupedCard(
                surfacePalette = surfacePalette,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_COMPACT),
            ) {
                Text(
                    text = "翻页方式",
                    color = sheetPalette.secondaryText,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier.padding(bottom = OmniSpacingTokens.STACK_TIGHT),
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                ) {
                    val activeCustom = customFonts.firstOrNull { "custom:${it.fontId}" == fontFamilyWire }
                    val fontLabel = when {
                        activeCustom != null -> activeCustom.displayName
                        fontFamilyWire == "serif" -> "宋体"
                        fontFamilyWire == "kai" -> "楷体"
                        fontFamilyWire == "book" -> "原书"
                        fontFamilyWire.startsWith("custom:") -> "默认"
                        else -> "默认"
                    }
                    WeReadTonalPillButton(
                        text = "字体 $fontLabel",
                        palette = sheetPalette,
                        trailingIcon = WeReadIconName.CHEVRON_RIGHT,
                        active = subPanel == ReaderTypographySubPanel.FONT_FAMILY,
                        enabled = true,
                        onClick = { onToggleSubPanel(ReaderTypographySubPanel.FONT_FAMILY) },
                        modifier = Modifier.weight(1f),
                    )
                    WeReadTonalPillButton(
                        text = if (supportsEditorialTypography) "缩进段距" else "行段间距",
                        palette = sheetPalette,
                        trailingIcon = if (supportsEditorialTypography) WeReadIconName.CHEVRON_RIGHT else null,
                        active = subPanel == ReaderTypographySubPanel.INDENT_AND_SPACING,
                        enabled = supportsEditorialTypography,
                        onClick = { onToggleSubPanel(ReaderTypographySubPanel.INDENT_AND_SPACING) },
                        modifier = Modifier.weight(1f),
                    )
                    WeReadTonalPillButton(
                        text = pageTurnLabel,
                        palette = sheetPalette,
                        trailingIcon = WeReadIconName.CHEVRON_RIGHT,
                        active = subPanel == ReaderTypographySubPanel.PAGE_TURN_OR_FLOW,
                        enabled = true,
                        onClick = { onToggleSubPanel(ReaderTypographySubPanel.PAGE_TURN_OR_FLOW) },
                        modifier = Modifier.weight(1f),
                    )
                }

                when (subPanel) {
                    ReaderTypographySubPanel.FONT_FAMILY -> {
                        Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_CARD))
                        Column(
                            modifier = Modifier.fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                            ) {
                                listOf("system" to "系统", "serif" to "宋体", "kai" to "楷体", "book" to "原书").forEach { (wire, label) ->
                                    CapsuleChoiceChip(
                                        label = label,
                                        selected = fontFamilyWire == wire,
                                        enabled = true,
                                        palette = sheetPalette,
                                        onClick = { onFontFamilyChange(wire) },
                                    )
                                }
                            }
                            if (customFonts.isNotEmpty()) {
                                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    for (cf in customFonts) {
                                        val wire = "custom:${cf.fontId}"
                                        val selected = fontFamilyWire == wire
                                        val sizeLabel = if (cf.sizeBytes >= 1024L * 1024L) {
                                            String.format(java.util.Locale.US, "%.1f MB", cf.sizeBytes / (1024f * 1024f))
                                        } else {
                                            "${(cf.sizeBytes / 1024L).coerceAtLeast(1L)} KB"
                                        }
                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                                .background(if (selected) sheetPalette.accent.copy(alpha = 0.10f) else sheetPalette.controlBg)
                                                .border(
                                                    width = if (selected) 1.dp else OmniShapeTokens.HAIRLINE_WIDTH,
                                                    color = if (selected) sheetPalette.accent else sheetPalette.hairline,
                                                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                                )
                                                .clickable(role = Role.Button) { onFontFamilyChange(wire) }
                                                .padding(horizontal = 12.dp, vertical = 8.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                        ) {
                                            Column(
                                                modifier = Modifier.weight(1f),
                                                verticalArrangement = Arrangement.spacedBy(1.dp),
                                            ) {
                                                Text(
                                                    text = cf.displayName,
                                                    color = if (selected) sheetPalette.accent else sheetPalette.primaryText,
                                                    fontSize = 13.sp,
                                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                                Text(
                                                    text = "${cf.format.uppercase()} · $sizeLabel",
                                                    color = sheetPalette.secondaryText,
                                                    fontSize = 11.sp,
                                                )
                                            }
                                            if (onDeleteCustomFont != null) {
                                                Text(
                                                    text = "删除",
                                                    color = sheetPalette.secondaryText,
                                                    fontSize = 12.sp,
                                                    modifier = Modifier
                                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_COVER))
                                                        .clickable(role = Role.Button) {
                                                            if (selected) onFontFamilyChange("system")
                                                            onDeleteCustomFont(cf.fontId)
                                                        }
                                                        .padding(horizontal = 8.dp, vertical = 4.dp),
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            if (onImportCustomFontClick != null) {
                                WeReadTonalPillButton(
                                    text = "导入本地字体（.ttf / .otf）",
                                    palette = sheetPalette,
                                    leadingIcon = WeReadIconName.PLUS,
                                    active = true,
                                    onClick = onImportCustomFontClick,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                        }
                    }

                    ReaderTypographySubPanel.INDENT_AND_SPACING -> {
                        Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_CARD))
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("首行缩进", color = sheetPalette.secondaryText, fontSize = 12.sp)
                            Switch(
                                checked = firstLineIndent,
                                onCheckedChange = onFirstLineIndentChange,
                                colors = SwitchDefaults.colors(
                                    checkedThumbColor = Color.White,
                                    checkedTrackColor = sheetPalette.accent,
                                ),
                            )
                            Spacer(modifier = Modifier.width(6.dp))
                            Text("段距", color = sheetPalette.secondaryText, fontSize = 12.sp)
                            listOf(0.3 to "紧凑", 0.5 to "适中", 0.8 to "宽松").forEach { (ps, label) ->
                                CapsuleChoiceChip(
                                    label = label,
                                    selected = abs(paragraphSpacingEm - ps) < 0.08,
                                    enabled = true,
                                    palette = sheetPalette,
                                    onClick = { onParagraphSpacingChange(ps) },
                                )
                            }
                        }
                    }

                    ReaderTypographySubPanel.PAGE_TURN_OR_FLOW -> {
                        Spacer(modifier = Modifier.height(OmniSpacingTokens.STACK_CARD))
                        OmniMorphingPillTabs(
                            options = pageTurnOptions.map { SegmentedPillOption(it.wireValue, it.label) },
                            selectedKey = pageTurnOptions.firstOrNull { it.selected }?.wireValue.orEmpty(),
                            surfacePalette = surfacePalette,
                            onSelect = onSelectPageTurnOption,
                        )
                    }

                    ReaderTypographySubPanel.NONE -> Unit
                }
            }
        }
    }
}

@Composable
private fun TypographyMetricBadge(
    prefix: String,
    valueText: String,
    palette: WeReadPalette,
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(
            text = prefix,
            color = palette.secondaryText,
            fontSize = 10.sp,
        )
        OmniSlidingNumber(
            valueText = valueText,
            color = palette.accent,
            fontSize = 11.sp,
            fontWeight = FontWeight.SemiBold,
        )
    }
}

@Composable
internal fun HudCharsetPickerDialog(
    palette: WeReadPalette,
    currentCharsetName: String,
    onSelectCharset: (String?) -> Unit,
    onDismiss: () -> Unit,
) {
    val charsetOptions = listOf<Pair<String, String?>>(
        "自动检测" to null,
        "UTF-8" to "UTF-8",
        "GB18030" to "GB18030",
        "Big5" to "Big5",
        "UTF-16LE" to "UTF-16LE",
        "UTF-16BE" to "UTF-16BE",
    )
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("选择文件编码", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                charsetOptions.forEach { (label, wire) ->
                    val selected = (wire == null && currentCharsetName.isBlank()) ||
                        (wire != null && wire.equals(currentCharsetName, ignoreCase = true))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(if (selected) palette.accent.copy(alpha = 0.12f) else Color.Transparent)
                            .clickable {
                                onDismiss()
                                onSelectCharset(wire)
                            }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = label,
                            color = if (selected) palette.accent else palette.primaryText,
                            fontSize = 14.sp,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
                            modifier = Modifier.weight(1f),
                        )
                        if (selected) {
                            Text("当前", color = palette.accent, fontSize = 12.sp)
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭")
            }
        },
    )
}

@Composable
internal fun CapsuleTextButton(
    text: String,
    enabled: Boolean,
    palette: WeReadPalette,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .height(WeReadDesignTokens.PILL_TONAL_HEIGHT)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(palette.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = weReadSubtleBorder(palette),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = if (enabled) palette.primaryText else palette.secondaryText.copy(alpha = 0.5f),
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

@Composable
internal fun CapsuleSelectorPill(
    text: String,
    active: Boolean,
    enabled: Boolean,
    palette: WeReadPalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .height(36.dp)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(if (active) weReadAccentSoftBg(palette) else palette.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = if (active) palette.accent else weReadSubtleBorder(palette),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = when {
                !enabled -> palette.secondaryText.copy(alpha = 0.5f)
                active -> palette.accent
                else -> palette.primaryText
            },
            fontSize = 12.sp,
            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
internal fun CapsuleChoiceChip(
    label: String,
    selected: Boolean,
    enabled: Boolean,
    palette: WeReadPalette,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .height(WeReadDesignTokens.PILL_TONAL_HEIGHT)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(if (selected) weReadAccentSoftBg(palette) else palette.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = if (selected) palette.accent else weReadSubtleBorder(palette),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = when {
                !enabled -> palette.secondaryText.copy(alpha = 0.45f)
                selected -> palette.accent
                else -> palette.primaryText
            },
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
        )
    }
}
