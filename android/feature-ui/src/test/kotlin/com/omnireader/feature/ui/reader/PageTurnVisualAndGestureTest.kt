package com.omnireader.feature.ui.reader

import com.omnireader.core.model.PageTurnPhysics
import com.omnireader.engine.reader.txt.RenderedLine
import com.omnireader.engine.reader.txt.RenderedPage
import com.omnireader.engine.reader.txt.TextMeasurer
import com.omnireader.engine.reader.txt.TxtPaginator
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TxtScrollStreamBuilder
import com.omnireader.engine.reader.txt.TypographyConfig
import com.omnireader.engine.reader.txt.resolvePagedColumnMetrics
import com.omnireader.engine.reader.txt.resolveSymmetricDualColumnGutter
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

class PageTurnVisualAndGestureTest {

    @Test
    fun `computeFooterTitleMaxWidthPx enforces 60 percent single col and 85 percent two col caps`() {
        val singleCol = computeFooterTitleMaxWidthPx(
            usableWidthPx = 1000f,
            columnWidthPx = 1000f,
            rightWidthPx = 120f,
            columnCount = 1,
        )
        assertTrue(singleCol <= 600f + 0.01f)
        assertTrue(singleCol >= 599f)

        val singleColTight = computeFooterTitleMaxWidthPx(
            usableWidthPx = 300f,
            columnWidthPx = 300f,
            rightWidthPx = 150f,
            columnCount = 1,
        )
        assertTrue(singleColTight <= 150f)

        val twoCol = computeFooterTitleMaxWidthPx(
            usableWidthPx = 1800f,
            columnWidthPx = 860f,
            rightWidthPx = 120f,
            columnCount = 2,
        )
        assertTrue(abs(twoCol - 860f * 0.85f) < 0.5f)
    }

    @Test
    fun `SimulationCurlGestureState clamps extreme corner and middle drag coordinates`() {
        val w = 1080f
        val h = 2400f
        val topCorner = SimulationCurlGestureState()
        topCorner.beginGesture(startY = 120f, viewHeight = h)
        topCorner.dragTo(x = -5000f, y = 5000f, viewHeight = h)
        val gtTop = topCorner.computeGrabAndTarget(
            w = w,
            h = h,
            progress = 0.8f,
            mirrored = false,
            density = 3f,
        )
        val txTop = gtTop[2]
        val tyTop = gtTop[3]
        assertTrue("txTop=$txTop should be >= ${-1.02f * w}", txTop >= -1.02f * w - 0.1f)
        assertTrue("txTop=$txTop should be < $w", txTop < w)
        assertTrue("tyTop=$tyTop should be in [0, $h]", tyTop in 0f..h)
        assertTrue("top spine constraint", hypot(txTop, tyTop - gtTop[1]) <= w + 0.5f)

        val bottomCorner = SimulationCurlGestureState()
        bottomCorner.beginGesture(startY = 2280f, viewHeight = h)
        bottomCorner.dragTo(x = -4000f, y = -2000f, viewHeight = h)
        val gtBottom = bottomCorner.computeGrabAndTarget(
            w = w,
            h = h,
            progress = 0.8f,
            mirrored = false,
            density = 3f,
        )
        val txBot = gtBottom[2]
        val tyBot = gtBottom[3]
        assertTrue("txBot=$txBot should be >= ${-1.02f * w}", txBot >= -1.02f * w - 0.1f)
        assertTrue("tyBot=$tyBot should be in [0, $h]", tyBot in 0f..h)
        assertTrue("bottom spine constraint", hypot(txBot, tyBot - gtBottom[1]) <= w + 0.5f)

        val middle = SimulationCurlGestureState()
        middle.beginGesture(startY = 1200f, viewHeight = h)
        middle.dragTo(x = 200f, y = 2300f, viewHeight = h)
        val gtMid = middle.computeGrabAndTarget(
            w = w,
            h = h,
            progress = 0.5f,
            mirrored = false,
            density = 3f,
        )
        val gY = gtMid[1]
        val txMid = gtMid[2]
        val tyMid = gtMid[3]
        assertTrue("middle free drag tilts downward", tyMid > gY)
        assertTrue("middle spine constraint", hypot(txMid, tyMid - gY) <= w + 0.5f)
    }

    @Test
    fun `PREV simulation curl grows monotonically from left to right with zero release snap`() {
        val w = 1080f
        val h = 2400f
        val state = SimulationCurlGestureState()
        state.beginGesture(startY = 2100f, viewHeight = h)

        val stages = floatArrayOf(0.05f, 0.25f, 0.50f, 0.75f, 0.95f)
        var prevMidX = -Float.MAX_VALUE
        var lastGt = FloatArray(4)
        for (p in stages) {
            val fx = w * p
            state.dragTo(x = fx, y = 2100f - 300f * p, viewHeight = h)
            val gt = state.computeGrabAndTarget(
                w = w,
                h = h,
                progress = p,
                mirrored = true,
                density = 3f,
            )
            lastGt = gt
            val gx = gt[0]
            val tx = gt[2]
            val midX = (gx + tx) * 0.5f
            assertTrue("gx=$gx must stay locked at $w", abs(gx - w) < 0.01f)
            assertTrue("gx > tx so normal.x > 0 (left=prev, right=current)", gx > tx)
            assertTrue("midX=$midX must grow monotonically (prev=$prevMidX)", midX > prevMidX)
            prevMidX = midX
        }

        // Release at p = 0.95f -> first frame of release animation must have 0px jump
        state.release()
        val firstReleaseGt = state.computeGrabAndTarget(
            w = w,
            h = h,
            progress = 0.95f,
            mirrored = true,
            density = 3f,
        )
        assertTrue("release first frame tx continuous", abs(firstReleaseGt[2] - lastGt[2]) < 0.01f)
        assertTrue("release first frame ty continuous", abs(firstReleaseGt[3] - lastGt[3]) < 0.01f)
    }

    @Test
    fun `typography changes mutate signatureKey and paginate layout`() {
        val base = TypographyConfig(
            fontSizeSp = 18f,
            lineSpacingMultiplier = 1.5f,
            firstLineIndentEm = 2,
            fontFamilyKey = "system",
        )
        val bigger = base.copy(fontSizeSp = 24f)
        val looser = base.copy(lineSpacingMultiplier = 2.0f)
        val serif = base.copy(fontFamilyKey = "serif")
        val noIndent = base.copy(firstLineIndentEm = 0)

        assertNotEquals(base.signatureKey(), bigger.signatureKey())
        assertNotEquals(base.signatureKey(), looser.signatureKey())
        assertNotEquals(base.signatureKey(), serif.signatureKey())
        assertNotEquals(base.signatureKey(), noIndent.signatureKey())

        val measurer = object : TextMeasurer {
            override val lineHeightPx: Float = 24f
            override fun measureCharWidth(ch: Char): Float = 18f
            override fun measureTextWidth(text: String): Float = text.length * 18f
        }
        val sample = "这是用于验证排版参数变化的测试段落文本内容，包含足够多的字符以触发自动换行与首行缩进。"
        val pIndented = TxtPaginator.paginate(0, sample, 400f, 800f, measurer, base)
        val pNoIndent = TxtPaginator.paginate(0, sample, 400f, 800f, measurer, noIndent)
        assertTrue(pIndented.first().lines.first().x > 0f)
        assertEquals(0f, pNoIndent.first().lines.first().x, 0.01f)
    }

    @Test
    fun `PageTurnPhysics profiles have distinct thresholds, durations, and monotonic easing`() {
        // Legacy 'cover' silently maps to 'slide', UI enum has exactly 4 active modes
        assertEquals(4, PageTurnMode.entries.size)
        assertFalse(PageTurnMode.entries.any { it.wireValue == "cover" })
        assertEquals(PageTurnMode.SLIDE, PageTurnMode.fromWireValue("cover"))
        assertEquals("slide", PageTurnPhysics.profileForMode("cover").modeWire)
        assertEquals(0.20, PageTurnPhysics.SLIDE.commitDistanceRatio, 0.001)
        assertEquals(0.22, PageTurnPhysics.SIMULATION.commitDistanceRatio, 0.001)
        assertEquals(400.0, PageTurnPhysics.SIMULATION.commitVelocityThreshold, 0.001)
        assertEquals(0.04, PageTurnPhysics.SIMULATION.minVelocityCommitDistanceRatio, 0.001)

        // Adaptive simulation commit semantics: min(0.22W, 160dp) distance, or >= 400dp/s with >= 0.04W displacement
        assertFalse(PageTurnPhysics.shouldCommitTurn("simulation", dxDp = -80.0, velocityXPerSec = -200.0, viewportWidthDp = 400.0, forward = true))
        assertTrue(PageTurnPhysics.shouldCommitTurn("simulation", dxDp = -120.0, velocityXPerSec = -100.0, viewportWidthDp = 400.0, forward = true))
        // Fast flick with tiny (< 0.04W = 16dp) displacement must NOT trigger accidental turn
        assertFalse(PageTurnPhysics.shouldCommitTurn("simulation", dxDp = -10.0, velocityXPerSec = -800.0, viewportWidthDp = 400.0, forward = true))
        // Fast flick with >= 0.04W displacement commits cleanly
        assertTrue(PageTurnPhysics.shouldCommitTurn("simulation", dxDp = -24.0, velocityXPerSec = -450.0, viewportWidthDp = 400.0, forward = true))
        // Reverse drag back past start never commits
        assertFalse(PageTurnPhysics.shouldCommitTurn("simulation", dxDp = 20.0, velocityXPerSec = -900.0, viewportWidthDp = 400.0, forward = true))

        val slideDur = PageTurnPhysics.computeCommitDurationMs("slide", 800.0, 1000.0)
        val simDur = PageTurnPhysics.computeCommitDurationMs("simulation", 800.0, 1000.0)
        assertTrue(slideDur in 280..360)
        assertTrue(simDur in 310..340)

        for (mode in listOf("slide", "simulation")) {
            assertEquals(0f, PageTurnPhysics.easeForMode(mode, 0f), 0.001f)
            assertEquals(1f, PageTurnPhysics.easeForMode(mode, 1f), 0.001f)
            assertEquals(0f, PageTurnPhysics.easeForMode(mode, Float.NaN), 0.001f)
            val quarter = PageTurnPhysics.easeForMode(mode, 0.25f)
            assertTrue("mode=$mode quarter=$quarter should not overshoot", quarter in 0.20f..0.78f)
            var prev = -0.01f
            for (i in 0..10) {
                val v = PageTurnPhysics.easeForMode(mode, i / 10f)
                assertTrue(v.isFinite() && v >= prev)
                prev = v
            }
        }
        assertTrue(PageTurnPhysics.applySimulationSpineTension(40f, 1000f) > 40f)
    }

