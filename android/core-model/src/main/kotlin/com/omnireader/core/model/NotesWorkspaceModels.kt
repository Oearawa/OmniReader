package com.omnireader.core.model

import kotlinx.serialization.Serializable

/**
 * Filter mode for separating highlights with attached thoughts from pure highlights.
 */
enum class NotesKindFilter(val wireValue: String, val label: String) {
    ALL("all", "全部"),
    THOUGHTS("thoughts", "想法"),
    HIGHLIGHTS_ONLY("highlights", "仅划线"),
}

/**
 * Sort order for notes workspace book groups and individual note entries.
 */
enum class NotesSortOrder(val wireValue: String, val label: String) {
    RECENT("recent", "最近更新"),
    CHAPTER("chapter", "章节顺序"),
    BOOK_COUNT("book_count", "笔记最多"),
}

/**
 * Enriched per-book notes group used by the redesigned Settings → Notes workspace.
 */
data class NotesBookWorkspaceGroup(
    val bookId: String,
    val bookTitle: String,
    val bookAuthor: String,
    val latestUpdatedAt: Long,
    val totalCount: Int,
    val thoughtCount: Int,
    val highlightOnlyCount: Int,
    val colorCounts: Map<String, Int>,
    val notes: List<HighlightNoteRecord>,
)

@Serializable
data class DailyNoteBar(
    val dateKey: String,
    val label: String,
    val count: Int,
)

@Serializable
data class NoteColorDistributionItem(
    val color: String,
    val label: String,
    val count: Int,
    val ratio: Double,
)

@Serializable
data class BookNotesRank(
    val bookId: String,
    val bookTitle: String,
    val bookAuthor: String,
    val totalCount: Int,
    val thoughtCount: Int,
    val latestUpdatedAt: Long,
)

@Serializable
data class NotesStatsSnapshot(
    val totalNotesCount: Int = 0,
    val thoughtsCount: Int = 0,
    val highlightOnlyCount: Int = 0,
    val annotatedBooksCount: Int = 0,
    val todayNotesCount: Int = 0,
    val weekNotesCount: Int = 0,
    val last7Days: List<DailyNoteBar> = emptyList(),
    val colorDistribution: List<NoteColorDistributionItem> = emptyList(),
    val topBooks: List<BookNotesRank> = emptyList(),
)

data class NoteTagSummary(
    val tag: String,
    val count: Int,
)

data class DailyReviewCandidate(
    val note: HighlightNoteRecord,
    val bookTitle: String,
    val bookAuthor: String,
)

fun collectAvailableNoteTags(notes: List<HighlightNoteRecord>): List<NoteTagSummary> {
    val counts = LinkedHashMap<String, Int>()
    for (n in notes) {
        if (n.deleted) continue
        for (tag in normalizeHighlightTags(n.tags)) {
            counts[tag] = (counts[tag] ?: 0) + 1
        }
    }
    return counts.entries
        .map { NoteTagSummary(it.key, it.value) }
        .sortedWith(compareByDescending<NoteTagSummary> { it.count }.thenBy { it.tag })
}

/**
 * Builds a deterministic daily review pool (Readwise-style) rotated by [todayDateKey].
 * Prioritizes notes with thoughts or tags, then includes pure highlights.
 */
fun pickDailyReviewCandidates(
    notes: List<HighlightNoteRecord>,
    books: List<Book>,
    todayDateKey: String = epochMsToLocalDateKey(System.currentTimeMillis()),
): List<DailyReviewCandidate> {
    val active = notes.filter { !it.deleted && it.quoteText.isNotBlank() }
    if (active.isEmpty()) return emptyList()
    val bookById = books.associateBy { it.bookId }
    val prioritized = active.sortedWith(
        compareByDescending<HighlightNoteRecord> { it.noteText.isNotBlank() }
            .thenByDescending { it.tags.isNotEmpty() }
            .thenByDescending { it.updatedAt }
            .thenBy { it.id },
    )
    var hash = 17
    for (ch in todayDateKey) {
        hash = hash * 31 + ch.code
    }
    val shift = (hash and 0x7fffffff) % prioritized.size
    val rotated = ArrayList<DailyReviewCandidate>(prioritized.size)
    for (i in prioritized.indices) {
        val n = prioritized[(i + shift) % prioritized.size]
        val b = bookById[n.bookId]
        rotated.add(
            DailyReviewCandidate(
                note = n,
                bookTitle = b?.title?.takeIf { it.isNotBlank() } ?: "已移除书籍",
                bookAuthor = b?.author.orEmpty(),
            ),
        )
    }
    return rotated
}

