package com.omnireader.feature.ui.theme

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.abs
import kotlin.math.roundToInt

object WeReadDesignTokens {
    const val RADIUS_COVER_DP: Int = OmniShapeTokens.RADIUS_COVER_DP
    const val RADIUS_CONTROL_DP: Int = OmniShapeTokens.RADIUS_CONTROL_DP
    const val RADIUS_CARD_DP: Int = OmniShapeTokens.RADIUS_CARD_DP
    const val RADIUS_SHEET_DP: Int = OmniShapeTokens.RADIUS_SHEET_DP
    const val RADIUS_PILL_DP: Int = OmniShapeTokens.RADIUS_PILL_DP
    const val HAIRLINE_BORDER_WIDTH_DP: Float = OmniShapeTokens.BORDER_WIDTH_DP
    const val ICON_STROKE_WIDTH_DP: Float = 1.8f
    const val SHEET_HANDLE_WIDTH_DP: Int = 36
    const val SHEET_HANDLE_HEIGHT_DP: Int = 4
    const val PILL_PRIMARY_HEIGHT_DP: Int = 42
    const val PILL_TONAL_HEIGHT_DP: Int = 34
    const val SEGMENTED_TRACK_PADDING_DP: Int = 3

    val RADIUS_COVER: Dp = RADIUS_COVER_DP.dp
    val RADIUS_CONTROL: Dp = RADIUS_CONTROL_DP.dp
    val RADIUS_CARD: Dp = RADIUS_CARD_DP.dp
    val RADIUS_SHEET: Dp = RADIUS_SHEET_DP.dp
    val RADIUS_PILL: Dp = RADIUS_PILL_DP.dp
    val HAIRLINE_BORDER_WIDTH: Dp = HAIRLINE_BORDER_WIDTH_DP.dp
    val ICON_STROKE_WIDTH: Dp = ICON_STROKE_WIDTH_DP.dp
    val SHEET_HANDLE_WIDTH: Dp = SHEET_HANDLE_WIDTH_DP.dp
    val SHEET_HANDLE_HEIGHT: Dp = SHEET_HANDLE_HEIGHT_DP.dp
    val PILL_PRIMARY_HEIGHT: Dp = PILL_PRIMARY_HEIGHT_DP.dp
    val PILL_TONAL_HEIGHT: Dp = PILL_TONAL_HEIGHT_DP.dp
    val SEGMENTED_TRACK_PADDING: Dp = SEGMENTED_TRACK_PADDING_DP.dp
}

@Immutable
data class SegmentedPillOption(
    val key: String,
    val label: String,
)

fun weReadSubtleBorder(palette: WeReadPalette): Color =
    if (palette.isDark) Color(0x1FFFFFFF) else Color(0x1418191C)

fun weReadAccentSoftBg(palette: WeReadPalette): Color =
    palette.accent.copy(alpha = if (palette.isDark) 0.16f else 0.10f)

fun weReadHandleColor(palette: WeReadPalette): Color =
    if (palette.isDark) Color(0x2EFFFFFF) else Color(0x2418191C)

@Immutable
data class WeReadPalette(
    val isDark: Boolean,
    val canvas: Color,
    val surface: Color,
    val primaryText: Color,
    val secondaryText: Color,
    val hairline: Color,
    val accent: Color,
    val controlBg: Color,
    val thumbBg: Color,
    val danger: Color,
)

val WeReadLightPalette = WeReadPalette(
    isDark = false,
    canvas = Color(0xFFF5F6F8),
    surface = Color(0xFFFFFFFF),
    primaryText = Color(0xFF18191C),
    secondaryText = Color(0xFF666B75),
    hairline = Color(0xFFEBECEF),
    accent = Color(0xFF2F80ED),
    controlBg = Color(0xFFF2F3F5),
    thumbBg = Color(0xFFFFFFFF),
    danger = Color(0xFFDC2626),
)

