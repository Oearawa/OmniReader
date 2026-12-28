package com.omnireader.engine.reader.epub

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class EpubTextExtractorTest {
    @Test
    fun extractPlainText_stripsNonContentTagsAndDecodesEntities() {
        val xhtml = """
            <?xml version="1.0" encoding="utf-8"?>
            <html>
              <head><title>Hidden Title</title><style>body { color: #000; }</style></head>
              <body>
                <script>console.log("ignore me");</script>
                <h1>第一幕&#160;卡塞尔之门</h1>
                <p>&ldquo;哥哥&hellip;&rdquo;路明非看着屏幕&#xFF0C;叹了口气&amp;笑了。</p>
                <p>第一行<br/>第二行</p>
              </body>
            </html>
        """.trimIndent()

        val extracted = EpubTextExtractor.extractPlainText(xhtml)
        assertFalse(extracted.contains("Hidden Title"))
        assertFalse(extracted.contains("console.log"))
        assertFalse(extracted.contains("color: #000"))
        assertTrue(extracted.contains("第一幕 卡塞尔之门"))
        assertTrue(extracted.contains("“哥哥…”路明非看着屏幕，叹了口气&笑了。"))
        assertEquals(
            "第一幕 卡塞尔之门\n“哥哥…”路明非看着屏幕，叹了口气&笑了。\n第一行\n第二行",
            extracted,
        )
    }

    @Test
    fun extractPlainText_blankInputReturnsEmpty() {
        assertEquals("", EpubTextExtractor.extractPlainText("   \n  "))
    }

    @Test
    fun extractPlainText_preservesRubyStrippingBlockquotesImagesAndNestedEntities() {
        val xhtml = """
            <html>
              <head><title>Ignored</title></head>
              <body>
                <!-- comment should disappear -->
                <p><ruby>漢<rp>(</rp><rt>かん</rt><rp>)</rp></ruby>字正文</p>
                <blockquote>
                  <p>第一句引文&mdash;来自卡塞尔</p>
                  <p>第二句引文&#x2026;</p>
                </blockquote>
                <div class="illust"><img src="Images/dragon.jpg" alt="龙"/></div>
                <pre>A  &amp;amp;  B &middot; &copy;</pre>
              </body>
            </html>
        """.trimIndent()

        val extracted = EpubTextExtractor.extractPlainText(xhtml)
        assertFalse(extracted.contains("Ignored"))
        assertFalse(extracted.contains("かん"))
        assertFalse(extracted.contains("comment should disappear"))
        assertTrue(extracted.contains("漢字正文"))
        assertTrue(extracted.contains("> 第一句引文—来自卡塞尔"))
        assertTrue(extracted.contains("> 第二句引文…"))
        assertTrue(extracted.contains("[插图]"))
        assertTrue(extracted.contains("A &amp; B · ©"))
    }

    @Test
    fun extractStructuredText_cleansIndentZeroWidthListsTablesSceneBreaksAndDuplicateHeading() {
        val xhtml = """
            <html><body>
              <h1>第一章<br/>初遇</h1>
              <p>第一章 初遇</p>
              <p>　　这是带全角缩进与&#x200B;零宽字符的段落，温度 25&deg;C &plusmn; 1&deg;C，售价 &euro;10。</p>
              <p class="no-indent">无缩进段落</p>
              <div class="wrapper"><p>外层普通段落</p><p class="center">真正居中行</p></div>
              <ul>
                <li>第一项要点</li>
                <li>• 已有项目符号</li>
              </ul>
              <table><tr><th>项目</th><th>数值</th></tr><tr><td>高度</td><td>100</td></tr></table>
              <p>* * *</p>
              <p>---</p>
            </body></html>
        """.trimIndent()

        val structured = EpubTextExtractor.extractStructuredText(xhtml, "OEBPS/Text/ch1.xhtml")
        val lines = structured.split('\n').filter { it.isNotEmpty() }

        // Multi-line heading merged into single H1 line, duplicate body line removed
        val h1Parsed = EpubTextExtractor.parseStructuredBlockLine(lines[0])
        assertEquals(RichBlockKind.H1, h1Parsed.kind)
        assertEquals("第一章 初遇", h1Parsed.plainText)
        assertEquals(1, lines.count { it.contains("第一章 初遇") })

        // Leading ideographic spaces and zero-width char stripped; extended entities decoded
        val bodyLine = lines.first { it.contains("这是带全角缩进") }
        assertFalse(bodyLine.startsWith("\u3000"))
        assertFalse(bodyLine.contains('\u200B'))
        assertTrue(bodyLine.contains("25°C ± 1°C"))
        assertTrue(bodyLine.contains("€10"))

        // no-indent detected cleanly
        val noIndentLine = lines.first { it.contains("无缩进段落") }
        val noIndentParsed = EpubTextExtractor.parseStructuredBlockLine(noIndentLine)
        assertTrue(noIndentParsed.noIndent)
        assertEquals("无缩进段落", noIndentParsed.plainText)

        // Nested div alignment does not leak to outer normal paragraph
        val outerParsed = EpubTextExtractor.parseStructuredBlockLine(lines.first { it.contains("外层普通段落") })
        assertEquals(RichTextAlign.LEFT, outerParsed.align)
        val centerParsed = EpubTextExtractor.parseStructuredBlockLine(lines.first { it.contains("真正居中行") })
        assertEquals(RichTextAlign.CENTER, centerParsed.align)

        // List items get NOINDENT + single bullet prefix
        val li1 = EpubTextExtractor.parseStructuredBlockLine(lines.first { it.contains("第一项要点") })
        assertTrue(li1.noIndent)
        assertEquals("• 第一项要点", li1.plainText)
        val li2 = EpubTextExtractor.parseStructuredBlockLine(lines.first { it.contains("已有项目符号") })
        assertTrue(li2.noIndent)
        assertEquals("• 已有项目符号", li2.plainText)

        // Table cells separated by ' · ' with noIndent
        val row1 = EpubTextExtractor.parseStructuredBlockLine(lines.first { it.contains("数值") })
        assertTrue(row1.noIndent)
        assertEquals("项目 · 数值", row1.plainText)

        // Consecutive scene breaks normalized & collapsed into single HR_MARKER
        assertEquals(1, lines.count { it == EpubTextExtractor.HR_MARKER })
    }

    @Test
    fun extractStructuredText_stripsNestedInternalMarkersInsideHeadingAndBold() {
        val xhtml = """
            <html><body>
              <h3 align="center"><font size="5"><b><p width="2em" align="center">前言</p></b></font></h3>
              <p>正文段落</p>
            </body></html>
        """.trimIndent()

        val structured = EpubTextExtractor.extractStructuredText(xhtml, "OEBPS/Text/preface.xhtml")
        assertFalse(structured.contains("[[OMNI_CENTER]]前言"))

        val lines = structured.split('\n').filter { it.isNotEmpty() }
        val heading = EpubTextExtractor.parseStructuredBlockLine(lines[0])
        assertEquals(RichBlockKind.H3, heading.kind)
        assertEquals(RichTextAlign.CENTER, heading.align)
        assertEquals("前言", heading.plainText)
        assertTrue(heading.inlineSpans.any { it.bold && it.start == 0 && it.end == 2 })

        // Defense-in-depth: stray marker buried inside inline bold sentinel is stripped
        val defense = EpubTextExtractor.parseStructuredBlockLine("[[OMNI_H3]][[OMNI_CENTER]]\uE001[[OMNI_CENTER]]前言\uE002")
        assertEquals(RichBlockKind.H3, defense.kind)
        assertEquals(RichTextAlign.CENTER, defense.align)
        assertEquals("前言", defense.plainText)
        assertTrue(defense.inlineSpans.any { it.bold && it.start == 0 && it.end == 2 })
    }

    @Test
    fun extractStructuredTextWithAnchors_mapsFragmentsAndFixesDataSrcAndInlineDataImages() {
        val b64Png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        val xhtml = """
            <html><body>
              <h1 id="sec_1">第一节 引言</h1>
              <p>这是第一节的正文内容。</p>
              <p><img data-src="placeholder.png" src="../Images/real_photo.jpg" alt="实景图"/></p>
              <p><img src="$b64Png" alt="内联图"/></p>
              <h2 id="sec_2">第二节 展开</h2>
              <p>这是第二节的正文内容。</p>
            </body></html>
        """.trimIndent()

        val plainStructured = EpubTextExtractor.extractStructuredText(xhtml, "OEBPS/Text/ch1.xhtml")
        val withAnchors = EpubTextExtractor.extractStructuredTextWithAnchors(xhtml, "OEBPS/Text/ch1.xhtml")

        assertEquals(plainStructured, withAnchors.text)
        assertTrue(withAnchors.text.contains("[[OMNI_IMG:OEBPS/Images/real_photo.jpg|实景图]]"))
        assertFalse(withAnchors.text.contains("placeholder.png"))
        assertTrue(withAnchors.text.contains("[[OMNI_IMG:$b64Png|内联图]]"))

        val off1 = EpubTextExtractor.resolveAnchorOffset(withAnchors.anchorOffsets, "sec_1")
        val off2 = EpubTextExtractor.resolveAnchorOffset(withAnchors.anchorOffsets, "#SEC_2")
        assertTrue(off1 != null && off2 != null && off2 > off1)
        assertTrue(withAnchors.text.substring(requireNotNull(off2)).contains("第二节 展开"))
    }

    @Test
    fun epubPackageParser_handlesHashOnlyHrefEmptyNavFallbackAndInvalidLinks() {
        val containerXml = """<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>"""
        val opfXml = """
            <package>
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>目录测试</dc:title></metadata>
              <manifest>
                <item id="nav" href="Text/nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
                <item id="ch1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/>
                <item id="ch2" href="Text/ch2.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine toc="ncx">
                <itemref idref="nav"/>
                <itemref idref="ch1"/>
                <itemref idref="ch2"/>
              </spine>
            </package>
        """.trimIndent()
        val emptyNavXml = """<html><body><nav role="doc-toc"><ol><li><a href="https://example.com">外链</a></li></ol></nav></body></html>"""
        val ncxXml = """
            <ncx><navMap>
              <navPoint id="p1"><navLabel><text xml:lang="zh"><![CDATA[第一章 开始]]></text></navLabel><content src="Text/ch1.xhtml#start"/></navPoint>
              <navPoint id="p2"><navLabel><text>坏链条目</text></navLabel><content src="Text/missing.xhtml"/></navPoint>
              <navPoint id="p3"><navLabel><text>第二章 结局</text></navLabel><content src="Text/ch2.xhtml#end"/></navPoint>
            </navMap></ncx>
        """.trimIndent()

        val pkg = EpubPackageParser.parsePackage(containerXml, opfXml, tocXml = emptyNavXml, fallbackNcxXml = ncxXml)
        assertEquals(2, pkg.toc.size)
        assertEquals("第一章 开始", pkg.toc[0].title)
        assertEquals(1, pkg.toc[0].spineIndex)
        assertEquals("start", pkg.toc[0].fragment)
        assertEquals("第二章 结局", pkg.toc[1].title)
        assertEquals(2, pkg.toc[1].spineIndex)
        assertEquals("end", pkg.toc[1].fragment)

        val hashOnly = EpubPackageParser.resolveTocHref("OEBPS/Text/nav.xhtml", "#sec_intro")
        assertEquals("OEBPS/Text/nav.xhtml", hashOnly.path)
        assertEquals("sec_intro", hashOnly.fragment)
    }
}
