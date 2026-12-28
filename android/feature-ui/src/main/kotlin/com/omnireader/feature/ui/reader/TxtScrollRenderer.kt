package com.omnireader.feature.ui.reader

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.engine.reader.txt.ScrollChapterStream
import com.omnireader.engine.reader.txt.TxtScrollStreamBuilder
import com.omnireader.engine.reader.txt.TypographyConfig
import kotlin.math.roundToInt

internal fun drawScrollCompositeToCanvas(
    canvas: Canvas,
    width: Float,
    height: Float,
    prevBmp: Bitmap?,
    curBmp: Bitmap,
    nextBmp: Bitmap?,
    scrollOffsetPx: Float,
    bgInt: Int,
    paint: Paint,
    bgPaint: Paint,
) {
    bgPaint.color = bgInt
    canvas.drawRect(0f, 0f, width, height, bgPaint)
    canvas.save()
    canvas.clipRect(0f, 0f, width, height)
    if (scrollOffsetPx > 0.5f && prevBmp != null && !prevBmp.isRecycled) {
        canvas.drawBitmap(prevBmp, 0f, scrollOffsetPx - height, paint)
    }
    canvas.drawBitmap(curBmp, 0f, scrollOffsetPx, paint)
    if (scrollOffsetPx < -0.5f && nextBmp != null && !nextBmp.isRecycled) {
        canvas.drawBitmap(nextBmp, 0f, scrollOffsetPx + height, paint)
    }
    canvas.restore()
}

data class AndroidScrollRenderContext(
    val prevStream: ScrollChapterStream?,
    val curStream: ScrollChapterStream,
    val nextStream: ScrollChapterStream?,
    val bookTitle: String,
    val progressLabel: String,
    val highlights: List<HighlightNoteRecord> = emptyList(),
    val illustrationCache: EpubIllustrationBitmapCache? = null,
)

internal fun scrollPagesMatchChapter(
    chapterIndex: Int,
    pages: List<com.omnireader.engine.reader.txt.RenderedPage>,
): Boolean = pages.isEmpty() || pages.first().chapterIndex == chapterIndex

class AndroidScrollStreamCache {
    private var cachedSig: String = ""
    private val chapterStreams = HashMap<Int, ScrollChapterStream>(4)

    fun getOrBuild(
        chapterIndex: Int,
        chapterTitle: String,
        pages: List<com.omnireader.engine.reader.txt.RenderedPage>,
        typography: TypographyConfig,
        lineHeightPx: Float,
        illustrationRevision: Int = 0,
    ): ScrollChapterStream {
        val sig = "${typography.signatureKey()}|img=$illustrationRevision"
        if (sig != cachedSig) {
            cachedSig = sig
            chapterStreams.clear()
        }
        val existing = chapterStreams[chapterIndex]
        if (existing != null && existing.chapterTitle == chapterTitle && (existing.lines.isNotEmpty() || pages.isEmpty())) {
            return existing
        }
        val built = TxtScrollStreamBuilder.buildChapterStream(
            chapterIndex = chapterIndex,
            chapterTitle = chapterTitle,
            pages = pages,
            lineHeightPx = lineHeightPx,
            paragraphSpacingPx = typography.paragraphSpacingPx,
        )
        if (!scrollPagesMatchChapter(chapterIndex, pages)) {
            return built
        }
        if (chapterStreams.size >= 5) {
            chapterStreams.clear()
        }
        chapterStreams[chapterIndex] = built
        return built
    }

