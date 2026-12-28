package com.omnireader.core.sync

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLDecoder

/**
 * Standard Android/JVM HTTP transport executing strictly on [Dispatchers.IO].
 * - Safely sets WebDAV verbs (`PROPFIND`, `MKCOL`) on both `HttpURLConnection` and Android's
 *   `DelegatingHttpsURLConnection` (walking inner `delegate` fields).
 * - Manually follows 301/302/307/308 redirects so `MKCOL`/`PROPFIND`/`PUT` are never
 *   silently downgraded to `GET`, while stripping `Authorization` on cross-origin redirects.
 */
class HttpUrlConnectionWebDavTransport(
    private val connectTimeoutMs: Int = 10_000,
    private val readTimeoutMs: Int = 15_000,
) : WebDavTransport {

    override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse =
        withContext(Dispatchers.IO) {
            var currentUrl = request.url
            var currentHeaders = request.headers
            var redirects = 0
            while (true) {
                val resp = executeSingle(request.copy(url = currentUrl, headers = currentHeaders))
                if (resp.statusCode in REDIRECT_CODES && redirects < MAX_REDIRECTS) {
                    val location = resp.headers.entries
                        .firstOrNull { it.key.equals("Location", ignoreCase = true) }
                        ?.value
                        ?.trim()
                        .orEmpty()
                    if (location.isNotEmpty()) {
                        val resolved = runCatching {
                            URI(currentUrl).resolve(location).toString()
                        }.getOrNull()
                        if (!resolved.isNullOrBlank() && resolved != currentUrl) {
                            if (!isSameOrigin(currentUrl, resolved)) {
                                currentHeaders = currentHeaders.filterKeys { !it.equals("Authorization", ignoreCase = true) }
                            }
                            currentUrl = resolved
                            redirects += 1
                            continue
                        }
                    }
                }
                return@withContext resp
            }
            @Suppress("UNREACHABLE_CODE")
            WebDavHttpResponse(statusCode = 0)
        }

    private fun executeSingle(request: WebDavHttpRequest): WebDavHttpResponse {
        val conn = (URL(request.url).openConnection() as HttpURLConnection).apply {
            connectTimeout = connectTimeoutMs
            readTimeout = readTimeoutMs
            instanceFollowRedirects = false
            useCaches = false
            setMethodSafely(this, request.method)
            for ((k, v) in request.headers) {
                setRequestProperty(k, v)
            }
            if (request.body != null) {
                doOutput = true
                setFixedLengthStreamingMode(request.body.size)
                outputStream.use { it.write(request.body) }
            } else if (request.method.equals("MKCOL", ignoreCase = true)) {
                setRequestProperty("Content-Length", "0")
            }
        }
        return try {
            val status = conn.responseCode
            val stream = if (status in 200..399) conn.inputStream else conn.errorStream
            val bodyBytes = stream?.use { it.readBytes() } ?: ByteArray(0)
            val respHeaders = conn.headerFields
                .filterKeys { it != null }
                .mapValues { (_, values) -> values.joinToString(", ") }
            WebDavHttpResponse(statusCode = status, body = bodyBytes, headers = respHeaders)
        } finally {
            conn.disconnect()
        }
    }

    private fun setMethodSafely(conn: HttpURLConnection, method: String) {
        try {
            conn.requestMethod = method
        } catch (_: IOException) {
            forceSetMethodField(conn, method)
        }
    }

    private fun forceSetMethodField(target: Any, method: String) {
        var cls: Class<*>? = target.javaClass
        while (cls != null) {
            try {
                val field = cls.getDeclaredField("method")
                field.isAccessible = true
                field.set(target, method)
            } catch (_: NoSuchFieldException) {
                // Keep walking superclass chain
            }
            try {
                val delegateField = cls.getDeclaredField("delegate")
                delegateField.isAccessible = true
                val delegateObj = delegateField.get(target)
                if (delegateObj != null && delegateObj !== target) {
                    forceSetMethodField(delegateObj, method)
                }
            } catch (_: NoSuchFieldException) {
                // No delegate on this class level
            }
            cls = cls.superclass
        }
    }

    companion object {
        private val REDIRECT_CODES = setOf(301, 302, 307, 308)
        private const val MAX_REDIRECTS = 3

        internal fun isSameOrigin(urlA: String, urlB: String): Boolean = runCatching {
            val a = URI(urlA)
            val b = URI(urlB)
            val schemeA = a.scheme?.lowercase() ?: return false
            val schemeB = b.scheme?.lowercase() ?: return false
            val hostA = a.host?.lowercase() ?: return false
            val hostB = b.host?.lowercase() ?: return false
            val portA = if (a.port > 0) a.port else defaultPort(schemeA)
            val portB = if (b.port > 0) b.port else defaultPort(schemeB)
            schemeA == schemeB && hostA == hostB && portA == portB
        }.getOrDefault(false)

        private fun defaultPort(scheme: String): Int = when (scheme) {
            "https" -> 443
            "http" -> 80
            else -> -1
        }
    }
}

