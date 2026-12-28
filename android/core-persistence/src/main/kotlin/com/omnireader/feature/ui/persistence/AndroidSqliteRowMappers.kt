package com.omnireader.feature.ui.persistence

import android.content.ContentValues
import android.database.Cursor
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.OpdsCatalogConfig
import com.omnireader.core.model.PersistedBookRecord
import com.omnireader.core.model.PersistedProgressRecord
import com.omnireader.core.model.ReplaceRuleRecord

internal fun readBookRow(c: Cursor): PersistedBookRecord = PersistedBookRecord(
    bookId = c.getString(c.getColumnIndexOrThrow("book_id")),
    sourceType = runCatching {
        BookOriginType.valueOf(c.getString(c.getColumnIndexOrThrow("source_type")))
    }.getOrDefault(BookOriginType.LOCAL),
    format = runCatching {
        BookFormat.valueOf(c.getString(c.getColumnIndexOrThrow("format")))
    }.getOrDefault(BookFormat.TXT),
    title = c.getString(c.getColumnIndexOrThrow("title")),
    author = c.getString(c.getColumnIndexOrThrow("author")),
    localPath = c.getString(c.getColumnIndexOrThrow("local_path")),
    isManagedCopy = c.getInt(c.getColumnIndexOrThrow("is_managed_copy")) != 0,
    sourceUrl = c.getString(c.getColumnIndexOrThrow("source_url")),
    bookUrl = c.getString(c.getColumnIndexOrThrow("book_url")),
    coverPath = c.getString(c.getColumnIndexOrThrow("cover_path")),
    totalChapters = c.getInt(c.getColumnIndexOrThrow("total_chapters")),
    addedAt = c.getLong(c.getColumnIndexOrThrow("added_at")),
    lastOpenedAt = c.getLong(c.getColumnIndexOrThrow("last_opened_at")),
    progressRatio = c.getDouble(c.getColumnIndexOrThrow("progress_ratio")),
    inBookshelf = c.getColumnIndex("in_bookshelf").let { idx -> if (idx >= 0) c.getInt(idx) != 0 else true },
    isPinned = c.getColumnIndex("is_pinned").let { idx -> if (idx >= 0) c.getInt(idx) != 0 else false },
    chapterRegexOverride = c.getColumnIndex("chapter_regex_override").let { idx ->
        if (idx >= 0 && !c.isNull(idx)) c.getString(idx) else null
    },
)

internal fun readProgressRow(c: Cursor): PersistedProgressRecord = PersistedProgressRecord(
    bookId = c.getString(c.getColumnIndexOrThrow("book_id")),
    locatorJson = c.getString(c.getColumnIndexOrThrow("locator_json")),
    updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
    deviceId = c.getString(c.getColumnIndexOrThrow("device_id")),
    pendingSync = c.getInt(c.getColumnIndexOrThrow("pending_sync")) != 0,
)

internal fun readGroupRow(c: Cursor): BookGroupRecord = BookGroupRecord(
    groupId = c.getString(c.getColumnIndexOrThrow("group_id")),
    name = c.getString(c.getColumnIndexOrThrow("name")),
    sortOrder = c.getInt(c.getColumnIndexOrThrow("sort_order")),
    createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
    updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
    deleted = c.getInt(c.getColumnIndexOrThrow("deleted")) != 0,
)

internal fun readOpdsCatalogRow(c: Cursor): OpdsCatalogConfig {
    val userIdx = c.getColumnIndexOrThrow("username")
    val passIdx = c.getColumnIndexOrThrow("password")
    return OpdsCatalogConfig(
        catalogId = c.getString(c.getColumnIndexOrThrow("catalog_id")),
        name = c.getString(c.getColumnIndexOrThrow("name")),
        baseUrl = c.getString(c.getColumnIndexOrThrow("base_url")),
        username = if (c.isNull(userIdx)) null else c.getString(userIdx),
        password = if (c.isNull(passIdx)) null else c.getString(passIdx),
        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
        updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
    )
}

internal fun customThemeContentValues(t: CustomThemeRecord): ContentValues = ContentValues().apply {
    put("theme_id", t.themeId)
    put("name", t.name)
    put("background_hex", t.backgroundHex)
    put("text_hex", t.textHex)
    put("secondary_text_hex", t.secondaryTextHex)
    put("accent_hex", t.accentHex)
    put("is_dark", if (t.isDark) 1 else 0)
    put("created_at", t.createdAt)
    put("updated_at", t.updatedAt)
    put("deleted", if (t.deleted) 1 else 0)
}

internal fun readCustomThemeRow(c: Cursor): CustomThemeRecord = CustomThemeRecord(
    themeId = c.getString(c.getColumnIndexOrThrow("theme_id")),
    name = c.getString(c.getColumnIndexOrThrow("name")),
    backgroundHex = c.getString(c.getColumnIndexOrThrow("background_hex")),
    textHex = c.getString(c.getColumnIndexOrThrow("text_hex")),
    secondaryTextHex = c.getString(c.getColumnIndexOrThrow("secondary_text_hex")),
    accentHex = c.getString(c.getColumnIndexOrThrow("accent_hex")),
    isDark = c.getInt(c.getColumnIndexOrThrow("is_dark")) != 0,
    createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
    updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
    deleted = c.getInt(c.getColumnIndexOrThrow("deleted")) != 0,
)

internal fun replaceRuleContentValues(rule: ReplaceRuleRecord): ContentValues = ContentValues().apply {
    put("id", rule.id)
    put("name", rule.name)
    put("group_name", rule.groupName)
    put("pattern", rule.pattern)
    put("replacement", rule.replacement)
    put("is_regex", if (rule.isRegex) 1 else 0)
    put("enabled", if (rule.enabled) 1 else 0)
    put("scope", rule.scope)
    put("exclude_scope", rule.excludeScope)
    put("apply_to_title", if (rule.applyToTitle) 1 else 0)
    put("apply_to_content", if (rule.applyToContent) 1 else 0)
    put("sort_order", rule.sortOrder)
    put("created_at", rule.createdAt)
    put("updated_at", rule.updatedAt)
    put("deleted", if (rule.deleted) 1 else 0)
}

internal fun readReplaceRuleRow(c: Cursor): ReplaceRuleRecord = ReplaceRuleRecord(
    id = c.getString(c.getColumnIndexOrThrow("id")),
    name = c.getString(c.getColumnIndexOrThrow("name")),
    groupName = c.getString(c.getColumnIndexOrThrow("group_name")),
    pattern = c.getString(c.getColumnIndexOrThrow("pattern")),
    replacement = c.getString(c.getColumnIndexOrThrow("replacement")),
    isRegex = c.getInt(c.getColumnIndexOrThrow("is_regex")) != 0,
    enabled = c.getInt(c.getColumnIndexOrThrow("enabled")) != 0,
    scope = c.getString(c.getColumnIndexOrThrow("scope")),
    excludeScope = c.getString(c.getColumnIndexOrThrow("exclude_scope")),
    applyToTitle = c.getInt(c.getColumnIndexOrThrow("apply_to_title")) != 0,
    applyToContent = c.getInt(c.getColumnIndexOrThrow("apply_to_content")) != 0,
    sortOrder = c.getInt(c.getColumnIndexOrThrow("sort_order")),
    createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
    updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
    deleted = c.getInt(c.getColumnIndexOrThrow("deleted")) != 0,
)