    fun buildContext(
        engine: com.omnireader.engine.reader.txt.TxtReaderEngine,
        bookTitle: String,
        bodyPaint: Paint,
        highlights: List<HighlightNoteRecord> = emptyList(),
        illustrationCache: EpubIllustrationBitmapCache? = null,
    ): AndroidScrollRenderContext? {
        val s = engine.state.value
        if (s.pages.isEmpty() || !scrollPagesMatchChapter(s.currentChapterIndex, s.pages)) return null
        val fm = bodyPaint.fontMetrics
        val lineH = (fm.descent - fm.ascent) * s.typography.lineSpacingMultiplier
        val imgRev = illustrationCache?.revision ?: 0
        val curStream = getOrBuild(
            chapterIndex = s.currentChapterIndex,
            chapterTitle = s.currentChapterTitle,
            pages = s.pages,
            typography = s.typography,
            lineHeightPx = lineH,
            illustrationRevision = imgRev,
        )
        val prevPair = engine.getCachedChapterPages(s.currentChapterIndex - 1)
        val prevStream = if (prevPair != null) {
            getOrBuild(s.currentChapterIndex - 1, prevPair.first, prevPair.second, s.typography, lineH, imgRev)
        } else {
            null
        }
        val nextPair = engine.getCachedChapterPages(s.currentChapterIndex + 1)
        val nextStream = if (nextPair != null) {
            getOrBuild(s.currentChapterIndex + 1, nextPair.first, nextPair.second, s.typography, lineH, imgRev)
        } else {
            null
        }
        val progressPct = ((engine.currentLocator.value?.progressRatio ?: 0.0) * 100.0).roundToInt().coerceIn(0, 100)
        val progressLabel = "${s.currentPageIndex + 1} / ${s.pages.size}  $progressPct%"
        return AndroidScrollRenderContext(
            prevStream = prevStream,
            curStream = curStream,
            nextStream = nextStream,
            bookTitle = bookTitle,
            progressLabel = progressLabel,
            highlights = highlights,
            illustrationCache = illustrationCache,
        )
    }
}

private fun drawStreamChapterBody(
    canvas: Canvas,
    stream: ScrollChapterStream,
    streamOriginY: Float,
    contentTop: Float,
    contentBottom: Float,
    originX: Float,
    typography: TypographyConfig,
    resolvedColors: ResolvedTxtThemeColors,
    bodyPaint: Paint,
    highlights: List<HighlightNoteRecord>,
    illustrationCache: EpubIllustrationBitmapCache?,
) {
    val localTop = contentTop - streamOriginY
    val localBottom = contentBottom - streamOriginY
    if (localBottom <= 0f || localTop >= stream.totalHeightPx) return

    val visibleRange = TxtScrollStreamBuilder.findVisibleLineRange(
        lines = stream.lines,
        viewTopY = localTop,
        viewBottomY = localBottom,
        lineHeightPx = stream.lineHeightPx,
    )
    val chapterHighlights = if (highlights.isNotEmpty()) {
        highlights.filter { !it.deleted && it.chapterIndex == stream.chapterIndex }
    } else {
        emptyList()
    }
    val hlPaint = if (chapterHighlights.isNotEmpty()) Paint(Paint.ANTI_ALIAS_FLAG) else null
    val hlStrokePaint = if (chapterHighlights.isNotEmpty()) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
    } else {
        null
    }
    val wavePath = if (chapterHighlights.isNotEmpty()) android.graphics.Path() else null
    val baseLetterSpacingPx = typography.letterSpacingPx

    if (!visibleRange.isEmpty()) {
        for (i in visibleRange) {
            val item = stream.lines[i]
            val line = item.line
            val colW = line.targetWidthPx.takeIf { it > 0f } ?: (canvas.width - originX * 2f)
            if (hlPaint != null && hlStrokePaint != null && wavePath != null) {
                val baselineY = streamOriginY + item.yPx
                val topY = baselineY + bodyPaint.ascent() * 0.96f
                val botY = baselineY + bodyPaint.descent() * 1.15f
                for (hl in chapterHighlights) {
                    if (hl.startCharOffset < line.endCharOffset && hl.endCharOffset > line.startCharOffset) {
                        drawLineHighlightSpan(
                            canvas = canvas,
                            line = line,
                            hl = hl,
                            originX = originX,
                            baselineY = baselineY,
                            topY = topY,
                            bottomY = botY,
                            colWidthPx = colW,
                            baseLetterSpacingPx = baseLetterSpacingPx,
                            bodyPaint = bodyPaint,
                            fillPaint = hlPaint,
                            strokePaint = hlStrokePaint,
                            wavePath = wavePath,
                            isDark = resolvedColors.isDark,
                        )
                    }
                }
            }
            drawJustifiedLine(
                canvas = canvas,
                line = line,
                originX = originX,
                originY = streamOriginY + item.yPx - line.y,
                baseLetterSpacingPx = baseLetterSpacingPx,
                bodyPaint = bodyPaint,
                colWidthPx = colW,
                metaColorInt = resolvedColors.metaInt,
            )
        }
    }

    if (stream.images.isNotEmpty()) {
        val placeholderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (resolvedColors.isDark) 0x1AFFFFFF else 0x0F000000
            style = Paint.Style.FILL
        }
        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = resolvedColors.metaInt
            textSize = (bodyPaint.textSize * 0.72f).coerceAtLeast(18f)
            textAlign = Paint.Align.CENTER
        }
        for (imgItem in stream.images) {
            val imgTop = streamOriginY + imgItem.yPx
            val imgBot = imgTop + imgItem.image.height
            if (imgBot < contentTop || imgTop > contentBottom) continue
            val dst = RectF(
                originX + imgItem.image.x,
                imgTop,
                originX + imgItem.image.x + imgItem.image.width,
                imgBot,
            )
            val bmp = illustrationCache?.getCachedBitmap(
                relPath = imgItem.image.relPath,
                targetWidthPx = imgItem.image.width.roundToInt(),
                targetHeightPx = imgItem.image.height.roundToInt(),
            )
            if (bmp != null && !bmp.isRecycled) {
                canvas.drawBitmap(bmp, null, dst, bodyPaint)
            } else {
                canvas.drawRoundRect(dst, 12f, 12f, placeholderPaint)
                val failed = illustrationCache?.isDecodeFailed(
                    relPath = imgItem.image.relPath,
                    targetWidthPx = imgItem.image.width.roundToInt(),
                    targetHeightPx = imgItem.image.height.roundToInt(),
                ) == true
                val label = imgItem.image.altText.ifBlank { if (failed) "插图暂不支持显示" else "插图加载中…" }
                canvas.drawText(label, dst.centerX(), dst.centerY() + labelPaint.textSize * 0.35f, labelPaint)
            }
        }
    }
}

