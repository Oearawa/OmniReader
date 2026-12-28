package com.omnireader.core.model

import kotlinx.serialization.Serializable
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.max
import kotlin.math.min

@Serializable
data class ReadingSessionRecord(
    val sessionId: String,
    val bookId: String,
    val bookFingerprint: String,
    val bookTitle: String,
    val dateKey: String,
    val durationSec: Int,
    val startedAt: Long,
    val endedAt: Long,
    val deviceId: String,
)

@Serializable
data class DailyReadingBar(
    val dateKey: String,
    val label: String,
    val durationSec: Int,
)

@Serializable
data class BookReadingRank(
    val bookKey: String,
    val bookId: String,
    val bookFingerprint: String,
    val bookTitle: String,
    val totalDurationSec: Int,
    val lastReadAt: Long,
)

@Serializable
data class ReadingStatsSnapshot(
    val todayDurationSec: Int,
    val weekDurationSec: Int,
    val totalDurationSec: Int,
    val streakDays: Int,
    val last7Days: List<DailyReadingBar>,
    val bookRankings: List<BookReadingRank>,
)

interface ReadingStatsDao {
    suspend fun upsertSession(record: ReadingSessionRecord)
    suspend fun listAllSessions(): List<ReadingSessionRecord>
    suspend fun listSessionsByDateRange(startDateKey: String, endDateKey: String): List<ReadingSessionRecord>
    suspend fun getBookTotalDurationSec(bookId: String, bookFingerprint: String = ""): Int
    suspend fun deleteByBookId(bookId: String)
}

fun epochMsToLocalDateKey(epochMs: Long): String {
    val cal = Calendar.getInstance()
    cal.timeInMillis = epochMs
    val y = cal.get(Calendar.YEAR)
    val m = cal.get(Calendar.MONTH) + 1
    val d = cal.get(Calendar.DAY_OF_MONTH)
    return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
}

fun shiftDateKey(dateKey: String, deltaDays: Int): String {
    val parts = dateKey.split("-")
    if (parts.size != 3) return dateKey
    val year = parts[0].toIntOrNull() ?: return dateKey
    val month = parts[1].toIntOrNull() ?: return dateKey
    val day = parts[2].toIntOrNull() ?: return dateKey
    val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
    cal.clear()
    cal.set(year, month - 1, day, 0, 0, 0)
    cal.add(Calendar.DAY_OF_MONTH, deltaDays)
    val y = cal.get(Calendar.YEAR)
    val m = cal.get(Calendar.MONTH) + 1
    val d = cal.get(Calendar.DAY_OF_MONTH)
    return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
}

private fun compareBookmarkTie(a: BookBookmarkRecord, b: BookBookmarkRecord): Int {
    if (a.deleted != b.deleted) return if (a.deleted) 1 else -1
    if (a.excerpt != b.excerpt) return a.excerpt.compareTo(b.excerpt)
    if (a.chapterTitle != b.chapterTitle) return a.chapterTitle.compareTo(b.chapterTitle)
    return 0
}

fun mergeBookmarks(
    localList: List<BookBookmarkRecord>,
    remoteList: List<BookBookmarkRecord>,
): List<BookBookmarkRecord> {
    val map = linkedMapOf<String, BookBookmarkRecord>()
    fun ingest(item: BookBookmarkRecord) {
        if (item.id.isBlank()) return
        val prev = map[item.id]
        if (prev == null) {
            map[item.id] = item
        } else if (item.updatedAt > prev.updatedAt) {
            map[item.id] = item
        } else if (item.updatedAt == prev.updatedAt && compareBookmarkTie(item, prev) > 0) {
            map[item.id] = item
        }
    }
    localList.forEach(::ingest)
    remoteList.forEach(::ingest)
    return map.values.sortedWith(
        compareBy<BookBookmarkRecord>({ it.chapterIndex }, { it.charOffset }, { it.id }),
    )
}

private fun compareHighlightNoteTie(a: HighlightNoteRecord, b: HighlightNoteRecord): Int {
    if (a.deleted != b.deleted) return if (a.deleted) 1 else -1
    if (a.noteText.length != b.noteText.length) return a.noteText.length.compareTo(b.noteText.length)
    if (a.noteText != b.noteText) return a.noteText.compareTo(b.noteText)
    if (a.color != b.color) return a.color.compareTo(b.color)
    if (a.style != b.style) return a.style.compareTo(b.style)
    if (a.tags.size != b.tags.size) return a.tags.size.compareTo(b.tags.size)
    return 0
}

