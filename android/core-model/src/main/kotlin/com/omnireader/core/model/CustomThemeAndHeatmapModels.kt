package com.omnireader.core.model

import kotlinx.serialization.Serializable
import java.util.Calendar
import java.util.TimeZone
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.round

const val CUSTOM_THEME_PREFIX = "custom:"

private val VALID_BUILTIN_THEME_WIRES = setOf("light", "sepia", "green", "dark")
private val CUSTOM_THEME_WIRE_REGEX = Regex("^custom:[a-zA-Z0-9_-]{1,64}$")
private val HEX_6_REGEX = Regex("^#([0-9A-Fa-f]{6})$")
private val DATE_KEY_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")

private val URL_OR_EMAIL_REGEX = Regex(
    "(?:https?://|www\\.)\\S+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}",
    setOf(RegexOption.IGNORE_CASE),
)
private val BRACKETED_NOTE_REGEX = Regex(
    "[（(\\[【]\\s*(?:PS|P\\.S\\.|注|作者有话说|作者说|题外话)\\s*[:：]?[^）)\\]】]*[）)\\]】]",
    setOf(RegexOption.IGNORE_CASE),
)
private val SYMBOL_ONLY_LINE_REGEX = Regex(
    "^[\\s\\-_=*~·•—–+=#@\$%^&|\\\\/.,:;!?<>《》「」『』【】()\\[\\]{}…]+$",
)

@Serializable
data class CustomThemeRecord(
    val themeId: String,
    val name: String,
    val backgroundHex: String,
    val textHex: String,
    val secondaryTextHex: String,
    val accentHex: String,
    val isDark: Boolean = false,
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
    val deleted: Boolean = false,
)

@Serializable
data class TtsVoiceOption(
    val voiceId: String,
    val displayName: String,
    val locale: String = "",
    val quality: Int = 300,
    val isNetworkRequired: Boolean = false,
)

@Serializable
data class TtsSkipRuleConfig(
    val skipBracketedNotes: Boolean = true,
    val skipUrlsAndEmails: Boolean = true,
    val skipSymbolOnlyLines: Boolean = true,
    val customSkipPatterns: List<String> = emptyList(),
)

@Serializable
data class ReadingHeatmapCell(
    val dateKey: String,
    val durationSec: Int,
    val level: Int,
    val bookCount: Int,
)

@Serializable
data class ReadingHeatmapSummary(
    val totalActiveDays: Int,
    val longestStreakDays: Int,
    val currentStreakDays: Int,
    val totalDurationSec: Int,
    val cells: List<ReadingHeatmapCell>,
)

data class DayBookReadingItem(
    val bookId: String,
    val bookTitle: String,
    val durationSec: Int,
)

interface CustomThemeDao {
    suspend fun listAll(): List<CustomThemeRecord>
    suspend fun listActive(): List<CustomThemeRecord>
    suspend fun getById(themeId: String): CustomThemeRecord?
    suspend fun upsert(record: CustomThemeRecord)
    suspend fun upsertAll(records: List<CustomThemeRecord>)
    suspend fun softDelete(themeId: String, updatedAt: Long)
}

fun isValidThemeWire(raw: String?): Boolean {
    if (raw.isNullOrBlank()) return false
    return raw in VALID_BUILTIN_THEME_WIRES || CUSTOM_THEME_WIRE_REGEX.matches(raw)
}

fun extractCustomThemeId(themeWire: String?): String? {
    if (themeWire == null || !CUSTOM_THEME_WIRE_REGEX.matches(themeWire)) return null
    return themeWire.removePrefix(CUSTOM_THEME_PREFIX)
}

fun sanitizeThemeWire(raw: String?): String =
    raw?.takeIf { isValidThemeWire(it) } ?: "sepia"

fun isValidHex6(hex: String?): Boolean =
    !hex.isNullOrBlank() && HEX_6_REGEX.matches(hex.trim())

fun normalizeHex6(raw: String, fallback: String): String {
    val trimmed = raw.trim()
    val withHash = if (trimmed.startsWith("#")) trimmed else "#$trimmed"
    return if (HEX_6_REGEX.matches(withHash)) withHash.uppercase() else fallback
}

