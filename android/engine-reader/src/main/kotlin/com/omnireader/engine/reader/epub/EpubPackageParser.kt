package com.omnireader.engine.reader.epub

import java.io.File
import java.net.URLDecoder
import java.util.zip.ZipEntry
import java.util.zip.ZipFile

data class EpubManifestItem(
    val id: String,
    val href: String,
    val mediaType: String,
    val properties: String? = null,
)

data class EpubSpineItem(
    val index: Int,
    val idref: String,
    val href: String,
    val mediaType: String,
)

data class EpubTocItem(
    val title: String,
    val href: String,
    val spineIndex: Int,
    val fragment: String? = null,
)

data class ResolvedEpubHref(
    val path: String,
    val fragment: String?,
)

data class EpubPackage(
    val opfPath: String,
    val title: String,
    val author: String,
    val coverHref: String?,
    val manifest: Map<String, EpubManifestItem>,
    val spine: List<EpubSpineItem>,
    val toc: List<EpubTocItem>,
)

/**
 * Pure Kotlin EPUB 2/3 container parser (container.xml -> OPF -> nav.xhtml / toc.ncx)
 * with zero Android framework dependencies so it runs offline on the JVM.
 */
object EpubPackageParser {
    private val ROOTFILE_REGEX = Regex("""full-path\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val TITLE_REGEX = Regex("""<dc:title(?:\s+[^>]*)?>([^<]+)</dc:title>""", RegexOption.IGNORE_CASE)
    private val CREATOR_REGEX = Regex("""<dc:creator(?:\s+[^>]*)?>([^<]+)</dc:creator>""", RegexOption.IGNORE_CASE)
    private val ITEM_TAG_REGEX = Regex("""<item\s+([^>]+)/?>""", RegexOption.IGNORE_CASE)
    private val META_TAG_REGEX = Regex("""<meta\s+([^>]+)/?>""", RegexOption.IGNORE_CASE)
    private val ITEMREF_REGEX = Regex("""<itemref\s+[^>]*idref\s*=\s*["']([^"']+)["'][^>]*>""", RegexOption.IGNORE_CASE)
    private val SPINE_TOC_REGEX = Regex("""<spine[^>]*toc\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val ATTR_REGEX = Regex("""([A-Za-z0-9:_-]+)\s*=\s*["']([^"']*)["']""")
    private val NAV_LINK_REGEX = Regex("""<a\s+[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>""", RegexOption.IGNORE_CASE)
    private val NCX_POINT_REGEX = Regex("""<navPoint[^>]*>([\s\S]*?)</navPoint>""", RegexOption.IGNORE_CASE)
    private val NCX_TEXT_REGEX = Regex("""<text(?:\s+[^>]*)?>([\s\S]*?)</text>""", RegexOption.IGNORE_CASE)
    private val NCX_CONTENT_REGEX = Regex("""<content\s+[^>]*src\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val CDATA_REGEX = Regex("""<!\[CDATA\[([\s\S]*?)]]>""")
    private val TAG_STRIP_REGEX = Regex("""<[^>]+>""")

    fun parseContainerXml(containerXml: String): String {
        val match = ROOTFILE_REGEX.find(containerXml)
            ?: error("META-INF/container.xml missing rootfile full-path")
        return normalizeResourcePath(match.groupValues[1].trim())
    }

    fun safeUrlDecode(raw: String): String {
        if (!raw.contains('%')) return raw
        return runCatching {
            // Preserve literal '+' (URLDecoder converts '+' to space in query strings)
            URLDecoder.decode(raw.replace("+", "%2B"), "UTF-8")
        }.getOrDefault(raw)
    }

    /**
     * Strips optional virtual origin, `#fragment`, and `?query`, URL-decodes UTF-8 percent sequences,
     * and collapses `.` / `..` segments cleanly.
     */
    fun normalizeResourcePath(
        rawUrlOrPath: String,
        virtualOrigin: String = EpubReaderEngine.VIRTUAL_ORIGIN,
    ): String {
        var value = rawUrlOrPath.trim()
        if (value.startsWith(virtualOrigin)) {
            value = value.removePrefix(virtualOrigin)
        }
        val hashIdx = value.indexOf('#')
        if (hashIdx >= 0) value = value.substring(0, hashIdx)
        val queryIdx = value.indexOf('?')
        if (queryIdx >= 0) value = value.substring(0, queryIdx)
        value = safeUrlDecode(value).replace('\\', '/')

        val parts = mutableListOf<String>()
        for (seg in value.split('/')) {
            when (seg) {
                "", "." -> Unit
                ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.lastIndex)
                else -> parts.add(seg)
            }
        }
        return parts.joinToString("/")
    }

    fun resolveTocHref(baseFilePath: String, rawHref: String): ResolvedEpubHref {
        val trimmed = rawHref.trim()
        val hashIdx = trimmed.indexOf('#')
        val withoutHash = if (hashIdx >= 0) trimmed.substring(0, hashIdx) else trimmed
        val rawFragment = if (hashIdx >= 0) trimmed.substring(hashIdx + 1) else ""
        val fragment = rawFragment.takeIf { it.isNotEmpty() }?.let { safeUrlDecode(it) }

        val queryIdx = withoutHash.indexOf('?')
        val pathPart = if (queryIdx >= 0) withoutHash.substring(0, queryIdx) else withoutHash
        val decodedBase = safeUrlDecode(baseFilePath).replace('\\', '/')
        val cleanRel = safeUrlDecode(pathPart).replace('\\', '/')
        val combined = if (cleanRel.isEmpty()) {
            decodedBase
        } else {
            val baseDir = decodedBase.substringBeforeLast('/', "")
            if (cleanRel.startsWith('/') || baseDir.isEmpty()) cleanRel else "$baseDir/$cleanRel"
        }
        return ResolvedEpubHref(
            path = normalizeResourcePath(combined),
            fragment = fragment,
        )
    }

    fun resolveRelativePath(baseFilePath: String, relativeHref: String): String =
        resolveTocHref(baseFilePath, relativeHref).path

    fun matchSpineIndex(spineHrefs: List<String>, targetPath: String): Int {
        val normalizedTarget = normalizeResourcePath(targetPath)
        val normalizedSpines = spineHrefs.map { normalizeResourcePath(it) }

        // 1. Exact decoded path match
        normalizedSpines.indexOfFirst { it == normalizedTarget }.let { if (it >= 0) return it }

        // 2. Case-insensitive path match
        val lowerTarget = normalizedTarget.lowercase()
        normalizedSpines.indexOfFirst { it.lowercase() == lowerTarget }.let { if (it >= 0) return it }

        // 3. Unique basename fallback
        val targetFile = lowerTarget.substringAfterLast('/', lowerTarget)
        if (targetFile.isNotEmpty()) {
            var matchedIdx = -1
            var count = 0
            for (i in normalizedSpines.indices) {
                val sFile = normalizedSpines[i].lowercase().substringAfterLast('/', normalizedSpines[i].lowercase())
                if (sFile == targetFile) {
                    matchedIdx = i
                    count++
                }
            }
            if (count == 1) return matchedIdx
        }
        return -1
    }

    fun findZipEntry(zip: ZipFile, rawPath: String): ZipEntry? {
        val normalized = normalizeResourcePath(rawPath)
        zip.getEntry(normalized)?.let { return it }
        zip.getEntry("/$normalized")?.let { return it }
        val trimmedRaw = rawPath.substringBefore('#').substringBefore('?').trimStart('/')
        if (trimmedRaw != normalized) {
            zip.getEntry(trimmedRaw)?.let { return it }
        }
        val lowerTarget = normalized.lowercase()
        val entries = zip.entries()
        while (entries.hasMoreElements()) {
            val candidate = entries.nextElement()
            val candidateNorm = normalizeResourcePath(candidate.name)
            if (candidateNorm == normalized || candidateNorm.lowercase() == lowerTarget) {
                return candidate
            }
        }
        return null
    }

    fun parsePackage(
        containerXml: String,
        opfXml: String,
        tocXml: String? = null,
        fallbackNcxXml: String? = null,
    ): EpubPackage {
        val opfPath = parseContainerXml(containerXml)
        val title = TITLE_REGEX.find(opfXml)?.groupValues?.get(1)?.trim().orEmpty().ifEmpty { "未命名 EPUB" }
        val author = CREATOR_REGEX.find(opfXml)?.groupValues?.get(1)?.trim().orEmpty()

        val manifest = linkedMapOf<String, EpubManifestItem>()
        var navItem: EpubManifestItem? = null
        var coverItem: EpubManifestItem? = null

        for (match in ITEM_TAG_REGEX.findAll(opfXml)) {
            val attrs = parseAttributes(match.groupValues[1])
            val id = attrs["id"] ?: continue
            val href = attrs["href"] ?: continue
            val mediaType = attrs["media-type"] ?: "application/octet-stream"
            val props = attrs["properties"]
            val resolvedHref = resolveRelativePath(opfPath, href)
            val item = EpubManifestItem(id = id, href = resolvedHref, mediaType = mediaType, properties = props)
            manifest[id] = item
            if (props?.split(' ')?.contains("nav") == true) {
                navItem = item
            }
            if (props?.split(' ')?.contains("cover-image") == true) {
                coverItem = item
            }
        }

        if (coverItem == null) {
            var metaCoverId: String? = null
            for (match in META_TAG_REGEX.findAll(opfXml)) {
                val attrs = parseAttributes(match.groupValues[1])
                if (attrs["name"]?.equals("cover", ignoreCase = true) == true) {
                    val contentVal = attrs["content"]?.trim()
                    if (!contentVal.isNullOrEmpty()) {
                        metaCoverId = contentVal
                        break
                    }
                }
            }
            if (metaCoverId != null) {
                coverItem = manifest[metaCoverId]
                    ?: manifest.values.firstOrNull { it.id.equals(metaCoverId, ignoreCase = true) }
            }
        }
        if (coverItem == null) {
            coverItem = manifest.values.firstOrNull { item ->
                val isImage = item.mediaType.startsWith("image/", ignoreCase = true) &&
                    !item.mediaType.contains("svg", ignoreCase = true)
                isImage && (item.id.contains("cover", ignoreCase = true) || item.href.contains("cover", ignoreCase = true))
            }
        }
        if (coverItem == null) {
            coverItem = manifest.values.firstOrNull { item ->
                val mt = item.mediaType.lowercase()
                mt == "image/jpeg" || mt == "image/jpg" || mt == "image/png" || mt == "image/webp"
            }
        }

        val spine = mutableListOf<EpubSpineItem>()
        for (match in ITEMREF_REGEX.findAll(opfXml)) {
            val idref = match.groupValues[1].trim()
            val item = manifest[idref] ?: continue
            spine.add(
                EpubSpineItem(
                    index = spine.size,
                    idref = idref,
                    href = item.href,
                    mediaType = item.mediaType,
                )
            )
        }

        val ncxId = SPINE_TOC_REGEX.find(opfXml)?.groupValues?.get(1)?.trim()
        val ncxFallback = ncxId?.let { manifest[it] } ?: manifest.values.firstOrNull {
            it.mediaType.contains("dtbncx", ignoreCase = true) || it.href.endsWith(".ncx", ignoreCase = true)
        }
        val tocBasePath = when {
            !tocXml.isNullOrBlank() && tocXml.contains("<navMap", ignoreCase = true) -> ncxFallback?.href ?: navItem?.href ?: opfPath
            else -> navItem?.href ?: ncxFallback?.href ?: opfPath
        }
        val parsedToc = if (!tocXml.isNullOrBlank()) {
            val primary = if (tocXml.contains("<navMap", ignoreCase = true)) {
                parseNcxXml(tocXml, tocBasePath, spine)
            } else {
                parseNavXhtml(tocXml, tocBasePath, spine)
            }
            if (primary.isNotEmpty()) {
                primary
            } else if (!fallbackNcxXml.isNullOrBlank()) {
                parseNcxXml(fallbackNcxXml, ncxFallback?.href ?: opfPath, spine)
            } else {
                emptyList()
            }
        } else if (!fallbackNcxXml.isNullOrBlank()) {
            parseNcxXml(fallbackNcxXml, ncxFallback?.href ?: opfPath, spine)
        } else {
            emptyList()
        }
        val toc = parsedToc.ifEmpty {
            spine.map { EpubTocItem(title = "第 ${it.index + 1} 章", href = it.href, spineIndex = it.index) }
        }

        return EpubPackage(
            opfPath = opfPath,
            title = title,
            author = author,
            coverHref = coverItem?.href,
            manifest = manifest,
            spine = spine,
            toc = toc,
        )
    }

    fun parseFromZipFile(epubFile: File): EpubPackage {
        ZipFile(epubFile).use { zip ->
            val containerXml = readZipEntryText(zip, "META-INF/container.xml")
                ?: error("Invalid EPUB: missing META-INF/container.xml")
            val opfPath = parseContainerXml(containerXml)
            val opfXml = readZipEntryText(zip, opfPath)
                ?: error("Invalid EPUB: missing OPF at $opfPath")
            val preliminary = parsePackage(containerXml, opfXml, tocXml = null)
            val navItem = preliminary.manifest.values.firstOrNull {
                it.properties?.split(Regex("\\s+"))?.contains("nav") == true
            }
            val ncxId = SPINE_TOC_REGEX.find(opfXml)?.groupValues?.get(1)?.trim()
            val ncxItem = ncxId?.let { preliminary.manifest[it] } ?: preliminary.manifest.values.firstOrNull {
                it.mediaType.contains("dtbncx", ignoreCase = true) || it.href.endsWith(".ncx", ignoreCase = true)
            }
            val navXml = navItem?.let { readZipEntryText(zip, it.href) }
            val ncxXml = ncxItem?.let { readZipEntryText(zip, it.href) }
            val primaryTocXml = navXml ?: ncxXml
            val fallbackNcx = if (navXml != null) ncxXml else null
            return parsePackage(containerXml, opfXml, tocXml = primaryTocXml, fallbackNcxXml = fallbackNcx)
        }
    }

    fun guessMimeType(path: String): String {
        val cleanPath = path.substringBefore('#').substringBefore('?')
        val lower = cleanPath.lowercase()
        return when {
            lower.endsWith(".xhtml") || lower.endsWith(".html") || lower.endsWith(".htm") -> "application/xhtml+xml"
            lower.endsWith(".css") -> "text/css"
            lower.endsWith(".js") -> "application/javascript"
            lower.endsWith(".jpg") || lower.endsWith(".jpeg") -> "image/jpeg"
            lower.endsWith(".png") -> "image/png"
            lower.endsWith(".gif") -> "image/gif"
            lower.endsWith(".webp") -> "image/webp"
            lower.endsWith(".svg") -> "image/svg+xml"
            lower.endsWith(".woff2") -> "font/woff2"
            lower.endsWith(".woff") -> "font/woff"
            lower.endsWith(".ttf") -> "font/ttf"
            lower.endsWith(".otf") -> "font/otf"
            lower.endsWith(".xml") || lower.endsWith(".opf") || lower.endsWith(".ncx") -> "application/xml"
            else -> "application/octet-stream"
        }
    }

    private fun unescapeXmlEntities(raw: String): String {
        if (!raw.contains('&')) return raw
        return raw
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace("&#39;", "'")
            .replace("&nbsp;", " ")
    }

    private fun parseNavXhtml(navXml: String, navPath: String, spine: List<EpubSpineItem>): List<EpubTocItem> {
        val spineHrefs = spine.map { it.href }
        val tocNavRegex = Regex(
            """(?is)<nav\b[^>]*(?:(?:[a-zA-Z0-9_-]+:)?type\s*=\s*["'][^"']*\btoc\b[^"']*["']|role\s*=\s*["'][^"']*\bdoc-toc\b[^"']*["'])[^>]*>([\s\S]*?)</nav>""",
        )
        val scanScope = tocNavRegex.find(navXml)?.groupValues?.get(1) ?: navXml
        val items = mutableListOf<EpubTocItem>()
        for (match in NAV_LINK_REGEX.findAll(scanScope)) {
            val rawHref = unescapeXmlEntities(match.groupValues[1].trim())
            val label = unescapeXmlEntities(TAG_STRIP_REGEX.replace(match.groupValues[2], "").trim())
            if (label.isEmpty() || rawHref.isEmpty()) continue
            val lowerHref = rawHref.lowercase()
            if (lowerHref.startsWith("http://") || lowerHref.startsWith("https://") || lowerHref.startsWith("mailto:")) {
                continue
            }
            val resolved = resolveTocHref(navPath, rawHref)
            val spineIdx = matchSpineIndex(spineHrefs, resolved.path)
            if (spineIdx < 0) continue
            items.add(EpubTocItem(title = label, href = resolved.path, spineIndex = spineIdx, fragment = resolved.fragment))
        }
        return items
    }

    private fun parseNcxXml(ncxXml: String, ncxPath: String, spine: List<EpubSpineItem>): List<EpubTocItem> {
        val spineHrefs = spine.map { it.href }
        val items = mutableListOf<EpubTocItem>()
        // Nesting-aware scan: extract each <navPoint>'s own <navLabel>/<content> before any child <navPoint>
        val openTagRegex = Regex("""(?i)<navPoint\b[^>]*>""")
        val closeOrChildRegex = Regex("""(?i)<navPoint\b[^>]*>|</navPoint>""")
        for (openMatch in openTagRegex.findAll(ncxXml)) {
            val startIdx = openMatch.range.last + 1
            val nextBoundary = closeOrChildRegex.find(ncxXml, startIdx)
            val endIdx = nextBoundary?.range?.first ?: ncxXml.length
            if (endIdx <= startIdx) continue
            val ownSlice = ncxXml.substring(startIdx, endIdx)
            val rawText = NCX_TEXT_REGEX.find(ownSlice)?.groupValues?.get(1)?.trim().orEmpty()
            val strippedCdata = CDATA_REGEX.replace(rawText, "$1")
            val title = unescapeXmlEntities(TAG_STRIP_REGEX.replace(strippedCdata, "")).trim()
            val src = unescapeXmlEntities(NCX_CONTENT_REGEX.find(ownSlice)?.groupValues?.get(1)?.trim().orEmpty())
            if (title.isEmpty() || src.isEmpty()) continue
            val resolved = resolveTocHref(ncxPath, src)
            val spineIdx = matchSpineIndex(spineHrefs, resolved.path)
            if (spineIdx < 0) continue
            items.add(EpubTocItem(title = title, href = resolved.path, spineIndex = spineIdx, fragment = resolved.fragment))
        }
        return items
    }

    private fun parseAttributes(attrText: String): Map<String, String> {
        val map = mutableMapOf<String, String>()
        for (m in ATTR_REGEX.findAll(attrText)) {
            map[m.groupValues[1].lowercase()] = m.groupValues[2]
        }
        return map
    }

    private fun readZipEntryText(zip: ZipFile, entryPath: String): String? {
        val entry = findZipEntry(zip, entryPath) ?: return null
        val maxBytes = 16 * 1024 * 1024
        return zip.getInputStream(entry).use { input ->
            val out = java.io.ByteArrayOutputStream()
            val buf = ByteArray(16384)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > maxBytes) error("EPUB 元数据条目超过 16MB 安全上限：$entryPath")
                out.write(buf, 0, n)
            }
            out.toByteArray().toString(Charsets.UTF_8)
        }
    }
}
