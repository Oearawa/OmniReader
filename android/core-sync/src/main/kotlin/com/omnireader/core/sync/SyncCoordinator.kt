package com.omnireader.core.sync

import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookGroupsSyncPayload
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.ReplaceRulesSyncPayload
import com.omnireader.core.model.SyncConflictAction
import com.omnireader.core.model.SyncConflictResolution
import com.omnireader.core.model.SyncConflictResolver
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.model.mergeBookGroups
import com.omnireader.core.model.mergeBookmarks
import com.omnireader.core.model.mergeHighlightNotes
import com.omnireader.core.model.mergeReaderSettings
import com.omnireader.core.model.mergeReadingSessions
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * WebDAV 远端载荷专用 JSON 序列化器：显式输出全部默认值（如 theme="light"、fontSizeSp=18.0、
 * deleted=false、color="yellow"），消除跨端合并时因省略默认值导致的歧义。
 */
internal val SyncPayloadJson: Json = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
    explicitNulls = false
}

@Serializable
data class BookAnnotationsSyncPayload(
    val bookId: String,
    val bookFingerprint: String? = null,
    val updatedAt: Long = 0L,
    val bookmarks: List<BookBookmarkRecord> = emptyList(),
    val highlights: List<HighlightNoteRecord> = emptyList(),
)

@Serializable
data class ReadingStatsSyncPayload(
    val schemaVersion: Int = 1,
    val updatedAt: Long = 0L,
    val sessions: List<ReadingSessionRecord> = emptyList(),
)

data class AnnotationsSyncResult(
    val mergedBookmarks: List<BookBookmarkRecord>,
    val mergedHighlights: List<HighlightNoteRecord>,
    val pushedToRemote: Boolean,
    val error: String? = null,
)

data class SettingsSyncResult(
    val mergedSettings: ReaderSettings,
    val updatedLocal: Boolean,
    val pushedToRemote: Boolean,
    val error: String? = null,
)

data class StatsSyncResult(
    val mergedSessions: List<ReadingSessionRecord>,
    val addedDurationSec: Int,
    val pushedToRemote: Boolean,
    val error: String? = null,
)

data class FullSyncSummary(
    val progressSyncedCount: Int = 0,
    val annotationsTotalCount: Int = 0,
    val settingsUpdated: Boolean = false,
    val statsAddedMinutes: Int = 0,
    val errors: List<String> = emptyList(),
) {
    fun formatSummaryText(): String {
        val parts = mutableListOf<String>()
        if (progressSyncedCount > 0) {
            parts.add("进度 $progressSyncedCount 本")
        }
        if (annotationsTotalCount > 0) {
            parts.add("标注 $annotationsTotalCount 条")
        }
        if (settingsUpdated) {
            parts.add("偏好已更新")
        }
        if (statsAddedMinutes > 0) {
            parts.add("时长 +${statsAddedMinutes} 分钟")
        }
        val base = if (parts.isEmpty()) "云端已最新" else parts.joinToString(" · ")
        return if (errors.isEmpty()) base else "$base（部分失败: ${errors.first()}）"
    }
}

sealed class SyncOutcome {
    data class PushedLocal(val record: SyncRecord) : SyncOutcome()
    data class AppliedRemoteSilent(val remoteRecord: SyncRecord) : SyncOutcome()
    data class PromptRemoteJump(
        val remoteRecord: SyncRecord,
        val deviceName: String,
        val chapterTitle: String?,
        val chapterIndex: Int?,
        val locator: Locator,
    ) : SyncOutcome()
    data class KeptLocalTie(val localRecord: SyncRecord, val remoteRecord: SyncRecord) : SyncOutcome()
    data object NoOp : SyncOutcome()
    data class Error(val message: String) : SyncOutcome()
}

/**
 * Coordinates cross-device WebDAV progress synchronization using [SyncConflictResolver].
 * Never silently overwrites local progress when another device has a newer timestamp.
 */
