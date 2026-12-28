package com.omnireader.engine.reader.txt

import com.omnireader.core.model.TxtAnchorResolver
import com.omnireader.engine.reader.epub.EpubTextExtractor
import com.omnireader.engine.reader.epub.InlineTextSpan
import com.omnireader.engine.reader.epub.RichBlockKind
import com.omnireader.engine.reader.epub.RichTextAlign
import kotlin.math.max
import kotlin.math.min

/**
 * Pure measurement abstraction decoupled from Android Canvas / Paint so
 * pagination & kinsoku logic can be unit-tested on the JVM without Robolectric.
 */
interface TextMeasurer {
    val lineHeightPx: Float
    fun measureCharWidth(ch: Char): Float
    fun measureTextWidth(text: String): Float {
        var total = 0f
        for (ch in text) {
            total += measureCharWidth(ch)
        }
        return total
    }
}

data class PagedColumnMetrics(
    val columnCount: Int,
    val outerMargin: Float,
    val spineMargin: Float,
    val columnGap: Float,
    val columnWidth: Float,
    val leftColX: Float,
    val rightColX: Float,
    val spineX: Float,
)

/**
 * Single authoritative symmetric paged-column geometry solver (1:1 with HarmonyOS `resolvePagedColumnMetrics`):
 * - `columnCount == 1`: `[outerMargin, W - outerMargin]`, `spineMargin = 0`, `columnGap = 0`.
 * - `columnCount == 2`: strict center-spine symmetry around `spineX = W / 2`:
 *   `spineMargin = max(requestedOuterMargin, minSpineMargin)`, `columnGap = 2 * spineMargin`.
 *   For all schema margins `12..40dp/vp`, `outerMargin == spineMargin` strictly 1:1.
 *   On extremely narrow viewports where `W/2 - outerMargin - spineMargin < minReadableColumnWidth`,
 *   `outerMargin` and `spineMargin` shrink proportionally so columns never collide or turn negative.
 */
fun resolvePagedColumnMetrics(
    viewportWidth: Float,
    columnCount: Int,
    requestedHorizontalMargin: Float,
    minSpineMargin: Float = 8f,
    minReadableColumnWidth: Float = 120f,
): PagedColumnMetrics {
    val safeW = if (viewportWidth.isFinite() && viewportWidth > 0f) viewportWidth else 1f
    val cols = if (columnCount == 2) 2 else 1
    val reqOuter = if (requestedHorizontalMargin.isFinite() && requestedHorizontalMargin > 0f) requestedHorizontalMargin else 0f
    val safeMinSpine = if (minSpineMargin.isFinite() && minSpineMargin > 0f) minSpineMargin else 0f
    val safeMinCol = if (minReadableColumnWidth.isFinite() && minReadableColumnWidth > 0f) minReadableColumnWidth else 1f
    val spineX = safeW * 0.5f

    if (cols == 1) {
        val targetColW = minOf(safeMinCol, (safeW - 1f).coerceAtLeast(1f))
        val maxOuter = ((safeW - targetColW) * 0.5f).coerceAtLeast(0f)
        val outer = reqOuter.coerceAtMost(maxOuter)
        val colW = (safeW - outer * 2f).coerceAtLeast(1f)
        return PagedColumnMetrics(
            columnCount = 1,
            outerMargin = outer,
            spineMargin = 0f,
            columnGap = 0f,
            columnWidth = colW,
            leftColX = outer,
            rightColX = outer,
            spineX = spineX,
        )
    }

    val desiredOuter = reqOuter
    val desiredSpine = maxOf(reqOuter, safeMinSpine)
    val targetColW = minOf(safeMinCol, (spineX - 1f).coerceAtLeast(1f))
    val maxMarginSum = (spineX - targetColW).coerceAtLeast(0f)
    val desiredSum = desiredOuter + desiredSpine
    val outer: Float
    val spine: Float
    if (desiredSum > maxMarginSum && desiredSum > 0f) {
        val scale = maxMarginSum / desiredSum
        outer = desiredOuter * scale
        spine = desiredSpine * scale
    } else {
        outer = desiredOuter
        spine = desiredSpine
    }
    val gap = spine * 2f
    val colW = ((safeW - outer * 2f - gap) * 0.5f).coerceAtLeast(1f)
    return PagedColumnMetrics(
        columnCount = 2,
        outerMargin = outer,
        spineMargin = spine,
        columnGap = gap,
        columnWidth = colW,
        leftColX = outer,
        rightColX = spineX + spine,
        spineX = spineX,
    )
}

