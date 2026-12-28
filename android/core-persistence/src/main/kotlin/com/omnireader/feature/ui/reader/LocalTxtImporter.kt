package com.omnireader.feature.ui.reader

import android.content.Context
import android.content.Intent
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import com.omnireader.core.model.PartialHash
import com.omnireader.engine.reader.epub.EpubCfi
import com.omnireader.engine.reader.epub.EpubPackageParser
import com.omnireader.engine.reader.txt.TxtChapterIndexer
import com.omnireader.engine.reader.txt.TxtCharsetDetector
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.net.URLDecoder

sealed class SingleImportResult {
    data class Success(val book: Book) : SingleImportResult()
    data class Unsupported(val displayName: String, val reason: String) : SingleImportResult()
    data class Failed(val displayName: String, val reason: String) : SingleImportResult()
}

data class BatchImportReport(
    val imported: List<Book>,
    val unsupportedNames: List<String>,
    val failedMessages: List<String>,
) {
    fun buildUserMessage(): String {
        val parts = mutableListOf<String>()
        if (imported.isNotEmpty()) {
            parts.add("已导入 ${imported.size} 本书")
        }
        if (unsupportedNames.isNotEmpty()) {
            parts.add("不支持格式（${unsupportedNames.joinToString("、")}），仅支持 TXT/EPUB/PDF")
        }
        if (failedMessages.isNotEmpty()) {
            parts.add("导入失败 ${failedMessages.size} 项：${failedMessages.first()}")
        }
        return if (parts.isEmpty()) "未导入任何书籍" else parts.joinToString("；")
    }
}

/**
 * Imports local TXT / EPUB / PDF documents selected via Android SAF (`OpenMultipleDocuments`)
 * strictly on `Dispatchers.IO`, identifying format via display name + file magic header and
 * copying into app-private `filesDir/books/<safeBookId>.<ext>` for reboot survival.
 */
data class BookImportProgress(
    val currentIndex: Int,
    val totalCount: Int,
    val fileName: String,
    val stage: String,
    val fraction: Float,
)

object LocalTxtImporter {
    private val PDF_MAGIC = byteArrayOf(0x25, 0x50, 0x44, 0x46, 0x2D) // "%PDF-"
    private val ZIP_MAGIC = byteArrayOf(0x50, 0x4B, 0x03, 0x04)       // "PK\u0003\u0004"

    /**
     * Pure JVM-testable format detector combining file magic bytes, extension, and MIME type.
     * Handles OEM file managers that report `.epub` / `.txt` as `application/octet-stream` or `application/zip`.
     */
    fun detectBookFormat(
        displayName: String,
        mimeType: String = "",
        headerBytes: ByteArray = ByteArray(0),
    ): BookFormat? {
        val lowerName = displayName.trim().lowercase()
        val lowerMime = mimeType.trim().lowercase()

        val hasPdfMagic = headerBytes.size >= PDF_MAGIC.size &&
            PDF_MAGIC.indices.all { headerBytes[it] == PDF_MAGIC[it] }
        if (hasPdfMagic || lowerName.endsWith(".pdf") || lowerMime == "application/pdf") {
            return BookFormat.PDF
        }

        val hasZipMagic = headerBytes.size >= ZIP_MAGIC.size &&
            ZIP_MAGIC.indices.all { headerBytes[it] == ZIP_MAGIC[it] }
        if (hasZipMagic && (lowerName.endsWith(".epub") || lowerMime == "application/epub+zip")) {
            return BookFormat.EPUB
        }
        if (lowerName.endsWith(".epub") || lowerMime == "application/epub+zip") {
            return BookFormat.EPUB
        }
        if (
            lowerName.endsWith(".azw3") ||
            lowerName.endsWith(".azw") ||
            lowerMime == "application/vnd.amazon.ebook" ||
            lowerMime == "application/x-mobi8-ebook"
        ) {
            return BookFormat.AZW3
        }
        if (
            lowerName.endsWith(".mobi") ||
            lowerName.endsWith(".prc") ||
            lowerMime == "application/x-mobipocket-ebook"
        ) {
            return BookFormat.MOBI
        }
        if (
            lowerName.endsWith(".fb2") ||
            lowerName.endsWith(".fb2.zip") ||
            lowerMime == "application/x-fictionbook+xml" ||
            lowerMime == "application/x-zip-compressed-fb2"
        ) {
            return BookFormat.FB2
        }

        if (lowerName.endsWith(".txt") || lowerMime == "text/plain") {
            return BookFormat.TXT
        }

        return null
    }

