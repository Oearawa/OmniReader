package com.omnireader.core.model

import kotlinx.serialization.Serializable
import kotlin.math.round

@Serializable
data class FeatureModuleConfig(
    val ttsEnabled: Boolean = true,
    val syncAndBackupEnabled: Boolean = true,
    val transferAndOpdsEnabled: Boolean = true,
    val statsAndCustomStylingEnabled: Boolean = true,
)

@Serializable
data class ReaderSettings(
    val schemaVersion: Int = 1,
    val theme: String = "sepia",
    val fontSizeSp: Double = 18.0,
    val lineHeightMultiplier: Double = 1.7,
    val letterSpacingEm: Double = 0.02,
    val paragraphSpacingDp: Double = 10.0,
    val pageTurnMode: String = "slide",
    val dualColumnMode: String = "auto",
    val ttsSpeechRate: Double = 1.0,
    val horizontalMarginDp: Double = 24.0,
    val paragraphSpacingEm: Double = 0.5,
    val firstLineIndent: Boolean = true,
    val fontFamily: String = "system",
    val typographyMode: String = "purified",
    val darkMode: String = "system",
    val appTheme: String = "paper",
    val keepScreenOn: Boolean = false,
    val volumeKeyTurn: Boolean = false,
    val volumeKeyInvert: Boolean = false,
    val leftTapNextPage: Boolean = false,
    val preloadChapterCount: Int = 5,
    val chineseConversionMode: String = ChineseScriptConverter.MODE_OFF,
    val tapZonePreset: String = "default",
    val nineGridTapActions: String = ReaderUxHelpers.DEFAULT_NINE_GRID_TAP_ACTIONS,
    val autoTurnIntervalSec: Int = 0,
    val featureModules: FeatureModuleConfig = FeatureModuleConfig(),
    val updatedAt: Long = 0L,
) {
    fun clamped(): ReaderSettings {
        val safeTheme = sanitizeThemeWire(theme)
        val normalizedPageTurn = if (pageTurnMode.equals("cover", ignoreCase = true)) "slide" else pageTurnMode
        val safePageTurn = if (normalizedPageTurn in VALID_PAGE_TURN_MODES) normalizedPageTurn else "slide"
        val safeDualCol = if (dualColumnMode in VALID_DUAL_COL_MODES) dualColumnMode else "auto"
        val safeFontFamily = sanitizeFontFamilyWire(fontFamily)
        val safeTypographyMode = if (typographyMode in VALID_TYPOGRAPHY_MODES) typographyMode else "purified"
        val safeDarkMode = if (darkMode in VALID_DARK_MODES) darkMode else "system"
        val safeAppTheme = if (appTheme in VALID_APP_THEMES) appTheme else "paper"
        val safeChineseMode = ChineseScriptConverter.sanitizeMode(chineseConversionMode)
        val safeTapPreset = if (tapZonePreset in VALID_TAP_ZONE_PRESETS) tapZonePreset else "default"
        val safeNineGrid = ReaderUxHelpers.sanitizeNineGridTapActions(nineGridTapActions)
        val safeAutoTurn = ReaderUxHelpers.clampAutoTurnIntervalSec(autoTurnIntervalSec)
        return ReaderSettings(
            schemaVersion = 1,
            theme = safeTheme,
            fontSizeSp = round2(fontSizeSp.coerceIn(12.0, 36.0)),
            lineHeightMultiplier = round2(lineHeightMultiplier.coerceIn(1.2, 2.4)),
            letterSpacingEm = round2(letterSpacingEm.coerceIn(0.0, 0.3)),
            paragraphSpacingDp = round2(paragraphSpacingDp.coerceIn(0.0, 32.0)),
            pageTurnMode = safePageTurn,
            dualColumnMode = safeDualCol,
            ttsSpeechRate = round2(ttsSpeechRate.coerceIn(0.5, 2.0)),
            horizontalMarginDp = round2(horizontalMarginDp.coerceIn(12.0, 40.0)),
            paragraphSpacingEm = round2(paragraphSpacingEm.coerceIn(0.2, 1.2)),
            firstLineIndent = firstLineIndent,
            fontFamily = safeFontFamily,
            typographyMode = safeTypographyMode,
            darkMode = safeDarkMode,
            appTheme = safeAppTheme,
            keepScreenOn = keepScreenOn,
            volumeKeyTurn = volumeKeyTurn,
            volumeKeyInvert = volumeKeyInvert,
            leftTapNextPage = leftTapNextPage,
            preloadChapterCount = preloadChapterCount.coerceIn(0, 20),
            chineseConversionMode = safeChineseMode,
            tapZonePreset = safeTapPreset,
            nineGridTapActions = safeNineGrid,
            autoTurnIntervalSec = safeAutoTurn,
            featureModules = featureModules,
            updatedAt = updatedAt.coerceAtLeast(0L),
        )
    }

    companion object {
        private val VALID_THEMES = setOf("light", "sepia", "green", "dark")
        private val VALID_PAGE_TURN_MODES = setOf("slide", "simulation", "scroll", "none")
        private val VALID_DUAL_COL_MODES = setOf("auto", "single", "double")
        private val VALID_TYPOGRAPHY_MODES = setOf("purified")
        private val VALID_DARK_MODES = setOf("system", "light", "dark")
        private val VALID_APP_THEMES = setOf("paper", "ivory", "sage", "mist", "sakura", "obsidian")
        private val VALID_TAP_ZONE_PRESETS = setOf("default", "left_next", "right_hand", "nine_grid")

        private fun round2(v: Double): Double = round(v * 100.0) / 100.0
    }
}