val WeReadDarkPalette = WeReadPalette(
    isDark = true,
    canvas = Color(0xFF0E0F12),
    surface = Color(0xFF1C1D21),
    primaryText = Color(0xFFECEEF2),
    secondaryText = Color(0xFF8E95A2),
    hairline = Color(0xFF2A2C32),
    accent = Color(0xFF2F80ED),
    controlBg = Color(0xFF26282E),
    thumbBg = Color(0xFF3A3D43),
    danger = Color(0xFFF87171),
)

val LocalWeReadPalette = staticCompositionLocalOf { WeReadLightPalette }

fun weReadPalette(isDark: Boolean): WeReadPalette =
    if (isDark) WeReadDarkPalette else WeReadLightPalette

data class EditorialPaperSwatch(
    val bgTop: Color,
    val bgBottom: Color,
    val spineShadow: Color,
    val border: Color,
    val titleColor: Color,
    val metaColor: Color,
)

private val EDITORIAL_SWATCHES = listOf(
    EditorialPaperSwatch(
        bgTop = Color(0xFFF7F4EC),
        bgBottom = Color(0xFFECE6D8),
        spineShadow = Color(0x1F3E372B),
        border = Color(0xFFDCD4C2),
        titleColor = Color(0xFF2A2620),
        metaColor = Color(0xFF7B7366),
    ),
    EditorialPaperSwatch(
        bgTop = Color(0xFFEEF3EE),
        bgBottom = Color(0xFFE0EAE0),
        spineShadow = Color(0x1F273B2B),
        border = Color(0xFFCBD9CC),
        titleColor = Color(0xFF1E2D22),
        metaColor = Color(0xFF5F7263),
    ),
    EditorialPaperSwatch(
        bgTop = Color(0xFFEFF3F8),
        bgBottom = Color(0xFFE1E8F2),
        spineShadow = Color(0x1F263447),
        border = Color(0xFFCAD5E4),
        titleColor = Color(0xFF1E293B),
        metaColor = Color(0xFF607087),
    ),
    EditorialPaperSwatch(
        bgTop = Color(0xFFF5EFEF),
        bgBottom = Color(0xFFEBE0DF),
        spineShadow = Color(0x1F452D2C),
        border = Color(0xFFDDCBCA),
        titleColor = Color(0xFF312222),
        metaColor = Color(0xFF7B6565),
    ),
)

/**
 * Editorial paper cover rendered for TXT / PDF / coverless EPUB books on the WeRead-style shelf.
 */
@Composable
fun EditorialPaperCover(
    bookId: String,
    title: String,
    author: String,
    formatBadge: String,
    modifier: Modifier = Modifier,
) {
    val swatch = remember(bookId) {
        val idx = abs(bookId.hashCode()) % EDITORIAL_SWATCHES.size
        EDITORIAL_SWATCHES[idx]
    }
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_COVER))
            .background(Brush.verticalGradient(listOf(swatch.bgTop, swatch.bgBottom)))
            .border(WeReadDesignTokens.HAIRLINE_BORDER_WIDTH, swatch.border, RoundedCornerShape(WeReadDesignTokens.RADIUS_COVER)),
    ) {
        // Left spine shadow band
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .fillMaxHeight()
                .width(6.dp)
                .background(
                    Brush.horizontalGradient(listOf(swatch.spineShadow, Color.Transparent)),
                ),
        )
        // Subtle editorial hairline accent
        Canvas(modifier = Modifier.fillMaxSize()) {
            drawLine(
                color = swatch.border.copy(alpha = 0.7f),
                start = Offset(14.dp.toPx(), 34.dp.toPx()),
                end = Offset(size.width - 12.dp.toPx(), 34.dp.toPx()),
                strokeWidth = 0.75.dp.toPx(),
            )
        }
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(start = 13.dp, end = 12.dp, top = 40.dp, bottom = 10.dp),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                val displayTitle = remember(title) {
                    if (title.contains('_')) title.replace("_", "_\u200B") else title
                }
                val hasLongAsciiToken = remember(title) {
                    title.split(' ', '_', '-', '/').any { token ->
                        token.length >= 10 && token.all { it.code < 128 }
                    }
                }
                Text(
                    text = displayTitle,
                    color = swatch.titleColor,
                    fontSize = if (hasLongAsciiToken) 11.sp else 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Serif,
                    lineHeight = if (hasLongAsciiToken) 15.sp else 18.sp,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
                if (author.isNotBlank()) {
                    Text(
                        text = author,
                        color = swatch.metaColor,
                        fontSize = 10.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Text(
                text = formatBadge,
                color = swatch.metaColor.copy(alpha = 0.85f),
                fontSize = 9.sp,
                fontWeight = FontWeight.Medium,
                letterSpacing = 0.8.sp,
                maxLines = 1,
            )
        }
    }
}

