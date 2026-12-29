package com.omnireader.feature.ui.theme

import android.os.Build
import android.view.WindowManager
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.compose.runtime.SideEffect

/**
 * Elevated Satin Porcelain (Light) / Satin Obsidian (Dark) tactile surface container
 * with soft tinted shadow, refined outer rim, and 1dp top specular sheen.
 *
 * Avoids raw unblurred low-alpha transparency over sharp reading text on Android,
 * delivering crisp, high-craft legibility across all HUD sheets, pills, and floating bars.
 */
@Composable
fun OmniGlassSurface(
    glassStyle: OmniGlassStyle,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
    enableBackdropBlur: Boolean = false,
    shadowElevation: Dp = 8.dp,
    content: @Composable BoxScope.() -> Unit,
) {
    val isDark = glassStyle.inkPrimary.red > 0.5f
    val baseColor = glassStyle.fillFallback
    val fillBrush = remember(baseColor, enableBackdropBlur, isDark) {
        if (isDark) {
            val topAlpha = if (enableBackdropBlur) 0.965f else 0.975f
            val bottomAlpha = if (enableBackdropBlur) 0.945f else 0.96f
            Brush.verticalGradient(
                colors = listOf(
                    baseColor.copy(alpha = topAlpha),
                    baseColor.copy(alpha = bottomAlpha),
                ),
            )
        } else {
            val topAlpha = if (enableBackdropBlur) 0.985f else 0.99f
            val bottomAlpha = if (enableBackdropBlur) 0.97f else 0.98f
            Brush.verticalGradient(
                colors = listOf(
                    baseColor.copy(alpha = topAlpha),
                    baseColor.copy(alpha = bottomAlpha),
                ),
            )
        }
    }
    val rimBrush = remember(glassStyle, isDark) {
        if (isDark) {
            Brush.verticalGradient(
                colors = listOf(
                    Color(0x38FFFFFF),
                    Color(0x1AFFFFFF),
                    Color(0x0CFFFFFF),
                ),
            )
        } else {
            Brush.verticalGradient(
                colors = listOf(
                    Color(0xE0FFFFFF),
                    Color(0x1C1A1918),
                    Color(0x101A1918),
                ),
            )
        }
    }
    val topSheenColor = if (isDark) Color(0x2BFFFFFF) else Color(0x99FFFFFF)
    val softAmbientShadow = if (isDark) Color(0x66000000) else Color(0x1E1A1918)
    val softSpotShadow = if (isDark) Color(0x88000000) else Color(0x281A1918)

    Box(
        modifier = modifier
            .shadow(
                elevation = shadowElevation,
                shape = shape,
                clip = false,
                ambientColor = softAmbientShadow,
                spotColor = softSpotShadow,
            )
            .clip(shape)
            .background(fillBrush)
            .drawWithContent {
                drawContent()
                val sheenY = 0.75.dp.toPx()
                drawLine(
                    brush = Brush.horizontalGradient(
                        colors = listOf(
                            Color.Transparent,
                            topSheenColor,
                            Color.Transparent,
                        ),
                    ),
                    start = Offset(size.width * 0.08f, sheenY),
                    end = Offset(size.width * 0.92f, sheenY),
                    strokeWidth = 1.dp.toPx(),
                )
            }
            .border(
                width = OmniShapeTokens.BORDER_WIDTH,
                brush = rimBrush,
                shape = shape,
            ),
        content = content,
    )
}

/**
 * Full-screen edge-to-edge modal overlay hosting Android 12+ hardware cross-window blur
 * (`FLAG_BLUR_BEHIND` + `blurBehindRadius`) so content behind sheets blurs smoothly on GPU.
 */
@Composable
fun OmniHardwareBlurModalOverlay(
    onDismissRequest: () -> Unit,
    blurRadiusDp: Dp = 26.dp,
    content: @Composable () -> Unit,
) {
    val hardwareBlur = rememberHardwareWindowBlurEnabled()
    Dialog(
        onDismissRequest = onDismissRequest,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        ApplyDialogWindowBlur(
            hardwareBlurEnabled = hardwareBlur,
            blurRadiusDp = blurRadiusDp,
        )
        content()
    }
}

