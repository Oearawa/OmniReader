package com.omnireader.feature.ui.reader

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Shared zero-allocation bitmask flags for [OmniAuditTelemetryRing].
 * Aligned 1:1 with HarmonyOS `OmniAuditBridge.ets`.
 */
object AuditFrameFlags {
    const val SNAPSHOT_HIT: Int = 1
    const val SNAPSHOT_MISS_UNDERLAY: Int = 2
    const val FALLBACK_INSTANT_CUT: Int = 4
    const val CURR_HIDDEN: Int = 8
    const val MODE_MISMATCH: Int = 16
}

data class AuditStateMeta(
    val ready: Boolean = false,
    val platform: String = "android",
    val book: String = "",
    val chapter: Int = 0,
    val pageIndex: Int = 0,
    val totalPages: Int = 1,
    val charOffset: Int = 0,
    val columnCount: Int = 1,
    val mode: String = "simulation",
    val theme: String = "sepia",
    val viewport: String = "0x0",
    val safeArea: String = "0,0,0,0",
)

data class AuditJumpRequest(
    val seq: Int = 0,
    val book: String = "",
    val chapter: Int = -1,
    val charOffset: Int = -1,
    val columnCount: Int = 0,
    val mode: String = "",
    val theme: String = "",
)

data class AuditScrubState(
    val seq: Int = 0,
    val active: Boolean = false,
    val direction: String = "next",
    val progress: Float = 0f,
    val touchXRatio: Float = -1f,
    val touchYRatio: Float = 0.5f,
)

data class AuditDragPathRequest(
    val seq: Int = 0,
    val pointsX: FloatArray = FloatArray(0),
    val pointsY: FloatArray = FloatArray(0),
    val durationMs: Int = 500,
    val release: Boolean = true,
) {
    val pointCount: Int get() = min(pointsX.size, pointsY.size)
}

sealed class ParsedAuditCommand {
    data class Jump(val request: AuditJumpRequest) : ParsedAuditCommand()
    data class Scrub(val state: AuditScrubState) : ParsedAuditCommand()
    data class DragPath(val request: AuditDragPathRequest) : ParsedAuditCommand()
    data object TelemetryReset : ParsedAuditCommand()
    data object TelemetryDump : ParsedAuditCommand()
    data class Invalid(val reason: String) : ParsedAuditCommand()
}

private fun escapeJsonStr(raw: String): String {
    val sb = StringBuilder(raw.length + 8)
    for (ch in raw) {
        when (ch) {
            '\\' -> sb.append("\\\\")
            '"' -> sb.append("\\\"")
            '\n' -> sb.append("\\n")
            '\r' -> sb.append("\\r")
            '\t' -> sb.append("\\t")
            else -> sb.append(ch)
        }
    }
    return sb.toString()
}

private fun round2(v: Double): Double = (v * 100.0).roundToInt() / 100.0

private fun round3(v: Double): Double = (v * 1000.0).roundToInt() / 1000.0

fun computeAuditPercentile(sortedValues: FloatArray, count: Int, percentile: Double): Double {
    if (count <= 0) return 0.0
    val p = percentile.coerceIn(0.0, 1.0)
    val idx = ((count - 1) * p).roundToInt().coerceIn(0, count - 1)
    return round2(sortedValues[idx].toDouble())
}

private fun zoneCodeFromYRatio(yRatio: Float): Int = when {
    yRatio < 1f / 3f -> 0
    yRatio > 2f / 3f -> 2
    else -> 1
}

private fun zoneNameFromCode(code: Int): String = when (code) {
    0 -> "TOP"
    2 -> "BOTTOM"
    1 -> "MIDDLE"
    else -> "UNKNOWN"
}

private fun foldModeNameFromCode(code: Int): String = when (code) {
    2 -> "HORIZONTAL"
    1 -> "CURL_SPINE"
    0 -> "CURL_FREE"
    else -> "CONTINUOUS"
}

/**
 * Fixed-capacity pre-allocated ring buffer for zero-allocation frame telemetry.
 * Strictly zero object allocations, zero I/O, and zero logging during [recordFrame].
 */
class OmniAuditTelemetryRing(val capacity: Int = 512) {
    private val vsyncDeltaMs = FloatArray(capacity)
    private val drawCostMs = FloatArray(capacity)
    private val progressArr = FloatArray(capacity)
    private val flagsArr = IntArray(capacity)
    private val cornerYErrorArr = FloatArray(capacity)
    private val touchToRenderMsArr = FloatArray(capacity)