fun resolveSymmetricDualColumnGutter(
    requestedHorizontalMargin: Float,
    minSpineMargin: Float = 8f,
): Float {
    val reqOuter = if (requestedHorizontalMargin.isFinite() && requestedHorizontalMargin > 0f) requestedHorizontalMargin else 0f
    val safeMinSpine = if (minSpineMargin.isFinite() && minSpineMargin > 0f) minSpineMargin else 0f
    return maxOf(reqOuter, safeMinSpine) * 2f
}

data class TypographyConfig(
    val fontSizeSp: Float = 18f,
    val lineSpacingMultiplier: Float = 1.45f,
    val letterSpacingPx: Float = 0f,
    val paragraphSpacingPx: Float = 14f,
    val firstLineIndentEm: Int = 2,
    val paddingHorizontalPx: Float = 44f,
    val paddingVerticalPx: Float = 44f,
    val columnGutterPx: Float = 48f,
    val columnCount: Int = 1,
    val fontFamilyKey: String = "system",
    val safeTopPx: Float = 0f,
    val safeBottomPx: Float = 0f,
) {
    init {
        require(columnCount == 1 || columnCount == 2) {
            "columnCount must be 1 or 2, got $columnCount"
        }
    }

    fun resolveMetrics(
        viewportWidthPx: Float,
        minSpineMarginPx: Float = 8f,
        minReadableColumnWidthPx: Float = 120f,
    ): PagedColumnMetrics = resolvePagedColumnMetrics(
        viewportWidth = viewportWidthPx,
        columnCount = columnCount,
        requestedHorizontalMargin = paddingHorizontalPx,
        minSpineMargin = minSpineMarginPx,
        minReadableColumnWidth = minReadableColumnWidthPx,
    )

    fun columnWidthPx(viewportWidthPx: Float): Float =
        resolveMetrics(viewportWidthPx).columnWidth

    fun contentHeightPx(viewportHeightPx: Float): Float =
        (viewportHeightPx - safeTopPx - safeBottomPx - paddingVerticalPx * 2f).coerceAtLeast(1f)

    fun signatureKey(): String =
        "${fontSizeSp}_${lineSpacingMultiplier}_${letterSpacingPx}_${paragraphSpacingPx}_${firstLineIndentEm}_${paddingHorizontalPx}_${paddingVerticalPx}_${columnGutterPx}_${columnCount}_${fontFamilyKey}_${safeTopPx}_${safeBottomPx}"
}

data class RenderedLine(
    val text: String,
    val x: Float,
    val y: Float,
    val startCharOffset: Int,
    val endCharOffset: Int,
    val isParagraphFirstLine: Boolean,
    val isParagraphLastLine: Boolean = true,
    val contentWidthPx: Float = 0f,
    val targetWidthPx: Float = 0f,
    val extraLetterSpacingPx: Float = 0f,
    val blockKind: RichBlockKind = RichBlockKind.BODY,
    val align: RichTextAlign = RichTextAlign.LEFT,
    val fontScale: Float = 1f,
    val isBold: Boolean = false,
    val isMetaColor: Boolean = false,
    val inlineSpans: List<InlineTextSpan> = emptyList(),
)

data class RenderedImageBlock(
    val relPath: String,
    val altText: String,
    val x: Float,
    val y: Float,
    val width: Float,
    val height: Float,
    val startCharOffset: Int,
    val endCharOffset: Int,
)

data class RenderedPage(
    val pageIndex: Int,
    val chapterIndex: Int,
    val startCharOffset: Int,
    val endCharOffset: Int,
    val anchorText: String,
    val lines: List<RenderedLine>,
    val images: List<RenderedImageBlock> = emptyList(),
)

