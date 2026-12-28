package com.omnireader.feature.ui.reader

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.ui.graphics.Color
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.engine.reader.txt.PageSpreadSnapshot
import com.omnireader.engine.reader.txt.RenderedLine
import com.omnireader.engine.reader.txt.TypographyConfig
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

data class AnnotationColorOption(
    val wireValue: String,
    val label: String,
    val swatchColor: Color,
    val fillLightInt: Int,
    val fillDarkInt: Int,
    val underlineInt: Int,
)

private fun packArgb(a: Int, r: Int, g: Int, b: Int): Int =
    ((a and 0xFF) shl 24) or ((r and 0xFF) shl 16) or ((g and 0xFF) shl 8) or (b and 0xFF)

val ALL_ANNOTATION_COLOR_OPTIONS: List<AnnotationColorOption> = listOf(
    AnnotationColorOption(
        wireValue = AnnotationColor.YELLOW.wireValue,
        label = AnnotationColor.YELLOW.label,
        swatchColor = Color(0xFFFACC15),
        fillLightInt = packArgb(88, 254, 240, 138),
        fillDarkInt = packArgb(68, 234, 179, 8),
        underlineInt = packArgb(200, 234, 179, 8),
    ),
    AnnotationColorOption(
        wireValue = AnnotationColor.BLUE.wireValue,
        label = AnnotationColor.BLUE.label,
        swatchColor = Color(0xFF38BDF8),
        fillLightInt = packArgb(82, 186, 230, 253),
        fillDarkInt = packArgb(64, 56, 189, 248),
        underlineInt = packArgb(200, 27, 136, 238),
    ),
    AnnotationColorOption(
        wireValue = AnnotationColor.GREEN.wireValue,
        label = AnnotationColor.GREEN.label,
        swatchColor = Color(0xFF4ADE80),
        fillLightInt = packArgb(82, 187, 247, 208),
        fillDarkInt = packArgb(64, 74, 222, 128),
        underlineInt = packArgb(200, 34, 197, 94),
    ),
    AnnotationColorOption(
        wireValue = AnnotationColor.PINK.wireValue,
        label = AnnotationColor.PINK.label,
        swatchColor = Color(0xFFF472B6),
        fillLightInt = packArgb(82, 251, 207, 232),
        fillDarkInt = packArgb(64, 244, 114, 182),
        underlineInt = packArgb(200, 236, 72, 153),
    ),
    AnnotationColorOption(
        wireValue = AnnotationColor.PURPLE.wireValue,
        label = AnnotationColor.PURPLE.label,
        swatchColor = Color(0xFFA78BFA),
        fillLightInt = packArgb(82, 221, 214, 254),
        fillDarkInt = packArgb(66, 167, 139, 250),
        underlineInt = packArgb(210, 139, 92, 246),
    ),
)

data class HighlightStyleOption(
    val wireValue: String,
    val label: String,
)

val ALL_HIGHLIGHT_STYLE_OPTIONS: List<HighlightStyleOption> = listOf(
    HighlightStyleOption(wireValue = com.omnireader.core.model.HighlightStyle.UNDERLINE.wireValue, label = "直线"),
    HighlightStyleOption(wireValue = com.omnireader.core.model.HighlightStyle.WAVE.wireValue, label = "波浪线"),
    HighlightStyleOption(wireValue = com.omnireader.core.model.HighlightStyle.MARKER.wireValue, label = "马克笔"),
)

fun resolveAnnotationColorOption(raw: String?): AnnotationColorOption {
    val norm = AnnotationColor.fromWireValue(raw).wireValue
    return ALL_ANNOTATION_COLOR_OPTIONS.firstOrNull { it.wireValue == norm } ?: ALL_ANNOTATION_COLOR_OPTIONS[0]
}

data class LongPressedParagraphTarget(
    val chapterIndex: Int,
    val chapterTitle: String,
    val startCharOffset: Int,
    val endCharOffset: Int,
    val quoteText: String,
    val anchorXPx: Float = 0f,
    val anchorYPx: Float = 0f,
)

