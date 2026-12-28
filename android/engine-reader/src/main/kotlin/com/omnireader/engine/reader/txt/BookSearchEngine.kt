package com.omnireader.engine.reader.txt

data class BookSearchHit(
    val chapterIndex: Int,
    val chapterTitle: String,
    val charOffset: Int,
    val snippet: String,
    val matchStart: Int,
    val matchLength: Int,
    val approxChapterRatio: Double,
)

data class SearchSnippet(
    val snippet: String,
    val matchStart: Int,
    val matchLength: Int,
)

data class SearchableChapterText(
    val chapterIndex: Int,
    val chapterTitle: String,
    val text: String,
)

private fun normalizeSnippetSegment(segment: String): String =
    segment.replace('\r', ' ').replace('\n', ' ').replace('\t', ' ')

fun buildSearchSnippet(
    text: String,
    matchIndex: Int,
    matchLength: Int,
    contextRadius: Int = 24,
): SearchSnippet {
    if (matchIndex < 0 || matchLength <= 0 || matchIndex >= text.length) {
        return SearchSnippet(snippet = "", matchStart = 0, matchLength = 0)
    }
    val safeEnd = (matchIndex + matchLength).coerceAtMost(text.length)
    val clipStart = (matchIndex - contextRadius).coerceAtLeast(0)
    val clipEnd = (safeEnd + contextRadius).coerceAtMost(text.length)

    val prefixRaw = normalizeSnippetSegment(text.substring(clipStart, matchIndex))
    val matchRaw = normalizeSnippetSegment(text.substring(matchIndex, safeEnd))
    val suffixRaw = normalizeSnippetSegment(text.substring(safeEnd, clipEnd))

    val leftEllipsis = if (clipStart > 0) "…" else ""
    val rightEllipsis = if (clipEnd < text.length) "…" else ""
    val snippet = "$leftEllipsis$prefixRaw$matchRaw$suffixRaw$rightEllipsis"
    val matchStart = leftEllipsis.length + prefixRaw.length
    return SearchSnippet(
        snippet = snippet,
        matchStart = matchStart,
        matchLength = matchRaw.length,
    )
}

fun searchChaptersText(
    chapters: List<SearchableChapterText>,
    query: String,
    limit: Int = 500,
    isCancelled: () -> Boolean = { false },
): List<BookSearchHit> {
    val trimmed = query.trim()
    val maxHits = if (limit > 0) limit else 500
    if (trimmed.isEmpty() || chapters.isEmpty()) {
        return emptyList()
    }
    val needleLower = trimmed.lowercase()
    val needleLen = trimmed.length
    val hits = mutableListOf<BookSearchHit>()

    for (ch in chapters) {
        if (isCancelled() || hits.size >= maxHits) break
        val haystack = ch.text
        if (haystack.isEmpty()) continue
        val chapterTitle = ch.chapterTitle.ifBlank { "第 ${ch.chapterIndex + 1} 章" }
        val totalLen = haystack.length.coerceAtLeast(1)
        val haystackLower = haystack.lowercase()

        var searchFrom = 0
        while (searchFrom <= haystackLower.length - needleLower.length && hits.size < maxHits) {
            if (isCancelled()) break
            val idx = haystackLower.indexOf(needleLower, startIndex = searchFrom)
            if (idx < 0) break
            val snip = buildSearchSnippet(haystack, idx, needleLen, contextRadius = 24)
            hits.add(
                BookSearchHit(
                    chapterIndex = ch.chapterIndex,
                    chapterTitle = chapterTitle,
                    charOffset = idx,
                    snippet = snip.snippet,
                    matchStart = snip.matchStart,
                    matchLength = snip.matchLength,
                    approxChapterRatio = (idx.toDouble() / totalLen.toDouble()).coerceIn(0.0, 1.0),
                ),
            )
            searchFrom = idx + needleLower.length.coerceAtLeast(1)
        }
    }
    return hits
}
