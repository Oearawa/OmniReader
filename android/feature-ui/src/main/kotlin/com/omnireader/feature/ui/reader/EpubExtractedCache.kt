package com.omnireader.feature.ui.reader

import android.util.LruCache
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.CachePolicy
import com.omnireader.core.model.DiskCacheLruManager
import com.omnireader.core.model.JavaDirCacheFileSystem
import com.omnireader.engine.reader.epub.EpubPackage
import com.omnireader.engine.reader.epub.EpubPackageParser
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.ReflowableBookUnpacker
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipFile

data class ResolvedEpubResource(
    val relPath: String,
    val file: File?,
    val mimeType: String,
    val encoding: String?,
    val isHtmlDocument: Boolean,
    val responseHeaders: Map<String, String>,
)

data class CachedEpubResource(
    val bytes: ByteArray,
    val mimeType: String,
    val encoding: String?,
    val responseHeaders: Map<String, String>,
)

/**
 * Bounded per-book in-memory LRU cache (default 20 MiB) for extracted EPUB XHTML, CSS,
 * font, and image resources so `shouldInterceptRequest` hits memory instead of disk I/O.
 */
class EpubMemoryResourceCache(
    maxBytes: Int = DEFAULT_MAX_BYTES,
) {
    private val lru = object : LruCache<String, CachedEpubResource>(maxBytes.coerceAtLeast(1024)) {
        override fun sizeOf(key: String, value: CachedEpubResource): Int = value.bytes.size.coerceAtLeast(1)
    }

    fun get(entryPath: String): CachedEpubResource? = lru.get(entryPath)

    fun put(entryPath: String, resource: CachedEpubResource) {
        if (resource.bytes.isEmpty() || resource.bytes.size > MAX_SINGLE_ENTRY_BYTES) return
        lru.put(entryPath, resource)
    }

    fun clear() {
        lru.evictAll()
    }

    companion object {
        const val DEFAULT_MAX_BYTES: Int = 20 * 1024 * 1024
        const val MAX_SINGLE_ENTRY_BYTES: Int = 4 * 1024 * 1024
    }
}

sealed class EpubVirtualRoute {
    /** Non-virtual URLs (especially `blob:` and `data:` used by foliate-js iframes) MUST pass through as `null`. */
    object Passthrough : EpubVirtualRoute()

    /** Single-page host shell & vendored `foliate-js` ES modules under `/__omni__/`. */
    data class HostAsset(
        val assetRelativePath: String,
        val mimeType: String,
        val encoding: String?,
        val responseHeaders: Map<String, String>,
    ) : EpubVirtualRoute()

    /** Imported sandbox custom font file under `/__omni_fonts/`. */
    data class CustomFontFile(
        val fileName: String,
        val mimeType: String,
        val responseHeaders: Map<String, String>,
    ) : EpubVirtualRoute()

    /** Extracted EPUB archive resources under `/book/` (or legacy root paths). */
    data class BookFile(
        val entryPath: String,
    ) : EpubVirtualRoute()
}

/**
 * Extracts an EPUB ZIP archive into `cacheDir/epub/<safeBookId>/` off the main thread,
 * integrates with `DiskCacheLruManager` (256 MiB / 20 entries default policy), and routes
 * `https://epub.omnireader.local` requests cleanly for `johnfactotum/foliate-js`:
 *  - `blob:` / `data:` / external origins -> `Passthrough` (return `null` in `shouldInterceptRequest`)
 *  - `/__omni__/<asset>` -> `assets/epub/<asset>` with exact `application/javascript` / `text/html` MIME + CORS
 *  - `/__omni_fonts/<fileName>` -> `filesDir/fonts/<fileName>` with `font/ttf` / `font/otf` + CORS
 *  - `/book/<entry>` -> extracted EPUB archive files with `encoding = null` for binary images/fonts + CORS
 */
