package com.omnireader.feature.ui.reader

import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path as AndroidPath
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.engine.reader.txt.PageSpreadSnapshot
import com.omnireader.engine.reader.txt.RenderedLine
import com.omnireader.engine.reader.txt.TextMeasurer
import com.omnireader.engine.reader.txt.TypographyConfig
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal fun drawJustifiedLine(
    canvas: Canvas,
    line: RenderedLine,
    originX: Float,
    originY: Float,
    baseLetterSpacingPx: Float,
    bodyPaint: Paint,
    colWidthPx: Float = 0f,
    metaColorInt: Int = 0,
) {
    val y = originY + line.y
    val metaColor = if (metaColorInt != 0) metaColorInt else bodyPaint.color

    // 1. Horizontal rule (<hr>)
    if (line.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.HR) {
        val prevColor = bodyPaint.color
        val prevAlpha = bodyPaint.alpha
        val ruleW = (if (colWidthPx > 1f) colWidthPx else (canvas.width - originX * 2f).coerceAtLeast(40f)) * 0.44f
        val ruleLeft = originX + ((if (colWidthPx > 1f) colWidthPx else (canvas.width - originX * 2f)) - ruleW) * 0.5f
        val ruleH = max(1.5f, bodyPaint.textSize * 0.06f)
        bodyPaint.color = metaColor
        bodyPaint.alpha = 115
        canvas.drawRect(ruleLeft, y - ruleH * 0.5f, ruleLeft + ruleW, y + ruleH * 0.5f, bodyPaint)
        bodyPaint.color = prevColor
        bodyPaint.alpha = prevAlpha
        return
    }

    // 2. Blockquote vertical accent bar
    if (line.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.BLOCKQUOTE) {
        val prevColor = bodyPaint.color
        val prevAlpha = bodyPaint.alpha
        val barX = originX + bodyPaint.textSize * 0.25f
        val barW = max(3f, bodyPaint.textSize * 0.14f)
        bodyPaint.color = metaColor
        bodyPaint.alpha = 140
        canvas.drawRect(
            barX,
            y - bodyPaint.textSize * 0.95f,
            barX + barW,
            y + bodyPaint.textSize * 0.35f,
            bodyPaint,
        )
        bodyPaint.color = prevColor
        bodyPaint.alpha = prevAlpha
    }

    val origSize = bodyPaint.textSize
    val origBold = bodyPaint.isFakeBoldText
    val origSkew = bodyPaint.textSkewX
    val origColor = bodyPaint.color
    try {
        if (line.fontScale != 1f) {
            bodyPaint.textSize = origSize * line.fontScale
        }
        if (line.isBold) {
            bodyPaint.isFakeBoldText = true
        }
        if (line.isMetaColor && metaColorInt != 0) {
            bodyPaint.color = metaColorInt
        }

        val totalSpacing = baseLetterSpacingPx + line.extraLetterSpacingPx
        val spans = line.inlineSpans
        if (spans.isEmpty()) {
            if (totalSpacing <= 0.05f || line.text.length <= 1) {
                canvas.drawText(line.text, originX + line.x, y, bodyPaint)
            } else {
                var curX = originX + line.x
                val text = line.text
                for (i in text.indices) {
                    val ch = text.substring(i, i + 1)
                    canvas.drawText(ch, curX, y, bodyPaint)
                    curX += bodyPaint.measureText(ch) + totalSpacing
                }
            }
        } else {
            // Render inline bold/italic runs cleanly without disturbing line geometry
            var curX = originX + line.x
            val text = line.text
            for (i in text.indices) {
                var chBold = line.isBold
                var chItalic = false
                for (sp in spans) {
                    if (i >= sp.start && i < sp.end) {
                        if (sp.bold) chBold = true
                        if (sp.italic) chItalic = true
                    }
                }
                bodyPaint.isFakeBoldText = chBold
                bodyPaint.textSkewX = if (chItalic) -0.22f else 0f
                val ch = text.substring(i, i + 1)
                canvas.drawText(ch, curX, y, bodyPaint)
                curX += bodyPaint.measureText(ch) + if (i < text.lastIndex) totalSpacing else 0f
            }
        }
    } finally {
        bodyPaint.textSize = origSize
        bodyPaint.isFakeBoldText = origBold
        bodyPaint.textSkewX = origSkew
        bodyPaint.color = origColor
    }
}

internal fun fitTextEllipsis(text: String, maxWidthPx: Float, paint: Paint): String {
    if (text.isEmpty() || maxWidthPx <= 0f || paint.measureText(text) <= maxWidthPx) return text
    val ellipsis = "…"
    val elW = paint.measureText(ellipsis)
    var end = text.length
    while (end > 0 && paint.measureText(text, 0, end) + elW > maxWidthPx) {
        end--
    }
    return text.substring(0, end) + ellipsis
}

