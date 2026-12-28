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

fun copyTextToClipboard(context: Context, label: String, text: String): Boolean {
    return runCatching {
        val mgr = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        mgr.setPrimaryClip(ClipData.newPlainText(label, text))
        true
    }.getOrDefault(false)
}