internal fun drawScrollLineStreamToCanvas(
    canvas: Canvas,
    widthPx: Float,
    heightPx: Float,
    scrollContext: AndroidScrollRenderContext,
    streamScrollY: Float,
    typography: TypographyConfig,
    resolvedColors: ResolvedTxtThemeColors,
    bodyPaint: Paint,
    metaPaint: Paint,
    bgPaint: Paint,
    shaderPaint: Paint,
    density: Float,
) {
    bgPaint.color = resolvedColors.bgInt
    canvas.drawRect(0f, 0f, widthPx, heightPx, bgPaint)

    // Full-bleed pure waterfall: zero header, zero footer, zero fade masks, zero top/bottom safe-area bars.
    val (contentTop, contentBottom) = computeAndroidScrollWaterfallViewport(heightPx)
    val contentH = contentBottom - contentTop
    val originX = typography.paddingHorizontalPx

    canvas.save()
    canvas.clipRect(0f, contentTop, widthPx, contentBottom)
    val curOriginY = contentTop - streamScrollY
    if (streamScrollY < 0f && scrollContext.prevStream != null) {
        drawStreamChapterBody(
            canvas = canvas,
            stream = scrollContext.prevStream,
            streamOriginY = curOriginY - scrollContext.prevStream.totalHeightPx,
            contentTop = contentTop,
            contentBottom = contentBottom,
            originX = originX,
            typography = typography,
            resolvedColors = resolvedColors,
            bodyPaint = bodyPaint,
            highlights = scrollContext.highlights,
            illustrationCache = scrollContext.illustrationCache,
        )
    }
    drawStreamChapterBody(
        canvas = canvas,
        stream = scrollContext.curStream,
        streamOriginY = curOriginY,
        contentTop = contentTop,
        contentBottom = contentBottom,
        originX = originX,
        typography = typography,
        resolvedColors = resolvedColors,
        bodyPaint = bodyPaint,
        highlights = scrollContext.highlights,
        illustrationCache = scrollContext.illustrationCache,
    )
    if (streamScrollY + contentH > scrollContext.curStream.totalHeightPx && scrollContext.nextStream != null) {
        drawStreamChapterBody(
            canvas = canvas,
            stream = scrollContext.nextStream,
            streamOriginY = curOriginY + scrollContext.curStream.totalHeightPx,
            contentTop = contentTop,
            contentBottom = contentBottom,
            originX = originX,
            typography = typography,
            resolvedColors = resolvedColors,
            bodyPaint = bodyPaint,
            highlights = scrollContext.highlights,
            illustrationCache = scrollContext.illustrationCache,
        )
    }
    canvas.restore()
}

internal fun computeAndroidScrollWaterfallViewport(heightPx: Float): Pair<Float, Float> =
    0f to heightPx.coerceAtLeast(1f)

internal fun transparentColorWithSameRgb(bgInt: Int): Int = bgInt and 0x00FFFFFF