fun hitTestParagraphOnSpread(
    snapshot: PageSpreadSnapshot?,
    chapterText: String,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    tapXPx: Float,
    tapYPx: Float,
): LongPressedParagraphTarget? {
    if (snapshot == null || snapshot.pages.isEmpty() || chapterText.isEmpty() || viewportWidthPx <= 0f) {
        return null
    }
    val metrics = typography.resolveMetrics(viewportWidthPx)
    val pageIdx = if (metrics.columnCount == 2 && snapshot.pages.size > 1) {
        if (tapXPx >= metrics.spineX) 1 else 0
    } else {
        0
    }
    val page = snapshot.pages.getOrNull(pageIdx) ?: return null
    if (page.lines.isEmpty()) return null
    val originY = typography.safeTopPx + typography.paddingVerticalPx
    val relY = tapYPx - originY

    var bestLine: RenderedLine? = null
    var bestDist = Float.MAX_VALUE
    for (line in page.lines) {
        val dist = abs(line.y - relY)
        if (dist < bestDist) {
            bestDist = dist
            bestLine = line
        }
    }
    val line = bestLine ?: return null
    if (bestDist > (typography.fontSizeSp * typography.lineSpacingMultiplier * 7.5f).coerceAtLeast(160f)) {
        return null
    }
    val midOffset = ((line.startCharOffset + line.endCharOffset) / 2).coerceIn(0, (chapterText.length - 1).coerceAtLeast(0))
    var paraStart = midOffset
    while (paraStart > 0 && chapterText[paraStart - 1] != '\n') {
        paraStart--
    }
    var paraEnd = midOffset
    while (paraEnd < chapterText.length && chapterText[paraEnd] != '\n') {
        paraEnd++
    }
    while (paraStart < paraEnd && chapterText[paraStart].isWhitespace()) {
        paraStart++
    }
    while (paraEnd > paraStart && chapterText[paraEnd - 1].isWhitespace()) {
        paraEnd--
    }
    if (paraEnd <= paraStart) {
        val fallbackQuote = line.text.trim()
        if (fallbackQuote.isEmpty()) return null
        return LongPressedParagraphTarget(
            chapterIndex = snapshot.chapterIndex,
            chapterTitle = snapshot.chapterTitle,
            startCharOffset = line.startCharOffset.coerceAtLeast(0),
            endCharOffset = line.endCharOffset.coerceAtLeast(line.startCharOffset + 1),
            quoteText = fallbackQuote,
            anchorXPx = tapXPx,
            anchorYPx = tapYPx,
        )
    }
    val quote = chapterText.substring(paraStart, paraEnd).trim()
    if (quote.isEmpty()) return null
    return LongPressedParagraphTarget(
        chapterIndex = snapshot.chapterIndex,
        chapterTitle = snapshot.chapterTitle,
        startCharOffset = paraStart,
        endCharOffset = paraEnd,
        quoteText = quote,
        anchorXPx = tapXPx,
        anchorYPx = tapYPx,
    )
}

data class SelectionRect(
    val leftPx: Float,
    val topPx: Float,
    val rightPx: Float,
    val bottomPx: Float,
)

private fun isWordAsciiChar(ch: Char): Boolean =
    ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch == '\'' || ch == '-'

private fun isClauseBoundaryChar(ch: Char): Boolean =
    ch == '\n' || ch == '\r' || ch == '。' || ch == '！' || ch == '？' || ch == '；' ||
        ch == '，' || ch == '：' || ch == '、' || ch == '“' || ch == '”' || ch == '‘' ||
        ch == '’' || ch == '（' || ch == '）' || ch == '《' || ch == '》' || ch == '【' ||
        ch == '】' || ch == '…' || ch == '—' || ch == '.' || ch == '!' || ch == '?' ||
        ch == ';' || ch == ',' || ch == ':'

private fun isSentenceEndChar(ch: Char): Boolean =
    ch == '\n' || ch == '\r' || ch == '。' || ch == '！' || ch == '？' || ch == '!' || ch == '?' || ch == '.'

private fun charVisualWeight(ch: Char): Float {
    if (ch.isWhitespace()) return 0.36f
    if (ch.code < 0x0080) return 0.54f
    return 1.0f
}

private fun resolveRenderedLineWidthPx(line: RenderedLine): Float = when {
    line.extraLetterSpacingPx > 0.01f && !line.isParagraphLastLine && line.targetWidthPx > 0f -> line.targetWidthPx
    line.contentWidthPx > 0f -> line.contentWidthPx
    line.targetWidthPx > 0f -> line.targetWidthPx
    else -> 1f
}

fun estimateCharOffsetInLine(
    text: String,
    tapX: Float,
    lineLeft: Float,
    lineWidth: Float,
): Int {
    if (text.isEmpty()) return 0
    val totalWeight = text.sumOf { charVisualWeight(it).toDouble() }.toFloat().coerceAtLeast(0.1f)
    val effectiveW = lineWidth.coerceAtLeast(1f)
    val rel = (tapX - lineLeft).coerceIn(0f, effectiveW)
    val targetWeight = (rel / effectiveW) * totalWeight
    var acc = 0f
    for (i in text.indices) {
        val w = charVisualWeight(text[i])
        if (acc + w * 0.5f >= targetWeight) {
            return i.coerceIn(0, (text.length - 1).coerceAtLeast(0))
        }
        acc += w
    }
    return (text.length - 1).coerceAtLeast(0)
}

fun estimateCharOffsetInLine(
    line: RenderedLine,
    tapRelXPx: Float,
): Int {
    val text = line.text
    if (text.isEmpty()) return line.startCharOffset.coerceAtLeast(0)
    val localIdx = estimateCharOffsetInLine(
        text = text,
        tapX = tapRelXPx,
        lineLeft = line.x,
        lineWidth = resolveRenderedLineWidthPx(line),
    )
    return (line.startCharOffset + localIdx)
        .coerceIn(line.startCharOffset, (line.endCharOffset - 1).coerceAtLeast(line.startCharOffset))
}

