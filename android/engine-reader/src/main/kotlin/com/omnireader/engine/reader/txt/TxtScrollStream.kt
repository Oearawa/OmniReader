package com.omnireader.engine.reader.txt

import kotlin.math.max
import kotlin.math.min

data class ScrollStreamLine(
    val yPx: Float,
    val line: RenderedLine,
    val pageIndex: Int,
)

data class ScrollStreamImage(
    val yPx: Float,
    val image: RenderedImageBlock,
    val pageIndex: Int,
)

data class ScrollChapterStream(
    val chapterIndex: Int,
    val chapterTitle: String,
    val lines: List<ScrollStreamLine>,
    val images: List<ScrollStreamImage>,
    val totalHeightPx: Float,
    val lineHeightPx: Float,
)

/**
 * Converts paginated [RenderedPage] lists into a continuous, header/footer-free
 * vertical line stream with binary-search visible-line culling (`O(log N)`).
 */
object TxtScrollStreamBuilder {
    fun buildChapterStream(
        chapterIndex: Int,
        chapterTitle: String,
        pages: List<RenderedPage>,
        lineHeightPx: Float,
        paragraphSpacingPx: Float,
    ): ScrollChapterStream {
        val safeLineH = max(12f, lineHeightPx)
        val safeParaGap = max(0f, paragraphSpacingPx)
        if (pages.isEmpty()) {
            return ScrollChapterStream(
                chapterIndex = chapterIndex,
                chapterTitle = chapterTitle,
                lines = emptyList(),
                images = emptyList(),
                totalHeightPx = safeLineH * 3f,
                lineHeightPx = safeLineH,
            )
        }

        val outLines = ArrayList<ScrollStreamLine>(pages.sumOf { it.lines.size })
        val outImages = ArrayList<ScrollStreamImage>(pages.sumOf { it.images.size })
        var cursorBaselineY = safeParaGap * 0.4f + safeLineH
        var hasEmittedLine = false
        var lastLineWasParaLast = true
        var lastPageLastBaseline = 0f

        for (page in pages) {
            val pageLines = page.lines
            val pageImages = page.images
            if (pageLines.isEmpty() && pageImages.isEmpty()) continue

            val firstLine = pageLines.firstOrNull()
            var minImgTop = Float.POSITIVE_INFINITY
            for (img in pageImages) {
                if (img.y < minImgTop) minImgTop = img.y
            }
            val lineTopY = if (firstLine != null) firstLine.y - safeLineH else Float.POSITIVE_INFINITY
            val hasTopImageAboveText = minImgTop < lineTopY
            val pageTopRefY = if (hasTopImageAboveText) {
                minImgTop
            } else {
                firstLine?.y ?: safeLineH
            }
            val pageBaseOffset = if (!hasEmittedLine) {
                val anchorTop = if (hasTopImageAboveText) safeParaGap * 0.4f else cursorBaselineY
                anchorTop - pageTopRefY
            } else {
                val gap = if (hasTopImageAboveText) {
                    safeParaGap * 1.1f
                } else if (firstLine != null && (!firstLine.isParagraphFirstLine || !lastLineWasParaLast)) {
                    safeLineH
                } else {
                    safeLineH + safeParaGap
                }
                (lastPageLastBaseline + gap) - pageTopRefY
            }

            var pageMaxY = pageTopRefY
            for (line in pageLines) {
                val streamY = line.y + pageBaseOffset
                outLines.add(ScrollStreamLine(yPx = streamY, line = line, pageIndex = page.pageIndex))
                if (line.y > pageMaxY) pageMaxY = line.y
                hasEmittedLine = true
                lastLineWasParaLast = line.isParagraphLastLine
                lastPageLastBaseline = streamY
            }

            for (img in pageImages) {
                val imgTopY = img.y + pageBaseOffset
                outImages.add(ScrollStreamImage(yPx = imgTopY, image = img, pageIndex = page.pageIndex))
                val imgBottom = imgTopY + img.height
                if (!hasEmittedLine || imgBottom > lastPageLastBaseline) {
                    lastPageLastBaseline = imgBottom
                    hasEmittedLine = true
                    lastLineWasParaLast = true
                }
            }
        }

        val totalHeight = max(
            safeLineH * 3f,
            (if (hasEmittedLine) lastPageLastBaseline else safeLineH) + safeLineH * 0.55f + safeParaGap * 1.4f,
        )
        return ScrollChapterStream(
            chapterIndex = chapterIndex,
            chapterTitle = chapterTitle,
            lines = outLines,
            images = outImages,
            totalHeightPx = totalHeight,
            lineHeightPx = safeLineH,
        )
    }

    /**
     * Binary search for the inclusive `[start, end]` range of visible lines
     * overlapping `[viewTopY, viewBottomY]`. Returns `IntRange.EMPTY` if none.
     */
    fun findVisibleLineRange(
        lines: List<ScrollStreamLine>,
        viewTopY: Float,
        viewBottomY: Float,
        lineHeightPx: Float,
    ): IntRange {
        if (lines.isEmpty() || viewBottomY <= viewTopY) return IntRange.EMPTY
        val safeLineH = max(12f, lineHeightPx)
        val topThreshold = viewTopY - safeLineH * 0.45f
        val bottomThreshold = viewBottomY + safeLineH * 1.35f

        var lo = 0
        var hi = lines.size - 1
        var firstIdx = lines.size
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (lines[mid].yPx >= topThreshold) {
                firstIdx = mid
                hi = mid - 1
            } else {
                lo = mid + 1
            }
        }
        if (firstIdx >= lines.size) return IntRange.EMPTY

        lo = firstIdx
        hi = lines.size - 1
        var lastIdx = firstIdx - 1
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (lines[mid].yPx <= bottomThreshold) {
                lastIdx = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return if (lastIdx >= firstIdx) firstIdx..lastIdx else IntRange.EMPTY
    }

    fun findPageIndexAtY(lines: List<ScrollStreamLine>, targetY: Float): Int {
        if (lines.isEmpty()) return 0
        var lo = 0
        var hi = lines.size - 1
        var best = 0
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (lines[mid].yPx <= targetY) {
                best = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return lines[min(best, lines.size - 1)].pageIndex
    }

    fun findStreamYForPage(lines: List<ScrollStreamLine>, pageIndex: Int, lineHeightPx: Float): Float {
        if (lines.isEmpty() || pageIndex <= 0) return 0f
        for (item in lines) {
            if (item.pageIndex >= pageIndex) {
                return max(0f, item.yPx - lineHeightPx)
            }
        }
        return 0f
    }
}
