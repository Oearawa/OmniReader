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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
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

private val AUTO_TURN_SPEED_STOPS = listOf(25, 15, 10, 5)

@OptIn(ExperimentalMaterial3Api::class)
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
    autoTurnIntervalSec: Int = 0,
    onAutoTurnIntervalChange: ((Int) -> Unit)? = null,
    isSidePane: Boolean = false,
    glassStyle: OmniGlassStyle? = null,
) {
    val sheetPalette = remember(palette, glassStyle) { glassInkPalette(palette, glassStyle) }
    val quietControlBg = if (sheetPalette.isDark) Color(0x1AFFFFFF) else Color(0x0A000000)
    val subtleDivider = if (sheetPalette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
    val activeTrack = sheetPalette.accent
    val inactiveTrack = if (sheetPalette.isDark) Color(0x2EFFFFFF) else Color(0x1F000000)
    val thumbColor = if (sheetPalette.isDark) Color(0xFFEAECEF) else Color.White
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
                    start = 18.dp,
                    end = 18.dp,
                    top = if (isSidePane) 14.dp else 6.dp,
                    bottom = 14.dp,
                ),
        ) {
            // Section 1: 章节进度
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 4.dp, bottom = if (onAutoTurnIntervalChange != null) 14.dp else 6.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (isScrubbing) {
                    Surface(
                        color = sheetPalette.accent,
                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL + 2.dp),
                        shadowElevation = 4.dp,
                        modifier = Modifier.align(Alignment.CenterHorizontally),
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 6.dp),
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
                        color = sheetPalette.primaryText,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .height(32.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(quietControlBg)
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = subtleDivider,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            )
                            .clickable(enabled = canPrevChapter, role = Role.Button, onClick = onPrevChapter)
                            .padding(horizontal = 12.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = "上一章",
                            color = if (canPrevChapter) sheetPalette.primaryText else sheetPalette.secondaryText.copy(alpha = 0.4f),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }

                    Slider(
                        value = draftFraction,
                        onValueChange = {
                            isScrubbing = true
                            draftFraction = it
                        },
                        onValueChangeFinished = {
                            isScrubbing = false
                            onScrubProgressFraction(draftFraction)
                        },
                        valueRange = 0f..1f,
                        colors = SliderDefaults.colors(
                            thumbColor = thumbColor,
                            activeTrackColor = activeTrack,
                            inactiveTrackColor = inactiveTrack,
                        ),
                        thumb = {
                            Box(
                                modifier = Modifier
                                    .size(16.dp)
                                    .clip(CircleShape)
                                    .background(thumbColor)
                                    .border(
                                        width = 0.75.dp,
                                        color = if (sheetPalette.isDark) Color(0x44FFFFFF) else Color(0x28000000),
                                        shape = CircleShape,
                                    ),
                            )
                        },
                        track = { sliderState ->
                            SliderDefaults.Track(
                                sliderState = sliderState,
                                modifier = Modifier.height(3.5.dp),
                                drawStopIndicator = null,
                                thumbTrackGapSize = 0.dp,
                                colors = SliderDefaults.colors(
                                    activeTrackColor = activeTrack,
                                    inactiveTrackColor = inactiveTrack,
                                ),
                            )
                        },
                        modifier = Modifier
                            .weight(1f)
                            .height(32.dp),
                    )

                    Box(
                        modifier = Modifier
                            .height(32.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(quietControlBg)
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = subtleDivider,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            )
                            .clickable(enabled = canNextChapter, role = Role.Button, onClick = onNextChapter)
                            .padding(horizontal = 12.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = "下一章",
                            color = if (canNextChapter) sheetPalette.primaryText else sheetPalette.secondaryText.copy(alpha = 0.4f),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
            }

            // Section 2: 自动翻页（微信读书式集成）
            if (onAutoTurnIntervalChange != null) {
                HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = subtleDivider)

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 12.dp, bottom = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = "自动翻页",
                            color = sheetPalette.secondaryText,
                            fontSize = 13.sp,
                        )
                        if (autoTurnIntervalSec > 0) {
                            Text(
                                text = "关闭自动翻页",
                                color = sheetPalette.accent,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .clickable(role = Role.Button) { onAutoTurnIntervalChange(0) }
                                    .padding(horizontal = 6.dp, vertical = 4.dp),
                            )
                        } else {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(quietControlBg)
                                    .border(
                                        width = OmniShapeTokens.HAIRLINE_WIDTH,
                                        color = subtleDivider,
                                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                    )
                                    .clickable(role = Role.Button) { onAutoTurnIntervalChange(10) }
                                    .padding(horizontal = 12.dp, vertical = 4.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = "开启",
                                    color = sheetPalette.primaryText,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }
                    }

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(36.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(quietControlBg)
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = subtleDivider,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            )
                            .padding(horizontal = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = "慢",
                            color = sheetPalette.secondaryText,
                            fontSize = 11.sp,
                            modifier = Modifier.width(28.dp),
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                        )
                        Row(
                            modifier = Modifier.weight(1f),
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            AUTO_TURN_SPEED_STOPS.forEach { sec ->
                                val selected = autoTurnIntervalSec == sec
                                Surface(
                                    color = if (selected) {
                                        if (sheetPalette.isDark) Color(0xFF3A3D43) else Color.White
                                    } else {
                                        Color.Transparent
                                    },
                                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                    shadowElevation = if (selected) 2.dp else 0.dp,
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(28.dp)
                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                        .clickable(role = Role.Button) { onAutoTurnIntervalChange(sec) },
                                ) {
                                    Box(contentAlignment = Alignment.Center) {
                                        Text(
                                            text = "${sec}s",
                                            color = if (selected) sheetPalette.accent else sheetPalette.primaryText,
                                            fontSize = 12.sp,
                                            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                                        )
                                    }
                                }
                            }
                        }
                        Text(
                            text = "快",
                            color = sheetPalette.secondaryText,
                            fontSize = 11.sp,
                            modifier = Modifier.width(28.dp),
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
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
    val quietControlBg = if (sheetPalette.isDark) Color(0x1AFFFFFF) else Color(0x0A000000)
    val subtleDivider = if (sheetPalette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
    val activeTrack = sheetPalette.accent
    val inactiveTrack = if (sheetPalette.isDark) Color(0x2EFFFFFF) else Color(0x1F000000)
    val thumbColor = if (sheetPalette.isDark) Color(0xFFEAECEF) else Color.White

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
                    start = 18.dp,
                    end = 18.dp,
                    top = if (isSidePane) 14.dp else 6.dp,
                    bottom = 14.dp,
                ),
        ) {
            // Section 1: 亮度
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 4.dp, bottom = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(32.dp)
                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                        .background(quietControlBg)
                        .clickable(role = Role.Button) {
                            onBrightnessChange((windowBrightness - 0.12f).coerceAtLeast(0.1f))
                        }
                        .semantics { contentDescription = "降低亮度" },
                    contentAlignment = Alignment.Center,
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.SUN_DIM,
                        tint = sheetPalette.secondaryText,
                        size = 16.dp,
                        strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                    )
                }

                Slider(
                    value = windowBrightness.coerceIn(0.1f, 1.0f),
                    onValueChange = onBrightnessChange,
                    valueRange = 0.1f..1.0f,
                    colors = SliderDefaults.colors(
                        thumbColor = thumbColor,
                        activeTrackColor = activeTrack,
                        inactiveTrackColor = inactiveTrack,
                    ),
                    thumb = {
                        Box(
                            modifier = Modifier
                                .size(16.dp)
                                .clip(CircleShape)
                                .background(thumbColor)
                                .border(
                                    width = 0.75.dp,
                                    color = if (sheetPalette.isDark) Color(0x44FFFFFF) else Color(0x28000000),
                                    shape = CircleShape,
                                ),
                        )
                    },
                    track = { sliderState ->
                        SliderDefaults.Track(
                            sliderState = sliderState,
                            modifier = Modifier.height(3.5.dp),
                            drawStopIndicator = null,
                            thumbTrackGapSize = 0.dp,
                            colors = SliderDefaults.colors(
                                activeTrackColor = activeTrack,
                                inactiveTrackColor = inactiveTrack,
                            ),
                        )
                    },
                    modifier = Modifier
                        .weight(1f)
                        .height(32.dp),
                )

                Box(
                    modifier = Modifier
                        .size(32.dp)
                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                        .background(quietControlBg)
                        .clickable(role = Role.Button) {
                            onBrightnessChange((windowBrightness + 0.12f).coerceAtMost(1.0f))
                        }
                        .semantics { contentDescription = "提高亮度" },
                    contentAlignment = Alignment.Center,
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.SUN,
                        tint = sheetPalette.secondaryText,
                        size = 16.dp,
                        strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                    )
                }
            }

            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = subtleDivider)

            // Section 2: 阅读主题
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp, bottom = 14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(
                    text = "阅读主题",
                    color = sheetPalette.secondaryText,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )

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
                                            color = if (selected) sheetPalette.accent else subtleDivider,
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
                                    .height(34.dp)
                                    .omniPressable { onSelectThemeWire(wire) }
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                    .background(bgCol)
                                    .border(
                                        width = if (selected) 2.dp else OmniShapeTokens.BORDER_WIDTH,
                                        color = if (selected) sheetPalette.accent else subtleDivider,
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
                            Row(
                                modifier = Modifier
                                    .height(34.dp)
                                    .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                    .background(quietControlBg)
                                    .border(
                                        width = OmniShapeTokens.HAIRLINE_WIDTH,
                                        color = subtleDivider,
                                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                    )
                                    .clickable(role = Role.Button, onClick = onOpenCreateCustomTheme)
                                    .padding(start = 11.dp, end = 13.dp),
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                WeReadLineIcon(
                                    name = WeReadIconName.PLUS,
                                    tint = sheetPalette.primaryText,
                                    size = 13.dp,
                                    strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                                )
                                Text(
                                    text = "自定义",
                                    color = sheetPalette.primaryText,
                                    fontSize = 12.sp,
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                }
            }

            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = subtleDivider)

            // Section 3: 分栏
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp, bottom = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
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
                        glassMode = true,
                        modifier = Modifier.weight(1f),
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .height(32.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(if (columnCount == 1) weReadAccentSoftBg(sheetPalette) else quietControlBg)
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = if (columnCount == 1) sheetPalette.accent else subtleDivider,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            )
                            .clickable(role = Role.Button) { onSelectColumnCount(1) }
                            .padding(horizontal = 14.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = "单栏",
                            color = if (columnCount == 1) sheetPalette.accent else sheetPalette.primaryText,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                    Box(
                        modifier = Modifier
                            .height(32.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(quietControlBg)
                            .border(
                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = subtleDivider,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                            )
                            .padding(horizontal = 14.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = "双栏（横屏可用）",
                            color = sheetPalette.secondaryText.copy(alpha = 0.45f),
                            fontSize = 12.sp,
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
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
    val quietControlBg = if (sheetPalette.isDark) Color(0x1AFFFFFF) else Color(0x0A000000)
    val subtleDivider = if (sheetPalette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
    val lhFormatted = String.format(java.util.Locale.US, "%.1f", (lineHeightMultiplier * 10.0).roundToInt() / 10.0)
    val activeCustom = customFonts.firstOrNull { "custom:${it.fontId}" == fontFamilyWire }
    val fontLabel = when {
        activeCustom != null -> activeCustom.displayName
        fontFamilyWire == "serif" -> "宋体"
        fontFamilyWire == "kai" -> "楷体"
        fontFamilyWire == "book" -> "原书"
        fontFamilyWire.startsWith("custom:") -> "默认"
        else -> "默认"
    }
    val paragraphSummary = if (!supportsEditorialTypography) {
        "默认"
    } else {
        val indentText = if (firstLineIndent) "缩进" else "无缩进"
        val spacingText = when {
            paragraphSpacingEm < 0.4 -> "紧凑"
            paragraphSpacingEm > 0.65 -> "宽松"
            else -> "适中"
        }
        "$indentText · $spacingText"
    }
    val effectiveSubPanel = if (subPanel == ReaderTypographySubPanel.PAGE_TURN_OR_FLOW) {
        ReaderTypographySubPanel.NONE
    } else {
        subPanel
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
                    start = 18.dp,
                    end = 18.dp,
                    top = if (isSidePane) 14.dp else 6.dp,
                    bottom = 14.dp,
                ),
        ) {
            // Section 1: 字号 (primary row)
            TypographyFontSizeRow(
                fontSizePx = fontSizePx,
                palette = sheetPalette,
                quietControlBg = quietControlBg,
                subtleDivider = subtleDivider,
                onFontSizeChange = onFontSizeChange,
            )

            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = subtleDivider)

            // Section 2: 行距 & 边距 (compact 2-column stepper-scrubbers)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp, bottom = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                TypographyCompactStepper(
                    label = "行距",
                    valueText = lhFormatted,
                    value = lineHeightMultiplier.toFloat(),
                    valueRange = 1.3f..2.2f,
                    step = 0.1f,
                    leftLabel = "紧",
                    rightLabel = "松",
                    leftContentDescription = "收紧行距",
                    rightContentDescription = "加宽行距",
                    palette = sheetPalette,
                    quietControlBg = quietControlBg,
                    subtleDivider = subtleDivider,
                    onValueChange = { raw ->
                        val snapped = ((raw * 10f).roundToInt() / 10.0).coerceIn(1.3, 2.2)
                        if (abs(snapped - lineHeightMultiplier) >= 0.05) {
                            onLineHeightChange(snapped)
                        }
                    },
                    modifier = Modifier.weight(1f),
                )

                TypographyCompactStepper(
                    label = "边距",
                    valueText = "$horizontalMarginDp",
                    value = horizontalMarginDp.toFloat(),
                    valueRange = 12f..40f,
                    step = 4f,
                    leftLabel = "小",
                    rightLabel = "大",
                    leftContentDescription = "减小边距",
                    rightContentDescription = "增大边距",
                    palette = sheetPalette,
                    quietControlBg = quietControlBg,
                    subtleDivider = subtleDivider,
                    onValueChange = { raw ->
                        val snapped = raw.roundToInt().coerceIn(12, 40)
                        if (snapped != horizontalMarginDp) {
                            onHorizontalMarginChange(snapped)
                        }
                    },
                    modifier = Modifier.weight(1f),
                )
            }

            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = subtleDivider)

            // Section 3: 字体 & 段落 (restrained 2-column triggers + compact inline drawer)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    TypographySectionTrigger(
                        title = "字体",
                        summary = fontLabel,
                        active = effectiveSubPanel == ReaderTypographySubPanel.FONT_FAMILY,
                        enabled = true,
                        palette = sheetPalette,
                        quietControlBg = quietControlBg,
                        subtleDivider = subtleDivider,
                        onClick = { onToggleSubPanel(ReaderTypographySubPanel.FONT_FAMILY) },
                        modifier = Modifier.weight(1f),
                    )
                    TypographySectionTrigger(
                        title = "段落",
                        summary = paragraphSummary,
                        active = effectiveSubPanel == ReaderTypographySubPanel.INDENT_AND_SPACING,
                        enabled = supportsEditorialTypography,
                        palette = sheetPalette,
                        quietControlBg = quietControlBg,
                        subtleDivider = subtleDivider,
                        onClick = { onToggleSubPanel(ReaderTypographySubPanel.INDENT_AND_SPACING) },
                        modifier = Modifier.weight(1f),
                    )
                }

                when (effectiveSubPanel) {
                    ReaderTypographySubPanel.FONT_FAMILY -> {
                        Column(
                            modifier = Modifier.fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                listOf("system" to "系统", "serif" to "宋体", "kai" to "楷体", "book" to "原书").forEach { (wire, label) ->
                                    val selected = fontFamilyWire == wire
                                    Box(
                                        modifier = Modifier
                                            .height(32.dp)
                                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                            .background(if (selected) weReadAccentSoftBg(sheetPalette) else quietControlBg)
                                            .border(
                                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                                color = if (selected) sheetPalette.accent else subtleDivider,
                                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                            )
                                            .clickable(role = Role.Button) { onFontFamilyChange(wire) }
                                            .padding(horizontal = 14.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            text = label,
                                            color = if (selected) sheetPalette.accent else sheetPalette.primaryText,
                                            fontSize = 12.sp,
                                            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                                            maxLines = 1,
                                        )
                                    }
                                }
                                if (onImportCustomFontClick != null) {
                                    Row(
                                        modifier = Modifier
                                            .height(32.dp)
                                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                            .background(quietControlBg)
                                            .border(
                                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                                color = subtleDivider,
                                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                            )
                                            .clickable(role = Role.Button, onClick = onImportCustomFontClick)
                                            .padding(start = 11.dp, end = 13.dp),
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        WeReadLineIcon(
                                            name = WeReadIconName.PLUS,
                                            tint = sheetPalette.primaryText,
                                            size = 13.dp,
                                            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                                        )
                                        Text(
                                            text = "导入",
                                            color = sheetPalette.primaryText,
                                            fontSize = 12.sp,
                                            maxLines = 1,
                                        )
                                    }
                                }
                            }

                            if (customFonts.isNotEmpty()) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                        .background(quietControlBg)
                                        .border(
                                            width = OmniShapeTokens.HAIRLINE_WIDTH,
                                            color = subtleDivider,
                                            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                        ),
                                ) {
                                    customFonts.forEachIndexed { idx, cf ->
                                        if (idx > 0) {
                                            HorizontalDivider(
                                                thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                                color = subtleDivider,
                                                modifier = Modifier.padding(horizontal = 12.dp),
                                            )
                                        }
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
                                                .heightIn(min = 42.dp)
                                                .clickable(role = Role.Button) { onFontFamilyChange(wire) }
                                                .padding(horizontal = 12.dp, vertical = 7.dp),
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
                                                    fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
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
                                                        .padding(horizontal = 8.dp, vertical = 5.dp),
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    ReaderTypographySubPanel.INDENT_AND_SPACING -> {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                                .background(quietControlBg)
                                .border(
                                    width = OmniShapeTokens.HAIRLINE_WIDTH,
                                    color = subtleDivider,
                                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                                )
                                .padding(horizontal = 12.dp),
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(42.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Text(
                                    text = "首行缩进",
                                    color = sheetPalette.primaryText,
                                    fontSize = 13.sp,
                                )
                                Switch(
                                    checked = firstLineIndent,
                                    onCheckedChange = onFirstLineIndentChange,
                                    colors = SwitchDefaults.colors(
                                        checkedThumbColor = Color.White,
                                        checkedTrackColor = sheetPalette.accent,
                                    ),
                                )
                            }
                            HorizontalDivider(
                                thickness = OmniShapeTokens.HAIRLINE_WIDTH,
                                color = subtleDivider,
                            )
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(46.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Text(
                                    text = "段距",
                                    color = sheetPalette.primaryText,
                                    fontSize = 13.sp,
                                    modifier = Modifier.weight(1f),
                                )
                                listOf(0.3 to "紧凑", 0.5 to "适中", 0.8 to "宽松").forEach { (ps, label) ->
                                    val selected = abs(paragraphSpacingEm - ps) < 0.08
                                    Box(
                                        modifier = Modifier
                                            .height(30.dp)
                                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                                            .background(
                                                if (selected) weReadAccentSoftBg(sheetPalette)
                                                else if (sheetPalette.isDark) Color(0x14FFFFFF)
                                                else Color.White,
                                            )
                                            .border(
                                                width = OmniShapeTokens.HAIRLINE_WIDTH,
                                                color = if (selected) sheetPalette.accent else subtleDivider,
                                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                                            )
                                            .clickable(role = Role.Button) { onParagraphSpacingChange(ps) }
                                            .padding(horizontal = 13.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            text = label,
                                            color = if (selected) sheetPalette.accent else sheetPalette.primaryText,
                                            fontSize = 12.sp,
                                            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                                        )
                                    }
                                }
                            }
                        }
                    }

                    ReaderTypographySubPanel.PAGE_TURN_OR_FLOW,
                    ReaderTypographySubPanel.NONE,
                    -> Unit
                }
            }

            if (pageTurnOptions.isNotEmpty()) {
                HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = subtleDivider)

                // Section 4: 翻页 (clean inline segmented row)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 12.dp, bottom = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "翻页",
                        color = sheetPalette.secondaryText,
                        fontSize = 13.sp,
                        modifier = Modifier.semantics { contentDescription = "翻页方式" },
                    )
                    OmniMorphingPillTabs(
                        options = pageTurnOptions.map { SegmentedPillOption(it.wireValue, it.label) },
                        selectedKey = pageTurnOptions.firstOrNull { it.selected }?.wireValue.orEmpty(),
                        surfacePalette = surfacePalette,
                        onSelect = onSelectPageTurnOption,
                        glassMode = true,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TypographyFontSizeRow(
    fontSizePx: Int,
    palette: WeReadPalette,
    quietControlBg: Color,
    subtleDivider: Color,
    onFontSizeChange: (Int) -> Unit,
) {
    val activeTrack = palette.accent
    val inactiveTrack = if (palette.isDark) Color(0x2EFFFFFF) else Color(0x1F000000)
    val thumbColor = if (palette.isDark) Color(0xFFEAECEF) else Color.White

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(44.dp)
            .padding(top = 4.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier.width(56.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "字号",
                color = palette.secondaryText,
                fontSize = 13.sp,
            )
            OmniSlidingNumber(
                valueText = "$fontSizePx",
                color = palette.primaryText,
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
            )
        }

        Box(
            modifier = Modifier
                .width(34.dp)
                .height(32.dp)
                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                .background(quietControlBg)
                .border(
                    width = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = subtleDivider,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                )
                .clickable(enabled = fontSizePx > 12, role = Role.Button) {
                    onFontSizeChange((fontSizePx - 1).coerceAtLeast(12))
                }
                .semantics { contentDescription = "A-" },
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = "A−",
                color = if (fontSizePx <= 12) palette.secondaryText.copy(alpha = 0.4f) else palette.primaryText,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
            )
        }

        Slider(
            value = fontSizePx.toFloat().coerceIn(12f, 36f),
            onValueChange = { raw ->
                val snapped = raw.roundToInt().coerceIn(12, 36)
                if (snapped != fontSizePx) onFontSizeChange(snapped)
            },
            valueRange = 12f..36f,
            steps = 23,
            colors = SliderDefaults.colors(
                thumbColor = thumbColor,
                activeTrackColor = activeTrack,
                inactiveTrackColor = inactiveTrack,
                activeTickColor = Color.Transparent,
                inactiveTickColor = Color.Transparent,
            ),
            thumb = {
                Box(
                    modifier = Modifier
                        .size(16.dp)
                        .clip(CircleShape)
                        .background(thumbColor)
                        .border(
                            width = 0.75.dp,
                            color = if (palette.isDark) Color(0x44FFFFFF) else Color(0x28000000),
                            shape = CircleShape,
                        ),
                )
            },
            track = { sliderState ->
                SliderDefaults.Track(
                    sliderState = sliderState,
                    modifier = Modifier.height(3.5.dp),
                    drawStopIndicator = null,
                    thumbTrackGapSize = 0.dp,
                    colors = SliderDefaults.colors(
                        activeTrackColor = activeTrack,
                        inactiveTrackColor = inactiveTrack,
                        activeTickColor = Color.Transparent,
                        inactiveTickColor = Color.Transparent,
                    ),
                )
            },
            modifier = Modifier
                .weight(1f)
                .height(32.dp),
        )

        Box(
            modifier = Modifier
                .width(34.dp)
                .height(32.dp)
                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                .background(quietControlBg)
                .border(
                    width = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = subtleDivider,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                )
                .clickable(enabled = fontSizePx < 36, role = Role.Button) {
                    onFontSizeChange((fontSizePx + 1).coerceAtMost(36))
                }
                .semantics { contentDescription = "A+" },
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = "A+",
                color = if (fontSizePx >= 36) palette.secondaryText.copy(alpha = 0.4f) else palette.primaryText,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TypographyCompactStepper(
    label: String,
    valueText: String,
    value: Float,
    valueRange: ClosedFloatingPointRange<Float>,
    step: Float,
    leftLabel: String,
    rightLabel: String,
    leftContentDescription: String,
    rightContentDescription: String,
    palette: WeReadPalette,
    quietControlBg: Color,
    subtleDivider: Color,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
) {
    val atMin = value <= valueRange.start + 0.001f
    val atMax = value >= valueRange.endInclusive - 0.001f
    val activeTrack = palette.accent
    val inactiveTrack = if (palette.isDark) Color(0x2EFFFFFF) else Color(0x1F000000)
    val thumbColor = if (palette.isDark) Color(0xFFEAECEF) else Color.White

    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 2.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = label,
                color = palette.secondaryText,
                fontSize = 12.sp,
            )
            OmniSlidingNumber(
                valueText = valueText,
                color = palette.primaryText,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(34.dp)
                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                .background(quietControlBg)
                .border(
                    width = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = subtleDivider,
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                ),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .width(34.dp)
                    .height(34.dp)
                    .clickable(enabled = !atMin, role = Role.Button) {
                        onValueChange((value - step).coerceAtLeast(valueRange.start))
                    }
                    .semantics { contentDescription = leftContentDescription },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = leftLabel,
                    color = if (atMin) palette.secondaryText.copy(alpha = 0.4f) else palette.primaryText,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
            }

            Slider(
                value = value.coerceIn(valueRange.start, valueRange.endInclusive),
                onValueChange = onValueChange,
                valueRange = valueRange,
                colors = SliderDefaults.colors(
                    thumbColor = thumbColor,
                    activeTrackColor = activeTrack,
                    inactiveTrackColor = inactiveTrack,
                    activeTickColor = Color.Transparent,
                    inactiveTickColor = Color.Transparent,
                ),
                thumb = {
                    Box(
                        modifier = Modifier
                            .size(14.dp)
                            .clip(CircleShape)
                            .background(thumbColor)
                            .border(
                                width = 0.75.dp,
                                color = if (palette.isDark) Color(0x44FFFFFF) else Color(0x28000000),
                                shape = CircleShape,
                            ),
                    )
                },
                track = { sliderState ->
                    SliderDefaults.Track(
                        sliderState = sliderState,
                        modifier = Modifier.height(3.dp),
                        drawStopIndicator = null,
                        thumbTrackGapSize = 0.dp,
                        colors = SliderDefaults.colors(
                            activeTrackColor = activeTrack,
                            inactiveTrackColor = inactiveTrack,
                            activeTickColor = Color.Transparent,
                            inactiveTickColor = Color.Transparent,
                        ),
                    )
                },
                modifier = Modifier
                    .weight(1f)
                    .height(30.dp),
            )

            Box(
                modifier = Modifier
                    .width(34.dp)
                    .height(34.dp)
                    .clickable(enabled = !atMax, role = Role.Button) {
                        onValueChange((value + step).coerceAtMost(valueRange.endInclusive))
                    }
                    .semantics { contentDescription = rightContentDescription },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = rightLabel,
                    color = if (atMax) palette.secondaryText.copy(alpha = 0.4f) else palette.primaryText,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
        }
    }
}

@Composable
private fun TypographySectionTrigger(
    title: String,
    summary: String,
    active: Boolean,
    enabled: Boolean,
    palette: WeReadPalette,
    quietControlBg: Color,
    subtleDivider: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .height(38.dp)
            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
            .background(if (active) weReadAccentSoftBg(palette) else quietControlBg)
            .border(
                width = if (active) 1.dp else OmniShapeTokens.HAIRLINE_WIDTH,
                color = if (active) palette.accent else subtleDivider,
                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
            )
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(start = 12.dp, end = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            color = when {
                !enabled -> palette.secondaryText.copy(alpha = 0.45f)
                active -> palette.accent
                else -> palette.secondaryText
            },
            fontSize = 12.sp,
        )
        Text(
            text = summary,
            color = when {
                !enabled -> palette.secondaryText.copy(alpha = 0.45f)
                active -> palette.accent
                else -> palette.primaryText
            },
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        WeReadLineIcon(
            name = WeReadIconName.CHEVRON_RIGHT,
            tint = when {
                !enabled -> palette.secondaryText.copy(alpha = 0.45f)
                active -> palette.accent
                else -> palette.secondaryText
            },
            size = 13.dp,
            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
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
