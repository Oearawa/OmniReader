package com.omnireader.feature.ui

import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import com.omnireader.feature.ui.theme.BookMorphOrigin
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.OmniMotion

@Stable
internal class BookMorphLaunchState {
    var activeBookId: String? by mutableStateOf(null)
        private set
    var origin: BookMorphOrigin? by mutableStateOf(null)
        private set

    fun recordLaunch(bookId: String, launchOrigin: BookMorphOrigin) {
        activeBookId = bookId
        origin = launchOrigin
    }
}

@OptIn(ExperimentalSharedTransitionApi::class)
internal val LocalBookSharedTransitionScope = compositionLocalOf<SharedTransitionScope?> { null }

internal val LocalBookAnimatedVisibilityScope = compositionLocalOf<AnimatedVisibilityScope?> { null }

internal val LocalBookMorphLaunchState = compositionLocalOf<BookMorphLaunchState?> { null }

/**
 * Connects a bookshelf/explore cover card and the reader viewport via Compose `sharedBounds` container morph.
 * Must be placed BEFORE size modifiers (`fillMaxSize`, `fillMaxWidth`, `width`, `aspectRatio`, etc.) per
 * Compose SharedTransitionLayout specification so bounds animation is not constrained by outer fixed sizes.
 * Implemented as a `@Composable` Modifier extension (no `Modifier.composed` sub-composition delay) to ensure
 * deterministic first-frame `SharedContentState` matching.
 */
@Composable
@OptIn(ExperimentalSharedTransitionApi::class)
internal fun Modifier.omniBookCoverSharedBounds(
    bookId: String,
    clipShape: Shape,
    slotOrigin: BookMorphOrigin? = null,
): Modifier {
    val reduceMotion = LocalOmniReduceMotion.current
    val sharedScope = LocalBookSharedTransitionScope.current
    val animatedScope = LocalBookAnimatedVisibilityScope.current
    val launchState = LocalBookMorphLaunchState.current
    if (reduceMotion || sharedScope == null || animatedScope == null || bookId.isBlank()) {
        return this
    }
    if (slotOrigin != null) {
        val allowed = OmniMotion.shouldAttachBookMorphKey(
            bookId = bookId,
            activeBookId = launchState?.activeBookId,
            targetOrigin = launchState?.origin,
            slotOrigin = slotOrigin,
            reduceMotion = reduceMotion,
        )
        if (!allowed) {
            return this
        }
    }
    return with(sharedScope) {
        this@omniBookCoverSharedBounds.sharedBounds(
            sharedContentState = rememberSharedContentState(
                key = OmniMotion.resolveBookMorphKey(bookId),
            ),
            animatedVisibilityScope = animatedScope,
            enter = fadeIn(
                animationSpec = tween(
                    durationMillis = OmniMotion.BOOK_MORPH_FADE_MS,
                    easing = FastOutSlowInEasing,
                ),
            ),
            exit = fadeOut(
                animationSpec = tween(durationMillis = 180, easing = FastOutSlowInEasing),
            ),
            boundsTransform = { _, _ ->
                spring(
                    dampingRatio = OmniMotion.BOOK_MORPH_DAMPING,
                    stiffness = OmniMotion.BOOK_MORPH_STIFFNESS,
                )
            },
            resizeMode = SharedTransitionScope.ResizeMode.ScaleToBounds(
                contentScale = ContentScale.Crop,
                alignment = Alignment.Center,
            ),
            zIndexInOverlay = 1f,
            clipInOverlayDuringTransition = OverlayClip(clipShape),
        )
    }
}
