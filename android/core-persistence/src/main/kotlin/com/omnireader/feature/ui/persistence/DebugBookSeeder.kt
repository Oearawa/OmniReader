package com.omnireader.feature.ui.persistence

import android.content.Context
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.PartialHash
import com.omnireader.engine.reader.epub.EpubCfi
import com.omnireader.engine.reader.epub.EpubPackageParser
import com.omnireader.engine.reader.txt.TxtChapterIndexer
import com.omnireader.engine.reader.txt.TxtCharsetDetector
import com.omnireader.feature.ui.reader.EpubCoverCache
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import java.io.File
import java.io.InputStream

data class DebugEpubMetadata(
    val title: String,
    val author: String,
    val totalChapters: Int,
    val firstChapterTitle: String,
    val firstSpineId: String?,
    val coverUri: String?,
)

data class DebugTxtMetadata(
    val charset: String,
    val totalChapters: Int,
    val firstChapterTitle: String,
)

interface DebugBookAssetSource {
    fun listDebugEpubs(): List<String>
    fun openDebugEpub(fileName: String): InputStream
}

interface DebugBookStoreAdapter {
    suspend fun listBooks(): List<Book>
    suspend fun upsertBook(book: Book, isManagedCopy: Boolean)
}

enum class DebugSeedStatus {
    DISABLED,
    ALREADY_SEEDED,
    NO_ASSETS,
    SEEDED,
}

data class DebugSeedResult(
    val status: DebugSeedStatus,
    val seededBooks: List<Book> = emptyList(),
)

object DebugBookSeeder {
    const val DEBUG_BOOKS_DIR = "debug_books"
    const val SEEDED_MARKER_NAME = ".seeded"
    const val SEEDED_FILES_MARKER_NAME = "seeded_files.json"

    private fun loadSeededFileNames(targetDir: File): MutableSet<String> {
        val perFileMarker = File(targetDir, SEEDED_FILES_MARKER_NAME)
        if (perFileMarker.exists()) {
            val parsed = runCatching {
                OmniJson.instance.decodeFromString(
                    ListSerializer(String.serializer()),
                    perFileMarker.readText(),
                )
            }.getOrNull()
            if (parsed != null) {
                return parsed.toMutableSet()
            }
        }
        val legacyMarker = File(targetDir, SEEDED_MARKER_NAME)
        if (legacyMarker.exists()) {
            return mutableSetOf("dragon_raja.epub")
        }
        return mutableSetOf()
    }

    private fun saveSeededFileNames(targetDir: File, seededFiles: Set<String>) {
        val perFileMarker = File(targetDir, SEEDED_FILES_MARKER_NAME)
        val encoded = OmniJson.instance.encodeToString(
            ListSerializer(String.serializer()),
            seededFiles.sorted(),
        )
        perFileMarker.writeText(encoded)
    }