fun hitTestWordOrPhraseOnSpread(
    snapshot: PageSpreadSnapshot?,
    chapterText: String,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    tapXPx: Float,
    tapYPx: Float,
): LongPressedParagraphTarget? {
    if (snapshot == null || snapshot.pages.isEmpty() || chapterText.isEmpty() || viewportWidthPx <= 0f) {
        return null
    }
    val metrics = typography.resolveMetrics(viewportWidthPx)
    val pageIdx = if (metrics.columnCount == 2 && snapshot.pages.size > 1 && tapXPx >= metrics.spineX) 1 else 0
    val page = snapshot.pages.getOrNull(pageIdx) ?: return null
    if (page.lines.isEmpty()) return null
    val colOriginX = if (pageIdx == 1) metrics.rightColX else metrics.leftColX
    val relY = tapYPx - (typography.safeTopPx + typography.paddingVerticalPx)

    var bestLine: RenderedLine? = null
    var bestDist = Float.MAX_VALUE
    for (line in page.lines) {
        val dist = abs(line.y - relY)
        if (dist < bestDist) {
            bestDist = dist
            bestLine = line
        }
    }
    val line = bestLine ?: return null
    if (bestDist > (typography.fontSizeSp * typography.lineSpacingMultiplier * 7.5f).coerceAtLeast(160f)) {
        return null
    }
    val maxIdx = (chapterText.length - 1).coerceAtLeast(0)
    val tappedIdx = estimateCharOffsetInLine(line, tapXPx - colOriginX).coerceIn(0, maxIdx)
    val ch = chapterText[tappedIdx]

    var selStart = tappedIdx
    var selEnd = (tappedIdx + 1).coerceAtMost(chapterText.length)
    if (isWordAsciiChar(ch)) {
        while (selStart > 0 && isWordAsciiChar(chapterText[selStart - 1])) selStart--
        while (selEnd < chapterText.length && isWordAsciiChar(chapterText[selEnd])) selEnd++
    } else if (!ch.isWhitespace() && !isClauseBoundaryChar(ch)) {
        var clauseStart = tappedIdx
        while (clauseStart > 0 && !isClauseBoundaryChar(chapterText[clauseStart - 1])) clauseStart--
        var clauseEnd = tappedIdx + 1
        while (clauseEnd < chapterText.length && !isClauseBoundaryChar(chapterText[clauseEnd])) clauseEnd++
        while (clauseStart < clauseEnd && chapterText[clauseStart].isWhitespace()) clauseStart++
        while (clauseEnd > clauseStart && chapterText[clauseEnd - 1].isWhitespace()) clauseEnd--
        val clauseLen = clauseEnd - clauseStart
        if (clauseLen in 1..14) {
            selStart = clauseStart
            selEnd = clauseEnd
        } else if (clauseLen > 14) {
            selStart = (tappedIdx - 1).coerceAtLeast(clauseStart)
            selEnd = (selStart + 4).coerceAtMost(clauseEnd)
        }
    } else {
        return hitTestParagraphOnSpread(snapshot, chapterText, typography, viewportWidthPx, tapXPx, tapYPx)
    }

    val quote = chapterText.substring(selStart, selEnd).trim()
    if (quote.isEmpty()) {
        return hitTestParagraphOnSpread(snapshot, chapterText, typography, viewportWidthPx, tapXPx, tapYPx)
    }
    return LongPressedParagraphTarget(
        chapterIndex = snapshot.chapterIndex,
        chapterTitle = snapshot.chapterTitle,
        startCharOffset = selStart,
        endCharOffset = selEnd,
        quoteText = quote,
        anchorXPx = tapXPx,
        anchorYPx = tapYPx,
    )
}

fun hitTestCharOffsetOnSpread(
    snapshot: PageSpreadSnapshot?,
    chapterText: String,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    tapXPx: Float,
    tapYPx: Float,
): Int {
    if (snapshot == null || snapshot.pages.isEmpty() || chapterText.isEmpty() || viewportWidthPx <= 0f) {
        return -1
    }
    val metrics = typography.resolveMetrics(viewportWidthPx)
    val pageIdx = if (metrics.columnCount == 2 && snapshot.pages.size > 1 && tapXPx >= metrics.spineX) 1 else 0
    val page = snapshot.pages.getOrNull(pageIdx) ?: return -1
    if (page.lines.isEmpty()) return -1
    val colOriginX = if (pageIdx == 1) metrics.rightColX else metrics.leftColX
    val relY = tapYPx - (typography.safeTopPx + typography.paddingVerticalPx)

    var bestLine: RenderedLine? = null
    var bestDist = Float.MAX_VALUE
    for (line in page.lines) {
        val dist = abs(line.y - relY)
        if (dist < bestDist) {
            bestDist = dist
            bestLine = line
        }
    }
    val line = bestLine ?: return -1
    val maxIdx = (chapterText.length - 1).coerceAtLeast(0)
    return estimateCharOffsetInLine(line, tapXPx - colOriginX).coerceIn(0, maxIdx)
}

