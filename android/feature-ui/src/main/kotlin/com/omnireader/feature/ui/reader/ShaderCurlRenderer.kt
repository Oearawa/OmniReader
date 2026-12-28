package com.omnireader.feature.ui.reader

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import androidx.annotation.RequiresApi
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Pure-Kotlin geometry parity constants and helpers for [ShaderCurlRenderer].
 * Mirrors the AGSL cylindrical-bow page-curl shader parameters so JVM unit tests
 * can verify math invariants and API-level gating without requiring a GPU context.
 *
 * Clean-room design informed by MIT-licensed StoryArc's dual-BitmapShader AGSL pattern;
 * adds BitmapShader + Matrix caching to avoid per-frame allocations at 120Hz.
 */
object ShaderCurlMath {
    const val MIN_AGSL_SDK_INT: Int = 33
    const val DEFAULT_RADIUS_MAX: Float = 0.045f
    const val DEFAULT_LEAN: Float = 1.45f
    const val DEFAULT_RIM: Float = 0.35f
    const val DEFAULT_CREASE: Float = 0.06f
    const val DEFAULT_SHADOW: Float = 0.055f
    const val DEFAULT_BACK_BRIGHTNESS: Float = 0.58f

    fun isSupported(sdkInt: Int = Build.VERSION.SDK_INT): Boolean = sdkInt >= MIN_AGSL_SDK_INT

    fun computeRollRadiusPx(
        viewportWidthPx: Float,
        progress: Float,
        radiusMax: Float = DEFAULT_RADIUS_MAX,
    ): Float {
        if (viewportWidthPx <= 0f) return 0f
        val p = progress.coerceIn(0f, 1f)
        return max(0f, radiusMax * viewportWidthPx * sin(PI * p).toFloat())
    }

    fun computeFoldX(
        viewportWidthPx: Float,
        viewportHeightPx: Float,
        yPx: Float,
        progress: Float,
        radiusPx: Float,
        lean: Float = DEFAULT_LEAN,
    ): Float {
        val p = progress.coerceIn(0f, 1f)
        val safeH = max(1f, viewportHeightPx)
        val bow = (yPx / safeH).coerceIn(0f, 1f)
        return viewportWidthPx * (1f - p) + lean * radiusPx * (0.5f - bow * bow)
    }
}

