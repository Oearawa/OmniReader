package com.omnireader.core.model

import kotlinx.serialization.Serializable
import java.net.URLEncoder
import java.text.Normalizer

@Serializable
data class OpdsCatalogConfig(
    val catalogId: String,
    val name: String,
    val baseUrl: String,
    val username: String? = null,
    val password: String? = null,
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
)

@Serializable
data class OpdsAcquisitionLink(
    val href: String,
    val mimeType: String,
    val format: String, // "epub" | "txt" | "pdf"
    val title: String? = null,
)

@Serializable
data class OpdsEntry(
    val id: String,
    val title: String,
    val author: String = "",
    val summary: String = "",
    val coverUrl: String? = null,
    val navigationUrl: String? = null,
    val language: String? = null,
    val isNavigation: Boolean = false,
    val acquisitions: List<OpdsAcquisitionLink> = emptyList(),
)

@Serializable
data class OpdsFeed(
    val title: String,
    val feedUrl: String,
    val nextPageUrl: String? = null,
    val searchTemplateUrl: String? = null,
    val entries: List<OpdsEntry> = emptyList(),
)

enum class OpdsLinkKind {
    NAVIGATION,
    ACQUISITION,
    IMAGE,
    NEXT,
    SEARCH,
    OTHER,
}

data class OpdsLinkClassification(
    val kind: OpdsLinkKind,
    val format: String? = null, // "epub" | "txt" | "pdf" | null
)

data class SanitizedFilenameResult(
    val valid: Boolean,
    val safeName: String,
    val extension: String,
    val format: BookFormat?,
    val reason: String? = null,
)

enum class LanTransferStatus {
    IMPORTED,
    DUPLICATE,
    FAILED,
}

@Serializable
data class LanTransferRecord(
    val fileName: String,
    val format: String, // "EPUB" | "TXT" | "PDF"
    val sizeBytes: Long,
    val receivedAt: Long,
    val bookId: String,
    val status: LanTransferStatus,
)

interface OpdsCatalogDao {
    suspend fun listAll(): List<OpdsCatalogConfig>
    suspend fun getById(catalogId: String): OpdsCatalogConfig?
    suspend fun upsert(catalog: OpdsCatalogConfig)
    suspend fun deleteById(catalogId: String)
}

object OpdsAndLanAlgorithms {
    private val CONTROL_CHARS_REGEX = Regex("[\\u0000-\\u001F\\u007F]")
    private val FORBIDDEN_FILE_CHARS = Regex("[<>:\"|?*]")
    private val WHITESPACE_REGEX = Regex("\\s+")
    private val URL_SCHEME_REGEX = Regex("^([a-zA-Z][a-zA-Z0-9+.-]*):\\/\\/([^/?#]*)([^?#]*)")
    private val SEARCH_TERMS_REGEX = Regex("\\{searchTerms\\??\\}")
    private val OPTIONAL_QUERY_PARAM_REGEX = Regex("[&?][A-Za-z0-9_.-]+=\\{[^}]+\\?\\}")
    private val OPTIONAL_PLACEHOLDER_REGEX = Regex("\\{[^}]+\\?\\}")

