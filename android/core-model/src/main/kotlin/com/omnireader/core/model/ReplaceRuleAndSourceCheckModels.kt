package com.omnireader.core.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import java.util.concurrent.ConcurrentHashMap

@Serializable
data class ReplaceRuleRecord(
    val id: String,
    val name: String,
    val groupName: String = "",
    val pattern: String,
    val replacement: String = "",
    val isRegex: Boolean = true,
    val enabled: Boolean = true,
    val scope: String = "",
    val excludeScope: String = "",
    val applyToTitle: Boolean = false,
    val applyToContent: Boolean = true,
    val sortOrder: Int = 0,
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
    val deleted: Boolean = false,
)

enum class ReplaceRuleTarget {
    CONTENT,
    TITLE,
}

data class ReplaceRuleContext(
    val bookTitle: String = "",
    val bookId: String = "",
    val sourceId: String = "",
    val target: ReplaceRuleTarget = ReplaceRuleTarget.CONTENT,
)

data class ReplaceRuleApplyResult(
    val text: String,
    val appliedRuleIds: List<String> = emptyList(),
    val invalidRuleIds: List<String> = emptyList(),
)

data class ReplaceImportReport(
    val imported: List<ReplaceRuleRecord>,
    val rejectedCount: Int,
)

interface ReplaceRuleDao {
    suspend fun listAll(): List<ReplaceRuleRecord>
    suspend fun listActive(): List<ReplaceRuleRecord>
    suspend fun upsert(rule: ReplaceRuleRecord)
    suspend fun upsertAll(rules: List<ReplaceRuleRecord>)
    suspend fun setEnabled(id: String, enabled: Boolean, updatedAt: Long)
    suspend fun softDelete(id: String, updatedAt: Long)
    suspend fun isBookReplaceEnabled(bookId: String): Boolean
    suspend fun setBookReplaceEnabled(bookId: String, enabled: Boolean)
    suspend fun deleteBookReplacePref(bookId: String) = Unit
}

/**
 * Deterministic replace/purify rule engine with compiled regex cache,
 * `[[OMNI_IMG:...]]` anchor protection, and malformed-regex fault tolerance.
 */
object ReplaceRuleEngine {

    private val OMNI_IMG_TOKEN_REGEX = Regex("\\[\\[OMNI_IMG:[^\\]]*\\]\\]")
    private val SCOPE_SPLIT_REGEX = Regex("[,，;；\\n]+")
    private val lenientJson = Json {
        ignoreUnknownKeys = true
        isLenient = true
        encodeDefaults = true
        prettyPrint = true
    }

    private data class CacheKey(val revision: Long, val ruleId: String, val pattern: String)

    @Volatile
    private var lastCacheRevision: Long = Long.MIN_VALUE
    private val compiledRegexCache = ConcurrentHashMap<CacheKey, Regex>()
    private val invalidPatternCache = ConcurrentHashMap<CacheKey, Boolean>()

    fun clearCompiledCache() {
        compiledRegexCache.clear()
        invalidPatternCache.clear()
        lastCacheRevision = Long.MIN_VALUE
    }

    fun compiledCacheSize(): Int = compiledRegexCache.size

    fun defaultPresetRules(nowMs: Long = System.currentTimeMillis()): List<ReplaceRuleRecord> = listOf(
        ReplaceRuleRecord(
            id = "preset-trim-blank-lines",
            name = "去除多余空行",
            groupName = "内置模板",
            pattern = "\\n{3,}",
            replacement = "\n\n",
            isRegex = true,
            enabled = false,
            scope = "",
            excludeScope = "",
            applyToTitle = false,
            applyToContent = true,
            sortOrder = 10,
            createdAt = nowMs,
            updatedAt = nowMs,
            deleted = false,
        ),
        ReplaceRuleRecord(
            id = "preset-strip-chapter-ads",
            name = "清除常见章节广告行",
            groupName = "内置模板",
            pattern = "(?m)^.*(请记住本站域名|手机版阅读网址|笔趣阁|求月票|求推荐票|本章未完，请点击下一页继续阅读).*$",
            replacement = "",
            isRegex = true,
            enabled = false,
            scope = "",
            excludeScope = "",
            applyToTitle = false,
            applyToContent = true,
            sortOrder = 20,
            createdAt = nowMs,
            updatedAt = nowMs,
            deleted = false,
        ),
        ReplaceRuleRecord(
            id = "preset-normalize-fullwidth-spaces",
            name = "规范全角多余空格",
            groupName = "内置模板",
            pattern = "　{3,}",
            replacement = "　　",
            isRegex = true,
            enabled = false,
            scope = "",
            excludeScope = "",
            applyToTitle = false,
            applyToContent = true,
            sortOrder = 30,
            createdAt = nowMs,
            updatedAt = nowMs,
            deleted = false,
        ),
    )

