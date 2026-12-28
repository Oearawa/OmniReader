package com.omnireader.engine.reader.txt

import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.charset.Charset

class TxtCharsetAndChapterTest {

    private val vectorJson = Json { ignoreUnknownKeys = true }

    private fun resolveSharedDir(): File {
        val candidates = listOf(File("../../shared"), File("../shared"), File("shared"))
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Unable to locate shared directory from cwd=${File("").absolutePath}")
    }

    @Serializable
    private data class ExpectedChapter(
        val index: Int,
        val title: String,
        val startsWith: String,
    )

    @Serializable
    private data class ChapterSplitCase(
        val id: String,
        val rawText: String,
        val fallbackChunkCharsOverride: Int? = null,
        val expectedNormalizedNewlines: Boolean = true,
        val expectedChapters: List<ExpectedChapter>,
    )

    @Serializable
    private data class ChapterSplitVectorFile(
        val cases: List<ChapterSplitCase>,
    )

    @Test
    fun charsetDetector_detectsUtf8BomUtf8NoBomUtf16AndGb18030() {
        val sampleText = "第一章 陨落的天才\n萧炎看着测验魔石碑上面闪亮的五个大字。"

        // UTF-8 without BOM
        val utf8Bytes = sampleText.toByteArray(Charsets.UTF_8)
        val detUtf8 = TxtCharsetDetector.detect(utf8Bytes)
        assertEquals("UTF-8", detUtf8.name)
        assertEquals(0, detUtf8.bomLength)

        // UTF-8 with BOM
        val utf8BomBytes = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + utf8Bytes
        val detUtf8Bom = TxtCharsetDetector.detect(utf8BomBytes)
        assertEquals("UTF-8", detUtf8Bom.name)
        assertEquals(3, detUtf8Bom.bomLength)

        // UTF-16LE with BOM
        val utf16LeBytes = byteArrayOf(0xFF.toByte(), 0xFE.toByte()) + sampleText.toByteArray(Charsets.UTF_16LE)
        val detUtf16Le = TxtCharsetDetector.detect(utf16LeBytes)
        assertEquals("UTF-16LE", detUtf16Le.name)
        assertEquals(2, detUtf16Le.bomLength)

        // UTF-16BE with BOM
        val utf16BeBytes = byteArrayOf(0xFE.toByte(), 0xFF.toByte()) + sampleText.toByteArray(Charsets.UTF_16BE)
        val detUtf16Be = TxtCharsetDetector.detect(utf16BeBytes)
        assertEquals("UTF-16BE", detUtf16Be.name)
        assertEquals(2, detUtf16Be.bomLength)

        // GB18030
        val gbBytes = sampleText.toByteArray(Charset.forName("GB18030"))
        val detGb = TxtCharsetDetector.detect(gbBytes)
        assertEquals("GB18030", detGb.name)
        assertEquals(0, detGb.bomLength)
    }

    @Test
    fun chapterIndexer_matchesAllSharedChapterSplitVectors() {
        val shared = resolveSharedDir()
        val rulesFile = File(shared, "contracts/txt_chapter_rules.json")
        val rules = TxtChapterRules.fromJson(rulesFile.readText(Charsets.UTF_8))

        val vectorsFile = File(shared, "test-vectors/txt_chapter_split.vectors.json")
        val vectors = vectorJson.decodeFromString<ChapterSplitVectorFile>(vectorsFile.readText(Charsets.UTF_8))
        assertTrue("Expected >= 6 chapter split vector cases", vectors.cases.size >= 6)

        for (c in vectors.cases) {
            val actual = TxtChapterIndexer.splitText(c.rawText, rules, c.fallbackChunkCharsOverride)
            assertEquals("${c.id}: chapter count mismatch", c.expectedChapters.size, actual.size)
            for (i in c.expectedChapters.indices) {
                val exp = c.expectedChapters[i]
                val act = actual[i]
                assertEquals("${c.id}[$i]: index mismatch", exp.index, act.index)
                assertEquals("${c.id}[$i]: title mismatch", exp.title, act.title)
                assertTrue(
                    "${c.id}[$i]: expected content to start with '${exp.startsWith}', got '${act.content}'",
                    act.content.startsWith(exp.startsWith),
                )
                if (c.expectedNormalizedNewlines) {
                    assertFalse("${c.id}[$i]: unnormalized CR found", act.content.contains('\r'))
                }
            }
        }
    }