/**
 * Filters and groups active highlights/notes for the Settings → Notes workspace,
 * supporting color filter, kind filter (thoughts vs highlights only), tag filter,
 * keyword search, optional per-book scoping, and sorting.
 */
fun filterAndGroupNotesForWorkspace(
    notes: List<HighlightNoteRecord>,
    books: List<Book>,
    filterColor: String = "all",
    kindFilter: NotesKindFilter = NotesKindFilter.ALL,
    sortOrder: NotesSortOrder = NotesSortOrder.RECENT,
    keyword: String = "",
    bookIdFilter: String? = null,
    tagFilter: String? = null,
): List<NotesBookWorkspaceGroup> {
    val bookById = books.associateBy { it.bookId }
    val normalizedColor = filterColor.trim().lowercase().takeIf { it.isNotEmpty() && it != "all" }
    val kw = keyword.trim().lowercase()
    val scopedBookId = bookIdFilter?.takeIf { it.isNotBlank() }
    val normalizedTag = tagFilter?.trim()?.removePrefix("#")?.takeIf { it.isNotEmpty() }

    val grouped = LinkedHashMap<String, MutableList<HighlightNoteRecord>>()
    for (note in notes) {
        if (note.deleted) continue
        if (scopedBookId != null && note.bookId != scopedBookId) continue
        val hasThought = note.noteText.isNotBlank()
        when (kindFilter) {
            NotesKindFilter.THOUGHTS -> if (!hasThought) continue
            NotesKindFilter.HIGHLIGHTS_ONLY -> if (hasThought) continue
            NotesKindFilter.ALL -> Unit
        }
        val noteColor = AnnotationColor.fromWireValue(note.color).wireValue.lowercase()
        if (normalizedColor != null && noteColor != normalizedColor) continue
        if (normalizedTag != null && !normalizeHighlightTags(note.tags).contains(normalizedTag)) continue
        val book = bookById[note.bookId]
        val bookTitle = book?.title?.takeIf { it.isNotBlank() } ?: "已移除书籍"
        val bookAuthor = book?.author.orEmpty()
        if (kw.isNotEmpty()) {
            val matched = note.quoteText.lowercase().contains(kw) ||
                note.noteText.lowercase().contains(kw) ||
                note.chapterTitle.lowercase().contains(kw) ||
                bookTitle.lowercase().contains(kw) ||
                bookAuthor.lowercase().contains(kw) ||
                note.tags.any { it.lowercase().contains(kw) }
            if (!matched) continue
        }
        grouped.getOrPut(note.bookId) { mutableListOf() }.add(note)
    }

    val result = ArrayList<NotesBookWorkspaceGroup>(grouped.size)
    for ((bid, list) in grouped) {
        val sortedNotes = when (sortOrder) {
            NotesSortOrder.CHAPTER -> list.sortedWith(
                compareBy<HighlightNoteRecord>({ it.chapterIndex }, { it.startCharOffset }, { it.createdAt }),
            )
            NotesSortOrder.RECENT, NotesSortOrder.BOOK_COUNT -> list.sortedWith(
                compareByDescending<HighlightNoteRecord> { it.updatedAt }
                    .thenBy { it.chapterIndex }
                    .thenBy { it.startCharOffset },
            )
        }
        var thoughtCount = 0
        val colorCounts = linkedMapOf<String, Int>()
        for (ac in AnnotationColor.entries) {
            colorCounts[ac.wireValue] = 0
        }
        var latestAt = 0L
        for (n in sortedNotes) {
            if (n.noteText.isNotBlank()) thoughtCount += 1
            val cKey = AnnotationColor.fromWireValue(n.color).wireValue
            colorCounts[cKey] = (colorCounts[cKey] ?: 0) + 1
            if (n.updatedAt > latestAt) latestAt = n.updatedAt
        }
        val book = bookById[bid]
        result.add(
            NotesBookWorkspaceGroup(
                bookId = bid,
                bookTitle = book?.title?.takeIf { it.isNotBlank() } ?: "已移除书籍",
                bookAuthor = book?.author.orEmpty(),
                latestUpdatedAt = latestAt,
                totalCount = sortedNotes.size,
                thoughtCount = thoughtCount,
                highlightOnlyCount = sortedNotes.size - thoughtCount,
                colorCounts = colorCounts,
                notes = sortedNotes,
            ),
        )
    }

    return when (sortOrder) {
        NotesSortOrder.BOOK_COUNT -> result.sortedWith(
            compareByDescending<NotesBookWorkspaceGroup> { it.totalCount }
                .thenByDescending { it.latestUpdatedAt }
                .thenBy { it.bookTitle },
        )
        NotesSortOrder.CHAPTER -> result.sortedWith(
            compareBy<NotesBookWorkspaceGroup> { it.bookTitle }
                .thenByDescending { it.latestUpdatedAt },
        )
        NotesSortOrder.RECENT -> result.sortedWith(
            compareByDescending<NotesBookWorkspaceGroup> { it.latestUpdatedAt }
                .thenBy { it.bookTitle },
        )
    }
}

