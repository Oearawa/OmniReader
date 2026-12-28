package com.omnireader.core.model

import kotlinx.serialization.Serializable
import java.io.File

@Serializable
data class CachePolicy(
    val schemaVersion: Int = 1,
    val epubExtractMaxBytes: Long = 256L * 1024L * 1024L,
    val epubExtractMaxEntries: Int = 20,
    val chapterCacheMaxBytes: Long = 128L * 1024L * 1024L,
    val chapterCacheMaxEntries: Int = 5000,
)

@Serializable
data class CacheEntry(
    val key: String,
    val sizeBytes: Long,
    val lastAccessedAt: Long,
)

interface CacheFileSystemAdapter {
    fun deleteEntry(key: String): Boolean
}

class InMemoryCacheFileSystem : CacheFileSystemAdapter {
    val deletedKeys = mutableListOf<String>()
    override fun deleteEntry(key: String): Boolean {
        deletedKeys.add(key)
        return true
    }
}

class JavaDirCacheFileSystem(
    private val rootDir: File,
) : CacheFileSystemAdapter {
    override fun deleteEntry(key: String): Boolean {
        val safeName = key.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val target = File(rootDir, safeName)
        return if (target.exists()) target.deleteRecursively() else false
    }
}

/**
 * Deterministic LRU cache quota manager aligned with `shared/test-vectors/cache_lru.vectors.json`.
 * Supports `pin`/`unpin` so actively open books are never evicted even when oldest.
 */
class DiskCacheLruManager(
    private val maxBytes: Long,
    private val maxEntries: Int,
    private val fs: CacheFileSystemAdapter = InMemoryCacheFileSystem(),
) {
    private val entries = linkedMapOf<String, CacheEntry>()
    private val pinnedKeys = mutableSetOf<String>()

    fun recordEntry(key: String, sizeBytes: Long, lastAccessedAt: Long = System.currentTimeMillis()) {
        entries[key] = CacheEntry(key, sizeBytes.coerceAtLeast(0L), lastAccessedAt)
    }

    fun touch(key: String, timestamp: Long = System.currentTimeMillis()) {
        val existing = entries[key] ?: return
        entries[key] = existing.copy(lastAccessedAt = timestamp)
    }

    fun pin(key: String) {
        pinnedKeys.add(key)
    }

    fun unpin(key: String) {
        pinnedKeys.remove(key)
    }

    fun isPinned(key: String): Boolean = key in pinnedKeys

    fun totalBytes(): Long = entries.values.sumOf { it.sizeBytes }

    fun entryCount(): Int = entries.size

    fun remainingKeys(): List<String> = entries.keys.toList()

    fun evictIfNeeded(): List<String> {
        var total = totalBytes()
        var count = entries.size
        if (total <= maxBytes && count <= maxEntries) return emptyList()

        val candidates = entries.values
            .filter { it.key !in pinnedKeys }
            .sortedWith(compareBy<CacheEntry> { it.lastAccessedAt }.thenBy { it.key })

        val evicted = mutableListOf<String>()
        for (cand in candidates) {
            if (total <= maxBytes && count <= maxEntries) break
            fs.deleteEntry(cand.key)
            entries.remove(cand.key)
            evicted.add(cand.key)
            total -= cand.sizeBytes
            count -= 1
        }
        return evicted
    }

    fun clearAll(skipPinned: Boolean = true): List<String> {
        val toRemove = entries.keys.filter { !skipPinned || it !in pinnedKeys }
        val evicted = mutableListOf<String>()
        for (k in toRemove) {
            fs.deleteEntry(k)
            entries.remove(k)
            evicted.add(k)
        }
        return evicted
    }
}