/**
 * Translucent inner card fill that sits cleanly on top of [OmniGlassBottomSheet]
 * or [OmniGlassSurface] in both light and dark modes, keeping strong legibility
 * without looking overly transparent.
 */
fun omniGlassCardFill(isDark: Boolean): Color =
    if (isDark) Color(0x1FFFFFFF) else Color(0xD9FFFFFF)

/**
 * Reusable frosted-glass vertical gradient fill & luminous rim border shared by
 * [OmniGlassBottomSheet] and [WeReadBottomSheetContainer].
 * Uses restrained opacity (~92-95%) so text stays crisp while still letting
 * hardware-blurred ambient colors breathe softly through the surface.
 */
internal fun omniGlassSheetFillBrush(
    surfacePalette: OmniSurfacePalette,
    hardwareBlurActive: Boolean,
): Brush = if (surfacePalette.isDark) {
    if (hardwareBlurActive) {
        Brush.verticalGradient(
            colors = listOf(
                surfacePalette.paperElevated.copy(alpha = 0.92f),
                surfacePalette.paperSurface.copy(alpha = 0.95f),
            ),
        )
    } else {
        Brush.verticalGradient(
            colors = listOf(
                surfacePalette.paperElevated.copy(alpha = 0.97f),
                surfacePalette.paperSurface.copy(alpha = 0.98f),
            ),
        )
    }
} else {
    if (hardwareBlurActive) {
        Brush.verticalGradient(
            colors = listOf(
                surfacePalette.paperSurface.copy(alpha = 0.93f),
                surfacePalette.paperCanvas.copy(alpha = 0.95f),
            ),
        )
    } else {
        Brush.verticalGradient(
            colors = listOf(
                surfacePalette.paperSurface.copy(alpha = 0.98f),
                surfacePalette.paperCanvas.copy(alpha = 0.99f),
            ),
        )
    }
}

internal fun omniGlassSheetRimBrush(surfacePalette: OmniSurfacePalette): Brush =
    if (surfacePalette.isDark) {
        Brush.verticalGradient(
            colors = listOf(
                Color(0x3DFFFFFF),
                Color(0x1AFFFFFF),
                Color(0x0AFFFFFF),
            ),
        )
    } else {
        Brush.verticalGradient(
            colors = listOf(
                Color(0xCCFFFFFF),
                Color(0x1C1A1918),
                Color(0x0E1A1918),
            ),
        )
    }

@Composable
private fun rememberHardwareWindowBlurEnabled(): Boolean {
    val context = LocalContext.current
    return remember(context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            runCatching {
                val wm = context.getSystemService(WindowManager::class.java)
                wm?.isCrossWindowBlurEnabled == true
            }.getOrDefault(false)
        } else {
            false
        }
    }
}

@Composable
private fun ApplyDialogWindowBlur(
    hardwareBlurEnabled: Boolean,
    blurRadiusDp: Dp = 18.dp,
) {
    val blurRadiusPx = with(LocalDensity.current) { blurRadiusDp.roundToPx() }
    val view = LocalView.current
    SideEffect {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && hardwareBlurEnabled) {
            val window = (view.parent as? DialogWindowProvider)?.window
            if (window != null) {
                window.addFlags(WindowManager.LayoutParams.FLAG_BLUR_BEHIND)
                val lp = window.attributes
                if (lp.blurBehindRadius != blurRadiusPx) {
                    lp.blurBehindRadius = blurRadiusPx
                    window.attributes = lp
                }
            }
        }
    }
}

