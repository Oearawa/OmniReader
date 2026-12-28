package com.omnireader.feature.ui.theme

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Editorial 3-dot wave loading indicator tailored for paper-ink surfaces.
 * Holds calm static opacity when [reduceMotion] is active.
 */
@Composable
fun OmniLoadingIndicator(
    color: Color,
    modifier: Modifier = Modifier,
    dotSize: Dp = 6.dp,
    spacing: Dp = 5.dp,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    if (reduceMotion) {
        Row(
            modifier = modifier,
            horizontalArrangement = Arrangement.spacedBy(spacing),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            listOf(0.45f, 0.72f, 0.95f).forEach { alpha ->
                Box(
                    modifier = Modifier
                        .size(dotSize)
                        .clip(CircleShape)
                        .background(color.copy(alpha = alpha)),
                )
            }
        }
        return
    }

    val transition = rememberInfiniteTransition(label = "omniLoadingDots")
    val phase by transition.animateFloat(
        initialValue = 0f,
        targetValue = 3f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 960, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "omniLoadingDotsPhase",
    )

    Row(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(spacing),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        for (idx in 0 until 3) {
            val rawDist = kotlin.math.abs(phase - idx.toFloat())
            val wrappedDist = kotlin.math.min(rawDist, 3f - rawDist)
            val emphasis = (1f - wrappedDist).coerceIn(0f, 1f)
            val dotAlpha = 0.28f + emphasis * 0.72f
            val dotScale = 0.82f + emphasis * 0.26f
            Box(
                modifier = Modifier
                    .size(dotSize)
                    .graphicsLayer {
                        scaleX = dotScale
                        scaleY = dotScale
                        alpha = dotAlpha
                    }
                    .clip(CircleShape)
                    .background(color),
            )
        }
    }
}

/**
 * Thin 3dp indeterminate progress bar matching the paper-ink design system.
 * Renders a static centered segment when [reduceMotion] is enabled.
 */
@Composable
fun OmniIndeterminateBar(
    accentColor: Color,
    trackColor: Color,
    modifier: Modifier = Modifier,
    height: Dp = 3.dp,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    val barShape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL)
    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .clip(barShape)
            .background(trackColor),
    ) {
        val segmentWidth = maxWidth * 0.34f
        if (reduceMotion) {
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .width(segmentWidth)
                    .fillMaxHeight()
                    .clip(barShape)
                    .background(accentColor.copy(alpha = 0.75f)),
            )
        } else {
            val transition = rememberInfiniteTransition(label = "omniIndeterminateBar")
            val progress by transition.animateFloat(
                initialValue = -0.34f,
                targetValue = 1.0f,
                animationSpec = infiniteRepeatable(
                    animation = tween(durationMillis = 1150, easing = FastOutSlowInEasing),
                    repeatMode = RepeatMode.Restart,
                ),
                label = "omniIndeterminateBarOffset",
            )
            Box(
                modifier = Modifier
                    .offset(x = maxWidth * progress)
                    .width(segmentWidth)
                    .fillMaxHeight()
                    .clip(barShape)
                    .background(accentColor),
            )
        }
    }
}

/**
 * Floating frosted-glass status pill card for blocking transitions such as book opening.
 */
@Composable
fun OmniLoadingPillCard(
    message: String,
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    cancelLabel: String? = "取消",
    onCancel: (() -> Unit)? = null,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    val glassStyle = resolveReaderGlassStyle(
        bgHex = if (surfacePalette.isDark) "#1B1C20" else "#FFFFFF",
        isDark = surfacePalette.isDark,
    )
    OmniGlassSurface(
        glassStyle = glassStyle,
        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
        shadowElevation = 10.dp,
        modifier = modifier,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 18.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OmniLoadingIndicator(
                color = surfacePalette.accent,
                reduceMotion = reduceMotion,
            )
            Text(
                text = message,
                color = surfacePalette.inkPrimary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (onCancel != null && !cancelLabel.isNullOrBlank()) {
                TextButton(onClick = onCancel) {
                    Text(
                        text = cancelLabel,
                        color = surfacePalette.inkSecondary,
                        fontSize = 13.sp,
                    )
                }
            }
        }
    }
}

/**
 * Theme-matched book-page typography skeleton for initial reader typesetting / chapter loading.
 * Eliminates blank-screen flashes by mirroring actual chapter title and paragraph line rhythm.
 */