fun mergeHighlightNotes(
    localList: List<HighlightNoteRecord>,
    remoteList: List<HighlightNoteRecord>,
): List<HighlightNoteRecord> {
    val map = linkedMapOf<String, HighlightNoteRecord>()
    fun ingest(item: HighlightNoteRecord) {
        if (item.id.isBlank()) return
        val prev = map[item.id]
        if (prev == null) {
            map[item.id] = item
        } else if (item.updatedAt > prev.updatedAt) {
            map[item.id] = item
        } else if (item.updatedAt == prev.updatedAt && compareHighlightNoteTie(item, prev) > 0) {
            map[item.id] = item
        }
    }
    localList.forEach(::ingest)
    remoteList.forEach(::ingest)
    return map.values.sortedWith(
        compareBy<HighlightNoteRecord>({ it.chapterIndex }, { it.startCharOffset }, { it.id }),
    )
}

fun mergeReaderSettings(
    localSettings: ReaderSettings,
    remoteSettings: ReaderSettings?,
): ReaderSettings {
    if (remoteSettings == null) return localSettings.clamped()
    val localClamped = localSettings.clamped()
    val remoteClamped = remoteSettings.clamped()
    return if (remoteClamped.updatedAt > localClamped.updatedAt) {
        remoteClamped.copy(dualColumnMode = localClamped.dualColumnMode).clamped()
    } else {
        localClamped
    }
}

fun mergeReadingSessions(
    localList: List<ReadingSessionRecord>,
    remoteList: List<ReadingSessionRecord>,
): List<ReadingSessionRecord> {
    val map = linkedMapOf<String, ReadingSessionRecord>()
    fun ingest(item: ReadingSessionRecord) {
        if (item.sessionId.isBlank()) return
        val prev = map[item.sessionId]
        if (prev == null) {
            map[item.sessionId] = item
        } else {
            map[item.sessionId] = ReadingSessionRecord(
                sessionId = prev.sessionId,
                bookId = prev.bookId.ifBlank { item.bookId },
                bookFingerprint = item.bookFingerprint.ifBlank { prev.bookFingerprint },
                bookTitle = item.bookTitle.ifBlank { prev.bookTitle },
                dateKey = prev.dateKey.ifBlank { item.dateKey },
                durationSec = max(prev.durationSec, item.durationSec),
                startedAt = min(prev.startedAt, item.startedAt),
                endedAt = max(prev.endedAt, item.endedAt),
                deviceId = prev.deviceId.ifBlank { item.deviceId },
            )
        }
    }
    localList.forEach(::ingest)
    remoteList.forEach(::ingest)
    return map.values.sortedWith(
        compareBy<ReadingSessionRecord>({ it.startedAt }, { it.sessionId }),
    )
}

internal data class SessionBookCanonicalLookup(
    val bookIdToFp: Map<String, String>,
    val titleToUniqueFp: Map<String, String>,
)

internal fun buildSessionBookCanonicalLookup(
    sessions: List<ReadingSessionRecord>,
): SessionBookCanonicalLookup {
    val bookIdToFp = linkedMapOf<String, String>()
    val titleToFpSet = linkedMapOf<String, MutableSet<String>>()
    for (s in sessions) {
        if (s.durationSec <= 0) continue
        val fp = s.bookFingerprint.trim()
        if (fp.isEmpty()) continue
        val bid = s.bookId.trim()
        if (bid.isNotEmpty() && !bookIdToFp.containsKey(bid)) {
            bookIdToFp[bid] = fp
        }
        val normTitle = s.bookTitle.trim().lowercase()
        if (normTitle.isNotEmpty()) {
            titleToFpSet.getOrPut(normTitle) { linkedSetOf() }.add(fp)
        }
    }
    val titleToUniqueFp = linkedMapOf<String, String>()
    for ((titleKey, fpSet) in titleToFpSet) {
        if (fpSet.size == 1) {
            titleToUniqueFp[titleKey] = fpSet.first()
        }
    }
    return SessionBookCanonicalLookup(bookIdToFp = bookIdToFp, titleToUniqueFp = titleToUniqueFp)
}