    fun safeBookFileStem(bookId: String): String =
        bookId.replace(Regex("[^A-Za-z0-9._-]"), "_")

    fun extensionForFormat(format: BookFormat): String = when (format) {
        BookFormat.PDF -> "pdf"
        BookFormat.EPUB -> "epub"
        BookFormat.MOBI -> "mobi"
        BookFormat.AZW3 -> "azw3"
        BookFormat.FB2 -> "fb2"
        BookFormat.TXT, BookFormat.WEB -> "txt"
    }

    /**
     * Pure JVM-testable managed import from a staged or existing local file into `booksDir/<safeBookId>.<ext>`.
     */
    suspend fun importFromFile(
        sourceFile: File,
        displayName: String,
        mimeType: String = "",
        booksDir: File,
        pdfPageCounter: (File) -> Int = { 1 },
    ): SingleImportResult = withContext(Dispatchers.IO) {
        if (!sourceFile.isFile) {
            return@withContext SingleImportResult.Failed(displayName, "文件不存在或不可读")
        }
        val header = ByteArray(8)
        val headerLen = runCatching {
            sourceFile.inputStream().use { it.read(header) }
        }.getOrDefault(0).coerceAtLeast(0)
        val detectedFormat = detectBookFormat(displayName, mimeType, header.copyOf(headerLen))
            ?: return@withContext SingleImportResult.Unsupported(displayName, "仅支持 TXT、EPUB、MOBI、AZW3、FB2、PDF 格式")

        booksDir.mkdirs()
        val partialHash = PartialHash.compute(sourceFile)
        val bookId = "local:$partialHash"
        val ext = extensionForFormat(detectedFormat)
        val managedFile = File(booksDir, "${safeBookFileStem(bookId)}.$ext")
        if (sourceFile.absoluteFile != managedFile.absoluteFile) {
            sourceFile.inputStream().use { input ->
                FileOutputStream(managedFile).use { output ->
                    input.copyTo(output, bufferSize = 65536)
                }
            }
        }

        val book = buildBookModel(
            managedFile = managedFile,
            displayName = displayName,
            format = detectedFormat,
            partialHash = partialHash,
            coversDir = File(booksDir.parentFile ?: booksDir, "covers"),
            pdfPageCounter = pdfPageCounter,
        )
        SingleImportResult.Success(book)
    }

    suspend fun importFromUri(context: Context, uri: Uri): Book {
        return when (val result = importSingleUri(context, uri)) {
            is SingleImportResult.Success -> result.book
            is SingleImportResult.Unsupported -> error("${result.displayName}：${result.reason}")
            is SingleImportResult.Failed -> error("${result.displayName}：${result.reason}")
        }
    }

    suspend fun importMultipleFromUris(
        context: Context,
        uris: List<Uri>,
        onProgress: ((BookImportProgress) -> Unit)? = null,
    ): BatchImportReport =
        withContext(Dispatchers.IO) {
            val imported = mutableListOf<Book>()
            val unsupported = mutableListOf<String>()
            val failed = mutableListOf<String>()
            val total = uris.size.coerceAtLeast(1)

            uris.forEachIndexed { index, uri ->
                val itemNumber = index + 1
                val emitItemProgress: (String, String, Float) -> Unit = { name, stage, itemFraction ->
                    val overall = ((index.toFloat() + itemFraction.coerceIn(0f, 1f)) / total.toFloat())
                        .coerceIn(0f, 1f)
                    onProgress?.invoke(
                        BookImportProgress(
                            currentIndex = itemNumber,
                            totalCount = total,
                            fileName = name,
                            stage = stage,
                            fraction = overall,
                        ),
                    )
                }
                when (val res = importSingleUri(context, uri, emitItemProgress)) {
                    is SingleImportResult.Success -> imported.add(res.book)
                    is SingleImportResult.Unsupported -> unsupported.add(res.displayName)
                    is SingleImportResult.Failed -> failed.add("${res.displayName}(${res.reason})")
                }
            }
            BatchImportReport(
                imported = imported,
                unsupportedNames = unsupported,
                failedMessages = failed,
            )
        }

    private suspend fun importSingleUri(
        context: Context,
        uri: Uri,
        onItemProgress: ((fileName: String, stage: String, itemFraction: Float) -> Unit)? = null,
    ): SingleImportResult =
        withContext(Dispatchers.IO) {
            // Best-effort persistable SAF permission; never fail import if OEM document provider rejects it.
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }

