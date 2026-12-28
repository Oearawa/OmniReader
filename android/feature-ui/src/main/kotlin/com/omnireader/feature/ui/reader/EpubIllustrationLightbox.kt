package com.omnireader.feature.ui.reader

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.engine.reader.txt.PageSpreadSnapshot
import com.omnireader.engine.reader.txt.RenderedImageBlock
import com.omnireader.engine.reader.txt.TypographyConfig
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Bounded 12 MiB LRU scaled bitmap cache for purified-mode EPUB inline illustrations.
 * Never blocks UI draw frames: missing bitmaps schedule async `Dispatchers.IO` downsampled decode.
 */
class EpubIllustrationBitmapCache(
    private val extractedRootProvider: () -> File?,
    maxBytes: Int = DEFAULT_MAX_BYTES,
) {
    companion object {
        const val DEFAULT_MAX_BYTES: Int = 12 * 1024 * 1024
    }

    private val bitmapLru = object : LruCache<String, Bitmap>(maxBytes.coerceAtLeast(1024 * 512)) {
        override fun sizeOf(key: String, value: Bitmap): Int =
            if (value.isRecycled) 1 else value.allocationByteCount.coerceAtLeast(1)
    }
    private val aspectRatioCache = ConcurrentHashMap<String, Float>()
    private val inFlightKeys = Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())

    @Volatile
    var revision: Int = 0
        private set

    private val failedKeys = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()

    fun getAspectRatio(relPath: String): Float? = aspectRatioCache[relPath]

    fun isDecodeFailed(relPath: String, targetWidthPx: Int, targetHeightPx: Int): Boolean =
        failedKeys.contains(makeCacheKey(relPath, targetWidthPx, targetHeightPx))

    fun getCachedBitmap(relPath: String, targetWidthPx: Int, targetHeightPx: Int): Bitmap? {
        val key = makeCacheKey(relPath, targetWidthPx, targetHeightPx)
        val cached = bitmapLru.get(key)
        return if (cached != null && !cached.isRecycled) cached else null
    }

    fun tryMarkInFlight(relPath: String, targetWidthPx: Int, targetHeightPx: Int): Boolean {
        val key = makeCacheKey(relPath, targetWidthPx, targetHeightPx)
        if (failedKeys.contains(key)) return false
        return inFlightKeys.add(key)
    }

    suspend fun decodeAndCache(relPath: String, targetWidthPx: Int, targetHeightPx: Int): Boolean =
        withContext(Dispatchers.IO) {
            val key = makeCacheKey(relPath, targetWidthPx, targetHeightPx)
            try {
                val isDataImage = relPath.startsWith("data:image/", ignoreCase = true)
                val inlineBytes = if (isDataImage) decodeDataUriBytes(relPath) else null
                val file = if (!isDataImage) {
                    val root = extractedRootProvider() ?: run {
                        failedKeys.add(key)
                        return@withContext false
                    }
                    EpubExtractedCache.findExtractedFile(root, relPath)
                } else {
                    null
                }
                if (inlineBytes == null && file == null) {
                    failedKeys.add(key)
                    return@withContext false
                }
                val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                if (inlineBytes != null) {
                    BitmapFactory.decodeByteArray(inlineBytes, 0, inlineBytes.size, boundsOpts)
                } else if (file != null) {
                    BitmapFactory.decodeFile(file.absolutePath, boundsOpts)
                }
                val rawW = boundsOpts.outWidth
                val rawH = boundsOpts.outHeight
                if (rawW <= 0 || rawH <= 0) {
                    failedKeys.add(key)
                    return@withContext false
                }
                val naturalRatio = rawW.toFloat() / rawH.toFloat()
                aspectRatioCache[relPath] = naturalRatio

                val reqW = targetWidthPx.coerceIn(64, 1440)
                val naturalReqH = (reqW / naturalRatio).toInt().coerceIn(64, 1920)
                val reqH = maxOf(targetHeightPx.coerceIn(64, 1920), naturalReqH)
                val lowerPath = relPath.lowercase()
                val needsAlpha = lowerPath.endsWith(".png") ||
                    lowerPath.endsWith(".webp") ||
                    lowerPath.endsWith(".gif") ||
                    lowerPath.startsWith("data:image/png") ||
                    lowerPath.startsWith("data:image/webp") ||
                    lowerPath.startsWith("data:image/gif")
                val decodeOpts = BitmapFactory.Options().apply {
                    inSampleSize = calculateInSampleSize(rawW, rawH, reqW, reqH)
                    inPreferredConfig = if (needsAlpha) Bitmap.Config.ARGB_8888 else Bitmap.Config.RGB_565
                }
                val bmp = if (inlineBytes != null) {
                    BitmapFactory.decodeByteArray(inlineBytes, 0, inlineBytes.size, decodeOpts)
                } else if (file != null) {
                    BitmapFactory.decodeFile(file.absolutePath, decodeOpts)
                } else {
                    null
                }
                if (bmp == null) {
                    failedKeys.add(key)
                    return@withContext false
                }
                failedKeys.remove(key)
                bitmapLru.put(key, bmp)
                revision += 1
                true
            } catch (_: Throwable) {
                failedKeys.add(key)
                false
            } finally {
                inFlightKeys.remove(key)
            }
        }

    fun clear() {
        bitmapLru.evictAll()
        aspectRatioCache.clear()
        inFlightKeys.clear()
        failedKeys.clear()
        revision = 0
    }

    private fun makeCacheKey(relPath: String, w: Int, h: Int): String {
        val wBucket = (w / 16).coerceAtLeast(4) * 16
        val hBucket = (h / 16).coerceAtLeast(4) * 16
        return "$relPath@${wBucket}x$hBucket"
    }

    private fun decodeDataUriBytes(dataUri: String): ByteArray? {
        val marker = ";base64,"
        val idx = dataUri.indexOf(marker, ignoreCase = true)
        if (idx < 0) return null
        val b64 = dataUri.substring(idx + marker.length)
        return runCatching { android.util.Base64.decode(b64, android.util.Base64.DEFAULT) }.getOrNull()
    }

    private fun calculateInSampleSize(rawW: Int, rawH: Int, reqW: Int, reqH: Int): Int {
        var inSampleSize = 1
        if (rawH > reqH || rawW > reqW) {
            val halfH = rawH / 2
            val halfW = rawW / 2
            while ((halfH / inSampleSize) >= reqH && (halfW / inSampleSize) >= reqW) {
                inSampleSize *= 2
            }
        }
        return inSampleSize.coerceAtLeast(1)
    }
}

