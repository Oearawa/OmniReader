package com.omnireader.core.model

import kotlinx.serialization.Serializable

const val CUSTOM_FONT_PREFIX: String = "custom:"
private val CUSTOM_FONT_WIRE_REGEX = Regex("^custom:[a-zA-Z0-9_-]{1,64}$")
private val BUILTIN_FONT_FAMILIES = setOf("system", "serif", "kai", "book")
private val FONT_ID_SANITIZE_REGEX = Regex("[^a-zA-Z0-9_-]")

fun isValidFontFamilyWire(wire: String): Boolean =
    wire in BUILTIN_FONT_FAMILIES || CUSTOM_FONT_WIRE_REGEX.matches(wire)

fun extractCustomFontId(wire: String): String? =
    if (CUSTOM_FONT_WIRE_REGEX.matches(wire)) wire.removePrefix(CUSTOM_FONT_PREFIX) else null

fun sanitizeFontFamilyWire(raw: String?): String {
    val trimmed = raw?.trim().orEmpty()
    return if (isValidFontFamilyWire(trimmed)) trimmed else "system"
}

fun detectFontFormat(fileName: String): String? {
    val lower = fileName.trim().lowercase()
    return when {
        lower.endsWith(".ttf") -> "ttf"
        lower.endsWith(".otf") -> "otf"
        else -> null
    }
}

fun buildSafeCustomFontId(rawName: String, suffixMs: Long): String {
    val dotIdx = rawName.lastIndexOf('.')
    val baseName = if (dotIdx > 0) rawName.substring(0, dotIdx) else rawName
    val cleaned = FONT_ID_SANITIZE_REGEX.replace(baseName, "_").trim('_')
    val prefix = cleaned.ifEmpty { "font" }.take(40)
    val suffix = (suffixMs and 0xFFFFFFL).toString(16)
    return "${prefix}_$suffix".take(64)
}

@Serializable
data class CustomFontRecord(
    val fontId: String,
    val displayName: String,
    val fileName: String,
    val filePath: String,
    val format: String,
    val sizeBytes: Long,
    val importedAt: Long,
)

interface CustomFontStore {
    suspend fun listFonts(): List<CustomFontRecord>
    suspend fun saveFonts(fonts: List<CustomFontRecord>)
    suspend fun writeFontBytes(fileName: String, bytes: ByteArray): String
    suspend fun deleteFontFile(filePath: String)
    fun fontFileExists(filePath: String): Boolean
}

class InMemoryCustomFontStore : CustomFontStore {
    private val manifest = mutableListOf<CustomFontRecord>()
    private val files = linkedMapOf<String, ByteArray>()

    override suspend fun listFonts(): List<CustomFontRecord> = manifest.toList()

    override suspend fun saveFonts(fonts: List<CustomFontRecord>) {
        manifest.clear()
        manifest.addAll(fonts)
    }

    override suspend fun writeFontBytes(fileName: String, bytes: ByteArray): String {
        val path = "/memory/fonts/$fileName"
        files[path] = bytes
        return path
    }

    override suspend fun deleteFontFile(filePath: String) {
        files.remove(filePath)
    }

    override fun fontFileExists(filePath: String): Boolean = files.containsKey(filePath)
}

class CustomFontRegistry(
    private val store: CustomFontStore,
) {
    suspend fun listFonts(): List<CustomFontRecord> =
        store.listFonts().sortedByDescending { it.importedAt }

    suspend fun findById(fontId: String): CustomFontRecord? =
        store.listFonts().firstOrNull { it.fontId == fontId }

    suspend fun importFont(
        rawFileName: String,
        bytes: ByteArray,
        displayNameOverride: String? = null,
        nowMs: Long = System.currentTimeMillis(),
    ): CustomFontRecord? {
        val format = detectFontFormat(rawFileName) ?: return null
        if (bytes.size < 4) return null
        val fontId = buildSafeCustomFontId(rawFileName, nowMs)
        val fileName = "$fontId.$format"
        val filePath = store.writeFontBytes(fileName, bytes)
        val rawDot = rawFileName.lastIndexOf('.')
        val derivedDisplay = if (rawDot > 0) rawFileName.substring(0, rawDot) else rawFileName
        val displayName = displayNameOverride?.trim()?.ifEmpty { null }
            ?: derivedDisplay.trim().ifEmpty { fontId }
        val record = CustomFontRecord(
            fontId = fontId,
            displayName = displayName,
            fileName = fileName,
            filePath = filePath,
            format = format,
            sizeBytes = bytes.size.toLong(),
            importedAt = nowMs,
        )
        val updated = store.listFonts().filterNot { it.fontId == fontId } + record
        store.saveFonts(updated)
        return record
    }

    /**
     * Idempotently restores a custom font from backup preserving its original [fontId]
     * so restored `ReaderSettings.fontFamily = "custom:<fontId>"` pointers remain valid.
     */
    suspend fun restoreFont(
        fontId: String,
        displayName: String,
        format: String,
        importedAt: Long,
        bytes: ByteArray,
    ): CustomFontRecord? {
        val safeId = fontId.trim()
        val safeFormat = format.trim().lowercase()
        if (safeId.isEmpty() || !Regex("^[a-zA-Z0-9_-]{1,64}$").matches(safeId)) return null
        if (safeFormat != "ttf" && safeFormat != "otf") return null
        if (bytes.size < 4) return null
        val fileName = "$safeId.$safeFormat"
        val filePath = store.writeFontBytes(fileName, bytes)
        val record = CustomFontRecord(
            fontId = safeId,
            displayName = displayName.trim().ifEmpty { safeId },
            fileName = fileName,
            filePath = filePath,
            format = safeFormat,
            sizeBytes = bytes.size.toLong(),
            importedAt = importedAt,
        )
        val updated = store.listFonts().filterNot { it.fontId == safeId } + record
        store.saveFonts(updated)
        return record
    }

    suspend fun deleteFont(fontId: String): Boolean {
        val existing = store.listFonts()
        val target = existing.firstOrNull { it.fontId == fontId } ?: return false
        store.deleteFontFile(target.filePath)
        store.saveFonts(existing.filterNot { it.fontId == fontId })
        return true
    }

    /**
     * Resolves a locally installed [CustomFontRecord] for rendering.
     * Returns null (causing graceful fallback to `system` default font) when:
     *  - `fontFamilyWire` is a built-in font (`system`/`serif`/`kai`/`book`)
     *  - `fontFamilyWire` references `custom:<fontId>` that was not imported on this device
     */
    suspend fun resolveFontForRender(fontFamilyWire: String): CustomFontRecord? {
        val fontId = extractCustomFontId(fontFamilyWire) ?: return null
        val record = findById(fontId) ?: return null
        return if (store.fontFileExists(record.filePath)) record else null
    }
}