internal fun resolveCanonicalSessionBookKey(
    s: ReadingSessionRecord,
    lookup: SessionBookCanonicalLookup,
): String {
    val fp = s.bookFingerprint.trim()
    if (fp.isNotEmpty()) return fp
    val bid = s.bookId.trim()
    if (bid.isNotEmpty()) {
        val mappedById = lookup.bookIdToFp[bid]
        if (!mappedById.isNullOrEmpty()) return mappedById
    }
    val normTitle = s.bookTitle.trim().lowercase()
    if (normTitle.isNotEmpty()) {
        val mappedByTitle = lookup.titleToUniqueFp[normTitle]
        if (!mappedByTitle.isNullOrEmpty()) return mappedByTitle
    }
    return bid.ifEmpty { s.bookTitle.trim() }
}

fun computeReadingStatsSnapshot(
    sessions: List<ReadingSessionRecord>,
    todayDateKey: String,
): ReadingStatsSnapshot {
    val dailyMap = linkedMapOf<String, Int>()
    val bookMap = linkedMapOf<String, BookReadingRank>()
    val canonicalLookup = buildSessionBookCanonicalLookup(sessions)
    var totalDurationSec = 0

    for (s in sessions) {
        if (s.durationSec <= 0) continue
        val dur = s.durationSec
        totalDurationSec += dur
        if (s.dateKey.isNotBlank()) {
            dailyMap[s.dateKey] = (dailyMap[s.dateKey] ?: 0) + dur
        }
        val key = resolveCanonicalSessionBookKey(s, canonicalLookup)
        if (key.isNotBlank()) {
            val prev = bookMap[key]
            if (prev == null) {
                bookMap[key] = BookReadingRank(
                    bookKey = key,
                    bookId = s.bookId,
                    bookFingerprint = s.bookFingerprint.trim().ifEmpty { if (key != s.bookId) key else "" },
                    bookTitle = s.bookTitle.ifBlank { "未命名书籍" },
                    totalDurationSec = dur,
                    lastReadAt = s.endedAt,
                )
            } else {
                val newer = s.endedAt >= prev.lastReadAt
                bookMap[key] = prev.copy(
                    bookId = if (newer && s.bookId.isNotBlank()) s.bookId else prev.bookId,
                    bookFingerprint = prev.bookFingerprint.ifBlank { s.bookFingerprint.trim() },
                    bookTitle = if (newer && s.bookTitle.isNotBlank()) s.bookTitle else prev.bookTitle,
                    totalDurationSec = prev.totalDurationSec + dur,
                    lastReadAt = max(prev.lastReadAt, s.endedAt),
                )
            }
        }
    }

    val todayDurationSec = dailyMap[todayDateKey] ?: 0
    val last7Days = mutableListOf<DailyReadingBar>()
    var weekDurationSec = 0
    for (offset in -6..0) {
        val dk = shiftDateKey(todayDateKey, offset)
        val dur = dailyMap[dk] ?: 0
        weekDurationSec += dur
        val label = if (dk.length >= 10) dk.substring(5) else dk
        last7Days.add(DailyReadingBar(dateKey = dk, label = label, durationSec = dur))
    }

    var streakDays = 0
    val yesterdayKey = shiftDateKey(todayDateKey, -1)
    var cursorKey: String? = when {
        todayDurationSec > 0 -> todayDateKey
        (dailyMap[yesterdayKey] ?: 0) > 0 -> yesterdayKey
        else -> null
    }
    while (cursorKey != null && (dailyMap[cursorKey] ?: 0) > 0 && streakDays < 3650) {
        streakDays += 1
        cursorKey = shiftDateKey(cursorKey, -1)
    }

    val bookRankings = bookMap.values.sortedWith(
        compareByDescending<BookReadingRank> { it.totalDurationSec }.thenByDescending { it.lastReadAt },
    )

    return ReadingStatsSnapshot(
        todayDurationSec = todayDurationSec,
        weekDurationSec = weekDurationSec,
        totalDurationSec = totalDurationSec,
        streakDays = streakDays,
        last7Days = last7Days,
        bookRankings = bookRankings,
    )
}

/**
 * Pure active reading timer with idle timeout (default 3 min), background pause,
 * `<5s` micro-session discard, midnight rollover, and stable sessionId periodic flush.
 * Holding this tracker in memory avoids UI recomposition on reader hot paths.
 */
