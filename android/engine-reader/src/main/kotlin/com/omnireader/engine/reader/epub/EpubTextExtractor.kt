package com.omnireader.engine.reader.epub

data class EpubInlineImage(
    val relPath: String,
    val altText: String,
)

enum class RichBlockKind {
    BODY,
    H1,
    H2,
    H3,
    BLOCKQUOTE,
    CAPTION,
    HR,
    IMAGE,
}

enum class RichTextAlign {
    LEFT,
    CENTER,
    RIGHT,
}

data class InlineTextSpan(
    val start: Int,
    val end: Int,
    val bold: Boolean = false,
    val italic: Boolean = false,
)

data class ParsedStructuredLine(
    val kind: RichBlockKind,
    val align: RichTextAlign,
    val plainText: String,
    val inlineSpans: List<InlineTextSpan> = emptyList(),
    val image: EpubInlineImage? = null,
    val noIndent: Boolean = false,
)

data class EpubStructuredExtraction(
    val text: String,
    val anchorOffsets: Map<String, Int>,
)

/**
 * Extracts clean plain text (and rich structured typography markers) from an EPUB XHTML/HTML chapter document.
 * Strips all author `<style>` sheets and inline color/background declarations for 100% theme adaptation.
 */
object EpubTextExtractor {
    const val IMAGE_MARKER_PREFIX = "[[OMNI_IMG:"
    const val IMAGE_MARKER_SUFFIX = "]]"
    const val H1_MARKER = "[[OMNI_H1]]"
    const val H2_MARKER = "[[OMNI_H2]]"
    const val H3_MARKER = "[[OMNI_H3]]"
    const val BQ_MARKER = "[[OMNI_BQ]]"
    const val CAPTION_MARKER = "[[OMNI_CAPTION]]"
    const val CENTER_MARKER = "[[OMNI_CENTER]]"
    const val RIGHT_MARKER = "[[OMNI_RIGHT]]"
    const val NOINDENT_MARKER = "[[OMNI_NOINDENT]]"
    const val HR_MARKER = "[[OMNI_HR]]"

    const val BOLD_START = '\uE001'
    const val BOLD_END = '\uE002'
    const val ITALIC_START = '\uE003'
    const val ITALIC_END = '\uE004'
    private const val ANCHOR_START = '\uE005'
    private const val ANCHOR_END = '\uE006'