    fun sanitizeTransferFilename(rawName: String?): SanitizedFilenameResult {
        val cleaned = CONTROL_CHARS_REGEX.replace(rawName.orEmpty(), "").trim()
        if (cleaned.isEmpty()) {
            return SanitizedFilenameResult(false, "", "", null, "empty")
        }
        val segments = cleaned.split('/', '\\')
        for (seg in segments) {
            if (seg == "..") {
                return SanitizedFilenameResult(false, "", "", null, "path_traversal")
            }
        }
        val baseName = segments.lastOrNull { it.trim().isNotEmpty() }?.trim().orEmpty()
        if (baseName.isEmpty() || baseName == "." || baseName == "..") {
            return SanitizedFilenameResult(false, "", "", null, "invalid_filename")
        }
        val normalized = Normalizer.normalize(baseName, Normalizer.Form.NFC)
        val lowerNormalized = normalized.lowercase()
        val ext: String
        val rawStem: String
        val format: BookFormat
        if (lowerNormalized.endsWith(".fb2.zip") && normalized.length > 8) {
            ext = "fb2.zip"
            rawStem = normalized.substring(0, normalized.length - 8)
            format = BookFormat.FB2
        } else {
            val dotIdx = normalized.lastIndexOf('.')
            if (dotIdx <= 0 || dotIdx == normalized.length - 1) {
                return SanitizedFilenameResult(false, "", "", null, "unsupported_extension")
            }
            ext = normalized.substring(dotIdx + 1).lowercase()
            rawStem = normalized.substring(0, dotIdx)
            format = when (ext) {
                "epub" -> BookFormat.EPUB
                "mobi", "prc" -> BookFormat.MOBI
                "azw3", "azw" -> BookFormat.AZW3
                "fb2" -> BookFormat.FB2
                "txt" -> BookFormat.TXT
                "pdf" -> BookFormat.PDF
                else -> return SanitizedFilenameResult(false, "", "", null, "unsupported_extension")
            }
        }
        val safeStem = FORBIDDEN_FILE_CHARS.replace(rawStem, "_")
            .replace(WHITESPACE_REGEX, " ")
            .trimStart('.')
            .trim()
            .take(180)
        if (safeStem.isEmpty()) {
            return SanitizedFilenameResult(false, "", "", null, "invalid_filename")
        }
        return SanitizedFilenameResult(
            valid = true,
            safeName = "$safeStem.$ext",
            extension = ext,
            format = format,
            reason = null,
        )
    }

    private fun normalizeUrlPathSegments(rawPath: String): String {
        val leadingSlash = rawPath.startsWith("/")
        val trailingSlash = rawPath.endsWith("/") && rawPath.length > 1
        val stack = ArrayDeque<String>()
        for (part in rawPath.split('/')) {
            when (part) {
                "", "." -> Unit
                ".." -> if (stack.isNotEmpty()) stack.removeLast()
                else -> stack.addLast(part)
            }
        }
        val joined = (if (leadingSlash) "/" else "") + stack.joinToString("/")
        val withTrailing = if (trailingSlash && !joined.endsWith("/")) "$joined/" else joined
        return withTrailing.ifEmpty { "/" }
    }

    fun resolveOpdsUrl(baseUrl: String?, href: String?): String {
        val target = href.orEmpty().trim()
        if (target.isEmpty()) return ""
        if (target.startsWith("http://", ignoreCase = true) || target.startsWith("https://", ignoreCase = true)) {
            return target
        }
        val base = baseUrl.orEmpty().trim()
        val m = URL_SCHEME_REGEX.find(base) ?: return target
        val scheme = m.groupValues[1].lowercase()
        val authority = m.groupValues[2]
        val basePath = m.groupValues[3].ifEmpty { "/" }
        if (target.startsWith("//")) {
            return "$scheme:$target"
        }
        val qIdx = target.indexOf('?')
        val hIdx = target.indexOf('#')
        val splitIdx = when {
            qIdx >= 0 && hIdx >= 0 -> minOf(qIdx, hIdx)
            qIdx >= 0 -> qIdx
            else -> hIdx
        }
        val pathPart = if (splitIdx >= 0) target.substring(0, splitIdx) else target
        val suffix = if (splitIdx >= 0) target.substring(splitIdx) else ""
        if (pathPart.isEmpty()) {
            return "$scheme://$authority$basePath$suffix"
        }
        if (pathPart.startsWith("/")) {
            return "$scheme://$authority${normalizeUrlPathSegments(pathPart)}$suffix"
        }
        val baseDir = if (basePath.endsWith("/")) {
            basePath
        } else {
            val slash = basePath.lastIndexOf('/')
            if (slash >= 0) basePath.substring(0, slash + 1) else "/"
        }
        return "$scheme://$authority${normalizeUrlPathSegments(baseDir + pathPart)}$suffix"
    }

