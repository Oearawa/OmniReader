package com.omnireader.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.FileOutputStream

class CacheLruAndBenchmarkTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun loadCacheLruVectors(): File {
        val candidates = listOf(
            File("../../shared/test-vectors/cache_lru.vectors.json"),
            File("../shared/test-vectors/cache_lru.vectors.json"),
            File("shared/test-vectors/cache_lru.vectors.json"),
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("Could not locate shared/test-vectors/cache_lru.vectors.json")
    }

    @Test
    fun diskCacheLru_matchesAllSharedTestVectors() {
        val root = json.parseToJsonElement(loadCacheLruVectors().readText(Charsets.UTF_8)).jsonObject
        val cases = root["evictionCases"]!!.jsonArray
        assertTrue(cases.size >= 6)

        for (item in cases) {
            val obj = item.jsonObject
            val id = obj["id"]!!.jsonPrimitive.content
            val fs = InMemoryCacheFileSystem()
            val mgr = DiskCacheLruManager(
                maxBytes = obj["maxBytes"]!!.jsonPrimitive.long,
                maxEntries = obj["maxEntries"]!!.jsonPrimitive.int,
                fs = fs,
            )

            for (e in obj["entries"]!!.jsonArray) {
                val eo = e.jsonObject
                mgr.recordEntry(
                    key = eo["key"]!!.jsonPrimitive.content,
                    sizeBytes = eo["sizeBytes"]!!.jsonPrimitive.long,
                    lastAccessedAt = eo["lastAccessedAt"]!!.jsonPrimitive.long,
                )
            }
            for (t in obj["touches"]!!.jsonArray) {
                val to = t.jsonObject
                mgr.touch(to["key"]!!.jsonPrimitive.content, to["timestamp"]!!.jsonPrimitive.long)
            }
            for (p in obj["pinnedKeys"]!!.jsonArray) {
                mgr.pin(p.jsonPrimitive.content)
            }

            val evicted = mgr.evictIfNeeded()
            val expectedEvicted = obj["expectedEvictedKeys"]!!.jsonArray.map { it.jsonPrimitive.content }
            val expectedRemaining = obj["expectedRemainingKeys"]!!.jsonArray.map { it.jsonPrimitive.content }.sorted()

            assertEquals("LRU evicted $id", expectedEvicted, evicted)
            assertEquals("LRU remaining $id", expectedRemaining, mgr.remainingKeys().sorted())
            assertEquals("FS deleted $id", expectedEvicted, fs.deletedKeys)
        }
    }

    @Test
    fun diskCacheLru_clearAllSkipsPinnedEntries() {
        val fs = InMemoryCacheFileSystem()
        val mgr = DiskCacheLruManager(maxBytes = 10_000, maxEntries = 10, fs = fs)
        mgr.recordEntry("reading_book", 500, 100)
        mgr.recordEntry("cached_book_1", 500, 200)
        mgr.recordEntry("cached_book_2", 500, 300)
        mgr.pin("reading_book")

        val cleared = mgr.clearAll(skipPinned = true)
        assertEquals(listOf("cached_book_1", "cached_book_2"), cleared)
        assertEquals(listOf("reading_book"), mgr.remainingKeys())
        assertEquals(500L, mgr.totalBytes())
    }

    @Test
    fun benchmark_largeFilePartialHash_isConstantTimeAndDeterministic() {
        val tmp = File.createTempFile("omni_bench_6mb_", ".txt")
        try {
            val chunk = ByteArray(64 * 1024) { ((it * 31) and 0xFF).toByte() }
            FileOutputStream(tmp).use { out ->
                repeat(96) { out.write(chunk) } // 6 MiB file
            }
            assertEquals(6L * 1024L * 1024L, tmp.length())

            val startNs = System.nanoTime()
            val hash1 = PartialHash.compute(tmp)
            val hash2 = PartialHash.compute(tmp)
            val elapsedMs = (System.nanoTime() - startNs) / 1_000_000L

            assertEquals(64, hash1.length)
            assertEquals(hash1, hash2)
            assertTrue("PartialHash on 6 MiB file should finish well under 2000ms (was ${elapsedMs}ms)", elapsedMs < 2000L)
        } finally {
            tmp.delete()
        }
    }
}
