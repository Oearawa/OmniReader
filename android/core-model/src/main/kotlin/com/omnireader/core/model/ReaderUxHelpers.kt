package com.omnireader.core.model

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class TocDisplayEntry(
    val id: String,
    val title: String,
    val isCurrent: Boolean,
    val originalIndex: Int,
    val isCached: Boolean = false,
    val isVolume: Boolean = false,
)

data class ProgressPreviewInfo(
    val chapterIndex: Int,
    val chapterTitle: String,
    val percent: Int,
)

data class SyncConflictEndpoint(
    val deviceName: String,
    val chapterLabel: String,
    val progressPercent: Int,
    val updatedAtMs: Long,
    val formattedTime: String,
)

data class SyncConflictSummary(
    val local: SyncConflictEndpoint,
    val remote: SyncConflictEndpoint,
)

data class ReadingJumpPoint(
    val chapterIndex: Int,
    val chapterTitle: String,
    val charOffset: Int,
    val progressRatio: Double,
    val reason: String = "",
    val timestampMs: Long = 0L,
)

data class JumpPopResult(
    val point: ReadingJumpPoint?,
    val remaining: List<ReadingJumpPoint>,
)

/**
 * Pure isomorphic helpers for:
 * 1) 1000-3000 chapter TOC filtering, ascending/descending sort & current-item positioning
 * 2) Progress slider floating preview bubble (target chapter + %)
 * 3) WebDAV progress conflict side-by-side comparison summary
 * 4) Cache cleanup whitelist protection (imported books, custom fonts, WebDAV credentials)
 */
object ReaderUxHelpers {
    fun filterAndSortTocEntries(
        entries: List<TocDisplayEntry>,
        query: String,
        descending: Boolean,
    ): List<TocDisplayEntry> {
        val needle = query.trim().lowercase()
        val filtered = if (needle.isEmpty()) {
            entries
        } else {
            entries.filter { it.title.lowercase().contains(needle) }
        }
        return if (descending) filtered.asReversed() else filtered
    }

    fun findCurrentTocDisplayIndex(displayEntries: List<TocDisplayEntry>): Int {
        return displayEntries.indexOfFirst { it.isCurrent }
    }

    fun previewChapterAtFraction(
        titles: List<String>,
        fraction: Double,
        fallbackTitle: String = "",
    ): ProgressPreviewInfo {
        val clamped = fraction.coerceIn(0.0, 1.0)
        val pct = Math.round(clamped * 100.0).toInt().coerceIn(0, 100)
        if (titles.isEmpty()) {
            return ProgressPreviewInfo(
                chapterIndex = 0,
                chapterTitle = fallbackTitle,
                percent = pct,
            )
        }
        val idx = Math.round(clamped * (titles.size - 1).toDouble()).toInt().coerceIn(0, titles.size - 1)
        return ProgressPreviewInfo(
            chapterIndex = idx,
            chapterTitle = titles[idx].ifBlank { "第 ${idx + 1} 章" },
            percent = pct,
        )
    }

    fun formatConflictTimestamp(epochMs: Long): String {
        if (epochMs <= 0L) return "未知时间"
        val sdf = SimpleDateFormat("MM-dd HH:mm", Locale.getDefault())
        return sdf.format(Date(epochMs))
    }

    fun buildSyncConflictSummary(
        localDeviceName: String,
        localChapterLabel: String,
        localProgress: Double,
        localUpdatedAtMs: Long,
        remoteRecord: SyncRecord,
        remoteChapterLabelOverride: String? = null,
    ): SyncConflictSummary {
        val localPct = Math.round(localProgress.coerceIn(0.0, 1.0) * 100.0).toInt().coerceIn(0, 100)
        val remotePct = Math.round(remoteRecord.locator.progressRatio.coerceIn(0.0, 1.0) * 100.0).toInt().coerceIn(0, 100)
        val remoteLabel = remoteChapterLabelOverride?.takeIf { it.isNotBlank() }
            ?: remoteRecord.locator.chapterTitle?.takeIf { it.isNotBlank() }
            ?: remoteRecord.locator.pageIndex?.let { "第 ${it + 1} 页" }
            ?: remoteRecord.locator.chapterIndex?.let { "第 ${it + 1} 章" }
            ?: "云端进度"
        return SyncConflictSummary(
            local = SyncConflictEndpoint(
                deviceName = localDeviceName.ifBlank { "本机" },
                chapterLabel = localChapterLabel.ifBlank { "当前章节" },
                progressPercent = localPct,
                updatedAtMs = localUpdatedAtMs,
                formattedTime = formatConflictTimestamp(localUpdatedAtMs),
            ),
            remote = SyncConflictEndpoint(
                deviceName = remoteRecord.deviceName.ifBlank { "其他设备" },
                chapterLabel = remoteLabel,
                progressPercent = remotePct,
                updatedAtMs = remoteRecord.updatedAt,
                formattedTime = formatConflictTimestamp(remoteRecord.updatedAt),
            ),
        )
    }