    fun expandOpdsSearchTemplate(templateUrl: String?, query: String?): String {
        val tpl = templateUrl.orEmpty().trim()
        if (tpl.isEmpty()) return ""
        val encoded = URLEncoder.encode(query.orEmpty().trim(), Charsets.UTF_8.name())
            .replace("+", "%20")
        if (SEARCH_TERMS_REGEX.containsMatchIn(tpl)) {
            val replaced = SEARCH_TERMS_REGEX.replace(tpl, Regex.escapeReplacement(encoded))
            val hadQuery = replaced.contains('?')
            var cleaned = OPTIONAL_PLACEHOLDER_REGEX.replace(
                OPTIONAL_QUERY_PARAM_REGEX.replace(replaced, ""),
                "",
            )
            if (hadQuery && !cleaned.contains('?') && cleaned.contains('&')) {
                cleaned = cleaned.replaceFirst("&", "?")
            }
            return cleaned
        }
        val sep = if (tpl.contains('?')) "&" else "?"
        return "$tpl${sep}q=$encoded"
    }

    fun classifyOpdsLink(rel: String?, type: String?, href: String?): OpdsLinkClassification {
        val relLower = rel.orEmpty().trim().lowercase()
        val typeLower = type.orEmpty().trim().lowercase()
        val hrefLower = href.orEmpty().trim().lowercase()

        fun detectFormat(): String? {
            if (typeLower.contains("application/epub+zip") || typeLower.contains("application/epub")) return "epub"
            if (typeLower.contains("application/vnd.amazon.ebook") || typeLower.contains("application/x-mobi8-ebook")) return "azw3"
            if (typeLower.contains("application/x-mobipocket-ebook")) return "mobi"
            if (typeLower.contains("application/x-fictionbook+xml") || typeLower.contains("application/x-zip-compressed-fb2")) return "fb2"
            if (typeLower.contains("application/pdf")) return "pdf"
            if (typeLower.contains("text/plain")) return "txt"
            val pathOnly = hrefLower.substringBefore('?').substringBefore('#')
            return when {
                pathOnly.endsWith(".epub") -> "epub"
                pathOnly.endsWith(".azw3") || pathOnly.endsWith(".azw") -> "azw3"
                pathOnly.endsWith(".mobi") || pathOnly.endsWith(".prc") -> "mobi"
                pathOnly.endsWith(".fb2") || pathOnly.endsWith(".fb2.zip") -> "fb2"
                pathOnly.endsWith(".pdf") -> "pdf"
                pathOnly.endsWith(".txt") -> "txt"
                else -> null
            }
        }

        if (relLower == "next") {
            return OpdsLinkClassification(OpdsLinkKind.NEXT, null)
        }
        if (relLower == "search" || typeLower.contains("application/opensearchdescription+xml")) {
            return OpdsLinkClassification(OpdsLinkKind.SEARCH, null)
        }
        if (
            relLower == "http://opds-spec.org/image" ||
            relLower == "http://opds-spec.org/image/thumbnail" ||
            relLower == "x-stanza-cover-image" ||
            relLower == "x-stanza-cover-image-thumbnail" ||
            relLower.contains("/image") ||
            typeLower.startsWith("image/")
        ) {
            return OpdsLinkClassification(OpdsLinkKind.IMAGE, null)
        }
        if (relLower.startsWith("http://opds-spec.org/acquisition") || relLower == "acquisition") {
            return OpdsLinkClassification(OpdsLinkKind.ACQUISITION, detectFormat())
        }
        if (
            relLower == "subsection" ||
            relLower == "start" ||
            relLower == "up" ||
            relLower.startsWith("http://opds-spec.org/sort/") ||
            relLower.startsWith("http://opds-spec.org/facet") ||
            typeLower.contains("application/atom+xml")
        ) {
            return OpdsLinkClassification(OpdsLinkKind.NAVIGATION, null)
        }
        return OpdsLinkClassification(OpdsLinkKind.OTHER, null)
    }
}
