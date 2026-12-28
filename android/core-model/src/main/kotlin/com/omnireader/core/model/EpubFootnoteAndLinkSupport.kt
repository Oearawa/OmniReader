package com.omnireader.core.model

data class EpubFootnoteEntry(
    val id: String,
    val label: String,
    val content: String,
    val chapterIndex: Int = 0,
)

data class EpubInternalLink(
    val rawHref: String,
    val label: String,
    val anchorId: String?,
)

data class EpubInternalLinkTarget(
    val rawHref: String,
    val targetHref: String,
    val anchorId: String?,
    val resolvedChapterIndex: Int,
)

/**
 * Pure EPUB footnote extractor and intra-book link resolver.
 * Extracts `<aside epub:type="footnote">`, `<div class="footnote">`, `<li id="fn...">`
 * blocks and resolves relative chapter/anchor hrefs without WebView/DOM dependencies.
 */
object EpubFootnoteAndLinkResolver {
    private val ASIDE_FOOTNOTE_REGEX = Regex(
        """<aside\b([^>]*)>([\s\S]*?)</aside>""",
        setOf(RegexOption.IGNORE_CASE),
    )
    private val BLOCK_FOOTNOTE_REGEX = Regex(
        """<(div|li|p)\b([^>]*)>([\s\S]*?)</\1>""",
        setOf(RegexOption.IGNORE_CASE),
    )
    private val ANCHOR_REGEX = Regex(
        """<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>""",
        setOf(RegexOption.IGNORE_CASE),
    )
    private val ID_ATTR_REGEX = Regex("""\bid\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val CLASS_ATTR_REGEX = Regex("""\bclass\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val EPUB_TYPE_ATTR_REGEX = Regex("""\b(?:epub:)?type\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val HTML_TAG_REGEX = Regex("""<[^>]+>""")
    private val WHITESPACE_REGEX = Regex("""\s+""")
    private val FOOTNOTE_MARKER_REGEX = Regex("""(?:[\[\(（【]\s*(?:注\s*)?([0-9a-zA-Z]+)\s*[\]\)）】]|注\s*([0-9]+))""")
    private val CIRCLED_NUMS = "①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳"

    fun extractFootnotesFromHtml(html: String, chapterIndex: Int = 0): List<EpubFootnoteEntry> {
        if (html.isBlank()) return emptyList()
        val seenIds = LinkedHashSet<String>()
        val results = mutableListOf<EpubFootnoteEntry>()

        fun addEntry(id: String, rawInner: String) {
            val cleanId = id.trim()
            if (cleanId.isEmpty() || !seenIds.add(cleanId.lowercase())) return
            val plain = stripHtmlToPlainText(rawInner)
            if (plain.isEmpty()) return
            results.add(
                EpubFootnoteEntry(
                    id = cleanId,
                    label = buildFootnoteLabel(cleanId, results.size + 1),
                    content = plain,
                    chapterIndex = chapterIndex,
                ),
            )
        }

        for (match in ASIDE_FOOTNOTE_REGEX.findAll(html)) {
            val attrs = match.groupValues[1]
            val body = match.groupValues[2]
            val epubType = EPUB_TYPE_ATTR_REGEX.find(attrs)?.groupValues?.get(1)?.lowercase().orEmpty()
            val cls = CLASS_ATTR_REGEX.find(attrs)?.groupValues?.get(1)?.lowercase().orEmpty()
            val id = ID_ATTR_REGEX.find(attrs)?.groupValues?.get(1).orEmpty()
            val isNote = epubType.contains("footnote") ||
                epubType.contains("endnote") ||
                epubType.contains("note") ||
                cls.contains("footnote") ||
                cls.contains("endnote") ||
                id.lowercase().startsWith("fn") ||
                id.lowercase().startsWith("note")
            if (isNote && id.isNotBlank()) {
                addEntry(id, body)
            }
        }

        for (match in BLOCK_FOOTNOTE_REGEX.findAll(html)) {
            val attrs = match.groupValues[2]
            val body = match.groupValues[3]
            val cls = CLASS_ATTR_REGEX.find(attrs)?.groupValues?.get(1)?.lowercase().orEmpty()
            val id = ID_ATTR_REGEX.find(attrs)?.groupValues?.get(1).orEmpty()
            val lowerId = id.lowercase()
            val isNote = cls.contains("footnote") ||
                cls.contains("endnote") ||
                lowerId.startsWith("fn") ||
                lowerId.startsWith("footnote") ||
                lowerId.startsWith("endnote") ||
                lowerId.startsWith("note-") ||
                lowerId.startsWith("note_")
            if (isNote && id.isNotBlank()) {
                addEntry(id, body)
            }
        }

        return results
    }

    fun extractInternalLinksFromHtml(html: String): List<EpubInternalLink> {
        if (html.isBlank()) return emptyList()
        val out = mutableListOf<EpubInternalLink>()
        for (match in ANCHOR_REGEX.findAll(html)) {
            val rawHref = match.groupValues[1].trim()
            if (rawHref.isEmpty() || isExternalHref(rawHref)) continue
            val label = stripHtmlToPlainText(match.groupValues[2])
            val hashIdx = rawHref.indexOf('#')
            val anchorId = if (hashIdx >= 0 && hashIdx + 1 < rawHref.length) {
                rawHref.substring(hashIdx + 1).trim().ifEmpty { null }
            } else {
                null
            }
            out.add(EpubInternalLink(rawHref = rawHref, label = label, anchorId = anchorId))
        }
        return out
    }

    fun resolveInternalLinkTarget(
        rawHref: String,
        currentChapterIndex: Int,
        chapterHrefs: List<String>,
    ): EpubInternalLinkTarget? {
        val trimmed = rawHref.trim()
        if (trimmed.isEmpty() || isExternalHref(trimmed)) return null
        val hashIdx = trimmed.indexOf('#')
        val pathPart = if (hashIdx >= 0) trimmed.substring(0, hashIdx).trim() else trimmed
        val anchorId = if (hashIdx >= 0 && hashIdx + 1 < trimmed.length) {
            trimmed.substring(hashIdx + 1).trim().ifEmpty { null }
        } else {
            null
        }
        if (pathPart.isEmpty()) {
            return EpubInternalLinkTarget(
                rawHref = trimmed,
                targetHref = chapterHrefs.getOrNull(currentChapterIndex).orEmpty(),
                anchorId = anchorId,
                resolvedChapterIndex = currentChapterIndex.coerceAtLeast(0),
            )
        }
        val normalizedTarget = normalizeHrefFileName(pathPart)
        val idx = chapterHrefs.indexOfFirst { href ->
            val clean = href.substringBefore('#').trim()
            clean.equals(pathPart, ignoreCase = true) ||
                normalizeHrefFileName(clean).equals(normalizedTarget, ignoreCase = true)
        }
        if (idx < 0) return null
        return EpubInternalLinkTarget(
            rawHref = trimmed,
            targetHref = chapterHrefs[idx],
            anchorId = anchorId,
            resolvedChapterIndex = idx,
        )
    }

    fun findFootnoteReferenceInText(
        selectedText: String,
        footnotes: List<EpubFootnoteEntry>,
    ): EpubFootnoteEntry? {
        val trimmed = selectedText.trim()
        if (trimmed.isEmpty() || footnotes.isEmpty()) return null
        val lower = trimmed.lowercase()

        // Direct ID or label match
        footnotes.firstOrNull {
            it.id.equals(trimmed, ignoreCase = true) || it.label.equals(trimmed, ignoreCase = true)
        }?.let { return it }

        // Circled digit match ①..⑳
        for (ch in trimmed) {
            val circledIdx = CIRCLED_NUMS.indexOf(ch)
            if (circledIdx >= 0) {
                val numStr = (circledIdx + 1).toString()
                footnotes.firstOrNull { extractTrailingDigits(it.id) == numStr }?.let { return it }
                if (circledIdx < footnotes.size) return footnotes[circledIdx]
            }
        }

        // Bracketed or "注N" reference match: [1], (2), （注3）, 注1
        val markerMatch = FOOTNOTE_MARKER_REGEX.find(trimmed)
        if (markerMatch != null) {
            val token = markerMatch.groupValues[1].ifEmpty { markerMatch.groupValues[2] }.lowercase()
            if (token.isNotEmpty()) {
                footnotes.firstOrNull {
                    it.id.lowercase() == token ||
                        it.id.lowercase() == "fn$token" ||
                        it.id.lowercase() == "fn-$token" ||
                        it.id.lowercase() == "fn_$token" ||
                        it.id.lowercase() == "note$token" ||
                        it.id.lowercase() == "note-$token" ||
                        extractTrailingDigits(it.id) == token
                }?.let { return it }
                val numeric = token.toIntOrNull()
                if (numeric != null && numeric in 1..footnotes.size) {
                    return footnotes[numeric - 1]
                }
            }
        }

        // Plain digits like "1" or "12"
        if (lower.all { it.isDigit() } && lower.length <= 3) {
            footnotes.firstOrNull { extractTrailingDigits(it.id) == lower }?.let { return it }
            val numeric = lower.toIntOrNull()
            if (numeric != null && numeric in 1..footnotes.size) {
                return footnotes[numeric - 1]
            }
        }
        return null
    }

    private fun isExternalHref(href: String): Boolean {
        val lower = href.lowercase()
        return lower.startsWith("http://") ||
            lower.startsWith("https://") ||
            lower.startsWith("mailto:") ||
            lower.startsWith("tel:") ||
            lower.startsWith("javascript:")
    }

    private fun normalizeHrefFileName(path: String): String {
        val noQuery = path.substringBefore('?').replace('\\', '/')
        val slash = noQuery.lastIndexOf('/')
        return if (slash >= 0) noQuery.substring(slash + 1) else noQuery
    }

    private fun extractTrailingDigits(raw: String): String {
        var i = raw.length - 1
        while (i >= 0 && raw[i].isDigit()) {
            i -= 1
        }
        return if (i < raw.length - 1) raw.substring(i + 1) else ""
    }

    private fun buildFootnoteLabel(id: String, fallbackIndex: Int): String {
        val digits = extractTrailingDigits(id)
        return if (digits.isNotEmpty()) "注 $digits" else "注 $fallbackIndex"
    }

    private fun stripHtmlToPlainText(raw: String): String {
        val noTags = HTML_TAG_REGEX.replace(raw, " ")
        val decoded = noTags
            .replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
        return WHITESPACE_REGEX.replace(decoded, " ").trim()
    }
}