/**
 * Pure Kotlin TXT pagination engine supporting:
 *  - First-line paragraph indentation, line spacing, letter spacing, paragraph spacing
 *  - Chinese punctuation kinsoku (避头尾: line-start & line-end forbidden characters)
 *  - Exact charOffset and anchorText tracking per page
 *  - Half-width logical pages for dual-column spread mode
 */
object TxtPaginator {
    const val ANCHOR_SNIPPET_LENGTH = 24

    val LINE_START_FORBIDDEN: Set<Char> = setOf(
        '，', '。', '！', '？', '；', '：', '、', '》', '」', '』', '】', '）',
        '〕', '〉', '〗', '〞', '’', '”', '…', '—', '～',
        ',', '.', '!', '?', ';', ':', ')', ']', '}', '%',
    )

    val LINE_END_FORBIDDEN: Set<Char> = setOf(
        '《', '「', '『', '【', '（', '〔', '〈', '〖', '〝', '‘', '“',
        '(', '[', '{', '#',
    )

    private val TXT_SCENE_BREAK_REGEX = Regex("^(?:[*＊·•▪◆◇★☆~～\\-=—─━_]{3,}|(?:[*＊·•—─\\-]\\s+){2,}[*＊·•—─\\-])$")
    private val TXT_CHAPTER_HEADING_REGEX = Regex("^(?:第[0-9一二三四五六七八九十百千万零〇两]+[章节回卷部集篇幕](?:[\\s：:·.、\\-].*)?|Chapter\\s+\\d+.*|序[章言幕]?|引子|楔子|尾声|后记|番外.*)$", RegexOption.IGNORE_CASE)