    private val checkpointTargets = floatArrayOf(0.15f, 0.50f, 0.85f)
    private val cpCaptured = BooleanArray(3)
    private val cpProgress = FloatArray(3)
    private val cpStartZone = IntArray(3) { -1 }
    private val cpTouchZone = IntArray(3) { -1 }
    private val cpTouchX = FloatArray(3)
    private val cpTouchY = FloatArray(3)
    private val cpCornerX = FloatArray(3)
    private val cpCornerY = FloatArray(3)
    private val cpFoldMode = IntArray(3) { -1 }

    @Volatile
    var isActive: Boolean = false
        private set

    private var writeHead: Int = 0
    private var frameCount: Int = 0
    private var lastFrameNs: Long = 0L
    private var refreshRateHz: Float = 60f
    private var drawMaxMs: Float = 0f
    private var fallbackEventCount: Int = 0
    private var modeMismatchEventCount: Int = 0
    private var selfFlipCount: Int = 0
    private var monotonicViolationCount: Int = 0
    private var droppedAnimCount: Int = 0
    private var staleSessionCallbackCount: Int = 0
    private var maxReleaseJumpRatio: Double = 0.0
    private var maxCancelSnapRatio: Double = 0.0
    private var maxFirstDragJumpRatio: Double = 0.0

    // Touch-to-render & deformation tracking (zero allocation)
    private var touchActive: Boolean = false
    private var lastTouchXRatio: Float = 0.5f
    private var lastTouchYRatio: Float = 0.5f
    private var lastTouchTimeMs: Double = 0.0
    private var dragStartZone: Int = -1
    private var dragFrameCount: Int = 0
    private var cornerYErrorHead: Int = 0
    private var cornerYErrorCount: Int = 0
    private var cornerYErrorMax: Float = 0f
    private var touchLatencyHead: Int = 0
    private var touchLatencyCount: Int = 0
    private var hasPrevCurlSample: Boolean = false
    private var prevTouchZone: Int = -1
    private var prevCornerXRatio: Float = 0f
    private var prevCornerYRatio: Float = 0f
    private var prevCurlProgress: Float = 0f
    private var prevFoldMode: Int = -1
    private var maxCrossZoneCornerJumpRatio: Double = 0.0
    private var maxCornerJumpSteadyProgressRatio: Double = 0.0
    private var modeSwitchCount: Int = 0
    private var horizontalOnlyFrameCount: Int = 0
    private var continuousCurlFrameCount: Int = 0

    // Drag-start cache sync telemetry
    private var dragStartSyncCount: Int = 0
    private var dragStartSyncHitCount: Int = 0
    private var dragStartSyncMaxMs: Double = 0.0
    private var dragStartSyncTotalMs: Double = 0.0

    @Synchronized
    fun reset() {
        writeHead = 0
        frameCount = 0
        lastFrameNs = 0L
        drawMaxMs = 0f
        fallbackEventCount = 0
        modeMismatchEventCount = 0
        selfFlipCount = 0
        monotonicViolationCount = 0
        droppedAnimCount = 0
        staleSessionCallbackCount = 0
        maxReleaseJumpRatio = 0.0
        maxCancelSnapRatio = 0.0
        maxFirstDragJumpRatio = 0.0
        touchActive = false
        lastTouchXRatio = 0.5f
        lastTouchYRatio = 0.5f
        lastTouchTimeMs = 0.0
        dragStartZone = -1
        dragFrameCount = 0
        cornerYErrorHead = 0
        cornerYErrorCount = 0
        cornerYErrorMax = 0f
        touchLatencyHead = 0
        touchLatencyCount = 0
        hasPrevCurlSample = false
        prevTouchZone = -1
        prevCornerXRatio = 0f
        prevCornerYRatio = 0f
        prevCurlProgress = 0f
        prevFoldMode = -1
        maxCrossZoneCornerJumpRatio = 0.0
        maxCornerJumpSteadyProgressRatio = 0.0
        modeSwitchCount = 0
        horizontalOnlyFrameCount = 0
        continuousCurlFrameCount = 0
        dragStartSyncCount = 0
        dragStartSyncHitCount = 0
        dragStartSyncMaxMs = 0.0
        dragStartSyncTotalMs = 0.0
        for (i in 0 until 3) {
            cpCaptured[i] = false
            cpProgress[i] = 0f
            cpStartZone[i] = -1
            cpTouchZone[i] = -1
            cpTouchX[i] = 0f
            cpTouchY[i] = 0f
            cpCornerX[i] = 0f
            cpCornerY[i] = 0f
            cpFoldMode[i] = -1
        }
        isActive = true
    }

    @Synchronized
    fun setRefreshRateHz(hz: Float) {
        if (hz.isFinite() && hz >= 30f && hz <= 240f) {
            refreshRateHz = hz
        }
    }