fun hitTestImageBlockOnSpread(
    snapshot: PageSpreadSnapshot?,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    tapX: Float,
    tapY: Float,
): RenderedImageBlock? {
    if (snapshot == null || viewportWidthPx <= 0f) return null
    val metrics = typography.resolveMetrics(viewportWidthPx)
    snapshot.pages.forEachIndexed { colIdx, page ->
        if (page.images.isEmpty()) return@forEachIndexed
        val originX = if (metrics.columnCount == 2 && colIdx == 1) {
            metrics.rightColX
        } else {
            metrics.leftColX
        }
        val originY = typography.safeTopPx + typography.paddingVerticalPx
        for (img in page.images) {
            val left = originX + img.x
            val top = originY + img.y
            val right = left + img.width
            val bottom = top + img.height
            if (tapX in left..right && tapY in top..bottom) {
                return img
            }
        }
    }
    return null
}

@Composable
fun EpubIllustrationLightbox(
    relPath: String,
    altText: String,
    extractedDir: File?,
    onDismiss: () -> Unit,
) {
    var scale by remember(relPath) { mutableFloatStateOf(1f) }
    var offsetX by remember(relPath) { mutableFloatStateOf(0f) }
    var offsetY by remember(relPath) { mutableFloatStateOf(0f) }
    var previewBitmap by remember(relPath) { mutableStateOf<Bitmap?>(null) }
    var loadFailed by remember(relPath) { mutableStateOf(false) }

    LaunchedEffect(relPath, extractedDir) {
        loadFailed = false
        val loaded = withContext(Dispatchers.IO) {
            val isDataImage = relPath.startsWith("data:image/", ignoreCase = true)
            if (isDataImage) {
                val marker = ";base64,"
                val idx = relPath.indexOf(marker, ignoreCase = true)
                if (idx < 0) return@withContext null
                val bytes = runCatching {
                    android.util.Base64.decode(relPath.substring(idx + marker.length), android.util.Base64.DEFAULT)
                }.getOrNull() ?: return@withContext null
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return@withContext null
                val maxDim = 2048
                var sample = 1
                while ((bounds.outWidth / sample) > maxDim || (bounds.outHeight / sample) > maxDim) {
                    sample *= 2
                }
                val opts = BitmapFactory.Options().apply { inSampleSize = sample }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
            } else {
                val dir = extractedDir ?: return@withContext null
                val file = EpubExtractedCache.findExtractedFile(dir, relPath) ?: return@withContext null
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.absolutePath, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return@withContext null
                val maxDim = 2048
                var sample = 1
                while ((bounds.outWidth / sample) > maxDim || (bounds.outHeight / sample) > maxDim) {
                    sample *= 2
                }
                val opts = BitmapFactory.Options().apply { inSampleSize = sample }
                BitmapFactory.decodeFile(file.absolutePath, opts)
            }
        }
        previewBitmap = loaded
        loadFailed = loaded == null
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xEE0D0E10))
            .pointerInput(relPath) {
                detectTapGestures(
                    onTap = { onDismiss() },
                    onDoubleTap = {
                        if (scale > 1.15f) {
                            scale = 1f
                            offsetX = 0f
                            offsetY = 0f
                        } else {
                            scale = 2.2f
                        }
                    },
                )
            }
            .pointerInput(relPath) {
                detectTransformGestures { _, pan, zoom, _ ->
                    val nextScale = (scale * zoom).coerceIn(1f, 4f)
                    scale = nextScale
                    if (nextScale <= 1.02f) {
                        offsetX = 0f
                        offsetY = 0f
                    } else {
                        val maxShiftX = size.width * (nextScale - 1f) * 0.55f
                        val maxShiftY = size.height * (nextScale - 1f) * 0.55f
                        offsetX = (offsetX + pan.x).coerceIn(-maxShiftX, maxShiftX)
                        offsetY = (offsetY + pan.y).coerceIn(-maxShiftY, maxShiftY)
                    }
                }
            },
    ) {
        val bmp = previewBitmap
        if (bmp != null && !bmp.isRecycled) {
            Image(
                bitmap = bmp.asImageBitmap(),
                contentDescription = altText.ifBlank { "章节插图大图" },
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer(
                        scaleX = scale,
                        scaleY = scale,
                        translationX = offsetX,
                        translationY = offsetY,
                    ),
            )
        } else {
            Text(
                text = if (loadFailed) altText.ifBlank { "插图暂不支持或无法加载" } else "正在加载高清插图…",
                color = Color(0xFFD1D5DB),
                fontSize = 14.sp,
                modifier = Modifier.align(Alignment.Center),
            )
        }

        // Top close & caption bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = altText.ifBlank { relPath.substringAfterLast('/') },
                color = Color(0xFFE5E7EB),
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(end = 12.dp),
            )
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(Color(0x55FFFFFF))
                    .clickable(role = Role.Button, onClick = onDismiss),
                contentAlignment = Alignment.Center,
            ) {
                WeReadLineIcon(
                    name = WeReadIconName.CLOSE,
                    tint = Color.White,
                    size = 18.dp,
                )
            }
        }

        Column(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = 18.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = "${(scale * 100f).roundToInt()}% · 双击缩放 · 轻触关闭",
                color = Color(0xAAFFFFFF),
                fontSize = 11.sp,
            )
        }
    }
}