@Serializable
enum class AnnotationType {
    BOOKMARK,
    HIGHLIGHT,
}

@Serializable
enum class AnnotationColor(val wireValue: String, val label: String) {
    YELLOW("yellow", "鹅黄"),
    BLUE("blue", "海蓝"),
    GREEN("green", "青绿"),
    PINK("pink", "樱粉"),
    PURPLE("purple", "紫罗兰");

    companion object {
        fun fromWireValue(raw: String?): AnnotationColor =
            entries.firstOrNull { it.wireValue.equals(raw?.trim(), ignoreCase = true) } ?: YELLOW
    }
}

@Serializable
enum class HighlightStyle(val wireValue: String, val label: String) {
    MARKER("marker", "马克笔"),
    UNDERLINE("underline", "直线"),
    WAVE("wave", "波浪线");

    companion object {
        fun fromWireValue(raw: String?): HighlightStyle =
            entries.firstOrNull { it.wireValue.equals(raw?.trim(), ignoreCase = true) } ?: MARKER
    }
}

fun normalizeHighlightTags(raw: List<String>?): List<String> {
    if (raw.isNullOrEmpty()) return emptyList()
    val seen = LinkedHashSet<String>()
    for (item in raw) {
        val cleaned = item.trim().trimStart('#').trim()
        if (cleaned.isNotEmpty()) {
            seen.add(cleaned.take(24))
        }
        if (seen.size >= 8) break
    }
    return seen.toList()
}

@Serializable
data class BookBookmarkRecord(
    val id: String,
    val bookId: String,
    val bookFingerprint: String,
    val chapterIndex: Int,
    val chapterTitle: String,
    val charOffset: Int,
    val cfi: String? = null,
    val excerpt: String,
    val createdAt: Long,
    val updatedAt: Long,
    val deleted: Boolean = false,
    val style: String = HighlightStyle.MARKER.wireValue,
    val tags: List<String> = emptyList(),
    val contextPrefix: String = "",
    val contextSuffix: String = "",
)

@Serializable
data class HighlightNoteRecord(
    val id: String,
    val bookId: String,
    val bookFingerprint: String,
    val chapterIndex: Int,
    val chapterTitle: String,
    val startCharOffset: Int,
    val endCharOffset: Int,
    val cfiRange: String? = null,
    val quoteText: String,
    val noteText: String = "",
    val color: String = AnnotationColor.YELLOW.wireValue,
    val createdAt: Long,
    val updatedAt: Long,
    val deleted: Boolean = false,
    val style: String = HighlightStyle.MARKER.wireValue,
    val tags: List<String> = emptyList(),
    val contextPrefix: String = "",
    val contextSuffix: String = "",
)

@Serializable
data class PersistedBookRecord(
    val bookId: String,
    val sourceType: BookOriginType,
    val format: BookFormat,
    val title: String,
    val author: String,
    val localPath: String? = null,
    val isManagedCopy: Boolean = false,
    val sourceUrl: String? = null,
    val bookUrl: String? = null,
    val coverPath: String? = null,
    val totalChapters: Int = 0,
    val addedAt: Long,
    val lastOpenedAt: Long,
    val progressRatio: Double = 0.0,
    val inBookshelf: Boolean = true,
    val isPinned: Boolean = false,
    val chapterRegexOverride: String? = null,
)

@Serializable
data class PersistedProgressRecord(
    val bookId: String,
    val locatorJson: String,
    val updatedAt: Long,
    val deviceId: String = "",
    val pendingSync: Boolean = false,
)

@Serializable
data class PersistedAnnotationRecord(
    val id: String,
    val bookId: String,
    val type: AnnotationType,
    val locatorJson: String,
    val startCfi: String? = null,
    val endCfi: String? = null,
    val selectedText: String = "",
    val note: String? = null,
    val color: String = "#FDE047",
    val createdAt: Long,
)

interface BookDao {
    suspend fun getAllBooks(): List<PersistedBookRecord>
    suspend fun getBook(bookId: String): PersistedBookRecord?
    suspend fun upsertBook(record: PersistedBookRecord)
    suspend fun deleteBook(bookId: String)
}

