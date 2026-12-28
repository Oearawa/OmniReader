package com.omnireader.feature.ui.transfer

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.OpdsAcquisitionLink
import com.omnireader.core.model.OpdsAndLanAlgorithms
import com.omnireader.core.model.OpdsCatalogConfig
import com.omnireader.core.model.OpdsEntry
import com.omnireader.core.model.OpdsFeed
import com.omnireader.core.model.OpdsLinkKind
import com.omnireader.feature.ui.reader.LocalTxtImporter
import com.omnireader.feature.ui.reader.SingleImportResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Base64

data class OpdsHttpResponse(
    val statusCode: Int,
    val contentType: String = "",
    val bodyText: String = "",
    val bodyBytes: ByteArray = ByteArray(0),
)

interface OpdsHttpTransport {
    suspend fun getText(url: String, headers: Map<String, String> = emptyMap()): OpdsHttpResponse
    suspend fun downloadBytes(url: String, headers: Map<String, String> = emptyMap()): OpdsHttpResponse
}

class UrlConnectionOpdsHttpTransport(
    private val connectTimeoutMs: Int = 12_000,
    private val readTimeoutMs: Int = 30_000,
) : OpdsHttpTransport {
    override suspend fun getText(url: String, headers: Map<String, String>): OpdsHttpResponse =
        withContext(Dispatchers.IO) {
            val resp = fetchRaw(url, headers)
            resp.copy(bodyText = resp.bodyBytes.toString(Charsets.UTF_8))
        }

    override suspend fun downloadBytes(url: String, headers: Map<String, String>): OpdsHttpResponse =
        withContext(Dispatchers.IO) {
            fetchRaw(url, headers)
        }

    private fun fetchRaw(url: String, headers: Map<String, String>): OpdsHttpResponse {
        val originalUrl = runCatching { URL(url) }.getOrNull()
        var currentUrl = url
        var redirects = 0
        val maxDownloadBytes = 200L * 1024L * 1024L
        while (redirects < 5) {
            val targetUrl = URL(currentUrl)
            val sameOrigin = originalUrl != null &&
                originalUrl.protocol.equals(targetUrl.protocol, ignoreCase = true) &&
                originalUrl.host.equals(targetUrl.host, ignoreCase = true) &&
                originalUrl.port == targetUrl.port
            val conn = (targetUrl.openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                instanceFollowRedirects = false
                connectTimeout = connectTimeoutMs
                readTimeout = readTimeoutMs
                setRequestProperty("Accept", "application/atom+xml, application/xml, text/xml, */*")
                setRequestProperty("User-Agent", "OmniReader-OPDS/1.2")
                for ((k, v) in headers) {
                    if (!sameOrigin && k.equals("Authorization", ignoreCase = true)) continue
                    setRequestProperty(k, v)
                }
            }
            try {
                val code = conn.responseCode
                if (code in 301..303 || code == 307 || code == 308) {
                    val loc = conn.getHeaderField("Location").orEmpty().trim()
                    if (loc.isNotEmpty()) {
                        currentUrl = OpdsAndLanAlgorithms.resolveOpdsUrl(currentUrl, loc)
                        redirects++
                        continue
                    }
                }
                val declaredLen = conn.contentLengthLong
                if (declaredLen > maxDownloadBytes) {
                    return OpdsHttpResponse(statusCode = 413, bodyText = "文件超过 200MB 体积上限")
                }
                val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                val bytes = if (stream != null) {
                    stream.use { input ->
                        val out = ByteArrayOutputStream()
                        val buf = ByteArray(16 * 1024)
                        var total = 0L
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            total += n
                            if (total > maxDownloadBytes) {
                                return OpdsHttpResponse(statusCode = 413, bodyText = "文件超过 200MB 体积上限")
                            }
                            out.write(buf, 0, n)
                        }
                        out.toByteArray()
                    }
                } else {
                    ByteArray(0)
                }
                return OpdsHttpResponse(
                    statusCode = code,
                    contentType = conn.contentType.orEmpty(),
                    bodyBytes = bytes,
                )
            } finally {
                conn.disconnect()
            }
        }
        return OpdsHttpResponse(statusCode = 310, bodyText = "Too many redirects")
    }
}

data class ParsedOpdsFeedInternal(
    val feed: OpdsFeed,
    val openSearchDescriptorUrl: String? = null,
)