    /**
     * Whitelist guard: returns true if a relative app-data path MUST NEVER be deleted by cache cleanup.
     * Strictly protects imported local books (`books/`), user custom fonts (`fonts/`),
     * databases/RDB (`databases/`, `rdb/`), and WebDAV credential/preference stores.
     */
    fun isProtectedFromCacheClear(relativePath: String): Boolean {
        val normalized = relativePath.replace('\\', '/').trim().trimStart('/').lowercase()
        if (normalized.isEmpty()) return true
        val segments = normalized.split('/')
        if (segments.any { it == ".." }) return true
        if (normalized == "online_cache" || normalized.startsWith("online_cache/")) return false
        if (normalized == "cache" || normalized.startsWith("cache/")) return false
        return true
    }

    fun pushJumpPoint(
        stack: List<ReadingJumpPoint>,
        point: ReadingJumpPoint,
        maxDepth: Int = 20,
    ): List<ReadingJumpPoint> {
        val safeDepth = maxDepth.coerceAtLeast(1)
        val safePoint = point.copy(
            chapterIndex = point.chapterIndex.coerceAtLeast(0),
            charOffset = point.charOffset.coerceAtLeast(0),
            progressRatio = if (point.progressRatio.isFinite()) point.progressRatio.coerceIn(0.0, 1.0) else 0.0,
        )
        val top = stack.lastOrNull()
        if (top != null &&
            top.chapterIndex == safePoint.chapterIndex &&
            kotlin.math.abs(top.charOffset - safePoint.charOffset) <= 16
        ) {
            return stack
        }
        val next = stack + safePoint
        return if (next.size > safeDepth) next.subList(next.size - safeDepth, next.size) else next
    }

    fun popJumpPoint(stack: List<ReadingJumpPoint>): JumpPopResult {
        if (stack.isEmpty()) {
            return JumpPopResult(point = null, remaining = emptyList())
        }
        return JumpPopResult(
            point = stack.last(),
            remaining = stack.subList(0, stack.size - 1),
        )
    }

    fun formatJumpBackLabel(point: ReadingJumpPoint): String {
        val title = point.chapterTitle.trim()
        if (title.isNotEmpty()) {
            val clipped = if (title.length > 12) title.substring(0, 12) + "…" else title
            return "返回「$clipped」"
        }
        return "返回第 ${point.chapterIndex + 1} 章"
    }

    const val DEFAULT_NINE_GRID_TAP_ACTIONS = "prev,prev,next,prev,hud,next,prev,next,next"
    const val LEFT_NEXT_NINE_GRID_TAP_ACTIONS = "next,prev,next,next,hud,next,next,next,next"
    const val RIGHT_HAND_NINE_GRID_TAP_ACTIONS = "prev,next,next,prev,hud,next,prev,next,next"

    private val VALID_GRID_TOKENS = setOf("prev", "next", "hud", "none")

    fun sanitizeNineGridTapActions(raw: String?): String {
        val parts = raw.orEmpty().split(",").map { it.trim().lowercase() }
        if (parts.size != 9) return DEFAULT_NINE_GRID_TAP_ACTIONS
        return parts.joinToString(",") { token ->
            if (token in VALID_GRID_TOKENS) token else "hud"
        }
    }

    fun resolveTapZonePresetGrid(
        preset: String?,
        leftTapNextPage: Boolean = false,
        customGrid: String? = null,
    ): String = when (preset?.trim()?.lowercase()) {
        "left_next" -> LEFT_NEXT_NINE_GRID_TAP_ACTIONS
        "right_hand" -> RIGHT_HAND_NINE_GRID_TAP_ACTIONS
        "nine_grid" -> sanitizeNineGridTapActions(customGrid)
        else -> if (leftTapNextPage) LEFT_NEXT_NINE_GRID_TAP_ACTIONS else DEFAULT_NINE_GRID_TAP_ACTIONS
    }

    fun evaluateNineGridTapZone(
        tapXRatio: Double,
        tapYRatio: Double,
        gridWire: String,
        hasOverlayOpen: Boolean,
        wasDraggingPastSlop: Boolean,
    ): ReaderTapAction {
        if (wasDraggingPastSlop) return ReaderTapAction.NONE
        if (hasOverlayOpen) return ReaderTapAction.DISMISS_OVERLAY
        val col = when {
            tapXRatio < 1.0 / 3.0 -> 0
            tapXRatio < 2.0 / 3.0 -> 1
            else -> 2
        }
        val row = when {
            tapYRatio < 1.0 / 3.0 -> 0
            tapYRatio < 2.0 / 3.0 -> 1
            else -> 2
        }
        val safeGrid = sanitizeNineGridTapActions(gridWire).split(",")
        val token = safeGrid.getOrElse(row * 3 + col) { "hud" }
        return when (token) {
            "prev" -> ReaderTapAction.PREV_PAGE
            "next" -> ReaderTapAction.NEXT_PAGE
            "hud" -> ReaderTapAction.TOGGLE_HUD
            else -> ReaderTapAction.NONE
        }
    }

    fun clampAutoTurnIntervalSec(raw: Int): Int {
        if (raw <= 0) return 0
        return raw.coerceIn(3, 60)
    }
}