    @Test
    fun `simulationCurl free drag arc has continuous angle and respects spine constraint`() {
        val w = 1080f
        val h = 2400f
        val state = SimulationCurlGestureState()
        state.beginGesture(h * 0.5f, h)

        val steps = 20
        var prevAngle = Float.NaN
        var prevTx = Float.NaN
        var prevTy = Float.NaN
        for (i in 0..steps) {
            val t = i / steps.toFloat()
            val fx = w * (0.6f - 0.1f * kotlin.math.sin(t * Math.PI.toFloat()))
            val fy = h * (0.25f + 0.50f * t)
            state.dragTo(fx, fy, h, w)
            val gt = state.computeGrabAndTarget(w, h, 0.45f, mirrored = false, density = 3f)
            val gx = gt[0]
            val gy = gt[1]
            val tx = gt[2]
            val ty = gt[3]
            assertTrue(tx.isFinite() && ty.isFinite())
            // Spine constraint circle centered at (0, gy) radius w
            assertTrue(hypot(tx, ty - gy) <= w + 1f)
            val angle = atan2(gy - ty, gx - tx)
            assertTrue(angle.isFinite())
            if (!prevAngle.isNaN()) {
                assertTrue(abs(angle - prevAngle) < 0.35f)
                assertTrue(hypot(tx - prevTx, ty - prevTy) < 160f)
            }
            prevAngle = angle
            prevTx = tx
            prevTy = ty
        }

        // PREV mirrored monotonicity
        val prevState = SimulationCurlGestureState()
        prevState.beginGesture(h * 0.5f, h)
        var lastMirroredTx = Float.NEGATIVE_INFINITY
        for (i in 1..10) {
            val p = i / 10f
            prevState.dragTo(w * p * 0.8f, h * 0.35f, h, w)
            val gt = prevState.computeGrabAndTarget(w, h, p, mirrored = true, density = 3f)
            assertTrue(gt[2].isFinite() && gt[3].isFinite())
            assertTrue(gt[2] >= lastMirroredTx - 1f)
            lastMirroredTx = gt[2]
        }
    }

    @Test
    fun `scrollStream builds continuous headerless lines and binary searches visible range`() {
        val pages = listOf(
            RenderedPage(
                pageIndex = 0,
                chapterIndex = 0,
                startCharOffset = 0,
                endCharOffset = 20,
                anchorText = "Line 1",
                lines = listOf(
                    RenderedLine("Line 1", 0f, 40f, 0, 6, true, false),
                    RenderedLine("Line 2", 0f, 80f, 6, 12, false, true),
                ),
            ),
            RenderedPage(
                pageIndex = 1,
                chapterIndex = 0,
                startCharOffset = 20,
                endCharOffset = 40,
                anchorText = "Line 3",
                lines = listOf(
                    RenderedLine("Line 3", 0f, 40f, 20, 26, true, true),
                ),
            ),
        )
        val stream = TxtScrollStreamBuilder.buildChapterStream(
            chapterIndex = 0,
            chapterTitle = "第一章",
            pages = pages,
            lineHeightPx = 40f,
            paragraphSpacingPx = 20f,
        )
        assertEquals(3, stream.lines.size)
        assertFalse(stream.lines.any { it.line.text == "第一章" })
        assertTrue(stream.lines[1].yPx > stream.lines[0].yPx)
        assertTrue(stream.lines[2].yPx > stream.lines[1].yPx)

        val visible = TxtScrollStreamBuilder.findVisibleLineRange(stream.lines, 0f, 100f, 40f)
        assertFalse(visible.isEmpty())
        assertEquals(0, visible.first)
        assertEquals(1, TxtScrollStreamBuilder.findPageIndexAtY(stream.lines, stream.lines[2].yPx))
    }

    @Test
    fun `coplanarZeroGapSlide_exactContiguousPageCoordinates`() {
        val nextPlan = com.omnireader.core.model.resolvePageTurnLayerPlan(
            modeWireValue = "slide",
            viewportWidth = 1000.0,
            dragOffsetPx = -320.0,
            lockedDirection = com.omnireader.core.model.DragDirectionLock.NEXT,
        )
        assertEquals(-320.0, nextPlan.topOffsetX, 0.01)
        assertEquals(680.0, nextPlan.bottomOffsetX, 0.01)
        assertEquals(1000.0, nextPlan.bottomOffsetX - nextPlan.topOffsetX, 0.01)

        val prevPlan = com.omnireader.core.model.resolvePageTurnLayerPlan(
            modeWireValue = "slide",
            viewportWidth = 1000.0,
            dragOffsetPx = 320.0,
            lockedDirection = com.omnireader.core.model.DragDirectionLock.PREV,
        )
        assertEquals(320.0, prevPlan.bottomOffsetX, 0.01)
        assertEquals(-680.0, prevPlan.topOffsetX, 0.01)
        assertEquals(1000.0, prevPlan.bottomOffsetX - prevPlan.topOffsetX, 0.01)
    }

    @Test
    fun `prevSimulationReleaseConvergesWithoutHorizontalCreaseFlip`() {
        val w = 1080f
        val h = 2400f
        for (yOffset in listOf(-0.4f * h, 0.4f * h)) {
            for (xFrac in listOf(0.7f, 0.85f, 0.95f, 0.99f)) {
                val state = SimulationCurlGestureState()
                state.beginGesture(h * 0.5f, h)
                state.dragTo(w * xFrac, (h * 0.5f + yOffset).coerceIn(0f, h), h, w)
                state.computeGrabAndTarget(w, h, 0.5f, mirrored = true, density = 3f)
                state.release()
                for (step in 6..10) {
                    val p = step / 10f
                    val gt = state.computeGrabAndTarget(w, h, p, mirrored = true, density = 3f)
                    val absDx = kotlin.math.max(1f, gt[0] - gt[2])
                    val absDy = abs(gt[3] - gt[1])
                    val deg = Math.toDegrees(atan2(absDy.toDouble(), absDx.toDouble()))
                    assertTrue("PREV tilt deg=$deg at xFrac=$xFrac p=$p must be <= 36", deg <= 36.1)
                }
            }
        }
    }

    @Test
    fun `consecutiveNextAndPrevTurns_zeroFlashBackUnderFullAndInterruptedTransitions`() {
        val pool = com.omnireader.core.model.ThreeSlotBufferPool<Int>(
            createBuffer = { _, _ -> -1 },
            destroyBuffer = {},
            renderToBuffer = { _, key, _, _ -> Unit },
        )
        val renderedBuffers = HashMap<String, Int>()
        val pagePool = com.omnireader.core.model.ThreeSlotBufferPool<Int>(
            createBuffer = { _, _ -> 0 },
            destroyBuffer = {},
            renderToBuffer = { _, key, _, _ ->
                renderedBuffers[key] = key.removePrefix("p").toInt()
            },
        )
        var curPage = 12
        fun syncPool() {
            val prevKey = "p${curPage - 1}"
            val curKey = "p$curPage"
            val nextKey = "p${curPage + 1}"
            pagePool.ensureSlots(prevKey, curKey, nextKey, 1080, 2400)
        }
        fun slotPageFor(idx: com.omnireader.core.model.PageSlotIndex): Int {
            val key = pagePool.getSlotKey(idx) ?: return -1
            return renderedBuffers[key] ?: -1
        }
        syncPool()

        val observedResting = mutableListOf(slotPageFor(com.omnireader.core.model.PageSlotIndex.CURRENT))
        // 4x NEXT (12 -> 13 -> 14 -> 15 -> 16) with 50% interruption on turn 2
        for (turn in 0 until 4) {
            val startPage = curPage
            val planStart = com.omnireader.core.model.resolvePageTurnLayerPlan(
                modeWireValue = "cover",
                viewportWidth = 1080.0,
                dragOffsetPx = -120.0,
                lockedDirection = com.omnireader.core.model.DragDirectionLock.NEXT,
            )
            assertEquals(startPage, slotPageFor(planStart.topSlot))
            assertEquals(startPage + 1, slotPageFor(planStart.bottomSlot))
            // Mid-turn (or 50% interrupted): commit synchronously and rotate pool immediately
            curPage += 1
            pagePool.rotateNext("p${curPage + 1}", 1080, 2400)
            assertEquals(curPage, slotPageFor(com.omnireader.core.model.PageSlotIndex.CURRENT))
            assertEquals(curPage - 1, slotPageFor(com.omnireader.core.model.PageSlotIndex.PREV))
            assertEquals(curPage + 1, slotPageFor(com.omnireader.core.model.PageSlotIndex.NEXT))
            observedResting.add(slotPageFor(com.omnireader.core.model.PageSlotIndex.CURRENT))
        }
        assertEquals(listOf(12, 13, 14, 15, 16), observedResting)

        // 4x PREV (16 -> 15 -> 14 -> 13 -> 12) with 50% interruption on turn 2
        val observedPrev = mutableListOf(slotPageFor(com.omnireader.core.model.PageSlotIndex.CURRENT))
        for (turn in 0 until 4) {
            val startPage = curPage
            val planStart = com.omnireader.core.model.resolvePageTurnLayerPlan(
                modeWireValue = "cover",
                viewportWidth = 1080.0,
                dragOffsetPx = 120.0,
                lockedDirection = com.omnireader.core.model.DragDirectionLock.PREV,
            )
            assertEquals(startPage - 1, slotPageFor(planStart.topSlot))
            assertEquals(startPage, slotPageFor(planStart.bottomSlot))
            // Never exposes startPage - 2 during 16 -> 15
            assertTrue(slotPageFor(planStart.topSlot) != startPage - 2)
            assertTrue(slotPageFor(planStart.bottomSlot) != startPage - 2)
            curPage -= 1
            pagePool.rotatePrev("p${curPage - 1}", 1080, 2400)
            assertEquals(curPage, slotPageFor(com.omnireader.core.model.PageSlotIndex.CURRENT))
            assertEquals(curPage - 1, slotPageFor(com.omnireader.core.model.PageSlotIndex.PREV))
            assertEquals(curPage + 1, slotPageFor(com.omnireader.core.model.PageSlotIndex.NEXT))
            observedPrev.add(slotPageFor(com.omnireader.core.model.PageSlotIndex.CURRENT))
        }
        assertEquals(listOf(16, 15, 14, 13, 12), observedPrev)
        assertEquals(3, pagePool.bufferAllocations)
    }

