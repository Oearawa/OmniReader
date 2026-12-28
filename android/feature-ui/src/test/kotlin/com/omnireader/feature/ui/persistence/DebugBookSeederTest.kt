package com.omnireader.feature.ui.persistence

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.nio.file.Files

class DebugBookSeederTest {
    private class InMemoryStoreAdapter : DebugBookStoreAdapter {
        val books = mutableListOf<Book>()
        override suspend fun listBooks(): List<Book> = books.toList()
        override suspend fun upsertBook(book: Book, isManagedCopy: Boolean) {
            books.removeAll { it.bookId == book.bookId }
            books.add(book)
        }
    }

    private fun fakeExtractor(): (File, String) -> DebugEpubMetadata = { _, _ ->
        DebugEpubMetadata(
            title = "龙族",
            author = "江南",
            totalChapters = 10,
            firstChapterTitle = "楔子",
            firstSpineId = "ch0",
            coverUri = "/tmp/cover.jpg",
        )
    }

    @Test
    fun missingAssets_skipsSilentlyWithoutMarker() = runBlocking {
        val tempDir = Files.createTempDirectory("omni_seed_empty").toFile()
        try {
            val store = InMemoryStoreAdapter()
            val assets = object : DebugBookAssetSource {
                override fun listDebugEpubs(): List<String> = emptyList()
                override fun openDebugEpub(fileName: String): InputStream = error("unexpected")
            }
            val result = DebugBookSeeder.seedIfNeeded(
                isDebugBuild = true,
                filesDir = tempDir,
                assetSource = assets,
                storeAdapter = store,
                metadataExtractor = fakeExtractor(),
            )
            assertEquals(DebugSeedStatus.NO_ASSETS, result.status)
            assertTrue(store.books.isEmpty())
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun seedsEpubAndTxt_andDeletedSingleBookDoesNotReseed() = runBlocking {
        val tempDir = Files.createTempDirectory("omni_seed_both").toFile()
        try {
            val store = InMemoryStoreAdapter()
            val payloads = mapOf(
                "dragon_raja.epub" to "PK\u0003\u0004fake-epub-content".toByteArray(),
                "omni_debug_log.txt" to "第1章 启动\n\n[LOG-001] hello\n".toByteArray(),
            )
            val assets = object : DebugBookAssetSource {
                override fun listDebugEpubs(): List<String> = payloads.keys.toList()
                override fun openDebugEpub(fileName: String): InputStream =
                    ByteArrayInputStream(payloads.getValue(fileName))
            }

            // 1. First launch seeds both EPUB and TXT regardless of isDebugBuild
            val first = DebugBookSeeder.seedIfNeeded(
                isDebugBuild = false,
                filesDir = tempDir,
                assetSource = assets,
                storeAdapter = store,
                metadataExtractor = fakeExtractor(),
            )
            assertEquals(DebugSeedStatus.SEEDED, first.status)
            assertEquals(2, first.seededBooks.size)
            assertEquals(2, store.books.size)
            assertTrue(store.books.any { it.format == BookFormat.EPUB && it.title == "龙族" })
            assertTrue(store.books.any { it.format == BookFormat.TXT && it.title == "omni_debug_log" })

            // 2. Second launch does not duplicate
            val second = DebugBookSeeder.seedIfNeeded(
                isDebugBuild = false,
                filesDir = tempDir,
                assetSource = assets,
                storeAdapter = store,
                metadataExtractor = fakeExtractor(),
            )
            assertEquals(DebugSeedStatus.ALREADY_SEEDED, second.status)
            assertEquals(2, store.books.size)

            // 3. User deletes TXT book -> third launch does NOT resurrect it
            store.books.removeAll { it.format == BookFormat.TXT }
            val third = DebugBookSeeder.seedIfNeeded(
                isDebugBuild = false,
                filesDir = tempDir,
                assetSource = assets,
                storeAdapter = store,
                metadataExtractor = fakeExtractor(),
            )
            assertEquals(DebugSeedStatus.ALREADY_SEEDED, third.status)
            assertEquals(1, store.books.size)
            assertEquals(BookFormat.EPUB, store.books.first().format)
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun upgradeWithLegacySeededMarker_seedsNewlyAddedTxtWithoutResurrectingEpub() = runBlocking {
        val tempDir = Files.createTempDirectory("omni_seed_upgrade").toFile()
        try {
            val targetDir = File(tempDir, DebugBookSeeder.DEBUG_BOOKS_DIR).apply { mkdirs() }
            File(targetDir, DebugBookSeeder.SEEDED_MARKER_NAME).writeText("seeded=1000\n")

            val store = InMemoryStoreAdapter()
            val payloads = mapOf(
                "dragon_raja.epub" to "PK\u0003\u0004fake-epub-content".toByteArray(),
                "omni_debug_log.txt" to "第1章 升级测试\n\n[LOG-001] test\n".toByteArray(),
            )
            val assets = object : DebugBookAssetSource {
                override fun listDebugEpubs(): List<String> = payloads.keys.toList()
                override fun openDebugEpub(fileName: String): InputStream =
                    ByteArrayInputStream(payloads.getValue(fileName))
            }

            val upgraded = DebugBookSeeder.seedIfNeeded(
                isDebugBuild = false,
                filesDir = tempDir,
                assetSource = assets,
                storeAdapter = store,
                metadataExtractor = fakeExtractor(),
            )
            assertEquals(DebugSeedStatus.SEEDED, upgraded.status)
            assertEquals(1, upgraded.seededBooks.size)
            assertEquals(BookFormat.TXT, upgraded.seededBooks.first().format)
            assertEquals("omni_debug_log", upgraded.seededBooks.first().title)
        } finally {
            tempDir.deleteRecursively()
        }
    }
}
