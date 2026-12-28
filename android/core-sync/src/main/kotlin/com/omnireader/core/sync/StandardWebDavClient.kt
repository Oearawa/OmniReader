package com.omnireader.core.sync

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/**
 * Standard Android/JVM HTTP transport executing strictly on [Dispatchers.IO].
 */
class HttpUrlConnectionWebDavTransport(
    private val connectTimeoutMs: Int = 10_000,
    private val readTimeoutMs: Int = 15_000,
) : WebDavTransport {

    override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse =
        withContext(Dispatchers.IO) {
            val conn = (URL(request.url).openConnection() as HttpURLConnection).apply {
                connectTimeout = connectTimeoutMs
                readTimeout = readTimeoutMs
                instanceFollowRedirects = true
                useCaches = false
                setMethodSafely(this, request.method)
                for ((k, v) in request.headers) {
                    setRequestProperty(k, v)
                }
                if (request.body != null) {
                    doOutput = true
                    outputStream.use { it.write(request.body) }
                }
            }
            try {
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
        } catch (e: IOException) {
            // Fallback for JVMs whose HttpURLConnection restricts WebDAV verbs (PROPFIND/MKCOL).
            val field = HttpURLConnection::class.java.getDeclaredField("method")
            field.isAccessible = true
            field.set(conn, method)
        }
    }
}

/**
 * Standard WebDAV client supporting PROPFIND (Depth 0/1 + multi-namespace XML),
 * step-by-step MKCOL (201/405), GET (404 -> null), PUT (UTF-8 JSON), and testConnection.
 */
class StandardWebDavClient(
    private val config: WebDavConfig,
    private val transport: WebDavTransport = HttpUrlConnectionWebDavTransport(),
) : WebDavClient {

    private fun baseHeaders(): MutableMap<String, String> = mutableMapOf(
        "Authorization" to WebDavLayout.encodeBasicAuthHeader(config.username, config.password),
        "User-Agent" to "OmniReader/0.1 (Android)",
    )

    override suspend fun propfind(remotePath: String, depth: Int): List<String> {
        val headers = baseHeaders().apply {
            put("Depth", depth.toString())
            put("Content-Type", "application/xml; charset=utf-8")
        }
        val reqBody = """<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>"""
            .toByteArray(Charsets.UTF_8)
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "PROPFIND",
                url = WebDavLayout.buildUrl(config.baseUrl, remotePath),
                headers = headers,
                body = reqBody,
            )
        )
        if (resp.statusCode == 404) return emptyList()
        if (resp.statusCode !in 200..299) {
            throw IOException("PROPFIND failed with HTTP ${resp.statusCode}")
        }
        val xml = resp.body.toString(Charsets.UTF_8)
        return parsePropfindHrefs(xml)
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
        return resp.statusCode in 200..299
    }

    override suspend fun mkcol(remotePath: String): Boolean {
        val resp = transport.execute(
            WebDavHttpRequest(
                method = "MKCOL",
                url = WebDavLayout.buildUrl(config.baseUrl, remotePath),
                headers = baseHeaders(),
            )
        )
        // 201 Created, 200/204 OK, 301 Moved, 405 Method Not Allowed (collection already exists)
        return resp.statusCode in setOf(200, 201, 204, 301, 405)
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
                headers = baseHeaders().apply { put("Depth", "0") },
            )
        )
        return resp.statusCode in 200..299
    }

    companion object {
        private val HREF_REGEX = Regex(
            "<(?:[A-Za-z0-9_-]+:)?href(?:\\s+[^>]*)?>([^<]+)</(?:[A-Za-z0-9_-]+:)?href>",
            setOf(RegexOption.IGNORE_CASE),
        )

        /**
         * Namespace-tolerant parser for DAV:href elements across <d:href>, <D:href>,
         * <href>, <lp1:href>, etc.
         */
        fun parsePropfindHrefs(xml: String): List<String> =
            HREF_REGEX.findAll(xml).map { it.groupValues[1].trim() }.filter { it.isNotEmpty() }.toList()
    }
}