@Composable
fun WeReadSheetDragHandle(
    palette: WeReadPalette,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = 10.dp, bottom = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .width(WeReadDesignTokens.SHEET_HANDLE_WIDTH)
                .height(WeReadDesignTokens.SHEET_HANDLE_HEIGHT)
                .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                .background(weReadHandleColor(palette)),
        )
    }
}

/**
 * WeRead-style rounded bottom drawer surface (`24.dp` top corners, `0.75.dp` top hairline, centered drag handle).
 * Consumes pointer events so clicks inside the sheet never fall through to the reader canvas.
 */
@Composable
fun WeReadBottomSheetContainer(
    palette: WeReadPalette,
    modifier: Modifier = Modifier,
    showDragHandle: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    val surfacePalette = remember(palette.isDark) { omniSurfacePalette(palette.isDark) }
    val sheetShape = RoundedCornerShape(
        topStart = WeReadDesignTokens.RADIUS_SHEET,
        topEnd = WeReadDesignTokens.RADIUS_SHEET,
    )
    val fillBrush = remember(surfacePalette) {
        omniGlassSheetFillBrush(surfacePalette, hardwareBlurActive = false)
    }
    val rimBrush = remember(surfacePalette) {
        omniGlassSheetRimBrush(surfacePalette)
    }
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(sheetShape)
            .background(fillBrush)
            .border(
                width = OmniShapeTokens.BORDER_WIDTH,
                brush = rimBrush,
                shape = sheetShape,
            )
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = {},
            ),
    ) {
        if (showDragHandle) {
            WeReadSheetDragHandle(palette = palette)
        }
        content()
    }
}