class SyncCoordinator(
    private val client: WebDavClient? = null,
) {
    fun evaluateConflict(local: SyncRecord?, remote: SyncRecord?): SyncConflictResolution =
        SyncConflictResolver.resolve(local, remote)

    suspend fun syncBook(localRecord: SyncRecord?, bookId: String = localRecord?.bookId.orEmpty()): SyncOutcome {
        val activeClient = client ?: return SyncOutcome.Error("WebDAV 客户端未配置")
        if (bookId.isBlank()) return SyncOutcome.Error("无效的 bookId")

        return runCatching {
            val remotePath = WebDavLayout.buildProgressRelativePath(bookId)
            val remoteBytes = activeClient.get(remotePath)
            val remoteRecord = remoteBytes?.let {
                SyncPayloadJson.decodeFromString<SyncRecord>(it.toString(Charsets.UTF_8))
            }

            val decision = SyncConflictResolver.resolve(localRecord, remoteRecord)
            when (decision.action) {
                SyncConflictAction.PUSH_LOCAL -> {
                    val toPush = requireNotNull(localRecord)
                    pushRecord(activeClient, remotePath, toPush)
                    SyncOutcome.PushedLocal(toPush)
                }

                SyncConflictAction.APPLY_REMOTE_SILENT -> {
                    SyncOutcome.AppliedRemoteSilent(requireNotNull(remoteRecord))
                }

                SyncConflictAction.PROMPT_REMOTE_JUMP -> {
                    val remote = requireNotNull(remoteRecord)
                    SyncOutcome.PromptRemoteJump(
                        remoteRecord = remote,
                        deviceName = remote.deviceName,
                        chapterTitle = remote.locator.chapterTitle,
                        chapterIndex = remote.locator.chapterIndex,
                        locator = remote.locator,
                    )
                }

                SyncConflictAction.KEEP_LOCAL_TIE -> {
                    SyncOutcome.KeptLocalTie(requireNotNull(localRecord), requireNotNull(remoteRecord))
                }

                SyncConflictAction.NO_OP -> SyncOutcome.NoOp
            }
        }.getOrElse { err ->
            SyncOutcome.Error(err.message ?: "同步失败")
        }
    }

    suspend fun pushLocalNow(localRecord: SyncRecord): SyncOutcome {
        val activeClient = client ?: return SyncOutcome.Error("WebDAV 客户端未配置")
        return runCatching {
            val remotePath = WebDavLayout.buildProgressRelativePath(localRecord.bookId)
            pushRecord(activeClient, remotePath, localRecord)
            SyncOutcome.PushedLocal(localRecord)
        }.getOrElse { err ->
            SyncOutcome.Error(err.message ?: "上传进度失败")
        }
    }

    private fun appendClientError(base: String, activeClient: WebDavClient): String {
        val detail = activeClient.lastErrorMessage()
        return if (detail.isNullOrBlank()) base else "$base [$detail]"
    }

    private suspend fun pushRecord(activeClient: WebDavClient, remotePath: String, record: SyncRecord) {
        if (!activeClient.ensureDirectories(WebDavLayout.DIRECTORY_SEGMENTS)) {
            error(appendClientError("无法创建远端 WebDAV 目录：${WebDavLayout.PROGRESS_PATH_PREFIX}", activeClient))
        }
        val payload = SyncPayloadJson.encodeToString(record).toByteArray(Charsets.UTF_8)
        if (!activeClient.put(remotePath, payload)) {
            error(appendClientError("PUT 上传失败：$remotePath", activeClient))
        }
    }

    suspend fun syncBookAnnotations(
        bookId: String,
        bookFingerprint: String,
        localBookmarks: List<BookBookmarkRecord>,
        localHighlights: List<HighlightNoteRecord>,
        nowMs: Long = System.currentTimeMillis(),
    ): AnnotationsSyncResult {
        val activeClient = client ?: return AnnotationsSyncResult(
            mergedBookmarks = localBookmarks,
            mergedHighlights = localHighlights,
            pushedToRemote = false,
            error = "WebDAV 客户端未配置",
        )
        val syncKey = bookFingerprint.ifBlank { bookId }
        if (syncKey.isBlank()) {
            return AnnotationsSyncResult(
                mergedBookmarks = localBookmarks,
                mergedHighlights = localHighlights,
                pushedToRemote = false,
                error = "无效的书签同步标识",
            )
        }
        return runCatching {
            val remotePath = WebDavLayout.buildAnnotationsRelativePath(syncKey)
            val remoteBytes = activeClient.get(remotePath)
            val remotePayload = remoteBytes?.let {
                SyncPayloadJson.decodeFromString<BookAnnotationsSyncPayload>(it.toString(Charsets.UTF_8))
            }
            val remoteBookmarks = remotePayload?.bookmarks.orEmpty()
            val remoteHighlights = remotePayload?.highlights.orEmpty()
            val mergedBm = mergeBookmarks(localBookmarks, remoteBookmarks)
            val mergedHl = mergeHighlightNotes(localHighlights, remoteHighlights)

            val shouldPush = if (remotePayload == null) {
                mergedBm.isNotEmpty() || mergedHl.isNotEmpty()
            } else {
                mergedBm != mergeBookmarks(emptyList(), remoteBookmarks) ||
                    mergedHl != mergeHighlightNotes(emptyList(), remoteHighlights)
            }
            if (shouldPush) {
                if (!activeClient.ensureDirectories(WebDavLayout.ANNOTATIONS_DIRECTORY_SEGMENTS)) {
                    error(appendClientError("无法创建标注同步目录", activeClient))
                }
                val outPayload = BookAnnotationsSyncPayload(
                    bookId = bookId,
                    bookFingerprint = bookFingerprint.ifBlank { null },
                    updatedAt = nowMs,
                    bookmarks = mergedBm,
                    highlights = mergedHl,
                )
                val bytes = SyncPayloadJson.encodeToString(outPayload).toByteArray(Charsets.UTF_8)
                if (!activeClient.put(remotePath, bytes)) {
                    error(appendClientError("标注上传失败：$remotePath", activeClient))
                }
            }
            AnnotationsSyncResult(
                mergedBookmarks = mergedBm,
                mergedHighlights = mergedHl,
                pushedToRemote = shouldPush,
            )
        }.getOrElse { err ->
            AnnotationsSyncResult(
                mergedBookmarks = localBookmarks,
                mergedHighlights = localHighlights,
                pushedToRemote = false,
                error = err.message ?: "标注同步失败",
            )
        }
    }

    suspend fun syncReaderSettings(localSettings: ReaderSettings): SettingsSyncResult {
        val activeClient = client ?: return SettingsSyncResult(
            mergedSettings = localSettings.clamped(),
            updatedLocal = false,
            pushedToRemote = false,
            error = "WebDAV 客户端未配置",
        )
        return runCatching {
            val localClamped = localSettings.clamped()
            val remoteBytes = activeClient.get(WebDavLayout.SETTINGS_RELATIVE_PATH)
            val remoteSettings = remoteBytes?.let {
                SyncPayloadJson.decodeFromString<ReaderSettings>(it.toString(Charsets.UTF_8)).clamped()
            }
            if (remoteSettings == null) {
                if (!activeClient.ensureDirectories(WebDavLayout.SETTINGS_DIRECTORY_SEGMENTS)) {
                    error(appendClientError("无法创建偏好设置同步目录", activeClient))
                }
                val bytes = SyncPayloadJson.encodeToString(localClamped).toByteArray(Charsets.UTF_8)
                if (!activeClient.put(WebDavLayout.SETTINGS_RELATIVE_PATH, bytes)) {
                    error(appendClientError("偏好设置上传失败", activeClient))
                }
                return@runCatching SettingsSyncResult(
                    mergedSettings = localClamped,
                    updatedLocal = false,
                    pushedToRemote = true,
                )
            }
            val merged = mergeReaderSettings(localClamped, remoteSettings)
            val updatedLocal = remoteSettings.updatedAt > localClamped.updatedAt
            val pushedToRemote = localClamped.updatedAt > remoteSettings.updatedAt
            if (pushedToRemote) {
                if (!activeClient.ensureDirectories(WebDavLayout.SETTINGS_DIRECTORY_SEGMENTS)) {
                    error(appendClientError("无法创建偏好设置同步目录", activeClient))
                }
                val bytes = SyncPayloadJson.encodeToString(localClamped).toByteArray(Charsets.UTF_8)
                if (!activeClient.put(WebDavLayout.SETTINGS_RELATIVE_PATH, bytes)) {
                    error(appendClientError("偏好设置上传失败", activeClient))
                }
            }
            SettingsSyncResult(
                mergedSettings = merged,
                updatedLocal = updatedLocal,
                pushedToRemote = pushedToRemote,
            )
        }.getOrElse { err ->
            SettingsSyncResult(
                mergedSettings = localSettings.clamped(),
                updatedLocal = false,
                pushedToRemote = false,
                error = err.message ?: "偏好设置同步失败",
            )
        }
    }

    suspend fun syncReadingSessions(
        localSessions: List<ReadingSessionRecord>,
        nowMs: Long = System.currentTimeMillis(),
    ): StatsSyncResult {
        val activeClient = client ?: return StatsSyncResult(
            mergedSessions = localSessions,
            addedDurationSec = 0,
            pushedToRemote = false,
            error = "WebDAV 客户端未配置",
        )
        return runCatching {
            val remoteBytes = activeClient.get(WebDavLayout.STATS_RELATIVE_PATH)
            val remotePayload = remoteBytes?.let {
                SyncPayloadJson.decodeFromString<ReadingStatsSyncPayload>(it.toString(Charsets.UTF_8))
            }
            val remoteSessions = remotePayload?.sessions.orEmpty()
            val merged = mergeReadingSessions(localSessions, remoteSessions)
            val localTotalSec = localSessions.sumOf { max(0, it.durationSec) }
            val mergedTotalSec = merged.sumOf { max(0, it.durationSec) }
            val addedDurationSec = max(0, mergedTotalSec - localTotalSec)
            val shouldPush = if (remotePayload == null) {
                merged.isNotEmpty()
            } else {
                merged != mergeReadingSessions(emptyList(), remoteSessions)
            }
            if (shouldPush) {
                if (!activeClient.ensureDirectories(WebDavLayout.STATS_DIRECTORY_SEGMENTS)) {
                    error(appendClientError("无法创建阅读时长同步目录", activeClient))
                }
                val payload = ReadingStatsSyncPayload(
                    schemaVersion = 1,
                    updatedAt = nowMs,
                    sessions = merged,
                )
                val bytes = SyncPayloadJson.encodeToString(payload).toByteArray(Charsets.UTF_8)
                if (!activeClient.put(WebDavLayout.STATS_RELATIVE_PATH, bytes)) {
                    error(appendClientError("阅读时长上传失败", activeClient))
                }
            }
            StatsSyncResult(
                mergedSessions = merged,
                addedDurationSec = addedDurationSec,
                pushedToRemote = shouldPush,
            )
        }.getOrElse { err ->
            StatsSyncResult(
                mergedSessions = localSessions,
                addedDurationSec = 0,
                pushedToRemote = false,
                error = err.message ?: "阅读时长同步失败",
            )
        }
    }

    @Volatile
    private var lastSilentSyncSuccessMs: Long = 0L
    private val silentSyncInFlight = AtomicBoolean(false)

    suspend fun triggerSilentAutoSyncIfEligible(
        nowMs: Long = System.currentTimeMillis(),
        minIntervalMs: Long = 5L * 60L * 1000L,
        onSync: suspend () -> Boolean,
    ): Boolean {
        if (lastSilentSyncSuccessMs > 0L && (nowMs - lastSilentSyncSuccessMs) < minIntervalMs) {
            return false
        }
        if (!silentSyncInFlight.compareAndSet(false, true)) return false
        return try {
            val ok = runCatching { onSync() }.getOrDefault(false)
            if (ok) {
                lastSilentSyncSuccessMs = nowMs
            }
            ok
        } finally {
            silentSyncInFlight.set(false)
        }
    }

    suspend fun syncBookGroups(
        localGroups: List<BookGroupRecord>,
        nowMs: Long = System.currentTimeMillis(),
    ): List<BookGroupRecord> = runCatching {
        val activeClient = client ?: return localGroups
        val remoteBytes = activeClient.get(WebDavLayout.BOOK_GROUPS_RELATIVE_PATH)
        val remoteGroups = if (remoteBytes != null) {
            SyncPayloadJson.decodeFromString<BookGroupsSyncPayload>(remoteBytes.toString(Charsets.UTF_8)).groups
        } else {
            emptyList()
        }
        val merged = mergeBookGroups(localGroups, remoteGroups)
        if (remoteBytes == null || merged != remoteGroups) {
            if (merged.isNotEmpty() && activeClient.ensureDirectories(WebDavLayout.BOOKSHELF_DIRECTORY_SEGMENTS)) {
                val payload = BookGroupsSyncPayload(schemaVersion = 1, updatedAt = nowMs, groups = merged)
                activeClient.put(
                    WebDavLayout.BOOK_GROUPS_RELATIVE_PATH,
                    SyncPayloadJson.encodeToString(payload).toByteArray(Charsets.UTF_8),
                )
            }
        }
        merged
    }.getOrDefault(localGroups)

    suspend fun syncReplaceRules(
        localRules: List<ReplaceRuleRecord>,
        nowMs: Long = System.currentTimeMillis(),
    ): List<ReplaceRuleRecord> = runCatching {
        val activeClient = client ?: return localRules
        val remoteBytes = activeClient.get(WebDavLayout.REPLACE_RULES_RELATIVE_PATH)
        val remoteRules = if (remoteBytes != null) {
            SyncPayloadJson.decodeFromString<ReplaceRulesSyncPayload>(remoteBytes.toString(Charsets.UTF_8)).rules
        } else {
            emptyList()
        }
        val merged = ReplaceRuleEngine.mergeReplaceRules(localRules, remoteRules)
        if (remoteBytes == null || merged != remoteRules) {
            if (merged.isNotEmpty() && activeClient.ensureDirectories(WebDavLayout.RULES_DIRECTORY_SEGMENTS)) {
                val payload = ReplaceRulesSyncPayload(schemaVersion = 1, updatedAt = nowMs, rules = merged)
                activeClient.put(
                    WebDavLayout.REPLACE_RULES_RELATIVE_PATH,
                    SyncPayloadJson.encodeToString(payload).toByteArray(Charsets.UTF_8),
                )
            }
        }
        merged
    }.getOrDefault(localRules)
}