/**
 * Reusable frosted glass bottom sheet powered by Android 12+ hardware window blur
 * (`FLAG_BLUR_BEHIND` + `blurBehindRadius`) with graceful high-opacity fallback
 * when system cross-window blur is disabled (e.g. Battery Saver).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OmniGlassBottomSheet(
    onDismissRequest: () -> Unit,
    surfacePalette: OmniSurfacePalette,
    showDragHandle: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val sheetShape = RoundedCornerShape(
        topStart = WeReadDesignTokens.RADIUS_SHEET,
        topEnd = WeReadDesignTokens.RADIUS_SHEET,
    )
    val hardwareBlurEnabled = rememberHardwareWindowBlurEnabled()
    val scrimColor = if (surfacePalette.isDark) {
        if (hardwareBlurEnabled) Color(0x52000000) else Color(0x73000000)
    } else {
        if (hardwareBlurEnabled) Color(0x2E000000) else Color(0x47000000)
    }

    ModalBottomSheet(
        onDismissRequest = onDismissRequest,
        sheetState = sheetState,
        containerColor = Color.Transparent,
        scrimColor = scrimColor,
        tonalElevation = 0.dp,
        dragHandle = null,
    ) {
        ApplyDialogWindowBlur(hardwareBlurEnabled = hardwareBlurEnabled)

        val fillBrush = remember(surfacePalette, hardwareBlurEnabled) {
            omniGlassSheetFillBrush(surfacePalette, hardwareBlurEnabled)
        }
        val rimBrush = remember(surfacePalette) {
            omniGlassSheetRimBrush(surfacePalette)
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .shadow(
                    elevation = 16.dp,
                    shape = sheetShape,
                    clip = false,
                    ambientColor = Color(0x26000000),
                    spotColor = Color(0x26000000),
                )
                .clip(sheetShape)
                .background(fillBrush)
                .border(
                    width = OmniShapeTokens.BORDER_WIDTH,
                    brush = rimBrush,
                    shape = sheetShape,
                )
                .navigationBarsPadding(),
        ) {
            if (showDragHandle) {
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
                            .clip(CircleShape)
                            .background(surfacePalette.inkHairline),
                    )
                }
            }
            content()
        }
    }
}

/**
 * Reusable centered frosted glass dialog sharing the exact same Android 12+ hardware
 * window blur, restrained frosted fill, and luminous rim border as [OmniGlassBottomSheet].
 */
@Composable
fun OmniGlassDialog(
    onDismissRequest: () -> Unit,
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(20.dp),
    properties: DialogProperties = DialogProperties(usePlatformDefaultWidth = false),
    content: @Composable ColumnScope.() -> Unit,
) {
    val hardwareBlurEnabled = rememberHardwareWindowBlurEnabled()
    val fillBrush = remember(surfacePalette, hardwareBlurEnabled) {
        omniGlassSheetFillBrush(surfacePalette, hardwareBlurEnabled)
    }
    val rimBrush = remember(surfacePalette) {
        omniGlassSheetRimBrush(surfacePalette)
    }

    Dialog(
        onDismissRequest = onDismissRequest,
        properties = properties,
    ) {
        ApplyDialogWindowBlur(hardwareBlurEnabled = hardwareBlurEnabled)
        Column(
            modifier = modifier
                .shadow(
                    elevation = 16.dp,
                    shape = shape,
                    clip = false,
                    ambientColor = Color(0x26000000),
                    spotColor = Color(0x26000000),
                )
                .clip(shape)
                .background(fillBrush)
                .border(
                    width = OmniShapeTokens.BORDER_WIDTH,
                    brush = rimBrush,
                    shape = shape,
                ),
            content = content,
        )
    }
}

/**
 * Spring-animated press feedback modifier scaling down to [OmniMotion.PRESS_SCALE] on press.
 * Respects [reduceMotion] by holding scale at `1.0f` and snapping instantly.
 */
