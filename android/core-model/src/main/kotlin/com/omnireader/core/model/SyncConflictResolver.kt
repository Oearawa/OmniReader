package com.omnireader.core.model

import kotlin.math.abs

enum class SyncConflictAction {
    NO_OP,
    PUSH_LOCAL,
    APPLY_REMOTE_SILENT,
    PROMPT_REMOTE_JUMP,
    KEEP_LOCAL_TIE,
}

data class SyncConflictResolution(
    val action: SyncConflictAction,
    val reason: String,
)

/**
 * Deterministic WebDAV sync conflict resolution (`omni_reader_sync_conflict_v1`).
 */
object SyncConflictResolver {
    private const val PDF_SCROLL_EPSILON = 1e-4

    fun areLocatorsEquivalent(a: Locator?, b: Locator?): Boolean {
        if (a == null || b == null) return false
        if (a.format != b.format) return false
        return when (a.format) {
            BookFormat.TXT ->
                a.chapterIndex == b.chapterIndex && a.charOffset == b.charOffset

            BookFormat.WEB ->
                a.chapterIndex == b.chapterIndex &&
                    a.chapterTitle == b.chapterTitle &&
                    a.charOffset == b.charOffset

            BookFormat.EPUB, BookFormat.MOBI, BookFormat.AZW3, BookFormat.FB2 -> {
                val cfiA = a.epubCfi?.takeIf { it.isNotBlank() }
                val cfiB = b.epubCfi?.takeIf { it.isNotBlank() }
                if (cfiA != null && cfiB != null) {
                    cfiA == cfiB
                } else {
                    a.chapterIndex == b.chapterIndex && a.charOffset == b.charOffset
                }
            }

            BookFormat.PDF ->
                a.pageIndex == b.pageIndex &&
                    abs((a.scrollYRatio ?: 0.0) - (b.scrollYRatio ?: 0.0)) < PDF_SCROLL_EPSILON
        }
    }

    fun resolve(local: SyncRecord?, remote: SyncRecord?): SyncConflictResolution {
        if (local == null && remote == null) {
            return SyncConflictResolution(SyncConflictAction.NO_OP, "both_absent")
        }
        if (remote == null) {
            return SyncConflictResolution(SyncConflictAction.PUSH_LOCAL, "remote_missing")
        }
        if (local == null) {
            return SyncConflictResolution(SyncConflictAction.APPLY_REMOTE_SILENT, "local_missing")
        }

        val sameLocator = areLocatorsEquivalent(local.locator, remote.locator)
        val sameDevice = local.deviceId == remote.deviceId

        if (local.updatedAt > remote.updatedAt) {
            return SyncConflictResolution(SyncConflictAction.PUSH_LOCAL, "local_newer")
        }

        if (remote.updatedAt > local.updatedAt) {
            return when {
                sameDevice ->
                    SyncConflictResolution(SyncConflictAction.APPLY_REMOTE_SILENT, "remote_newer_same_device")
                sameLocator ->
                    SyncConflictResolution(SyncConflictAction.APPLY_REMOTE_SILENT, "remote_newer_equivalent_locator")
                else ->
                    SyncConflictResolution(SyncConflictAction.PROMPT_REMOTE_JUMP, "remote_newer_other_device")
            }
        }

        return if (sameLocator) {
            SyncConflictResolution(SyncConflictAction.NO_OP, "already_in_sync")
        } else {
            SyncConflictResolution(SyncConflictAction.KEEP_LOCAL_TIE, "timestamp_tie_divergent")
        }
    }
}
