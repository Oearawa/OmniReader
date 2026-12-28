package com.omnireader.feature.ui.reader

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path as AndroidPath
import android.graphics.Rect
import android.graphics.RectF
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.PageSlotIndex
import com.omnireader.core.model.ThreeSlotBufferPool
import com.omnireader.engine.reader.txt.PageSpreadSnapshot
import com.omnireader.engine.reader.txt.PageTurnFrameSnapshot
import com.omnireader.engine.reader.txt.TypographyConfig
import kotlin.math.abs

/**
 * Three-slot (`prev`, `current`, `next`) Android offscreen `Bitmap` cache reusing 3 fixed
 * bitmaps across page turns (rotating slots so only the newly vacated slot re-renders),
 * invalidating on typography/theme/resize changes, and explicitly recycling on exit.
 */
class AndroidTxtOffscreenSlotCache {
    private val pendingSnapshots = HashMap<String, PageSpreadSnapshot>(4)
    private var pendingTypography: TypographyConfig = TypographyConfig()
    private var pendingTheme: TxtThemePalette = TxtThemePalette.SEPIA
    private var pendingCustomTheme: CustomThemeRecord? = null
    private var pendingResolvedColors: ResolvedTxtThemeColors = resolveTxtThemeColorsForPalette(TxtThemePalette.SEPIA, null)
    private var pendingBodyPaint: Paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var pendingMetaPaint: Paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var pendingDensity: Float = 1f
    private var fastDensity: Float = 1f
    private var pendingHighlights: List<HighlightNoteRecord> = emptyList()
    private var pendingSearchPulseChapter: Int = -1
    private var pendingSearchPulseStart: Int = -1
    private var pendingSearchPulseEnd: Int = -1
    private var pendingTtsHighlightChapter: Int = -1
    private var pendingTtsHighlightStart: Int = -1
    private var pendingTtsHighlightEnd: Int = -1
    private var pendingAnnotationRevision: Int = 0
    private var illustrationCache: EpubIllustrationBitmapCache? = null
    private var pendingIllustrationRevision: Int = 0
    private var fastIllustrationRevision: Int = 0