fun buildSelectionTargetFromOffsets(
    snapshot: PageSpreadSnapshot?,
    chapterText: String,
    anchorOffset: Int,
    currentOffset: Int,
    anchorXPx: Float,
    anchorYPx: Float,
): LongPressedParagraphTarget? {
    if (snapshot == null || chapterText.isEmpty()) return null
    val maxIdx = (chapterText.length - 1).coerceAtLeast(0)
    val a = anchorOffset.coerceIn(0, maxIdx)
    val b = currentOffset.coerceIn(0, maxIdx)
    var selStart = minOf(a, b)
    var selEnd = (maxOf(a, b) + 1).coerceAtMost(chapterText.length)
    while (selStart < selEnd && chapterText[selStart] == '\n') selStart++
    while (selEnd > selStart && chapterText[selEnd - 1] == '\n') selEnd--
    if (selEnd <= selStart) return null
    val quote = chapterText.substring(selStart, selEnd).trim()
    if (quote.isEmpty()) return null
    return LongPressedParagraphTarget(
        chapterIndex = snapshot.chapterIndex,
        chapterTitle = snapshot.chapterTitle,
        startCharOffset = selStart,
        endCharOffset = selEnd,
        quoteText = quote,
        anchorXPx = anchorXPx,
        anchorYPx = anchorYPx,
    )
}

fun updateSelectionEndpointFromPoint(
    target: LongPressedParagraphTarget,
    isStartHandle: Boolean,
    snapshot: PageSpreadSnapshot?,
    chapterText: String,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    tapXPx: Float,
    tapYPx: Float,
): LongPressedParagraphTarget {
    if (snapshot == null || chapterText.isEmpty()) return target
    val hitIdx = hitTestCharOffsetOnSpread(snapshot, chapterText, typography, viewportWidthPx, tapXPx, tapYPx)
    if (hitIdx < 0) return target
    val maxIdx = (chapterText.length - 1).coerceAtLeast(0)
    val anchorIdx = if (isStartHandle) {
        (target.endCharOffset - 1).coerceIn(0, maxIdx)
    } else {
        target.startCharOffset.coerceIn(0, maxIdx)
    }
    return buildSelectionTargetFromOffsets(
        snapshot = snapshot,
        chapterText = chapterText,
        anchorOffset = anchorIdx,
        currentOffset = hitIdx,
        anchorXPx = tapXPx,
        anchorYPx = tapYPx,
    ) ?: target
}

fun adjustSelectionRange(
    target: LongPressedParagraphTarget,
    chapterText: String,
    startDelta: Int,
    endDelta: Int,
): LongPressedParagraphTarget {
    if (chapterText.isEmpty()) return target
    var newStart = (target.startCharOffset + startDelta).coerceIn(0, (chapterText.length - 1).coerceAtLeast(0))
    var newEnd = (target.endCharOffset + endDelta).coerceIn(newStart + 1, chapterText.length)
    while (newStart < newEnd && chapterText[newStart] == '\n') newStart++
    while (newEnd > newStart && chapterText[newEnd - 1] == '\n') newEnd--
    if (newEnd <= newStart) return target
    val quote = chapterText.substring(newStart, newEnd).trim()
    if (quote.isEmpty()) return target
    return target.copy(startCharOffset = newStart, endCharOffset = newEnd, quoteText = quote)
}

fun expandSelectionToSentence(
    target: LongPressedParagraphTarget,
    chapterText: String,
): LongPressedParagraphTarget {
    if (chapterText.isEmpty()) return target
    var start = target.startCharOffset.coerceIn(0, (chapterText.length - 1).coerceAtLeast(0))
    var end = target.endCharOffset.coerceIn(start + 1, chapterText.length)
    while (start > 0 && !isSentenceEndChar(chapterText[start - 1])) start--
    while (end < chapterText.length && !isSentenceEndChar(chapterText[end])) end++
    if (end < chapterText.length && isSentenceEndChar(chapterText[end]) && chapterText[end] != '\n' && chapterText[end] != '\r') {
        end++
    }
    while (start < end && chapterText[start].isWhitespace()) start++
    while (end > start && chapterText[end - 1].isWhitespace()) end--
    if (end <= start) return target
    return target.copy(startCharOffset = start, endCharOffset = end, quoteText = chapterText.substring(start, end))
}

fun expandSelectionToParagraph(
    target: LongPressedParagraphTarget,
    chapterText: String,
): LongPressedParagraphTarget {
    if (chapterText.isEmpty()) return target
    var start = target.startCharOffset.coerceIn(0, (chapterText.length - 1).coerceAtLeast(0))
    var end = target.endCharOffset.coerceIn(start + 1, chapterText.length)
    while (start > 0 && chapterText[start - 1] != '\n') start--
    while (end < chapterText.length && chapterText[end] != '\n') end++
    while (start < end && chapterText[start].isWhitespace()) start++
    while (end > start && chapterText[end - 1].isWhitespace()) end--
    if (end <= start) return target
    return target.copy(startCharOffset = start, endCharOffset = end, quoteText = chapterText.substring(start, end))
}