            val displayName = queryDisplayName(context, uri)
                ?.takeIf { it.isNotBlank() }
                ?: "imported_${System.currentTimeMillis()}"
            val expectedBytes = queryFileSize(context, uri)
            onItemProgress?.invoke(displayName, "正在读取文件…", 0.04f)
            val mimeType = runCatching { context.contentResolver.getType(uri).orEmpty() }.getOrDefault("")
            val booksDir = File(context.filesDir, "books").apply { mkdirs() }
            val tempFile = File(booksDir, ".staging_${System.nanoTime()}.tmp")

            try {
                val header = ByteArray(8)
                var headerCaptured = 0
                var copiedBytes = 0L
                var lastProgressEmitMs = 0L
                val stream = context.contentResolver.openInputStream(uri)
                    ?: return@withContext SingleImportResult.Failed(displayName, "无法打开文件流")

                stream.use { input ->
                    FileOutputStream(tempFile).use { output ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            if (headerCaptured < header.size) {
                                val toCopy = minOf(read, header.size - headerCaptured)
                                System.arraycopy(buffer, 0, header, headerCaptured, toCopy)
                                headerCaptured += toCopy
                            }
                            output.write(buffer, 0, read)
                            copiedBytes += read
                            if (onItemProgress != null) {
                                val now = System.currentTimeMillis()
                                if (now - lastProgressEmitMs >= 32L) {
                                    lastProgressEmitMs = now
                                    val copyRatio = if (expectedBytes > 0L) {
                                        (copiedBytes.toFloat() / expectedBytes.toFloat()).coerceIn(0f, 1f)
                                    } else {
                                        (1f - 1f / (1f + copiedBytes.toFloat() / (2f * 1024f * 1024f))).coerceIn(0f, 0.9f)
                                    }
                                    onItemProgress(displayName, "正在复制文件…", 0.05f + copyRatio * 0.65f)
                                }
                            }
                        }
                    }
                }

                onItemProgress?.invoke(displayName, "正在识别格式与元数据…", 0.78f)
                val format = detectBookFormat(displayName, mimeType, header.copyOf(headerCaptured))
                if (format == null) {
                    tempFile.delete()
                    onItemProgress?.invoke(displayName, "跳过不支持的格式", 1f)
                    return@withContext SingleImportResult.Unsupported(displayName, "仅支持 TXT、EPUB、PDF 格式")
                }

                val partialHash = PartialHash.compute(tempFile)
                val bookId = "local:$partialHash"
                val ext = extensionForFormat(format)
                val destFile = File(booksDir, "${safeBookFileStem(bookId)}.$ext")
                if (destFile.exists()) {
                    destFile.delete()
                }
                if (!tempFile.renameTo(destFile)) {
                    tempFile.inputStream().use { input ->
                        FileOutputStream(destFile).use { output ->
                            input.copyTo(output, bufferSize = 65536)
                        }
                    }
                    tempFile.delete()
                }