    private const val MAX_SAFE_REGEX_LENGTH = 512
    private val NESTED_QUANTIFIER_REGEX = Regex("""\([^()]*[+*][^()]*\)[+*]|\([^()]*[+*][^()]*\)\{[0-9]+,[0-9]*\}""")

    fun isPotentiallyUnsafeRegex(pattern: String): Boolean {
        if (pattern.length > MAX_SAFE_REGEX_LENGTH) return true
        return NESTED_QUANTIFIER_REGEX.containsMatchIn(pattern)
    }

    fun validateRegex(pattern: String): String? {
        if (pattern.isEmpty()) return "匹配内容不能为空"
        if (isPotentiallyUnsafeRegex(pattern)) return "正则表达式存在回溯风险或过长，已安全拦截"
        return try {
            Regex(pattern)
            null
        } catch (err: Throwable) {
            err.message ?: "正则表达式语法错误"
        }
    }

    private fun splitScopeTokens(raw: String): List<String> =
        raw.split(SCOPE_SPLIT_REGEX).map { it.trim() }.filter { it.isNotEmpty() }

    private fun matchesScopeList(tokens: List<String>, context: ReplaceRuleContext): Boolean {
        if (tokens.isEmpty()) return false
        val haystacks = listOf(context.bookTitle, context.bookId, context.sourceId)
            .map { it.trim().lowercase() }
            .filter { it.isNotEmpty() }
        if (haystacks.isEmpty()) return false
        for (tok in tokens) {
            val needle = tok.lowercase()
            if (haystacks.any { it.contains(needle) }) return true
        }
        return false
    }

    private fun getOrCompileRegex(revision: Long, ruleId: String, pattern: String): Regex? {
        if (isPotentiallyUnsafeRegex(pattern)) {
            return null
        }
        // Sandbox preview calls pass revision < 0: compile transiently without thrashing main cache.
        if (revision < 0L) {
            return try {
                Regex(pattern, setOf(RegexOption.MULTILINE))
            } catch (_: Throwable) {
                null
            }
        }
        if (revision != lastCacheRevision) {
            synchronized(this) {
                if (revision != lastCacheRevision) {
                    compiledRegexCache.clear()
                    invalidPatternCache.clear()
                    lastCacheRevision = revision
                }
            }
        }
        val key = CacheKey(revision, ruleId, pattern)
        if (invalidPatternCache.containsKey(key)) return null
        compiledRegexCache[key]?.let { return it }
        return try {
            val compiled = Regex(pattern, setOf(RegexOption.MULTILINE))
            compiledRegexCache[key] = compiled
            compiled
        } catch (_: Throwable) {
            invalidPatternCache[key] = true
            null
        }
    }

    fun applyToText(
        text: String,
        rules: List<ReplaceRuleRecord>,
        context: ReplaceRuleContext = ReplaceRuleContext(),
        revision: Long = 0L,
    ): ReplaceRuleApplyResult {
        if (text.isEmpty() || rules.isEmpty()) {
            return ReplaceRuleApplyResult(text = text)
        }
        val activeRules = rules
            .filter { !it.deleted && it.enabled && it.pattern.isNotEmpty() }
            .sortedWith(compareBy<ReplaceRuleRecord>({ it.sortOrder }, { it.id }))
        if (activeRules.isEmpty()) {
            return ReplaceRuleApplyResult(text = text)
        }

        // Protect all [[OMNI_IMG:...]] tokens before applying any replace rule.
        val protectedTokens = mutableListOf<String>()
        var working = OMNI_IMG_TOKEN_REGEX.replace(text) { m ->
            val idx = protectedTokens.size
            protectedTokens.add(m.value)
            "\uE000OMNI_IMG_${idx}\uE001"
        }

        val appliedIds = mutableListOf<String>()
        val invalidIds = mutableListOf<String>()

        for (rule in activeRules) {
            val targetMatches = when (context.target) {
                ReplaceRuleTarget.TITLE -> rule.applyToTitle
                ReplaceRuleTarget.CONTENT -> rule.applyToContent
            }
            if (!targetMatches) continue

            val includeTokens = splitScopeTokens(rule.scope)
            if (includeTokens.isNotEmpty() && !matchesScopeList(includeTokens, context)) {
                continue
            }
            val excludeTokens = splitScopeTokens(rule.excludeScope)
            if (excludeTokens.isNotEmpty() && matchesScopeList(excludeTokens, context)) {
                continue
            }

            if (rule.isRegex) {
                val regex = getOrCompileRegex(revision, rule.id, rule.pattern)
                if (regex == null) {
                    invalidIds.add(rule.id)
                    continue
                }
                val before = working
                working = try {
                    regex.replace(working, rule.replacement)
                } catch (_: Throwable) {
                    regex.replace(working, Regex.escapeReplacement(rule.replacement))
                }
                if (working != before) {
                    appliedIds.add(rule.id)
                }
            } else {
                val before = working
                working = working.replace(rule.pattern, rule.replacement)
                if (working != before) {
                    appliedIds.add(rule.id)
                }
            }
        }

        if (protectedTokens.isNotEmpty()) {
            for (i in protectedTokens.indices) {
                working = working.replace("\uE000OMNI_IMG_${i}\uE001", protectedTokens[i])
            }
        }

        return ReplaceRuleApplyResult(
            text = working,
            appliedRuleIds = appliedIds,
            invalidRuleIds = invalidIds,
        )
    }