/**
 * Pure Kotlin, zero-Android-dependency Atom 1.2 / OPDS 1.2 XML parser.
 * Fault-tolerant against CDATA sections, XML entities, namespaces, and malformed XML.
 */
object OpdsAtomParser {
    private val CDATA_REGEX = Regex("<!\\[CDATA\\[([\\s\\S]*?)\\]\\]>")
    private val XML_COMMENT_REGEX = Regex("<!--[\\s\\S]*?-->")
    private val HTML_TAG_REGEX = Regex("<[^>]+>")
    private val ENTRY_REGEX = Regex("<(?:[a-zA-Z0-9_-]+:)?entry\\b[^>]*>([\\s\\S]*?)</(?:[a-zA-Z0-9_-]+:)?entry>", RegexOption.IGNORE_CASE)
    private val LINK_TAG_REGEX = Regex("<(?:[a-zA-Z0-9_-]+:)?link\\b([^>]*?)/?>", RegexOption.IGNORE_CASE)
    private val ATTR_REGEX = Regex("([a-zA-Z0-9_:-]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')")
    private val OPENSEARCH_URL_REGEX = Regex("<(?:[a-zA-Z0-9_-]+:)?Url\\b([^>]*?)/?>", RegexOption.IGNORE_CASE)

    fun parseFeedWithMeta(rawXml: String, feedUrl: String): ParsedOpdsFeedInternal {
        val cleaned = XML_COMMENT_REGEX.replace(rawXml, "")
        val entryMatches = ENTRY_REGEX.findAll(cleaned).toList()
        val firstEntryStart = entryMatches.firstOrNull()?.range?.first ?: cleaned.length
        val feedHeader = cleaned.substring(0, firstEntryStart)

        val feedTitle = extractTagText(feedHeader, "title").ifBlank { "OPDS 书库" }
        var nextPageUrl: String? = null
        var searchTemplateUrl: String? = null
        var openSearchDescriptorUrl: String? = null

        for (linkMatch in LINK_TAG_REGEX.findAll(feedHeader)) {
            val attrs = parseAttributes(linkMatch.groupValues[1])
            val hrefRaw = decodeXmlEntities(attrs["href"].orEmpty())
            val rel = attrs["rel"].orEmpty()
            val type = attrs["type"].orEmpty()
            val resolved = OpdsAndLanAlgorithms.resolveOpdsUrl(feedUrl, hrefRaw)
            if (resolved.isEmpty()) continue
            val classified = OpdsAndLanAlgorithms.classifyOpdsLink(rel, type, resolved)
            when (classified.kind) {
                OpdsLinkKind.NEXT -> if (nextPageUrl == null) nextPageUrl = resolved
                OpdsLinkKind.SEARCH -> {
                    if (hrefRaw.contains("{searchTerms")) {
                        searchTemplateUrl = resolved
                    } else if (type.lowercase().contains("opensearchdescription")) {
                        openSearchDescriptorUrl = resolved
                    } else if (searchTemplateUrl == null) {
                        searchTemplateUrl = resolved
                    }
                }
                else -> Unit
            }
        }

        val entries = mutableListOf<OpdsEntry>()
        entryMatches.forEachIndexed { idx, match ->
            val block = match.groupValues[1]
            val id = extractTagText(block, "id").ifBlank { "$feedUrl#entry-$idx" }
            val title = extractTagText(block, "title").ifBlank { "未命名条目" }
            val authors = extractAuthorNames(block).joinToString("、")
            val rawSummary = extractTagText(block, "summary").ifBlank { extractTagText(block, "content") }
            val summary = HTML_TAG_REGEX.replace(rawSummary, " ")
                .replace(Regex("\\s+"), " ")
                .trim()
                .take(400)
            val language = extractTagText(block, "language").ifBlank { null }

            var coverUrl: String? = null
            var thumbnailUrl: String? = null
            var navUrl: String? = null
            val acquisitions = mutableListOf<OpdsAcquisitionLink>()
            val seenAcqHrefs = hashSetOf<String>()

            for (linkMatch in LINK_TAG_REGEX.findAll(block)) {
                val attrs = parseAttributes(linkMatch.groupValues[1])
                val hrefRaw = decodeXmlEntities(attrs["href"].orEmpty())
                val rel = attrs["rel"].orEmpty()
                val type = attrs["type"].orEmpty()
                val linkTitle = decodeXmlEntities(attrs["title"].orEmpty()).ifBlank { null }
                val resolved = OpdsAndLanAlgorithms.resolveOpdsUrl(feedUrl, hrefRaw)
                if (resolved.isEmpty()) continue

                val classified = OpdsAndLanAlgorithms.classifyOpdsLink(rel, type, resolved)
                when (classified.kind) {
                    OpdsLinkKind.ACQUISITION -> {
                        val fmt = classified.format
                        if (fmt != null && seenAcqHrefs.add("$fmt::$resolved")) {
                            acquisitions.add(
                                OpdsAcquisitionLink(
                                    href = resolved,
                                    mimeType = type.ifBlank { mimeForFormat(fmt) },
                                    format = fmt,
                                    title = linkTitle,
                                ),
                            )
                        }
                    }
                    OpdsLinkKind.IMAGE -> {
                        if (rel.lowercase().contains("thumbnail")) {
                            if (thumbnailUrl == null) thumbnailUrl = resolved
                        } else if (coverUrl == null) {
                            coverUrl = resolved
                        }
                    }
                    OpdsLinkKind.NAVIGATION -> {
                        if (navUrl == null) navUrl = resolved
                    }
                    else -> Unit
                }
            }

            val isNavigation = acquisitions.isEmpty() && navUrl != null
            if (isNavigation || acquisitions.isNotEmpty()) {
                entries.add(
                    OpdsEntry(
                        id = id,
                        title = title,
                        author = authors,
                        summary = summary,
                        coverUrl = thumbnailUrl ?: coverUrl,
                        navigationUrl = if (isNavigation) navUrl else null,
                        language = language,
                        isNavigation = isNavigation,
                        acquisitions = acquisitions,
                    ),
                )
            }
        }

        return ParsedOpdsFeedInternal(
            feed = OpdsFeed(
                title = feedTitle,
                feedUrl = feedUrl,
                nextPageUrl = nextPageUrl,
                searchTemplateUrl = searchTemplateUrl,
                entries = entries,
            ),
            openSearchDescriptorUrl = openSearchDescriptorUrl,
        )
    }