fun computeSelectionRectsOnSpread(
    snapshot: PageSpreadSnapshot?,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    startCharOffset: Int,
    endCharOffset: Int,
): List<SelectionRect> {
    if (snapshot == null || snapshot.pages.isEmpty() || endCharOffset <= startCharOffset || viewportWidthPx <= 0f) {
        return emptyList()
    }
    val metrics = typography.resolveMetrics(viewportWidthPx)
    val originY = typography.safeTopPx + typography.paddingVerticalPx
    val rects = mutableListOf<SelectionRect>()
    for ((pageIdx, page) in snapshot.pages.withIndex()) {
        val colOriginX = if (pageIdx == 1) metrics.rightColX else metrics.leftColX
        var inferredLineStepPx = 0f
        for (i in 1 until page.lines.size) {
            val delta = page.lines[i].y - page.lines[i - 1].y
            if (delta > 8f && (inferredLineStepPx <= 0f || delta < inferredLineStepPx)) {
                inferredLineStepPx = delta
            }
        }
        val safeMult = typography.lineSpacingMultiplier.coerceAtLeast(1.0f)
        val fallbackLineH = (typography.fontSizeSp * safeMult).coerceAtLeast(16f)
        val fontPx = if (inferredLineStepPx > 8f) {
            (inferredLineStepPx / safeMult).coerceAtLeast(14f)
        } else {
            (fallbackLineH / safeMult).coerceAtLeast(14f)
        }
        for (line in page.lines) {
            if (line.endCharOffset <= startCharOffset || line.startCharOffset >= endCharOffset) continue
            val text = line.text
            if (text.isEmpty()) continue
            val localStart = (startCharOffset - line.startCharOffset).coerceIn(0, text.length)
            val localEnd = (endCharOffset - line.startCharOffset).coerceIn(localStart, text.length)
            if (localEnd <= localStart) continue
            val totalWeight = text.sumOf { charVisualWeight(it).toDouble() }.toFloat().coerceAtLeast(0.1f)
            var prefixWeight = 0f
            var endWeight = 0f
            for (i in text.indices) {
                val w = charVisualWeight(text[i])
                if (i < localStart) prefixWeight += w
                if (i < localEnd) endWeight += w
            }
            val lineW = resolveRenderedLineWidthPx(line)
            val left = colOriginX + line.x + (prefixWeight / totalWeight) * lineW
            val right = colOriginX + line.x + (endWeight / totalWeight) * lineW
            val top = originY + line.y - fontPx * 0.92f
            val bottom = originY + line.y + fontPx * 0.24f
            rects.add(SelectionRect(leftPx = left, topPx = top, rightPx = right.coerceAtLeast(left + 6f), bottomPx = bottom))
        }
    }
    return rects
}

/**
 * Computes a viewport-relative Y offset (in px) for the floating selection action bar
 * so that it avoids overlapping the selected text rects and bottom drag handles.
 */
fun computeSelectionActionBarTopPx(
    selectionRects: List<SelectionRect>,
    barHeightPx: Float,
    viewportHeightPx: Float,
    topSafeInsetPx: Float,
    bottomSafeInsetPx: Float,
    gapPx: Float,
    handleClearancePx: Float,
): Float {
    val safeTop = topSafeInsetPx + gapPx
    val safeBottom = (viewportHeightPx - bottomSafeInsetPx - gapPx).coerceAtLeast(safeTop + barHeightPx)
    if (selectionRects.isEmpty() || viewportHeightPx <= 0f) {
        return (safeTop + gapPx * 4f).coerceAtMost((safeBottom - barHeightPx).coerceAtLeast(safeTop))
    }
    val minTop = selectionRects.minOf { it.topPx }
    val maxBottom = selectionRects.maxOf { it.bottomPx }

    // 1. Prefer strictly above the selection
    val aboveTop = minTop - gapPx - barHeightPx
    if (aboveTop >= safeTop) {
        return aboveTop
    }

    // 2. Next prefer strictly below the bottom selection handles
    val belowHandlesTop = maxBottom + handleClearancePx + gapPx
    if (belowHandlesTop + barHeightPx <= safeBottom) {
        return belowHandlesTop
    }

    // 3. Next prefer strictly below the selected text (even if handles are tight)
    val belowTextTop = maxBottom + gapPx
    if (belowTextTop + barHeightPx <= safeBottom) {
        return belowTextTop
    }

    // 4. Fallback when selection spans almost the whole viewport: dock to the side with less overlap
    val topDock = safeTop
    val bottomDock = (safeBottom - barHeightPx).coerceAtLeast(safeTop)
    val topOverlap = (minOf(topDock + barHeightPx, maxBottom) - maxOf(topDock, minTop)).coerceAtLeast(0f)
    val bottomOverlap = (minOf(bottomDock + barHeightPx, maxBottom) - maxOf(bottomDock, minTop)).coerceAtLeast(0f)
    return if (topOverlap <= bottomOverlap) topDock else bottomDock
}