    @Synchronized
    fun beginTouchDrag(startXRatio: Float, startYRatio: Float, nowMs: Double) {
        if (!isActive) return
        val x = if (startXRatio.isFinite()) startXRatio.coerceIn(0f, 1f) else 0.5f
        val y = if (startYRatio.isFinite()) startYRatio.coerceIn(0f, 1f) else 0.5f
        touchActive = true
        lastTouchXRatio = x
        lastTouchYRatio = y
        lastTouchTimeMs = nowMs
        dragStartZone = zoneCodeFromYRatio(y)
        hasPrevCurlSample = false
        prevTouchZone = dragStartZone
        prevFoldMode = -1
    }

    @Synchronized
    fun recordTouchSample(touchXRatio: Float, touchYRatio: Float, nowMs: Double) {
        if (!isActive) return
        val x = if (touchXRatio.isFinite()) touchXRatio.coerceIn(0f, 1f) else lastTouchXRatio
        val y = if (touchYRatio.isFinite()) touchYRatio.coerceIn(0f, 1f) else lastTouchYRatio
        touchActive = true
        lastTouchXRatio = x
        lastTouchYRatio = y
        lastTouchTimeMs = nowMs
        if (dragStartZone < 0) {
            dragStartZone = zoneCodeFromYRatio(y)
        }
    }

    @Synchronized
    fun endTouchDrag() {
        touchActive = false
        hasPrevCurlSample = false
    }

    @Synchronized
    fun recordDragStartSync(costMs: Double, cacheHit: Boolean) {
        if (!isActive) return
        val safeMs = if (costMs.isFinite() && costMs >= 0.0) costMs else 0.0
        dragStartSyncCount += 1
        if (cacheHit) dragStartSyncHitCount += 1
        dragStartSyncTotalMs += safeMs
        if (safeMs > dragStartSyncMaxMs) {
            dragStartSyncMaxMs = safeMs
        }
    }

    @Synchronized
    fun recordCurlFrame(
        progress: Float,
        cornerXRatio: Float,
        cornerYRatio: Float,
        foldModeCode: Int,
        renderTimeMs: Double,
    ) {
        if (!isActive || !touchActive) return
        if (!cornerXRatio.isFinite() || !cornerYRatio.isFinite()) return
        val safeP = if (progress.isFinite()) progress.coerceIn(0f, 1f) else 0f
        dragFrameCount += 1
        if (foldModeCode == 2) {
            horizontalOnlyFrameCount += 1
        } else {
            continuousCurlFrameCount += 1
        }
        val errY = abs(lastTouchYRatio - cornerYRatio)
        cornerYErrorArr[cornerYErrorHead] = errY
        cornerYErrorHead = (cornerYErrorHead + 1) % capacity
        if (cornerYErrorCount < capacity) cornerYErrorCount += 1
        if (errY > cornerYErrorMax) cornerYErrorMax = errY

        if (lastTouchTimeMs > 0.0 && renderTimeMs >= lastTouchTimeMs) {
            val latencyMs = (renderTimeMs - lastTouchTimeMs).toFloat().coerceAtMost(500f)
            touchToRenderMsArr[touchLatencyHead] = latencyMs
            touchLatencyHead = (touchLatencyHead + 1) % capacity
            if (touchLatencyCount < capacity) touchLatencyCount += 1
        }

        val curZone = zoneCodeFromYRatio(lastTouchYRatio)
        if (hasPrevCurlSample) {
            val jump = hypot((cornerXRatio - prevCornerXRatio).toDouble(), (cornerYRatio - prevCornerYRatio).toDouble())
            if (curZone != prevTouchZone && jump > maxCrossZoneCornerJumpRatio) {
                maxCrossZoneCornerJumpRatio = jump
            }
            if (abs(safeP - prevCurlProgress) < 0.05f && jump > maxCornerJumpSteadyProgressRatio) {
                maxCornerJumpSteadyProgressRatio = jump
            }
            if (prevFoldMode >= 0 && foldModeCode != prevFoldMode) {
                modeSwitchCount += 1
            }
        }
        hasPrevCurlSample = true
        prevTouchZone = curZone
        prevCornerXRatio = cornerXRatio
        prevCornerYRatio = cornerYRatio
        prevCurlProgress = safeP
        prevFoldMode = foldModeCode

        for (i in 0 until 3) {
            if (!cpCaptured[i] && safeP >= checkpointTargets[i]) {
                cpCaptured[i] = true
                cpProgress[i] = safeP
                cpStartZone[i] = dragStartZone
                cpTouchZone[i] = curZone
                cpTouchX[i] = lastTouchXRatio
                cpTouchY[i] = lastTouchYRatio
                cpCornerX[i] = cornerXRatio
                cpCornerY[i] = cornerYRatio
                cpFoldMode[i] = foldModeCode
            }
        }
    }

