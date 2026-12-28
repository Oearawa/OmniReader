package com.omnireader.feature.ui.reader

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.util.LruCache
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.omnireader.core.model.BookFormat
import com.omnireader.engine.reader.epub.EpubPackageParser
import com.omnireader.engine.reader.epub.ReflowableBookUnpacker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipFile
import kotlin.math.max

/**
 * Extracts real EPUB cover artwork on `Dispatchers.IO`, scales to `<= 320x440`,
 * persists under `filesDir/covers/<safeBookId>.jpg`, and serves decoded bitmaps from a small LRU cache.
 */
object EpubCoverCache {
    private const val MAX_COVER_WIDTH = 320
    private const val MAX_COVER_HEIGHT = 440
    private const val JPEG_QUALITY = 86
    private const val MAX_REMOTE_COVER_BYTES = 4 * 1024 * 1024
    private const val REMOTE_CONNECT_TIMEOUT_MS = 6_000
    private const val REMOTE_READ_TIMEOUT_MS = 6_000

    private val memoryCache = object : LruCache<String, ImageBitmap>(18 * 1024) {
        override fun sizeOf(key: String, value: ImageBitmap): Int =
            max(1, (value.width * value.height * 4) / 1024)
    }

    private fun normalizeCoverKey(coverPath: String?): String? {
        val trimmed = coverPath?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return if (trimmed.startsWith("file://", ignoreCase = true)) {
            trimmed.removePrefix("file://").removePrefix("FILE://")
        } else {
            trimmed
        }
    }

    fun peekCoverBitmap(coverPath: String?): ImageBitmap? {
        val key = normalizeCoverKey(coverPath) ?: return null
        return memoryCache.get(key)
    }

    fun safeBookStem(bookId: String): String =
        bookId.replace(Regex("[^A-Za-z0-9._-]"), "_")

    fun coverFileForBook(coversDir: File, bookId: String): File =
        File(coversDir, "${safeBookStem(bookId)}.jpg")

    fun evictAndDeleteCover(coversDir: File, bookId: String) {
        val targetFile = coverFileForBook(coversDir, bookId)
        memoryCache.remove(targetFile.absolutePath)
        runCatching {
            if (targetFile.exists()) targetFile.delete()
            val tmpFile = File(coversDir, "${safeBookStem(bookId)}.tmp.jpg")
            if (tmpFile.exists()) tmpFile.delete()
        }
    }

    suspend fun extractAndCacheCover(
        context: Context,
        bookId: String,
        epubPath: String,
    ): String? = extractAndCacheCoverToDir(
        coversDir = File(context.filesDir, "covers"),
        bookId = bookId,
        epubFile = File(epubPath),
    )

    suspend fun extractAndCacheCoverForBook(
        coversDir: File,
        bookId: String,
        format: BookFormat,
        bookFile: File,
    ): String? = when (format) {
        BookFormat.EPUB -> extractAndCacheCoverToDir(coversDir, bookId, bookFile)
        BookFormat.PDF -> extractAndCachePdfCoverToDir(coversDir, bookId, bookFile)
        BookFormat.MOBI, BookFormat.AZW3 -> extractAndCacheReflowableCoverToDir(coversDir, bookId, bookFile, isFb2 = false)
        BookFormat.FB2 -> extractAndCacheReflowableCoverToDir(coversDir, bookId, bookFile, isFb2 = true)
        BookFormat.TXT, BookFormat.WEB -> null
    }

    suspend fun extractAndCacheCoverToDir(
        coversDir: File,
        bookId: String,
        epubFile: File,
    ): String? = withContext(Dispatchers.IO) {
        val targetFile = coverFileForBook(coversDir, bookId)
        if (targetFile.isFile && targetFile.length() > 0L) {
            return@withContext targetFile.absolutePath
        }
        if (!epubFile.isFile) {
            return@withContext null
        }
        runCatching {
            coversDir.mkdirs()
            val pkg = EpubPackageParser.parseFromZipFile(epubFile)
            val coverHref = pkg.coverHref?.takeIf { it.isNotBlank() } ?: return@withContext null
            val rawBytes = ZipFile(epubFile).use { zf ->
                val entry = EpubPackageParser.findZipEntry(zf, coverHref) ?: return@withContext null
                zf.getInputStream(entry).use { it.readBytes() }
            }
            saveDecodedCoverBytes(coversDir, bookId, targetFile, rawBytes)
        }.getOrNull()
    }

    private suspend fun extractAndCacheReflowableCoverToDir(
        coversDir: File,
        bookId: String,
        bookFile: File,
        isFb2: Boolean,
    ): String? = withContext(Dispatchers.IO) {
        val targetFile = coverFileForBook(coversDir, bookId)
        if (targetFile.isFile && targetFile.length() > 0L) {
            return@withContext targetFile.absolutePath
        }
        if (!bookFile.isFile) {
            return@withContext null
        }
        runCatching {
            coversDir.mkdirs()
            val archive = if (isFb2) {
                ReflowableBookUnpacker.parseFb2Xml(
                    ReflowableBookUnpacker.readFb2XmlText(bookFile),
                    bookFile.nameWithoutExtension,
                )
            } else {
                ReflowableBookUnpacker.parseMobiBytes(
                    bookFile.readBytes(),
                    bookFile.nameWithoutExtension,
                )
            }
            val coverName = archive.coverImageFileName
            val coverImg = (if (coverName != null) {
                archive.images.firstOrNull { it.fileName == coverName }
            } else {
                null
            }) ?: archive.images.firstOrNull() ?: return@withContext null
            saveDecodedCoverBytes(coversDir, bookId, targetFile, coverImg.bytes)
        }.getOrNull()
    }