fun resolveActiveCustomTheme(
    themeWire: String?,
    customThemes: List<CustomThemeRecord>,
): CustomThemeRecord? {
    val id = extractCustomThemeId(themeWire) ?: return null
    return customThemes.firstOrNull { !it.deleted && it.themeId == id }
}

private fun relativeLuminance(r: Int, g: Int, b: Int): Double {
    fun channel(c: Int): Double {
        val s = c / 255.0
        return if (s <= 0.03928) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
    }
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
}

/**
 * WCAG 2.1 contrast ratio `(L1 + 0.05) / (L2 + 0.05)` rounded to 2 decimal places.
 */
fun computeContrastRatio(fgHex: String, bgHex: String): Double {
    val fgMatch = HEX_6_REGEX.matchEntire(fgHex.trim()) ?: return 1.0
    val bgMatch = HEX_6_REGEX.matchEntire(bgHex.trim()) ?: return 1.0
    val fgVal = fgMatch.groupValues[1].toInt(16)
    val bgVal = bgMatch.groupValues[1].toInt(16)
    val l1 = relativeLuminance((fgVal shr 16) and 0xFF, (fgVal shr 8) and 0xFF, fgVal and 0xFF)
    val l2 = relativeLuminance((bgVal shr 16) and 0xFF, (bgVal shr 8) and 0xFF, bgVal and 0xFF)
    val lighter = max(l1, l2)
    val darker = min(l1, l2)
    return round(((lighter + 0.05) / (darker + 0.05)) * 100.0) / 100.0
}

/**
 * Filters narration text for TTS playback without altering visual reading content.
 */
fun applyTtsSkipRules(text: String, config: TtsSkipRuleConfig = TtsSkipRuleConfig()): String {
    if (text.isEmpty()) return ""
    var working = text
    if (config.skipUrlsAndEmails) {
        working = URL_OR_EMAIL_REGEX.replace(working, "")
    }
    if (config.skipBracketedNotes) {
        working = BRACKETED_NOTE_REGEX.replace(working, "")
    }
    for (pat in config.customSkipPatterns) {
        if (pat.isEmpty()) continue
        runCatching {
            val re = Regex(pat, setOf(RegexOption.MULTILINE))
            working = re.replace(working, "")
        }
    }
    val lines = working.replace("\r\n", "\n").split("\n")
    val kept = ArrayList<String>(lines.size)
    val multiSpace = Regex("[ \\t]{2,}")
    for (rawLine in lines) {
        val collapsed = multiSpace.replace(rawLine, " ").trim()
        if (collapsed.isEmpty()) continue
        if (config.skipSymbolOnlyLines && SYMBOL_ONLY_LINE_REGEX.matches(collapsed)) continue
        kept.add(collapsed)
    }
    return kept.joinToString("\n")
}

fun classifyHeatmapLevel(durationSec: Int): Int {
    val safe = durationSec.coerceAtLeast(0)
    if (safe <= 0) return 0
    val mins = safe / 60
    return when {
        mins >= 60 -> 4
        mins >= 30 -> 3
        mins >= 15 -> 2
        else -> 1
    }
}

private fun shiftDateKeyUtc(dateKey: String, deltaDays: Int): String {
    val m = DATE_KEY_REGEX.matchEntire(dateKey.trim()) ?: return dateKey
    val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
    cal.clear()
    cal.set(m.groupValues[1].toInt(), m.groupValues[2].toInt() - 1, m.groupValues[3].toInt())
    cal.add(Calendar.DAY_OF_MONTH, deltaDays)
    val y = cal.get(Calendar.YEAR)
    val mo = cal.get(Calendar.MONTH) + 1
    val d = cal.get(Calendar.DAY_OF_MONTH)
    return "%04d-%02d-%02d".format(y, mo, d)
}