/**
 * Computes note statistics snapshot (totals, thought split, 7-day trend, 4-color distribution,
 * and top annotated books) from active [HighlightNoteRecord] items.
 */
fun computeNotesStatsSnapshot(
    notes: List<HighlightNoteRecord>,
    books: List<Book>,
    todayDateKey: String = epochMsToLocalDateKey(System.currentTimeMillis()),
): NotesStatsSnapshot {
    val bookById = books.associateBy { it.bookId }
    val active = notes.filter { !it.deleted }
    if (active.isEmpty()) {
        val emptyDays = (-6..0).map { offset ->
            val dk = shiftDateKey(todayDateKey, offset)
            val label = if (dk.length >= 10) dk.substring(5) else dk
            DailyNoteBar(dateKey = dk, label = label, count = 0)
        }
        val emptyColors = AnnotationColor.entries.map { ac ->
            NoteColorDistributionItem(color = ac.wireValue, label = ac.label, count = 0, ratio = 0.0)
        }
        return NotesStatsSnapshot(
            last7Days = emptyDays,
            colorDistribution = emptyColors,
        )
    }

    var thoughtsCount = 0
    val dailyMap = linkedMapOf<String, Int>()
    val colorMap = linkedMapOf<String, Int>()
    for (ac in AnnotationColor.entries) {
        colorMap[ac.wireValue] = 0
    }
    val bookAgg = linkedMapOf<String, MutableList<HighlightNoteRecord>>()

    for (n in active) {
        if (n.noteText.isNotBlank()) thoughtsCount += 1
        val cKey = AnnotationColor.fromWireValue(n.color).wireValue
        colorMap[cKey] = (colorMap[cKey] ?: 0) + 1
        val ts = if (n.updatedAt > 0L) n.updatedAt else n.createdAt
        if (ts > 0L) {
            val dk = epochMsToLocalDateKey(ts)
            dailyMap[dk] = (dailyMap[dk] ?: 0) + 1
        }
        bookAgg.getOrPut(n.bookId) { mutableListOf() }.add(n)
    }

    val total = active.size
    val todayNotesCount = dailyMap[todayDateKey] ?: 0
    var weekNotesCount = 0
    val last7Days = mutableListOf<DailyNoteBar>()
    for (offset in -6..0) {
        val dk = shiftDateKey(todayDateKey, offset)
        val c = dailyMap[dk] ?: 0
        weekNotesCount += c
        val label = if (dk.length >= 10) dk.substring(5) else dk
        last7Days.add(DailyNoteBar(dateKey = dk, label = label, count = c))
    }

    val colorDistribution = AnnotationColor.entries.map { ac ->
        val c = colorMap[ac.wireValue] ?: 0
        NoteColorDistributionItem(
            color = ac.wireValue,
            label = ac.label,
            count = c,
            ratio = c.toDouble() / total.toDouble(),
        )
    }

    val topBooks = bookAgg.entries.map { (bid, list) ->
        val book = bookById[bid]
        val thoughts = list.count { it.noteText.isNotBlank() }
        val latestAt = list.maxOfOrNull { if (it.updatedAt > 0L) it.updatedAt else it.createdAt } ?: 0L
        BookNotesRank(
            bookId = bid,
            bookTitle = book?.title?.takeIf { it.isNotBlank() } ?: "已移除书籍",
            bookAuthor = book?.author.orEmpty(),
            totalCount = list.size,
            thoughtCount = thoughts,
            latestUpdatedAt = latestAt,
        )
    }.sortedWith(
        compareByDescending<BookNotesRank> { it.totalCount }
            .thenByDescending { it.latestUpdatedAt }
            .thenBy { it.bookTitle },
    )

    return NotesStatsSnapshot(
        totalNotesCount = total,
        thoughtsCount = thoughtsCount,
        highlightOnlyCount = total - thoughtsCount,
        annotatedBooksCount = bookAgg.size,
        todayNotesCount = todayNotesCount,
        weekNotesCount = weekNotesCount,
        last7Days = last7Days,
        colorDistribution = colorDistribution,
        topBooks = topBooks,
    )
}