    private suspend fun extractAndCachePdfCoverToDir(
        coversDir: File,
        bookId: String,
        pdfFile: File,
    ): String? = withContext(Dispatchers.IO) {
        val targetFile = coverFileForBook(coversDir, bookId)
        if (targetFile.isFile && targetFile.length() > 0L) {
            return@withContext targetFile.absolutePath
        }
        if (!pdfFile.isFile) {
            return@withContext null
        }
        runCatching {
            coversDir.mkdirs()
            ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer ->
                    if (renderer.pageCount <= 0) return@withContext null
                    renderer.openPage(0).use { page ->
                        val srcW = page.width.coerceAtLeast(1)
                        val srcH = page.height.coerceAtLeast(1)
                        val scale = minOf(
                            MAX_COVER_WIDTH.toFloat() / srcW,
                            MAX_COVER_HEIGHT.toFloat() / srcH,
                            1.5f,
                        )
                        val dstW = (srcW * scale).toInt().coerceAtLeast(1)
                        val dstH = (srcH * scale).toInt().coerceAtLeast(1)
                        val bmp = Bitmap.createBitmap(dstW, dstH, Bitmap.Config.ARGB_8888)
                        Canvas(bmp).drawColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        saveBitmapAsJpeg(coversDir, bookId, targetFile, bmp)
                    }
                }
            }
        }.getOrNull()
    }

    private fun saveDecodedCoverBytes(
        coversDir: File,
        bookId: String,
        targetFile: File,
        rawBytes: ByteArray,
    ): String? {
        if (rawBytes.isEmpty()) return null
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, boundsOpts)
        if (boundsOpts.outWidth <= 0 || boundsOpts.outHeight <= 0) {
            return null
        }

        var inSample = 1
        while (
            (boundsOpts.outWidth / inSample) > MAX_COVER_WIDTH * 2 ||
            (boundsOpts.outHeight / inSample) > MAX_COVER_HEIGHT * 2
        ) {
            inSample *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = inSample
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        val decoded = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decodeOpts)
            ?: return null

        val finalBitmap = try {
            val scale = minOf(
                MAX_COVER_WIDTH.toFloat() / decoded.width.coerceAtLeast(1),
                MAX_COVER_HEIGHT.toFloat() / decoded.height.coerceAtLeast(1),
                1.0f,
            )
            if (scale < 0.98f) {
                val dstW = (decoded.width * scale).toInt().coerceAtLeast(1)
                val dstH = (decoded.height * scale).toInt().coerceAtLeast(1)
                Bitmap.createScaledBitmap(decoded, dstW, dstH, true).also {
                    if (it !== decoded) decoded.recycle()
                }
            } else {
                decoded
            }
        } catch (t: Throwable) {
            decoded
        }
        return saveBitmapAsJpeg(coversDir, bookId, targetFile, finalBitmap)
    }

    private fun saveBitmapAsJpeg(
        coversDir: File,
        bookId: String,
        targetFile: File,
        bitmap: Bitmap,
    ): String? {
        val tmpFile = File(coversDir, "${safeBookStem(bookId)}.tmp.jpg")
        try {
            FileOutputStream(tmpFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
            }
            if (targetFile.exists()) targetFile.delete()
            if (!tmpFile.renameTo(targetFile)) {
                tmpFile.copyTo(targetFile, overwrite = true)
                tmpFile.delete()
            }
        } finally {
            bitmap.recycle()
        }
        return if (targetFile.isFile && targetFile.length() > 0L) targetFile.absolutePath else null
    }

    suspend fun loadCoverBitmap(coverPath: String?): ImageBitmap? {
        val key = normalizeCoverKey(coverPath) ?: return null
        memoryCache.get(key)?.let { return it }
        return withContext(Dispatchers.IO) {
            runCatching {
                val isRemote = key.startsWith("http://", ignoreCase = true) ||
                    key.startsWith("https://", ignoreCase = true)
                val bmp = if (isRemote) {
                    val conn = (URL(key).openConnection() as? HttpURLConnection) ?: return@runCatching null
                    try {
                        conn.connectTimeout = REMOTE_CONNECT_TIMEOUT_MS
                        conn.readTimeout = REMOTE_READ_TIMEOUT_MS
                        conn.instanceFollowRedirects = true
                        conn.setRequestProperty("User-Agent", "OmniReader/1.0")
                        if (conn.responseCode !in 200..299) return@runCatching null
                        val buf = ByteArrayOutputStream()
                        val chunk = ByteArray(8192)
                        conn.inputStream.use { input ->
                            while (true) {
                                val n = input.read(chunk)
                                if (n <= 0) break
                                if (buf.size() + n > MAX_REMOTE_COVER_BYTES) return@runCatching null
                                buf.write(chunk, 0, n)
                            }
                        }
                        val bytes = buf.toByteArray()
                        if (bytes.isEmpty()) return@runCatching null
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                        val decodeOpts = BitmapFactory.Options().apply {
                            var sample = 1
                            while ((bounds.outWidth / sample) > 960 || (bounds.outHeight / sample) > 1440) {
                                sample *= 2
                            }
                            inSampleSize = sample
                        }
                        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
                    } finally {
                        conn.disconnect()
                    }
                } else {
                    val file = File(key)
                    if (!file.isFile || file.length() <= 0L) return@runCatching null
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(file.absolutePath, bounds)
                    val decodeOpts = BitmapFactory.Options().apply {
                        var sample = 1
                        while ((bounds.outWidth / sample) > 960 || (bounds.outHeight / sample) > 1440) {
                            sample *= 2
                        }
                        inSampleSize = sample
                    }
                    BitmapFactory.decodeFile(file.absolutePath, decodeOpts)
                } ?: return@runCatching null
                val img = bmp.asImageBitmap()
                memoryCache.put(key, img)
                img
            }.getOrNull()
        }
    }
}