    @Synchronized
    fun deactivate() {
        isActive = false
        lastFrameNs = 0L
    }

    @Synchronized
    fun resetFrameClock() {
        lastFrameNs = 0L
    }

    fun recordFrameNs(nowNs: Long, drawDurationNs: Long, progress: Float, flags: Int) {
        if (!isActive) return
        val deltaMs = if (lastFrameNs > 0L && nowNs > lastFrameNs) {
            ((nowNs - lastFrameNs) / 1_000_000.0).toFloat()
        } else {
            0f
        }
        lastFrameNs = nowNs
        val drawMs = max(0f, (drawDurationNs / 1_000_000.0).toFloat())
        recordFrame(deltaMs, drawMs, progress, flags)
    }

    @Synchronized
    fun recordFrame(vsyncMs: Float, drawMs: Float, progress: Float, flags: Int) {
        if (!isActive) return
        val idx = writeHead
        val safeDraw = if (drawMs.isFinite() && drawMs >= 0f) drawMs else 0f
        vsyncDeltaMs[idx] = if (vsyncMs.isFinite() && vsyncMs >= 0f) vsyncMs else 0f
        drawCostMs[idx] = safeDraw
        if (safeDraw > drawMaxMs) {
            drawMaxMs = safeDraw
        }
        progressArr[idx] = if (progress.isFinite()) progress.coerceIn(0f, 1f) else 0f
        flagsArr[idx] = flags
        writeHead = (idx + 1) % capacity
        if (frameCount < capacity) {
            frameCount += 1
        }
    }

    @Synchronized
    fun recordEventFlags(flags: Int) {
        if (!isActive) return
        if ((flags and AuditFrameFlags.FALLBACK_INSTANT_CUT) != 0) fallbackEventCount += 1
        if ((flags and AuditFrameFlags.MODE_MISMATCH) != 0) modeMismatchEventCount += 1
    }

    @Synchronized
    fun recordSelfFlip() {
        if (isActive) selfFlipCount += 1
    }

    @Synchronized
    fun recordMonotonicViolation() {
        if (isActive) monotonicViolationCount += 1
    }

    @Synchronized
    fun recordDroppedAnim() {
        if (isActive) droppedAnimCount += 1
    }

    @Synchronized
    fun recordStaleSessionCallback() {
        if (isActive) staleSessionCallbackCount += 1
    }

    @Synchronized
    fun recordReleaseJumpRatio(ratio: Double) {
        if (isActive && ratio.isFinite() && ratio > maxReleaseJumpRatio) {
            maxReleaseJumpRatio = ratio
        }
    }

    @Synchronized
    fun recordCancelSnapRatio(ratio: Double) {
        if (isActive && ratio.isFinite() && ratio > maxCancelSnapRatio) {
            maxCancelSnapRatio = ratio
        }
    }

    @Synchronized
    fun recordFirstDragJumpRatio(ratio: Double) {
        if (isActive && ratio.isFinite() && ratio > maxFirstDragJumpRatio) {
            maxFirstDragJumpRatio = ratio
        }
    }

    @Synchronized
    fun getFrameCount(): Int = frameCount