    fun stripImageAnchorsForTts(text: String): String =
        OMNI_IMG_TOKEN_REGEX.replace(text, "")

    fun parseReplaceRulesJson(
        rawJson: String,
        nowMs: Long = System.currentTimeMillis(),
    ): ReplaceImportReport {
        val trimmed = rawJson.trim()
        if (trimmed.isEmpty()) return ReplaceImportReport(emptyList(), 1)
        val root = runCatching { lenientJson.parseToJsonElement(trimmed) }.getOrNull()
            ?: return ReplaceImportReport(emptyList(), 1)
        val items = when (root) {
            is JsonArray -> root.toList()
            is JsonObject -> listOf(root)
            else -> return ReplaceImportReport(emptyList(), 1)
        }

        val imported = mutableListOf<ReplaceRuleRecord>()
        var rejected = 0
        items.forEachIndexed { idx, element ->
            val obj = element as? JsonObject
            if (obj == null) {
                rejected++
                return@forEachIndexed
            }
            val pattern = (obj["pattern"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            if (pattern.isEmpty()) {
                rejected++
                return@forEachIndexed
            }
            val rawId = (obj["id"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
            val id = rawId.ifEmpty { "rr-${nowMs}-${idx}" }
            val name = (obj["name"] as? JsonPrimitive)?.contentOrNull?.trim()
                ?.takeIf { it.isNotEmpty() }
                ?: "规则 ${idx + 1}"
            val groupName = (obj["groupName"] as? JsonPrimitive)?.contentOrNull?.trim()
                ?: (obj["group"] as? JsonPrimitive)?.contentOrNull?.trim()
                ?: ""
            val replacement = (obj["replacement"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            val isRegex = (obj["isRegex"] as? JsonPrimitive)?.booleanOrNull ?: true
            val enabled = (obj["enabled"] as? JsonPrimitive)?.booleanOrNull
                ?: (obj["isEnabled"] as? JsonPrimitive)?.booleanOrNull
                ?: true
            val scope = (obj["scope"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
            val excludeScope = (obj["excludeScope"] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
            val applyToTitle = (obj["applyToTitle"] as? JsonPrimitive)?.booleanOrNull
                ?: (obj["scopeTitle"] as? JsonPrimitive)?.booleanOrNull
                ?: false
            val applyToContent = (obj["applyToContent"] as? JsonPrimitive)?.booleanOrNull
                ?: (obj["scopeContent"] as? JsonPrimitive)?.booleanOrNull
                ?: true
            val sortOrder = (obj["sortOrder"] as? JsonPrimitive)?.intOrNull
                ?: (obj["order"] as? JsonPrimitive)?.intOrNull
                ?: idx
            val createdAt = (obj["createdAt"] as? JsonPrimitive)?.longOrNull ?: nowMs
            val updatedAt = (obj["updatedAt"] as? JsonPrimitive)?.longOrNull ?: nowMs
            val deleted = (obj["deleted"] as? JsonPrimitive)?.booleanOrNull ?: false

            imported.add(
                ReplaceRuleRecord(
                    id = id,
                    name = name,
                    groupName = groupName,
                    pattern = pattern,
                    replacement = replacement,
                    isRegex = isRegex,
                    enabled = enabled,
                    scope = scope,
                    excludeScope = excludeScope,
                    applyToTitle = applyToTitle,
                    applyToContent = applyToContent,
                    sortOrder = sortOrder,
                    createdAt = createdAt,
                    updatedAt = updatedAt,
                    deleted = deleted,
                ),
            )
        }
        return ReplaceImportReport(imported = imported, rejectedCount = rejected)
    }

    fun exportReplaceRulesJson(rules: List<ReplaceRuleRecord>): String =
        lenientJson.encodeToString(rules.filter { !it.deleted })

    fun mergeReplaceRules(
        local: List<ReplaceRuleRecord>,
        remote: List<ReplaceRuleRecord>,
    ): List<ReplaceRuleRecord> {
        val byId = LinkedHashMap<String, ReplaceRuleRecord>()
        fun upsert(item: ReplaceRuleRecord) {
            if (item.id.isBlank()) return
            val existing = byId[item.id]
            if (existing == null) {
                byId[item.id] = item
            } else if (item.updatedAt > existing.updatedAt) {
                byId[item.id] = item
            } else if (item.updatedAt == existing.updatedAt && item.deleted && !existing.deleted) {
                byId[item.id] = item
            }
        }
        local.forEach(::upsert)
        remote.forEach(::upsert)
        return byId.values.sortedWith(compareBy<ReplaceRuleRecord>({ it.sortOrder }, { it.id }))
    }
}