    @Test
    fun `scrollFadeEndpointMatchesBgRgbWithZeroAlphaAndFooterTitleWidthIsGenerous`() {
        val themes = listOf(
            0xFFF7F1E3.toInt(), // sepia
            0xFFFFFFFF.toInt(), // light
            0xFFCCE8CF.toInt(), // green
            0xFF141416.toInt(), // dark
        )
        for (bg in themes) {
            val fadeEnd = transparentColorWithSameRgb(bg)
            assertEquals(0, (fadeEnd ushr 24) and 0xFF)
            assertEquals(bg and 0x00FFFFFF, fadeEnd and 0x00FFFFFF)
        }
        val titleMax = computeFooterTitleMaxWidthPx(usableWidthPx = 980f, columnWidthPx = 980f, rightWidthPx = 90f, columnCount = 1)
        assertTrue(titleMax >= 580f)
    }

    @Test
    fun `simulationCurl full-screen grid sweep across DPRs has zero NaN and controlled tilt`() {
        val dprs = floatArrayOf(1.0f, 2.0f, 3.0f, 3.5f)
        for (dpr in dprs) {
            val w = 400f * dpr
            val h = 860f * dpr
            for (mirrored in listOf(false, true)) {
                for (xi in 0 until 10) {
                    val xFrac = 0.05f + 0.90f * xi / 9f
                    for (yi in 0 until 10) {
                        val yFrac = 0.05f + 0.90f * yi / 9f
                        val state = SimulationCurlGestureState()
                        state.beginGesture(h * yFrac, h)
                        state.dragTo(w * xFrac, h * yFrac, h, w)
                        val progress = if (mirrored) xFrac else (1f - xFrac)
                        val gt = state.computeGrabAndTarget(w, h, progress, mirrored, dpr)
                        val gx = gt[0]
                        val gy = gt[1]
                        val tx = gt[2]
                        val ty = gt[3]
                        assertTrue("gx/gy finite", gx.isFinite() && gy.isFinite())
                        assertTrue("tx/ty finite", tx.isFinite() && ty.isFinite())
                        assertTrue("gx=$gx > tx=$tx", gx > tx)
                        val tiltDeg = Math.toDegrees(
                            atan2(abs(ty - gy).toDouble(), maxOf(1.0, (gx - tx).toDouble()))
                        )
                        assertTrue("tiltDeg=$tiltDeg must stay <= 45.1", tiltDeg <= 45.1)
                    }
                }
            }
        }
    }

    @Test
    fun `androidSimulationCurlBezier_isNonCollinearAndFullBleedWaterfallScroll`() {
        // 1. Quadratic Bezier control point for Android simulation curl is strictly non-collinear
        val w = 1080f
        val h = 2400f
        val polyX = floatArrayOf(540f, w, w, 540f)
        val polyY = floatArrayOf(0f, 0f, h, h)
        val bezier = computeAndroidCurlBezierSpec(
            polyX = polyX,
            polyY = polyY,
            count = 4,
            midX = 540f,
            midY = 1200f,
            nx = 1f,
            ny = 0f,
            widthPx = w,
            progress = 0.45f,
        )
        assertTrue("bezier spec must be non-null", bezier != null)
        if (bezier != null) {
            assertTrue("arcBulge >= 2px", bezier.arcBulge >= 2f)
            val chordMidX = (bezier.p0x + bezier.p1x) * 0.5f
            val chordMidY = (bezier.p0y + bezier.p1y) * 0.5f
            val dev = hypot(bezier.ctrlX - chordMidX, bezier.ctrlY - chordMidY)
            assertTrue("Bezier control point must bow strictly off chord", dev >= 2f)
        }

        // 2. Full-bleed waterfall scroll viewport spans strictly [0, H] with zero header/footer bars
        val (startY, endY) = computeAndroidScrollWaterfallViewport(2400f)
        assertEquals(0f, startY, 0.001f)
        assertEquals(2400f, endY, 0.001f)

        // 3. Immersive system bars hidden ONLY in scroll mode when HUD is closed
        assertTrue(shouldHideScrollSystemBars("scroll", false))
        assertFalse(shouldHideScrollSystemBars("scroll", true))
        assertFalse(shouldHideScrollSystemBars("slide", false))
        assertFalse(shouldHideScrollSystemBars("simulation", false))
        assertFalse(shouldHideScrollSystemBars("none", false))
    }

    @Test
    fun `legacyPublisherMigration_and_epubRichNativeTypography`() {
        // 1. Legacy 'publisher' silently migrates to unified 'purified' native mode
        val migrated = com.omnireader.core.model.ReaderSettings(typographyMode = "publisher").clamped()
        assertEquals("purified", migrated.typographyMode)
        val epubCfg = com.omnireader.engine.reader.epub.EpubRenderConfig.fromReaderSettings(
            settings = migrated,
            defaultDualColumn = false,
        )
        assertEquals("purified", epubCfg.typographyMode)

        // 2. Rich EPUB XHTML parsing & pagination (headings, blockquote, inline bold/italic, center/right, hr, caption, non-sliced image)
        val xhtml = """
            <html><head><style>p { color: #ff00ff; background: #000; }</style></head><body>
            <h1>第一卷 序幕</h1>
            <h2>第一章 风起</h2>
            <h3>小节一</h3>
            <blockquote style="color:#ff0000"><p>引语段落内容</p></blockquote>
            <p>普通正文<strong>加粗词</strong>以及<em>斜体词</em>结束。</p>
            <p style="text-align:center">居中诗句</p>
            <p align="right">右对齐落款</p>
            <hr/>
            <figure><img src="../images/scene.jpg" alt="插画"/><figcaption>图注说明文字</figcaption></figure>
            </body></html>
        """.trimIndent()
        val structured = com.omnireader.engine.reader.epub.EpubTextExtractor.extractStructuredText(
            xhtml = xhtml,
            chapterHref = "OEBPS/Text/ch01.xhtml",
        )
        assertFalse("stripped author CSS color", structured.contains("#ff00ff"))

        val measurer = object : TextMeasurer {
            override val lineHeightPx: Float = 24f
            override fun measureCharWidth(ch: Char): Float = 16f
            override fun measureTextWidth(text: String): Float = text.length * 16f
        }
        val cfg = TypographyConfig(
            fontSizeSp = 18f,
            lineSpacingMultiplier = 1.5f,
            paragraphSpacingPx = 12f,
            firstLineIndentEm = 2,
            paddingHorizontalPx = 20f,
            paddingVerticalPx = 20f,
        )
        val pages = TxtPaginator.paginate(
            chapterIndex = 0,
            chapterText = structured,
            viewportWidthPx = 400f,
            viewportHeightPx = 640f,
            measurer = measurer,
            config = cfg,
            imageAspectRatioProvider = { 1.0f },
        )
        val allLines = pages.flatMap { it.lines }
        val allImages = pages.flatMap { it.images }

        val h1 = allLines.firstOrNull { it.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.H1 }
        val h2 = allLines.firstOrNull { it.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.H2 }
        val h3 = allLines.firstOrNull { it.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.H3 }
        assertTrue("H1 present", h1 != null)
        assertEquals(1.35f, h1!!.fontScale, 0.01f)
        assertTrue(h1.isBold)
        assertEquals(0f, h1.x, 0.01f)
        assertTrue("H2 present", h2 != null)
        assertEquals(1.20f, h2!!.fontScale, 0.01f)
        assertTrue("H3 present", h3 != null)
        assertEquals(1.10f, h3!!.fontScale, 0.01f)

        val bq = allLines.firstOrNull { it.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.BLOCKQUOTE }
        assertTrue("Blockquote present with left indent", bq != null && bq.x > 0f)

        val richBody = allLines.firstOrNull { it.text.contains("加粗词") }
        assertTrue("Inline styled body present", richBody != null)
        assertTrue("Inline bold span preserved", richBody!!.inlineSpans.any { it.bold })
        assertTrue("Inline italic span preserved", richBody.inlineSpans.any { it.italic })
        assertFalse("No raw sentinel chars in display text", richBody.text.contains('\uE001') || richBody.text.contains('\uE003'))

        val centered = allLines.firstOrNull { it.text.contains("居中诗句") }
        assertTrue("Centered line has CENTER align and positive x", centered != null && centered.align == com.omnireader.engine.reader.epub.RichTextAlign.CENTER && centered.x > 0f)

        val rightAligned = allLines.firstOrNull { it.text.contains("右对齐落款") }
        assertTrue("Right-aligned line has RIGHT align and positive x", rightAligned != null && rightAligned.align == com.omnireader.engine.reader.epub.RichTextAlign.RIGHT && rightAligned.x > 0f)

        assertTrue("HR block present", allLines.any { it.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.HR })
        val caption = allLines.firstOrNull { it.blockKind == com.omnireader.engine.reader.epub.RichBlockKind.CAPTION }
        assertTrue("Caption present with meta color & 0.86x scale", caption != null && caption.isMetaColor && abs(caption.fontScale - 0.86f) < 0.01f)

        assertEquals(1, allImages.size)
        val img = allImages.first()
        val imgPage = pages.first { it.images.isNotEmpty() }
        assertTrue("Image never sliced past column height", img.y + img.height <= cfg.contentHeightPx(640f) + 0.5f)
        assertTrue("When page 0 is too full, image pushes cleanly to next page top", imgPage.pageIndex >= 1 && img.y == 0f)
    }