    private val BODY_REGEX = Regex("(?is)<body[^>]*>(.*?)</body>")
    private val COMMENT_REGEX = Regex("(?is)<!--.*?-->")
    private val STRIP_BLOCK_REGEX = Regex("(?is)<(script|style|head|svg|title|rt|rp|noscript)\\b[^>]*>.*?</\\1>")
    private val STRIP_NON_SVG_BLOCK_REGEX = Regex("(?is)<(script|style|head|title|rt|rp|noscript)\\b[^>]*>.*?</\\1>")
    private val SVG_BLOCK_REGEX = Regex("(?is)<svg\\b[^>]*>(.*?)</svg>")
    private val IMAGE_TAG_REGEX = Regex("(?is)<(?:img|image)\\b[^>]*?/?>")
    private val SRC_ATTR_ONLY_REGEX = Regex("(?is)(?:^|[\\s])src\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>/]+))")
    private val XLINK_HREF_ATTR_REGEX = Regex("(?is)(?:^|[\\s])xlink:href\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>/]+))")
    private val HREF_ATTR_ONLY_REGEX = Regex("(?is)(?:^|[\\s])href\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>/]+))")
    private val ANCHOR_TAG_REGEX = Regex("(?is)<[a-zA-Z][a-zA-Z0-9:_-]*\\b[^>]*?(?:^|[\\s])(?:id|name)\\s*=\\s*(?:\"([^\"]+)\"|'([^']+)')[^>]*>")
    private val ANCHOR_SENTINEL_REGEX = Regex("${ANCHOR_START}([^${ANCHOR_END}]+)${ANCHOR_END}")
    private val ALT_ATTR_REGEX = Regex("(?is)(?:^|[\\s])alt\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')")
    private val BLOCKQUOTE_REGEX = Regex("(?is)<blockquote\\b[^>]*>(.*?)</blockquote>")
    private val HEADING_REGEX = Regex("(?is)<(h[1-6])\\b([^>]*)>(.*?)</\\1>")
    private val FIGCAPTION_REGEX = Regex("(?is)<figcaption\\b[^>]*>(.*?)</figcaption>")
    private val LIST_ITEM_REGEX = Regex("(?is)<li\\b[^>]*>(.*?)</li>")
    private val TABLE_ROW_REGEX = Regex("(?is)<tr\\b[^>]*>(.*?)</tr>")
    private val TABLE_CELL_SEP_REGEX = Regex("(?is)</t[dh]>\\s*<t[dh]\\b[^>]*>")
    private val ALIGNED_P_REGEX = Regex("(?is)<p\\b([^>]*)>((?:(?!</?p\\b).)*?)</p>")
    private val ALIGNED_DIV_REGEX = Regex("(?is)<div\\b([^>]*)>((?:(?!</?div\\b).)*?)</div>")
    private val HR_TAG_REGEX = Regex("(?i)<hr\\b[^>]*/?>")
    private val STRONG_OPEN_REGEX = Regex("(?i)<(?:strong|b)(?:\\s[^>]*)?>")
    private val STRONG_CLOSE_REGEX = Regex("(?i)</(?:strong|b)>")
    private val EM_OPEN_REGEX = Regex("(?i)<(?:em|i)(?:\\s[^>]*)?>")
    private val EM_CLOSE_REGEX = Regex("(?i)</(?:em|i)>")
    private val BR_TAG_REGEX = Regex("(?i)<br\\s*/?>")
    private val BLOCK_TAG_REGEX = Regex("(?i)</?(?:p|div|h[1-6]|li|ul|ol|dl|dt|dd|tr|table|caption|section|article|aside|header|footer|main|pre|hr|figure|figcaption)[^>]*>")
    private val ANY_TAG_REGEX = Regex("<[^>]+>")
    private val ENTITY_REGEX = Regex("&(#x?[0-9a-fA-F]+|[a-zA-Z]+);")
    private val MULTI_BLANK_LINE_REGEX = Regex("[\\t\\x0B\\f\\r ]*\\n[\\t\\x0B\\f\\r ]*")
    private val COLLAPSE_SPACES_REGEX = Regex("[ \\t]+")
    private val INVISIBLE_CHAR_REGEX = Regex("[\\u200B\\u200C\\u200D\\uFEFF\\u00AD]")
    private val SCENE_BREAK_LINE_REGEX = Regex("^(?:[*＊·•▪◆◇★☆~～\\-=—─━_]{3,}|(?:[*＊·•—─\\-]\\s+){2,}[*＊·•—─\\-])$")
    private val LIST_ALREADY_PREFIXED_REGEX = Regex("^(?:[•·▪▫◦\\-—]|\\d{1,3}[.、)）]|\\(\\d{1,3}\\)|[①-⑳])")
    private val INTERNAL_MARKER_REGEX = Regex("\\[\\[OMNI_(?:H[1-3]|BQ|CAPTION|CENTER|RIGHT|NOINDENT|HR)\\]\\]")
    private val OPEN_STYLE_SPACE_REGEX = Regex("([\\uE001\\uE003])\\s+")
    private val CLOSE_STYLE_SPACE_REGEX = Regex("\\s+([\\uE002\\uE004])")

    private val NAMED_ENTITIES = mapOf(
        "nbsp" to " ",
        "ensp" to " ",
        "emsp" to "　",
        "thinsp" to " ",
        "amp" to "&",
        "lt" to "<",
        "gt" to ">",
        "quot" to "\"",
        "apos" to "'",
        "mdash" to "—",
        "ndash" to "–",
        "hellip" to "…",
        "ldquo" to "“",
        "rdquo" to "”",
        "lsquo" to "‘",
        "rsquo" to "’",
        "sbquo" to "‚",
        "bdquo" to "„",
        "middot" to "·",
        "bull" to "•",
        "copy" to "©",
        "reg" to "®",
        "trade" to "™",
        "times" to "×",
        "divide" to "÷",
        "laquo" to "«",
        "raquo" to "»",
        "lsaquo" to "‹",
        "rsaquo" to "›",
        "prime" to "′",
        "Prime" to "″",
        "deg" to "°",
        "plusmn" to "±",
        "sect" to "§",
        "para" to "¶",
        "dagger" to "†",
        "Dagger" to "‡",
        "permil" to "‰",
        "euro" to "€",
        "pound" to "£",
        "yen" to "¥",
        "larr" to "←",
        "rarr" to "→",
        "uarr" to "↑",
        "darr" to "↓",
    )

