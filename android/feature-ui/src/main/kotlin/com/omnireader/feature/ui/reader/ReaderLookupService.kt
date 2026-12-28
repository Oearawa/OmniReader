package com.omnireader.feature.ui.reader

import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.HighlightNoteRecord
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

data class LookupDefinition(
    val partOfSpeech: String,
    val meaning: String,
)

data class LookupResult(
    val rawQuery: String,
    val normalizedQuery: String,
    val source: String, // "offline" | "online"
    val summary: String,
    val definitions: List<LookupDefinition>,
    val externalUrl: String,
)

fun interface LookupHttpTransport {
    suspend fun fetchDefinition(normalizedQuery: String): LookupResult?
}

data class BookNotesExportItem(
    val bookId: String,
    val bookTitle: String,
    val bookAuthor: String,
    val bookmarks: List<BookBookmarkRecord>,
    val highlights: List<HighlightNoteRecord>,
)

fun normalizeLookupQuery(rawText: String): String {
    val collapsed = rawText.replace(Regex("\\s+"), " ").trim()
    val trimEdge = Regex("^[\\s\\u3000.,;:!?'\"“”‘’()（）【】\\[\\]{}<>《》、。，；：！？…—\\-]+|[\\s\\u3000.,;:!?'\"“”‘’()（）【】\\[\\]{}<>《》、。，；：！？…—\\-]+$")
    val stripped = collapsed.replace(trimEdge, "").trim()
    return if (stripped.length > 64) stripped.substring(0, 64) else stripped
}

private val LOOKUP_JSON = Json { ignoreUnknownKeys = true }