    @Test
    fun `simulationCurl tapIsHorizontal_middleSwipeLowTilt_cornerDragCurlsNaturally`() {
        val w = 1080f
        val h = 2400f
        val state = SimulationCurlGestureState()
        assertEquals(SimulationGrabRegion.MIDDLE, state.grabRegion)

        // 1. Default click/tap trajectory (NEXT & PREV) produces pure horizontal curl (ty == gY == h * 0.5f)
        for (mirrored in listOf(false, true)) {
            for (p in floatArrayOf(0.05f, 0.25f, 0.50f, 0.75f, 0.95f)) {
                val gt = state.computeGrabAndTarget(w = w, h = h, progress = p, mirrored = mirrored, density = 3f)
                assertEquals(w, gt[0], 0.01f)
                assertEquals(h * 0.5f, gt[1], 0.01f)
                assertEquals("mirrored=$mirrored p=$p ty must equal gY", gt[1], gt[3], 0.01f)
            }
        }

        // 2. Middle-band pure horizontal drag stays flat / low-tilt (< 5 deg)
        val midDrag = SimulationCurlGestureState()
        midDrag.beginGesture(startY = h * 0.50f, viewHeight = h)
        midDrag.dragTo(x = w * 0.45f, y = h * 0.50f, viewHeight = h, viewWidth = w)
        val midGt = midDrag.computeGrabAndTarget(w = w, h = h, progress = 0.55f, mirrored = false, density = 3f)
        val midTiltDeg = Math.toDegrees(atan2(abs(midGt[3] - midGt[1]).toDouble(), maxOf(1.0, (midGt[0] - midGt[2]).toDouble())))
        assertTrue("middle horizontal drag tiltDeg=$midTiltDeg must be < 5.0", midTiltDeg < 5.0)

        // 3. Lower-half diagonal drag produces clear natural corner curl (> 18 deg and <= 45.1 deg) & continuous release
        val lowerDiag = SimulationCurlGestureState()
        lowerDiag.beginGesture(startY = h * 0.82f, viewHeight = h)
        lowerDiag.dragTo(x = w * 0.45f, y = h * 0.52f, viewHeight = h, viewWidth = w)
        val lowGt = lowerDiag.computeGrabAndTarget(w = w, h = h, progress = 0.55f, mirrored = false, density = 3f)
        assertTrue(lowGt[2].isFinite() && lowGt[3].isFinite())
        assertTrue(hypot(lowGt[2], lowGt[3] - lowGt[1]) <= w + 1f)
        val lowTiltDeg = Math.toDegrees(atan2(abs(lowGt[3] - lowGt[1]).toDouble(), maxOf(1.0, (lowGt[0] - lowGt[2]).toDouble())))
        assertTrue("lower diagonal drag tiltDeg=$lowTiltDeg should be > 18.0", lowTiltDeg > 18.0)
        assertTrue("lower diagonal drag tiltDeg=$lowTiltDeg should be <= 45.1", lowTiltDeg <= 45.1)

        // 4. Release continues smoothly from last corner with natural non-zero slope (no abrupt vertical snap)
        lowerDiag.release()
        val relStart = lowerDiag.computeGrabAndTarget(w = w, h = h, progress = 0.55f, mirrored = false, density = 3f)
        assertEquals(lowGt[2], relStart[2], 0.01f)
        assertEquals(lowGt[3], relStart[3], 0.01f)
        val relMid = lowerDiag.computeGrabAndTarget(w = w, h = h, progress = 0.72f, mirrored = false, density = 3f)
        assertTrue(relMid[2].isFinite() && relMid[3].isFinite())
        assertTrue("released corner keeps non-zero slope", abs(relMid[3] - relMid[1]) > 40f)

        // 5. Upper-right drag tilts downward naturally (> 18 deg and <= 45.1 deg)
        val upperDiag = SimulationCurlGestureState()
        upperDiag.beginGesture(startY = h * 0.18f, viewHeight = h)
        upperDiag.dragTo(x = w * 0.45f, y = h * 0.48f, viewHeight = h, viewWidth = w)
        val upGt = upperDiag.computeGrabAndTarget(w = w, h = h, progress = 0.55f, mirrored = false, density = 3f)
        assertTrue("upper diagonal drag bends downward", upGt[3] > upGt[1])
        val upTiltDeg = Math.toDegrees(atan2(abs(upGt[3] - upGt[1]).toDouble(), maxOf(1.0, (upGt[0] - upGt[2]).toDouble())))
        assertTrue("upper diagonal drag tiltDeg=$upTiltDeg should be > 18.0", upTiltDeg > 18.0)
        assertTrue("upper diagonal drag tiltDeg=$upTiltDeg should be <= 45.1", upTiltDeg <= 45.1)
    }

    @Test
    fun `simulationReleaseTail progresses smoothly across intermediate frames for commit and snapBack even at extreme progress`() {
        val w = 1080f
        val h = 2400f
        // Full-width drag left where dragOffsetPx ~ -w (releaseProgress == 1.0) MUST still animate out smoothly
        val commitState = SimulationCurlGestureState()
        commitState.beginGesture(startY = h * 0.72f, viewHeight = h)
        commitState.dragTo(x = 560f, y = h * 0.65f, viewHeight = h, viewWidth = w)
        val pre = commitState.computeGrabAndTarget(w = w, h = h, progress = 0.48f, mirrored = false, density = 3f)
        assertTrue("before release crease advances smoothly with finger", pre[2] < w * 0.2f && pre[2] > -w * 0.5f)
        commitState.release(commitTurn = true)
        assertTrue(commitState.isReleased())

        val dur = computeSimulationReleaseDurationMs(
            remainingVisualPx = abs(-1.02f * w - commitState.getReleaseCornerX()),
            totalSpanPx = w * 2.02f,
            releaseVelDpPerSec = 400.0,
            isCommit = true,
        )
        assertTrue("release commit duration $dur must be in 240..320ms", dur in 240..320)

        var prevTx = Float.MAX_VALUE
        for (rawT in floatArrayOf(0.0f, 0.25f, 0.50f, 0.75f, 1.0f)) {
            val eased = easeSimulationReleaseProgress(rawT)
            commitState.setReleaseAnimProgress(eased)
            val gt = commitState.computeGrabAndTarget(w = w, h = h, progress = 1.0f, mirrored = false, density = 3f)
            assertTrue("tx=${gt[2]} finite", gt[2].isFinite() && gt[3].isFinite())
            if (rawT > 0f) {
                assertTrue("tx=${gt[2]} must advance smoothly below prevTx=$prevTx", gt[2] < prevTx)
            }
            if (rawT in 0.1f..0.9f) {
                assertTrue("intermediate frame $rawT must not hard-cut to endX=${-1.02f * w}", gt[2] > -1.02f * w + 5f)
            }
            prevTx = gt[2]
        }
        assertEquals(-1.02f * w, prevTx, 0.5f)
        assertTrue("ease(0.25) leaves substantial tail animation", easeSimulationReleaseProgress(0.25f) < 0.65f)

        // Short-drag snap-back release returns corner monotonically back to right edge startX
        val snapState = SimulationCurlGestureState()
        snapState.beginGesture(startY = h * 0.80f, viewHeight = h)
        snapState.dragTo(x = w * 0.78f, y = h * 0.70f, viewHeight = h, viewWidth = w)
        val snapPre = snapState.computeGrabAndTarget(w = w, h = h, progress = 0.22f, mirrored = false, density = 3f)
        snapState.release(commitTurn = false)
        var lastSnapTx = -Float.MAX_VALUE
        for (rawT in floatArrayOf(0.0f, 0.25f, 0.50f, 0.75f, 1.0f)) {
            val eased = easeSimulationReleaseProgress(rawT)
            snapState.setReleaseAnimProgress(eased)
            val gt = snapState.computeGrabAndTarget(w = w, h = h, progress = 0.22f * (1f - eased), mirrored = false, density = 3f)
            assertTrue(gt[2].isFinite() && gt[3].isFinite())
            if (rawT == 0f) {
                assertEquals(snapPre[2], gt[2], 0.5f)
            } else {
                assertTrue("snap-back tx=${gt[2]} must increase toward w=$w", gt[2] > lastSnapTx)
            }
            lastSnapTx = gt[2]
        }
        assertEquals(w, lastSnapTx, 0.5f)
    }