    fun extractPlainText(xhtml: String): String {
        if (xhtml.isBlank()) return ""
        val body = BODY_REGEX.find(xhtml)?.groupValues?.get(1) ?: xhtml
        return extractFragment(body, chapterHref = null, structuredImages = false)
    }

    /**
     * Extracts readable text while preserving `<img>` and `<svg><image>` illustration markers
     * (`[[OMNI_IMG:<normalizedRelPath>|<alt>]]`) in reading order for purified native rendering.
     */
    fun extractStructuredText(xhtml: String, chapterHref: String = ""): String {
        if (xhtml.isBlank()) return ""
        val body = BODY_REGEX.find(xhtml)?.groupValues?.get(1) ?: xhtml
        return extractFragment(body, chapterHref = chapterHref, structuredImages = true)
    }

    /**
     * Extracts structured text AND a map from HTML element `id`/`name` attributes to their exact
     * character offset inside the returned text, enabling accurate `#fragment` TOC & footnote jumps.
     */
    fun extractStructuredTextWithAnchors(xhtml: String, chapterHref: String = ""): EpubStructuredExtraction {
        if (xhtml.isBlank()) return EpubStructuredExtraction(text = "", anchorOffsets = emptyMap())
        val body = BODY_REGEX.find(xhtml)?.groupValues?.get(1) ?: xhtml
        val taggedBody = ANCHOR_TAG_REGEX.replace(body) { m ->
            val rawId = (m.groupValues[1].ifEmpty { m.groupValues[2] }).trim()
            if (rawId.isEmpty() || rawId.indexOf(ANCHOR_START) >= 0 || rawId.indexOf(ANCHOR_END) >= 0) {
                m.value
            } else if (m.value.endsWith("/>")) {
                "${m.value}$ANCHOR_START$rawId$ANCHOR_END"
            } else {
                "${m.value}$ANCHOR_START$rawId$ANCHOR_END"
            }
        }
        val rawWithSentinels = extractFragment(taggedBody, chapterHref = chapterHref, structuredImages = true)
        if (rawWithSentinels.indexOf(ANCHOR_START) < 0) {
            return EpubStructuredExtraction(text = rawWithSentinels, anchorOffsets = emptyMap())
        }
        val anchors = LinkedHashMap<String, Int>()
        val cleanSb = StringBuilder(rawWithSentinels.length)
        var cursor = 0
        for (m in ANCHOR_SENTINEL_REGEX.findAll(rawWithSentinels)) {
            if (m.range.first > cursor) {
                cleanSb.append(rawWithSentinels, cursor, m.range.first)
            }
            val offset = cleanSb.length
            val rawId = m.groupValues[1].trim()
            if (rawId.isNotEmpty()) {
                anchors.putIfAbsent(rawId, offset)
                anchors.putIfAbsent(rawId.lowercase(), offset)
                val decodedId = decodePercentUri(rawId)
                if (decodedId != rawId) {
                    anchors.putIfAbsent(decodedId, offset)
                    anchors.putIfAbsent(decodedId.lowercase(), offset)
                }
            }
            cursor = m.range.last + 1
        }
        if (cursor < rawWithSentinels.length) {
            cleanSb.append(rawWithSentinels, cursor, rawWithSentinels.length)
        }
        val cleanText = cleanSb.toString()
        val maxOff = cleanText.length
        val clamped = LinkedHashMap<String, Int>(anchors.size)
        for ((k, v) in anchors) {
            clamped[k] = v.coerceIn(0, maxOff)
        }
        return EpubStructuredExtraction(text = cleanText, anchorOffsets = clamped)
    }

    fun resolveAnchorOffset(anchorOffsets: Map<String, Int>, fragment: String?): Int? {
        if (fragment.isNullOrBlank() || anchorOffsets.isEmpty()) return null
        val clean = fragment.trim().removePrefix("#")
        if (clean.isEmpty()) return null
        anchorOffsets[clean]?.let { return it }
        anchorOffsets[clean.lowercase()]?.let { return it }
        val decoded = decodePercentUri(clean)
        anchorOffsets[decoded]?.let { return it }
        return anchorOffsets[decoded.lowercase()]
    }