                onItemProgress?.invoke(displayName, "正在解析目录与封面…", 0.90f)
                val book = buildBookModel(
                    managedFile = destFile,
                    displayName = displayName,
                    format = format,
                    partialHash = partialHash,
                    coversDir = File(context.filesDir, "covers"),
                    pdfPageCounter = ::countAndroidPdfPages,
                )
                onItemProgress?.invoke(displayName, "导入完成", 1f)
                SingleImportResult.Success(book)
            } catch (t: Throwable) {
                tempFile.delete()
                SingleImportResult.Failed(displayName, t.message ?: t.javaClass.simpleName)
            }
        }

    private fun countAndroidPdfPages(file: File): Int =
        runCatching {
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer -> renderer.pageCount.coerceAtLeast(1) }
            }
        }.getOrDefault(1)

    private suspend fun buildBookModel(
        managedFile: File,
        displayName: String,
        format: BookFormat,
        partialHash: String,
        coversDir: File,
        pdfPageCounter: (File) -> Int,
    ): Book {
        val now = System.currentTimeMillis()
        val cleanTitle = if (displayName.lowercase().endsWith(".fb2.zip") && displayName.length > 8) {
            displayName.substring(0, displayName.length - 8)
        } else {
            displayName.substringBeforeLast('.').ifBlank { displayName }
        }
        return when (format) {
            BookFormat.EPUB -> {
                val bookId = "local:$partialHash"
                val pkg = runCatching { EpubPackageParser.parseFromZipFile(managedFile) }.getOrNull()
                val coverPath = EpubCoverCache.extractAndCacheCoverToDir(coversDir, bookId, managedFile)
                val firstSpineId = pkg?.spine?.firstOrNull()?.idref
                val firstTitle = pkg?.toc?.firstOrNull()?.title ?: "第 1 章"
                Book(
                    bookId = bookId,
                    format = BookFormat.EPUB,
                    title = pkg?.title?.ifBlank { cleanTitle } ?: cleanTitle,
                    author = pkg?.author?.ifBlank { "本地 EPUB" } ?: "本地 EPUB",
                    coverUri = coverPath,
                    sourceType = BookOriginType.LOCAL,
                    localPath = managedFile.absolutePath,
                    fileSize = managedFile.length(),
                    partialHash = partialHash,
                    totalChapters = (pkg?.spine?.size ?: 1).coerceAtLeast(1),
                    addedAt = now,
                    lastReadAt = now,
                    progressRatio = 0.0,
                    currentLocator = Locator(
                        format = BookFormat.EPUB,
                        progressRatio = 0.0,
                        chapterIndex = 0,
                        chapterTitle = firstTitle,
                        epubCfi = EpubCfi.build(0, listOf(4, 2), 0, firstSpineId),
                    ),
                )
            }

            BookFormat.MOBI, BookFormat.AZW3, BookFormat.FB2 -> {
                val bookId = "local:$partialHash"
                val coverPath = EpubCoverCache.extractAndCacheCoverForBook(coversDir, bookId, format, managedFile)
                Book(
                    bookId = bookId,
                    format = format,
                    title = cleanTitle,
                    author = "本地 ${format.name}",
                    coverUri = coverPath,
                    sourceType = BookOriginType.LOCAL,
                    localPath = managedFile.absolutePath,
                    fileSize = managedFile.length(),
                    partialHash = partialHash,
                    totalChapters = 1,
                    addedAt = now,
                    lastReadAt = now,
                    progressRatio = 0.0,
                    currentLocator = Locator(
                        format = format,
                        progressRatio = 0.0,
                        chapterIndex = 0,
                        chapterTitle = "第 1 章",
                        epubCfi = EpubCfi.build(0, listOf(4, 2), 0, null),
                    ),
                )
            }

            BookFormat.PDF -> {
                val bookId = "local:$partialHash"
                val totalPages = pdfPageCounter(managedFile).coerceAtLeast(1)
                val coverPath = EpubCoverCache.extractAndCacheCoverForBook(coversDir, bookId, format, managedFile)
                Book(
                    bookId = bookId,
                    format = BookFormat.PDF,
                    title = cleanTitle,
                    author = "本地 PDF",
                    coverUri = coverPath,
                    sourceType = BookOriginType.LOCAL,
                    localPath = managedFile.absolutePath,
                    fileSize = managedFile.length(),
                    partialHash = partialHash,
                    totalChapters = totalPages,
                    addedAt = now,
                    lastReadAt = now,
                    progressRatio = 0.0,
                    currentLocator = Locator(
                        format = BookFormat.PDF,
                        progressRatio = 0.0,
                        pageIndex = 0,
                        scrollYRatio = 0.0,
                    ),
                )
            }

            BookFormat.TXT, BookFormat.WEB -> {
                val detected = TxtCharsetDetector.detect(managedFile)
                val chapters = TxtChapterIndexer.indexFile(managedFile, detected)
                Book(
                    bookId = "local:$partialHash",
                    format = BookFormat.TXT,
                    title = cleanTitle,
                    author = "本地导入",
                    sourceType = BookOriginType.LOCAL,
                    localPath = managedFile.absolutePath,
                    fileSize = managedFile.length(),
                    partialHash = partialHash,
                    charset = detected.name,
                    totalChapters = chapters.size.coerceAtLeast(1),
                    addedAt = now,
                    lastReadAt = now,
                    progressRatio = 0.0,
                    currentLocator = Locator(
                        format = BookFormat.TXT,
                        progressRatio = 0.0,
                        chapterIndex = 0,
                        chapterTitle = chapters.firstOrNull()?.title,
                        charOffset = 0,
                    ),
                )
            }
        }
    }

    private fun queryFileSize(context: Context, uri: Uri): Long {
        runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (idx >= 0 && !cursor.isNull(idx)) {
                        val size = cursor.getLong(idx)
                        if (size > 0L) return size
                    }
                }
            }
        }
        return -1L
    }

    private fun queryDisplayName(context: Context, uri: Uri): String? {
        runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        }
        val seg = uri.lastPathSegment ?: return null
        val decoded = runCatching { URLDecoder.decode(seg, "UTF-8") }.getOrDefault(seg)
        return decoded.substringAfterLast('/').substringAfterLast(':')
    }
}