    @Test
    fun streamingIndexFile_andLruRepository_workForGb18030AndUtf8Bom() = runBlocking {
        val rawText = buildString {
            append("前言 简介\r\n这是简介内容。\r\n")
            append("第一章 初入江湖\r\n少年背负长剑踏上旅途。\r\n")
            append("第二章 客栈风云\r\n夜雨潇潇，客栈中暗流涌动。\r\n")
            append("第三章 剑气如虹\r\n一剑光寒十九州。\r\n")
        }

        // Test GB18030 file streaming & LRU preload
        val gbFile = File.createTempFile("omnireader_gb_", ".txt")
        try {
            gbFile.writeBytes(rawText.toByteArray(Charset.forName("GB18030")))
            val detected = TxtCharsetDetector.detect(gbFile)
            assertEquals("GB18030", detected.name)

            val chapters = TxtChapterIndexer.indexFile(gbFile, detected)
            assertEquals(4, chapters.size)
            assertEquals("前言 简介", chapters[0].title)
            assertEquals("第一章 初入江湖", chapters[1].title)
            assertEquals("第二章 客栈风云", chapters[2].title)
            assertEquals("第三章 剑气如虹", chapters[3].title)

            val repo = TxtChapterRepository(gbFile, detected, chapters, cacheCapacity = 5)
            try {
                val ch1 = repo.loadChapter(1, prefetchAdjacent = true)
                assertTrue(ch1.startsWith("第一章 初入江湖\n少年背负长剑"))
                assertFalse(ch1.contains('\r'))

                // Wait briefly for background N-1 / N+1 prefetch
                delay(150)
                assertTrue("Expected N-1 (chapter 0) to be prefetched", repo.isCached(0))
                assertTrue("Expected N+1 (chapter 2) to be prefetched", repo.isCached(2))
            } finally {
                repo.close()
            }
        } finally {
            gbFile.delete()
        }

        // Test UTF-8 with BOM streaming
        val utf8BomFile = File.createTempFile("omnireader_utf8bom_", ".txt")
        try {
            val bom = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte())
            utf8BomFile.writeBytes(bom + rawText.toByteArray(Charsets.UTF_8))
            val detected = TxtCharsetDetector.detect(utf8BomFile)
            assertEquals("UTF-8", detected.name)
            assertEquals(3, detected.bomLength)

            val chapters = TxtChapterIndexer.indexFile(utf8BomFile, detected)
            assertEquals(4, chapters.size)
            assertEquals(3L, chapters[0].startByteOffset)
        } finally {
            utf8BomFile.delete()
        }
    }

    @Test
    fun p1b_midSampleDetectionAfterAsciiPrefix_andManualCharsetOverride() = runBlocking {
        // 70KB pure ASCII preface followed by GB18030 Chinese chapters
        val asciiHeader = "Preface line in ASCII.\n".repeat(3200).toByteArray(Charsets.US_ASCII)
        assertTrue(asciiHeader.size > 65536)
        val gbBody = "\n第1章 风起云涌\n这是中文测试正文内容。\n".toByteArray(Charset.forName("GB18030"))
        val mixedFile = File.createTempFile("omnireader_mid_gb_", ".txt")
        try {
            mixedFile.writeBytes(asciiHeader + gbBody)
            val detected = TxtCharsetDetector.detect(mixedFile)
            assertEquals("GB18030", detected.name)
        } finally {
            mixedFile.delete()
        }

        // Manual charset resolution & reloadWithCharset override
        assertEquals("Big5", TxtCharsetDetector.resolveCharsetByName("Big5")?.name)
        assertEquals("UTF-16LE", TxtCharsetDetector.resolveCharsetByName("UTF-16LE")?.name)
        assertEquals(null, TxtCharsetDetector.resolveCharsetByName("AUTO"))

        val gbEngineFile = File.createTempFile("omnireader_reload_", ".txt")
        try {
            gbEngineFile.writeBytes("第1章 初章\n中文测试正文".toByteArray(Charset.forName("GB18030")))
            val book = com.omnireader.core.model.Book(
                bookId = "local:charset_test",
                format = com.omnireader.core.model.BookFormat.TXT,
                title = "编码测试",
                author = "测试",
                sourceType = com.omnireader.core.model.BookOriginType.LOCAL,
                localPath = gbEngineFile.absolutePath,
                charset = "UTF-8",
                totalChapters = 1,
                addedAt = 1L,
                lastReadAt = 1L,
                progressRatio = 0.0,
            )
            val engine = TxtReaderEngine()
            engine.open(book, initialLocator = null)
            assertEquals("UTF-8", engine.state.value.detectedCharsetName)

            engine.reloadWithCharset("GB18030")
            assertEquals("GB18030", engine.state.value.detectedCharsetName)
            assertTrue(engine.state.value.currentChapterText.contains("中文测试正文"))
            engine.close()
        } finally {
            gbEngineFile.delete()
        }
    }
}