    private var lastPrevKey: String? = null
    private var lastCurKey: String? = null
    private var lastNextKey: String? = null
    private var fastPrevSlotKey: String? = null
    private var fastCurSlotKey: String? = null
    private var fastNextSlotKey: String? = null
    private var fastWidthPx: Int = 0
    private var fastHeightPx: Int = 0
    private var fastThemeWire: String? = null
    private var fastCustomThemeSig: String = ""
    private var fastTypoSig: String = ""
    private var fastAnnotationRevision: Int = 0
    private val fastActiveSet = HashSet<String>(4)
    private val scratchCurlPath = AndroidPath()
    private val scratchFoldClipPath = AndroidPath()
    private val scratchShadowPath = AndroidPath()
    private val scratchMatrix = Matrix()
    private val scratchShaderPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val scratchPaperPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val scratchRidgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1.5f
    }
    private val rubberBackPaint = Paint()
    internal val scratchSheetX = FloatArray(4)
    internal val scratchSheetY = FloatArray(4)
    internal val scratchFlatX = FloatArray(8)
    internal val scratchFlatY = FloatArray(8)
    internal val scratchLiftedX = FloatArray(8)
    internal val scratchLiftedY = FloatArray(8)
    internal val scratchFlapX = FloatArray(8)
    internal val scratchFlapY = FloatArray(8)
    internal val scratchColors5 = IntArray(5)
    internal val scratchColors3 = IntArray(3)
    internal val scratchColors2 = IntArray(2)
    internal val scratchMeshVerts = FloatArray(SPINE_MESH_VERTEX_COUNT * 2)
    internal val scratchMeshColors = IntArray(SPINE_MESH_VERTEX_COUNT)
    internal val scratchMeshOuterX = FloatArray(SPINE_MESH_ROWS + 1)
    internal val scratchMeshOuterY = FloatArray(SPINE_MESH_ROWS + 1)
    internal val scratchSrcRect = Rect()
    internal val scratchDstRect = RectF()
    internal var pendingDeferredPrevKey: String? = null
    internal var pendingDeferredNextKey: String? = null
    internal var pendingDeferredWidthPx: Int = 0
    internal var pendingDeferredHeightPx: Int = 0
    @Volatile
    private var bgRasterGeneration: Long = 0L
    @Volatile
    private var released: Boolean = false
    private var bgInFlightKey: String? = null
    private var bgStagingBuffer: Bitmap? = null
    private var bgExecutor: java.util.concurrent.ExecutorService? = null

    private fun ensureBgExecutor(): java.util.concurrent.ExecutorService {
        val existing = bgExecutor
        if (existing != null && !existing.isShutdown) return existing
        val created = java.util.concurrent.Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "OmniNeighborRaster").apply {
                isDaemon = true
                priority = Thread.NORM_PRIORITY - 1
            }
        }
        bgExecutor = created
        return created
    }

    fun cancelPendingBackgroundRaster() {
        bgRasterGeneration += 1L
        bgInFlightKey = null
    }

    fun shutdownBackgroundRaster() {
        cancelPendingBackgroundRaster()
        val exec = bgExecutor
        bgExecutor = null
        exec?.shutdownNow()
        val staging = bgStagingBuffer
        bgStagingBuffer = null
        if (staging != null && !staging.isRecycled) {
            staging.recycle()
        }
    }

    private val bitmapDrawPaint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val mirroredBackPaint = Paint(Paint.FILTER_BITMAP_FLAG).apply { alpha = 38 }

    private val pool = ThreeSlotBufferPool<Bitmap>(
        createBuffer = { w, h -> Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888) },
        destroyBuffer = { bmp ->
            if (!bmp.isRecycled) {
                bmp.recycle()
            }
        },
        renderToBuffer = { bmp, key, w, h ->
            val snap = pendingSnapshots[key]
            if (snap != null && !bmp.isRecycled) {
                val canvas = Canvas(bmp)
                drawSpreadToOffscreenCanvas(
                    canvas = canvas,
                    widthPx = w.toFloat(),
                    heightPx = h.toFloat(),
                    snapshot = snap,
                    typography = pendingTypography,
                    resolvedColors = pendingResolvedColors,
                    bodyPaint = pendingBodyPaint,
                    metaPaint = pendingMetaPaint,
                    highlights = pendingHighlights,
                    searchPulseChapter = pendingSearchPulseChapter,
                    searchPulseStart = pendingSearchPulseStart,
                    searchPulseEnd = pendingSearchPulseEnd,
                    ttsHighlightChapter = pendingTtsHighlightChapter,
                    ttsHighlightStart = pendingTtsHighlightStart,
                    ttsHighlightEnd = pendingTtsHighlightEnd,
                    illustrationCache = illustrationCache,
                    density = pendingDensity,
                )
            }
        },
    )

    val bufferAllocations: Int get() = pool.bufferAllocations
    val totalRenders: Int get() = pool.totalRenders

    fun setCustomTheme(customTheme: CustomThemeRecord?) {
        val nextSig = customThemeSignature(customTheme)
        val curSig = customThemeSignature(pendingCustomTheme)
        pendingCustomTheme = customTheme
        if (nextSig != curSig) {
            fastThemeWire = null
            fastCustomThemeSig = "__INVALID__"
            cancelPendingBackgroundRaster()
        }
    }

    fun getResolvedThemeColors(fallback: TxtThemePalette): ResolvedTxtThemeColors =
        resolveTxtThemeColorsForPalette(fallback, pendingCustomTheme)

    fun setIllustrationCache(cache: EpubIllustrationBitmapCache?) {
        illustrationCache = cache
        pendingIllustrationRevision = cache?.revision ?: 0
    }

    fun setAnnotationRenderState(
        highlights: List<HighlightNoteRecord>,
        searchPulseChapter: Int = -1,
        searchPulseStart: Int = -1,
        searchPulseEnd: Int = -1,
        revision: Int = 0,
    ) {
        pendingHighlights = highlights
        pendingSearchPulseChapter = searchPulseChapter
        pendingSearchPulseStart = searchPulseStart
        pendingSearchPulseEnd = searchPulseEnd
        pendingAnnotationRevision = revision
    }

    fun setTtsHighlight(chapterIndex: Int, startCharOffset: Int, endCharOffset: Int) {
        val changed = pendingTtsHighlightChapter != chapterIndex ||
            pendingTtsHighlightStart != startCharOffset ||
            pendingTtsHighlightEnd != endCharOffset
        pendingTtsHighlightChapter = chapterIndex
        pendingTtsHighlightStart = startCharOffset
        pendingTtsHighlightEnd = endCharOffset
        if (changed) {
            invalidateAll()
        }
    }

    fun invalidateAll() {
        cancelPendingBackgroundRaster()
        pendingDeferredPrevKey = null
        pendingDeferredNextKey = null
        lastPrevKey = null
        lastCurKey = null
        lastNextKey = null
        fastPrevSlotKey = null
        fastCurSlotKey = null
        fastNextSlotKey = null
        fastThemeWire = null
        pool.invalidateAll()
    }

    fun release() {
        released = true
        shutdownBackgroundRaster()
        pendingDeferredPrevKey = null
        pendingDeferredNextKey = null
        lastPrevKey = null
        lastCurKey = null
        lastNextKey = null
        fastPrevSlotKey = null
        fastCurSlotKey = null
        fastNextSlotKey = null
        fastThemeWire = null
        pendingSnapshots.clear()
        pool.releaseAll()
    }

    fun syncAndGetBitmaps(
        slots: PageTurnFrameSnapshot,
        widthPx: Int,
        heightPx: Int,
        typography: TypographyConfig,
        theme: TxtThemePalette,
        bodyPaint: Paint,
        metaPaint: Paint,
        density: Float = 1f,
        deferNeighborOnRotate: Boolean = false,
    ): Triple<Bitmap?, Bitmap?, Bitmap?> {
        if (widthPx <= 0 || heightPx <= 0) return Triple(null, null, null)

        val pSlotKey = slots.prev?.slotKey
        val cSlotKey = slots.current?.slotKey
        val nSlotKey = slots.next?.slotKey
        val curCustomSig = customThemeSignature(pendingCustomTheme)
        val typoSig = typography.signatureKey()
        pendingIllustrationRevision = illustrationCache?.revision ?: 0
        val safeDensity = if (density.isFinite() && density > 0f) density else 1f
        if (
            pSlotKey == fastPrevSlotKey &&
            cSlotKey == fastCurSlotKey &&
            nSlotKey == fastNextSlotKey &&
            widthPx == fastWidthPx &&
            heightPx == fastHeightPx &&
            theme.wireValue == fastThemeWire &&
            curCustomSig == fastCustomThemeSig &&
            typoSig == fastTypoSig &&
            pendingAnnotationRevision == fastAnnotationRevision &&
            pendingIllustrationRevision == fastIllustrationRevision &&
            abs(safeDensity - fastDensity) < 0.01f
        ) {
            if (!deferNeighborOnRotate && hasPendingDeferredNeighbor()) {
                flushPendingDeferredNeighbor()
            }
            val prevBmp = if (lastPrevKey != null) pool.getSlotBuffer(PageSlotIndex.PREV) else null
            val curBmp = if (lastCurKey != null) pool.getSlotBuffer(PageSlotIndex.CURRENT) else null
            val nextBmp = if (lastNextKey != null) pool.getSlotBuffer(PageSlotIndex.NEXT) else null
            return Triple(prevBmp, curBmp, nextBmp)
        }

        val resolvedColors = resolveTxtThemeColorsForPalette(theme, pendingCustomTheme)
        pendingTypography = typography
        pendingTheme = theme
        pendingResolvedColors = resolvedColors
        pendingBodyPaint.set(bodyPaint)
        pendingBodyPaint.color = resolvedColors.textInt
        pendingMetaPaint.set(metaPaint)
        pendingMetaPaint.color = resolvedColors.metaInt
        pendingDensity = safeDensity

        fun makeKey(snap: PageSpreadSnapshot?): String? {
            if (snap == null) return null
            val k = "${snap.slotKey}:${typoSig}:${resolvedColors.wireValue}:${curCustomSig}:${widthPx}x${heightPx}:ann$pendingAnnotationRevision:img$pendingIllustrationRevision"
            pendingSnapshots[k] = snap
            return k
        }

        val prevKey = makeKey(slots.prev)
        val curKey = makeKey(slots.current)
        val nextKey = makeKey(slots.next)

        fastActiveSet.clear()
        prevKey?.let { fastActiveSet.add(it) }
        curKey?.let { fastActiveSet.add(it) }
        nextKey?.let { fastActiveSet.add(it) }
        val iter = pendingSnapshots.keys.iterator()
        while (iter.hasNext()) {
            if (iter.next() !in fastActiveSet) iter.remove()
        }

        if (curKey != null && curKey == lastNextKey && prevKey == lastCurKey) {
            cancelPendingBackgroundRaster()
            if (deferNeighborOnRotate && nextKey != null) {
                pool.rotateNext(null, widthPx, heightPx)
                pendingDeferredNextKey = nextKey
                pendingDeferredPrevKey = null
                pendingDeferredWidthPx = widthPx
                pendingDeferredHeightPx = heightPx
            } else {
                pool.rotateNext(nextKey, widthPx, heightPx)
                pendingDeferredNextKey = null
                pendingDeferredPrevKey = null
            }
        } else if (curKey != null && curKey == lastPrevKey && nextKey == lastCurKey) {
            cancelPendingBackgroundRaster()
            if (deferNeighborOnRotate && prevKey != null) {
                pool.rotatePrev(null, widthPx, heightPx)
                pendingDeferredPrevKey = prevKey
                pendingDeferredNextKey = null
                pendingDeferredWidthPx = widthPx
                pendingDeferredHeightPx = heightPx
            } else {
                pool.rotatePrev(prevKey, widthPx, heightPx)
                pendingDeferredPrevKey = null
                pendingDeferredNextKey = null
            }
        } else {
            cancelPendingBackgroundRaster()
            if (deferNeighborOnRotate && curKey != null) {
                pool.ensureSlots(null, curKey, null, widthPx, heightPx)
                pendingDeferredPrevKey = prevKey
                pendingDeferredNextKey = nextKey
                pendingDeferredWidthPx = widthPx
                pendingDeferredHeightPx = heightPx
            } else {
                pool.ensureSlots(prevKey, curKey, nextKey, widthPx, heightPx)
                pendingDeferredPrevKey = null
                pendingDeferredNextKey = null
            }
        }

        lastPrevKey = if (pendingDeferredPrevKey != null) null else prevKey
        lastCurKey = curKey
        lastNextKey = if (pendingDeferredNextKey != null) null else nextKey
        fastPrevSlotKey = pSlotKey
        fastCurSlotKey = cSlotKey
        fastNextSlotKey = nSlotKey
        fastWidthPx = widthPx
        fastHeightPx = heightPx
        fastThemeWire = theme.wireValue
        fastCustomThemeSig = curCustomSig
        fastTypoSig = typoSig
        fastAnnotationRevision = pendingAnnotationRevision
        fastIllustrationRevision = pendingIllustrationRevision
        fastDensity = safeDensity

        val prevBmp = if (lastPrevKey != null) pool.getSlotBuffer(PageSlotIndex.PREV) else null
        val curBmp = if (lastCurKey != null) pool.getSlotBuffer(PageSlotIndex.CURRENT) else null
        val nextBmp = if (lastNextKey != null) pool.getSlotBuffer(PageSlotIndex.NEXT) else null
        return Triple(prevBmp, curBmp, nextBmp)
    }

    fun hasPendingDeferredNeighbor(): Boolean =
        pendingDeferredNextKey != null || pendingDeferredPrevKey != null

    fun isBackgroundRasterInFlight(): Boolean = bgInFlightKey != null

    fun flushPendingDeferredNeighbor() {
        cancelPendingBackgroundRaster()
        val w = pendingDeferredWidthPx
        val h = pendingDeferredHeightPx
        val dNext = pendingDeferredNextKey
        val dPrev = pendingDeferredPrevKey
        pendingDeferredNextKey = null
        pendingDeferredPrevKey = null
        if (w <= 0 || h <= 0) return
        if (lastCurKey != null && (dNext != null || dPrev != null)) {
            pool.ensureSlots(dPrev ?: lastPrevKey, lastCurKey, dNext ?: lastNextKey, w, h)
            if (dNext != null) lastNextKey = dNext
            if (dPrev != null) lastPrevKey = dPrev
        }
    }

    /**
     * Submits deferred neighbor (`NEXT` or `PREV`) offscreen rasterization to a dedicated single-thread
     * worker using private `Paint` copies and an isolated staging `Bitmap`. On completion, swaps atomically
     * on [uiHandler] ONLY if generation & target key still match; stale buffers are reused or recycled.
     */
    fun submitDeferredNeighborAsync(uiHandler: android.os.Handler) {
        if (released) return
        val w = pendingDeferredWidthPx
        val h = pendingDeferredHeightPx
        val dNext = pendingDeferredNextKey
        val dPrev = pendingDeferredPrevKey
        val isNext = dNext != null
        val targetKey = dNext ?: dPrev ?: return
        if (w <= 0 || h <= 0 || bgInFlightKey == targetKey) return
        val snap = pendingSnapshots[targetKey] ?: return

        val gen = ++bgRasterGeneration
        bgInFlightKey = targetKey
        val stagingCandidate = bgStagingBuffer
        bgStagingBuffer = null
        val jobTypo = pendingTypography
        val jobColors = pendingResolvedColors
        val jobBodyPaint = Paint(pendingBodyPaint)
        val jobMetaPaint = Paint(pendingMetaPaint)
        val jobHighlights = pendingHighlights.toList()
        val jobSearchCh = pendingSearchPulseChapter
        val jobSearchStart = pendingSearchPulseStart
        val jobSearchEnd = pendingSearchPulseEnd
        val jobTtsCh = pendingTtsHighlightChapter
        val jobTtsStart = pendingTtsHighlightStart
        val jobTtsEnd = pendingTtsHighlightEnd
        val jobIllCache = illustrationCache
        val jobDensity = pendingDensity

        val exec = ensureBgExecutor()
        exec.execute {
            var staging = stagingCandidate
            try {
                if (gen != bgRasterGeneration) {
                    uiHandler.post {
                        returnStagingBuffer(staging)
                    }
                    return@execute
                }
                if (staging == null || staging.isRecycled || staging.width != w || staging.height != h) {
                    if (staging != null && !staging.isRecycled) staging.recycle()
                    staging = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                }
                val canvas = Canvas(staging)
                drawSpreadToOffscreenCanvas(
                    canvas = canvas,
                    widthPx = w.toFloat(),
                    heightPx = h.toFloat(),
                    snapshot = snap,
                    typography = jobTypo,
                    resolvedColors = jobColors,
                    bodyPaint = jobBodyPaint,
                    metaPaint = jobMetaPaint,
                    highlights = jobHighlights,
                    searchPulseChapter = jobSearchCh,
                    searchPulseStart = jobSearchStart,
                    searchPulseEnd = jobSearchEnd,
                    ttsHighlightChapter = jobTtsCh,
                    ttsHighlightStart = jobTtsStart,
                    ttsHighlightEnd = jobTtsEnd,
                    illustrationCache = jobIllCache,
                    density = jobDensity,
                )
                val rendered = staging
                staging = null
                uiHandler.post {
                    val applied = applyBackgroundRasterResult(gen, isNext, targetKey, rendered, w, h)
                    if (applied && hasPendingDeferredNeighbor()) {
                        submitDeferredNeighborAsync(uiHandler)
                    }
                }
            } catch (_: Throwable) {
                val leftover = staging
                uiHandler.post {
                    if (gen == bgRasterGeneration) bgInFlightKey = null
                    returnStagingBuffer(leftover)
                }
            }
        }
    }

    internal fun applyBackgroundRasterResult(
        gen: Long,
        isNext: Boolean,
        targetKey: String,
        rendered: Bitmap,
        widthPx: Int,
        heightPx: Int,
    ): Boolean {
        val expectedKey = if (isNext) pendingDeferredNextKey else pendingDeferredPrevKey
        if (!isBackgroundRasterResultValid(gen, bgRasterGeneration, expectedKey, targetKey, lastCurKey != null)) {
            returnStagingBuffer(rendered)
            return false
        }
        bgInFlightKey = null
        val slotIndex = if (isNext) PageSlotIndex.NEXT else PageSlotIndex.PREV
        rendered.prepareToDraw()
        val displaced = pool.installRenderedBuffer(slotIndex, targetKey, rendered, widthPx, heightPx)
        if (isNext) {
            pendingDeferredNextKey = null
            lastNextKey = targetKey
        } else {
            pendingDeferredPrevKey = null
            lastPrevKey = targetKey
        }
        returnStagingBuffer(displaced)
        return true
    }

    private fun returnStagingBuffer(buf: Bitmap?) {
        if (buf == null || buf.isRecycled) return
        if (released) {
            buf.recycle()
            return
        }
        val existing = bgStagingBuffer
        if (existing == null || existing.isRecycled) {
            bgStagingBuffer = buf
        } else {
            buf.recycle()
        }
    }

    fun getDrawPaint(): Paint = bitmapDrawPaint
    fun getMirroredBackPaint(): Paint = mirroredBackPaint
    fun getScratchCurlPath(): AndroidPath = scratchCurlPath
    fun getScratchFoldClipPath(): AndroidPath = scratchFoldClipPath
    fun getScratchShadowPath(): AndroidPath = scratchShadowPath
    fun getScratchMatrix(): Matrix = scratchMatrix
    fun getScratchShaderPaint(): Paint = scratchShaderPaint
    fun getScratchPaperPaint(): Paint = scratchPaperPaint
    fun getScratchRidgePaint(): Paint = scratchRidgePaint
    fun getRubberBackPaint(): Paint = rubberBackPaint
}