    fun parseImageMarkerLine(line: String): EpubInlineImage? {
        val trimmed = line.trim()
        if (!trimmed.startsWith(IMAGE_MARKER_PREFIX) || !trimmed.endsWith(IMAGE_MARKER_SUFFIX)) {
            return null
        }
        val payload = trimmed.substring(
            IMAGE_MARKER_PREFIX.length,
            trimmed.length - IMAGE_MARKER_SUFFIX.length,
        )
        val sepIdx = payload.indexOf('|')
        val relPath = (if (sepIdx >= 0) payload.substring(0, sepIdx) else payload).trim()
        val isDataImage = relPath.startsWith("data:image/", ignoreCase = true)
        if (relPath.isEmpty() || (!isDataImage && (relPath.startsWith("/") || relPath.contains("..")))) {
            return null
        }
        val alt = if (sepIdx >= 0) payload.substring(sepIdx + 1).trim() else ""
        return EpubInlineImage(relPath = relPath, altText = alt)
    }

    /**
     * Resolves a chapter-relative `<img src>` / `<image href>` against `chapterHref`'s parent directory,
     * preserving `data:image/...;base64,...` inline images, stripping fragments/queries, and clamping
     * over-parent `..` segments cleanly at the archive root (aligned with `EpubPackageParser`).
     */
    fun resolveEpubRelativeResourcePath(chapterHref: String, rawSrc: String): String? {
        val trimmed = rawSrc.trim()
        if (trimmed.isEmpty()) return null
        val lower = trimmed.lowercase()
        if (lower.startsWith("data:image/") && lower.contains(";base64,")) {
            return trimmed.replace("\r", "").replace("\n", "").replace(" ", "")
        }
        if (
            lower.startsWith("http://") ||
            lower.startsWith("https://") ||
            lower.startsWith("data:") ||
            lower.startsWith("blob:") ||
            lower.startsWith("file://") ||
            lower.startsWith("javascript:")
        ) {
            return null
        }
        val cleanSrc = trimmed.substringBefore('#').substringBefore('?').replace('\\', '/').trim()
        if (cleanSrc.isEmpty()) return null

        val combined = if (cleanSrc.startsWith("/")) {
            cleanSrc.trimStart('/')
        } else {
            val cleanBase = chapterHref.substringBefore('#').substringBefore('?').replace('\\', '/').trimStart('/')
            val baseDir = cleanBase.substringBeforeLast('/', missingDelimiterValue = "")
            if (baseDir.isEmpty()) cleanSrc else "$baseDir/$cleanSrc"
        }

        val stack = ArrayList<String>()
        for (rawSeg in combined.split('/')) {
            val seg = decodePercentUri(rawSeg)
            if (seg.isEmpty() || seg == ".") continue
            if (seg == "..") {
                if (stack.isEmpty()) return null
                stack.removeAt(stack.lastIndex)
            } else {
                stack.add(seg)
            }
        }
        return if (stack.isEmpty()) null else stack.joinToString("/")
    }

    private fun decodePercentUri(input: String): String {
        if (!input.contains('%')) return input
        return runCatching { java.net.URLDecoder.decode(input.replace("+", "%2B"), "UTF-8") }.getOrDefault(input)
    }

    private fun extractImageSrcAttr(tagHtml: String): String {
        val match = SRC_ATTR_ONLY_REGEX.find(tagHtml)
            ?: XLINK_HREF_ATTR_REGEX.find(tagHtml)
            ?: HREF_ATTR_ONLY_REGEX.find(tagHtml)
        return match?.let { m ->
            m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
        }.orEmpty()
    }

    private fun formatImageTagToken(tagHtml: String, chapterHref: String): String {
        val rawSrc = extractImageSrcAttr(tagHtml)
        val relPath = resolveEpubRelativeResourcePath(chapterHref, decodeEntities(rawSrc))
            ?: return "\n[插图]\n"
        val altMatch = ALT_ATTR_REGEX.find(tagHtml)
        val rawAlt = altMatch?.let { m -> m.groupValues[1].ifEmpty { m.groupValues[2] } }.orEmpty()
        val safeAlt = decodeEntities(rawAlt)
            .replace('|', ' ')
            .replace("]]", "]")
            .replace('\r', ' ')
            .replace('\n', ' ')
            .trim()
        return "\n$IMAGE_MARKER_PREFIX$relPath|$safeAlt$IMAGE_MARKER_SUFFIX\n"
    }

