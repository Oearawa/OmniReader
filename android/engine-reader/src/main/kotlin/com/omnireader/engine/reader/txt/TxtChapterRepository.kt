package com.omnireader.engine.reader.txt

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.io.RandomAccessFile

/**
 * On-demand TXT chapter decoder with an LRU cache and background prefetch of adjacent chapters (N-1 / N+1).
 * All file I/O runs strictly on [Dispatchers.IO].
 */
class TxtChapterRepository(
    private val file: File,
    val detectedCharset: DetectedCharset,
    val chapters: List<ChapterIndex>,
    private val cacheCapacity: Int = 5,
) {
    private val cacheMutex = Mutex()
    private val lruCache = object : LinkedHashMap<Int, String>(cacheCapacity + 1, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Int, String>?): Boolean =
            size > cacheCapacity
    }
    private val prefetchExceptionHandler = CoroutineExceptionHandler { _, _ -> }
    private val prefetchScope = CoroutineScope(SupervisorJob() + Dispatchers.IO + prefetchExceptionHandler)

    suspend fun loadChapter(chapterIndex: Int, prefetchAdjacent: Boolean = true): String {
        require(chapterIndex in chapters.indices) {
            "Chapter index $chapterIndex out of bounds (0..${chapters.lastIndex})"
        }
        val cached = cacheMutex.withLock { lruCache[chapterIndex] }
        val text = cached ?: readAndCache(chapterIndex)

        if (prefetchAdjacent) {
            if (chapterIndex - 1 in chapters.indices) {
                prefetchScope.launch {
                    try {
                        readAndCache(chapterIndex - 1)
                    } catch (ce: CancellationException) {
                        throw ce
                    } catch (_: Throwable) {
                        // Ignore background prefetch I/O errors
                    }
                }
            }
            if (chapterIndex + 1 in chapters.indices) {
                prefetchScope.launch {
                    try {
                        readAndCache(chapterIndex + 1)
                    } catch (ce: CancellationException) {
                        throw ce
                    } catch (_: Throwable) {
                        // Ignore background prefetch I/O errors
                    }
                }
            }
        }
        return text
    }

    /**
     * Reads a chapter directly without inserting into the active reading LRU cache
     * (used by full-book search so searching does not evict adjacent reading chapters).
     */
    suspend fun readChapterWithoutCaching(chapterIndex: Int): String {
        require(chapterIndex in chapters.indices) {
            "Chapter index $chapterIndex out of bounds (0..${chapters.lastIndex})"
        }
        cacheMutex.withLock { lruCache[chapterIndex] }?.let { return it }
        return decodeChapterSlice(chapterIndex)
    }

    suspend fun isCached(chapterIndex: Int): Boolean =
        cacheMutex.withLock { lruCache.containsKey(chapterIndex) }

    fun close() {
        prefetchScope.cancel()
        lruCache.clear()
    }

    private suspend fun readAndCache(chapterIndex: Int): String {
        val existing = cacheMutex.withLock { lruCache[chapterIndex] }
        if (existing != null) return existing

        val decoded = decodeChapterSlice(chapterIndex)
        cacheMutex.withLock {
            lruCache[chapterIndex] = decoded
        }
        return decoded
    }

    private suspend fun decodeChapterSlice(chapterIndex: Int): String {
        val idx = chapters[chapterIndex]
        return withContext(Dispatchers.IO) {
            val length = (idx.endByteOffset - idx.startByteOffset).toInt().coerceAtLeast(0)
            val bytes = ByteArray(length)
            if (length > 0) {
                RandomAccessFile(file, "r").use { raf ->
                    raf.seek(idx.startByteOffset)
                    raf.readFully(bytes)
                }
            }
            TxtChapterIndexer.normalizeNewlines(String(bytes, detectedCharset.charset))
        }
    }
}