    @Synchronized
    fun dumpJson(meta: AuditStateMeta): String {
        val n = frameCount
        val startIdx = if (n < capacity) 0 else writeHead
        val positiveDeltas = FloatArray(n)
        val drawSamples = FloatArray(n)
        var deltaCount = 0
        var sumDeltaMs = 0.0
        var over83 = 0
        var over167 = 0
        val budgetMs = 1000.0 / refreshRateHz.toDouble().coerceAtLeast(30.0)
        val budgetThreshold = (budgetMs * 1.15).toFloat()
        var overBudgetFrames = 0
        var snapHits = 0
        var snapMiss = 0
        var fallbackCount = fallbackEventCount
        var mismatchCount = modeMismatchEventCount
        var currHiddenFrames = 0

        for (i in 0 until n) {
            val slot = (startIdx + i) % capacity
            val dt = vsyncDeltaMs[slot]
            drawSamples[i] = drawCostMs[slot]
            if (dt > 0f) {
                positiveDeltas[deltaCount] = dt
                deltaCount += 1
                sumDeltaMs += dt.toDouble()
                if (dt > 8.33f) over83 += 1
                if (dt > 16.67f) over167 += 1
                if (dt > budgetThreshold) overBudgetFrames += 1
            }
            val fl = flagsArr[slot]
            if ((fl and AuditFrameFlags.SNAPSHOT_HIT) != 0) snapHits += 1
            if ((fl and AuditFrameFlags.SNAPSHOT_MISS_UNDERLAY) != 0) snapMiss += 1
            if ((fl and AuditFrameFlags.FALLBACK_INSTANT_CUT) != 0) fallbackCount += 1
            if ((fl and AuditFrameFlags.MODE_MISMATCH) != 0) mismatchCount += 1
            if ((fl and AuditFrameFlags.CURR_HIDDEN) != 0) currHiddenFrames += 1
        }

        if (deltaCount > 0) {
            positiveDeltas.sort(0, deltaCount)
        }
        if (n > 0) {
            drawSamples.sort(0, n)
        }
        val p50 = computeAuditPercentile(positiveDeltas, deltaCount, 0.50)
        val p95 = computeAuditPercentile(positiveDeltas, deltaCount, 0.95)
        val p99 = computeAuditPercentile(positiveDeltas, deltaCount, 0.99)
        val drawP50 = computeAuditPercentile(drawSamples, n, 0.50)
        val drawP95 = computeAuditPercentile(drawSamples, n, 0.95)
        val drawP99 = computeAuditPercentile(drawSamples, n, 0.99)

        val errSamples = FloatArray(cornerYErrorCount)
        val errStart = if (cornerYErrorCount < capacity) 0 else cornerYErrorHead
        for (i in 0 until cornerYErrorCount) {
            errSamples[i] = cornerYErrorArr[(errStart + i) % capacity]
        }
        if (cornerYErrorCount > 0) errSamples.sort(0, cornerYErrorCount)
        val errP50 = if (cornerYErrorCount > 0) round3(errSamples[((cornerYErrorCount - 1) * 0.50).roundToInt()].toDouble()) else 0.0
        val errP95 = if (cornerYErrorCount > 0) round3(errSamples[((cornerYErrorCount - 1) * 0.95).roundToInt()].toDouble()) else 0.0

        val latSamples = FloatArray(touchLatencyCount)
        val latStart = if (touchLatencyCount < capacity) 0 else touchLatencyHead
        for (i in 0 until touchLatencyCount) {
            latSamples[i] = touchToRenderMsArr[(latStart + i) % capacity]
        }
        if (touchLatencyCount > 0) latSamples.sort(0, touchLatencyCount)
        val latP50 = computeAuditPercentile(latSamples, touchLatencyCount, 0.50)
        val latP95 = computeAuditPercentile(latSamples, touchLatencyCount, 0.95)

        val syncHitRate = if (dragStartSyncCount > 0) round3(dragStartSyncHitCount.toDouble() / dragStartSyncCount.toDouble()) else 1.0
        val syncAvgMs = if (dragStartSyncCount > 0) round2(dragStartSyncTotalMs / dragStartSyncCount.toDouble()) else 0.0

        val cpSb = StringBuilder("[")
        var cpWritten = 0
        for (i in 0 until 3) {
            if (!cpCaptured[i]) continue
            if (cpWritten > 0) cpSb.append(',')
            cpWritten += 1
            cpSb.append('{')
            cpSb.append("\"targetProgress\":").append(round2(checkpointTargets[i].toDouble())).append(',')
            cpSb.append("\"progress\":").append(round3(cpProgress[i].toDouble())).append(',')
            cpSb.append("\"startZone\":\"").append(zoneNameFromCode(cpStartZone[i])).append("\",")
            cpSb.append("\"touchZone\":\"").append(zoneNameFromCode(cpTouchZone[i])).append("\",")
            cpSb.append("\"touchXRatio\":").append(round3(cpTouchX[i].toDouble())).append(',')
            cpSb.append("\"touchYRatio\":").append(round3(cpTouchY[i].toDouble())).append(',')
            cpSb.append("\"cornerXRatio\":").append(round3(cpCornerX[i].toDouble())).append(',')
            cpSb.append("\"cornerYRatio\":").append(round3(cpCornerY[i].toDouble())).append(',')
            cpSb.append("\"foldMode\":\"").append(foldModeNameFromCode(cpFoldMode[i])).append('"')
            cpSb.append('}')
        }
        cpSb.append(']')
        val avgFps = if (deltaCount > 0 && sumDeltaMs > 0.0) {
            round2(deltaCount * 1000.0 / sumDeltaMs)
        } else {
            0.0
        }
        val snapTotal = snapHits + snapMiss
        val snapHitRate = if (snapTotal > 0) {
            round3(snapHits.toDouble() / snapTotal.toDouble())
        } else {
            1.0
        }

        val curveSb = StringBuilder("[")
        if (n > 0) {
            val samples = min(24, n)
            for (s in 0 until samples) {
                val offset = if (samples == 1) 0 else ((s.toLong() * (n - 1)) / (samples - 1)).toInt()
                val slot = (startIdx + offset) % capacity
                if (s > 0) curveSb.append(',')
                curveSb.append(round3(progressArr[slot].toDouble()))
            }
        }
        curveSb.append(']')

        return buildString(256) {
            append('{')
            append("\"platform\":\"").append(escapeJsonStr(meta.platform)).append("\",")
            append("\"ready\":").append(meta.ready).append(',')
            append("\"book\":\"").append(escapeJsonStr(meta.book)).append("\",")
            append("\"columnCount\":").append(meta.columnCount).append(',')
            append("\"mode\":\"").append(escapeJsonStr(meta.mode)).append("\",")
            append("\"theme\":\"").append(escapeJsonStr(meta.theme)).append("\",")
            append("\"viewport\":\"").append(escapeJsonStr(meta.viewport)).append("\",")
            append("\"safeArea\":\"").append(escapeJsonStr(meta.safeArea)).append("\",")
            append("\"chapter\":").append(meta.chapter).append(',')
            append("\"pageIndex\":").append(meta.pageIndex).append(',')
            append("\"totalPages\":").append(meta.totalPages).append(',')
            append("\"charOffset\":").append(meta.charOffset).append(',')
            append("\"frameCount\":").append(n).append(',')
            append("\"avgFps\":").append(avgFps).append(',')
            append("\"p50Ms\":").append(p50).append(',')
            append("\"p95Ms\":").append(p95).append(',')
            append("\"p99Ms\":").append(p99).append(',')
            append("\"over8_3ms\":").append(over83).append(',')
            append("\"over16_7ms\":").append(over167).append(',')
            append("\"snapshotHitRate\":").append(snapHitRate).append(',')
            append("\"fallbackCount\":").append(fallbackCount).append(',')
            append("\"modeMismatchCount\":").append(mismatchCount).append(',')
            append("\"currHiddenFrames\":").append(currHiddenFrames).append(',')
            append("\"selfFlipCount\":").append(selfFlipCount).append(',')
            append("\"monotonicViolationCount\":").append(monotonicViolationCount).append(',')
            append("\"droppedAnimCount\":").append(droppedAnimCount).append(',')
            append("\"staleSessionCallbackCount\":").append(staleSessionCallbackCount).append(',')
            append("\"maxReleaseJumpRatio\":").append(round3(maxReleaseJumpRatio)).append(',')
            append("\"maxCancelSnapRatio\":").append(round3(maxCancelSnapRatio)).append(',')
            append("\"maxFirstDragJumpRatio\":").append(round3(maxFirstDragJumpRatio)).append(',')
            append("\"drawP50Ms\":").append(drawP50).append(',')
            append("\"drawP95Ms\":").append(drawP95).append(',')
            append("\"drawP99Ms\":").append(drawP99).append(',')
            append("\"drawMaxMs\":").append(round2(drawMaxMs.toDouble())).append(',')
            append("\"deformation\":{")
            append("\"dragFrameCount\":").append(dragFrameCount).append(',')
            append("\"startZone\":\"").append(zoneNameFromCode(dragStartZone)).append("\",")
            append("\"cornerYErrorP50\":").append(errP50).append(',')
            append("\"cornerYErrorP95\":").append(errP95).append(',')
            append("\"cornerYErrorMax\":").append(round3(cornerYErrorMax.toDouble())).append(',')
            append("\"maxCrossZoneCornerJumpRatio\":").append(round3(maxCrossZoneCornerJumpRatio)).append(',')
            append("\"maxCornerJumpSteadyProgressRatio\":").append(round3(maxCornerJumpSteadyProgressRatio)).append(',')
            append("\"modeSwitchCount\":").append(modeSwitchCount).append(',')
            append("\"horizontalOnlyFrameCount\":").append(horizontalOnlyFrameCount).append(',')
            append("\"continuousCurlFrameCount\":").append(continuousCurlFrameCount).append(',')
            append("\"touchToRenderP50Ms\":").append(latP50).append(',')
            append("\"touchToRenderP95Ms\":").append(latP95).append(',')
            append("\"checkpoints\":").append(cpSb)
            append("},")
            append("\"performance\":{")
            append("\"refreshRateHz\":").append(round2(refreshRateHz.toDouble())).append(',')
            append("\"frameBudgetMs\":").append(round2(budgetMs)).append(',')
            append("\"overBudgetFrames\":").append(overBudgetFrames).append(',')
            append("\"frameIntervalP50Ms\":").append(p50).append(',')
            append("\"frameIntervalP95Ms\":").append(p95).append(',')
            append("\"frameIntervalP99Ms\":").append(p99).append(',')
            append("\"drawP50Ms\":").append(drawP50).append(',')
            append("\"drawP95Ms\":").append(drawP95).append(',')
            append("\"drawP99Ms\":").append(drawP99).append(',')
            append("\"drawMaxMs\":").append(round2(drawMaxMs.toDouble())).append(',')
            append("\"dragStartSyncCount\":").append(dragStartSyncCount).append(',')
            append("\"dragStartSyncHitRate\":").append(syncHitRate).append(',')
            append("\"dragStartSyncMaxMs\":").append(round2(dragStartSyncMaxMs)).append(',')
            append("\"dragStartSyncAvgMs\":").append(syncAvgMs)
            append("},")
            append("\"progressCurve\":").append(curveSb)
            append('}')
        }
    }
}

