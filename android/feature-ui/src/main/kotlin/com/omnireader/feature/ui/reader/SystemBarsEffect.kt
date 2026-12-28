package com.omnireader.feature.ui.reader

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.Build
import android.view.WindowManager
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import kotlinx.coroutines.delay

internal tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

fun setWindowBrightness(context: Context, brightness: Float) {
    val window = context.findActivity()?.window ?: return
    val lp = window.attributes
    lp.screenBrightness = if (brightness < 0f) -1f else brightness.coerceIn(0.05f, 1.0f)
    window.attributes = lp
}

/**
 * Pure helper determining whether system status bar and navigation bar should be hidden
 * for full-bleed immersive waterfall reading in scroll mode.
 */
fun shouldHideScrollSystemBars(pageTurnMode: String, hudVisible: Boolean): Boolean =
    pageTurnMode == "scroll" && !hudVisible

fun resolveIsLightStatusBar(isDarkTheme: Boolean): Boolean = !isDarkTheme

fun resolveTopSafeAreaPaddingDp(statusBarTopDp: Float, basePaddingDp: Float = 0f): Float =
    statusBarTopDp.coerceAtLeast(0f) + basePaddingDp.coerceAtLeast(0f)

private var lastObservedStatusBarTopDp: Float = 0f
private var lastObservedNavBarBottomDp: Float = 0f
private var systemBarsCurrentlyHidden: Boolean = false

fun resolveHudSafeAreaDp(liveInsetDp: Float, cachedVisibleInsetDp: Float): Float =
    if (liveInsetDp > 0f) liveInsetDp else cachedVisibleInsetDp.coerceAtLeast(0f)

@Composable
fun rememberStableStatusBarTopPadding(): Dp {
    val liveTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    if (!systemBarsCurrentlyHidden || liveTop.value > 0f) {
        lastObservedStatusBarTopDp = liveTop.value
    }
    return resolveHudSafeAreaDp(liveTop.value, lastObservedStatusBarTopDp).dp
}

@Composable
fun rememberStableNavigationBarBottomPadding(): Dp {
    val liveBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    if (!systemBarsCurrentlyHidden || liveBottom.value > 0f) {
        lastObservedNavBarBottomDp = liveBottom.value
    }
    return resolveHudSafeAreaDp(liveBottom.value, lastObservedNavBarBottomDp).dp
}

/**
 * Synchronizes Android status bar and navigation bar icon contrast and immersive visibility
 * with the active reader/app theme and scroll-waterfall state, restoring visible bars on exit.
 */
@Composable
fun SystemBarsAppearanceEffect(
    isDarkTheme: Boolean,
    hideSystemBars: Boolean = false,
    keepScreenOn: Boolean = false,
) {
    val view = LocalView.current
    LaunchedEffect(view, isDarkTheme, keepScreenOn) {
        val window = view.context.findActivity()?.window ?: return@LaunchedEffect
        val controller = WindowCompat.getInsetsController(window, view)
        val lightBars = resolveIsLightStatusBar(isDarkTheme)
        controller.isAppearanceLightStatusBars = lightBars
        controller.isAppearanceLightNavigationBars = lightBars
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (keepScreenOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }
    LaunchedEffect(view, hideSystemBars) {
        if (hideSystemBars && !systemBarsCurrentlyHidden) {
            // Defer system bar hiding until the shared-element opening morph settles so
            // WindowInsets relayout does not stall or repaginate mid-transition.
            delay(280L)
        }
        val window = view.context.findActivity()?.window ?: return@LaunchedEffect
        val controller = WindowCompat.getInsetsController(window, view)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val lp = window.attributes
            val desiredCutout = if (hideSystemBars) {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            } else {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
            }
            if (lp.layoutInDisplayCutoutMode != desiredCutout) {
                lp.layoutInDisplayCutoutMode = desiredCutout
                window.attributes = lp
            }
        }
        systemBarsCurrentlyHidden = hideSystemBars
        if (hideSystemBars) {
            controller.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            controller.show(WindowInsetsCompat.Type.systemBars())
        }
    }
    DisposableEffect(Unit) {
        onDispose {
            systemBarsCurrentlyHidden = false
            val window = view.context.findActivity()?.window ?: return@onDispose
            val controller = WindowCompat.getInsetsController(window, view)
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val lp = window.attributes
                if (lp.layoutInDisplayCutoutMode != WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT) {
                    lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
                    window.attributes = lp
                }
            }
            controller.show(WindowInsetsCompat.Type.systemBars())
        }
    }
}