    fun paginate(
        chapterIndex: Int,
        chapterText: String,
        viewportWidthPx: Float,
        viewportHeightPx: Float,
        measurer: TextMeasurer,
        config: TypographyConfig = TypographyConfig(),
        imageAspectRatioProvider: (String) -> Float? = { null },
    ): List<RenderedPage> {
        val colWidth = config.columnWidthPx(viewportWidthPx)
        val colHeight = config.contentHeightPx(viewportHeightPx)
        val lineStep = (measurer.lineHeightPx * config.lineSpacingMultiplier).coerceAtLeast(1f)
        val emWidth = measurer.measureCharWidth('汉').coerceAtLeast(1f)
        val indentPx = emWidth * config.firstLineIndentEm

        if (chapterText.isEmpty()) {
            return listOf(
                RenderedPage(
                    pageIndex = 0,
                    chapterIndex = chapterIndex,
                    startCharOffset = 0,
                    endCharOffset = 0,
                    anchorText = "",
                    lines = emptyList(),
                    images = emptyList(),
                )
            )
        }

        val pages = mutableListOf<RenderedPage>()
        var currentLines = mutableListOf<RenderedLine>()
        var currentImages = mutableListOf<RenderedImageBlock>()
        var currentY = 0f

        fun flushPage() {
            if (currentLines.isEmpty() && currentImages.isEmpty()) return
            val lineStart = currentLines.firstOrNull()?.startCharOffset
            val imgStart = currentImages.firstOrNull()?.startCharOffset
            val startOff = min(lineStart ?: Int.MAX_VALUE, imgStart ?: Int.MAX_VALUE)
            val lineEnd = currentLines.lastOrNull()?.endCharOffset
            val imgEnd = currentImages.lastOrNull()?.endCharOffset
            val endOff = max(lineEnd ?: 0, imgEnd ?: 0)
            val anchor = if (currentLines.isNotEmpty()) {
                extractAnchor(chapterText, currentLines.first().startCharOffset, endOff)
            } else {
                currentImages.firstOrNull()?.altText?.ifBlank { "[插图]" } ?: "[插图]"
            }
            pages.add(
                RenderedPage(
                    pageIndex = pages.size,
                    chapterIndex = chapterIndex,
                    startCharOffset = startOff,
                    endCharOffset = endOff,
                    anchorText = anchor,
                    lines = currentLines,
                    images = currentImages,
                )
            )
            currentLines = mutableListOf()
            currentImages = mutableListOf()
            currentY = 0f
        }

        var cursor = 0
        val textLen = chapterText.length
        while (cursor < textLen) {
            val nlIdx = chapterText.indexOf('\n', startIndex = cursor)
            val paraEnd = if (nlIdx == -1) textLen else nlIdx
            val nextCursor = if (nlIdx == -1) textLen else nlIdx + 1

            // Skip leading whitespace in paragraph while preserving exact charOffset
            var paraStart = cursor
            while (paraStart < paraEnd && (chapterText[paraStart] == ' ' || chapterText[paraStart] == '\t' || chapterText[paraStart] == '\u3000')) {
                paraStart++
            }

            if (paraStart >= paraEnd) {
                cursor = nextCursor
                continue
            }

            val paraSlice = chapterText.substring(paraStart, paraEnd)
            val hasRichMarkup = paraSlice.startsWith("[[OMNI_") ||
                paraSlice.indexOf(EpubTextExtractor.BOLD_START) >= 0 ||
                paraSlice.indexOf(EpubTextExtractor.ITALIC_START) >= 0

            if (hasRichMarkup) {
                val parsed = EpubTextExtractor.parseStructuredBlockLine(paraSlice)
                if (parsed.kind == RichBlockKind.IMAGE && parsed.image != null) {
                    val imgToken = parsed.image
                    val ratio = (imageAspectRatioProvider(imgToken.relPath) ?: 1.333f).coerceIn(0.4f, 3.0f)
                    val maxImgHeight = (colHeight * 0.70f).coerceAtLeast(32f)
                    var drawW = colWidth
                    var drawH = drawW / ratio
                    if (drawH > maxImgHeight) {
                        drawH = maxImgHeight
                        drawW = (drawH * ratio).coerceAtMost(colWidth)
                    }
                    val drawX = ((colWidth - drawW) / 2f).coerceAtLeast(0f)
                    val topGap = if (currentY > 0f) config.paragraphSpacingPx * 0.4f else 0f
                    val hasFollowingCaption = peekNextLineStartsWith(chapterText, nextCursor, EpubTextExtractor.CAPTION_MARKER)
                    val captionReserve = if (hasFollowingCaption) lineStep * 0.86f + config.paragraphSpacingPx * 0.6f else 0f
                    if (currentY + topGap + drawH + captionReserve > colHeight && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                        flushPage()
                    }
                    val placedY = if (currentY > 0f) currentY + topGap else 0f
                    currentImages.add(
                        RenderedImageBlock(
                            relPath = imgToken.relPath,
                            altText = imgToken.altText,
                            x = drawX,
                            y = placedY,
                            width = drawW,
                            height = drawH,
                            startCharOffset = paraStart,
                            endCharOffset = paraEnd,
                        ),
                    )
                    currentY = placedY + drawH + if (hasFollowingCaption) config.paragraphSpacingPx * 0.45f else config.paragraphSpacingPx * 1.1f
                    cursor = nextCursor
                    continue
                }
                if (parsed.kind == RichBlockKind.HR) {
                    if (currentY + lineStep > colHeight && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                        flushPage()
                    }
                    currentLines.add(
                        RenderedLine(
                            text = "",
                            x = 0f,
                            y = currentY + lineStep * 0.5f,
                            startCharOffset = paraStart,
                            endCharOffset = paraEnd,
                            isParagraphFirstLine = true,
                            isParagraphLastLine = true,
                            blockKind = RichBlockKind.HR,
                            align = RichTextAlign.CENTER,
                            fontScale = 1f,
                            isBold = false,
                            isMetaColor = true,
                        ),
                    )
                    currentY += lineStep + config.paragraphSpacingPx * 0.6f
                    cursor = nextCursor
                    continue
                }

                val plainText = parsed.plainText
                if (plainText.isEmpty()) {
                    cursor = nextCursor
                    continue
                }
                val fontScale = when (parsed.kind) {
                    RichBlockKind.H1 -> 1.35f
                    RichBlockKind.H2 -> 1.20f
                    RichBlockKind.H3 -> 1.10f
                    RichBlockKind.CAPTION -> 0.86f
                    else -> 1.0f
                }
                val isHeading = parsed.kind == RichBlockKind.H1 || parsed.kind == RichBlockKind.H2 || parsed.kind == RichBlockKind.H3
                val isBoldBlock = isHeading
                val isMetaBlock = parsed.kind == RichBlockKind.CAPTION
                val bqIndent = if (parsed.kind == RichBlockKind.BLOCKQUOTE) emWidth * 1.2f else 0f
                val allowFirstLineIndent = parsed.kind == RichBlockKind.BODY && parsed.align == RichTextAlign.LEFT && !parsed.noIndent
                val topBreathing = when (parsed.kind) {
                    RichBlockKind.H1 -> config.paragraphSpacingPx * 0.85f
                    RichBlockKind.H2 -> config.paragraphSpacingPx * 0.60f
                    RichBlockKind.H3 -> config.paragraphSpacingPx * 0.40f
                    else -> 0f
                }
                val bottomBreathing = when (parsed.kind) {
                    RichBlockKind.H1 -> config.paragraphSpacingPx * 1.25f
                    RichBlockKind.H2 -> config.paragraphSpacingPx * 1.10f
                    else -> config.paragraphSpacingPx
                }
                val effLineH = measurer.lineHeightPx * fontScale
                val effLineStep = lineStep * fontScale
                // Orphan heading guard: keep heading together with at least one following body line.
                if (isHeading && currentY > 0f && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                    val minKeepWithNext = topBreathing + effLineStep + bottomBreathing + measurer.lineHeightPx
                    if (currentY + minKeepWithNext > colHeight) {
                        flushPage()
                    }
                }
                if (currentY > 0f && topBreathing > 0f) {
                    currentY += topBreathing
                }

                var localStart = 0
                var firstLineOfPara = true
                while (localStart < plainText.length) {
                    val baseIndent = bqIndent + if (allowFirstLineIndent && firstLineOfPara) indentPx else 0f
                    val availWidth = (colWidth - baseIndent).coerceAtLeast(emWidth * fontScale)
                    val measureBudget = (availWidth / fontScale).coerceAtLeast(emWidth)
                    val localEnd = findLineBreak(
                        text = plainText,
                        lineStart = localStart,
                        paraEnd = plainText.length,
                        maxLineWidth = measureBudget,
                        measurer = measurer,
                        letterSpacingPx = config.letterSpacingPx,
                    )
                    if (currentY + effLineH > colHeight && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                        flushPage()
                    }
                    val lineText = plainText.substring(localStart, localEnd)
                    val isLastOfPara = localEnd >= plainText.length
                    val rawWidth = measureLineWithSpacing(lineText, measurer, config.letterSpacingPx) * fontScale
                    val xOffset = when (parsed.align) {
                        RichTextAlign.CENTER -> bqIndent + ((colWidth - bqIndent - rawWidth) * 0.5f).coerceAtLeast(0f)
                        RichTextAlign.RIGHT -> bqIndent + (colWidth - bqIndent - rawWidth).coerceAtLeast(0f)
                        RichTextAlign.LEFT -> baseIndent
                    }
                    val canJustify = !isLastOfPara && !isHeading && parsed.align == RichTextAlign.LEFT && parsed.kind != RichBlockKind.CAPTION
                    val justifySpacing = if (canJustify) {
                        computeSafeJustifySpacing(lineText, availWidth - rawWidth, availWidth, emWidth * fontScale)
                    } else {
                        0f
                    }
                    val lineSpans = if (parsed.inlineSpans.isEmpty()) {
                        emptyList()
                    } else {
                        parsed.inlineSpans.mapNotNull { sp ->
                            val s = max(sp.start, localStart)
                            val e = min(sp.end, localEnd)
                            if (e > s) InlineTextSpan(s - localStart, e - localStart, sp.bold, sp.italic) else null
                        }
                    }
                    currentLines.add(
                        RenderedLine(
                            text = lineText,
                            x = xOffset,
                            y = currentY + effLineH,
                            startCharOffset = paraStart + localStart,
                            endCharOffset = if (isLastOfPara) paraEnd else min(paraEnd, paraStart + localEnd),
                            isParagraphFirstLine = firstLineOfPara,
                            isParagraphLastLine = isLastOfPara,
                            contentWidthPx = rawWidth,
                            targetWidthPx = availWidth,
                            extraLetterSpacingPx = justifySpacing,
                            blockKind = parsed.kind,
                            align = parsed.align,
                            fontScale = fontScale,
                            isBold = isBoldBlock,
                            isMetaColor = isMetaBlock,
                            inlineSpans = lineSpans,
                        ),
                    )
                    currentY += effLineStep
                    localStart = localEnd
                    firstLineOfPara = false
                }
                currentY += bottomBreathing
                cursor = nextCursor
                continue
            }

            val trimmedPlain = paraSlice.trim()
            if (TXT_SCENE_BREAK_REGEX.matches(trimmedPlain)) {
                if (currentY + lineStep > colHeight && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                    flushPage()
                }
                currentLines.add(
                    RenderedLine(
                        text = "",
                        x = 0f,
                        y = currentY + lineStep * 0.5f,
                        startCharOffset = paraStart,
                        endCharOffset = paraEnd,
                        isParagraphFirstLine = true,
                        isParagraphLastLine = true,
                        blockKind = RichBlockKind.HR,
                        align = RichTextAlign.CENTER,
                        fontScale = 1f,
                        isBold = false,
                        isMetaColor = true,
                    ),
                )
                currentY += lineStep + config.paragraphSpacingPx * 0.6f
                cursor = nextCursor
                continue
            }

            val isTxtChapterHeading = paraStart == 0 &&
                trimmedPlain.length in 2..40 &&
                TXT_CHAPTER_HEADING_REGEX.matches(trimmedPlain)
            if (isTxtChapterHeading) {
                val hScale = 1.25f
                val hLineH = measurer.lineHeightPx * hScale
                val hLineStep = lineStep * hScale
                var hStart = paraStart
                var hFirst = true
                while (hStart < paraEnd) {
                    val measureBudget = (colWidth / hScale).coerceAtLeast(emWidth)
                    val hEnd = findLineBreak(
                        text = chapterText,
                        lineStart = hStart,
                        paraEnd = paraEnd,
                        maxLineWidth = measureBudget,
                        measurer = measurer,
                        letterSpacingPx = config.letterSpacingPx,
                    )
                    if (currentY + hLineH > colHeight && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                        flushPage()
                    }
                    val lineText = chapterText.substring(hStart, hEnd)
                    val isLastOfPara = hEnd >= paraEnd
                    val rawWidth = measureLineWithSpacing(lineText, measurer, config.letterSpacingPx) * hScale
                    currentLines.add(
                        RenderedLine(
                            text = lineText,
                            x = 0f,
                            y = currentY + hLineH,
                            startCharOffset = hStart,
                            endCharOffset = hEnd,
                            isParagraphFirstLine = hFirst,
                            isParagraphLastLine = isLastOfPara,
                            contentWidthPx = rawWidth,
                            targetWidthPx = colWidth,
                            extraLetterSpacingPx = 0f,
                            blockKind = RichBlockKind.H1,
                            align = RichTextAlign.LEFT,
                            fontScale = hScale,
                            isBold = true,
                            isMetaColor = false,
                        ),
                    )
                    currentY += hLineStep
                    hStart = hEnd
                    hFirst = false
                }
                currentY += config.paragraphSpacingPx * 1.15f
                cursor = nextCursor
                continue
            }

            val isFirstParagraphLine = true
            var lineStart = paraStart
            var firstLineOfPara = isFirstParagraphLine

            while (lineStart < paraEnd) {
                val xOffset = if (firstLineOfPara) indentPx else 0f
                val maxLineWidth = (colWidth - xOffset).coerceAtLeast(emWidth)

                val breakIdx = findLineBreak(
                    text = chapterText,
                    lineStart = lineStart,
                    paraEnd = paraEnd,
                    maxLineWidth = maxLineWidth,
                    measurer = measurer,
                    letterSpacingPx = config.letterSpacingPx,
                )

                if (currentY + measurer.lineHeightPx > colHeight && (currentLines.isNotEmpty() || currentImages.isNotEmpty())) {
                    flushPage()
                }

                val lineText = chapterText.substring(lineStart, breakIdx)
                val isLastOfPara = breakIdx >= paraEnd
                val rawWidth = measureLineWithSpacing(lineText, measurer, config.letterSpacingPx)
                val justifySpacing = if (!isLastOfPara) {
                    computeSafeJustifySpacing(lineText, maxLineWidth - rawWidth, maxLineWidth, emWidth)
                } else {
                    0f
                }

                currentLines.add(
                    RenderedLine(
                        text = lineText,
                        x = xOffset,
                        y = currentY + measurer.lineHeightPx,
                        startCharOffset = lineStart,
                        endCharOffset = breakIdx,
                        isParagraphFirstLine = firstLineOfPara,
                        isParagraphLastLine = isLastOfPara,
                        contentWidthPx = rawWidth,
                        targetWidthPx = maxLineWidth,
                        extraLetterSpacingPx = justifySpacing,
                    )
                )

                currentY += lineStep
                lineStart = breakIdx
                firstLineOfPara = false
            }

            currentY += config.paragraphSpacingPx
            cursor = nextCursor
        }

        flushPage()

        if (pages.isEmpty()) {
            pages.add(
                RenderedPage(
                    pageIndex = 0,
                    chapterIndex = chapterIndex,
                    startCharOffset = 0,
                    endCharOffset = chapterText.length,
                    anchorText = extractAnchor(chapterText, 0, chapterText.length),
                    lines = emptyList(),
                )
            )
        }
        return pages
    }