    @Test
    fun `themeSwitch preserves layoutSignature and reading progress without engine repagination`() = kotlinx.coroutines.runBlocking {
        val baseWidth = 411.0
        val baseHeight = 915.0
        val themes = listOf("light", "sepia", "green", "dark", "custom:my_dark")
        val specs = themes.map { themeSig ->
            com.omnireader.core.model.ScreenLayoutPolicy.resolveReaderLayoutSpec(
                viewportWidthDp = baseWidth,
                viewportHeightDp = baseHeight,
                dualColumnMode = "auto",
                pageTurnMode = "simulation",
                fontSizeSp = 18.0,
                lineHeightMultiplier = 1.7,
                horizontalMarginDp = 24.0,
                paragraphSpacingEm = 0.5,
                firstLineIndent = true,
                fontFamily = "system",
                themeSignature = themeSig,
                safeTopPx = 84f,
                safeBottomPx = 64f,
            )
        }
        val firstLayoutSig = specs.first().layoutSignature
        for (spec in specs) {
            assertEquals("layoutSignature must remain invariant across theme switches", firstLayoutSig, spec.layoutSignature)
        }
        assertEquals(themes.size, specs.map { it.paintSignature }.distinct().size)

        // Simulate reading 5 pages forward in TxtReaderEngine and verify progress stays identical
        val engine = com.omnireader.engine.reader.txt.TxtReaderEngine()
        val body = buildString {
            repeat(180) { idx ->
                append("第${idx + 1}段测试正文：路明非看着屏幕上的倒计时，深吸一口气继续向前阅读这一长段文字内容。\n")
            }
        }
        val book = com.omnireader.core.model.Book(
            bookId = "theme_switch_progress_test",
            format = com.omnireader.core.model.BookFormat.TXT,
            title = "测试书目",
            author = "测试作者",
            sourceType = com.omnireader.core.model.BookOriginType.LOCAL,
            totalChapters = 1,
            addedAt = 1000L,
            lastReadAt = 1000L,
            progressRatio = 0.0,
        )
        engine.openWithRawText(book, body, null)
        val fixedMeasurer = object : TextMeasurer {
            override val lineHeightPx: Float = 24f
            override fun measureCharWidth(ch: Char): Float = 18f
            override fun measureTextWidth(text: String): Float = text.length * 18f
        }
        val typo = TypographyConfig(
            fontSizeSp = 18f,
            lineSpacingMultiplier = 1.7f,
            paddingHorizontalPx = 24f,
            paddingVerticalPx = 28f,
            columnCount = 1,
        )
        engine.updateLayout(420f, 760f, fixedMeasurer, typo)
        repeat(5) { engine.stepPageSync(true) }
        val beforeState = engine.state.value
        val beforeLoc = engine.currentLocator.value
        assertEquals(5, beforeState.currentPageIndex)
        assertTrue((beforeLoc?.charOffset ?: 0) > 0)

        // Even if updateLayout is invoked again with identical geometry, progress is 100% preserved
        engine.updateLayout(420f, 760f, fixedMeasurer, typo)
        val afterState = engine.state.value
        val afterLoc = engine.currentLocator.value
        assertEquals(beforeState.currentChapterIndex, afterState.currentChapterIndex)
        assertEquals(beforeState.currentPageIndex, afterState.currentPageIndex)
        assertEquals(beforeLoc?.charOffset, afterLoc?.charOffset)
    }

    @Test
    fun `unifiedFullWidthSimulationGeometry bezier and centerSpine match HarmonyOS parity`() {
        val w = 1000f
        val h = 700f
        val curl = SimulationCurlGestureState()

        // Forward sweep exits completely past left edge (zero fade-out or half-screen slab needed)
        val fwdStart = curl.computeGrabAndTarget(w, h, 0f, mirrored = false, density = 2f)
        val fwdMid = curl.computeGrabAndTarget(w, h, 0.5f, mirrored = false, density = 2f)
        val fwdEnd = curl.computeGrabAndTarget(w, h, 1f, mirrored = false, density = 2f)
        assertEquals(w, (fwdStart[0] + fwdStart[2]) * 0.5f, 1e-2f)
        assertEquals(w * 0.495f, (fwdMid[0] + fwdMid[2]) * 0.5f, 1e-1f)
        assertTrue("Expected forward crease to exit past x=0, got ${(fwdEnd[0] + fwdEnd[2]) * 0.5f}", (fwdEnd[0] + fwdEnd[2]) * 0.5f < 0f)

        // Backward sweep exits completely past right edge
        val prevStart = curl.computeGrabAndTarget(w, h, 0f, mirrored = true, density = 2f)
        val prevEnd = curl.computeGrabAndTarget(w, h, 1f, mirrored = true, density = 2f)
        assertTrue("Expected backward crease to start past x=0, got ${(prevStart[0] + prevStart[2]) * 0.5f}", (prevStart[0] + prevStart[2]) * 0.5f < 0f)
        assertEquals(w, (prevEnd[0] + prevEnd[2]) * 0.5f, 1e-2f)

        // Quadratic-Bezier crease arc matches HarmonyOS computeSimulationCurlBezierSpec 1:1
        val liftedX = floatArrayOf(500f, 1000f, 1000f, 500f)
        val liftedY = floatArrayOf(0f, 0f, h, h)
        val spec = computeAndroidCurlBezierSpec(liftedX, liftedY, 4, 500f, h * 0.5f, 1f, 0f, w, 0.5f)
        assertTrue(spec != null)
        assertEquals(32f, spec!!.arcBulge, 1e-3f)
        assertEquals(468f, spec.ctrlX, 1e-3f)

        // Resting dual-column center-spine gutter peak alpha parity
        assertEquals(0.070f, computeCenterSpinePeakAlpha(isDark = false, themeWire = "light"), 1e-4f)
        assertEquals(0.070f, computeCenterSpinePeakAlpha(isDark = false, themeWire = "green"), 1e-4f)
        assertEquals(0.078f, computeCenterSpinePeakAlpha(isDark = false, themeWire = "sepia"), 1e-4f)
        assertEquals(0.260f, computeCenterSpinePeakAlpha(isDark = true, themeWire = "dark"), 1e-4f)

        // Simulation easing & velocity-aware release duration bands
        val easeMid = com.omnireader.core.model.PageTurnPhysics.easeForMode("simulation", 0.5f)
        assertTrue("Expected crisp ease-out (>0.70 at t=0.5), got $easeMid", easeMid > 0.70f)
        var prevRel = -1f
        for (t in floatArrayOf(0f, 0.1f, 0.25f, 0.4f, 0.55f, 0.7f, 0.85f, 1f)) {
            val re = easeSimulationReleaseProgress(t)
            assertTrue(re.isFinite() && re >= prevRel)
            prevRel = re
        }

        val slowCommitDur = computeSimulationReleaseDurationMs(700f, 1000f, 0.0, isCommit = true)
        val fastCommitDur = computeSimulationReleaseDurationMs(700f, 1000f, 1800.0, isCommit = true)
        assertTrue(slowCommitDur in 240..320 && fastCommitDur in 240..320)
        assertTrue(fastCommitDur < slowCommitDur)

        val slowCancelDur = computeSimulationReleaseDurationMs(700f, 1000f, 0.0, isCommit = false)
        val fastCancelDur = computeSimulationReleaseDurationMs(700f, 1000f, 1800.0, isCommit = false)
        assertTrue(slowCancelDur in 200..280 && fastCancelDur in 200..280)
        assertTrue(fastCancelDur < slowCancelDur)
    }

    @Test
    fun `themePalettesAndSlidePhysicsMatchHarmonyOsParity`() {
        assertEquals(0xFFFFFFFF.toInt(), TxtThemePalette.LIGHT.bgInt)
        assertEquals(0xFF1F1F1F.toInt(), TxtThemePalette.LIGHT.textInt)
        assertEquals(0xFFF5EFE4.toInt(), TxtThemePalette.SEPIA.bgInt)
        assertEquals(0xFF2C261E.toInt(), TxtThemePalette.SEPIA.textInt)
        assertEquals(0xFFCBE6CE.toInt(), TxtThemePalette.GREEN.bgInt)
        assertEquals(0xFF1E2E22.toInt(), TxtThemePalette.GREEN.textInt)
        assertEquals(0xFF191A1C.toInt(), TxtThemePalette.DARK.bgInt)
        assertEquals(0xFFA6AAB0.toInt(), TxtThemePalette.DARK.textInt)

        assertEquals(360, com.omnireader.core.model.PageTurnPhysics.computeCommitDurationMs("slide", 1000.0, 1000.0, 0.0))
        assertEquals(220, com.omnireader.core.model.PageTurnPhysics.computeCancelDurationMs("slide", 500.0, 1000.0))
        assertEquals(
            setOf(PageTurnMode.SLIDE, PageTurnMode.SIMULATION, PageTurnMode.SCROLL, PageTurnMode.NONE),
            PageTurnMode.entries.toSet(),
        )

        // Unified continuous single-column page curl:
        // 1) 1:1 crease-follow across the full width (no 50%W stall) + stable corner anchor enabling genuine vertical drag
        val gesture = SimulationCurlGestureState()
        val out5 = FloatArray(5)
        gesture.beginGesture(startY = 1848f, viewHeight = 2200f)
        gesture.dragTo(x = 900f, y = 1848f, viewHeight = 2200f, viewWidth = 1080f)
        gesture.dragTo(x = 540f, y = 1848f, viewHeight = 2200f, viewWidth = 1080f)
        gesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.35f, turningNext = true, out5 = out5)
        assertEquals("Crease midX must follow deltaX 1:1 (1080 - 360 = 720)", 720f, (out5[0] + out5[2]) * 0.5f, 2f)
        assertTrue("Bottom grab must anchor fy near bottom edge below ay", out5[3] > out5[1])
        assertEquals("Unified continuous mode must have modeCode = 0", 0f, out5[4], 0.01f)