fun parseEnglishDictionaryApiJson(
    jsonBody: String,
    normalizedQuery: String,
    externalUrl: String,
): LookupResult? {
    if (jsonBody.isBlank()) return null
    val root = runCatching { LOOKUP_JSON.parseToJsonElement(jsonBody) }.getOrNull() as? JsonArray ?: return null
    val entry = root.firstOrNull() as? JsonObject ?: return null
    val phonetic = (entry["phonetic"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
    val meanings = entry["meanings"] as? JsonArray ?: return null
    val defs = mutableListOf<LookupDefinition>()
    for (mEl in meanings) {
        val mObj = mEl as? JsonObject ?: continue
        val pos = (mObj["partOfSpeech"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
        val defArr = mObj["definitions"] as? JsonArray ?: continue
        for (dEl in defArr) {
            val dObj = dEl as? JsonObject ?: continue
            val meaningText = (dObj["definition"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
            if (meaningText.isNotEmpty()) {
                val posTag = if (phonetic.isNotEmpty() && defs.isEmpty()) "$pos $phonetic".trim() else pos
                defs.add(LookupDefinition(partOfSpeech = posTag.ifEmpty { "释义" }, meaning = meaningText))
                if (defs.size >= 4) break
            }
        }
        if (defs.size >= 4) break
    }
    if (defs.isEmpty()) return null
    val summary = defs.joinToString("；") { "${it.partOfSpeech} ${it.meaning}".trim() }
    return LookupResult(
        rawQuery = normalizedQuery,
        normalizedQuery = normalizedQuery,
        source = "online",
        summary = summary,
        definitions = defs,
        externalUrl = externalUrl,
    )
}

fun parseZhWikipediaSummaryJson(
    jsonBody: String,
    normalizedQuery: String,
    externalUrl: String,
): LookupResult? {
    if (jsonBody.isBlank()) return null
    val obj = runCatching { LOOKUP_JSON.parseToJsonElement(jsonBody) }.getOrNull() as? JsonObject ?: return null
    val type = (obj["type"] as? JsonPrimitive)?.contentOrNull.orEmpty()
    if (type.lowercase().contains("not_found")) return null
    val extract = (obj["extract"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
    if (extract.isEmpty()) return null
    val desc = (obj["description"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
    val pageUrl = ((obj["content_urls"] as? JsonObject)?.get("mobile") as? JsonObject)
        ?.get("page")
        ?.let { (it as? JsonPrimitive)?.contentOrNull }
        ?.takeIf { it.startsWith("http") }
        ?: externalUrl
    val clippedExtract = if (extract.length > 260) extract.substring(0, 260) + "…" else extract
    val defs = mutableListOf<LookupDefinition>()
    if (desc.isNotEmpty()) {
        defs.add(LookupDefinition(partOfSpeech = "简介", meaning = desc))
    }
    defs.add(LookupDefinition(partOfSpeech = "百科", meaning = clippedExtract))
    return LookupResult(
        rawQuery = normalizedQuery,
        normalizedQuery = normalizedQuery,
        source = "online",
        summary = clippedExtract,
        definitions = defs,
        externalUrl = pageUrl,
    )
}

class ConfigurableOnlineLookupTransport(
    private val dictEndpointTemplate: String = "",
    private val wikiEndpointTemplate: String = "",
    private val timeoutMs: Int = 4000,
) : LookupHttpTransport {
    override suspend fun fetchDefinition(normalizedQuery: String): LookupResult? {
        if (normalizedQuery.isBlank() || normalizedQuery.length > 36) return null
        val encoded = runCatching { URLEncoder.encode(normalizedQuery, "UTF-8") }.getOrDefault(normalizedQuery)
        val fallbackUrl = ""
        val isPureEnglish = normalizedQuery.all { it in 'A'..'Z' || it in 'a'..'z' || it == '-' || it == '\'' }
        if (isPureEnglish && dictEndpointTemplate.isNotBlank()) {
            val targetUrl = dictEndpointTemplate.replace("{query}", normalizedQuery.lowercase())
            val dictJson = httpGet(targetUrl)
            if (dictJson != null) {
                val parsed = parseEnglishDictionaryApiJson(dictJson, normalizedQuery, fallbackUrl)
                if (parsed != null) return parsed
            }
        }
        if (wikiEndpointTemplate.isNotBlank()) {
            val wikiTerm = runCatching {
                URLEncoder.encode(normalizedQuery.replace(' ', '_'), "UTF-8").replace("+", "%20")
            }.getOrDefault(encoded)
            val targetUrl = wikiEndpointTemplate.replace("{query}", wikiTerm)
            val wikiJson = httpGet(targetUrl)
            if (wikiJson != null) {
                val parsed = parseZhWikipediaSummaryJson(wikiJson, normalizedQuery, fallbackUrl)
                if (parsed != null) return parsed
            }
        }
        return null
    }

    private fun httpGet(urlStr: String): String? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as? HttpURLConnection) ?: return null
            conn.requestMethod = "GET"
            conn.connectTimeout = timeoutMs
            conn.readTimeout = timeoutMs
            conn.setRequestProperty("Accept", "application/json")
            conn.setRequestProperty("User-Agent", "OmniReader/1.0")
            if (conn.responseCode in 200..299) {
                conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            } else {
                null
            }
        } catch (_: Throwable) {
            null
        } finally {
            conn?.disconnect()
        }
    }
}

class ReaderLookupService(
    private val onlineTransport: LookupHttpTransport? = null,
    private val maxCacheEntries: Int = 100,
) {
    private val lruCache = object : LinkedHashMap<String, LookupResult>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, LookupResult>?): Boolean {
            return size > maxCacheEntries.coerceAtLeast(1)
        }
    }

    suspend fun lookup(rawText: String, preferOnline: Boolean = false): LookupResult {
        val norm = normalizeLookupQuery(rawText)
        val encoded = runCatching { URLEncoder.encode(norm, "UTF-8") }.getOrDefault(norm)
        val externalUrl = "https://www.bing.com/dict/search?q=$encoded"
        if (norm.isEmpty()) {
            return LookupResult(
                rawQuery = rawText,
                normalizedQuery = "",
                source = "offline",
                summary = "未检测到有效词条",
                definitions = emptyList(),
                externalUrl = externalUrl,
            )
        }
        val cacheKey = "${if (preferOnline) "on" else "off"}:${norm.lowercase()}"
        val cached = synchronized(lruCache) { lruCache[cacheKey] }
        if (cached != null) {
            return cached.copy(rawQuery = rawText)
        }
        val transport = onlineTransport
        if (preferOnline && transport != null) {
            val online = runCatching {
                withContext(Dispatchers.IO) { transport.fetchDefinition(norm) }
            }.getOrNull()
            if (online != null) {
                val resolvedUrl = online.externalUrl.ifBlank { externalUrl }
                val res = online.copy(rawQuery = rawText, normalizedQuery = norm, externalUrl = resolvedUrl)
                synchronized(lruCache) { lruCache[cacheKey] = res }
                return res
            }
        }
        val offlineEntry = OFFLINE_DICT[norm.lowercase()] ?: OFFLINE_DICT[norm]
        if (offlineEntry != null) {
            val res = LookupResult(
                rawQuery = rawText,
                normalizedQuery = norm,
                source = "offline",
                summary = offlineEntry.joinToString("；") { "${it.partOfSpeech} ${it.meaning}".trim() },
                definitions = offlineEntry,
                externalUrl = externalUrl,
            )
            synchronized(lruCache) { lruCache["off:${norm.lowercase()}"] = res }
            return res
        }
        val langTag = detectScriptCategory(norm)
        val fallbackDef = LookupDefinition(
            partOfSpeech = langTag,
            meaning = "词条“$norm”（共 ${norm.length} 字），离线词库暂未收录完整释义，可点击在线检索补充。",
        )
        return LookupResult(
            rawQuery = rawText,
            normalizedQuery = norm,
            source = "offline",
            summary = "${fallbackDef.partOfSpeech} · ${fallbackDef.meaning}",
            definitions = listOf(fallbackDef),
            externalUrl = externalUrl,
        )
    }

    private fun detectScriptCategory(text: String): String {
        val hasCjk = text.any { it.code in 0x4E00..0x9FFF }
        val hasAscii = text.any { it in 'A'..'Z' || it in 'a'..'z' }
        return when {
            hasCjk && hasAscii -> "中英混排"
            hasCjk && text.length == 4 -> "汉语词组/成语"
            hasCjk -> "汉语词条"
            hasAscii -> "英文词条"
            else -> "符号/数字"
        }
    }

    companion object {
        private val OFFLINE_DICT: Map<String, List<LookupDefinition>> = mapOf(
            "algorithm" to listOf(LookupDefinition("n.", "算法；计算程序")),
            "resilient" to listOf(LookupDefinition("adj.", "有弹性的；能迅速恢复的；适应力强的")),
            "serendipity" to listOf(LookupDefinition("n.", "意外发现珍奇事物的本领；机缘凑巧")),
            "ephemeral" to listOf(LookupDefinition("adj.", "短暂的；朝生暮死的")),
            "paradigm" to listOf(LookupDefinition("n.", "范式；典范；词形变化表")),
            "latency" to listOf(LookupDefinition("n.", "延迟；潜伏期")),
            "concurrency" to listOf(LookupDefinition("n.", "并发；同时发生")),
            "typography" to listOf(LookupDefinition("n.", "版式设计；活版印刷术")),
            "ubiquitous" to listOf(LookupDefinition("adj.", "无处不在的；普遍存在的")),
            "ambivalent" to listOf(LookupDefinition("adj.", "矛盾心理的；举棋不定的")),
            "nostalgia" to listOf(LookupDefinition("n.", "怀旧；乡愁")),
            "solitude" to listOf(LookupDefinition("n.", "独处；寂静；偏僻")),
            "metaphor" to listOf(LookupDefinition("n.", "隐喻；暗喻")),
            "allegory" to listOf(LookupDefinition("n.", "寓言；讽喻")),
            "eloquent" to listOf(LookupDefinition("adj.", "雄辩的；有说服力的；传神的")),
            "melancholy" to listOf(LookupDefinition("n./adj.", "忧郁；悲哀的")),
            "labyrinth" to listOf(LookupDefinition("n.", "迷宫；错综复杂的事物")),
            "chronicle" to listOf(LookupDefinition("n./v.", "编年史；记录")),
            "画蛇添足" to listOf(LookupDefinition("成语", "比喻做了多余的事，非但无益，反而不合适。")),
            "惊蛰" to listOf(LookupDefinition("节气", "二十四节气之第三节气，春雷始鸣，万物复苏。")),
            "春雷" to listOf(LookupDefinition("名词", "春天响起的雷声，常象征生机与转折。")),
            "龙族" to listOf(LookupDefinition("专名", "神话或幻想文学中龙之族群的统称。")),
            "沧海桑田" to listOf(LookupDefinition("成语", "比喻世事变化很大，大海变成农田，农田变成大海。")),
            "潜移默化" to listOf(LookupDefinition("成语", "指人的思想或性格不知不觉受到感染、影响而发生变化。")),
            "不期而遇" to listOf(LookupDefinition("成语", "没有约定而意外地相遇。")),
            "寥若晨星" to listOf(LookupDefinition("成语", "稀少得好像早晨的星星，形容数量极少。")),
            "蔚为大观" to listOf(LookupDefinition("成语", "形容事物美好繁多，给人一种盛大的印象。")),
            "曲径通幽" to listOf(LookupDefinition("成语", "弯曲的小路通向幽深静谧的去处。")),
            "浮生若梦" to listOf(LookupDefinition("成语", "把人生当作短暂虚幻的梦境。")),
            "醍醐灌顶" to listOf(LookupDefinition("成语", "比喻听了高明的意见使人受到很大启发，彻底醒悟。")),
        )
    }
}

fun formatAllBooksAnnotationsMarkdown(
    items: List<BookNotesExportItem>,
    exportedDateLabel: String,
): String {
    val activeBooks = mutableListOf<BookNotesExportItem>()
    var totalBookmarks = 0
    var totalHighlights = 0
    for (item in items) {
        val bms = item.bookmarks.filter { !it.deleted }
            .sortedWith(compareBy<BookBookmarkRecord> { it.chapterIndex }.thenBy { it.charOffset ?: 0 })
        val hls = item.highlights.filter { !it.deleted }
            .sortedWith(compareBy<HighlightNoteRecord> { it.chapterIndex }.thenBy { it.startCharOffset })
        if (bms.isEmpty() && hls.isEmpty()) continue
        totalBookmarks += bms.size
        totalHighlights += hls.size
        activeBooks += item.copy(bookmarks = bms, highlights = hls)
    }

    val sb = StringBuilder()
    sb.append("# OmniReader 全部笔记归档\n\n")
    sb.append("- 导出日期：").append(exportedDateLabel).append('\n')
    sb.append("- 书籍总数：").append(activeBooks.size).append('\n')
    sb.append("- 书签总数：").append(totalBookmarks).append('\n')
    sb.append("- 划线批注总数：").append(totalHighlights).append("\n\n")

    for (book in activeBooks) {
        if (book.bookAuthor.isNotBlank()) {
            sb.append("## 《").append(book.bookTitle).append("》 · ").append(book.bookAuthor).append("\n\n")
        } else {
            sb.append("## 《").append(book.bookTitle).append("》\n\n")
        }
        if (book.highlights.isNotEmpty()) {
            sb.append("### 划线与批注\n\n")
            for (h in book.highlights) {
                val ch = h.chapterTitle.ifBlank { "第 ${h.chapterIndex + 1} 章" }
                val cleanQuote = h.quoteText.replace(Regex("[\\r\\n]+"), " ").trim()
                sb.append("- **[").append(ch).append("]** (").append(h.color).append(") > ").append(cleanQuote).append('\n')
                if (h.noteText.isNotBlank()) {
                    val cleanNote = h.noteText.replace(Regex("[\\r\\n]+"), " ").trim()
                    sb.append("  - 想法：").append(cleanNote).append('\n')
                }
            }
            sb.append('\n')
        }
        if (book.bookmarks.isNotEmpty()) {
            sb.append("### 书签\n\n")
            for (b in book.bookmarks) {
                val ch = b.chapterTitle.ifBlank { "第 ${b.chapterIndex + 1} 章" }
                val cleanExcerpt = b.excerpt.replace(Regex("[\\r\\n]+"), " ").trim()
                sb.append("- **[").append(ch).append("]** ").append(cleanExcerpt).append('\n')
            }
            sb.append('\n')
        }
    }
    return sb.toString().trimEnd() + "\n"
}