fun shouldAutoTurnNextPageForSelection(
    snapshot: PageSpreadSnapshot?,
    chapterText: String,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    viewportHeightPx: Float,
    pointerXPx: Float,
    pointerYPx: Float,
    edgeZonePx: Float,
): Boolean {
    if (snapshot == null || snapshot.pages.isEmpty() || chapterText.isEmpty() || viewportWidthPx <= 0f || viewportHeightPx <= 0f) {
        return false
    }
    val spreadEnd = snapshot.pages.last().endCharOffset
    if (spreadEnd >= chapterText.length) {
        return false
    }
    val bottomTriggerY = viewportHeightPx - typography.safeBottomPx - typography.paddingVerticalPx - edgeZonePx
    if (pointerYPx < bottomTriggerY) {
        return false
    }
    val metrics = typography.resolveMetrics(viewportWidthPx)
    if (metrics.columnCount >= 2 && snapshot.pages.size > 1 && pointerXPx < metrics.spineX) {
        return false
    }
    return true
}

fun hasBookmarkOnSpread(
    bookmarks: List<BookBookmarkRecord>,
    chapterIndex: Int,
    snapshot: PageSpreadSnapshot?,
    cfi: String? = null,
): Boolean {
    val firstPage = snapshot?.pages?.firstOrNull()
    val lastPage = snapshot?.pages?.lastOrNull()
    val pageStart = firstPage?.startCharOffset ?: 0
    val pageEnd = lastPage?.endCharOffset ?: Int.MAX_VALUE
    return bookmarks.any { bm ->
        if (bm.deleted || bm.chapterIndex != chapterIndex) {
            false
        } else if (!cfi.isNullOrBlank() && !bm.cfi.isNullOrBlank()) {
            bm.cfi == cfi
        } else {
            bm.charOffset in pageStart..pageEnd
        }
    }
}

fun formatAnnotationTime(epochMs: Long): String {
    if (epochMs <= 0L) return ""
    return SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(epochMs))
}

data class HighlightContextWindow(
    val prefix: String,
    val suffix: String,
)

fun extractHighlightContext(
    chapterText: String,
    startCharOffset: Int,
    endCharOffset: Int,
    windowLen: Int = 16,
): HighlightContextWindow {
    if (chapterText.isEmpty() || startCharOffset >= endCharOffset) {
        return HighlightContextWindow("", "")
    }
    val safeStart = startCharOffset.coerceIn(0, chapterText.length)
    val safeEnd = endCharOffset.coerceIn(safeStart, chapterText.length)
    val pStart = (safeStart - windowLen).coerceAtLeast(0)
    val sEnd = (safeEnd + windowLen).coerceAtMost(chapterText.length)
    return HighlightContextWindow(
        prefix = chapterText.substring(pStart, safeStart).replace("\r", "").replace("\n", " "),
        suffix = chapterText.substring(safeEnd, sEnd).replace("\r", "").replace("\n", " "),
    )
}

fun hitTestHighlightOnSpread(
    snapshot: PageSpreadSnapshot?,
    highlights: List<com.omnireader.core.model.HighlightNoteRecord>,
    typography: TypographyConfig,
    viewportWidthPx: Float,
    tapXPx: Float,
    tapYPx: Float,
): com.omnireader.core.model.HighlightNoteRecord? {
    if (snapshot == null || snapshot.pages.isEmpty() || highlights.isEmpty() || viewportWidthPx <= 0f) {
        return null
    }
    val chapterHls = highlights.filter { !it.deleted && it.chapterIndex == snapshot.chapterIndex }
    if (chapterHls.isEmpty()) return null
    val padPx = 10f
    for (hl in chapterHls) {
        val rects = computeSelectionRectsOnSpread(
            snapshot = snapshot,
            typography = typography,
            viewportWidthPx = viewportWidthPx,
            startCharOffset = hl.startCharOffset,
            endCharOffset = hl.endCharOffset,
        )
        for (i in rects.indices) {
            val r = rects[i]
            val extraRight = if (i == rects.lastIndex && hl.noteText.isNotBlank()) 28f else padPx
            if (tapXPx >= r.leftPx - padPx && tapXPx <= r.rightPx + extraRight &&
                tapYPx >= r.topPx - padPx && tapYPx <= r.bottomPx + padPx
            ) {
                return hl
            }
        }
    }
    return null
}

data class ReanchoredHighlightRange(
    val startCharOffset: Int,
    val endCharOffset: Int,
    val healed: Boolean,
)