        // Deep left drag sweeps crease past screen center (no 0.5W stall)
        gesture.dragTo(x = 120f, y = 1848f, viewHeight = 2200f, viewWidth = 1080f)
        gesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.80f, turningNext = true, out5 = out5)
        val deepCreaseX = (out5[0] + out5[2]) * 0.5f
        assertTrue("Deep left drag must advance crease past 0.5W (got $deepCreaseX)", deepCreaseX < 1080f * 0.35f)

        // Vertical drag from bottom corner upward keeps anchor fy near bottom so fold line tilts like real paper
        val anchorBeforeUp = out5[3]
        gesture.dragTo(x = 520f, y = 600f, viewHeight = 2200f, viewWidth = 1080f)
        gesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.40f, turningNext = true, out5 = out5)
        assertTrue("Anchor fy must stay anchored near bottom when dragging finger up", out5[3] > 2200f * 0.85f)
        assertTrue("Vertical drag must create real vertical tilt (fy - ay > 600px)", out5[3] - out5[1] > 600f)
        assertTrue("Anchor fy must remain stable during vertical drag", kotlin.math.abs(out5[3] - anchorBeforeUp) < 40f)

        // Out-of-bounds finger drag (far left / top / bottom / right) stays spine-constrained and finite
        val oobCoords = arrayOf(
            floatArrayOf(-600f, -800f),
            floatArrayOf(-600f, 3200f),
            floatArrayOf(1600f, -400f),
            floatArrayOf(1600f, 2800f),
        )
        for (pt in oobCoords) {
            gesture.dragTo(x = pt[0], y = pt[1], viewHeight = 2200f, viewWidth = 1080f)
            gesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.90f, turningNext = true, out5 = out5)
            assertTrue(out5[0].isFinite() && out5[1].isFinite())
            assertTrue("Spine radius constraint must hold for OOB (${pt[0]}, ${pt[1]})", hypot(out5[0], out5[1] - out5[3]) <= 1080f + 1.5f)
            assertTrue("Top spine corner constraint must hold", hypot(out5[0], out5[1]) <= hypot(1080f, out5[3]) + 1.5f)
            assertTrue("Bottom spine corner constraint must hold", hypot(out5[0], out5[1] - 2200f) <= hypot(1080f, 2200f - out5[3]) + 1.5f)
        }

        // 1b) Middle-zone drag stays flat on horizontal drag, and tilts smoothly both up & down when dragged vertically
        val midGesture = SimulationCurlGestureState()
        midGesture.beginGesture(startY = 1100f, viewHeight = 2200f)
        midGesture.dragTo(x = 850f, y = 1100f, viewHeight = 2200f, viewWidth = 1080f)
        midGesture.dragTo(x = 600f, y = 1100f, viewHeight = 2200f, viewWidth = 1080f)
        midGesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.25f, turningNext = true, out5 = out5)
        assertEquals(0f, out5[4], 0.01f)
        assertTrue("Horizontal middle drag stays flat (|fy - ay| < 1px)", kotlin.math.abs(out5[3] - out5[1]) < 1f)
        // Dragging UP from middle tilts fold line upward (fy stays at 1100 while ay moves up)
        midGesture.dragTo(x = 520f, y = 550f, viewHeight = 2200f, viewWidth = 1080f)
        midGesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.45f, turningNext = true, out5 = out5)
        assertEquals(1100f, out5[3], 1f)
        assertTrue("Dragging UP from middle must pull ay well above fy", out5[1] < out5[3] - 300f)
        // Dragging DOWN from middle tilts fold line downward seamlessly
        midGesture.dragTo(x = 520f, y = 1650f, viewHeight = 2200f, viewWidth = 1080f)
        midGesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.45f, turningNext = true, out5 = out5)
        assertEquals(1100f, out5[3], 1f)
        assertTrue("Dragging DOWN from middle must pull ay well below fy", out5[1] > out5[3] + 300f)

        // 1c) PREV page turn starts seamlessly from left edge (midX = 0) and advances 1:1 rightward
        val prevGesture = SimulationCurlGestureState()
        prevGesture.beginGesture(startY = 1100f, viewHeight = 2200f)
        prevGesture.dragTo(x = 180f, y = 1100f, viewHeight = 2200f, viewWidth = 1080f)
        prevGesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.0f, turningNext = false, out5 = out5)
        assertEquals("PREV drag start must keep crease at left edge (midX = 0)", 0f, (out5[0] + out5[2]) * 0.5f, 1f)
        prevGesture.dragTo(x = 480f, y = 1100f, viewHeight = 2200f, viewWidth = 1080f)
        prevGesture.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.30f, turningNext = false, out5 = out5)
        assertEquals("PREV drag must advance crease 1:1 with deltaX (300px)", 300f, (out5[0] + out5[2]) * 0.5f, 2f)

        // 1d) Small diagonal nudge in top/bottom zone must never explode fold-line intercept across page
        val topNudge = SimulationCurlGestureState()
        topNudge.beginGesture(startY = 0.25f * 1848f, viewHeight = 1848f)
        topNudge.dragTo(x = 0.85f * 1264f, y = 0.25f * 1848f, viewHeight = 1848f, viewWidth = 1264f)
        topNudge.dragTo(x = 0.85f * 1264f - 20f, y = 0.25f * 1848f + 36f, viewHeight = 1848f, viewWidth = 1264f)
        topNudge.resolvePageCurlTouchAndCorner(1264f, 1848f, progress = 0.02f, turningNext = true, out5 = out5)
        val topMidX = (out5[0] + out5[2]) * 0.5f
        val topMidY = (out5[1] + out5[3]) * 0.5f
        val topXIntercept = topMidX - (0f - topMidY) * ((out5[3] - out5[1]) / (out5[2] - out5[0]))
        assertTrue("Top nudge xTop must stay near right edge (got $topXIntercept)", topXIntercept > 1264f * 0.92f)

        val botNudge = SimulationCurlGestureState()
        botNudge.beginGesture(startY = 0.75f * 1848f, viewHeight = 1848f)
        botNudge.dragTo(x = 0.85f * 1264f, y = 0.75f * 1848f, viewHeight = 1848f, viewWidth = 1264f)
        botNudge.dragTo(x = 0.85f * 1264f - 20f, y = 0.75f * 1848f - 36f, viewHeight = 1848f, viewWidth = 1264f)
        botNudge.resolvePageCurlTouchAndCorner(1264f, 1848f, progress = 0.02f, turningNext = true, out5 = out5)
        val botMidX = (out5[0] + out5[2]) * 0.5f
        val botMidY = (out5[1] + out5[3]) * 0.5f
        val botXIntercept = botMidX - (1848f - botMidY) * ((out5[3] - out5[1]) / (out5[2] - out5[0]))
        assertTrue("Bottom nudge xBot must stay near right edge (got $botXIntercept)", botXIntercept > 1264f * 0.92f)

        // 1e) Small reverse tremors in TOP/BOTTOM never flip 180deg to opposite corner; MIDDLE stays calm
        topNudge.dragTo(x = 0.85f * 1264f - 60f, y = 0.25f * 1848f - 80f, viewHeight = 1848f, viewWidth = 1264f)
        topNudge.resolvePageCurlTouchAndCorner(1264f, 1848f, progress = 0.05f, turningNext = true, out5 = out5)
        assertTrue("TOP drag reverse tremor must keep ay >= fy (never flip to BOTTOM)", out5[1] >= out5[3] - 0.01f)

        botNudge.dragTo(x = 0.85f * 1264f - 60f, y = 0.75f * 1848f + 80f, viewHeight = 1848f, viewWidth = 1264f)
        botNudge.resolvePageCurlTouchAndCorner(1264f, 1848f, progress = 0.05f, turningNext = true, out5 = out5)
        assertTrue("BOTTOM drag reverse tremor must keep ay <= fy (never flip to TOP)", out5[1] <= out5[3] + 0.01f)

        val midWobble = SimulationCurlGestureState()
        midWobble.beginGesture(startY = 924f, viewHeight = 1848f)
        midWobble.dragTo(x = 0.90f * 1264f, y = 924f, viewHeight = 1848f, viewWidth = 1264f)
        midWobble.dragTo(x = 0.90f * 1264f - 60f, y = 924f + 20f, viewHeight = 1848f, viewWidth = 1264f)
        midWobble.resolvePageCurlTouchAndCorner(1264f, 1848f, progress = 0.05f, turningNext = true, out5 = out5)
        val mwSlope = (out5[3] - out5[1]) / (out5[2] - out5[0])
        val mwSpan = kotlin.math.abs(1848f * mwSlope)
        assertTrue("MIDDLE small vertical wobble must stay calm (|xTop-xBot|=$mwSpan)", mwSpan < 1264f * 0.08f)

        // 2) Live drag enforces left-spine constraint (cx >= 0) even on deep left drag
        val constrainedDeep = computeBezierPageCurlGeometry(
            w = 1080f, h = 2200f, rawAx = 60f, rawAy = 1400f, fx = 1080f, fy = 2200f, enforceLeftSpine = true,
        )
        assertTrue(constrainedDeep.valid)
        assertTrue("Live drag must enforce cx >= 0 left-spine binding", constrainedDeep.cx >= -0.01f)

        // 3) Commit release (enforceLeftSpine = false) sweeps monotonically past screen center without lock-up
        val bottomCurl = computeBezierPageCurlGeometry(w = 1080f, h = 2200f, rawAx = 520f, rawAy = 1750f, fx = 1080f, fy = 2200f, enforceLeftSpine = false)
        assertTrue(bottomCurl.valid)
        val topCurl = computeBezierPageCurlGeometry(w = 1080f, h = 2200f, rawAx = 460f, rawAy = 360f, fx = 1080f, fy = 0f, enforceLeftSpine = false)
        assertTrue(topCurl.valid)
        val pastCenterCurl = computeBezierPageCurlGeometry(w = 1080f, h = 2200f, rawAx = -320f, rawAy = 1750f, fx = 1080f, fy = 2200f, enforceLeftSpine = false)
        assertTrue(pastCenterCurl.valid)
        assertTrue("Crease must advance monotonically past screen center on release", pastCenterCurl.ex < bottomCurl.ex)

        // 4) Tap/trajectory PREV & NEXT curls converge smoothly to exact flat endpoints (never rotate into a horizontal bar)
        val tapBotPrev = SimulationCurlGestureState()
        tapBotPrev.beginGesture(startY = 1800f, viewHeight = 2200f)
        tapBotPrev.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.0f, turningNext = false, out5 = out5)
        assertTrue("PREV trajectory p=0 must start cleanly off-screen (ax=${out5[0]})", out5[0] <= -1080f * 1.10f)
        assertEquals("PREV trajectory p=0 must have ay == fy", out5[3], out5[1], 0.5f)
        tapBotPrev.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 0.96f, turningNext = false, out5 = out5)
        val lateSlope = kotlin.math.abs((out5[3] - out5[1]) / (out5[2] - out5[0]))
        assertTrue("PREV trajectory near p=1 must keep diagonal corner angle instead of rotating horizontal (slope=$lateSlope)", lateSlope < 1.0f)
        tapBotPrev.resolvePageCurlTouchAndCorner(1080f, 2200f, progress = 1.0f, turningNext = false, out5 = out5)
        assertEquals("PREV trajectory p=1 must settle flat at ax == w", 1080f, out5[0], 0.5f)
        assertEquals("PREV trajectory p=1 must settle flat at ay == fy", out5[3], out5[1], 0.5f)
    }

    @Test
    fun `backgroundNeighborRaster_installsAtomically_discardsStaleAndSupportsSyncFallback`() {
        val renders = mutableListOf<String>()
        val destroyed = mutableListOf<String>()
        val pool = com.omnireader.core.model.ThreeSlotBufferPool(
            createBuffer = { w, h -> "buf_${w}x${h}_${renders.size}" },
            destroyBuffer = { destroyed.add(it) },
            renderToBuffer = { _, key, _, _ -> renders.add(key) },
        )
        pool.ensureSlots("p0", "p1", "p2", 1080, 2400)
        val initialRenders = pool.totalRenders

        // Deferred forward rotate leaves NEXT unrendered (null key)
        pool.rotateNext(null, 1080, 2400)
        assertEquals("p1", pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.PREV))
        assertEquals("p2", pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.CURRENT))
        assertEquals(null, pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.NEXT))
        val oldPrevBuf = pool.getSlotBuffer(com.omnireader.core.model.PageSlotIndex.NEXT)

        // Matching off-thread buffer swaps in atomically and returns displaced staging buffer
        val displaced = pool.installRenderedBuffer(
            index = com.omnireader.core.model.PageSlotIndex.NEXT,
            key = "p3",
            newBuffer = "bg_p3",
            widthPx = 1080,
            heightPx = 2400,
        )
        assertEquals(oldPrevBuf, displaced)
        assertEquals("p3", pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.NEXT))
        assertEquals("bg_p3", pool.getSlotBuffer(com.omnireader.core.model.PageSlotIndex.NEXT))
        assertFalse(pool.isSlotDirty(com.omnireader.core.model.PageSlotIndex.NEXT))
        assertEquals(initialRenders + 1, pool.totalRenders)

        // Generation & key guard rejects stale, mismatched, or detached results
        assertTrue(isBackgroundRasterResultValid(5L, 5L, "p3", "p3", hasCurrentSlot = true))
        assertFalse(isBackgroundRasterResultValid(4L, 5L, "p3", "p3", hasCurrentSlot = true))
        assertFalse(isBackgroundRasterResultValid(5L, 5L, "p4", "p3", hasCurrentSlot = true))
        assertFalse(isBackgroundRasterResultValid(5L, 5L, null, "p3", hasCurrentSlot = true))
        assertFalse(isBackgroundRasterResultValid(5L, 5L, "p3", "p3", hasCurrentSlot = false))

        // Synchronous fallback fills missing neighbor safely when rapid tap arrives early
        pool.rotateNext(null, 1080, 2400)
        pool.ensureSlots(
            pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.PREV),
            pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.CURRENT),
            "p4",
            1080,
            2400,
        )
        assertEquals("p4", pool.getSlotKey(com.omnireader.core.model.PageSlotIndex.NEXT))
        assertFalse(pool.isSlotDirty(com.omnireader.core.model.PageSlotIndex.NEXT))
        pool.releaseAll()
        assertTrue(destroyed.isNotEmpty())
    }

    @Test
    fun `simulationDragContinuity_wideScreenMapping_releaseSmooth_andThresholdParity`() {
        val w = 940f
        val h = 665f
        val state = SimulationCurlGestureState()
        state.beginGesture(h * 0.5f, h)
        state.dragTo(w * 0.15f, h * 0.5f, h, w)
        val gtEnd = state.computeGrabAndTarget(w, h, 0.85f, mirrored = false, density = 2f)
        val midX = (gtEnd[0] + gtEnd[2]) * 0.5f
        assertTrue("Expected crease near left edge (<= 0.06W), got $midX", midX <= w * 0.06f)

        state.dragTo(w * 0.55f, h * 0.65f, h, w)
        state.computeGrabAndTarget(w, h, 0.45f, mirrored = false, density = 2f)
        val lastX = state.getLastCornerX()
        val lastY = state.getLastCornerY()
        state.release(commitTurn = true)
        val dur = computeSimulationReleaseDurationMs(abs(-1.02f * w - lastX), w * 2.02f, 0.0, isCommit = true)
        val firstT = easeSimulationReleaseProgress((1000f / 120f) / dur.toFloat())
        state.setReleaseAnimProgress(firstT)
        state.computeGrabAndTarget(w, h, 0.45f, mirrored = false, density = 2f)
        val jumpRatio = hypot(state.getLastCornerX() - lastX, state.getLastCornerY() - lastY) / w
        assertTrue("Expected first-frame jump <= 0.08W, got $jumpRatio", jumpRatio <= 0.08f)

        val cancelState = SimulationCurlGestureState()
        cancelState.beginGesture(h * 0.80f, h)
        cancelState.dragTo(w * 0.80f, h * 0.78f, h, w)
        cancelState.computeGrabAndTarget(w, h, 0.20f, mirrored = false, density = 2f)
        cancelState.release(commitTurn = false)
        cancelState.setReleaseAnimProgress(1f)
        cancelState.computeGrabAndTarget(w, h, 0f, mirrored = false, density = 2f)
        assertTrue(cancelState.getRemainingCancelDistance(w, h, mirrored = false) < 0.5f)

        assertTrue(com.omnireader.core.model.PageTurnPhysics.shouldCommitTurn("simulation", -160.0, 0.0, 940.0, true))
        assertFalse(com.omnireader.core.model.PageTurnPhysics.shouldCommitTurn("simulation", -140.0, 0.0, 940.0, true))
        assertTrue(com.omnireader.core.model.PageTurnPhysics.shouldCommitTurn("simulation", -88.0, 0.0, 400.0, true))
        assertFalse(com.omnireader.core.model.PageTurnPhysics.shouldCommitTurn("simulation", -80.0, 0.0, 400.0, true))
    }

    @Test
    fun `singleColBoundedRoll_relativeProgress_easingAndDualSpinePhase_matchHarmonyOsParity`() {
        val w = 940f
        val h = 665f

        // 1. Relative drag progress from mid-screen (0.5W) starts strictly at 0 (zero teleport!)
        val spanWide = com.omnireader.core.model.PageTurnPhysics.computeEffectiveDragSpanPx(w.toDouble(), 1.0)
        assertEquals(720.0, spanWide, 0.01)
        val spanDual = com.omnireader.core.model.PageTurnPhysics.computeEffectiveDragSpanPx(w.toDouble(), 1.0, 2)
        assertEquals(420.0, spanDual, 0.01)
        assertEquals(0.0, com.omnireader.core.model.PageTurnPhysics.computeRelativeDragProgress(w * 0.5, w * 0.5, spanWide, true), 1e-4)
        val smallLeft = com.omnireader.core.model.PageTurnPhysics.computeRelativeDragProgress(w * 0.5, w * 0.5 - 24.0, spanWide, true)
        assertTrue("Expected tiny first-drag jump <= 0.08, got $smallLeft", smallLeft <= 0.08)
        assertTrue(com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(0.25, 0.0))
        assertFalse(com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(0.18, 0.0))
        assertFalse(com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(0.30, -500.0))
        assertTrue(com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(0.16, 0.0, 2))
        assertFalse(com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(0.12, 0.0, 2))
        assertTrue(com.omnireader.core.model.PageTurnPhysics.shouldCommitSimulationProgress(0.05, 340.0, 2))

        // 2. Click simulation bezier (0.28, 0.42, 0.40, 1.0): t=0.20 sits inside 30%..38%
        val p20 = com.omnireader.core.model.PageTurnPhysics.easeForMode("simulation", 0.20f)
        assertTrue("Expected t=0.20 progress in 0.30..0.38, got $p20", p20 in 0.30f..0.38f)

        // 3. Single-column bounded-roll geometry: peaks <= 0.26W, restrained arch/tilt, PREV unobstructed
        val roll0 = computeSingleColumnRollGeometry(w, h, 0f, turningNext = true)
        val roll50N = computeSingleColumnRollGeometry(w, h, 0.5f, turningNext = true)
        val roll50Tilt = computeSingleColumnRollGeometry(w, h, 0.5f, turningNext = true, tiltRatio = 1f)
        val roll1 = computeSingleColumnRollGeometry(w, h, 1f, turningNext = true)
        assertFalse(roll0.valid)
        assertFalse(roll1.valid)
        assertTrue(roll50N.valid)
        assertTrue("rollW=${roll50N.maxRollW} must be <= 0.265W", roll50N.maxRollW <= w * 0.265f)
        assertTrue("Restrained WeRead-style arch <= 0.008W", kotlin.math.abs(roll50N.creaseCtrlX - roll50N.creaseX) <= w * 0.008f)
        assertTrue("Restrained skew <= 0.11H", kotlin.math.abs(roll50Tilt.creaseTopX - roll50Tilt.creaseX) <= h * 0.11f)
        assertEquals(w * 0.5f, roll50N.creaseX, 0.5f)
        assertTrue("NEXT flap sits left of crease", roll50N.outerTopX < roll50N.creaseTopX)

        val roll25P = computeSingleColumnRollGeometry(w, h, 0.25f, turningNext = false)
        assertEquals(w * 0.25f, roll25P.creaseX, 0.5f)
        assertTrue("PREV flap extends RIGHT of crease, leaving [0, creaseX] unobstructed", roll25P.outerTopX > roll25P.creaseTopX)

        // 4. Dual-column center-spine hinged two-phase invariants (NEXT & PREV)
        val spineN0 = computeDualSpinePhaseGeometry(w, 0.0f, turningNext = true)
        val spineN25 = computeDualSpinePhaseGeometry(w, 0.25f, turningNext = true)
        val spineN50 = computeDualSpinePhaseGeometry(w, 0.50f, turningNext = true)
        val spineN75 = computeDualSpinePhaseGeometry(w, 0.75f, turningNext = true)
        val spineN100 = computeDualSpinePhaseGeometry(w, 1.0f, turningNext = true)
        assertEquals(w * 0.5f, spineN25.spineX, 0.1f)
        assertTrue(spineN0.isPhase1 && spineN0.leafOnRight && spineN0.leafUseFrom)
        assertEquals(w * 0.5f, spineN0.leafWidthPx, 0.5f)
        assertTrue(spineN25.isPhase1 && spineN25.leafOnRight && spineN25.leafUseFrom && spineN25.leftBaseUseFrom && !spineN25.rightBaseUseFrom)
        assertEquals(0f, spineN50.leafWidthPx, 0.5f)
        assertEquals(1f, spineN50.sinLift, 0.01f)
        assertTrue(!spineN75.isPhase1 && !spineN75.leafOnRight && !spineN75.leafUseFrom)
        assertEquals(w * 0.5f, spineN100.leafWidthPx, 0.5f)

        val spineP25 = computeDualSpinePhaseGeometry(w, 0.25f, turningNext = false)
        val spineP75 = computeDualSpinePhaseGeometry(w, 0.75f, turningNext = false)
        assertTrue(spineP25.isPhase1 && !spineP25.leafOnRight && spineP25.leafUseFrom && !spineP25.leftBaseUseFrom && spineP25.rightBaseUseFrom)
        assertTrue(!spineP75.isPhase1 && spineP75.leafOnRight && !spineP75.leafUseFrom)
    }

    @Test
    fun `dualSpineSoftPageMesh_3dLift_cornerTwist_restingFlatAndOpaqueInvariants`() {
        val w = 1000f
        val h = 700f
        val verts = FloatArray(SPINE_MESH_VERTEX_COUNT * 2)
        val colors = IntArray(SPINE_MESH_VERTEX_COUNT)
        val colsPlus1 = SPINE_MESH_FULL_COLS + 1

        // 1. Resting p=0 & p=1 strictly flat, zero lift, all vertices alpha=255
        for (p in floatArrayOf(0f, 1f)) {
            val res = computeDualSpineSoftPageMesh(w, h, p, turningNext = true, tiltRatio = 0f, outVerts = verts, outColors = colors)
            assertEquals(0f, res.maxLiftZ, 0.001f)
            assertEquals(0f, res.sinLift, 0.001f)
            for (c in colors) {
                assertEquals(0xFF, (c ushr 24) and 0xFF)
            }
        }

        // 2. Phase 1 (p=0.25): hinge pinned at W/2, real 3D lift + perspective flare, right half >= W/2
        val m25 = computeDualSpineSoftPageMesh(w, h, 0.25f, turningNext = true, tiltRatio = 0f, outVerts = verts, outColors = colors)
        assertTrue(m25.isPhase1 && m25.leafOnRight && m25.leafUseFrom)
        assertTrue("Expected real 3D lift z > 0, got ${m25.maxLiftZ}", m25.maxLiftZ > 20f)
        assertTrue("Expected perspective height flare > h", (m25.outerEdgeY[SPINE_MESH_ROWS] - m25.outerEdgeY[0]) > h)
        for (row in 0..SPINE_MESH_ROWS) {
            val hingeIdx = (row * colsPlus1 + SPINE_MESH_HALF_COLS) * 2
            assertEquals(w * 0.5f, verts[hingeIdx], 0.01f)
            for (col in SPINE_MESH_HALF_COLS..SPINE_MESH_FULL_COLS) {
                assertTrue(verts[(row * colsPlus1 + col) * 2] >= w * 0.5f - 0.01f)
            }
        }
        for (c in colors) {
            assertEquals(0xFF, (c ushr 24) and 0xFF)
        }

        // 3. Phase 2 (p=0.75): left half <= W/2, uses destination page L2
        val m75 = computeDualSpineSoftPageMesh(w, h, 0.75f, turningNext = true, tiltRatio = 0f, outVerts = verts, outColors = colors)
        assertTrue(!m75.isPhase1 && !m75.leafOnRight && !m75.leafUseFrom)
        for (row in 0..SPINE_MESH_ROWS) {
            for (col in 0..SPINE_MESH_HALF_COLS) {
                assertTrue(verts[(row * colsPlus1 + col) * 2] <= w * 0.5f + 0.01f)
            }
        }

        // 4. Corner twist lag: bottom drag leads bottom; top drag leads top
        val mBot = computeDualSpineSoftPageMesh(w, h, 0.25f, turningNext = true, tiltRatio = -0.85f, outVerts = verts, outColors = colors)
        assertTrue("Bottom corner drag must lead bottom edge", mBot.thetaBottomRad > mBot.thetaTopRad + 0.15f)
        val mTop = computeDualSpineSoftPageMesh(w, h, 0.25f, turningNext = true, tiltRatio = 0.85f, outVerts = verts, outColors = colors)
        assertTrue("Top corner drag must lead top edge", mTop.thetaTopRad > mTop.thetaBottomRad + 0.15f)
    }

    @Test
    fun `dualColumn symmetric margin syncs outerMargin and spineMargin with narrow clamp and anchor fidelity`() {
        val vpW = 940f
        val vpH = 665f
        val spineX = vpW * 0.5f

        // 1. Margin sweep across schema range (12 -> 24 -> 40): outerMargin == spineMargin == columnGap / 2 strictly
        val margins = listOf(12f, 24f, 40f)
        var prevGap = -1f
        var prevColW = Float.MAX_VALUE
        for (m in margins) {
            val met = resolvePagedColumnMetrics(vpW, columnCount = 2, requestedHorizontalMargin = m)
            assertEquals(2, met.columnCount)
            assertEquals(m, met.outerMargin, 0.001f)
            assertEquals(m, met.spineMargin, 0.001f)
            assertEquals(m * 2f, met.columnGap, 0.001f)
            assertEquals(resolveSymmetricDualColumnGutter(m), met.columnGap, 0.001f)
            assertEquals(spineX, met.spineX, 0.001f)
            // Exact symmetry around W/2
            assertEquals(met.spineMargin, met.spineX - (met.leftColX + met.columnWidth), 0.001f)
            assertEquals(met.spineMargin, met.rightColX - met.spineX, 0.001f)
            assertEquals(met.outerMargin, vpW - (met.rightColX + met.columnWidth), 0.001f)
            assertTrue(met.columnGap > prevGap)
            assertTrue(met.columnWidth < prevColW)
            prevGap = met.columnGap
            prevColW = met.columnWidth
        }

        // 2. Single-column mode remains untouched (no spine margin / gutter)
        val single = resolvePagedColumnMetrics(vpW, columnCount = 1, requestedHorizontalMargin = 28f)
        assertEquals(1, single.columnCount)
        assertEquals(28f, single.outerMargin, 0.001f)
        assertEquals(0f, single.spineMargin, 0.001f)
        assertEquals(0f, single.columnGap, 0.001f)
        assertEquals(vpW - 56f, single.columnWidth, 0.001f)

        // 3. Extremely small margin (< 8) keeps safe spineMargin floor to avoid column collision
        val tiny = resolvePagedColumnMetrics(vpW, columnCount = 2, requestedHorizontalMargin = 4f)
        assertEquals(4f, tiny.outerMargin, 0.001f)
        assertEquals(8f, tiny.spineMargin, 0.001f)
        assertEquals(16f, tiny.columnGap, 0.001f)

        // 4. Extremely narrow dual-column viewport with huge margin shrinks proportionally without negative width or crossing W/2
        val narrow = resolvePagedColumnMetrics(300f, columnCount = 2, requestedHorizontalMargin = 80f)
        assertTrue(narrow.outerMargin >= 0f && narrow.spineMargin >= 0f)
        assertEquals(narrow.outerMargin, narrow.spineMargin, 0.001f)
        assertTrue(narrow.columnWidth >= 120f - 0.01f)
        assertTrue(narrow.leftColX + narrow.columnWidth <= narrow.spineX + 0.001f)
        assertTrue(narrow.rightColX >= narrow.spineX - 0.001f)

        // 5. Dual-column repeated margin sweep preserves logicalAnchorCharOffset with zero backward drift
        runBlocking {
            val sb = StringBuilder()
            for (i in 1..120) {
                sb.append("第").append(i).append("段：双栏对称页边距重排锚点保真测试文本内容。\n")
            }
            val engine = TxtReaderEngine()
            val measurer = object : TextMeasurer {
                override val lineHeightPx: Float = 24f
                override fun measureCharWidth(ch: Char): Float = 16f
                override fun measureTextWidth(text: String): Float = text.length * 16f
            }
            val chapterText = "第一章 对称边距\n" + sb.toString()
            engine.openWithRawText(
                book = com.omnireader.core.model.Book(
                    bookId = "local:margin-test",
                    title = "边距测试",
                    author = "测试",
                    format = com.omnireader.core.model.BookFormat.TXT,
                    sourceType = com.omnireader.core.model.BookOriginType.LOCAL,
                    localPath = "/mem/margin.txt",
                    fileSize = chapterText.toByteArray().size.toLong(),
                    charset = "UTF-8",
                    totalChapters = 1,
                    addedAt = 1000L,
                    lastReadAt = 1000L,
                    progressRatio = 0.0,
                ),
                rawText = chapterText,
                initialLocator = null,
            )
            val baseTypo = TypographyConfig(fontSizeSp = 16f, lineSpacingMultiplier = 1.4f, paddingHorizontalPx = 24f, paddingVerticalPx = 24f, columnCount = 2)
            engine.updateLayout(vpW, vpH, measurer, baseTypo)
            assertTrue(engine.nextPage())
            assertTrue(engine.nextPage())
            val anchorAfterFlip = engine.currentLocator.value?.charOffset ?: 0
            assertTrue("Expected positive anchor after flips, got $anchorAfterFlip", anchorAfterFlip > 0)
            for (m in listOf(12f, 40f, 16f, 36f, 24f)) {
                engine.updateLayout(
                    vpW,
                    vpH,
                    measurer,
                    baseTypo.copy(paddingHorizontalPx = m, columnGutterPx = resolveSymmetricDualColumnGutter(m)),
                )
                assertEquals(anchorAfterFlip, engine.currentLocator.value?.charOffset)
            }
        }
    }
}
