package com.omnireader.core.model

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

enum class AnchorMatchType(val wireValue: String) {
    EXACT("exact"),
    WINDOW("window"),
    GLOBAL("global"),
    FALLBACK_OFFSET("fallback_offset"),
    CLAMPED_OFFSET("clamped_offset"),
}

data class AnchorResolutionResult(
    val resolvedOffset: Int,
    val matchType: AnchorMatchType,
)

/**
 * Deterministic TXT anchor fallback search (`omni_reader_txt_anchor_fallback_v1`).
 */
object TxtAnchorResolver {
    const val DEFAULT_WINDOW_RADIUS: Int = 2048

    fun resolve(
        chapterText: String,
        expectedCharOffset: Int,
        anchorText: String?,
        windowRadius: Int = DEFAULT_WINDOW_RADIUS,
    ): AnchorResolutionResult {
        val textLen = chapterText.length
        val clampedOffset = min(max(0, expectedCharOffset), textLen)

        if (anchorText.isNullOrEmpty()) {
            return AnchorResolutionResult(clampedOffset, AnchorMatchType.CLAMPED_OFFSET)
        }

        if (chapterText.startsWith(anchorText, startIndex = clampedOffset)) {
            return AnchorResolutionResult(clampedOffset, AnchorMatchType.EXACT)
        }

        val winStart = max(0, clampedOffset - windowRadius)
        val winEnd = min(textLen, clampedOffset + windowRadius)
        val windowMatch = findNearestInRange(chapterText, anchorText, clampedOffset, winStart, winEnd)
        if (windowMatch != -1) {
            return AnchorResolutionResult(windowMatch, AnchorMatchType.WINDOW)
        }

        val globalMatch = findNearestInRange(chapterText, anchorText, clampedOffset, 0, textLen)
        if (globalMatch != -1) {
            return AnchorResolutionResult(globalMatch, AnchorMatchType.GLOBAL)
        }

        return AnchorResolutionResult(clampedOffset, AnchorMatchType.FALLBACK_OFFSET)
    }

    private fun findNearestInRange(
        chapterText: String,
        anchorText: String,
        targetOffset: Int,
        start: Int,
        end: Int,
    ): Int {
        var bestPos = -1
        var bestDist = Int.MAX_VALUE
        var searchFrom = start
        while (searchFrom <= end) {
            val idx = chapterText.indexOf(anchorText, startIndex = searchFrom)
            if (idx == -1 || idx > end) break
            val dist = abs(idx - targetOffset)
            if (dist < bestDist || (dist == bestDist && idx < bestPos)) {
                bestDist = dist
                bestPos = idx
            }
            searchFrom = idx + 1
        }
        return bestPos
    }
}