    /**
     * Resolves the page index containing [expectedCharOffset] (with [anchorText] fallback),
     * aligning to an even spread index when [columnCount] == 2.
     */
    fun findPageIndexForOffset(
        pages: List<RenderedPage>,
        chapterText: String,
        expectedCharOffset: Int,
        anchorText: String? = null,
        columnCount: Int = 1,
    ): Int {
        if (pages.isEmpty()) return 0
        val resolvedOffset = TxtAnchorResolver.resolve(
            chapterText = chapterText,
            expectedCharOffset = expectedCharOffset,
            anchorText = anchorText,
        ).resolvedOffset

        var matchedPage = pages.indexOfFirst { page ->
            resolvedOffset >= page.startCharOffset && resolvedOffset < page.endCharOffset
        }
        if (matchedPage == -1) {
            matchedPage = pages.indexOfLast { page -> page.startCharOffset <= resolvedOffset }
                .coerceAtLeast(0)
        }

        return if (columnCount == 2) {
            (matchedPage / 2) * 2
        } else {
            matchedPage
        }
    }

    private fun isAsciiWordChar(text: String, index: Int, paraEnd: Int): Boolean {
        val ch = text[index]
        if (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch == '\'' || ch == '-') return true
        if ((ch == '.' || ch == ',') && index > 0 && index + 1 < paraEnd) {
            return text[index - 1] in '0'..'9' && text[index + 1] in '0'..'9'
        }
        return false
    }