    fun parseFeed(rawXml: String, feedUrl: String): OpdsFeed =
        parseFeedWithMeta(rawXml, feedUrl).feed

    fun parseOpenSearchTemplate(rawXml: String, descriptorUrl: String): String? {
        val cleaned = XML_COMMENT_REGEX.replace(rawXml, "")
        var fallback: String? = null
        for (m in OPENSEARCH_URL_REGEX.findAll(cleaned)) {
            val attrs = parseAttributes(m.groupValues[1])
            val tpl = decodeXmlEntities(attrs["template"].orEmpty())
            val type = attrs["type"].orEmpty().lowercase()
            if (tpl.isBlank()) continue
            val resolved = OpdsAndLanAlgorithms.resolveOpdsUrl(descriptorUrl, tpl)
            if (type.contains("atom+xml")) {
                return resolved
            }
            if (fallback == null) {
                fallback = resolved
            }
        }
        return fallback
    }

    private fun extractAuthorNames(entryBlock: String): List<String> {
        val authorBlockRegex = Regex("<(?:[a-zA-Z0-9_-]+:)?author\\b[^>]*>([\\s\\S]*?)</(?:[a-zA-Z0-9_-]+:)?author>", RegexOption.IGNORE_CASE)
        val names = mutableListOf<String>()
        for (m in authorBlockRegex.findAll(entryBlock)) {
            val name = extractTagText(m.groupValues[1], "name")
            if (name.isNotBlank()) names.add(name)
        }
        if (names.isEmpty()) {
            val creator = extractTagText(entryBlock, "creator")
            if (creator.isNotBlank()) names.add(creator)
        }
        return names
    }

    private fun extractTagText(xml: String, localName: String): String {
        val regex = Regex(
            "<(?:[a-zA-Z0-9_-]+:)?$localName\\b[^>]*>([\\s\\S]*?)</(?:[a-zA-Z0-9_-]+:)?$localName>",
            RegexOption.IGNORE_CASE,
        )
        val raw = regex.find(xml)?.groupValues?.get(1) ?: return ""
        val unwrapped = CDATA_REGEX.replace(raw) { it.groupValues[1] }
        return decodeXmlEntities(unwrapped).trim()
    }

