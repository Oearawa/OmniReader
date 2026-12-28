package com.omnireader.engine.reader

import com.omnireader.engine.reader.epub.EpubTextExtractor
import com.omnireader.engine.reader.txt.TextMeasurer
import com.omnireader.engine.reader.txt.TxtPaginator
import com.omnireader.engine.reader.txt.TypographyConfig
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class EpubIllustrationPaginationTest {

    private class FixedWidthMeasurer(
        private val cjkWidth: Float = 20f,
        private val asciiWidth: Float = 10f,
        override val lineHeightPx: Float = 24f,
    ) : TextMeasurer {
        override fun measureCharWidth(ch: Char): Float =
            if (ch.code <= 0x7F) asciiWidth else cjkWidth
    }

    @Test
    fun extractStructuredTextResolvesImagesAndKeepsTtsPlainTextClean() {
        val xhtml = """
            <html>
              <body>
                <p>第一段正文。</p>
                <p><img src="../Images/fig%201.png" alt="插图一"/></p>
                <svg viewBox="0 0 100 100"><image xlink:href="../Images/cover.jpg"/></svg>
                <img src="../../../etc/passwd" alt="非法路径"/>
                <p>第二段正文。</p>
              </body>
            </html>
        """.trimIndent()

        val structured = EpubTextExtractor.extractStructuredText(xhtml, chapterHref = "OEBPS/Text/chapter01.xhtml")
        assertTrue(structured.contains("[[OMNI_IMG:OEBPS/Images/fig 1.png|插图一]]"))
        assertTrue(structured.contains("[[OMNI_IMG:OEBPS/Images/cover.jpg|]]"))
        assertFalse(structured.contains("etc/passwd"))
        assertTrue(structured.contains("第一段正文。"))
        assertTrue(structured.contains("第二段正文。"))

        // Plain text extractor for TTS must strip all image markers cleanly
        val plain = EpubTextExtractor.extractPlainText(xhtml)
        assertFalse(plain.contains("[[OMNI_IMG:"))
        assertTrue(plain.contains("第一段正文。"))
        assertTrue(plain.contains("第二段正文。"))
    }

    @Test
    fun paginatorScalesIllustrationProportionallyAndPushesWholeBlockToNextPage() {
        val text = buildString {
            repeat(6) { idx ->
                append("这是第${idx + 1}行用于占据页面上半部分高度的测试段落文本内容。\n")
            }
            append("[[OMNI_IMG:OEBPS/Images/tall.png|竖版插图]]\n")
            append("插图后的结语文字。")
        }

        val cfg = TypographyConfig(
            fontSizeSp = 18f,
            lineSpacingMultiplier = 1.4f,
            paragraphSpacingPx = 10f,
            firstLineIndentEm = 2,
            paddingHorizontalPx = 20f,
            paddingVerticalPx = 20f,
            columnGutterPx = 24f,
            columnCount = 1,
        )
        val viewportW = 400f
        val viewportH = 400f
        val colHeight = cfg.contentHeightPx(viewportH) // 360f -> 70% = 252f

        val pages = TxtPaginator.paginate(
            chapterIndex = 0,
            chapterText = text,
            viewportWidthPx = viewportW,
            viewportHeightPx = viewportH,
            measurer = FixedWidthMeasurer(),
            config = cfg,
            imageAspectRatioProvider = { relPath ->
                if (relPath == "OEBPS/Images/tall.png") 0.5f else null
            },
        )

        assertTrue("Expected image pushed onto a subsequent page", pages.size >= 2)
        val firstPageImages = pages[0].images
        assertTrue("Expected image not to overflow or slice on page 0", firstPageImages.isEmpty())

        val allImages = pages.flatMap { it.images }
        assertEquals(1, allImages.size)
        val img = allImages[0]
        assertEquals("OEBPS/Images/tall.png", img.relPath)
        assertTrue("Image height must stay <= 70% colHeight", img.height <= colHeight * 0.70f + 0.5f)
        // Aspect ratio 0.5 => width should scale proportionally to height * 0.5
        assertEquals(img.height * 0.5f, img.width, 1.5f)
    }
}