class ReadingTimerTracker(
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val dateKeyProvider: (Long) -> String = ::epochMsToLocalDateKey,
    private val idleTimeoutMs: Long = 180_000L,
    private val flushIntervalMs: Long = 60_000L,
    private val minRecordSec: Int = 5,
    private val onFlush: (ReadingSessionRecord) -> Unit = {},
) {
    private var activeBookId: String? = null
    private var activeBookFingerprint: String = ""
    private var activeBookTitle: String = ""
    private var activeDeviceId: String = "android-default"
    private var sessionId: String = ""
    private var dateKey: String = ""
    private var startedAt: Long = 0L
    private var lastTickMs: Long = 0L
    private var lastInteractionMs: Long = 0L
    private var lastFlushMs: Long = 0L
    private var accumulatedActiveMs: Long = 0L
    private var isBackgrounded: Boolean = false
    private var sessionCounter: Int = 0

    @Synchronized
    fun startSession(
        bookId: String,
        bookFingerprint: String,
        bookTitle: String,
        deviceId: String,
    ) {
        if (activeBookId == bookId && activeBookId != null) {
            activeBookFingerprint = bookFingerprint
            activeBookTitle = bookTitle
            if (deviceId.isNotBlank()) activeDeviceId = deviceId
            onUserInteraction()
            return
        }
        if (activeBookId != null) {
            stopAndFlush()
        }
        val now = clockMs()
        initNewSession(bookId, bookFingerprint, bookTitle, deviceId.ifBlank { "android-default" }, now)
    }

    private fun initNewSession(
        bookId: String,
        bookFingerprint: String,
        bookTitle: String,
        deviceId: String,
        now: Long,
    ) {
        sessionCounter += 1
        activeBookId = bookId
        activeBookFingerprint = bookFingerprint
        activeBookTitle = bookTitle
        activeDeviceId = deviceId
        dateKey = dateKeyProvider(now)
        sessionId = "rs-${deviceId}-${now}-${sessionCounter}"
        startedAt = now
        lastTickMs = now
        lastInteractionMs = now
        lastFlushMs = now
        accumulatedActiveMs = 0L
        isBackgrounded = false
    }

    @Synchronized
    fun isBackgroundedNow(): Boolean = isBackgrounded

    @Synchronized
    fun onUserInteraction() {
        if (activeBookId == null || isBackgrounded) return
        val now = clockMs()
        advanceClock(now)
        lastInteractionMs = now
    }

    @Synchronized
    fun onBackground() {
        if (activeBookId == null || isBackgrounded) return
        val now = clockMs()
        advanceClock(now)
        isBackgrounded = true
        flushIfNeeded(force = true)
    }

    @Synchronized
    fun onForeground() {
        if (activeBookId == null) return
        val now = clockMs()
        val newDateKey = dateKeyProvider(now)
        if (newDateKey != dateKey) {
            flushCurrentRecord(now)
            val bid = activeBookId ?: return
            initNewSession(bid, activeBookFingerprint, activeBookTitle, activeDeviceId, now)
            return
        }
        lastTickMs = now
        lastInteractionMs = now
        isBackgrounded = false
    }

    @Synchronized
    fun flushIfNeeded(force: Boolean = false): ReadingSessionRecord? {
        if (activeBookId == null) return null
        val now = clockMs()
        advanceClock(now)
        val currentDateKey = dateKeyProvider(now)
        if (currentDateKey != dateKey) {
            val rolled = flushCurrentRecord(now)
            val bid = activeBookId ?: return rolled
            initNewSession(bid, activeBookFingerprint, activeBookTitle, activeDeviceId, now)
            return rolled
        }
        if (!force && (now - lastFlushMs) < flushIntervalMs) {
            return null
        }
        return flushCurrentRecord(now)
    }

    @Synchronized
    fun stopAndFlush(): ReadingSessionRecord? {
        if (activeBookId == null) return null
        val now = clockMs()
        advanceClock(now)
        val emitted = flushCurrentRecord(now)
        activeBookId = null
        accumulatedActiveMs = 0L
        isBackgrounded = false
        return emitted
    }

    @Synchronized
    fun currentActiveSeconds(): Int {
        if (activeBookId == null) return 0
        advanceClock(clockMs())
        return (accumulatedActiveMs / 1000L).toInt()
    }

    private fun advanceClock(now: Long) {
        if (isBackgrounded || now <= lastTickMs) {
            lastTickMs = max(lastTickMs, now)
            return
        }
        val idleCutoff = lastInteractionMs + idleTimeoutMs
        val effectiveEnd = min(now, idleCutoff)
        if (effectiveEnd > lastTickMs) {
            accumulatedActiveMs += (effectiveEnd - lastTickMs)
        }
        lastTickMs = now
    }

    private fun flushCurrentRecord(now: Long): ReadingSessionRecord? {
        val bid = activeBookId ?: return null
        val durationSec = (accumulatedActiveMs / 1000L).toInt()
        lastFlushMs = now
        if (durationSec < minRecordSec) {
            return null
        }
        val record = ReadingSessionRecord(
            sessionId = sessionId,
            bookId = bid,
            bookFingerprint = activeBookFingerprint,
            bookTitle = activeBookTitle.ifBlank { "未命名书籍" },
            dateKey = dateKey,
            durationSec = durationSec,
            startedAt = startedAt,
            endedAt = max(startedAt, now),
            deviceId = activeDeviceId,
        )
        onFlush(record)
        return record
    }
}

