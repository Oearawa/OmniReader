package com.omnireader.core.sync

import kotlinx.serialization.Serializable
import java.util.Base64

@Serializable
data class WebDavConfig(
    val baseUrl: String,
    val username: String,
    val password: String,
    val deviceId: String,
    val deviceName: String,
    val syncProgress: Boolean = true,
    val syncAnnotations: Boolean = true,
    val syncSettings: Boolean = true,
    val syncStats: Boolean = true,
)

data class WebDavHttpRequest(
    val method: String,
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    val body: ByteArray? = null,
)

data class WebDavHttpResponse(
    val statusCode: Int,
    val body: ByteArray = ByteArray(0),
    val headers: Map<String, String> = emptyMap(),
)

/**
 * Deterministic WebDAV directory layout and filename sanitization
 * aligned with `shared/contracts/webdav_layout.json`.
 */
object WebDavLayout {
    val DIRECTORY_SEGMENTS: List<String> = listOf("omni-reader", "v1", "progress")
    val ANNOTATIONS_DIRECTORY_SEGMENTS: List<String> = listOf("omni-reader", "v1", "annotations")
    val SETTINGS_DIRECTORY_SEGMENTS: List<String> = listOf("omni-reader", "v1", "settings")
    val STATS_DIRECTORY_SEGMENTS: List<String> = listOf("omni-reader", "v1", "stats")
    val BOOKSHELF_DIRECTORY_SEGMENTS: List<String> = listOf("omni-reader", "v1", "bookshelf")
    val RULES_DIRECTORY_SEGMENTS: List<String> = listOf("omni-reader", "v1", "rules")
    const val PROGRESS_PATH_PREFIX: String = "omni-reader/v1/progress"
    const val ANNOTATIONS_PATH_PREFIX: String = "omni-reader/v1/annotations"
    const val SETTINGS_RELATIVE_PATH: String = "omni-reader/v1/settings/reader_settings.json"
    const val STATS_RELATIVE_PATH: String = "omni-reader/v1/stats/reading_sessions.json"
    const val BOOK_GROUPS_RELATIVE_PATH: String = "omni-reader/v1/bookshelf/book_groups.json"
    const val REPLACE_RULES_RELATIVE_PATH: String = "omni-reader/v1/rules/replace_rules.json"
    const val FILE_EXTENSION: String = ".json"
    const val CONTENT_TYPE_JSON_UTF8: String = "application/json; charset=utf-8"

    private val FORBIDDEN_ID_CHARS = Regex("[^A-Za-z0-9._-]")

    fun sanitizeBookId(bookId: String): String =
        FORBIDDEN_ID_CHARS.replace(bookId, "_")

    fun buildProgressRelativePath(bookId: String): String =
        "$PROGRESS_PATH_PREFIX/${sanitizeBookId(bookId)}$FILE_EXTENSION"

    fun buildAnnotationsRelativePath(bookKey: String): String =
        "$ANNOTATIONS_PATH_PREFIX/${sanitizeBookId(bookKey)}$FILE_EXTENSION"

    fun buildUrl(baseUrl: String, relativePath: String): String {
        val cleanBase = baseUrl.trimEnd('/')
        val cleanRel = relativePath.trimStart('/')
        return if (cleanRel.isEmpty()) cleanBase else "$cleanBase/$cleanRel"
    }

    fun encodeBasicAuthHeader(username: String, password: String): String {
        val raw = "$username:$password".toByteArray(Charsets.UTF_8)
        val encoded = Base64.getEncoder().encodeToString(raw)
        return "Basic $encoded"
    }
}

data class WebDavProbeResult(
    val connected: Boolean,
    val needsSubpath: Boolean = false,
    val writable: Boolean = false,
    val folders: List<String> = emptyList(),
    val message: String = "",
)

/**
 * Standard WebDAV transport contract (PROPFIND/GET/PUT/MKCOL).
 */
interface WebDavTransport {
    suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse
}

interface WebDavClient {
    suspend fun propfind(remotePath: String, depth: Int = 1): List<String>
    suspend fun get(remotePath: String): ByteArray?
    suspend fun put(remotePath: String, payload: ByteArray): Boolean
    suspend fun mkcol(remotePath: String): Boolean
    suspend fun ensureDirectories(segments: List<String> = WebDavLayout.DIRECTORY_SEGMENTS): Boolean
    suspend fun testConnection(): Boolean
    suspend fun probeConnection(): WebDavProbeResult = WebDavProbeResult(
        connected = testConnection(),
        writable = false,
    )
    fun lastErrorMessage(): String? = null
}