interface ProgressDao {
    suspend fun getProgress(bookId: String): PersistedProgressRecord?
    suspend fun getAllProgress(): List<PersistedProgressRecord>
    suspend fun upsertProgress(record: PersistedProgressRecord)
    suspend fun markSynced(bookId: String)
    suspend fun deleteProgress(bookId: String)
}

interface AnnotationDao {
    suspend fun getAnnotationsForBook(bookId: String): List<PersistedAnnotationRecord>
    suspend fun upsertAnnotation(record: PersistedAnnotationRecord)
    suspend fun deleteAnnotation(id: String)
    suspend fun deleteAnnotationsForBook(bookId: String)
}

interface BookmarkDao {
    suspend fun upsert(record: BookBookmarkRecord)
    suspend fun listActiveByBookId(bookId: String): List<BookBookmarkRecord>
    suspend fun listAllByBookId(bookId: String): List<BookBookmarkRecord>
    suspend fun softDelete(id: String, updatedAt: Long)
    suspend fun deleteByBookId(bookId: String)
}

interface HighlightNoteDao {
    suspend fun upsert(record: HighlightNoteRecord)
    suspend fun listActiveByBookId(bookId: String): List<HighlightNoteRecord>
    suspend fun listAllByBookId(bookId: String): List<HighlightNoteRecord>
    suspend fun updateNoteAndColor(
        id: String,
        noteText: String,
        color: String,
        updatedAt: Long,
        style: String? = null,
        tags: List<String>? = null,
    )
    suspend fun softDelete(id: String, updatedAt: Long)
    suspend fun deleteByBookId(bookId: String)
}

fun formatAnnotationsMarkdown(
    bookTitle: String,
    highlights: List<HighlightNoteRecord>,
    bookmarks: List<BookBookmarkRecord> = emptyList(),
): String {
    val safeTitle = bookTitle.trim().ifEmpty { "未命名书籍" }
    val activeHighlights = highlights
        .filter { !it.deleted && it.quoteText.trim().isNotEmpty() }
        .sortedWith(compareBy<HighlightNoteRecord>({ it.chapterIndex }, { it.startCharOffset }, { it.createdAt }))
    val activeBookmarks = bookmarks
        .filter { !it.deleted }
        .sortedWith(compareBy<BookBookmarkRecord>({ it.chapterIndex }, { it.charOffset }, { it.createdAt }))

    val lines = mutableListOf("# $safeTitle")
    var lastChapterKey: String? = null
    for (hl in activeHighlights) {
        val chTitle = hl.chapterTitle.trim().ifEmpty { "第 ${hl.chapterIndex + 1} 章" }
        val chKey = "${hl.chapterIndex}::$chTitle"
        if (chKey != lastChapterKey) {
            lines.add("")
            lines.add("## $chTitle")
            lastChapterKey = chKey
        }
        val quoteClean = hl.quoteText.trim().replace("\r\n", "\n").replace("\n", "\n> ")
        lines.add("")
        lines.add("> $quoteClean")
        val noteClean = hl.noteText.trim()
        if (noteClean.isNotEmpty()) {
            lines.add("")
            lines.add("想法：$noteClean")
        }
    }
    if (activeBookmarks.isNotEmpty()) {
        lines.add("")
        lines.add("## 书签")
        for (bm in activeBookmarks) {
            val chTitle = bm.chapterTitle.trim().ifEmpty { "第 ${bm.chapterIndex + 1} 章" }
            val excerpt = bm.excerpt.trim().replace(Regex("[\r\n]+"), " ").ifEmpty { "（书签位置）" }
            lines.add("")
            lines.add("- **$chTitle**：$excerpt")
        }
    }
    return lines.joinToString("\n")
}

interface ReaderSettingsStore {
    suspend fun loadSettings(): ReaderSettings
    suspend fun saveSettings(settings: ReaderSettings)
}

interface BookFileCleanupHandler {
    suspend fun cleanupBookFiles(bookId: String, localPath: String?, isManagedCopy: Boolean)
}

object NoOpBookFileCleanupHandler : BookFileCleanupHandler {
    override suspend fun cleanupBookFiles(bookId: String, localPath: String?, isManagedCopy: Boolean) = Unit
}

interface LocalPersistenceStore {
    val books: BookDao
    val progress: ProgressDao
    val annotations: AnnotationDao
    val bookmarks: BookmarkDao
    val highlightNotes: HighlightNoteDao
    val readingStats: ReadingStatsDao
    val bookGroups: BookGroupDao
    val opdsCatalogs: OpdsCatalogDao
    val replaceRules: ReplaceRuleDao
    val customThemes: CustomThemeDao
    val settings: ReaderSettingsStore
}
