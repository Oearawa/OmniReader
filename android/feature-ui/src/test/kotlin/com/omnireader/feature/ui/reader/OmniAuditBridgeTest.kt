package com.omnireader.feature.ui.reader

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OmniAuditBridgeTest {
    @Test
    fun `telemetryRing handles wraparound percentiles flags and progressCurve`() {
        val ring = OmniAuditTelemetryRing(capacity = 8)
        assertFalse(ring.isActive)
        ring.recordFrame(10f, 2f, 0.5f, AuditFrameFlags.SNAPSHOT_HIT)
        assertEquals(0, ring.getFrameCount())

        ring.reset()
        assertTrue(ring.isActive)
        for (i in 1..12) {
            val dt = if (i == 12) 20f else 8f
            val flags = if (i % 2 == 0) AuditFrameFlags.SNAPSHOT_HIT else AuditFrameFlags.SNAPSHOT_MISS_UNDERLAY
            ring.recordFrame(dt, 1.5f, i / 12f, flags)
        }
        ring.recordEventFlags(AuditFrameFlags.FALLBACK_INSTANT_CUT)
        ring.recordEventFlags(AuditFrameFlags.MODE_MISMATCH)
        assertEquals(8, ring.getFrameCount())

        val json = ring.dumpJson(
            AuditStateMeta(
                ready = true,
                platform = "android",
                book = "龙族",
                chapter = 1,
                pageIndex = 4,
                totalPages = 20,
                charOffset = 320,
                columnCount = 1,
                mode = "simulation",
                theme = "dark",
                viewport = "1080x2400",
                safeArea = "90,60,0,0",
            ),
        )
        assertTrue(json.contains("\"frameCount\":8"))
        assertTrue(json.contains("\"over16_7ms\":1"))
        assertTrue(json.contains("\"snapshotHitRate\":0.5"))
        assertTrue(json.contains("\"fallbackCount\":1"))
        assertTrue(json.contains("\"modeMismatchCount\":1"))
        assertTrue(json.contains("\"selfFlipCount\":0"))
        assertTrue(json.contains("\"monotonicViolationCount\":0"))
        assertTrue(json.contains("\"droppedAnimCount\":0"))
        assertTrue(json.contains("\"staleSessionCallbackCount\":0"))
        assertTrue(json.contains("\"progressCurve\":["))

        ring.recordSelfFlip()
        ring.recordMonotonicViolation()
        ring.recordDroppedAnim()
        ring.recordStaleSessionCallback()
        val json2 = ring.dumpJson(AuditStateMeta(ready = true))
        assertTrue(json2.contains("\"selfFlipCount\":1"))
        assertTrue(json2.contains("\"monotonicViolationCount\":1"))
        assertTrue(json2.contains("\"droppedAnimCount\":1"))
        assertTrue(json2.contains("\"staleSessionCallbackCount\":1"))
        ring.recordReleaseJumpRatio(0.062)
        ring.recordCancelSnapRatio(0.008)
        ring.recordFirstDragJumpRatio(0.015)
        val json3 = ring.dumpJson(AuditStateMeta(ready = true))
        assertTrue(json3.contains("\"maxReleaseJumpRatio\":0.062"))
        assertTrue(json3.contains("\"maxCancelSnapRatio\":0.008"))
        assertTrue(json3.contains("\"maxFirstDragJumpRatio\":0.015"))
    }

    @Test
    fun `parseAuditCommand validates jump scrub telemetry and rejects invalid input`() {
        val jump = parseAuditCommand(
            "jump",
            mapOf("book" to "龙族", "chapter" to "2", "charOffset" to "150", "columnCount" to "2", "mode" to "simulation", "theme" to "dark"),
            nextSeq = 7,
        )
        assertTrue(jump is ParsedAuditCommand.Jump)
        val req = (jump as ParsedAuditCommand.Jump).request
        assertEquals(7, req.seq)
        assertEquals("龙族", req.book)
        assertEquals(2, req.chapter)
        assertEquals(150, req.charOffset)
        assertEquals(2, req.columnCount)
        assertEquals("simulation", req.mode)
        assertEquals("dark", req.theme)

        val scrub = parseAuditCommand(
            "scrub",
            mapOf("active" to "true", "direction" to "prev", "progress" to "1.5", "touchYRatio" to "0.85"),
            nextSeq = 8,
        )
        assertTrue(scrub is ParsedAuditCommand.Scrub)
        val st = (scrub as ParsedAuditCommand.Scrub).state
        assertTrue(st.active)
        assertEquals("prev", st.direction)
        assertEquals(1f, st.progress, 0.0001f)
        assertEquals(0.85f, st.touchYRatio, 0.0001f)

        assertTrue(parseAuditCommand("telemetry_reset", emptyMap(), 9) is ParsedAuditCommand.TelemetryReset)
        assertTrue(parseAuditCommand("telemetry_dump", emptyMap(), 10) is ParsedAuditCommand.TelemetryDump)
        assertTrue(parseAuditCommand("bogus", emptyMap(), 11) is ParsedAuditCommand.Invalid)
        assertTrue(parseAuditCommand(null, emptyMap(), 12) is ParsedAuditCommand.Invalid)

        val dragCmd = parseAuditCommand(
            "drag_path",
            mapOf("points" to "0.86,0.16;0.60,0.50;0.35,0.84;0.16,0.50", "durationMs" to "600", "release" to "true"),
            nextSeq = 13,
        )
        assertTrue(dragCmd is ParsedAuditCommand.DragPath)
        val dp = (dragCmd as ParsedAuditCommand.DragPath).request
        assertEquals(4, dp.pointCount)
        assertEquals(600, dp.durationMs)
        assertTrue(dp.release)
        assertEquals(0.86f, dp.pointsX[0], 0.001f)
        assertEquals(0.84f, dp.pointsY[2], 0.001f)
        assertTrue(parseAuditCommand("drag_path", mapOf("points" to "0.5,0.5"), 14) is ParsedAuditCommand.Invalid)
    }

    @Test
    fun `telemetryRing reports separated deformation continuity and performance metrics`() {
        val ring = OmniAuditTelemetryRing(capacity = 32)
        ring.reset()
        ring.setRefreshRateHz(120f)
        ring.recordDragStartSync(costMs = 1.2, cacheHit = true)
        ring.beginTouchDrag(0.86f, 0.16f, 100.0)
        ring.recordTouchSample(0.70f, 0.30f, 108.0)
        ring.recordCurlFrame(0.20f, 0.70f, 0.30f, 0, 112.0)
        ring.recordTouchSample(0.45f, 0.55f, 116.0)
        ring.recordCurlFrame(0.55f, 0.45f, 0.55f, 0, 120.0)
        ring.recordTouchSample(0.18f, 0.86f, 124.0)
        ring.recordCurlFrame(0.88f, 0.18f, 0.86f, 0, 128.0)
        ring.endTouchDrag()
        ring.recordFrame(8.0f, 2.5f, 0.20f, AuditFrameFlags.SNAPSHOT_HIT)
        ring.recordFrame(12.0f, 3.5f, 0.55f, AuditFrameFlags.SNAPSHOT_HIT)

        val json = ring.dumpJson(AuditStateMeta(ready = true))
        assertTrue(json.contains("\"deformation\":{"))
        assertTrue(json.contains("\"performance\":{"))
        assertTrue(json.contains("\"startZone\":\"TOP\""))
        assertTrue(json.contains("\"cornerYErrorMax\":0.0"))
        assertTrue(json.contains("\"refreshRateHz\":120.0"))
        assertTrue(json.contains("\"overBudgetFrames\":1"))
        assertTrue(json.contains("\"dragStartSyncCount\":1"))
        assertTrue(json.contains("\"dragStartSyncHitRate\":1.0"))
        assertTrue(json.contains("\"checkpoints\":["))
    }

    @Test
    fun `resolveAuditScrubCoordinates clamps progress and mirrors direction`() {
        val next = resolveAuditScrubCoordinates("next", 0.5f, -1f, 0.85f, 1000f, 800f)
        assertEquals(-500f, next[0], 0.1f)
        assertEquals(500f, next[1], 0.1f)
        assertEquals(680f, next[2], 0.1f)

        val prev = resolveAuditScrubCoordinates("prev", 0.25f, -1f, 0.5f, 1000f, 800f)
        assertEquals(250f, prev[0], 0.1f)
        assertEquals(250f, prev[1], 0.1f)
        assertEquals(400f, prev[2], 0.1f)
    }
}