    private fun parseAttributes(attrText: String): Map<String, String> {
        val map = linkedMapOf<String, String>()
        for (m in ATTR_REGEX.findAll(attrText)) {
            val key = m.groupValues[1].lowercase()
            val value = m.groupValues[2].ifEmpty { m.groupValues[3] }
            map[key] = value
        }
        return map
    }

    internal fun decodeXmlEntities(input: String): String {
        if (!input.contains('&')) return input
        val sb = StringBuilder(input.length)
        var i = 0
        while (i < input.length) {
            if (input[i] == '&') {
                val semi = input.indexOf(';', i + 1)
                if (semi > i + 1 && semi - i <= 12) {
                    val ent = input.substring(i + 1, semi)
                    val decoded = when {
                        ent == "amp" -> "&"
                        ent == "lt" -> "<"
                        ent == "gt" -> ">"
                        ent == "quot" -> "\""
                        ent == "apos" -> "'"
                        ent == "nbsp" -> " "
                        ent.startsWith("#x", ignoreCase = true) -> {
                            ent.substring(2).toIntOrNull(16)?.let { cp ->
                                if (Character.isValidCodePoint(cp)) String(Character.toChars(cp)) else null
                            }
                        }
                        ent.startsWith("#") -> {
                            ent.substring(1).toIntOrNull(10)?.let { cp ->
                                if (Character.isValidCodePoint(cp)) String(Character.toChars(cp)) else null
                            }
                        }
                        else -> null
                    }
                    if (decoded != null) {
                        sb.append(decoded)
                        i = semi + 1
                        continue
                    }
                }
            }
            sb.append(input[i])
            i++
        }
        return sb.toString()
    }

    private fun mimeForFormat(format: String): String = when (format.lowercase()) {
        "epub" -> "application/epub+zip"
        "pdf" -> "application/pdf"
        else -> "text/plain"
    }
}

sealed class OpdsFeedLoadResult {
    data class Success(val feed: OpdsFeed) : OpdsFeedLoadResult()
    data class Failure(val message: String) : OpdsFeedLoadResult()
}

sealed class OpdsDownloadImportResult {
    data class Imported(val book: Book, val alreadyOnBookshelf: Boolean) : OpdsDownloadImportResult()
    data class Failure(val message: String) : OpdsDownloadImportResult()
}

