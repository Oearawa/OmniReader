package com.omnireader.feature.ui.persistence

import android.content.Context
import com.omnireader.core.model.BookFileCleanupHandler
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderSettingsStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File
import java.io.FileOutputStream

private val TolerantSettingsJson: Json = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
    explicitNulls = false
}

/**
 * Atomic JSON file-backed [ReaderSettingsStore] running strictly on [Dispatchers.IO].
 */
class AtomicFileReaderSettingsStore(
    private val settingsFile: File,
) : ReaderSettingsStore {
    private val ioMutex = Mutex()

    override suspend fun loadSettings(): ReaderSettings = ioMutex.withLock {
        withContext(Dispatchers.IO) {
            if (!settingsFile.exists()) return@withContext ReaderSettings()
            runCatching {
                val raw = settingsFile.readText(Charsets.UTF_8)
                TolerantSettingsJson.decodeFromString<ReaderSettings>(raw).clamped()
            }.getOrDefault(ReaderSettings())
        }
    }

    override suspend fun saveSettings(settings: ReaderSettings) = ioMutex.withLock {
        withContext(Dispatchers.IO) {
            val clamped = settings.clamped()
            val encoded = TolerantSettingsJson.encodeToString(clamped).toByteArray(Charsets.UTF_8)
            settingsFile.parentFile?.mkdirs()
            val tmpFile = File(settingsFile.parentFile, "${settingsFile.name}.${System.nanoTime()}.tmp")
            FileOutputStream(tmpFile).use { fos ->
                fos.write(encoded)
                fos.fd.sync()
            }
            if (!tmpFile.renameTo(settingsFile)) {
                FileOutputStream(settingsFile).use { fos ->
                    fos.write(encoded)
                    fos.fd.sync()
                }
                tmpFile.delete()
            }
        }
    }
}

/**
 * Android sandbox file & cache cleanup handler invoked during cascading book deletion.
 */
class AndroidBookFileCleanupHandler(
    private val appContext: Context,
) : BookFileCleanupHandler {
    override suspend fun cleanupBookFiles(bookId: String, localPath: String?, isManagedCopy: Boolean) =
        withContext(Dispatchers.IO) {
            if (isManagedCopy && !localPath.isNullOrBlank()) {
                runCatching { File(localPath).delete() }
            }
            val safeId = com.omnireader.feature.ui.reader.EpubCoverCache.safeBookStem(bookId)
            com.omnireader.feature.ui.reader.EpubCoverCache.evictAndDeleteCover(
                coversDir = File(appContext.filesDir, "covers"),
                bookId = bookId,
            )
            val epubCacheDir = File(File(appContext.cacheDir, "epub_cache"), safeId)
            if (epubCacheDir.exists()) {
                runCatching { epubCacheDir.deleteRecursively() }
            }
            val onlineDirName = bookId.replace(Regex("[^A-Za-z0-9._-]"), "_")
            val onlineCacheDir = File(File(appContext.filesDir, "online_cache"), onlineDirName)
            if (onlineCacheDir.exists()) {
                runCatching { onlineCacheDir.deleteRecursively() }
            }
            if (safeId != onlineDirName) {
                val legacyOnlineDir = File(File(appContext.filesDir, "online_cache"), safeId)
                if (legacyOnlineDir.exists()) {
                    runCatching { legacyOnlineDir.deleteRecursively() }
                }
            }
        }
}