@Composable
fun OmniReaderPageSkeleton(
    bgColor: Color,
    textColor: Color,
    metaColor: Color,
    message: String,
    modifier: Modifier = Modifier,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    val pulseAlpha: Float = if (reduceMotion) {
        0.13f
    } else {
        val transition = rememberInfiniteTransition(label = "omniReaderSkeleton")
        val animated by transition.animateFloat(
            initialValue = 0.08f,
            targetValue = 0.18f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 950, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "omniReaderSkeletonAlpha",
        )
        animated
    }
    val lineColor = textColor.copy(alpha = pulseAlpha)
    val lineShape = RoundedCornerShape(6.dp)
    val paragraphWidths = listOf(0.94f, 1.0f, 0.96f, 0.88f, 0.72f)
    val secondParagraphWidths = listOf(0.92f, 0.98f, 0.95f, 0.64f)

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(bgColor),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 26.dp, vertical = 96.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            // Chapter heading placeholder
            Box(
                modifier = Modifier
                    .fillMaxWidth(0.46f)
                    .height(20.dp)
                    .clip(lineShape)
                    .background(textColor.copy(alpha = pulseAlpha * 1.25f)),
            )
            Spacer(modifier = Modifier.height(6.dp))

            // Paragraph 1
            paragraphWidths.forEach { fraction ->
                Box(
                    modifier = Modifier
                        .fillMaxWidth(fraction)
                        .height(13.dp)
                        .clip(lineShape)
                        .background(lineColor),
                )
            }

            Spacer(modifier = Modifier.height(10.dp))

            // Paragraph 2
            secondParagraphWidths.forEach { fraction ->
                Box(
                    modifier = Modifier
                        .fillMaxWidth(fraction)
                        .height(13.dp)
                        .clip(lineShape)
                        .background(lineColor),
                )
            }
        }

        // Calm bottom status capsule
        Row(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 52.dp)
                .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                .background(textColor.copy(alpha = 0.06f))
                .border(
                    width = OmniShapeTokens.HAIRLINE_WIDTH,
                    color = textColor.copy(alpha = 0.10f),
                    shape = RoundedCornerShape(OmniShapeTokens.RADIUS_PILL),
                )
                .padding(horizontal = 16.dp, vertical = 9.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OmniLoadingIndicator(
                color = metaColor,
                dotSize = 5.dp,
                spacing = 4.dp,
                reduceMotion = reduceMotion,
            )
            Text(
                text = message,
                color = metaColor,
                fontSize = 13.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Reusable skeleton list placeholder for OPDS catalogs, search results, and source candidates.
 */
@Composable
fun OmniListSkeleton(
    surfacePalette: OmniSurfacePalette,
    modifier: Modifier = Modifier,
    rowCount: Int = 5,
    showThumbnail: Boolean = true,
    statusMessage: String? = null,
    reduceMotion: Boolean = LocalOmniReduceMotion.current,
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_DEFAULT),
    ) {
        if (!statusMessage.isNullOrBlank()) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.padding(horizontal = 4.dp, vertical = 2.dp),
            ) {
                OmniLoadingIndicator(
                    color = surfacePalette.accent,
                    dotSize = 5.dp,
                    spacing = 4.dp,
                    reduceMotion = reduceMotion,
                )
                Text(
                    text = statusMessage,
                    color = surfacePalette.inkSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        repeat(rowCount.coerceIn(1, 8)) { idx ->
            OmniGroupedCard(surfacePalette = surfacePalette) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (showThumbnail) {
                        OmniShimmerBox(
                            surfacePalette = surfacePalette,
                            shape = RoundedCornerShape(OmniShapeTokens.RADIUS_COVER),
                            reduceMotion = reduceMotion,
                            modifier = Modifier
                                .width(44.dp)
                                .height(58.dp),
                        )
                    }
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        OmniShimmerBox(
                            surfacePalette = surfacePalette,
                            reduceMotion = reduceMotion,
                            modifier = Modifier
                                .fillMaxWidth(if (idx % 2 == 0) 0.68f else 0.56f)
                                .height(15.dp),
                        )
                        OmniShimmerBox(
                            surfacePalette = surfacePalette,
                            reduceMotion = reduceMotion,
                            modifier = Modifier
                                .fillMaxWidth(if (idx % 2 == 0) 0.44f else 0.52f)
                                .height(12.dp),
                        )
                    }
                }
            }
        }
    }
}