fun Modifier.omniPressable(
    enabled: Boolean = true,
    reduceMotion: Boolean? = null,
    onClick: () -> Unit,
): Modifier = composed {
    val effectiveReduceMotion = reduceMotion ?: LocalOmniReduceMotion.current
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val targetScale = OmniMotion.resolvePressScale(pressed = isPressed, reduceMotion = effectiveReduceMotion)
    val scale by animateFloatAsState(
        targetValue = targetScale,
        animationSpec = if (effectiveReduceMotion) {
            snap()
        } else {
            spring(
                dampingRatio = OmniMotion.PRESS_SPRING_DAMPING,
                stiffness = OmniMotion.PRESS_SPRING_STIFFNESS,
            )
        },
        label = "omniPressableScale",
    )
    this
        .graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
        .clickable(
            interactionSource = interactionSource,
            indication = null,
            enabled = enabled,
            role = Role.Button,
            onClick = onClick,
        )
}

/**
 * Segmented pill tab control with a smoothly morphing/sliding capsule thumb indicator.
 */
@Composable
fun OmniMorphingPillTabs(
    options: List<SegmentedPillOption>,
    selectedKey: String,
    surfacePalette: OmniSurfacePalette,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
    glassMode: Boolean = false,
) {
    val pillShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)
    val trackBg = if (glassMode) {
        if (surfacePalette.isDark) Color(0x1AFFFFFF) else Color(0x0A000000)
    } else {
        if (surfacePalette.isDark) surfacePalette.paperElevated else surfacePalette.paperCanvas
    }
    val trackBorder = if (glassMode) {
        if (surfacePalette.isDark) Color(0x1FFFFFFF) else Color(0x14000000)
    } else {
        surfacePalette.inkHairline
    }
    val thumbBg = if (surfacePalette.isDark) {
        Color(0xFF3A3D43)
    } else if (glassMode) {
        Color.White
    } else {
        surfacePalette.paperSurface
    }
    val trackPadding = WeReadDesignTokens.SEGMENTED_TRACK_PADDING

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(WeReadDesignTokens.PILL_TONAL_HEIGHT + trackPadding * 2)
            .clip(pillShape)
            .background(trackBg)
            .border(
                width = if (glassMode) OmniShapeTokens.HAIRLINE_WIDTH else OmniShapeTokens.BORDER_WIDTH,
                color = trackBorder,
                shape = pillShape,
            )
            .padding(trackPadding),
    ) {
        if (options.isNotEmpty()) {
            val selectedIndex = options.indexOfFirst { it.key == selectedKey }
            val segmentWidth = maxWidth / options.size

            if (selectedIndex >= 0) {
                val targetOffset = segmentWidth * selectedIndex
                val indicatorOffset by animateDpAsState(
                    targetValue = targetOffset,
                    animationSpec = if (reduceMotion) {
                        snap()
                    } else {
                        spring(
                            dampingRatio = OmniMotion.PILL_SLIDE_DAMPING,
                            stiffness = OmniMotion.PILL_SLIDE_STIFFNESS,
                        )
                    },
                    label = "omniPillIndicatorOffset",
                )
                Box(
                    modifier = Modifier
                        .offset(x = indicatorOffset)
                        .width(segmentWidth)
                        .fillMaxHeight()
                        .shadow(elevation = 2.dp, shape = pillShape, clip = false)
                        .clip(pillShape)
                        .background(thumbBg),
                )
            }

            Row(
                modifier = Modifier.fillMaxSize(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                options.forEach { option ->
                    val selected = option.key == selectedKey
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clip(pillShape)
                            .clickable(role = Role.Tab) { onSelect(option.key) }
                            .padding(horizontal = OmniSpacingTokens.INLINE_DEFAULT),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = option.label,
                            color = if (selected) surfacePalette.accent else surfacePalette.inkSecondary,
                            fontSize = 12.sp,
                            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

/**
 * Vertically sliding and fading numeric/label display for live counters and readouts.
 */
@Composable
fun OmniSlidingNumber(
    valueText: String,
    color: Color,
    fontSize: TextUnit,
    fontWeight: FontWeight = FontWeight.Medium,
    modifier: Modifier = Modifier,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    val durationMs = OmniMotion.resolveMotionDurationMs(
        baseMs = OmniMotion.NUMBER_ROLL_MS,
        reduceMotion = reduceMotion,
    )
    AnimatedContent(
        targetState = valueText,
        transitionSpec = {
            if (durationMs == 0) {
                EnterTransition.None togetherWith ExitTransition.None
            } else {
                val initialNum = initialState.toDoubleOrNull()
                val targetNum = targetState.toDoubleOrNull()
                val rollingUp = if (initialNum != null && targetNum != null) {
                    targetNum >= initialNum
                } else {
                    true
                }
                val enter = slideInVertically(animationSpec = tween(durationMs)) { fullHeight ->
                    if (rollingUp) fullHeight / 2 else -fullHeight / 2
                } + fadeIn(animationSpec = tween(durationMs))
                val exit = slideOutVertically(animationSpec = tween(durationMs)) { fullHeight ->
                    if (rollingUp) -fullHeight / 2 else fullHeight / 2
                } + fadeOut(animationSpec = tween(durationMs))
                (enter togetherWith exit).using(SizeTransform(clip = true))
            }
        },
        modifier = modifier,
        label = "omniSlidingNumber",
    ) { text ->
        Text(
            text = text,
            color = color,
            fontSize = fontSize,
            fontWeight = fontWeight,
            maxLines = 1,
            softWrap = false,
        )
    }
}

/**
 * HIG-inspired grouped surface card (`16.dp` radius, `0.75.dp` hairline border).
 */
@Composable
fun OmniGroupedCard(
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
    content: @Composable ColumnScope.() -> Unit,
) {
    val cardShape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(cardShape)
            .background(surfacePalette.paperSurface)
            .border(
                width = OmniShapeTokens.BORDER_WIDTH,
                color = surfacePalette.inkHairline,
                shape = cardShape,
            )
            .padding(contentPadding),
        content = content,
    )
}

/**
 * Lightweight paper-ink shimmer placeholder for asynchronous list/card loading.
 * Renders a calm static block when [reduceMotion] is active.
 */
@Composable
fun OmniShimmerBox(
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    val baseColor = if (surfacePalette.isDark) Color(0xFF282A30) else Color(0xFFEAE8E1)
    val highlightColor = if (surfacePalette.isDark) Color(0xFF343740) else Color(0xFFF5F4EE)
    if (reduceMotion) {
        Box(
            modifier = modifier
                .clip(shape)
                .background(baseColor),
        )
        return
    }
    val transition = rememberInfiniteTransition(label = "omniShimmer")
    val progress by transition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1200, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "omniShimmerProgress",
    )
    val brush = Brush.linearGradient(
        colors = listOf(baseColor, highlightColor, baseColor),
        start = Offset(x = -300f + progress * 900f, y = 0f),
        end = Offset(x = progress * 900f, y = 120f),
    )
    Box(
        modifier = modifier
            .clip(shape)
            .background(brush),
    )
}

/**
 * Standardized section header with optional trailing action, aligned to [OmniSurfacePalette].
 */
@Composable
fun OmniSectionHeader(
    title: String,
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    trailingText: String? = null,
    onTrailingClick: (() -> Unit)? = null,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 4.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            color = surfacePalette.inkSecondary,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (!trailingText.isNullOrBlank()) {
            Text(
                text = trailingText,
                color = if (onTrailingClick != null) surfacePalette.accent else surfacePalette.inkMuted,
                fontSize = 12.sp,
                fontWeight = if (onTrailingClick != null) FontWeight.Medium else FontWeight.Normal,
                maxLines = 1,
                modifier = if (onTrailingClick != null) {
                    Modifier
                        .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL))
                        .clickable(role = Role.Button, onClick = onTrailingClick)
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                } else {
                    Modifier
                },
            )
        }
    }
}