internal fun drawSpreadToOffscreenCanvas(
    canvas: Canvas,
    widthPx: Float,
    heightPx: Float,
    snapshot: PageSpreadSnapshot,
    typography: TypographyConfig,
    resolvedColors: ResolvedTxtThemeColors,
    bodyPaint: Paint,
    metaPaint: Paint,
    highlights: List<HighlightNoteRecord> = emptyList(),
    searchPulseChapter: Int = -1,
    searchPulseStart: Int = -1,
    searchPulseEnd: Int = -1,
    ttsHighlightChapter: Int = -1,
    ttsHighlightStart: Int = -1,
    ttsHighlightEnd: Int = -1,
    illustrationCache: EpubIllustrationBitmapCache? = null,
    density: Float = 1f,
) {
    canvas.drawColor(resolvedColors.bgInt)

    val metrics = typography.resolveMetrics(widthPx)
    val usableW = (widthPx - metrics.outerMargin * 2f).coerceAtLeast(1f)
    val safeTop = typography.safeTopPx
    val safeBottom = typography.safeBottomPx
    val headerY = safeTop + typography.paddingVerticalPx * 0.62f
    val headerText = fitTextEllipsis(snapshot.chapterTitle, usableW, metaPaint)
    canvas.drawText(headerText, metrics.outerMargin, headerY, metaPaint)

    val chapterHighlights = highlights.filter { !it.deleted && it.chapterIndex == snapshot.chapterIndex }
    val hasSearchPulse = searchPulseChapter == snapshot.chapterIndex && searchPulseStart >= 0 && searchPulseEnd > searchPulseStart
    val hasTtsHighlight = ttsHighlightChapter == snapshot.chapterIndex && ttsHighlightStart >= 0 && ttsHighlightEnd > ttsHighlightStart
    val isDark = resolvedColors.isDark
    val highlightFillPaint = if (chapterHighlights.isNotEmpty() || hasSearchPulse || hasTtsHighlight) Paint() else null
    val colWidth = metrics.columnWidth
    val maxCols = metrics.columnCount
    snapshot.pages.take(maxCols).forEachIndexed { colIdx, page ->
        val originX = if (maxCols == 2 && colIdx == 1) {
            metrics.rightColX
        } else {
            metrics.leftColX
        }
        val originY = safeTop + typography.paddingVerticalPx
        for (line in page.lines) {
            val matchedHl = if (chapterHighlights.isNotEmpty()) {
                chapterHighlights.firstOrNull { hl ->
                    hl.startCharOffset < line.endCharOffset && hl.endCharOffset > line.startCharOffset
                }
            } else {
                null
            }
            val lineHitPulse = hasSearchPulse &&
                searchPulseStart < line.endCharOffset &&
                searchPulseEnd > line.startCharOffset
            val lineHitTts = hasTtsHighlight &&
                ttsHighlightStart < line.endCharOffset &&
                ttsHighlightEnd > line.startCharOffset
            if (highlightFillPaint != null && (matchedHl != null || lineHitPulse || lineHitTts)) {
                val topY = originY + line.y - bodyPaint.textSize * 0.92f
                val bottomY = originY + line.y + bodyPaint.textSize * 0.24f
                val lineW = max(bodyPaint.textSize * 0.8f, line.contentWidthPx).coerceAtMost(colWidth)
                if (matchedHl != null) {
                    val opt = resolveAnnotationColorOption(matchedHl.color)
                    highlightFillPaint.color = if (isDark) opt.fillDarkInt else opt.fillLightInt
                    canvas.drawRect(originX + line.x - 2f, topY, originX + line.x + lineW + 2f, bottomY, highlightFillPaint)
                    highlightFillPaint.color = opt.underlineInt
                    canvas.drawRect(originX + line.x - 2f, bottomY - 2.5f, originX + line.x + lineW + 2f, bottomY, highlightFillPaint)
                }
                if (lineHitTts) {
                    highlightFillPaint.color = if (isDark) AndroidColor.parseColor("#2A3B9EFF") else AndroidColor.parseColor("#1A1B88EE")
                    canvas.drawRect(originX + line.x - 2f, topY, originX + line.x + lineW + 2f, bottomY, highlightFillPaint)
                }
                if (lineHitPulse) {
                    highlightFillPaint.color = AndroidColor.argb(66, 27, 136, 238)
                    canvas.drawRect(originX + line.x - 3f, topY, originX + line.x + lineW + 3f, bottomY, highlightFillPaint)
                }
            }
            drawJustifiedLine(
                canvas = canvas,
                line = line,
                originX = originX,
                originY = originY,
                baseLetterSpacingPx = typography.letterSpacingPx,
                bodyPaint = bodyPaint,
                colWidthPx = colWidth,
                metaColorInt = resolvedColors.metaInt,
            )
        }
        if (page.images.isNotEmpty()) {
            val placeholderBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (isDark) AndroidColor.argb(40, 255, 255, 255) else AndroidColor.argb(18, 0, 0, 0)
                style = Paint.Style.FILL
            }
            val imgBitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                if (isDark) {
                    val cm = ColorMatrix().apply { setScale(0.84f, 0.84f, 0.84f, 1.0f) }
                    colorFilter = ColorMatrixColorFilter(cm)
                }
            }
            val clipPath = AndroidPath()
            val dstRect = RectF()
            val srcRect = Rect()
            for (img in page.images) {
                val left = originX + img.x
                val top = originY + img.y
                dstRect.set(left, top, left + img.width, top + img.height)
                val cachedBmp = illustrationCache?.getCachedBitmap(
                    relPath = img.relPath,
                    targetWidthPx = img.width.roundToInt(),
                    targetHeightPx = img.height.roundToInt(),
                )
                if (cachedBmp != null && !cachedBmp.isRecycled) {
                    clipPath.reset()
                    clipPath.addRoundRect(dstRect, 12f, 12f, AndroidPath.Direction.CW)
                    canvas.save()
                    canvas.clipPath(clipPath)
                    srcRect.set(0, 0, cachedBmp.width, cachedBmp.height)
                    canvas.drawBitmap(cachedBmp, srcRect, dstRect, imgBitmapPaint)
                    canvas.restore()
                } else {
                    canvas.drawRoundRect(dstRect, 12f, 12f, placeholderBgPaint)
                    val failed = illustrationCache?.isDecodeFailed(
                        relPath = img.relPath,
                        targetWidthPx = img.width.roundToInt(),
                        targetHeightPx = img.height.roundToInt(),
                    ) == true
                    val label = img.altText.ifBlank { if (failed) "插图暂不支持显示" else "插图加载中…" }
                    val clipped = fitTextEllipsis(label, (img.width - 24f).coerceAtLeast(24f), metaPaint)
                    val labelW = metaPaint.measureText(clipped)
                    canvas.drawText(
                        clipped,
                        dstRect.centerX() - labelW / 2f,
                        dstRect.centerY() + metaPaint.textSize * 0.35f,
                        metaPaint,
                    )
                }
            }
        }
    }

    val footerRight = "${snapshot.spreadNumber} / ${snapshot.totalSpreads}   ${snapshot.progressPercent}%"
    val rightWidth = metaPaint.measureText(footerRight)
    val titleMaxW = computeFooterTitleMaxWidthPx(usableW, colWidth, rightWidth, typography.columnCount)
    val footerLeft = fitTextEllipsis(
        snapshot.bookTitle.ifEmpty { snapshot.chapterTitle },
        titleMaxW,
        metaPaint,
    )
    val footerY = heightPx - safeBottom - typography.paddingVerticalPx * 0.30f
    canvas.drawText(footerLeft, metrics.outerMargin, footerY, metaPaint)
    canvas.drawText(footerRight, widthPx - metrics.outerMargin - rightWidth, footerY, metaPaint)

    if (maxCols == 2) {
        val safeDensity = if (density.isFinite() && density > 0f) density else 1f
        val spineW = (BOOK_SPINE_GUTTER_WIDTH_DP * safeDensity).coerceAtLeast(16f)
        val spineLeft = (widthPx - spineW) * 0.5f
        val spinePeak = computeCenterSpinePeakAlpha(isDark, resolvedColors.wireValue)
        val spineRgb = if (isDark) 0x000000 else 0x111111
        val spinePaint = Paint(Paint.ANTI_ALIAS_FLAG)
        spinePaint.shader = LinearGradient(
            spineLeft,
            0f,
            spineLeft + spineW,
            0f,
            intArrayOf(
                AndroidColor.TRANSPARENT,
                argbFromAlphaRgb(spinePeak * 0.42f, spineRgb),
                argbFromAlphaRgb(spinePeak, spineRgb),
                argbFromAlphaRgb(spinePeak * 0.32f, spineRgb),
                AndroidColor.TRANSPARENT,
            ),
            CENTER_SPINE_GUTTER_POS,
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(spineLeft, 0f, spineLeft + spineW, heightPx, spinePaint)
    }
}

internal fun isBackgroundRasterResultValid(
    resultGeneration: Long,
    activeGeneration: Long,
    expectedKey: String?,
    targetKey: String,
    hasCurrentSlot: Boolean,
): Boolean = resultGeneration == activeGeneration &&
    expectedKey != null &&
    expectedKey == targetKey &&
    hasCurrentSlot

internal fun computeFooterTitleMaxWidthPx(
    usableWidthPx: Float,
    columnWidthPx: Float,
    rightWidthPx: Float,
    columnCount: Int,
): Float {
    val availableCap = (usableWidthPx - rightWidthPx - 16f).coerceAtLeast(1f)
    val ratioCap = if (columnCount == 2) columnWidthPx * 0.85f else usableWidthPx * 0.60f
    return min(availableCap, ratioCap.coerceAtLeast(1f))
}

internal class AndroidTextMeasurer(
    private val paint: Paint,
) : TextMeasurer {
    override val lineHeightPx: Float
        get() {
            val fm = paint.fontMetrics
            return (fm.descent - fm.ascent).coerceAtLeast(paint.textSize)
        }

    override fun measureCharWidth(ch: Char): Float =
        paint.measureText(ch.toString())

    override fun measureTextWidth(text: String): Float =
        paint.measureText(text)
}