fun secondsToRoundedMinutes(sec: Int): Int =
    if (sec <= 0) 0 else max(1, (sec / 60.0).roundToInt())

/**
 * Debounces rapid reading progress uploads (e.g. page turns / chapter changes) on [Dispatchers.IO].
 * Jobs are keyed per `bookId` so rapid book switches do not drop the previous book's pending upload.
 */
class DebouncedSyncUploader(
    private val coordinator: SyncCoordinator,
    private val debounceMs: Long = 1500L,
) {
    private val debounceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val flushScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val pendingJobs = ConcurrentHashMap<String, Job>()
    @Volatile
    private var closed: Boolean = false

    fun scheduleUpload(record: SyncRecord) {
        if (closed) return
        val key = record.bookId
        pendingJobs.remove(key)?.cancel()
        val job = debounceScope.launch {
            delay(debounceMs)
            coordinator.pushLocalNow(record)
        }
        pendingJobs[key] = job
        job.invokeOnCompletion { pendingJobs.remove(key, job) }
    }

    fun flushNow(record: SyncRecord) {
        if (closed) return
        pendingJobs.remove(record.bookId)?.cancel()
        flushScope.launch {
            coordinator.pushLocalNow(record)
        }
    }

    fun close() {
        closed = true
        for (job in pendingJobs.values) {
            job.cancel()
        }
        pendingJobs.clear()
        debounceScope.cancel()
    }
}