class OpdsCatalogService(
    private val transport: OpdsHttpTransport = UrlConnectionOpdsHttpTransport(),
) {
    fun buildAuthHeaders(catalog: OpdsCatalogConfig): Map<String, String> {
        val user = catalog.username?.trim().orEmpty()
        if (user.isEmpty()) return emptyMap()
        val pass = catalog.password.orEmpty()
        val token = Base64.getEncoder().encodeToString("$user:$pass".toByteArray(Charsets.UTF_8))
        return mapOf("Authorization" to "Basic $token")
    }

    suspend fun fetchFeed(catalog: OpdsCatalogConfig, targetUrl: String = catalog.baseUrl): OpdsFeedLoadResult {
        val headers = buildAuthHeaders(catalog)
        val resp = runCatching { transport.getText(targetUrl, headers) }
            .getOrElse { err ->
                return OpdsFeedLoadResult.Failure("无法连接 OPDS 书库：${err.message ?: "网络异常"}")
            }
        if (resp.statusCode !in 200..299) {
            val hint = if (resp.statusCode == 401 || resp.statusCode == 403) "（请检查账号密码）" else ""
            return OpdsFeedLoadResult.Failure("书库返回 HTTP ${resp.statusCode}$hint")
        }
        val parsed = OpdsAtomParser.parseFeedWithMeta(resp.bodyText, targetUrl)
        var resolvedSearch = parsed.feed.searchTemplateUrl
        val descUrl = parsed.openSearchDescriptorUrl
        if (resolvedSearch == null && !descUrl.isNullOrBlank()) {
            val descResp = runCatching { transport.getText(descUrl, headers) }.getOrNull()
            if (descResp != null && descResp.statusCode in 200..299) {
                resolvedSearch = OpdsAtomParser.parseOpenSearchTemplate(descResp.bodyText, descUrl)
            }
        }
        return OpdsFeedLoadResult.Success(parsed.feed.copy(searchTemplateUrl = resolvedSearch))
    }

    suspend fun searchFeed(
        catalog: OpdsCatalogConfig,
        searchTemplateUrl: String,
        query: String,
    ): OpdsFeedLoadResult {
        val url = OpdsAndLanAlgorithms.expandOpdsSearchTemplate(searchTemplateUrl, query)
        if (url.isBlank()) {
            return OpdsFeedLoadResult.Failure("该书库未提供有效搜索模板")
        }
        return fetchFeed(catalog, url)
    }

    suspend fun downloadAndImportBook(
        catalog: OpdsCatalogConfig,
        entry: OpdsEntry,
        link: OpdsAcquisitionLink,
        booksDir: File,
        existingBooksProvider: suspend () -> List<Book>,
        upsertBook: suspend (Book, Boolean) -> Unit,
        coverExtractor: suspend (String, File) -> String? = { _, _ -> null },
        pdfPageCounter: (File) -> Int = { 1 },
    ): OpdsDownloadImportResult = withContext(Dispatchers.IO) {
        val headers = buildAuthHeaders(catalog)
        val resp = runCatching { transport.downloadBytes(link.href, headers) }
            .getOrElse { err ->
                return@withContext OpdsDownloadImportResult.Failure("下载失败：${err.message ?: "网络异常"}")
            }
        if (resp.statusCode !in 200..299 || resp.bodyBytes.isEmpty()) {
            return@withContext OpdsDownloadImportResult.Failure("下载失败：HTTP ${resp.statusCode}")
        }
        if (resp.bodyBytes.size.toLong() > LanTransferHttpCodec.MAX_UPLOAD_BYTES) {
            return@withContext OpdsDownloadImportResult.Failure("书籍体积超过 200MB 上限")
        }
        val ext = link.format.lowercase().ifBlank { "epub" }
        val rawDisplayName = "${entry.title.ifBlank { "opds_book" }}.$ext"
        val sanitized = OpdsAndLanAlgorithms.sanitizeTransferFilename(rawDisplayName)
        val safeFileName = if (sanitized.valid) sanitized.safeName else "opds_book_${System.currentTimeMillis()}.$ext"

        booksDir.mkdirs()
        val tempFile = File(booksDir, ".opds_dl_${System.nanoTime()}.$ext")
        try {
            tempFile.writeBytes(resp.bodyBytes)
            val importedResult = LocalTxtImporter.importFromFile(
                sourceFile = tempFile,
                displayName = safeFileName,
                mimeType = link.mimeType,
                booksDir = booksDir,
                pdfPageCounter = pdfPageCounter,
            )
            when (importedResult) {
                is SingleImportResult.Success -> {
                    val importedBook = importedResult.book
                    val existing = existingBooksProvider().firstOrNull {
                        it.bookId == importedBook.bookId ||
                            (!it.partialHash.isNullOrBlank() && it.partialHash == importedBook.partialHash)
                    }
                    if (existing != null) {
                        return@withContext OpdsDownloadImportResult.Imported(
                            book = existing,
                            alreadyOnBookshelf = true,
                        )
                    }
                    val targetFile = importedBook.localPath?.let { File(it) }
                    val coverUri = if (importedBook.format == BookFormat.EPUB && targetFile != null && targetFile.isFile) {
                        runCatching { coverExtractor(importedBook.bookId, targetFile) }.getOrNull()
                    } else {
                        null
                    }
                    val finalBook = importedBook.copy(
                        title = importedBook.title.ifBlank { entry.title },
                        author = if (importedBook.author.isBlank() || importedBook.author.startsWith("本地")) {
                            entry.author.ifBlank { importedBook.author }
                        } else {
                            importedBook.author
                        },
                        coverUri = coverUri ?: importedBook.coverUri,
                    )
                    upsertBook(finalBook, true)
                    OpdsDownloadImportResult.Imported(
                        book = finalBook,
                        alreadyOnBookshelf = false,
                    )
                }
                is SingleImportResult.Unsupported -> OpdsDownloadImportResult.Failure(importedResult.reason)
                is SingleImportResult.Failed -> OpdsDownloadImportResult.Failure(importedResult.reason)
            }
        } finally {
            tempFile.delete()
        }
    }
}