    /**
     * Parses inline bold/italic PUA sentinels out of a single line, returning clean display text
     * plus exact `[start, end)` character spans without disturbing kinsoku or width measurement.
     */
    fun parseInlineStyledText(raw: String): Pair<String, List<InlineTextSpan>> {
        if (raw.indexOf(BOLD_START) < 0 && raw.indexOf(ITALIC_START) < 0 &&
            raw.indexOf(BOLD_END) < 0 && raw.indexOf(ITALIC_END) < 0
        ) {
            return raw to emptyList()
        }
        val sb = StringBuilder(raw.length)
        val spans = ArrayList<InlineTextSpan>()
        var boldDepth = 0
        var italicDepth = 0
        var runStart = 0
        var runBold = false
        var runItalic = false

        fun flushRun() {
            val end = sb.length
            if (end > runStart && (runBold || runItalic)) {
                spans.add(InlineTextSpan(runStart, end, bold = runBold, italic = runItalic))
            }
            runStart = end
            runBold = boldDepth > 0
            runItalic = italicDepth > 0
        }

        for (ch in raw) {
            when (ch) {
                BOLD_START -> {
                    flushRun()
                    boldDepth++
                    runBold = boldDepth > 0
                }
                BOLD_END -> {
                    flushRun()
                    if (boldDepth > 0) boldDepth--
                    runBold = boldDepth > 0
                }
                ITALIC_START -> {
                    flushRun()
                    italicDepth++
                    runItalic = italicDepth > 0
                }
                ITALIC_END -> {
                    flushRun()
                    if (italicDepth > 0) italicDepth--
                    runItalic = italicDepth > 0
                }
                else -> sb.append(ch)
            }
        }
        flushRun()
        return sb.toString() to spans
    }

