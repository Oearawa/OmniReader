package com.omnireader.engine.reader

import com.omnireader.engine.reader.txt.TxtChapterIndexer
import com.omnireader.engine.reader.txt.TxtCharsetDetector
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.BufferedWriter
import java.io.File
import java.io.FileOutputStream
import java.io.OutputStreamWriter

class LargeTxtBenchmarkTest {
    @Test
    fun benchmark_streamingChapterSplit_5MbFile_500Chapters() = runBlocking {
        val tmp = File.createTempFile("omni_large_txt_", ".txt")
        try {
            val paragraph = "萧炎抬头望向乌坦城夜空中的星辰，心中默念三年之约，斗气大陆风云再起。".repeat(8) + "\n"
            BufferedWriter(OutputStreamWriter(FileOutputStream(tmp), Charsets.UTF_8)).use { w ->
                for (i in 1..500) {
                    w.write("第${i}章 试炼之路\n")
                    repeat(12) { w.write(paragraph) }
                }
            }
            assertTrue("Expected synthetic TXT > 4 MiB, got ${tmp.length()}", tmp.length() > 4 * 1024 * 1024)

            val startNs = System.nanoTime()
            val detected = TxtCharsetDetector.detect(tmp)
            val chapters = TxtChapterIndexer.indexFile(tmp, detected)
            val elapsedMs = (System.nanoTime() - startNs) / 1_000_000L

            assertEquals(500, chapters.size)
            assertEquals("第1章 试炼之路", chapters.first().title)
            assertEquals("第500章 试炼之路", chapters.last().title)
            assertTrue("Streaming split of ~5 MiB TXT should finish under 5000ms (was ${elapsedMs}ms)", elapsedMs < 5000L)
        } finally {
            tmp.delete()
        }
    }
}
