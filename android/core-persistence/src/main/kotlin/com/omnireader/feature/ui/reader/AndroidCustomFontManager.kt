package com.omnireader.feature.ui.reader

import android.content.Context
import android.graphics.Typeface
import android.net.Uri
import android.provider.OpenableColumns
import android.util.LruCache
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.CustomFontRegistry
import com.omnireader.core.model.CustomFontStore
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.extractCustomFontId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import java.io.File

private class AndroidFileCustomFontStore(
    private val fontsDir: File,
) : CustomFontStore {
    private val manifestFile = File(fontsDir, "fonts_manifest.json")

    override suspend fun listFonts(): List<CustomFontRecord> = withContext(Dispatchers.IO) {
        if (!manifestFile.isFile) return@withContext emptyList()
        runCatching {
            val raw = manifestFile.readText(Charsets.UTF_8)
            OmniJson.instance.decodeFromString<List<CustomFontRecord>>(raw)
        }.getOrDefault(emptyList())
    }

    override suspend fun saveFonts(fonts: List<CustomFontRecord>) = withContext(Dispatchers.IO) {
        if (!fontsDir.exists()) fontsDir.mkdirs()
        val tmp = File(fontsDir, "fonts_manifest.json.${System.nanoTime()}.tmp")
        tmp.writeText(OmniJson.instance.encodeToString(fonts), Charsets.UTF_8)
        if (!tmp.renameTo(manifestFile)) {
            manifestFile.writeText(OmniJson.instance.encodeToString(fonts), Charsets.UTF_8)
            tmp.delete()
        }
        Unit
    }

    override suspend fun writeFontBytes(fileName: String, bytes: ByteArray): String = withContext(Dispatchers.IO) {
        if (!fontsDir.exists()) fontsDir.mkdirs()
        val safeName = fileName.substringAfterLast('/').substringAfterLast('\\')
        val outFile = File(fontsDir, safeName)
        outFile.writeBytes(bytes)
        outFile.absolutePath
    }

    override suspend fun deleteFontFile(filePath: String) {
        withContext(Dispatchers.IO) {
            runCatching { File(filePath).delete() }
        }
    }

    override fun fontFileExists(filePath: String): Boolean =
        filePath.isNotBlank() && File(filePath).isFile
}

/**
 * Manages sandboxed `.ttf` / `.otf` custom fonts, bounded [Typeface] LRU cache,
 * and graceful fallback when a synced `custom:<fontId>` is absent locally.
 */
class AndroidCustomFontManager(
    context: Context,
) {
    private val appContext = context.applicationContext
    private val fontsDir = File(appContext.filesDir, "fonts")
    private val store = AndroidFileCustomFontStore(fontsDir)
    private val registry = CustomFontRegistry(store)
    private val typefaceCache = LruCache<String, Typeface>(8)

    suspend fun listFonts(): List<CustomFontRecord> = registry.listFonts()

    suspend fun importFromUri(uri: Uri): CustomFontRecord? = withContext(Dispatchers.IO) {
        val displayFileName = queryUriDisplayName(uri) ?: uri.lastPathSegment ?: "custom.ttf"
        val bytes = appContext.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@withContext null
        importFontBytes(displayFileName, bytes)
    }

    suspend fun importFontBytes(fileName: String, bytes: ByteArray): CustomFontRecord? = withContext(Dispatchers.IO) {
        val rec = registry.importFont(fileName, bytes) ?: return@withContext null
        loadTypefaceForRecord(rec)
        rec
    }

    suspend fun restoreFontBytes(
        fontId: String,
        displayName: String,
        format: String,
        importedAt: Long,
        bytes: ByteArray,
    ): CustomFontRecord? = withContext(Dispatchers.IO) {
        val rec = registry.restoreFont(fontId, displayName, format, importedAt, bytes) ?: return@withContext null
        loadTypefaceForRecord(rec)
        rec
    }

    suspend fun deleteFont(fontId: String): Boolean {
        typefaceCache.remove(fontId)
        return registry.deleteFont(fontId)
    }

    suspend fun resolveFontRecord(fontFamilyWire: String): CustomFontRecord? =
        registry.resolveFontForRender(fontFamilyWire)

    fun resolveTypefaceSync(fontFamilyWire: String, knownFonts: List<CustomFontRecord> = emptyList()): Typeface {
        val fontId = extractCustomFontId(fontFamilyWire)
        if (fontId == null) {
            return when (fontFamilyWire.trim().lowercase()) {
                "serif" -> Typeface.SERIF
                "kai" -> Typeface.create(Typeface.SERIF, Typeface.ITALIC)
                "book" -> Typeface.SANS_SERIF
                else -> Typeface.DEFAULT
            }
        }
        typefaceCache.get(fontId)?.let { return it }
        val record = knownFonts.firstOrNull { it.fontId == fontId }
            ?: File(fontsDir, "$fontId.ttf").takeIf { it.isFile }?.let {
                CustomFontRecord(fontId, fontId, it.name, it.absolutePath, "ttf", it.length(), 0L)
            }
            ?: File(fontsDir, "$fontId.otf").takeIf { it.isFile }?.let {
                CustomFontRecord(fontId, fontId, it.name, it.absolutePath, "otf", it.length(), 0L)
            }
            ?: return Typeface.DEFAULT
        return loadTypefaceForRecord(record) ?: Typeface.DEFAULT
    }

    fun resolveVirtualFontSpecSync(
        fontFamilyWire: String,
        knownFonts: List<CustomFontRecord> = emptyList(),
    ): Pair<String, String>? {
        val fontId = extractCustomFontId(fontFamilyWire) ?: return null
        val match = knownFonts.firstOrNull { it.fontId == fontId && File(it.filePath).isFile }
        val fileName = if (match != null) {
            match.fileName
        } else {
            val ttf = File(fontsDir, "$fontId.ttf")
            val otf = File(fontsDir, "$fontId.otf")
            when {
                ttf.isFile -> ttf.name
                otf.isFile -> otf.name
                else -> return null
            }
        }
        val fmt = if (fileName.lowercase().endsWith(".otf")) "otf" else "ttf"
        return "https://epub.omnireader.local/__omni_fonts/$fileName" to fmt
    }

    private fun loadTypefaceForRecord(record: CustomFontRecord): Typeface? {
        val file = File(record.filePath)
        if (!file.isFile) return null
        val tf = runCatching { Typeface.createFromFile(file) }.getOrNull() ?: return null
        typefaceCache.put(record.fontId, tf)
        return tf
    }

    private fun queryUriDisplayName(uri: Uri): String? {
        return runCatching {
            appContext.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        }.getOrNull()
    }
}
