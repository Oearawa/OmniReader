package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.abs

class ReaderInteractionControllersTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun loadInteractionVectors(): File {
        val candidates = listOf(
            File("../../shared/test-vectors/reader_interaction.vectors.json"),
            File("../shared/test-vectors/reader_interaction.vectors.json"),
            File("shared/test-vectors/reader_interaction.vectors.json"),
        )
        return candidates.firstOrNull { it.isFile }
            ?: error("Could not locate shared/test-vectors/reader_interaction.vectors.json")
    }

    @Test
    fun pageTurnPhysics_abortAnim_overlayTapIsolation_andGlobalBack_matchAllSharedVectors() {
        val root = json.parseToJsonElement(loadInteractionVectors().readText(Charsets.UTF_8)).jsonObject
        val cfgObj = root["physicsConfig"]!!.jsonObject
        val config = PageTurnPhysicsConfig(
            touchSlop = cfgObj["touchSlop"]!!.jsonPrimitive.double,
            commitDistanceRatio = cfgObj["commitDistanceRatio"]!!.jsonPrimitive.double,
            commitVelocityThreshold = cfgObj["commitVelocityThreshold"]!!.jsonPrimitive.double,
            pullBackCancelDistance = cfgObj["pullBackCancelDistance"]!!.jsonPrimitive.double,
            lastMoveUpdateSlop = cfgObj["lastMoveUpdateSlop"]!!.jsonPrimitive.double,
            maxRubberBandRatio = cfgObj["maxRubberBandRatio"]!!.jsonPrimitive.double,
            rubberBandDampingRatio = cfgObj["rubberBandDampingRatio"]!!.jsonPrimitive.double,
            minAnimDurationMs = cfgObj["minAnimDurationMs"]!!.jsonPrimitive.int,
            maxAnimDurationMs = cfgObj["maxAnimDurationMs"]!!.jsonPrimitive.int,
            crossChapterCooldownMs = cfgObj["crossChapterCooldownMs"]!!.jsonPrimitive.long,
        )

        val gestureCases = root["gesturePhysicsCases"]!!.jsonArray
        assertTrue(gestureCases.size >= 12)
        for (item in gestureCases) {
            val c = item.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            val moveSteps = c["moveSteps"]?.jsonArray?.map { it.jsonPrimitive.double }.orEmpty()
            val actual = PageTurnPhysicsController.evaluateStateless(
                viewportWidth = c["viewportWidth"]!!.jsonPrimitive.double,
                initialDx = c["initialDx"]!!.jsonPrimitive.double,
                initialDy = c["initialDy"]!!.jsonPrimitive.double,
                finalDx = c["finalDx"]!!.jsonPrimitive.double,
                velocityPerSec = c["velocityPerSec"]!!.jsonPrimitive.double,
                hasPrev = c["hasPrev"]!!.jsonPrimitive.boolean,
                hasNext = c["hasNext"]!!.jsonPrimitive.boolean,
                config = config,
                moveSteps = moveSteps,
            )
            assertEquals("$id: lockedDirection", c["expectedLockedDirection"]!!.jsonPrimitive.content, actual.lockedDirection.name)
            assertEquals("$id: outcome", c["expectedOutcome"]!!.jsonPrimitive.content, actual.outcome.name)
            assertEquals("$id: isRubberBand", c["expectedRubberBand"]!!.jsonPrimitive.boolean, actual.isRubberBand)
            val expOffset = c["expectedClampedDragOffset"]!!.jsonPrimitive.double
            assertTrue(
                "$id: clampedDragOffset expected $expOffset got ${actual.clampedDragOffset}",
                abs(actual.clampedDragOffset - expOffset) <= 0.05,
            )
        }

        val abortCases = root["abortAnimCases"]!!.jsonArray
        assertTrue(abortCases.size >= 4)
        for (item in abortCases) {
            val a = item.jsonObject
            val id = a["id"]!!.jsonPrimitive.content
            val actual = PageTurnPhysicsController.evaluateAbortAnimSettlement(
                isAnimating = a["isAnimating"]!!.jsonPrimitive.boolean,
                pendingDirection = DragDirectionLock.valueOf(a["pendingDirection"]!!.jsonPrimitive.content),
                currentPage = a["currentPage"]!!.jsonPrimitive.int,
                totalPages = a["totalPages"]!!.jsonPrimitive.int,
            )
            assertEquals("$id: settledPage", a["expectedSettledPage"]!!.jsonPrimitive.int, actual.settledPage)
            assertEquals("$id: committedPendingTurn", a["expectedCommittedPendingTurn"]!!.jsonPrimitive.boolean, actual.committedPendingTurn)
            assertEquals("$id: resetOffsetToZero", a["expectedResetOffsetToZero"]!!.jsonPrimitive.boolean, actual.resetOffsetToZero)
        }

        val tapCases = root["overlayTapIsolationCases"]!!.jsonArray
        assertTrue(tapCases.size >= 6)
        for (item in tapCases) {
            val t = item.jsonObject
            val id = t["id"]!!.jsonPrimitive.content
            val actual = PageTurnPhysicsController.evaluateTapWithOverlay(
                hasOverlayOpen = t["hasOverlayOpen"]!!.jsonPrimitive.boolean,
                wasDraggingPastSlop = t["wasDraggingPastSlop"]!!.jsonPrimitive.boolean,
                tapXRatio = t["tapXRatio"]!!.jsonPrimitive.double,
            )
            assertEquals("$id: tapAction", t["expectedTapAction"]!!.jsonPrimitive.content, actual.name)
        }

        val exitWindowMs = root["backConfig"]!!.jsonObject["exitConfirmWindowMs"]!!.jsonPrimitive.long
        val backCoord = GlobalBackCoordinator(exitConfirmWindowMs = exitWindowMs)
        val backCases = root["globalBackCases"]!!.jsonArray
        assertTrue(backCases.size >= 8)
        for (item in backCases) {
            val b = item.jsonObject
            val id = b["id"]!!.jsonPrimitive.content
            val decision = backCoord.evaluate(
                GlobalBackState(
                    hasActiveDialog = b["hasActiveDialog"]!!.jsonPrimitive.boolean,
                    hasReaderOverlay = b["hasReaderOverlay"]!!.jsonPrimitive.boolean,
                    isReaderOpen = b["isReaderOpen"]!!.jsonPrimitive.boolean,
                    isFocusMode = b["isFocusMode"]!!.jsonPrimitive.boolean,
                    activeTab = b["activeTab"]!!.jsonPrimitive.content,
                    nowMs = b["nowMs"]!!.jsonPrimitive.long,
                    lastBackPressMs = b["lastBackPressMs"]!!.jsonPrimitive.long,
                ),
            )
            assertEquals("$id: action", b["expectedAction"]!!.jsonPrimitive.content, decision.action.name)
            assertEquals("$id: intercepted", b["expectedIntercepted"]!!.jsonPrimitive.boolean, decision.intercepted)
        }
    }

    @Test
    fun readerSettings_simulationPageTurnModeRoundTripsInPersistence() = runBlocking {
        val store = InMemoryPersistenceStore()
        val coordinator = AppStatePersistenceCoordinator(store)
        val saved = coordinator.saveReaderSettings(ReaderSettings(pageTurnMode = "simulation", fontSizeSp = 20.0))
        assertEquals("simulation", saved.pageTurnMode)

        val coldRestart = AppStatePersistenceCoordinator(store)
        val hydrated = coldRestart.hydrateColdStart()
        assertEquals("simulation", hydrated.settings.pageTurnMode)
        assertEquals(20.0, hydrated.settings.fontSizeSp, 0.001)
    }

    @Test
    fun pageDelegates_allFiveModes_simulationCurl_scrollSteps_andThreeSlotPool_matchVectors() {
        val root = json.parseToJsonElement(loadInteractionVectors().readText(Charsets.UTF_8)).jsonObject

        // 1. Simulation curl NaN/edge/midline clamping
        val simCases = root["simulationCurlCases"]!!.jsonArray
        assertTrue(simCases.size >= 5)
        for (item in simCases) {
            val s = item.jsonObject
            val id = s["id"]!!.jsonPrimitive.content
            val rawCrease = s["rawCreaseX"]?.let { el ->
                if (el is kotlinx.serialization.json.JsonNull) null else el.jsonPrimitive.double
            }
            val touchY = s["touchY"]?.let { el ->
                if (el is kotlinx.serialization.json.JsonNull) null else el.jsonPrimitive.double
            }
            val g = computeSimulationCurlGeometry(
                viewWidth = s["viewWidth"]!!.jsonPrimitive.double,
                viewHeight = s["viewHeight"]!!.jsonPrimitive.double,
                rawCreaseX = rawCrease,
                touchY = touchY,
            )
            assertTrue("$id: foldTopX finite", g.foldTopX.isFinite())
            assertTrue("$id: foldBottomX finite", g.foldBottomX.isFinite())
            assertTrue("$id: frontCtrlX finite", g.frontCtrlX.isFinite())
            assertTrue("$id: backCtrlX finite", g.backCtrlX.isFinite())
            assertTrue("$id: no inverted flap", g.backLeftTop <= g.foldTopX && g.backLeftBottom <= g.foldBottomX)
            assertEquals("$id: isCurlVisible", s["expectedCurlVisible"]!!.jsonPrimitive.boolean, g.isCurlVisible)
            assertEquals("$id: creaseX", s["expectedCreaseX"]!!.jsonPrimitive.double, g.creaseX, 0.05)
        }
        // Direct NaN / Infinity safety check
        val nanCurl = computeSimulationCurlGeometry(Double.NaN, -10.0, Double.POSITIVE_INFINITY, Double.NaN)
        assertTrue(nanCurl.creaseX.isFinite() && nanCurl.foldTopX.isFinite() && nanCurl.frontCtrlX.isFinite())

        // 2. ScrollDelegate continuous seam vectors
        val scrollCases = root["scrollDelegateCases"]!!.jsonArray
        assertTrue(scrollCases.size >= 4)
        for (item in scrollCases) {
            val sc = item.jsonObject
            val id = sc["id"]!!.jsonPrimitive.content
            val res = evaluateScrollStep(
                viewportHeight = sc["viewportHeight"]!!.jsonPrimitive.double,
                currentScrollOffsetY = sc["currentScrollOffsetY"]!!.jsonPrimitive.double,
                deltaY = sc["deltaY"]!!.jsonPrimitive.double,
                hasPrev = sc["hasPrev"]!!.jsonPrimitive.boolean,
                hasNext = sc["hasNext"]!!.jsonPrimitive.boolean,
            )
            assertEquals("$id: slotShift", sc["expectedSlotShift"]!!.jsonPrimitive.content, res.slotShift.name)
            assertEquals("$id: boundary", sc["expectedBoundary"]!!.jsonPrimitive.content, res.boundary.name)
            assertEquals("$id: settledOffsetY", sc["expectedSettledOffsetY"]!!.jsonPrimitive.double, res.settledOffsetY, 0.05)
        }

        // 3. 3-slot pool rotation, zero drag allocation, dirty invalidation, and buffer release
        val destroyed = mutableListOf<String>()
        var idSeq = 0
        val pool = ThreeSlotBufferPool<String>(
            createBuffer = { w, h -> "buf_${++idSeq}_${w}x${h}" },
            destroyBuffer = { destroyed.add(it) },
            renderToBuffer = { _, _, _, _ -> },
        )
        pool.ensureSlots("c0p0", "c0p1", "c0p2", 400, 800)
        assertEquals(3, pool.bufferAllocations)
        assertEquals(3, pool.totalRenders)

        // Forward turn rotates 3 existing buffers and renders ONLY newly exposed next slot (+1 render, 0 allocs)
        pool.rotateNext("c0p3", 400, 800)
        assertEquals(3, pool.bufferAllocations)
        assertEquals(4, pool.totalRenders)
        assertEquals("c0p1", pool.getSlotKey(PageSlotIndex.PREV))
        assertEquals("c0p2", pool.getSlotKey(PageSlotIndex.CURRENT))
        assertEquals("c0p3", pool.getSlotKey(PageSlotIndex.NEXT))

        // Backward turn rotates back (+1 render, 0 allocs)
        pool.rotatePrev("c0p0", 400, 800)
        assertEquals(3, pool.bufferAllocations)
        assertEquals(5, pool.totalRenders)
        assertEquals("c0p0", pool.getSlotKey(PageSlotIndex.PREV))

        // Invalidate all (e.g. font/theme change) re-renders 3 slots on existing 3 buffers
        pool.invalidateAll()
        pool.ensureSlots("c0p0_fs22", "c0p1_fs22", "c0p2_fs22", 400, 800)
        assertEquals(3, pool.bufferAllocations)
        assertEquals(8, pool.totalRenders)

        // Release recycles all 3 buffers safely
        pool.releaseAll()
        assertEquals(3, destroyed.size)

        // 4. All 4 active PageDelegate implementations state machine verification + legacy cover migration
        assertEquals("slide", createPageDelegate("cover").modeWireValue)
        val modes = listOf("slide", "simulation", "scroll", "none")
        for (m in modes) {
            val d = createPageDelegate(m)
            assertEquals(m, d.modeWireValue)
            assertEquals(m == "scroll", d.isVerticalScroll)
            if (!d.isVerticalScroll) {
                d.onTouchDown(300.0, 400.0)
                d.onTouchMove(-45.0, 2.0, 255.0, 402.0, 400.0, 800.0, hasPrev = true, hasNext = true)
                val up = d.onTouchUp(-45.0, 2.0, -200.0, 0.0, 400.0, 800.0, hasPrev = true, hasNext = true)
                assertEquals("$m should commit next", PageTurnGestureOutcome.COMMIT_NEXT, up.outcome)
                if (m == "none") assertEquals(0, up.durationMs)
            } else {
                d.onTouchDown(200.0, 600.0)
                d.onTouchMove(2.0, -14.0, 202.0, 586.0, 400.0, 800.0, hasPrev = true, hasNext = true)
                val frame = d.onTouchMove(2.0, -180.0, 202.0, 420.0, 400.0, 800.0, hasPrev = true, hasNext = true)
                assertTrue(frame.visualOffsetPx < 0.0)
                val tapNext = d.onTapZone(0.5, 0.85, hasOverlayOpen = false, wasDraggingPastSlop = false)
                assertEquals(ReaderTapAction.NEXT_PAGE, tapNext)
            }
        }

        runBlocking {
            val scrollStore = InMemoryPersistenceStore()
            val c1 = AppStatePersistenceCoordinator(scrollStore)
            val savedScroll = c1.saveReaderSettings(ReaderSettings(pageTurnMode = "scroll", theme = "dark"))
            assertEquals("scroll", savedScroll.pageTurnMode)
            assertEquals("dark", savedScroll.theme)
            val c2 = AppStatePersistenceCoordinator(scrollStore)
            assertEquals("scroll", c2.hydrateColdStart().settings.pageTurnMode)
        }

        // 5. Strict Z-order & coordinate plan across NEXT / PREV directions
        val layerCases = root["pageTurnLayerCases"]!!.jsonArray
        assertTrue(layerCases.size >= 6)
        for (item in layerCases) {
            val lc = item.jsonObject
            val id = lc["id"]!!.jsonPrimitive.content
            val plan = resolvePageTurnLayerPlan(
                modeWireValue = lc["mode"]!!.jsonPrimitive.content,
                viewportWidth = lc["viewportWidth"]!!.jsonPrimitive.double,
                dragOffsetPx = lc["dragOffsetPx"]!!.jsonPrimitive.double,
                lockedDirection = DragDirectionLock.valueOf(lc["lockedDirection"]!!.jsonPrimitive.content),
            )
            assertEquals("$id: bottomSlot", lc["expectedBottomSlot"]!!.jsonPrimitive.content, plan.bottomSlot.name)
            assertEquals("$id: topSlot", lc["expectedTopSlot"]!!.jsonPrimitive.content, plan.topSlot.name)
            assertEquals("$id: bottomOffsetX", lc["expectedBottomOffsetX"]!!.jsonPrimitive.double, plan.bottomOffsetX, 0.05)
            assertEquals("$id: topOffsetX", lc["expectedTopOffsetX"]!!.jsonPrimitive.double, plan.topOffsetX, 0.05)
            assertEquals("$id: shadowEdgeX", lc["expectedShadowEdgeX"]!!.jsonPrimitive.double, plan.shadowEdgeX, 0.05)
            assertEquals("$id: shadowToRight", lc["expectedShadowToRight"]!!.jsonPrimitive.boolean, plan.shadowToRight)
            assertEquals("$id: turningNext", lc["expectedTurningNext"]!!.jsonPrimitive.boolean, plan.turningNext)
        }
    }
}