    private fun peekNextLineStartsWith(chapterText: String, startCursor: Int, prefix: String): Boolean {
        var pos = startCursor
        val len = chapterText.length
        while (pos < len) {
            val nl = chapterText.indexOf('\n', startIndex = pos)
            val end = if (nl == -1) len else nl
            var s = pos
            while (s < end && (chapterText[s] == ' ' || chapterText[s] == '\t' || chapterText[s] == '\u3000')) {
                s++
            }
            if (s < end) {
                return chapterText.regionMatches(s, prefix, 0, prefix.length)
            }
            if (nl == -1) return false
            pos = nl + 1
        }
        return false
    }

    private fun computeSafeJustifySpacing(
        lineText: String,
        slack: Float,
        targetWidth: Float,
        emWidth: Float,
    ): Float {
        if (lineText.length <= 1 || slack <= 0.5f || slack > targetWidth * 0.28f) return 0f
        var asciiAlphaNumCount = 0
        for (ch in lineText) {
            if (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9') asciiAlphaNumCount++
        }
        val asciiRatio = asciiAlphaNumCount.toFloat() / lineText.length.toFloat()
        val perChar = slack / (lineText.length - 1).toFloat()
        val cap = if (asciiRatio >= 0.6f) emWidth * 0.06f else emWidth * 0.14f
        return min(perChar, cap)
    }

    private fun findLineBreak(
        text: String,
        lineStart: Int,
        paraEnd: Int,
        maxLineWidth: Float,
        measurer: TextMeasurer,
        letterSpacingPx: Float,
    ): Int {
        var width = 0f
        var idx = lineStart
        while (idx < paraEnd) {
            val chWidth = measurer.measureCharWidth(text[idx])
            val spacing = if (idx > lineStart) letterSpacingPx else 0f
            if (width + spacing + chWidth > maxLineWidth && idx > lineStart) {
                break
            }
            width += spacing + chWidth
            idx++
        }

        if (idx >= paraEnd) {
            return paraEnd
        }

        var breakIdx = idx

        // Word-aware wrap: avoid splitting ASCII words or numbers mid-token at line end.
        if (breakIdx > lineStart && breakIdx < paraEnd &&
            isAsciiWordChar(text, breakIdx, paraEnd) &&
            isAsciiWordChar(text, breakIdx - 1, paraEnd)
        ) {
            var wordStart = breakIdx - 1
            while (wordStart > lineStart && isAsciiWordChar(text, wordStart - 1, paraEnd)) {
                wordStart--
            }
            if (wordStart > lineStart) {
                val prefixW = measureLineWithSpacing(text.substring(lineStart, wordStart), measurer, letterSpacingPx)
                val wordPartW = measureLineWithSpacing(text.substring(wordStart, breakIdx), measurer, letterSpacingPx)
                if (prefixW >= maxLineWidth * 0.50f || wordPartW <= maxLineWidth * 0.45f) {
                    breakIdx = wordStart
                }
            }
        }

        // Kinsoku rule 1: avoid starting the next line with a line-start forbidden punctuation.
        if (breakIdx < paraEnd && text[breakIdx] in LINE_START_FORBIDDEN && breakIdx - lineStart >= 2) {
            breakIdx--
        }

        // Kinsoku rule 2: avoid ending the current line with a line-end forbidden opening mark.
        while (breakIdx > lineStart + 1 && text[breakIdx - 1] in LINE_END_FORBIDDEN) {
            breakIdx--
        }

        // Never split a UTF-16 surrogate pair (e.g., CJK Extension B/C/D rare chars or emoji) across lines.
        if (breakIdx > lineStart && breakIdx < paraEnd &&
            Character.isHighSurrogate(text[breakIdx - 1]) &&
            Character.isLowSurrogate(text[breakIdx])
        ) {
            breakIdx = if (breakIdx - 1 > lineStart) breakIdx - 1 else min(paraEnd, breakIdx + 1)
        }

        return max(lineStart + 1, min(breakIdx, paraEnd))
    }

    private fun extractAnchor(chapterText: String, startOffset: Int, endOffset: Int): String {
        val safeStart = startOffset.coerceIn(0, chapterText.length)
        val safeEnd = min(chapterText.length, max(safeStart, min(endOffset, safeStart + ANCHOR_SNIPPET_LENGTH)))
        return chapterText.substring(safeStart, safeEnd).replace("\n", "")
    }

    private fun measureLineWithSpacing(
        lineText: String,
        measurer: TextMeasurer,
        letterSpacingPx: Float,
    ): Float {
        if (lineText.isEmpty()) return 0f
        var width = measurer.measureTextWidth(lineText)
        if (letterSpacingPx != 0f && lineText.length > 1) {
            width += letterSpacingPx * (lineText.length - 1)
        }
        return width
    }
}