fun parseAuditCommand(
    cmdRaw: String?,
    params: Map<String, String>,
    nextSeq: Int,
): ParsedAuditCommand {
    val cmd = cmdRaw?.trim()?.lowercase().orEmpty()
    return when (cmd) {
        "jump" -> {
            val book = params["book"]?.trim().orEmpty()
            val chapter = params["chapter"]?.toIntOrNull() ?: -1
            val charOffset = params["charOffset"]?.toIntOrNull() ?: -1
            val colRaw = params["columnCount"]?.toIntOrNull() ?: 0
            val columnCount = if (colRaw == 1 || colRaw == 2) colRaw else 0
            val modeRaw = params["mode"]?.trim()?.lowercase().orEmpty()
            val mode = if (modeRaw in setOf("simulation", "slide", "none", "scroll")) modeRaw else ""
            val themeRaw = params["theme"]?.trim()?.lowercase().orEmpty()
            val theme = if (themeRaw in setOf("light", "sepia", "green", "dark")) themeRaw else ""
            ParsedAuditCommand.Jump(
                AuditJumpRequest(
                    seq = nextSeq,
                    book = book,
                    chapter = chapter,
                    charOffset = charOffset,
                    columnCount = columnCount,
                    mode = mode,
                    theme = theme,
                ),
            )
        }
        "scrub" -> {
            val activeRaw = params["active"]?.trim()?.lowercase().orEmpty()
            val active = activeRaw == "true" || activeRaw == "1"
            val dirRaw = params["direction"]?.trim()?.lowercase().orEmpty()
            val direction = if (dirRaw == "prev") "prev" else "next"
            val progressRaw = params["progress"]?.toFloatOrNull() ?: 0f
            val progress = if (progressRaw.isFinite()) progressRaw.coerceIn(0f, 1f) else 0f
            val txRaw = params["touchXRatio"]?.toFloatOrNull() ?: -1f
            val tx = if (txRaw.isFinite() && txRaw in 0f..1f) txRaw else -1f
            val tyRaw = params["touchYRatio"]?.toFloatOrNull() ?: 0.5f
            val ty = if (tyRaw.isFinite()) tyRaw.coerceIn(0.02f, 0.98f) else 0.5f
            ParsedAuditCommand.Scrub(
                AuditScrubState(
                    seq = nextSeq,
                    active = active,
                    direction = direction,
                    progress = progress,
                    touchXRatio = tx,
                    touchYRatio = ty,
                ),
            )
        }
        "drag_path" -> {
            val rawPts = params["points"]?.trim().orEmpty()
            val segments = if (rawPts.isEmpty()) emptyList() else rawPts.split(';').filter { it.isNotBlank() }
            val xs = FloatArray(segments.size)
            val ys = FloatArray(segments.size)
            var count = 0
            for (seg in segments) {
                val pair = seg.split(',')
                if (pair.size >= 2) {
                    val px = pair[0].trim().toFloatOrNull()
                    val py = pair[1].trim().toFloatOrNull()
                    if (px != null && py != null && px.isFinite() && py.isFinite()) {
                        xs[count] = px.coerceIn(0.01f, 0.99f)
                        ys[count] = py.coerceIn(0.01f, 0.99f)
                        count += 1
                    }
                }
            }
            if (count < 2) {
                ParsedAuditCommand.Invalid("drag_path_requires_2_points")
            } else {
                val durMs = (params["durationMs"]?.toIntOrNull() ?: 500).coerceIn(80, 3000)
                val relRaw = params["release"]?.trim()?.lowercase().orEmpty()
                val release = relRaw != "false" && relRaw != "0"
                ParsedAuditCommand.DragPath(
                    AuditDragPathRequest(
                        seq = nextSeq,
                        pointsX = xs.copyOf(count),
                        pointsY = ys.copyOf(count),
                        durationMs = durMs,
                        release = release,
                    ),
                )
            }
        }
        "telemetry_reset" -> ParsedAuditCommand.TelemetryReset
        "telemetry_dump" -> ParsedAuditCommand.TelemetryDump
        else -> ParsedAuditCommand.Invalid(if (cmd.isEmpty()) "missing_cmd" else "unknown_cmd:$cmd")
    }
}