private fun scoreContextMatch(
    chapterText: String,
    candidateStart: Int,
    candidateEnd: Int,
    contextPrefix: String,
    contextSuffix: String,
    originalStart: Int,
): Int {
    var score = 0
    if (contextPrefix.isNotEmpty() && candidateStart > 0) {
        val normPrefix = contextPrefix.replace("\r", "").replace("\n", " ")
        val lookLen = normPrefix.length.coerceAtMost(candidateStart)
        val actual = chapterText.substring(candidateStart - lookLen, candidateStart).replace("\r", "").replace("\n", " ")
        var matched = 0
        var i = actual.length - 1
        var j = normPrefix.length - 1
        while (i >= 0 && j >= 0 && actual[i] == normPrefix[j]) {
            matched++
            i--
            j--
        }
        score += matched * 3
    }
    if (contextSuffix.isNotEmpty() && candidateEnd < chapterText.length) {
        val normSuffix = contextSuffix.replace("\r", "").replace("\n", " ")
        val lookLen = normSuffix.length.coerceAtMost(chapterText.length - candidateEnd)
        val actual = chapterText.substring(candidateEnd, candidateEnd + lookLen).replace("\r", "").replace("\n", " ")
        var matched = 0
        val limit = minOf(actual.length, normSuffix.length)
        while (matched < limit && actual[matched] == normSuffix[matched]) {
            matched++
        }
        score += matched * 3
    }
    score -= abs(candidateStart - originalStart) / 1000
    return score
}

/**
 * Resolves a highlight's [startCharOffset, endCharOffset) against [chapterText], self-healing
 * drifted offsets via exact quote search + prefix/suffix context scoring, and falling back to
 * whitespace-normalized matching when text purification or encoding changed spacing.
 */
fun resolveHighlightRangeInChapter(
    chapterText: String,
    note: com.omnireader.core.model.HighlightNoteRecord,
): ReanchoredHighlightRange? {
    if (chapterText.isEmpty()) return null
    val len = chapterText.length
    val quote = note.quoteText.trim()
    val rawStart = note.startCharOffset
    val rawEnd = note.endCharOffset

    // 1. Fast path: exact match at stored offsets
    if (rawStart in 0 until len && rawEnd in (rawStart + 1)..len) {
        val slice = chapterText.substring(rawStart, rawEnd)
        if (quote.isEmpty() || slice == quote || slice.trim() == quote) {
            return ReanchoredHighlightRange(rawStart, rawEnd, healed = false)
        }
    }

    // 2. Exact substring search with contextPrefix/contextSuffix scoring
    if (quote.isNotEmpty()) {
        var bestStart = -1
        var bestScore = Int.MIN_VALUE
        var searchFrom = 0
        while (searchFrom <= len - quote.length) {
            val found = chapterText.indexOf(quote, searchFrom)
            if (found < 0) break
            val score = scoreContextMatch(
                chapterText = chapterText,
                candidateStart = found,
                candidateEnd = found + quote.length,
                contextPrefix = note.contextPrefix,
                contextSuffix = note.contextSuffix,
                originalStart = rawStart,
            )
            if (score > bestScore) {
                bestScore = score
                bestStart = found
            }
            searchFrom = found + 1
        }
        if (bestStart >= 0) {
            val healed = bestStart != rawStart || (bestStart + quote.length) != rawEnd
            return ReanchoredHighlightRange(bestStart, bestStart + quote.length, healed = healed)
        }

        // 3. Whitespace-normalized fuzzy match with index mapping back to chapterText
        val normQuote = quote.replace(Regex("\\s+"), " ").trim()
        if (normQuote.length >= 2) {
            val normChars = StringBuilder(len)
            val indexMap = IntArray(len)
            var outLen = 0
            var prevSpace = false
            for (i in 0 until len) {
                val ch = chapterText[i]
                if (ch.isWhitespace()) {
                    if (!prevSpace && outLen > 0) {
                        normChars.append(' ')
                        indexMap[outLen++] = i
                        prevSpace = true
                    }
                } else {
                    normChars.append(ch)
                    indexMap[outLen++] = i
                    prevSpace = false
                }
            }
            val normChapter = normChars.toString()
            var bestOrigStart = -1
            var bestOrigEnd = -1
            var bestNormScore = Int.MIN_VALUE
            var normFrom = 0
            while (normFrom <= normChapter.length - normQuote.length) {
                val found = normChapter.indexOf(normQuote, normFrom)
                if (found < 0) break
                val origStart = indexMap[found]
                val lastNormIdx = (found + normQuote.length - 1).coerceAtMost(outLen - 1)
                val origEnd = (indexMap[lastNormIdx] + 1).coerceAtMost(len)
                val score = scoreContextMatch(
                    chapterText = chapterText,
                    candidateStart = origStart,
                    candidateEnd = origEnd,
                    contextPrefix = note.contextPrefix,
                    contextSuffix = note.contextSuffix,
                    originalStart = rawStart,
                )
                if (score > bestNormScore) {
                    bestNormScore = score
                    bestOrigStart = origStart
                    bestOrigEnd = origEnd
                }
                normFrom = found + 1
            }
            if (bestOrigStart >= 0 && bestOrigEnd > bestOrigStart) {
                return ReanchoredHighlightRange(bestOrigStart, bestOrigEnd, healed = true)
            }
        }
    }

    // 4. Clamped fallback
    val clampedStart = rawStart.coerceIn(0, (len - 1).coerceAtLeast(0))
    val clampedEnd = rawEnd.coerceIn(clampedStart + 1, len)
    return if (clampedEnd > clampedStart) ReanchoredHighlightRange(clampedStart, clampedEnd, healed = false) else null
}

