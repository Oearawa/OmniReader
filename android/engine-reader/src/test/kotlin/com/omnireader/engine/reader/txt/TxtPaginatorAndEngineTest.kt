package com.omnireader.engine.reader.txt

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.engine.reader.epub.RichBlockKind
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TxtPaginatorAndEngineTest {

    private class MockTextMeasurer(
        private val cjkWidth: Float = 20f,
        private val asciiWidth: Float = 10f,
        override val lineHeightPx: Float = 24f,
    ) : TextMeasurer {
        override fun measureCharWidth(ch: Char): Float =
            if (ch.code <= 0x7F) asciiWidth else cjkWidth
    }

    private fun sampleBook(): Book = Book(
        bookId = "local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845",
        format = BookFormat.TXT,
        title = "测试小说",
        author = "测试作者",
        sourceType = BookOriginType.LOCAL,
        fileSize = 2048L,
        partialHash = "1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845",
        charset = "UTF-8",
        totalChapters = 2,
        addedAt = 1730000000000L,
        lastReadAt = 1730000100000L,
        progressRatio = 0.0,
    )

    @Test
    fun paginator_enforcesChineseKinsokuLineStartAndLineEndForbidden() {
        val measurer = MockTextMeasurer(cjkWidth = 20f, lineHeightPx = 24f)
        // Column width = 200px (10 CJK chars). Indent = 0em so line 1 fits 10 chars.
        // Index 10 is '。' (line-start forbidden), so kinsoku must pull index 9 down with '。'.
        // And '《' at line end must be pushed to the next line.
        val text = "一二三四五六七八九十。甲乙丙丁戊己庚辛《书名》继续阅读测试。"
        val config = TypographyConfig(
            firstLineIndentEm = 0,
            paddingHorizontalPx = 0f,
            paddingVerticalPx = 0f,
            lineSpacingMultiplier = 1.0f,
            columnCount = 1,
        )

        val pages = TxtPaginator.paginate(
            chapterIndex = 0,
            chapterText = text,
            viewportWidthPx = 200f,
            viewportHeightPx = 400f,
            measurer = measurer,
            config = config,
        )

        assertEquals(1, pages.size)
        val lines = pages[0].lines
        assertTrue("Expected multiple wrapped lines", lines.size >= 3)

        for (line in lines) {
            assertFalse(
                "Line must not start with forbidden punctuation: '${line.text}'",
                line.text.first() in TxtPaginator.LINE_START_FORBIDDEN,
            )
            assertFalse(
                "Line must not end with opening forbidden punctuation: '${line.text}'",
                line.text.last() in TxtPaginator.LINE_END_FORBIDDEN,
            )
        }

        // Verify all characters are preserved without loss or duplication
        assertEquals(text, lines.joinToString(separator = "") { it.text })
    }

    @Test
    fun txtEngine_preservesCharOffsetAcrossSingleAndDualColumnSwitch() = runBlocking {
        val measurer = MockTextMeasurer(cjkWidth = 20f, lineHeightPx = 24f)
        val rawText = buildString {
            append("第一章 苍穹之下\n")
            for (p in 1..14) {
                append("这是第${p}段测试正文，用于验证单双栏切换与字号调整时能否依据字符偏移与锚点精准保持当前阅读位置。\n")
            }
            append("第二章 风起云涌\n")
            for (p in 1..8) {
                append("第二章第${p}段正文内容，用来验证跨章向前与向后翻页状态机的正确性。\n")
            }
        }

        val engine = TxtReaderEngine()
        engine.openWithRawText(sampleBook(), rawText)
        engine.updateLayout(
            viewportWidthPx = 600f,
            viewportHeightPx = 320f,
            measurer = measurer,
            typography = TypographyConfig(columnCount = 1, paddingHorizontalPx = 20f, paddingVerticalPx = 20f),
        )

        val initialPages = engine.state.value.pages
        assertTrue("Expected >= 4 pages in single-column mode", initialPages.size >= 4)

        // Advance to page 2 (middle of chapter 1)
        assertTrue(engine.nextPage())
        assertTrue(engine.nextPage())
        assertEquals(2, engine.state.value.currentPageIndex)

        val locatorBeforeSwitch = engine.currentLocator.value
        assertNotNull(locatorBeforeSwitch)
        val savedOffset = locatorBeforeSwitch!!.charOffset!!
        assertTrue("Saved charOffset should be > 0", savedOffset > 0)

        // Switch to 2-column spread mode on wider viewport
        engine.updateLayout(
            viewportWidthPx = 1100f,
            viewportHeightPx = 320f,
            measurer = measurer,
            typography = engine.state.value.typography.copy(columnCount = 2),
        )

        val dualState = engine.state.value
        assertEquals(2, dualState.typography.columnCount)
        assertEquals(0, dualState.currentPageIndex % 2)
        val activeSpread = dualState.activePages
        assertTrue(activeSpread.isNotEmpty())
        val spreadStart = activeSpread.first().startCharOffset
        val spreadEnd = activeSpread.last().endCharOffset
        assertTrue(
            "Saved charOffset $savedOffset must remain inside active dual-column spread [$spreadStart, $spreadEnd)",
            savedOffset in spreadStart until spreadEnd,
        )

        // Switch back to single-column mode and verify exact charOffset containment
        engine.setColumnCount(1)
        val singleState = engine.state.value
        assertEquals(1, singleState.typography.columnCount)
        val activeSingle = singleState.activePages.first()
        val restoredOffset = engine.currentLocator.value!!.charOffset!!
        assertTrue(
            "Restored offset $restoredOffset must stay inside active single page [${activeSingle.startCharOffset}, ${activeSingle.endCharOffset})",
            restoredOffset in activeSingle.startCharOffset until activeSingle.endCharOffset,
        )
    }

    @Test
    fun txtEngine_crossChapterPaginationStateMachine_worksForwardAndBackward() = runBlocking {
        val measurer = MockTextMeasurer(cjkWidth = 20f, lineHeightPx = 24f)
        val rawText = """
            第一章 起点
            第一章正文内容，包含足够文字以便分页测试。第一段结束。
            第一章第二段内容，继续补充文字以便形成多页。
            第二章 终点
            第二章正文内容，跨章翻页后应该到达这里。
        """.trimIndent()

        val engine = TxtReaderEngine()
        engine.openWithRawText(sampleBook(), rawText)
        engine.updateLayout(
            viewportWidthPx = 300f,
            viewportHeightPx = 140f,
            measurer = measurer,
            typography = TypographyConfig(columnCount = 1, paddingHorizontalPx = 16f, paddingVerticalPx = 16f),
        )

        assertEquals(0, engine.state.value.currentChapterIndex)
        assertFalse("Cannot go before chapter 0 page 0", engine.previousPage())

        // Step forward until entering chapter 1
        var steps = 0
        while (engine.state.value.currentChapterIndex == 0 && steps < 20) {
            assertTrue(engine.nextPage())
            steps++
        }
        assertEquals(1, engine.state.value.currentChapterIndex)
        assertEquals("第二章 终点", engine.state.value.currentChapterTitle)
        assertEquals(0, engine.state.value.currentPageIndex)

        // Step backward from chapter 1 page 0 -> should land on last page of chapter 0
        assertTrue(engine.previousPage())
        assertEquals(0, engine.state.value.currentChapterIndex)
        assertEquals(engine.state.value.pages.lastIndex, engine.state.value.currentPageIndex)
    }

    @Test
    fun txtEngine_cancelledRotationUpdateLayoutCommitsAtomicallyAndRestoresColumns() = runBlocking {
        val measurer = MockTextMeasurer(cjkWidth = 20f, lineHeightPx = 24f)
        val rawText = buildString {
            appendLine("第一章 旋转压力测试")
            repeat(80) { idx ->
                appendLine("第${idx + 1}段：用于验证横竖屏连续切换以及协程取消后布局状态原子提交不会残留旧分栏页码。")
            }
        }
        val engine = TxtReaderEngine()
        engine.openWithRawText(sampleBook(), rawText)

        // Slow measurer on first rotation attempt so launching + cancelling simulates recomposition cancel
        var slowFirstPass = true
        val slowMeasurer = object : TextMeasurer {
            override val lineHeightPx: Float = 24f
            override fun measureCharWidth(ch: Char): Float {
                if (slowFirstPass) Thread.sleep(0, 50_000)
                return measurer.measureCharWidth(ch)
            }
            override fun measureTextWidth(text: String): Float = text.length * 20f
        }

        // 1. Initial Landscape dual-column (3168x1440, col=2)
        val landTypo = TypographyConfig(columnCount = 2, paddingHorizontalPx = 24f, paddingVerticalPx = 24f, columnGutterPx = 40f)
        engine.updateLayout(viewportWidthPx = 3168f, viewportHeightPx = 1440f, measurer = measurer, typography = landTypo)
        assertEquals(2, engine.state.value.typography.columnCount)
        assertEquals(2, engine.state.value.frameSlots.current!!.pages.size)

        // 2. Start rotating to Portrait (1440x3168, col=1) and cancel mid-flight!
        val portTypo = TypographyConfig(columnCount = 1, paddingHorizontalPx = 24f, paddingVerticalPx = 24f)
        val cancelledJob = launch(Dispatchers.Default) {
            engine.updateLayout(viewportWidthPx = 1440f, viewportHeightPx = 3168f, measurer = slowMeasurer, typography = portTypo)
        }
        yield()
        cancelledJob.cancel()
        cancelledJob.join()

        // Retry with same Portrait dimensions/typography — MUST NOT short-circuit onto stale Landscape pages!
        slowFirstPass = false
        engine.updateLayout(viewportWidthPx = 1440f, viewportHeightPx = 3168f, measurer = slowMeasurer, typography = portTypo)
        assertEquals(1, engine.state.value.typography.columnCount)
        assertEquals(1, engine.state.value.frameSlots.current!!.pages.size)

        // 3. Rotate back to Landscape (3168x1440, col=2) -> restores 2-column spread cleanly
        engine.updateLayout(viewportWidthPx = 3168f, viewportHeightPx = 1440f, measurer = measurer, typography = landTypo)
        assertEquals(2, engine.state.value.typography.columnCount)
        assertEquals(2, engine.state.value.frameSlots.current!!.pages.size)
    }

    @Test
    fun paginator_preventsOrphanHeadingKeepsImageCaptionAndProtectsAsciiWords() {
        val measurer = MockTextMeasurer(cjkWidth = 20f, asciiWidth = 10f, lineHeightPx = 24f)
        val cfg = TypographyConfig(
            fontSizeSp = 18f,
            lineSpacingMultiplier = 1.25f,
            paragraphSpacingPx = 10f,
            firstLineIndentEm = 2,
            paddingHorizontalPx = 0f,
            paddingVerticalPx = 0f,
            columnCount = 1,
        )

        // 1. Orphan heading pushed to next page together with following body paragraph
        // lineAdvance = 30px; viewportHeight = 160px -> 4 body lines = 120px + 30px spacing, leaving room for heading alone but NOT heading + body
        val orphanText = listOf(
            "第一段短正文。",
            "第二段短正文。",
            "第三段短正文。",
            "[[OMNI_H2]]孤立小节标题",
            "小节后的首段正文。",
        ).joinToString("\n")
        val orphanPages = TxtPaginator.paginate(0, orphanText, 300f, 160f, measurer, cfg)
        assertTrue("Expected >= 2 pages for orphan heading check", orphanPages.size >= 2)
        assertFalse(
            "Heading must not be left orphaned at bottom of page 0",
            orphanPages[0].lines.any { it.text == "孤立小节标题" },
        )
        assertTrue(
            "Heading and following body should appear together on page 1",
            orphanPages[1].lines.any { it.text == "孤立小节标题" } &&
                orphanPages[1].lines.any { it.text.contains("小节后的首段正文") },
        )

        // 2. Image + caption kept together on next page
        val imgCapText = listOf(
            "占据上半页的文字一。",
            "占据上半页的文字二。",
            "[[OMNI_IMG:OEBPS/Images/fig.png|图1]]",
            "[[OMNI_CAPTION]]图1：关键插图说明文字",
        ).joinToString("\n")
        val imgCapPages = TxtPaginator.paginate(
            chapterIndex = 0,
            chapterText = imgCapText,
            viewportWidthPx = 300f,
            viewportHeightPx = 220f,
            measurer = measurer,
            config = cfg,
            imageAspectRatioProvider = { 2.0f },
        )
        val imgPageIdx = imgCapPages.indexOfFirst { it.images.isNotEmpty() }
        val capPageIdx = imgCapPages.indexOfFirst { p -> p.lines.any { it.text.contains("图1：关键插图说明文字") } }
        assertTrue("Image page must exist", imgPageIdx >= 0)
        assertEquals("Caption must stay on the same page as its image", imgPageIdx, capPageIdx)

        // 3. ASCII word & decimal number not split mid-token, and safe justify cap applied
        val mixedText = "这是测试 Nonviolent Communication 3.14159 与中文混排断行效果。"
        val mixedPages = TxtPaginator.paginate(
            chapterIndex = 0,
            chapterText = mixedText,
            viewportWidthPx = 220f,
            viewportHeightPx = 400f,
            measurer = measurer,
            config = cfg.copy(firstLineIndentEm = 0),
        )
        val mixedLines = mixedPages[0].lines
        assertTrue(mixedLines.size >= 2)
        // Verify neither "Nonviolent" nor "3.14159" is split across two lines
        assertTrue(mixedLines.any { it.text.contains("Nonviolent") })
        assertTrue(mixedLines.any { it.text.contains("3.14159") })
        // Verify extraCharSpacingPx is safely capped
        for (line in mixedLines) {
            assertTrue("Justify spacing must stay safely capped", line.extraLetterSpacingPx <= 20f * 0.14f + 0.01f)
        }

        // 4. Plain TXT chapter-initial heading -> H1 and scene break '***' -> HR
        val plainTxt = "第一章 山雨欲来\n\n普通正文段落。\n***\n转场后的正文。"
        val plainPages = TxtPaginator.paginate(0, plainTxt, 300f, 400f, measurer, cfg)
        val plainLines = plainPages[0].lines
        assertTrue(plainLines[0].isBold && plainLines[0].fontScale >= 1.2f && plainLines[0].x == 0f)
        assertTrue(plainLines.any { it.blockKind == RichBlockKind.HR })
    }

    @Test
    fun txtEngine_closeAndGoToChapter_resetStaleAnchor_andSurrogatePairNotSplit() = runBlocking {
        val measurer = MockTextMeasurer(cjkWidth = 20f, asciiWidth = 10f, lineHeightPx = 24f)
        val raw = buildString {
            append("第一章 起始\n")
            repeat(12) { append("第一章很长的测试正文段落内容用于翻到后面的页面。\n") }
            append("第二章 跳转\n")
            repeat(12) { append("第二章全新起始段落内容用于验证章节跳转后锚点不会残留。\n") }
        }
        val engine = TxtReaderEngine()
        engine.openWithRawText(sampleBook(), raw)
        val cfg = TypographyConfig(paddingHorizontalPx = 16f, paddingVerticalPx = 16f, columnCount = 1)
        engine.updateLayout(320f, 180f, measurer, cfg)
        assertTrue(engine.nextPage())
        assertTrue(engine.nextPage())
        assertTrue((engine.currentLocator.value?.charOffset ?: 0) > 0)

        // Switching chapter resets anchor to chapter 1 offset 0 -> layout update stays at page 0
        engine.goToChapter(1)
        assertEquals(1, engine.state.value.currentChapterIndex)
        assertEquals(0, engine.state.value.currentPageIndex)
        engine.updateLayout(340f, 180f, measurer, cfg)
        assertEquals(1, engine.state.value.currentChapterIndex)
        assertEquals(0, engine.state.value.currentPageIndex)

        // Closing and reopening fresh at offset 0 must not inherit stale anchor
        engine.close()
        engine.openWithRawText(sampleBook(), raw)
        engine.updateLayout(320f, 180f, measurer, cfg)
        assertEquals(0, engine.state.value.currentChapterIndex)
        assertEquals(0, engine.state.value.currentPageIndex)

        // UTF-16 surrogate pair (emoji) must never be split into lone high/low surrogates
        val emojiText = "测试字符😀😀😀😀😀😀😀😀😀😀结束"
        val emojiPages = TxtPaginator.paginate(
            chapterIndex = 0,
            chapterText = emojiText,
            viewportWidthPx = 75f,
            viewportHeightPx = 400f,
            measurer = measurer,
            config = cfg.copy(firstLineIndentEm = 0, paddingHorizontalPx = 0f, paddingVerticalPx = 0f),
        )
        for (page in emojiPages) {
            for (line in page.lines) {
                val t = line.text
                if (t.isNotEmpty()) {
                    assertFalse("Line must not end with lone high surrogate", Character.isHighSurrogate(t.last()))
                    assertFalse("Line must not start with lone low surrogate", Character.isLowSurrogate(t.first()))
                }
            }
        }
    }

    @Test
    fun reachingLastPageOfLastChapterReportsExact100PercentProgress() = runBlocking {
        val raw = buildString {
            append("第1章 启程\n")
            repeat(12) { append("第一章正文内容测试分页与进度计算，确保翻到末页能够达到完整进度。\n") }
            append("第2章 尾声\n")
            repeat(12) { append("最后一章正文内容测试分页与进度计算，确保翻到最后一页精确达到100%。\n") }
        }
        val measurer = MockTextMeasurer(cjkWidth = 20f, lineHeightPx = 24f)
        val engine = TxtReaderEngine()
        engine.openWithRawText(sampleBook(), raw)
        val singleCfg = TypographyConfig(lineSpacingMultiplier = 1.4f, columnCount = 1)
        engine.updateLayout(320f, 180f, measurer, singleCfg)
        assertEquals(0.0, engine.currentLocator.value?.progressRatio ?: -1.0, 1e-6)

        val lastChapter = engine.state.value.chapters.lastIndex
        engine.goToChapter(lastChapter, charOffset = Int.MAX_VALUE)
        assertEquals(lastChapter, engine.state.value.currentChapterIndex)
        assertEquals(1.0, engine.currentLocator.value?.progressRatio ?: -1.0, 1e-6)

        // Dual-column last spread must also report exact 1.0
        engine.updateLayout(700f, 180f, measurer, singleCfg.copy(columnCount = 2))
        engine.goToChapter(lastChapter, charOffset = Int.MAX_VALUE)
        assertEquals(1.0, engine.currentLocator.value?.progressRatio ?: -1.0, 1e-6)
    }
}