fun buildReadingHeatmap(
    sessions: List<ReadingSessionRecord>,
    endDateKey: String,
    daysCount: Int = 84,
): ReadingHeatmapSummary {
    val safeDays = daysCount.coerceIn(1, 366)
    val durationByDate = HashMap<String, Int>()
    val booksByDate = HashMap<String, MutableSet<String>>()
    for (s in sessions) {
        if (s.dateKey.isBlank() || s.durationSec <= 0) continue
        durationByDate[s.dateKey] = (durationByDate[s.dateKey] ?: 0) + s.durationSec
        if (s.bookId.isNotBlank()) {
            booksByDate.getOrPut(s.dateKey) { HashSet() }.add(s.bookId)
        }
    }

    val cells = ArrayList<ReadingHeatmapCell>(safeDays)
    var totalActiveDays = 0
    var totalDurationSec = 0
    var longestStreakDays = 0
    var runningStreak = 0

    for (i in (safeDays - 1) downTo 0) {
        val dk = shiftDateKeyUtc(endDateKey, -i)
        val sec = durationByDate[dk] ?: 0
        val bookCount = booksByDate[dk]?.size ?: 0
        cells.add(
            ReadingHeatmapCell(
                dateKey = dk,
                durationSec = sec,
                level = classifyHeatmapLevel(sec),
                bookCount = bookCount,
            ),
        )
        if (sec > 0) {
            totalActiveDays += 1
            totalDurationSec += sec
            runningStreak += 1
            if (runningStreak > longestStreakDays) {
                longestStreakDays = runningStreak
            }
        } else {
            runningStreak = 0
        }
    }

    var currentStreakDays = 0
    for (i in cells.lastIndex downTo 0) {
        if (cells[i].durationSec > 0) {
            currentStreakDays += 1
        } else {
            break
        }
    }

    return ReadingHeatmapSummary(
        totalActiveDays = totalActiveDays,
        longestStreakDays = longestStreakDays,
        currentStreakDays = currentStreakDays,
        totalDurationSec = totalDurationSec,
        cells = cells,
    )
}

fun buildMonthlyReadingHeatmap(
    sessions: List<ReadingSessionRecord>,
    year: Int,
    month1To12: Int,
): ReadingHeatmapSummary {
    val safeMonth = month1To12.coerceIn(1, 12)
    val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
    cal.clear()
    cal.set(year, safeMonth - 1, 1)
    val daysInMonth = cal.getActualMaximum(Calendar.DAY_OF_MONTH)
    val endDateKey = "%04d-%02d-%02d".format(year, safeMonth, daysInMonth)
    return buildReadingHeatmap(sessions, endDateKey, daysInMonth)
}

fun listBooksForDate(
    sessions: List<ReadingSessionRecord>,
    dateKey: String,
): List<DayBookReadingItem> {
    if (dateKey.isBlank()) return emptyList()
    val canonicalLookup = buildSessionBookCanonicalLookup(sessions)
    val durationMap = LinkedHashMap<String, Int>()
    val bookIdMap = LinkedHashMap<String, String>()
    val titleMap = LinkedHashMap<String, String>()
    for (s in sessions) {
        if (s.dateKey != dateKey || s.durationSec <= 0) continue
        val key = resolveCanonicalSessionBookKey(s, canonicalLookup)
        if (key.isBlank()) continue
        durationMap[key] = (durationMap[key] ?: 0) + s.durationSec
        if (s.bookId.isNotBlank()) {
            bookIdMap[key] = s.bookId
        }
        if (s.bookTitle.isNotBlank()) {
            titleMap[key] = s.bookTitle
        }
    }
    return durationMap.entries
        .map { (k, sec) ->
            DayBookReadingItem(
                bookId = bookIdMap[k] ?: k,
                bookTitle = titleMap[k] ?: k,
                durationSec = sec,
            )
        }
        .sortedByDescending { it.durationSec }
}

fun mergeCustomThemes(
    local: List<CustomThemeRecord>,
    remote: List<CustomThemeRecord>,
): List<CustomThemeRecord> {
    val byId = LinkedHashMap<String, CustomThemeRecord>()
    fun upsert(item: CustomThemeRecord) {
        if (item.themeId.isBlank()) return
        val existing = byId[item.themeId]
        if (existing == null || item.updatedAt > existing.updatedAt ||
            (item.updatedAt == existing.updatedAt && item.deleted && !existing.deleted)
        ) {
            byId[item.themeId] = item
        }
    }
    local.forEach(::upsert)
    remote.forEach(::upsert)
    return byId.values.sortedWith(compareBy<CustomThemeRecord>({ it.createdAt }, { it.themeId }))
}