/**
 * Returns highlights with drifted offsets for [chapterIndex] transparently re-anchored against [chapterText].
 */
fun reanchorChapterHighlights(
    chapterText: String,
    highlights: List<com.omnireader.core.model.HighlightNoteRecord>,
    chapterIndex: Int,
): List<com.omnireader.core.model.HighlightNoteRecord> {
    if (chapterText.isEmpty() || highlights.isEmpty()) return highlights
    var anyChanged = false
    val out = ArrayList<com.omnireader.core.model.HighlightNoteRecord>(highlights.size)
    for (hl in highlights) {
        if (!hl.deleted && hl.chapterIndex == chapterIndex) {
            val resolved = resolveHighlightRangeInChapter(chapterText, hl)
            if (resolved != null && resolved.healed) {
                anyChanged = true
                out.add(hl.copy(startCharOffset = resolved.startCharOffset, endCharOffset = resolved.endCharOffset))
                continue
            }
        }
        out.add(hl)
    }
    return if (anyChanged) out else highlights
}

/**
 * Extends [target]'s end offset past the end of [snapshot] into the following page in the same chapter.
 */
fun extendSelectionToNextPage(
    target: LongPressedParagraphTarget,
    chapterText: String,
    snapshot: PageSpreadSnapshot?,
): LongPressedParagraphTarget {
    if (chapterText.isEmpty()) return target
    val spreadEnd = snapshot?.pages?.lastOrNull()?.endCharOffset ?: target.endCharOffset
    val baseEnd = maxOf(target.endCharOffset, spreadEnd).coerceIn(target.startCharOffset + 1, chapterText.length)
    if (baseEnd >= chapterText.length) return target
    // Extend to next sentence boundary within 120 chars, or +40 chars
    var newEnd = (baseEnd + 1).coerceAtMost(chapterText.length)
    val searchLimit = (baseEnd + 120).coerceAtMost(chapterText.length)
    var foundSentence = false
    while (newEnd < searchLimit) {
        if (isSentenceEndChar(chapterText[newEnd - 1])) {
            foundSentence = true
            break
        }
        newEnd++
    }
    if (!foundSentence) {
        newEnd = (baseEnd + 40).coerceAtMost(chapterText.length)
    }
    while (newEnd > target.startCharOffset + 1 && chapterText[newEnd - 1].isWhitespace()) newEnd--
    if (newEnd <= target.endCharOffset) return target
    val quote = chapterText.substring(target.startCharOffset.coerceAtLeast(0), newEnd).trim()
    if (quote.isEmpty()) return target
    return target.copy(endCharOffset = newEnd, quoteText = quote)
}

/**
 * Extends [target]'s start offset before the start of [snapshot] into the preceding page in the same chapter.
 */
fun extendSelectionToPrevPage(
    target: LongPressedParagraphTarget,
    chapterText: String,
    snapshot: PageSpreadSnapshot?,
): LongPressedParagraphTarget {
    if (chapterText.isEmpty()) return target
    val spreadStart = snapshot?.pages?.firstOrNull()?.startCharOffset ?: target.startCharOffset
    val baseStart = minOf(target.startCharOffset, spreadStart).coerceIn(0, (target.endCharOffset - 1).coerceAtLeast(0))
    if (baseStart <= 0) return target
    var newStart = (baseStart - 1).coerceAtLeast(0)
    val searchLimit = (baseStart - 120).coerceAtLeast(0)
    var foundSentence = false
    while (newStart > searchLimit) {
        if (isSentenceEndChar(chapterText[newStart - 1])) {
            foundSentence = true
            break
        }
        newStart--
    }
    if (!foundSentence) {
        newStart = (baseStart - 40).coerceAtLeast(0)
    }
    while (newStart < target.endCharOffset - 1 && chapterText[newStart].isWhitespace()) newStart++
    if (newStart >= target.startCharOffset) return target
    val quote = chapterText.substring(newStart, target.endCharOffset.coerceAtMost(chapterText.length)).trim()
    if (quote.isEmpty()) return target
    return target.copy(startCharOffset = newStart, quoteText = quote)
}

fun copyTextToClipboard(context: Context, label: String, text: String): Boolean {
    return runCatching {
        val mgr = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        mgr.setPrimaryClip(ClipData.newPlainText(label, text))
        true
    }.getOrDefault(false)
}