/**
 * Standard WebDAV client supporting PROPFIND (Depth 0/1 + multi-namespace XML),
 * strict RFC 4918 MKCOL (trailing-slash retry + XML PROPFIND collection verification +
 * NAS root shared-folder discovery), GET (404 -> null), PUT (UTF-8 JSON), and probeConnection.
 */
class StandardWebDavClient(
    private val config: WebDavConfig,
    private val transport: WebDavTransport = HttpUrlConnectionWebDavTransport(),
) : WebDavClient {

    @Volatile
    private var lastError: String? = null

    override fun lastErrorMessage(): String? = lastError

    private fun baseHeaders(): MutableMap<String, String> = mutableMapOf(
        "Authorization" to WebDavLayout.encodeBasicAuthHeader(config.username, config.password),
        "User-Agent" to "OmniReader/1.1 (Android)",
    )

    private fun propfindBodyBytes(): ByteArray = PROPFIND_XML.toByteArray(Charsets.UTF_8)

    override suspend fun propfind(remotePath: String, depth: Int): List<String> {
        val headers = baseHeaders().apply {
            put("Depth", depth.toString())
            put("Content-Type", "application/xml; charset=utf-8")
        }
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "PROPFIND",
                url = WebDavLayout.buildUrl(config.baseUrl, remotePath),
                headers = headers,
                body = propfindBodyBytes(),
            )
        )
        if (resp.statusCode == 404) return emptyList()
        if (resp.statusCode !in 200..299) {
            throw IOException("PROPFIND failed with HTTP ${resp.statusCode}")
        }
        return parsePropfindHrefs(resp.body.toString(Charsets.UTF_8))
    }

    override suspend fun get(remotePath: String): ByteArray? {
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "GET",
                url = WebDavLayout.buildUrl(config.baseUrl, remotePath),
                headers = baseHeaders(),
            )
        )
        if (resp.statusCode == 404) return null
        if (resp.statusCode !in 200..299) {
            throw IOException("GET failed with HTTP ${resp.statusCode}")
        }
        return resp.body
    }

    override suspend fun put(remotePath: String, payload: ByteArray): Boolean {
        val headers = baseHeaders().apply {
            put("Content-Type", WebDavLayout.CONTENT_TYPE_JSON_UTF8)
        }
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "PUT",
                url = WebDavLayout.buildUrl(config.baseUrl, remotePath),
                headers = headers,
                body = payload,
            )
        )
        if (resp.statusCode !in 200..299) {
            lastError = "HTTP ${resp.statusCode}"
            return false
        }
        lastError = null
        return true
    }

    private suspend fun collectionExists(remotePath: String): Boolean {
        val url = WebDavLayout.buildUrl(config.baseUrl, remotePath).trimEnd('/') + "/"
        val resp = runCatching {
            transport.execute(
                WebDavHttpRequest(
                    method = "PROPFIND",
                    url = url,
                    headers = baseHeaders().apply {
                        put("Depth", "0")
                        put("Content-Type", "application/xml; charset=utf-8")
                    },
                    body = propfindBodyBytes(),
                )
            )
        }.getOrNull() ?: return false
        if (resp.statusCode !in 200..299) return false
        val xml = resp.body.toString(Charsets.UTF_8)
        if (xml.isBlank()) return true
        // When the server includes <resourcetype>, verify it actually describes a collection.
        return if (RESOURCE_TYPE_TAG_REGEX.containsMatchIn(xml)) {
            COLLECTION_TAG_REGEX.containsMatchIn(xml)
        } else {
            true
        }
    }

    override suspend fun mkcol(remotePath: String): Boolean {
        val baseUrlNoSlash = WebDavLayout.buildUrl(config.baseUrl, remotePath)
        val headers = baseHeaders().apply { put("Content-Length", "0") }
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "MKCOL",
                url = baseUrlNoSlash,
                headers = headers,
            )
        )
        if (resp.statusCode in MKCOL_SUCCESS_CODES) {
            lastError = null
            return true
        }
        // Retry once with trailing slash (required by strict RFC 4918 / Nginx / Apache mod_dav servers)
        val withSlash = baseUrlNoSlash.trimEnd('/') + "/"
        var finalStatus = resp.statusCode
        if (withSlash != baseUrlNoSlash) {
            val retryResp = runCatching {
                transport.execute(
                    WebDavHttpRequest(
                        method = "MKCOL",
                        url = withSlash,
                        headers = headers,
                    )
                )
            }.getOrNull()
            if (retryResp != null) {
                finalStatus = retryResp.statusCode
                if (retryResp.statusCode in MKCOL_SUCCESS_CODES) {
                    lastError = null
                    return true
                }
            }
        }
        // Per RFC 4918 & NAS/Alist quirks, 403/405/409/500 may mean the collection already exists
        // OR that MKCOL is forbidden on a root mount; always verify with PROPFIND Depth: 0.
        if (finalStatus in MKCOL_CHECK_EXISTS_CODES && collectionExists(remotePath)) {
            lastError = null
            return true
        }
        lastError = buildMkcolFailureDiagnostic(finalStatus)
        return false
    }

    private fun hasBaseUrlSubpath(): Boolean = runCatching {
        URI(config.baseUrl.trim()).path.orEmpty().trim('/').isNotEmpty()
    }.getOrDefault(false)

    private suspend fun buildMkcolFailureDiagnostic(statusCode: Int): String {
        if (!hasBaseUrlSubpath() && statusCode in MKCOL_CHECK_EXISTS_CODES) {
            val rootFolders = runCatching { discoverRootFolders() }.getOrDefault(emptyList())
            return if (rootFolders.isNotEmpty()) {
                val examples = rootFolders.take(3).joinToString(" 或 ") { "/$it" }
                "HTTP $statusCode（NAS 根目录不可建目录，请在服务器地址后加共享文件夹，如 $examples）"
            } else {
                "HTTP $statusCode（服务器根目录不可建目录，请在地址后加共享文件夹路径，如 /home 或 /books）"
            }
        }
        return when (statusCode) {
            301, 302, 307, 308 -> "HTTP $statusCode（重定向未完成，请检查服务器地址是否完整或协议是否正确）"
            401 -> "HTTP 401（账号或应用密码错误）"
            403 -> "HTTP 403（账号无该目录写入权限，请检查共享文件夹与 WebDAV 权限）"
            405 -> "HTTP 405（目标路径不支持创建目录，请确认填写的是有写入权限的目录）"
            409 -> "HTTP 409（父目录不存在，请先在网盘/NAS 中创建基础目录）"
            else -> "HTTP $statusCode"
        }
    }

    suspend fun discoverRootFolders(): List<String> {
        val headers = baseHeaders().apply {
            put("Depth", "1")
            put("Content-Type", "application/xml; charset=utf-8")
        }
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "PROPFIND",
                url = WebDavLayout.buildUrl(config.baseUrl, ""),
                headers = headers,
                body = propfindBodyBytes(),
            )
        )
        if (resp.statusCode !in 200..299) return emptyList()
        return parsePropfindCollections(resp.body.toString(Charsets.UTF_8))
    }

    override suspend fun ensureDirectories(segments: List<String>): Boolean {
        var current = ""
        for (seg in segments) {
            current = if (current.isEmpty()) seg else "$current/$seg"
            if (!mkcol(current)) {
                return false
            }
        }
        return true
    }

    override suspend fun testConnection(): Boolean {
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "PROPFIND",
                url = WebDavLayout.buildUrl(config.baseUrl, ""),
                headers = baseHeaders().apply {
                    put("Depth", "0")
                    put("Content-Type", "application/xml; charset=utf-8")
                },
                body = propfindBodyBytes(),
            )
        )
        if (resp.statusCode !in 200..299) {
            lastError = when (resp.statusCode) {
                401 -> "HTTP 401（账号或应用密码错误）"
                403 -> "HTTP 403（无访问权限）"
                404 -> "HTTP 404（路径不存在）"
                else -> "HTTP ${resp.statusCode}"
            }
            return false
        }
        lastError = null
        return true
    }

    override suspend fun probeConnection(): WebDavProbeResult {
        if (!testConnection()) {
            val detail = lastError?.let { " [$it]" }.orEmpty()
            return WebDavProbeResult(
                connected = false,
                needsSubpath = false,
                writable = false,
                folders = emptyList(),
                message = "连接失败，请检查地址与账号$detail",
            )
        }
        val hasSubpath = hasBaseUrlSubpath()
        if (ensureDirectories()) {
            return WebDavProbeResult(
                connected = true,
                needsSubpath = false,
                writable = true,
                folders = emptyList(),
                message = "连接成功，目录可正常读写",
            )
        }
        val errDetail = lastError
        if (!hasSubpath) {
            val folders = runCatching { discoverRootFolders() }.getOrDefault(emptyList())
            return WebDavProbeResult(
                connected = true,
                needsSubpath = true,
                writable = false,
                folders = folders,
                message = if (folders.isNotEmpty()) {
                    "已连通，请选择下方共享文件夹作为同步目录"
                } else {
                    "已连通，但根目录不可写，请在地址后补充共享文件夹路径"
                },
            )
        }
        return WebDavProbeResult(
            connected = true,
            needsSubpath = false,
            writable = false,
            folders = emptyList(),
            message = "已连通，但无法创建同步目录${if (errDetail.isNullOrBlank()) "" else " [$errDetail]"}",
        )
    }

    companion object {
        private const val PROPFIND_XML =
            """<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>"""
        private val MKCOL_SUCCESS_CODES = setOf(200, 201, 204)
        private val MKCOL_CHECK_EXISTS_CODES = setOf(403, 405, 409, 500)
        private val HREF_REGEX = Regex(
            "<(?:[A-Za-z0-9_-]+:)?href(?:\\s+[^>]*)?>([^<]+)</(?:[A-Za-z0-9_-]+:)?href>",
            setOf(RegexOption.IGNORE_CASE),
        )
        private val RESPONSE_BLOCK_REGEX = Regex(
            "<(?:[A-Za-z0-9_-]+:)?response(?:\\s+[^>]*)?>([\\s\\S]*?)</(?:[A-Za-z0-9_-]+:)?response>",
            setOf(RegexOption.IGNORE_CASE),
        )
        private val RESOURCE_TYPE_TAG_REGEX = Regex(
            "<(?:[A-Za-z0-9_-]+:)?resourcetype(?:\\s+[^>]*)?(?:/?>)",
            setOf(RegexOption.IGNORE_CASE),
        )
        private val COLLECTION_TAG_REGEX = Regex(
            "<(?:[A-Za-z0-9_-]+:)?collection(?:\\s+[^>]*)?(?:/>|>)",
            setOf(RegexOption.IGNORE_CASE),
        )

        /**
         * Namespace-tolerant parser for DAV:href elements across <d:href>, <D:href>,
         * <href>, <lp1:href>, etc.
         */
        fun parsePropfindHrefs(xml: String): List<String> =
            HREF_REGEX.findAll(xml).map { it.groupValues[1].trim() }.filter { it.isNotEmpty() }.toList()

        /**
         * Parses direct child collection (folder) names from a `PROPFIND Depth: 1` XML response:
         * filters out non-collection files when `<resourcetype>` is present, excludes root `/`,
         * and UTF-8 URL-decodes percent-encoded folder names.
         */
        fun parsePropfindCollections(xml: String): List<String> {
            val out = LinkedHashSet<String>()
            val blocks = RESPONSE_BLOCK_REGEX.findAll(xml).toList()
            if (blocks.isEmpty()) {
                for (href in parsePropfindHrefs(xml)) {
                    extractTopLevelFolderName(href)?.let(out::add)
                }
                return out.toList()
            }
            for (block in blocks) {
                val content = block.groupValues[1]
                val hasResourceType = RESOURCE_TYPE_TAG_REGEX.containsMatchIn(content)
                if (hasResourceType && !COLLECTION_TAG_REGEX.containsMatchIn(content)) {
                    continue
                }
                val href = HREF_REGEX.find(content)?.groupValues?.get(1)?.trim() ?: continue
                extractTopLevelFolderName(href)?.let(out::add)
            }
            return out.toList()
        }

        private fun extractTopLevelFolderName(rawHref: String): String? {
            val pathOnly = runCatching {
                val uri = URI(rawHref)
                uri.rawPath ?: rawHref
            }.getOrDefault(
                run {
                    val schemeIdx = rawHref.indexOf("://")
                    if (schemeIdx >= 0) {
                        val after = rawHref.substring(schemeIdx + 3)
                        val slash = after.indexOf('/')
                        if (slash >= 0) after.substring(slash) else ""
                    } else {
                        rawHref
                    }
                }
            )
            val trimmed = pathOnly.trim('/')
            if (trimmed.isEmpty() || trimmed.contains('/')) return null
            val decoded = runCatching {
                URLDecoder.decode(trimmed.replace("+", "%2B"), "UTF-8")
            }.getOrDefault(trimmed).trim()
            return decoded.takeIf { it.isNotEmpty() }
        }
    }
}