/**
 * Formats a single book's highlights, thoughts, and bookmarks as Obsidian/Readwise-ready
 * Markdown with optional YAML frontmatter, grouped by chapter.
 */
fun formatBookNotesExportMarkdown(
    bookTitle: String,
    bookAuthor: String = "",
    highlights: List<HighlightNoteRecord>,
    bookmarks: List<BookBookmarkRecord> = emptyList(),
    exportedDateLabel: String = epochMsToLocalDateKey(System.currentTimeMillis()),
    includeFrontmatter: Boolean = true,
): String {
    val safeTitle = bookTitle.trim().ifEmpty { "未命名书籍" }
    val safeAuthor = bookAuthor.trim()
    val activeHighlights = highlights
        .filter { !it.deleted && it.quoteText.trim().isNotEmpty() }
        .sortedWith(compareBy<HighlightNoteRecord>({ it.chapterIndex }, { it.startCharOffset }, { it.createdAt }))
    val activeBookmarks = bookmarks
        .filter { !it.deleted }
        .sortedWith(compareBy<BookBookmarkRecord>({ it.chapterIndex }, { it.charOffset }, { it.createdAt }))
    val thoughtCount = activeHighlights.count { it.noteText.isNotBlank() }

    val sb = StringBuilder()
    val allExportTags = collectAvailableNoteTags(activeHighlights).map { it.tag }
    if (includeFrontmatter) {
        val escTitle = safeTitle.replace("\"", "\\\"")
        val escAuthor = safeAuthor.replace("\"", "\\\"")
        sb.append("---\n")
        sb.append("title: \"").append(escTitle).append("\"\n")
        if (safeAuthor.isNotEmpty()) {
            sb.append("author: \"").append(escAuthor).append("\"\n")
        }
        sb.append("exported: ").append(exportedDateLabel).append('\n')
        sb.append("highlights: ").append(activeHighlights.size).append('\n')
        sb.append("thoughts: ").append(thoughtCount).append('\n')
        sb.append("bookmarks: ").append(activeBookmarks.size).append('\n')
        if (allExportTags.isNotEmpty()) {
            sb.append("tags: [").append(allExportTags.joinToString(", ")).append("]\n")
        }
        sb.append("---\n\n")
    }

    sb.append("# 《").append(safeTitle).append("》")
    if (safeAuthor.isNotEmpty()) {
        sb.append(" · ").append(safeAuthor)
    }
    sb.append("\n")

    if (activeHighlights.isEmpty() && activeBookmarks.isEmpty()) {
        sb.append("\n暂无划线或笔记。\n")
        return sb.toString()
    }

    var lastChapterKey: String? = null
    for (hl in activeHighlights) {
        val chTitle = hl.chapterTitle.trim().ifEmpty { "第 ${hl.chapterIndex + 1} 章" }
        val chKey = "${hl.chapterIndex}::$chTitle"
        if (chKey != lastChapterKey) {
            sb.append("\n## ").append(chTitle).append('\n')
            lastChapterKey = chKey
        }
        val colorLabel = AnnotationColor.fromWireValue(hl.color).label
        val styleEnum = HighlightStyle.fromWireValue(hl.style)
        val hlTags = normalizeHighlightTags(hl.tags)
        val quoteClean = hl.quoteText.trim().replace("\r\n", "\n").replace("\n", "\n> ")
        sb.append("\n> ").append(quoteClean).append('\n')
        val noteClean = hl.noteText.trim()
        if (noteClean.isNotEmpty()) {
            sb.append(">\n> **想法**：").append(noteClean.replace("\r\n", "\n").replace("\n", " ")).append('\n')
        }
        val metaLabel = if (styleEnum == HighlightStyle.MARKER) colorLabel else "$colorLabel · ${styleEnum.label}"
        val tagSuffix = if (hlTags.isEmpty()) "" else " " + hlTags.joinToString(" ") { "#$it" }
        sb.append("\n_").append(metaLabel).append("_").append(tagSuffix).append('\n')
    }

    if (activeBookmarks.isNotEmpty()) {
        sb.append("\n## 书签\n")
        for (bm in activeBookmarks) {
            val chTitle = bm.chapterTitle.trim().ifEmpty { "第 ${bm.chapterIndex + 1} 章" }
            val excerpt = bm.excerpt.trim().replace(Regex("[\r\n]+"), " ").ifEmpty { "（书签位置）" }
            sb.append("\n- **[").append(chTitle).append("]** ").append(excerpt).append('\n')
        }
    }
    return sb.toString().trimEnd() + "\n"
}