/**
 * Reusable KPI / metric cell for stats, notes overview, and settings summary cards.
 */
@Composable
fun OmniMetricCell(
    label: String,
    value: String,
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    highlight: Boolean = false,
    subtitle: String? = null,
) {
    val shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL)
    val bgColor = when {
        highlight -> surfacePalette.accent.copy(alpha = if (surfacePalette.isDark) 0.16f else 0.10f)
        surfacePalette.isDark -> surfacePalette.paperElevated
        else -> surfacePalette.paperCanvas
    }
    val borderColor = if (highlight) {
        surfacePalette.accent.copy(alpha = if (surfacePalette.isDark) 0.40f else 0.28f)
    } else {
        surfacePalette.inkHairline
    }
    Column(
        modifier = modifier
            .clip(shape)
            .background(bgColor)
            .border(OmniShapeTokens.BORDER_WIDTH, borderColor, shape)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Text(
            text = label,
            color = surfacePalette.inkSecondary,
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            text = value,
            color = if (highlight) surfacePalette.accent else surfacePalette.inkPrimary,
            fontSize = 18.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (!subtitle.isNullOrBlank()) {
            Text(
                text = subtitle,
                color = surfacePalette.inkMuted,
                fontSize = 10.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Reusable filter pill chip for notes, stats, and bookshelf filters.
 */
@Composable
fun OmniFilterPill(
    label: String,
    selected: Boolean,
    surfacePalette: OmniSurfacePalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingDotColor: Color? = null,
) {
    val shape = CircleShape
    val bgColor = if (selected) {
        surfacePalette.accent.copy(alpha = if (surfacePalette.isDark) 0.20f else 0.12f)
    } else if (surfacePalette.isDark) {
        surfacePalette.paperElevated
    } else {
        surfacePalette.paperSurface
    }
    val borderColor = if (selected) surfacePalette.accent else surfacePalette.inkHairline
    Row(
        modifier = modifier
            .clip(shape)
            .background(bgColor)
            .border(OmniShapeTokens.BORDER_WIDTH, borderColor, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (leadingDotColor != null) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(leadingDotColor),
            )
        }
        Text(
            text = label,
            color = if (selected) surfacePalette.accent else surfacePalette.inkSecondary,
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/**
 * Unified empty-state card aligned to [OmniGroupedCard] and [OmniSurfacePalette].
 */
@Composable
fun OmniEmptyStateCard(
    title: String,
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    actionLabel: String? = null,
    onAction: (() -> Unit)? = null,
) {
    OmniGroupedCard(
        surfacePalette = surfacePalette,
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = 20.dp, vertical = 28.dp),
    ) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (icon != null) {
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(surfacePalette.accent.copy(alpha = if (surfacePalette.isDark) 0.16f else 0.10f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = surfacePalette.accent,
                        modifier = Modifier.size(22.dp),
                    )
                }
                Spacer(Modifier.height(2.dp))
            }
            Text(
                text = title,
                color = surfacePalette.inkPrimary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                textAlign = TextAlign.Center,
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    color = surfacePalette.inkSecondary,
                    fontSize = 12.sp,
                    lineHeight = 18.sp,
                    textAlign = TextAlign.Center,
                )
            }
            if (!actionLabel.isNullOrBlank() && onAction != null) {
                Spacer(Modifier.height(4.dp))
                val pal = remember(surfacePalette) {
                    WeReadPalette(
                        isDark = surfacePalette.isDark,
                        canvas = surfacePalette.paperCanvas,
                        surface = surfacePalette.paperSurface,
                        primaryText = surfacePalette.inkPrimary,
                        secondaryText = surfacePalette.inkSecondary,
                        hairline = surfacePalette.inkHairline,
                        accent = surfacePalette.accent,
                        controlBg = if (surfacePalette.isDark) surfacePalette.paperElevated else surfacePalette.paperCanvas,
                        thumbBg = if (surfacePalette.isDark) Color(0xFF3A3D43) else Color.White,
                        danger = surfacePalette.danger,
                    )
                }
                WeReadTonalPillButton(
                    text = actionLabel,
                    palette = pal,
                    active = true,
                    onClick = onAction,
                )
            }
        }
    }
}