fun formatAuditStateJson(meta: AuditStateMeta): String = buildString(192) {
    append('{')
    append("\"ready\":").append(meta.ready).append(',')
    append("\"platform\":\"").append(escapeJsonStr(meta.platform)).append("\",")
    append("\"book\":\"").append(escapeJsonStr(meta.book)).append("\",")
    append("\"chapter\":").append(meta.chapter).append(',')
    append("\"pageIndex\":").append(meta.pageIndex).append(',')
    append("\"totalPages\":").append(meta.totalPages).append(',')
    append("\"charOffset\":").append(meta.charOffset).append(',')
    append("\"columnCount\":").append(meta.columnCount).append(',')
    append("\"mode\":\"").append(escapeJsonStr(meta.mode)).append("\",")
    append("\"theme\":\"").append(escapeJsonStr(meta.theme)).append("\",")
    append("\"viewport\":\"").append(escapeJsonStr(meta.viewport)).append("\",")
    append("\"safeArea\":\"").append(escapeJsonStr(meta.safeArea)).append('"')
    append('}')
}

/**
 * In-memory audit bridge kept permanently disabled (`enabled = false`) in Release builds.
 * Enabled solely by `src/debug/.../OmniAuditReceiver.kt` when a debug audit broadcast arrives.
 */