/**
 * Experimental standalone Android AGSL (`RuntimeShader`, API 33+) single-column page-curl renderer.
 *
 * Design invariants:
 * - Does NOT replace [drawPageTurnToAndroidCanvas]; kept opt-in so existing Canvas renderer
 *   remains default and automatic fallback on API < 33 or dual-column spine turns.
 * - Compiles the AGSL `RuntimeShader` once and caches `BitmapShader` + `Matrix` per
 *   `(Bitmap, width, height)` identity so steady-state 120Hz animation frames perform
 *   zero `BitmapShader` / `Matrix` / `Paint` allocations.
 * - Samples `currentBmp` (`page`) and `targetBmp` (`beneath`) directly from
 *   [AndroidTxtOffscreenSlotCache] with zero bitmap copies.
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
class ShaderCurlRenderer {
    private val shader: RuntimeShader = RuntimeShader(AGSL_PAGE_CURL_SOURCE)
    private val paint: Paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        isDither = true
        this.shader = this@ShaderCurlRenderer.shader
    }

    private var cachedPageBmp: Bitmap? = null
    private var cachedPageShader: BitmapShader? = null
    private var cachedPageW: Int = 0
    private var cachedPageH: Int = 0

    private var cachedBeneathBmp: Bitmap? = null
    private var cachedBeneathShader: BitmapShader? = null
    private var cachedBeneathW: Int = 0
    private var cachedBeneathH: Int = 0

    private val fitMatrix: Matrix = Matrix()

    fun drawCurl(
        canvas: Canvas,
        widthPx: Float,
        heightPx: Float,
        frontBmp: Bitmap,
        beneathBmp: Bitmap?,
        progress: Float,
        turningNext: Boolean,
        isDarkTheme: Boolean,
    ): Boolean {
        if (widthPx <= 0f || heightPx <= 0f || frontBmp.isRecycled) return false
        val under = if (beneathBmp != null && !beneathBmp.isRecycled) beneathBmp else frontBmp
        val wInt = widthPx.toInt().coerceAtLeast(1)
        val hInt = heightPx.toInt().coerceAtLeast(1)
        val clampedProgress = progress.coerceIn(0f, 1f)

        val pageShader = obtainPageShader(frontBmp, wInt, hInt)
        val beneathShader = obtainBeneathShader(under, wInt, hInt)

        shader.setInputShader("page", pageShader)
        shader.setInputShader("beneath", beneathShader)
        shader.setFloatUniform("size", widthPx, heightPx)
        shader.setFloatUniform("progress", clampedProgress)
        shader.setFloatUniform("direction", if (turningNext) 1f else -1f)
        shader.setFloatUniform("radiusMax", ShaderCurlMath.DEFAULT_RADIUS_MAX)
        shader.setFloatUniform("lean", ShaderCurlMath.DEFAULT_LEAN)
        shader.setFloatUniform("rim", ShaderCurlMath.DEFAULT_RIM)
        shader.setFloatUniform("crease", ShaderCurlMath.DEFAULT_CREASE)
        shader.setFloatUniform("shadow", ShaderCurlMath.DEFAULT_SHADOW)
        shader.setFloatUniform("back", if (isDarkTheme) 0.42f else ShaderCurlMath.DEFAULT_BACK_BRIGHTNESS)

        canvas.drawRect(0f, 0f, widthPx, heightPx, paint)
        return true
    }

    fun clearCachedShaders() {
        cachedPageBmp = null
        cachedPageShader = null
        cachedPageW = 0
        cachedPageH = 0
        cachedBeneathBmp = null
        cachedBeneathShader = null
        cachedBeneathW = 0
        cachedBeneathH = 0
    }

    private fun obtainPageShader(bmp: Bitmap, w: Int, h: Int): BitmapShader {
        val existing = cachedPageShader
        if (existing != null && cachedPageBmp === bmp && cachedPageW == w && cachedPageH == h) {
            return existing
        }
        val created = buildFittedBitmapShader(bmp, w.toFloat(), h.toFloat())
        cachedPageBmp = bmp
        cachedPageShader = created
        cachedPageW = w
        cachedPageH = h
        return created
    }

    private fun obtainBeneathShader(bmp: Bitmap, w: Int, h: Int): BitmapShader {
        val existing = cachedBeneathShader
        if (existing != null && cachedBeneathBmp === bmp && cachedBeneathW == w && cachedBeneathH == h) {
            return existing
        }
        val created = buildFittedBitmapShader(bmp, w.toFloat(), h.toFloat())
        cachedBeneathBmp = bmp
        cachedBeneathShader = created
        cachedBeneathW = w
        cachedBeneathH = h
        return created
    }

    private fun buildFittedBitmapShader(bmp: Bitmap, dstW: Float, dstH: Float): BitmapShader {
        val shader = BitmapShader(bmp, Shader.TileMode.DECAL, Shader.TileMode.DECAL)
        val bw = bmp.width.toFloat().coerceAtLeast(1f)
        val bh = bmp.height.toFloat().coerceAtLeast(1f)
        val scale = min(dstW / bw, dstH / bh)
        val dx = (dstW - bw * scale) * 0.5f
        val dy = (dstH - bh * scale) * 0.5f
        fitMatrix.reset()
        fitMatrix.setScale(scale, scale)
        fitMatrix.postTranslate(dx, dy)
        shader.setLocalMatrix(fitMatrix)
        return shader
    }

    companion object {
        private const val AGSL_PAGE_CURL_SOURCE: String = """
            uniform shader page;
            uniform shader beneath;
            uniform float2 size;
            uniform float progress;
            uniform float direction;
            uniform float radiusMax;
            uniform float lean;
            uniform float rim;
            uniform float crease;
            uniform float shadow;
            uniform float back;

            const float PI = 3.14159265359;

            half4 samplePage(float sx, float sy) {
                float px = direction > 0.0 ? sx : (size.x - sx);
                return page.eval(float2(px, sy));
            }

            half4 main(float2 xy) {
                float x = direction > 0.0 ? xy.x : (size.x - xy.x);
                float radius = max(radiusMax * size.x * sin(PI * progress), 0.0);
                float bow = clamp(xy.y / max(size.y, 1.0), 0.0, 1.0);
                float fold = size.x * (1.0 - progress) + lean * radius * (0.5 - bow * bow);
                float lipRim = fold + radius;

                if (x > lipRim) {
                    half4 underColor = beneath.eval(xy);
                    float beyond = (x - lipRim) / max(size.x * shadow, 1.0);
                    float castShade = 1.0 - 0.30 * exp(-beyond * beyond * 0.65);
                    return half4(underColor.rgb * castShade, underColor.a);
                }

                if (radius > 0.001 && x >= fold) {
                    float across = clamp((x - fold) / radius, 0.0, 1.0);
                    float angle = PI - asin(across);
                    float lambert = -cos(angle);
                    half4 lipColor = samplePage(fold + radius * angle, xy.y);
                    half3 paperBase = half3(back > 0.5 ? 0.96 : 0.13);
                    half3 bleedLip = mix(paperBase, lipColor.rgb, 0.15);
                    float shade = 0.88 + 0.12 * (rim + (1.0 - rim) * lambert);
                    float reach = (x - fold) / max(size.x * crease, 1.0);
                    float sheen = exp(-reach * reach) * 0.10;
                    return half4(bleedLip * shade + half3(sheen), 1.0);
                }

                float edge = 2.0 * fold - size.x + PI * radius;
                if (x < edge) {
                    return samplePage(x, xy.y);
                }

                half4 backColor = samplePage(2.0 * fold - x + PI * radius, xy.y);
                half3 paperBack = half3(back > 0.5 ? 0.96 : 0.13);
                half3 bleedBack = mix(paperBack, backColor.rgb, 0.15);
                float reach = (fold - x) / max(size.x * crease, 1.0);
                float sheen = exp(-reach * reach) * 0.08;
                return half4(bleedBack + half3(sheen), 1.0);
            }
        """
    }
}