internal const val VOLUME_KEY_CLICK_DEBOUNCE_MS: Long = 160L
internal const val VOLUME_KEY_REPEAT_THROTTLE_MS: Long = 260L

/**
 * Pure guard determining whether hardware volume keys should be intercepted for page turning
 * instead of falling through to system volume adjustment.
 */
internal fun shouldInterceptVolumeKey(
    volumeKeyTurnEnabled: Boolean,
    isTtsPlaying: Boolean = false,
    hasBlockingOverlay: Boolean = false,
    isAppForeground: Boolean = true,
): Boolean = volumeKeyTurnEnabled && isAppForeground && !isTtsPlaying && !hasBlockingOverlay

/**
 * Resolves page-turn direction from a hardware volume key press:
 * - Standard (`invertDirection = false`): Volume Down -> next (`true`), Volume Up -> prev (`false`)
 * - Inverted (`invertDirection = true`): Volume Up -> next (`true`), Volume Down -> prev (`false`)
 */
internal fun resolveVolumeKeyTurnForward(
    isVolumeDown: Boolean,
    invertDirection: Boolean = false,
): Boolean = if (invertDirection) !isVolumeDown else isVolumeDown

internal class VolumeKeyEventController {
    private var consumedDownKeyCode: Int = 0
    private var lastTurnTimestampMs: Long = Long.MIN_VALUE / 4

    fun onKeyDown(
        keyCode: Int,
        isVolumeDown: Boolean,
        repeatCount: Int,
        nowMs: Long,
        canIntercept: () -> Boolean,
        invertDirection: () -> Boolean,
        onTurn: (forward: Boolean) -> Boolean,
    ): Boolean {
        if (!canIntercept()) {
            if (consumedDownKeyCode == keyCode) consumedDownKeyCode = 0
            return false
        }
        val minInterval = if (repeatCount > 0) VOLUME_KEY_REPEAT_THROTTLE_MS else VOLUME_KEY_CLICK_DEBOUNCE_MS
        if (nowMs - lastTurnTimestampMs < minInterval) {
            consumedDownKeyCode = keyCode
            return true
        }
        val forward = resolveVolumeKeyTurnForward(
            isVolumeDown = isVolumeDown,
            invertDirection = invertDirection(),
        )
        val handled = onTurn(forward)
        if (handled) {
            consumedDownKeyCode = keyCode
            lastTurnTimestampMs = nowMs
        }
        return handled
    }

    fun onKeyUp(keyCode: Int): Boolean {
        if (consumedDownKeyCode == keyCode) {
            consumedDownKeyCode = 0
            return true
        }
        return false
    }

    fun reset() {
        consumedDownKeyCode = 0
        lastTurnTimestampMs = Long.MIN_VALUE / 4
    }
}

internal class VolumeKeyHandlerRegistration(
    val canIntercept: () -> Boolean,
    val invertDirection: () -> Boolean,
    val onTurn: (forward: Boolean) -> Boolean,
)

/**
 * Process-local bridge allowing Activity.dispatchKeyEvent to route hardware volume keys
 * to the currently active reader when `ReaderSettings.volumeKeyTurn` is enabled.
 */
object ReaderVolumeKeyBridge {
    @Volatile
    private var activeHandler: VolumeKeyHandlerRegistration? = null
    private val controller = VolumeKeyEventController()

    internal fun register(handler: VolumeKeyHandlerRegistration) {
        activeHandler = handler
        controller.reset()
    }

    internal fun unregister(handler: VolumeKeyHandlerRegistration) {
        if (activeHandler === handler) {
            activeHandler = null
            controller.reset()
        }
    }

    fun onVolumeKeyDown(
        keyCode: Int,
        isVolumeDown: Boolean,
        repeatCount: Int,
        eventTimeMs: Long,
    ): Boolean {
        val handler = activeHandler ?: return false
        return controller.onKeyDown(
            keyCode = keyCode,
            isVolumeDown = isVolumeDown,
            repeatCount = repeatCount,
            nowMs = eventTimeMs,
            canIntercept = handler.canIntercept,
            invertDirection = handler.invertDirection,
            onTurn = handler.onTurn,
        )
    }

    fun onVolumeKeyUp(keyCode: Int): Boolean = controller.onKeyUp(keyCode)
}