object OmniAuditBridge {
    @Volatile
    var enabled: Boolean = false

    val telemetry: OmniAuditTelemetryRing = OmniAuditTelemetryRing(512)

    private val _jumpFlow = MutableStateFlow<AuditJumpRequest?>(null)
    val jumpFlow: StateFlow<AuditJumpRequest?> = _jumpFlow.asStateFlow()

    private val _scrubFlow = MutableStateFlow(AuditScrubState())
    val scrubFlow: StateFlow<AuditScrubState> = _scrubFlow.asStateFlow()

    private val _dragPathFlow = MutableStateFlow<AuditDragPathRequest?>(null)
    val dragPathFlow: StateFlow<AuditDragPathRequest?> = _dragPathFlow.asStateFlow()

    @Volatile
    var currentMeta: AuditStateMeta = AuditStateMeta()
        private set

    @Volatile
    var onAuditJsonFileWrite: ((fileName: String, json: String) -> Unit)? = null

    private var seqCounter: Int = 0

    @Synchronized
    fun nextSeq(): Int {
        seqCounter += 1
        return seqCounter
    }

    fun updateMeta(meta: AuditStateMeta) {
        currentMeta = meta
        if (enabled && meta.ready) {
            onAuditJsonFileWrite?.invoke("audit_state.json", formatAuditStateJson(meta))
        }
    }

    fun emitJump(req: AuditJumpRequest) {
        currentMeta = currentMeta.copy(ready = false)
        _scrubFlow.value = AuditScrubState(seq = nextSeq(), active = false)
        _jumpFlow.value = req
        if (enabled) {
            onAuditJsonFileWrite?.invoke("audit_state.json", formatAuditStateJson(currentMeta))
        }
    }

    fun emitScrub(state: AuditScrubState) {
        _scrubFlow.value = state
    }

    fun emitDragPath(req: AuditDragPathRequest) {
        _dragPathFlow.value = req
    }

    fun consumeJump(seq: Int) {
        val cur = _jumpFlow.value
        if (cur != null && cur.seq == seq) {
            _jumpFlow.value = null
        }
    }

    fun resetTelemetry() {
        telemetry.reset()
    }

    fun dumpTelemetry(): String {
        val json = telemetry.dumpJson(currentMeta)
        telemetry.deactivate()
        if (enabled) {
            onAuditJsonFileWrite?.invoke("telemetry.json", json)
        }
        return json
    }
}

fun resolveAuditScrubCoordinates(
    direction: String,
    progress: Float,
    touchXRatio: Float,
    touchYRatio: Float,
    viewWidthPx: Float,
    viewHeightPx: Float,
): FloatArray {
    val p = if (progress.isFinite()) progress.coerceIn(0f, 1f) else 0f
    val forward = direction != "prev"
    val visualOffset = (if (forward) -viewWidthPx else viewWidthPx) * p
    val tx = if (touchXRatio in 0f..1f) {
        viewWidthPx * touchXRatio
    } else if (forward) {
        viewWidthPx * (1f - p)
    } else {
        viewWidthPx * p
    }
    val ty = viewHeightPx * (if (touchYRatio.isFinite()) touchYRatio.coerceIn(0.02f, 0.98f) else 0.5f)
    return floatArrayOf(visualOffset, tx, ty, if (abs(visualOffset) > 0f) 1f else 0f)
}