@Composable
fun WeReadPrimaryPillButton(
    text: String,
    palette: WeReadPalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingIcon: WeReadIconName? = null,
    enabled: Boolean = true,
    fillColor: Color = palette.accent,
) {
    Row(
        modifier = modifier
            .defaultMinSize(minWidth = 40.dp, minHeight = WeReadDesignTokens.PILL_PRIMARY_HEIGHT)
            .height(WeReadDesignTokens.PILL_PRIMARY_HEIGHT)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(if (enabled) fillColor else palette.controlBg)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leadingIcon != null) {
            WeReadLineIcon(
                name = leadingIcon,
                tint = if (enabled) Color.White else palette.secondaryText,
                size = 16.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
        Text(
            text = text,
            color = if (enabled) Color.White else palette.secondaryText,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
fun WeReadTonalPillButton(
    text: String,
    palette: WeReadPalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingIcon: WeReadIconName? = null,
    trailingIcon: WeReadIconName? = null,
    active: Boolean = false,
    enabled: Boolean = true,
    glassMode: Boolean = false,
) {
    val quietBg = if (palette.isDark) Color(0x1AFFFFFF) else Color(0x0A000000)
    val quietBorder = if (palette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
    val bgColor = when {
        !enabled -> (if (glassMode) quietBg else palette.controlBg).copy(alpha = 0.6f)
        active -> weReadAccentSoftBg(palette)
        glassMode -> quietBg
        else -> palette.controlBg
    }
    val borderColor = when {
        active && enabled -> palette.accent
        glassMode -> quietBorder
        else -> weReadSubtleBorder(palette)
    }
    val contentColor = when {
        !enabled -> palette.secondaryText.copy(alpha = 0.5f)
        active -> palette.accent
        else -> palette.primaryText
    }
    Row(
        modifier = modifier
            .defaultMinSize(minWidth = 40.dp, minHeight = WeReadDesignTokens.PILL_TONAL_HEIGHT)
            .height(WeReadDesignTokens.PILL_TONAL_HEIGHT)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(bgColor)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = borderColor,
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leadingIcon != null) {
            WeReadLineIcon(
                name = leadingIcon,
                tint = contentColor,
                size = 14.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
        Text(
            text = text,
            color = contentColor,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (trailingIcon != null) {
            WeReadLineIcon(
                name = trailingIcon,
                tint = if (active) palette.accent else palette.secondaryText,
                size = 13.dp,
                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
            )
        }
    }
}

@Composable
fun WeReadSegmentedPillControl(
    options: List<SegmentedPillOption>,
    selectedKey: String,
    palette: WeReadPalette,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(palette.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = weReadSubtleBorder(palette),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            )
            .padding(WeReadDesignTokens.SEGMENTED_TRACK_PADDING),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        options.forEach { option ->
            val selected = option.key == selectedKey
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(WeReadDesignTokens.PILL_TONAL_HEIGHT)
                    .then(
                        if (selected) {
                            Modifier.shadow(2.dp, RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL), clip = false)
                        } else {
                            Modifier
                        },
                    )
                    .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
                    .background(if (selected) palette.thumbBg else Color.Transparent)
                    .clickable(role = Role.Button) { onSelect(option.key) }
                    .padding(horizontal = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = option.label,
                    color = if (selected) palette.accent else palette.secondaryText,
                    fontSize = 12.sp,
                    fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
fun WeReadPillSearchBar(
    query: String,
    onQueryChange: (String) -> Unit,
    placeholder: String,
    palette: WeReadPalette,
    modifier: Modifier = Modifier,
    clearContentDescription: String = "清空搜索",
    onSubmit: (() -> Unit)? = null,
    glassMode: Boolean = false,
) {
    var isFocused by remember { mutableStateOf(false) }
    val pillShape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL)
    val glassFill by animateColorAsState(
        targetValue = when {
            glassMode && palette.isDark && isFocused -> Color(0x26FFFFFF)
            glassMode && palette.isDark -> Color(0x1AFFFFFF)
            glassMode && isFocused -> Color(0x14000000)
            glassMode -> Color(0x0A000000)
            palette.isDark && isFocused -> Color(0xD62A2D36)
            palette.isDark -> Color(0xBD242730)
            isFocused -> Color(0xEEFFFFFF)
            else -> Color(0xD6FFFFFF)
        },
        animationSpec = tween(durationMillis = 150),
        label = "searchGlassFill",
    )
    val borderColor by animateColorAsState(
        targetValue = if (isFocused) {
            palette.accent.copy(alpha = if (palette.isDark) 0.70f else 0.55f)
        } else if (glassMode) {
            if (palette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
        } else {
            if (palette.isDark) Color(0x22FFFFFF) else Color(0x1C1A1918)
        },
        animationSpec = tween(durationMillis = 150),
        label = "searchGlassBorder",
    )
    val iconTint by animateColorAsState(
        targetValue = if (isFocused) palette.accent else palette.secondaryText,
        animationSpec = tween(durationMillis = 150),
        label = "searchIconTint",
    )
    val clearBadgeBg = if (palette.isDark) Color(0x28FFFFFF) else Color(0x141A1918)

    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(42.dp)
            .clip(pillShape)
            .background(glassFill)
            .border(
                width = 1.dp,
                color = borderColor,
                shape = pillShape,
            )
            .padding(start = 14.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        WeReadLineIcon(
            name = WeReadIconName.SEARCH,
            tint = iconTint,
            size = 16.dp,
            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
        )
        BasicTextField(
            value = query,
            onValueChange = onQueryChange,
            singleLine = true,
            textStyle = TextStyle(color = palette.primaryText, fontSize = 14.sp),
            cursorBrush = SolidColor(palette.accent),
            keyboardOptions = if (onSubmit != null) {
                KeyboardOptions(imeAction = ImeAction.Search)
            } else {
                KeyboardOptions.Default
            },
            keyboardActions = if (onSubmit != null) {
                KeyboardActions(onSearch = { onSubmit() })
            } else {
                KeyboardActions.Default
            },
            decorationBox = { inner ->
                Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterStart) {
                    if (query.isEmpty()) {
                        Text(
                            text = placeholder,
                            color = palette.secondaryText,
                            fontSize = 14.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    inner()
                }
            },
            modifier = Modifier
                .weight(1f)
                .onFocusChanged { isFocused = it.isFocused },
        )
        if (query.isNotEmpty()) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(CircleShape)
                    .clickable(role = Role.Button) { onQueryChange("") }
                    .semantics { contentDescription = clearContentDescription },
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(20.dp)
                        .clip(CircleShape)
                        .background(clearBadgeBg),
                    contentAlignment = Alignment.Center,
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.CLOSE,
                        tint = palette.secondaryText,
                        size = 11.dp,
                        strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                    )
                }
            }
        }
    }
}

/**
 * WeRead-style pill capsule slider (`height = 40.dp`) with light/dark track,
 * floating white circular/pill thumb, drag + tap scrubbing, and clickable end actions.
 */
@Composable
fun WeReadCapsuleSlider(
    value: Float,
    onValueChange: (Float) -> Unit,
    palette: WeReadPalette,
    modifier: Modifier = Modifier,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f,
    trackHeight: Dp = 40.dp,
    leftLabel: String? = null,
    rightLabel: String? = null,
    leftIcon: WeReadIconName? = null,
    rightIcon: WeReadIconName? = null,
    centerPillText: String? = null,
    leftContentDescription: String? = null,
    rightContentDescription: String? = null,
    onLeftClick: (() -> Unit)? = null,
    onRightClick: (() -> Unit)? = null,
    onValueChangeFinished: (() -> Unit)? = null,
) {
    val span = (valueRange.endInclusive - valueRange.start).coerceAtLeast(0.0001f)
    val fraction = ((value - valueRange.start) / span).coerceIn(0f, 1f)
    val latestOnChange by rememberUpdatedState(onValueChange)
    val latestOnFinished by rememberUpdatedState(onValueChangeFinished)

    Box(
        modifier = modifier
            .height(trackHeight)
            .clip(RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL))
            .background(palette.controlBg)
            .border(
                width = WeReadDesignTokens.HAIRLINE_BORDER_WIDTH,
                color = weReadSubtleBorder(palette),
                shape = RoundedCornerShape(WeReadDesignTokens.RADIUS_PILL),
            ),
        contentAlignment = Alignment.Center,
    ) {
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 4.dp),
            contentAlignment = Alignment.CenterStart,
        ) {
            val density = LocalDensity.current
            val thumbWidth = if (centerPillText != null) 66.dp else (trackHeight - 8.dp)
            val thumbHeight = trackHeight - 8.dp
            val totalWidthPx = with(density) { maxWidth.toPx() }
            val thumbWidthPx = with(density) { thumbWidth.toPx() }
            val hasLeftEnd = leftLabel != null || leftIcon != null
            val hasRightEnd = rightLabel != null || rightIcon != null
            val desiredLeftInsetPx = if (hasLeftEnd) with(density) { 28.dp.toPx() } else 0f
            val desiredRightInsetPx = if (hasRightEnd) with(density) { 28.dp.toPx() } else 0f
            val canReserveEndInsets = totalWidthPx > thumbWidthPx + desiredLeftInsetPx + desiredRightInsetPx + 8f
            val leftInsetPx = if (canReserveEndInsets) desiredLeftInsetPx else 0f
            val rightInsetPx = if (canReserveEndInsets) desiredRightInsetPx else 0f
            val usablePx = (totalWidthPx - thumbWidthPx - leftInsetPx - rightInsetPx).coerceAtLeast(1f)
            val leftGuardPx = if (onLeftClick != null) {
                minOf(with(density) { 32.dp.toPx() }, totalWidthPx * 0.22f)
            } else {
                0f
            }
            val rightGuardPx = if (onRightClick != null) {
                minOf(with(density) { 32.dp.toPx() }, totalWidthPx * 0.22f)
            } else {
                0f
            }

            fun isInEndActionZone(xPx: Float): Boolean {
                return (leftGuardPx > 0f && xPx <= leftGuardPx) ||
                    (rightGuardPx > 0f && xPx >= totalWidthPx - rightGuardPx)
            }

            fun emitFromX(xPx: Float) {
                val f = ((xPx - leftInsetPx - thumbWidthPx / 2f) / usablePx).coerceIn(0f, 1f)
                latestOnChange(valueRange.start + f * span)
            }

            // Ancestor drag & tap scrubber container wrapping thumb and end action buttons
            val thumbOffsetPx = (leftInsetPx + fraction * usablePx).roundToInt()
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(valueRange, leftGuardPx, rightGuardPx, totalWidthPx) {
                        detectTapGestures { offset ->
                            if (!isInEndActionZone(offset.x)) {
                                emitFromX(offset.x)
                                latestOnFinished?.invoke()
                            }
                        }
                    }
                    .pointerInput(valueRange, totalWidthPx) {
                        detectHorizontalDragGestures(
                            onDragStart = { startOffset ->
                                emitFromX(startOffset.x)
                            },
                            onDragEnd = {
                                latestOnFinished?.invoke()
                            },
                            onDragCancel = {
                                latestOnFinished?.invoke()
                            },
                        ) { change, _ ->
                            change.consume()
                            emitFromX(change.position.x)
                        }
                    },
                contentAlignment = Alignment.CenterStart,
            ) {
                Box(
                    modifier = Modifier
                        .offset { IntOffset(thumbOffsetPx, 0) }
                        .width(thumbWidth)
                        .height(thumbHeight)
                        .shadow(3.dp, CircleShape, clip = false)
                        .clip(CircleShape)
                        .background(palette.thumbBg),
                    contentAlignment = Alignment.Center,
                ) {
                    if (centerPillText != null) {
                        Text(
                            text = centerPillText,
                            color = palette.primaryText,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            softWrap = false,
                        )
                    }
                }

                // End action labels / icons rendered above track ends inside drag ancestor
                if (leftLabel != null || leftIcon != null || rightLabel != null || rightIcon != null) {
                    Row(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(horizontal = 2.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                if (leftIcon != null || leftLabel != null) {
                    Box(
                        modifier = Modifier
                            .defaultMinSize(minWidth = 36.dp)
                            .height(trackHeight - 4.dp)
                            .clip(CircleShape)
                            .then(
                                if (onLeftClick != null) {
                                    Modifier.clickable(
                                        role = Role.Button,
                                        onClick = onLeftClick,
                                    )
                                } else {
                                    Modifier
                                },
                            )
                            .semantics {
                                if (leftContentDescription != null) {
                                    contentDescription = leftContentDescription
                                }
                            }
                            .padding(horizontal = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (leftIcon != null) {
                            WeReadLineIcon(
                                name = leftIcon,
                                tint = palette.secondaryText,
                                size = 16.dp,
                                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                            )
                        } else if (leftLabel != null) {
                            Text(
                                text = leftLabel,
                                color = palette.secondaryText,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                            )
                        }
                    }
                } else {
                    Spacer(modifier = Modifier.width(8.dp))
                }

                if (rightIcon != null || rightLabel != null) {
                    Box(
                        modifier = Modifier
                            .defaultMinSize(minWidth = 36.dp)
                            .height(trackHeight - 4.dp)
                            .clip(CircleShape)
                            .then(
                                if (onRightClick != null) {
                                    Modifier.clickable(
                                        role = Role.Button,
                                        onClick = onRightClick,
                                    )
                                } else {
                                    Modifier
                                },
                            )
                            .semantics {
                                if (rightContentDescription != null) {
                                    contentDescription = rightContentDescription
                                }
                            }
                            .padding(horizontal = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (rightIcon != null) {
                            WeReadLineIcon(
                                name = rightIcon,
                                tint = palette.secondaryText,
                                size = 18.dp,
                                strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                            )
                        } else if (rightLabel != null) {
                            Text(
                                text = rightLabel,
                                color = palette.secondaryText,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                            )
                        }
                    }
                } else {
                    Spacer(modifier = Modifier.width(8.dp))
                }
            }
        }
            }
        }
    }
}
