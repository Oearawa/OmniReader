package com.omnireader.feature.ui.reader

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.EpubFootnoteAndLinkResolver
import com.omnireader.core.model.applyBookMetadataEdit
import com.omnireader.core.model.validateCustomChapterRegex
import com.omnireader.engine.reader.txt.TxtChapterIndexer
import com.omnireader.engine.reader.txt.TxtChapterRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class Wave3CoreReaderCapabilitiesTest {
    @Test
    fun epubFootnoteAndLinkResolver_extractsFootnotesAndResolvesInternalLinks() {
        val sampleHtml = """
            <html><body>
            <p>正文引用<a href="#fn1">[1]</a>与下一章<a href="../Text/ch02.xhtml#sec-a">跳转</a>以及<a href="https://example.com">外链</a></p>
            <aside epub:type="footnote" id="fn1"><p>这是第一条&amp;脚注说明。</p></aside>
            <div class="footnote" id="note-2">第二条注释内容</div>
            </body></html>
        """.trimIndent()

        val notes = EpubFootnoteAndLinkResolver.extractFootnotesFromHtml(sampleHtml, chapterIndex = 0)
        assertEquals(2, notes.size)
        assertEquals("fn1", notes[0].id)
        assertEquals("注 1", notes[0].label)
        assertTrue(notes[0].content.contains("这是第一条&脚注说明"))
        assertEquals("note-2", notes[1].id)

        val matchedByBracket = EpubFootnoteAndLinkResolver.findFootnoteReferenceInText("[1]", notes)
        assertNotNull(matchedByBracket)
        assertEquals("fn1", matchedByBracket?.id)

        val matchedByCircled = EpubFootnoteAndLinkResolver.findFootnoteReferenceInText("②", notes)
        assertNotNull(matchedByCircled)
        assertEquals("note-2", matchedByCircled?.id)

        val links = EpubFootnoteAndLinkResolver.extractInternalLinksFromHtml(sampleHtml)
        assertEquals(2, links.size)
        assertEquals("#fn1", links[0].rawHref)
        assertEquals("fn1", links[0].anchorId)

        val chapterHrefs = listOf("Text/ch01.xhtml", "Text/ch02.xhtml", "Text/ch03.xhtml")
        val resolved = EpubFootnoteAndLinkResolver.resolveInternalLinkTarget(
            rawHref = "../Text/ch02.xhtml#sec-a",
            currentChapterIndex = 0,
            chapterHrefs = chapterHrefs,
        )
        assertNotNull(resolved)
        assertEquals(1, resolved?.resolvedChapterIndex)
        assertEquals("sec-a", resolved?.anchorId)
    }

    @Test
    fun txtCustomChapterRegex_validatesAndSplitsTextWithCustomOverride() {
        assertNull(validateCustomChapterRegex(""))
        assertNull(validateCustomChapterRegex("[invalid"))
        assertNull(validateCustomChapterRegex("(a+)+$"))
        assertNull(validateCustomChapterRegex("((a+))+"))
        assertNull(validateCustomChapterRegex("(a{1,5}){2,}"))
        assertEquals("^==\\s*第.+节\\s*==$", validateCustomChapterRegex("  ^==\\s*第.+节\\s*==$  "))

        val customRules = TxtChapterRules.withCustomPattern("^==\\s*第.+节.*==$")
        val raw = "引子内容\n== 第一节 初遇 ==\n正文第一段\n== 第二节 别离 ==\n正文第二段"
        val slices = TxtChapterIndexer.splitText(raw, rules = customRules)
        assertEquals(3, slices.size)
        assertEquals("== 第一节 初遇 ==", slices[1].title)
        assertEquals("== 第二节 别离 ==", slices[2].title)
    }

    @Test
    fun applyBookMetadataEdit_updatesTitleAuthorAndCoverCleanly() {
        val original = Book(
            bookId = "b1",
            format = BookFormat.TXT,
            title = "旧书名",
            author = "旧作者",
            coverUri = null,
            sourceType = BookOriginType.LOCAL,
            totalChapters = 10,
            addedAt = 1L,
            lastReadAt = 2L,
            progressRatio = 0.25,
        )
        val edited = applyBookMetadataEdit(original, "  新书名  ", "  ", "  /storage/cover.jpg  ")
        assertEquals("新书名", edited.title)
        assertEquals("未知作者", edited.author)
        assertEquals("/storage/cover.jpg", edited.coverUri)

        val clearedCover = applyBookMetadataEdit(edited, "  ", "作者甲", "   ")
        assertEquals("新书名", clearedCover.title)
        assertEquals("作者甲", clearedCover.author)
        assertNull(clearedCover.coverUri)
    }
}