    /**
     * Parses a single structured line emitted by [extractStructuredText] into its semantic block kind,
     * alignment, clean display text, inline bold/italic spans, and optional illustration payload.
     */
    fun parseStructuredBlockLine(rawLine: String): ParsedStructuredLine {
        val trimmed = rawLine.trim()
        if (trimmed == HR_MARKER) {
            return ParsedStructuredLine(RichBlockKind.HR, RichTextAlign.CENTER, "")
        }
        if (trimmed.startsWith(IMAGE_MARKER_PREFIX)) {
            val img = parseImageMarkerLine(trimmed)
            if (img != null) {
                return ParsedStructuredLine(RichBlockKind.IMAGE, RichTextAlign.CENTER, img.altText, emptyList(), img)
            }
        }

        var kind = RichBlockKind.BODY
        var align = RichTextAlign.LEFT
        var noIndent = false
        var body = trimmed

        // Support stacked alignment + semantic markers (e.g. [[OMNI_H1]][[OMNI_CENTER]]...)
        var matched = true
        while (matched) {
            matched = false
            when {
                body.startsWith(H1_MARKER) -> {
                    kind = RichBlockKind.H1
                    body = body.substring(H1_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(H2_MARKER) -> {
                    kind = RichBlockKind.H2
                    body = body.substring(H2_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(H3_MARKER) -> {
                    kind = RichBlockKind.H3
                    body = body.substring(H3_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(BQ_MARKER) -> {
                    kind = RichBlockKind.BLOCKQUOTE
                    body = body.substring(BQ_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(CAPTION_MARKER) -> {
                    kind = RichBlockKind.CAPTION
                    align = RichTextAlign.CENTER
                    body = body.substring(CAPTION_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(CENTER_MARKER) -> {
                    align = RichTextAlign.CENTER
                    body = body.substring(CENTER_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(RIGHT_MARKER) -> {
                    align = RichTextAlign.RIGHT
                    body = body.substring(RIGHT_MARKER.length).trimStart()
                    matched = true
                }
                body.startsWith(NOINDENT_MARKER) -> {
                    noIndent = true
                    body = body.substring(NOINDENT_MARKER.length).trimStart()
                    matched = true
                }
            }
        }

        val cleanedBody = if (body.contains("[[OMNI_")) {
            INTERNAL_MARKER_REGEX.replace(body, "").trimStart()
        } else {
            body
        }
        val (plain, spans) = parseInlineStyledText(cleanedBody)
        return ParsedStructuredLine(kind = kind, align = align, plainText = plain, inlineSpans = spans, noIndent = noIndent)
    }

    fun stripRichMarkers(raw: String): String {
        val sb = StringBuilder(raw.length)
        val lines = raw.split('\n')
        for (i in lines.indices) {
            val parsed = parseStructuredBlockLine(lines[i])
            if (parsed.kind == RichBlockKind.HR || parsed.kind == RichBlockKind.IMAGE) {
                continue
            }
            if (sb.isNotEmpty()) sb.append('\n')
            sb.append(parsed.plainText)
        }
        return sb.toString()
    }

    private fun detectAlignMarker(attrs: String): String {
        val lower = attrs.lowercase()
        if (lower.contains("caption") || lower.contains("figcaption") || lower.contains("img-desc") || lower.contains("图注")) {
            return CAPTION_MARKER
        }
        if (Regex("text-align\\s*:\\s*center").containsMatchIn(lower) ||
            Regex("\\balign\\s*=\\s*[\"']?center\\b").containsMatchIn(lower) ||
            Regex("\\bclass\\s*=\\s*[\"'][^\"']*\\b(?:center|centered|poem|poetry|verse|epigraph|dedication|title)\\b").containsMatchIn(lower)
        ) {
            return CENTER_MARKER
        }
        if (Regex("text-align\\s*:\\s*right").containsMatchIn(lower) ||
            Regex("\\balign\\s*=\\s*[\"']?right\\b").containsMatchIn(lower) ||
            Regex("\\bclass\\s*=\\s*[\"'][^\"']*\\b(?:right|signature|sign|author-sign|date-right)\\b").containsMatchIn(lower)
        ) {
            return RIGHT_MARKER
        }
        if (Regex("text-indent\\s*:\\s*0(?:px|em|rem|pt|%)?(?:\\s|;|$)").containsMatchIn(lower) ||
            Regex("\\bclass\\s*=\\s*[\"'][^\"']*\\b(?:no-indent|noindent)\\b").containsMatchIn(lower)
        ) {
            return NOINDENT_MARKER
        }
        return ""
    }

    private fun extractFragment(
        html: String,
        chapterHref: String?,
        structuredImages: Boolean,
    ): String {
        val noComments = COMMENT_REGEX.replace(html, "")
        val noNonContent = if (!structuredImages) {
            STRIP_BLOCK_REGEX.replace(noComments, "")
        } else {
            val noScripts = STRIP_NON_SVG_BLOCK_REGEX.replace(noComments, "")
            SVG_BLOCK_REGEX.replace(noScripts) { svgMatch ->
                val innerTags = IMAGE_TAG_REGEX.findAll(svgMatch.groupValues[1]).toList()
                if (innerTags.isEmpty()) {
                    ""
                } else {
                    innerTags.joinToString("") { imgTag ->
                        formatImageTagToken(imgTag.value, chapterHref.orEmpty())
                    }
                }
            }
        }
        val withBlockquotes = BLOCKQUOTE_REGEX.replace(noNonContent) { match ->
            val inner = extractFragment(match.groupValues[1], chapterHref, structuredImages)
            if (inner.isEmpty()) {
                "\n"
            } else {
                val prefix = if (structuredImages) BQ_MARKER else "> "
                val prefixed = inner.lines().joinToString("\n") { line ->
                    val t = line.trim()
                    if (t.isEmpty()) "" else if (t.startsWith(prefix)) t else "$prefix$t"
                }
                "\n$prefixed\n"
            }
        }
        val withHeadingsAndMeta = if (!structuredImages) {
            withBlockquotes
        } else {
            val withHr = HR_TAG_REGEX.replace(withBlockquotes, "\n$HR_MARKER\n")
            val withCaptions = FIGCAPTION_REGEX.replace(withHr) { m ->
                val inner = extractFragment(m.groupValues[1], chapterHref, true)
                if (inner.isEmpty()) "\n" else {
                    val marked = inner.lines().filter { it.isNotBlank() }.joinToString("\n") { "$CAPTION_MARKER$it" }
                    "\n$marked\n"
                }
            }
            val withHeadings = HEADING_REGEX.replace(withCaptions) { m ->
                val tag = m.groupValues[1].lowercase()
                val attrs = m.groupValues[2]
                val inner = extractFragment(m.groupValues[3], chapterHref, true)
                if (inner.isEmpty()) {
                    "\n"
                } else {
                    val hMarker = when (tag) {
                        "h1" -> H1_MARKER
                        "h2" -> H2_MARKER
                        else -> H3_MARKER
                    }
                    val detectedAlign = detectAlignMarker(attrs)
                    val alignMarker = if (detectedAlign == CENTER_MARKER || detectedAlign == RIGHT_MARKER) {
                        detectedAlign
                    } else if (inner.contains(CENTER_MARKER)) {
                        CENTER_MARKER
                    } else if (inner.contains(RIGHT_MARKER)) {
                        RIGHT_MARKER
                    } else {
                        ""
                    }
                    val prefix = if (alignMarker == CENTER_MARKER || alignMarker == RIGHT_MARKER) "$hMarker$alignMarker" else hMarker
                    val mergedHeading = inner.lines()
                        .map { INTERNAL_MARKER_REGEX.replace(it, "").trim() }
                        .filter { it.isNotEmpty() }
                        .joinToString(" ")
                        .let { OPEN_STYLE_SPACE_REGEX.replace(it, "$1") }
                        .let { CLOSE_STYLE_SPACE_REGEX.replace(it, "$1") }
                    if (mergedHeading.isEmpty()) "\n" else "\n$prefix$mergedHeading\n"
                }
            }
            val withListItems = LIST_ITEM_REGEX.replace(withHeadings) { m ->
                val innerHtml = m.groupValues[1]
                if (innerHtml.contains("<ul", ignoreCase = true) || innerHtml.contains("<ol", ignoreCase = true)) {
                    m.value
                } else {
                    val inner = extractFragment(innerHtml, chapterHref, true)
                    if (inner.isEmpty()) "\n" else {
                        val marked = inner.lines().filter { it.isNotBlank() }.mapIndexed { idx, line ->
                            val t = line.trim()
                            if (t.startsWith("[[OMNI_")) {
                                t
                            } else if (idx == 0 && !LIST_ALREADY_PREFIXED_REGEX.containsMatchIn(t)) {
                                "$NOINDENT_MARKER• $t"
                            } else {
                                "$NOINDENT_MARKER$t"
                            }
                        }.joinToString("\n")
                        "\n$marked\n"
                    }
                }
            }
            val withTableRows = TABLE_ROW_REGEX.replace(withListItems) { m ->
                val separated = TABLE_CELL_SEP_REGEX.replace(m.groupValues[1], " · ")
                val inner = extractFragment(separated, chapterHref, true)
                if (inner.isEmpty()) "\n" else {
                    val joined = inner.lines().map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" · ")
                    if (joined.isEmpty()) "\n" else "\n$NOINDENT_MARKER$joined\n"
                }
            }
            val replaceAligned: (MatchResult) -> CharSequence = { m ->
                val attrs = m.groupValues[1]
                val innerHtml = m.groupValues[2]
                val alignMarker = detectAlignMarker(attrs)
                if (alignMarker.isEmpty() || innerHtml.contains("<p", ignoreCase = true) || innerHtml.contains("<div", ignoreCase = true) || innerHtml.contains("<img", ignoreCase = true)) {
                    m.value
                } else {
                    val inner = extractFragment(innerHtml, chapterHref, true)
                    if (inner.isEmpty()) "\n" else {
                        val marked = inner.lines().filter { it.isNotBlank() }.joinToString("\n") { line ->
                            if (line.startsWith("[[OMNI_")) line else "$alignMarker$line"
                        }
                        "\n$marked\n"
                    }
                }
            }
            val withAligned = ALIGNED_DIV_REGEX.replace(ALIGNED_P_REGEX.replace(withTableRows, replaceAligned), replaceAligned)
            withAligned
        }

        val withTableCells = TABLE_CELL_SEP_REGEX.replace(withHeadingsAndMeta, " · ")
        val withImages = if (!structuredImages) {
            IMAGE_TAG_REGEX.replace(withTableCells, "\n[插图]\n")
        } else {
            IMAGE_TAG_REGEX.replace(withTableCells) { imgMatch ->
                formatImageTagToken(imgMatch.value, chapterHref.orEmpty())
            }
        }
        val withInlineStyles = if (!structuredImages) {
            withImages
        } else {
            var s = STRONG_OPEN_REGEX.replace(withImages, BOLD_START.toString())
            s = STRONG_CLOSE_REGEX.replace(s, BOLD_END.toString())
            s = EM_OPEN_REGEX.replace(s, ITALIC_START.toString())
            s = EM_CLOSE_REGEX.replace(s, ITALIC_END.toString())
            s
        }
        val withBr = BR_TAG_REGEX.replace(withInlineStyles, "\n")
        val withBreaks = BLOCK_TAG_REGEX.replace(withBr, "\n")
        val stripped = ANY_TAG_REGEX.replace(withBreaks, "")
        val decoded = decodeEntities(stripped)
        val cleanedInvisible = INVISIBLE_CHAR_REGEX.replace(decoded, "")
        val normalized = cleanedInvisible
            .replace("\r\n", "\n")
            .replace("\r", "\n")
            .replace(MULTI_BLANK_LINE_REGEX, "\n")
            .replace(COLLAPSE_SPACES_REGEX, " ")
            .replace(Regex("\\n{2,}"), "\n")
            .trim()
        if (!structuredImages || normalized.isEmpty()) {
            return normalized
        }
        val cleanedLines = mutableListOf<String>()
        var prevHeadingPlain: String? = null
        for (rawLine in normalized.split('\n')) {
            val trimmedLine = rawLine.trim()
            if (trimmedLine.isEmpty()) continue
            val cleanedLine = stripLeadingSpacesAfterMarkers(trimmedLine)
            if (cleanedLine.isEmpty()) continue
            val parsedCur = parseStructuredBlockLine(cleanedLine)
            if (parsedCur.kind == RichBlockKind.BODY && SCENE_BREAK_LINE_REGEX.matches(parsedCur.plainText.trim())) {
                if (cleanedLines.lastOrNull() != HR_MARKER) {
                    cleanedLines.add(HR_MARKER)
                }
                prevHeadingPlain = null
                continue
            }
            if (parsedCur.kind == RichBlockKind.HR) {
                if (cleanedLines.lastOrNull() != HR_MARKER) {
                    cleanedLines.add(HR_MARKER)
                }
                prevHeadingPlain = null
                continue
            }
            if (parsedCur.kind == RichBlockKind.H1 || parsedCur.kind == RichBlockKind.H2 || parsedCur.kind == RichBlockKind.H3) {
                prevHeadingPlain = parsedCur.plainText.replace(Regex("\\s+"), "").trim()
                cleanedLines.add(cleanedLine)
                continue
            }
            if (parsedCur.kind == RichBlockKind.BODY && prevHeadingPlain != null) {
                val curNorm = parsedCur.plainText.replace(Regex("\\s+"), "").trim()
                prevHeadingPlain = null
                if (curNorm.isNotEmpty() && curNorm == cleanedLines.lastOrNull()?.let { parseStructuredBlockLine(it).plainText.replace(Regex("\\s+"), "").trim() }) {
                    continue
                }
            } else {
                prevHeadingPlain = null
            }
            cleanedLines.add(cleanedLine)
        }
        // Promote short centered/caption-like lines immediately following an illustration into CAPTION_MARKER
        for (i in 1 until cleanedLines.size) {
            val prev = cleanedLines[i - 1].trim()
            val cur = cleanedLines[i].trim()
            if (prev.startsWith(IMAGE_MARKER_PREFIX) && cur.startsWith(CENTER_MARKER)) {
                val content = cur.substring(CENTER_MARKER.length).trim()
                val plainLen = parseInlineStyledText(content).first.length
                if (plainLen in 1..42) {
                    cleanedLines[i] = "$CAPTION_MARKER$content"
                }
            }
        }
        return cleanedLines.joinToString("\n")
    }

    private fun stripLeadingSpacesAfterMarkers(line: String): String {
        if (line.startsWith(IMAGE_MARKER_PREFIX) || line == HR_MARKER) return line
        var idx = 0
        while (line.startsWith("[[OMNI_", startIndex = idx)) {
            val close = line.indexOf("]]", startIndex = idx)
            if (close < 0) break
            idx = close + 2
        }
        val prefix = line.substring(0, idx)
        val rest = line.substring(idx).trimStart(' ', '\t', '\u3000')
        return if (rest.isEmpty() && prefix.isEmpty()) "" else if (rest.isEmpty()) "" else "$prefix$rest"
    }

    private fun decodeEntities(input: String): String {
        return ENTITY_REGEX.replace(input) { m ->
            val token = m.groupValues[1]
            if (token.startsWith("#")) {
                val raw = token.substring(1)
                val code = if (raw.startsWith("x", ignoreCase = true)) {
                    raw.substring(1).toIntOrNull(16)
                } else {
                    raw.toIntOrNull(10)
                }
                if (code != null && code in 1..0x10FFFF) {
                    if (code == 0xA0) " " else String(Character.toChars(code))
                } else {
                    m.value
                }
            } else {
                NAMED_ENTITIES[token.lowercase()] ?: m.value
            }
        }
    }
}