    suspend fun seedIfNeeded(
        isDebugBuild: Boolean = true,
        filesDir: File,
        assetSource: DebugBookAssetSource,
        storeAdapter: DebugBookStoreAdapter,
        metadataExtractor: suspend (File, String) -> DebugEpubMetadata,
        txtMetadataExtractor: suspend (File) -> DebugTxtMetadata = { txtFile ->
            val detected = TxtCharsetDetector.detect(txtFile)
            val chapters = TxtChapterIndexer.indexFile(txtFile, detected)
            DebugTxtMetadata(
                charset = detected.name,
                totalChapters = chapters.size.coerceAtLeast(1),
                firstChapterTitle = chapters.firstOrNull()?.title ?: "第 1 章",
            )
        },
        nowMs: Long = System.currentTimeMillis(),
    ): DebugSeedResult = withContext(Dispatchers.IO) {
        val targetDir = File(filesDir, DEBUG_BOOKS_DIR)
        val candidateNames = runCatching { assetSource.listDebugEpubs() }
            .getOrDefault(emptyList())
            .filter {
                it.endsWith(".epub", ignoreCase = true) ||
                    it.endsWith(".txt", ignoreCase = true)
            }
            .sorted()
        if (candidateNames.isEmpty()) {
            return@withContext DebugSeedResult(DebugSeedStatus.NO_ASSETS)
        }

        val seededFiles = loadSeededFileNames(targetDir)
        val pendingNames = candidateNames.filterNot { seededFiles.contains(it) }
        if (pendingNames.isEmpty()) {
            return@withContext DebugSeedResult(DebugSeedStatus.ALREADY_SEEDED)
        }

        targetDir.mkdirs()
        val existingBooks = storeAdapter.listBooks()
        val existingHashes = existingBooks.mapNotNull { it.partialHash }.toHashSet()
        val seeded = mutableListOf<Book>()

        for (fileName in pendingNames) {
            val destFile = File(targetDir, fileName)
            try {
                assetSource.openDebugEpub(fileName).use { input ->
                    destFile.outputStream().use { output ->
                        input.copyTo(output)
                    }
                }
            } catch (_: Throwable) {
                destFile.delete()
                continue
            }

            val partialHash = PartialHash.compute(destFile)
            seededFiles.add(fileName)
            if (existingHashes.contains(partialHash)) {
                destFile.delete()
                continue
            }

            val bookId = "local:$partialHash"
            val fallbackTitle = fileName.substringBeforeLast('.').ifBlank { fileName }
            val book = if (fileName.endsWith(".txt", ignoreCase = true)) {
                val txtMeta = txtMetadataExtractor(destFile)
                Book(
                    bookId = bookId,
                    format = BookFormat.TXT,
                    title = fallbackTitle,
                    author = "本地导入",
                    sourceType = BookOriginType.LOCAL,
                    localPath = destFile.absolutePath,
                    fileSize = destFile.length(),
                    partialHash = partialHash,
                    charset = txtMeta.charset.ifBlank { "UTF-8" },
                    totalChapters = txtMeta.totalChapters.coerceAtLeast(1),
                    addedAt = nowMs,
                    lastReadAt = nowMs,
                    progressRatio = 0.0,
                    currentLocator = Locator(
                        format = BookFormat.TXT,
                        progressRatio = 0.0,
                        chapterIndex = 0,
                        chapterTitle = txtMeta.firstChapterTitle.ifBlank { "第 1 章" },
                        charOffset = 0,
                    ),
                )
            } else {
                val meta = metadataExtractor(destFile, bookId)
                Book(
                    bookId = bookId,
                    format = BookFormat.EPUB,
                    title = meta.title.ifBlank { fallbackTitle },
                    author = meta.author.ifBlank { "本地 EPUB" },
                    coverUri = meta.coverUri,
                    sourceType = BookOriginType.LOCAL,
                    localPath = destFile.absolutePath,
                    fileSize = destFile.length(),
                    partialHash = partialHash,
                    totalChapters = meta.totalChapters.coerceAtLeast(1),
                    addedAt = nowMs,
                    lastReadAt = nowMs,
                    progressRatio = 0.0,
                    currentLocator = Locator(
                        format = BookFormat.EPUB,
                        progressRatio = 0.0,
                        chapterIndex = 0,
                        chapterTitle = meta.firstChapterTitle.ifBlank { "第 1 章" },
                        epubCfi = EpubCfi.build(0, listOf(4, 2), 0, meta.firstSpineId),
                    ),
                )
            }
            storeAdapter.upsertBook(book, true)
            existingHashes.add(partialHash)
            seeded.add(book)
        }

        saveSeededFileNames(targetDir, seededFiles)
        DebugSeedResult(
            status = if (seeded.isNotEmpty()) DebugSeedStatus.SEEDED else DebugSeedStatus.ALREADY_SEEDED,
            seededBooks = seeded,
        )
    }

    suspend fun seedFromContext(
        context: Context,
        isDebugBuild: Boolean = true,
        persistenceCoordinator: AppStatePersistenceCoordinator,
    ): DebugSeedResult {
        val appContext = context.applicationContext
        val coversDir = File(appContext.filesDir, "covers")
        val assetSource = object : DebugBookAssetSource {
            override fun listDebugEpubs(): List<String> =
                appContext.assets.list(DEBUG_BOOKS_DIR)?.toList().orEmpty()

            override fun openDebugEpub(fileName: String): InputStream =
                appContext.assets.open("$DEBUG_BOOKS_DIR/$fileName")
        }
        val storeAdapter = object : DebugBookStoreAdapter {
            override suspend fun listBooks(): List<Book> =
                persistenceCoordinator.hydrateColdStart().books

            override suspend fun upsertBook(book: Book, isManagedCopy: Boolean) {
                persistenceCoordinator.upsertBook(book, isManagedCopy)
            }
        }
        return seedIfNeeded(
            isDebugBuild = isDebugBuild,
            filesDir = appContext.filesDir,
            assetSource = assetSource,
            storeAdapter = storeAdapter,
            metadataExtractor = { epubFile, bookId ->
                val pkg = runCatching { EpubPackageParser.parseFromZipFile(epubFile) }.getOrNull()
                val coverPath = runCatching {
                    EpubCoverCache.extractAndCacheCoverToDir(coversDir, bookId, epubFile)
                }.getOrNull()
                DebugEpubMetadata(
                    title = pkg?.title.orEmpty(),
                    author = pkg?.author.orEmpty(),
                    totalChapters = (pkg?.spine?.size ?: 1).coerceAtLeast(1),
                    firstChapterTitle = pkg?.toc?.firstOrNull()?.title ?: "第 1 章",
                    firstSpineId = pkg?.spine?.firstOrNull()?.idref,
                    coverUri = coverPath,
                )
            },
        )
    }
}
