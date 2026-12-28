package com.omnireader.feature.ui.reader

import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.ReadingJumpPoint
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class Wave1CoreReaderCapabilitiesTest {

    @Test
    fun jumpBackStackPushesDedupsBoundsAndPops() {
        var stack = emptyList<ReadingJumpPoint>()
        stack = ReaderUxHelpers.pushJumpPoint(
            stack,
            ReadingJumpPoint(chapterIndex = 2, chapterTitle = "第三章 夜雨", charOffset = 120, progressRatio = 0.2, reason = "目录", timestampMs = 1000L),
        )
        assertEquals(1, stack.size)
        stack = ReaderUxHelpers.pushJumpPoint(
            stack,
            ReadingJumpPoint(chapterIndex = 2, chapterTitle = "第三章 夜雨", charOffset = 120, progressRatio = 0.2, reason = "搜索", timestampMs = 2000L),
        )
        assertEquals(1, stack.size)

        for (i in 0 until 25) {
            stack = ReaderUxHelpers.pushJumpPoint(
                stack,
                ReadingJumpPoint(chapterIndex = i + 5, chapterTitle = "第${i + 6}章", charOffset = i * 10, progressRatio = 0.5, reason = "目录", timestampMs = 3000L + i),
                maxDepth = 10,
            )
        }
        assertEquals(10, stack.size)

        val label = ReaderUxHelpers.formatJumpBackLabel(stack.last())
        assertTrue(label.startsWith("返回「"))

        val popped = ReaderUxHelpers.popJumpPoint(stack)
        assertNotNull(popped.point)
        assertEquals(9, popped.remaining.size)

        val emptyPop = ReaderUxHelpers.popJumpPoint(emptyList())
        assertNull(emptyPop.point)
        assertTrue(emptyPop.remaining.isEmpty())
    }

    @Test
    fun lookupParsersExpandedOfflineDictAndLruCacheWork() = runBlocking {
        val dictJson = """[{"word":"solitude","phonetic":"/ˈsɒl.ɪ.tjuːd/","meanings":[{"partOfSpeech":"noun","definitions":[{"definition":"The state of being alone."}]}]}]"""
        val dictRes = parseEnglishDictionaryApiJson(dictJson, "solitude", "")
        assertNotNull(dictRes)
        assertEquals("online", dictRes?.source)
        assertTrue(dictRes?.summary.orEmpty().contains("alone"))

        val wikiJson = """{"type":"standard","description":"成语","extract":"沧海桑田比喻世事变化很大。"}"""
        val wikiRes = parseZhWikipediaSummaryJson(wikiJson, "沧海桑田", "")
        assertNotNull(wikiRes)
        assertEquals("online", wikiRes?.source)
        assertEquals(2, wikiRes?.definitions?.size)

        var fetchCount = 0
        val service = ReaderLookupService(
            onlineTransport = LookupHttpTransport { query ->
                fetchCount += 1
                LookupResult(
                    rawQuery = query,
                    normalizedQuery = query,
                    source = "online",
                    summary = "释义:$query",
                    definitions = listOf(LookupDefinition("释义", "在线释义")),
                    externalUrl = "",
                )
            },
            maxCacheEntries = 2,
        )
        val first = service.lookup("ephemeral", preferOnline = true)
        val second = service.lookup("ephemeral", preferOnline = true)
        assertEquals("online", first.source)
        assertEquals("online", second.source)
        assertEquals(1, fetchCount)

        val offlineHit = service.lookup("沧海桑田", preferOnline = false)
        assertEquals("offline", offlineHit.source)
        assertTrue(offlineHit.summary.contains("大海变成农田"))
    }

    @Test
    fun wordSelectionAdjustAndSentenceParagraphExpandWork() {
        val chapterText = "第一段第一句。第一段第二句，含有一个词。\n第二段开始。第二段结束！"
        val base = LongPressedParagraphTarget(
            chapterIndex = 0,
            chapterTitle = "第一章",
            startCharOffset = 15,
            endCharOffset = 18,
            quoteText = chapterText.substring(15, 18),
        )
        val widened = adjustSelectionRange(base, chapterText, startDelta = -1, endDelta = 1)
        assertEquals(14, widened.startCharOffset)
        assertEquals(19, widened.endCharOffset)
        assertEquals(chapterText.substring(14, 19), widened.quoteText)

        val sentence = expandSelectionToSentence(base, chapterText)
        assertTrue(sentence.quoteText.contains("第一段第二句"))
        assertTrue(!sentence.quoteText.contains("第二段开始"))

        val paragraph = expandSelectionToParagraph(base, chapterText)
        assertEquals("第一段第一句。第一段第二句，含有一个词。", paragraph.quoteText)

        val est = estimateCharOffsetInLine("你好世界", tapX = 45f, lineLeft = 0f, lineWidth = 80f)
        assertTrue(est in 1..3)
    }
}
