package com.omnireader.feature.ui.persistence

import android.content.Context
import android.net.Uri
import com.omnireader.core.model.BackupArchiveCodec
import com.omnireader.core.model.BackupFontMetadata
import com.omnireader.core.model.BackupRestoreSummary
import com.omnireader.core.model.LocalBackupManifest
import com.omnireader.core.model.LocalPersistenceStore
import com.omnireader.core.model.PartialHash
import com.omnireader.core.model.validateBackupEntryPath
import com.omnireader.feature.ui.reader.AndroidCustomFontManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

data class BackupPreviewCounts(
    val books: Int,
    val groups: Int,
    val annotations: Int,
    val sessions: Int,
    val fonts: Int,
    val highlights: Int = 0,
)

class LocalBackupManager(
    context: Context,
    private val store: LocalPersistenceStore,
    private val fontManager: AndroidCustomFontManager,
) {
    private val appContext = context.applicationContext

    fun defaultBackupFileName(nowMs: Long = System.currentTimeMillis()): String {
        val fmt = SimpleDateFormat("yyyyMMdd_HHmm", Locale.US)
        return "OmniReader_Backup_${fmt.format(Date(nowMs))}.zip"
    }

    suspend fun collectPreviewCounts(): BackupPreviewCounts = withContext(Dispatchers.IO) {
        val books = store.books.getAllBooks()
        val groups = store.bookGroups.listActiveGroups()
        var annCount = 0
        var highlightCount = 0
        for (b in books) {
            val bms = store.bookmarks.listActiveByBookId(b.bookId).size
            val hls = store.highlightNotes.listActiveByBookId(b.bookId).size
            annCount += bms + hls
            highlightCount += hls
        }
        val sessions = store.readingStats.listAllSessions()
        val fonts = fontManager.listFonts()
        BackupPreviewCounts(
            books = books.size,
            groups = groups.size,
            annotations = annCount,
            sessions = sessions.size,
            fonts = fonts.size,
            highlights = highlightCount,
        )
    }

    suspend fun exportBackupToUri(targetUri: Uri): LocalBackupManifest = withContext(Dispatchers.IO) {
        val books = store.books.getAllBooks()
        val partialHashes = linkedMapOf<String, String>()
        for (b in books) {
            val path = b.localPath
            if (!path.isNullOrBlank()) {
                val f = File(path)
                if (f.isFile) {
                    runCatching { partialHashes[b.bookId] = PartialHash.compute(f) }
                }
            }
        }

        val customFonts = fontManager.listFonts()
        val fontMetas = mutableListOf<BackupFontMetadata>()
        val fontBytesByPath = linkedMapOf<String, ByteArray>()
        for (cf in customFonts) {
            val file = File(cf.filePath)
            if (!file.isFile) continue
            val ext = cf.format.lowercase(Locale.US).takeIf { it == "ttf" || it == "otf" } ?: "ttf"
            val archivePath = "fonts/${cf.fontId}.$ext"
            if (!validateBackupEntryPath(archivePath)) continue
            val bytes = runCatching { file.readBytes() }.getOrNull() ?: continue
            fontBytesByPath[archivePath] = bytes
            fontMetas.add(
                BackupFontMetadata(
                    fontId = cf.fontId,
                    displayName = cf.displayName,
                    format = ext,
                    fileSizeBytes = bytes.size.toLong(),
                    importedAt = cf.importedAt,
                    archivePath = archivePath,
                ),
            )
        }

        val bundle = BackupArchiveCodec.buildBackupBundle(
            store = store,
            partialHashesByBookId = partialHashes,
            customFonts = fontMetas,
            platform = "ANDROID",
        )
        val entries = BackupArchiveCodec.encodeBackupEntries(bundle, fontBytesByPath)
        val outStream = appContext.contentResolver.openOutputStream(targetUri)
            ?: error("无法写入目标备份文件")
        outStream.use { rawOut ->
            ZipOutputStream(rawOut).use { zos ->
                for ((name, bytes) in entries) {
                    val entry = ZipEntry(name)
                    zos.putNextEntry(entry)
                    zos.write(bytes)
                    zos.closeEntry()
                }
            }
        }
        bundle.manifest
    }

    suspend fun importBackupFromUri(sourceUri: Uri): BackupRestoreSummary = withContext(Dispatchers.IO) {
        val maxEntries = 128
        val maxEntryBytes = 32L * 1024L * 1024L
        val maxTotalBytes = 256L * 1024L * 1024L
        val entries = linkedMapOf<String, ByteArray>()
        val inStream = appContext.contentResolver.openInputStream(sourceUri)
            ?: error("无法读取所选备份文件")
        inStream.use { rawIn ->
            ZipInputStream(rawIn).use { zis ->
                val buffer = ByteArray(16384)
                var totalBytes = 0L
                var entry = zis.nextEntry
                while (entry != null) {
                    if (!entry.isDirectory) {
                        val name = entry.name
                        require(validateBackupEntryPath(name)) { "检测到非法备份条目路径：$name" }
                        require(entries.size < maxEntries) { "备份条目数量超过安全上限" }
                        val baos = ByteArrayOutputStream()
                        var entryBytes = 0L
                        var read = zis.read(buffer)
                        while (read > 0) {
                            entryBytes += read
                            totalBytes += read
                            require(entryBytes <= maxEntryBytes) { "备份单文件体积超限：$name" }
                            require(totalBytes <= maxTotalBytes) { "备份总解压体积超过安全上限" }
                            baos.write(buffer, 0, read)
                            read = zis.read(buffer)
                        }
                        entries[name] = baos.toByteArray()
                    }
                    zis.closeEntry()
                    entry = zis.nextEntry
                }
            }
        }

        val decoded = BackupArchiveCodec.decodeAndValidateBackupEntries(entries)
        val localBooks = store.books.getAllBooks()
        val localHashes = linkedMapOf<String, String>()
        for (b in localBooks) {
            val path = b.localPath
            if (!path.isNullOrBlank()) {
                val f = File(path)
                if (f.isFile) {
                    runCatching { localHashes[b.bookId] = PartialHash.compute(f) }
                }
            }
        }

        BackupArchiveCodec.restoreBackupIntoStore(
            store = store,
            decoded = decoded,
            localPartialHashesByBookId = localHashes,
            isLocalFileValid = { p -> !p.isNullOrBlank() && File(p).isFile },
            onRestoreFont = { meta, bytes ->
                fontManager.restoreFontBytes(
                    fontId = meta.fontId,
                    displayName = meta.displayName.ifBlank { meta.fontId },
                    format = meta.format,
                    importedAt = meta.importedAt,
                    bytes = bytes,
                ) != null
            },
        )
    }
}