object EpubExtractedCache {
    private const val MARKER_FILE_NAME = ".omni_extracted_ok"
    private const val OMNI_PREFIX = "__omni__/"
    private const val CUSTOM_FONTS_PREFIX = "__omni_fonts/"
    private const val BOOK_PREFIX = "book/"
    private val SAFE_KEY_REGEX = Regex("[^A-Za-z0-9._-]")

    val DEFAULT_CORS_HEADERS: Map<String, String> = mapOf(
        "Access-Control-Allow-Origin" to "*",
        "Cache-Control" to "no-cache",
    )

    fun sanitizeBookId(bookId: String): String =
        SAFE_KEY_REGEX.replace(bookId, "_").ifBlank { "epub_book" }

    fun classifyVirtualRoute(
        requestUrl: String,
        virtualOrigin: String = EpubReaderEngine.VIRTUAL_ORIGIN,
    ): EpubVirtualRoute {
        val originPrefix = "${virtualOrigin.trimEnd('/')}/"
        if (!requestUrl.startsWith(originPrefix)) {
            return EpubVirtualRoute.Passthrough
        }
        val normalized = EpubPackageParser.normalizeResourcePath(requestUrl, virtualOrigin)
        if (normalized.startsWith(OMNI_PREFIX)) {
            val subPath = normalized.removePrefix(OMNI_PREFIX)
            val mime = guessHostAssetMime(subPath)
            val encoding = if (isTextMime(mime)) "UTF-8" else null
            return EpubVirtualRoute.HostAsset(
                assetRelativePath = subPath,
                mimeType = mime,
                encoding = encoding,
                responseHeaders = DEFAULT_CORS_HEADERS,
            )
        }
        if (normalized.startsWith(CUSTOM_FONTS_PREFIX)) {
            val rawName = normalized.removePrefix(CUSTOM_FONTS_PREFIX)
            val safeName = rawName.substringAfterLast('/')
            val lower = safeName.lowercase()
            val valid = safeName.isNotBlank() && !safeName.contains("..") &&
                (lower.endsWith(".ttf") || lower.endsWith(".otf"))
            val mime = if (lower.endsWith(".otf")) "font/otf" else "font/ttf"
            return EpubVirtualRoute.CustomFontFile(
                fileName = if (valid) safeName else "",
                mimeType = mime,
                responseHeaders = DEFAULT_CORS_HEADERS,
            )
        }
        if (normalized.startsWith(BOOK_PREFIX)) {
            return EpubVirtualRoute.BookFile(entryPath = normalized.removePrefix(BOOK_PREFIX))
        }
        return EpubVirtualRoute.BookFile(entryPath = normalized)
    }

    fun createLruManager(
        cacheDir: File,
        policy: CachePolicy = CachePolicy(),
    ): DiskCacheLruManager {
        val epubRoot = File(cacheDir, "epub")
        if (!epubRoot.exists()) epubRoot.mkdirs()
        val manager = DiskCacheLruManager(
            maxBytes = policy.epubExtractMaxBytes,
            maxEntries = policy.epubExtractMaxEntries,
            fs = JavaDirCacheFileSystem(epubRoot),
        )
        epubRoot.listFiles()?.filter { it.isDirectory }?.forEach { dir ->
            manager.recordEntry(
                key = dir.name,
                sizeBytes = computeDirectorySize(dir),
                lastAccessedAt = dir.lastModified(),
            )
        }
        return manager
    }

