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
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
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
 * Translucent frosted glass container with soft shadow, outer hairline stroke,
 * and top specular highlight line.
 *
 * Note on Compose BOM 2024.09.03: `graphicsLayer.renderEffect` blurs this composable's own
 * drawn content rather than the backdrop behind it. To avoid blurred text or unsupported-API
 * crashes, this primitive renders `glassStyle.fill` when [enableBackdropBlur] is true
 * (expecting an optional host backdrop layer behind it) and `glassStyle.fillFallback` otherwise.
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
    val fillBrush = remember(glassStyle, enableBackdropBlur, isDark) {
        if (enableBackdropBlur) {
            Brush.verticalGradient(
                colors = listOf(
                    glassStyle.fill.copy(alpha = (glassStyle.fill.alpha + 0.06f).coerceAtMost(0.96f)),
                    glassStyle.fill,
                ),
            )
        } else {
            Brush.verticalGradient(
                colors = listOf(
                    glassStyle.fillFallback,
                    glassStyle.fillFallback.copy(alpha = (glassStyle.fillFallback.alpha - 0.02f).coerceAtLeast(0.92f)),
                ),
            )
        }
    }
    val rimBrush = remember(glassStyle, isDark) {
        Brush.verticalGradient(
            colors = listOf(
                glassStyle.strokeTop,
                glassStyle.strokeOuter,
                glassStyle.strokeOuter.copy(alpha = glassStyle.strokeOuter.alpha * 0.65f),
            ),
        )
    }
    Box(
        modifier = modifier
            .shadow(elevation = shadowElevation, shape = shape, clip = false)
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
) {
    val pillShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)
    val trackBg = if (surfacePalette.isDark) surfacePalette.paperElevated else surfacePalette.paperCanvas
    val thumbBg = if (surfacePalette.isDark) Color(0xFF3A3D43) else surfacePalette.paperSurface
    val trackPadding = WeReadDesignTokens.SEGMENTED_TRACK_PADDING

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(WeReadDesignTokens.PILL_TONAL_HEIGHT + trackPadding * 2)
            .clip(pillShape)
            .background(trackBg)
            .border(
                width = OmniShapeTokens.BORDER_WIDTH,
                color = surfacePalette.inkHairline,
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