@Serializable
data class BookGroupsSyncPayload(
    val schemaVersion: Int = 1,
    val updatedAt: Long = 0L,
    val groups: List<BookGroupRecord> = emptyList(),
)

@Serializable
data class ReplaceRulesSyncPayload(
    val schemaVersion: Int = 1,
    val updatedAt: Long = 0L,
    val rules: List<ReplaceRuleRecord> = emptyList(),
)

data class AllNotesBookGroup(
    val bookId: String,
    val bookTitle: String,
    val bookAuthor: String,
    val latestUpdatedAt: Long,
    val notes: List<HighlightNoteRecord>,
)

/**
 * Aggregates active highlights/notes across books, filtering by optional color and keyword
 * (matching quote, user note, chapter title, or book title), and sorts groups by latest note time.
 */
fun groupAndFilterAllNotes(
    notes: List<HighlightNoteRecord>,
    books: List<Book>,
    filterColor: String? = null,
    keyword: String = "",
): List<AllNotesBookGroup> {
    val bookById = books.associateBy { it.bookId }
    val normalizedColor = filterColor?.trim()?.lowercase()?.takeIf { it.isNotEmpty() && it != "all" }
    val kw = keyword.trim().lowercase()

    val grouped = LinkedHashMap<String, MutableList<HighlightNoteRecord>>()
    for (note in notes) {
        if (note.deleted) continue
        if (normalizedColor != null) {
            val noteColor = AnnotationColor.fromWireValue(note.color).wireValue.lowercase()
            if (noteColor != normalizedColor) continue
        }
        val book = bookById[note.bookId]
        val bookTitle = book?.title?.takeIf { it.isNotBlank() } ?: "已移除书籍"
        if (kw.isNotEmpty()) {
            val matched = note.quoteText.lowercase().contains(kw) ||
                note.noteText.lowercase().contains(kw) ||
                note.chapterTitle.lowercase().contains(kw) ||
                bookTitle.lowercase().contains(kw)
            if (!matched) continue
        }
        grouped.getOrPut(note.bookId) { mutableListOf() }.add(note)
    }

    val result = ArrayList<AllNotesBookGroup>(grouped.size)
    for ((bookId, list) in grouped) {
        val sortedNotes = list.sortedWith(
            compareByDescending<HighlightNoteRecord> { it.updatedAt }
                .thenBy { it.chapterIndex }
                .thenBy { it.startCharOffset },
        )
        val book = bookById[bookId]
        val latestAt = sortedNotes.maxOfOrNull { it.updatedAt } ?: 0L
        result.add(
            AllNotesBookGroup(
                bookId = bookId,
                bookTitle = book?.title?.takeIf { it.isNotBlank() } ?: "已移除书籍",
                bookAuthor = book?.author.orEmpty(),
                latestUpdatedAt = latestAt,
                notes = sortedNotes,
            ),
        )
    }
    return result.sortedWith(
        compareByDescending<AllNotesBookGroup> { it.latestUpdatedAt }
            .thenBy { it.bookTitle },
    )
}