    fun extractIfNeeded(
        epubFile: File,
        cacheDir: File,
        bookId: String,
        lruManager: DiskCacheLruManager? = null,
        nowMs: Long = System.currentTimeMillis(),
        format: BookFormat = BookFormat.EPUB,
        fallbackTitle: String = "",
    ): File {
        val safeKey = sanitizeBookId(bookId)
        val epubRoot = File(cacheDir, "epub")
        if (!epubRoot.exists()) epubRoot.mkdirs()
        val targetDir = File(epubRoot, safeKey)
        val markerFile = File(targetDir, MARKER_FILE_NAME)
        val expectedSignature = "${epubFile.length()}:${epubFile.lastModified()}:${format.name}"

        lruManager?.pin(safeKey)

        val alreadyExtracted = targetDir.isDirectory &&
            markerFile.isFile &&
            runCatching { markerFile.readText(Charsets.UTF_8).trim() }.getOrNull() == expectedSignature &&
            File(targetDir, "META-INF/container.xml").isFile

        if (alreadyExtracted) {
            targetDir.setLastModified(nowMs)
            // Avoid expensive recursive directory-tree walk on every warm reopen
            lruManager?.recordEntry(safeKey, epubFile.length().coerceAtLeast(1L), nowMs)
            lruManager?.touch(safeKey, nowMs)
            return targetDir
        }

        if (targetDir.exists()) {
            targetDir.deleteRecursively()
        }
        targetDir.mkdirs()

        when (format) {
            BookFormat.MOBI, BookFormat.AZW3 -> {
                ReflowableBookUnpacker.unpackMobiFileToEpubDir(epubFile, targetDir, fallbackTitle)
            }
            BookFormat.FB2 -> {
                ReflowableBookUnpacker.unpackFb2FileToEpubDir(epubFile, targetDir, fallbackTitle)
            }
            else -> {
                val canonicalRoot = targetDir.canonicalFile.toPath()
                ZipFile(epubFile).use { zip ->
                    val entries = zip.entries()
                    val buffer = ByteArray(8192)
                    while (entries.hasMoreElements()) {
                        val entry = entries.nextElement()
                        val normalized = EpubPackageParser.normalizeResourcePath(entry.name)
                        if (normalized.isEmpty()) continue
                        val outFile = File(targetDir, normalized)
                        val canonicalOut = outFile.canonicalFile.toPath()
                        if (!canonicalOut.startsWith(canonicalRoot)) {
                            // Guard against zip-slip path traversal
                            continue
                        }
                        if (entry.isDirectory) {
                            outFile.mkdirs()
                        } else {
                            outFile.parentFile?.mkdirs()
                            zip.getInputStream(entry).use { input ->
                                FileOutputStream(outFile).use { output ->
                                    while (true) {
                                        val read = input.read(buffer)
                                        if (read <= 0) break
                                        output.write(buffer, 0, read)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        markerFile.writeText(expectedSignature, Charsets.UTF_8)
        targetDir.setLastModified(nowMs)
        lruManager?.recordEntry(safeKey, computeDirectorySize(targetDir), nowMs)
        lruManager?.evictIfNeeded()
        return targetDir
    }

    fun parsePackageFromExtractedDir(extractedDir: File): EpubPackage? {
        val containerFile = findExtractedFile(extractedDir, "META-INF/container.xml") ?: return null
        val containerXml = runCatching { containerFile.readText(Charsets.UTF_8) }.getOrNull() ?: return null
        val preliminary = EpubPackageParser.parsePackage(containerXml, "<package></package>", null)
        val opfFile = findExtractedFile(extractedDir, preliminary.opfPath) ?: return null
        val opfXml = runCatching { opfFile.readText(Charsets.UTF_8) }.getOrNull() ?: return null
        val withManifest = EpubPackageParser.parsePackage(containerXml, opfXml, null)
        val navItem = withManifest.manifest.values.firstOrNull {
            it.properties?.split(Regex("\\s+"))?.contains("nav") == true
        }
        val ncxItem = withManifest.manifest.values.firstOrNull {
            it.mediaType.lowercase().contains("dtbncx") || it.href.lowercase().endsWith(".ncx")
        }
        val navXml = navItem?.let { item ->
            findExtractedFile(extractedDir, item.href)?.let { f ->
                runCatching { f.readText(Charsets.UTF_8) }.getOrNull()
            }
        }
        val ncxXml = ncxItem?.let { item ->
            findExtractedFile(extractedDir, item.href)?.let { f ->
                runCatching { f.readText(Charsets.UTF_8) }.getOrNull()
            }
        }
        val primaryTocXml = navXml ?: ncxXml
        val fallbackNcxXml = if (navXml != null) ncxXml else null
        return EpubPackageParser.parsePackage(containerXml, opfXml, primaryTocXml, fallbackNcxXml)
    }

    fun cacheCoverFromExtractedDir(
        filesDir: File,
        bookId: String,
        extractedDir: File,
        pkg: EpubPackage,
    ): String? {
        val coverHref = pkg.coverHref
            ?: pkg.manifest["cover-image"]?.href
            ?: pkg.manifest.values.firstOrNull { it.properties?.split(Regex("\\s+"))?.contains("cover-image") == true }?.href
            ?: pkg.manifest.values.firstOrNull { it.mediaType.lowercase().startsWith("image/") }?.href
            ?: return null
        val srcFile = findExtractedFile(extractedDir, coverHref) ?: return null
        val ext = srcFile.extension.lowercase().ifBlank { "jpg" }
        val coversDir = File(filesDir, "covers")
        if (!coversDir.exists()) coversDir.mkdirs()
        val destFile = File(coversDir, "${sanitizeBookId(bookId)}.$ext")
        return runCatching {
            srcFile.copyTo(destFile, overwrite = true)
            destFile.absolutePath
        }.getOrNull()
    }

    /**
     * Resolves an EPUB archive file for `foliate-js` `/book/` fetch requests:
     * preserves exact EPUB MIME (`application/oebps-package+xml`, `application/xhtml+xml`, `image/jpeg`, etc.)
     * and sets `encoding = null` for all binary assets (images, fonts, audio, octet-stream).
     */
    fun resolveRawBookEntry(
        extractedDir: File,
        entryPath: String,
    ): ResolvedEpubResource {
        val relPath = EpubPackageParser.normalizeResourcePath(entryPath)
        val exactMime = guessExactBookMime(relPath)
        val isHtml = exactMime == "application/xhtml+xml" || exactMime == "text/html"
        val encoding = if (isTextMime(exactMime)) "UTF-8" else null
        val file = findExtractedFile(extractedDir, relPath)

        return ResolvedEpubResource(
            relPath = relPath,
            file = file,
            mimeType = exactMime,
            encoding = encoding,
            isHtmlDocument = isHtml,
            responseHeaders = DEFAULT_CORS_HEADERS,
        )
    }

    fun resolveResource(
        extractedDir: File,
        requestUrl: String,
        virtualOrigin: String = EpubReaderEngine.VIRTUAL_ORIGIN,
    ): ResolvedEpubResource {
        val rawPath = EpubPackageParser.normalizeResourcePath(requestUrl, virtualOrigin)
        val relPath = rawPath.removePrefix(BOOK_PREFIX)
        val rawMime = EpubPackageParser.guessMimeType(relPath)
        val isHtml = rawMime == "application/xhtml+xml" ||
            relPath.endsWith(".html", ignoreCase = true) ||
            relPath.endsWith(".htm", ignoreCase = true) ||
            relPath.endsWith(".xhtml", ignoreCase = true)
        val isUtf8Text = isHtml ||
            rawMime.startsWith("text/") ||
            rawMime == "application/javascript" ||
            rawMime == "application/xml"

        val responseMime = if (isHtml) "text/html" else rawMime
        val encoding = if (isUtf8Text) "UTF-8" else null
        val file = findExtractedFile(extractedDir, relPath)

        return ResolvedEpubResource(
            relPath = relPath,
            file = file,
            mimeType = responseMime,
            encoding = encoding,
            isHtmlDocument = isHtml,
            responseHeaders = DEFAULT_CORS_HEADERS,
        )
    }

    fun findExtractedFile(rootDir: File, relPath: String): File? {
        val clean = relPath.trimStart('/')
        if (clean.isEmpty()) return null
        val canonicalRoot = rootDir.canonicalFile.toPath()

        val direct = File(rootDir, clean)
        if (direct.isFile && direct.canonicalFile.toPath().startsWith(canonicalRoot)) {
            return direct
        }

        // Case-insensitive segment walk for EPUB archives with mixed-case hrefs (e.g. Images/ vs images/)
        var current = rootDir
        for (segment in clean.split('/')) {
            if (segment.isEmpty()) continue
            val exact = File(current, segment)
            if (exact.exists()) {
                current = exact
                continue
            }
            val match = current.listFiles()?.firstOrNull { it.name.equals(segment, ignoreCase = true) }
                ?: return null
            current = match
        }
        return if (current.isFile && current.canonicalFile.toPath().startsWith(canonicalRoot)) current else null
    }

    fun buildMissingChapterFallbackHtml(relPath: String): String {
        val safePath = relPath.replace("<", "&lt;").replace(">", "&gt;")
        return """<!DOCTYPE html><html><head><meta charset="utf-8"/></head><body><h3>章节资源缺失</h3><p>未在 EPUB 包内找到资源：$safePath</p><p>请点击目录选择其他章节或翻页继续阅读。</p></body></html>"""
    }

    fun injectRuntimeScript(xhtml: String): String {
        val scriptTag = """<script src="${EpubReaderEngine.RUNTIME_SCRIPT_PATH}"></script><script>(function(){var ran=false;function boot(){if(ran)return;ran=true;if(window.OmniEpubRuntime){window.OmniEpubRuntime.init({});}}if(document.readyState==='complete'||document.readyState==='interactive'){setTimeout(boot,0);}else{document.addEventListener('DOMContentLoaded',boot);window.addEventListener('load',boot);}})();</script>"""
        val bodyClose = xhtml.lastIndexOf("</body>", ignoreCase = true)
        if (bodyClose >= 0) {
            return xhtml.substring(0, bodyClose) + scriptTag + xhtml.substring(bodyClose)
        }
        val headClose = xhtml.lastIndexOf("</head>", ignoreCase = true)
        if (headClose >= 0) {
            return xhtml.substring(0, headClose) + scriptTag + xhtml.substring(headClose)
        }
        return xhtml + scriptTag
    }

    private fun guessHostAssetMime(subPath: String): String {
        val lower = subPath.lowercase()
        return when {
            lower.endsWith(".html") || lower.endsWith(".htm") -> "text/html"
            lower.endsWith(".js") || lower.endsWith(".mjs") -> "application/javascript"
            lower.endsWith(".css") -> "text/css"
            lower.endsWith(".json") -> "application/json"
            lower.endsWith(".svg") -> "image/svg+xml"
            else -> "text/plain"
        }
    }

    private fun guessExactBookMime(relPath: String): String {
        val lower = relPath.lowercase()
        return when {
            lower.endsWith(".opf") -> "application/oebps-package+xml"
            lower.endsWith(".ncx") -> "application/x-dtbncx+xml"
            lower.endsWith(".html") || lower.endsWith(".htm") -> "text/html"
            lower.endsWith(".xhtml") -> "application/xhtml+xml"
            else -> EpubPackageParser.guessMimeType(relPath)
        }
    }

    private fun isTextMime(mime: String): Boolean =
        mime.startsWith("text/") ||
            mime == "application/javascript" ||
            mime == "application/json" ||
            mime == "application/xml" ||
            mime == "application/xhtml+xml" ||
            mime == "application/oebps-package+xml" ||
            mime == "application/x-dtbncx+xml"

    private fun computeDirectorySize(file: File): Long {
        if (!file.exists()) return 0L
        if (file.isFile) return file.length()
        val children = file.listFiles() ?: return 0L
        var total = 0L
        for (c in children) {
            total += computeDirectorySize(c)
        }
        return total
    }
}
