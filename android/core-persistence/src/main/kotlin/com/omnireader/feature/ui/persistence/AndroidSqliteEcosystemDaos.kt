package com.omnireader.feature.ui.persistence

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import com.omnireader.core.model.CustomThemeDao
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.OpdsCatalogConfig
import com.omnireader.core.model.OpdsCatalogDao
import com.omnireader.core.model.ReplaceRuleDao
import com.omnireader.core.model.ReplaceRuleRecord
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class SqliteOpdsCatalogDao(private val helper: OmniReaderSqliteHelper) : OpdsCatalogDao {
    override suspend fun listAll(): List<OpdsCatalogConfig> = withContext(Dispatchers.IO) {
        val out = mutableListOf<OpdsCatalogConfig>()
        helper.readableDatabase.query(
            "opds_catalogs",
            null,
            null,
            null,
            null,
            null,
            "updated_at DESC",
        ).use { c ->
            while (c.moveToNext()) {
                out.add(readOpdsCatalogRow(c))
            }
        }
        out
    }

    override suspend fun getById(catalogId: String): OpdsCatalogConfig? = withContext(Dispatchers.IO) {
        helper.readableDatabase.query(
            "opds_catalogs",
            null,
            "catalog_id = ?",
            arrayOf(catalogId),
            null,
            null,
            null,
        ).use { c ->
            if (c.moveToFirst()) readOpdsCatalogRow(c) else null
        }
    }

    override suspend fun upsert(catalog: OpdsCatalogConfig) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("catalog_id", catalog.catalogId)
            put("name", catalog.name)
            put("base_url", catalog.baseUrl)
            put("username", catalog.username)
            put("password", catalog.password)
            put("created_at", catalog.createdAt)
            put("updated_at", catalog.updatedAt)
        }
        helper.writableDatabase.insertWithOnConflict(
            "opds_catalogs",
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE,
        )
        Unit
    }

    override suspend fun deleteById(catalogId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("opds_catalogs", "catalog_id = ?", arrayOf(catalogId))
        Unit
    }
}

internal class SqliteReplaceRuleDao(private val helper: OmniReaderSqliteHelper) : ReplaceRuleDao {
    override suspend fun listAll(): List<ReplaceRuleRecord> = withContext(Dispatchers.IO) {
        val out = mutableListOf<ReplaceRuleRecord>()
        helper.readableDatabase.query(
            "replace_rules",
            null,
            null,
            null,
            null,
            null,
            "sort_order ASC, id ASC",
        ).use { c ->
            while (c.moveToNext()) {
                out.add(readReplaceRuleRow(c))
            }
        }
        out
    }

    override suspend fun listActive(): List<ReplaceRuleRecord> = withContext(Dispatchers.IO) {
        val out = mutableListOf<ReplaceRuleRecord>()
        helper.readableDatabase.query(
            "replace_rules",
            null,
            "deleted = 0",
            null,
            null,
            null,
            "sort_order ASC, id ASC",
        ).use { c ->
            while (c.moveToNext()) {
                out.add(readReplaceRuleRow(c))
            }
        }
        out
    }

    override suspend fun upsert(rule: ReplaceRuleRecord) = withContext(Dispatchers.IO) {
        val cv = replaceRuleContentValues(rule)
        helper.writableDatabase.insertWithOnConflict(
            "replace_rules",
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE,
        )
        Unit
    }

    override suspend fun upsertAll(rules: List<ReplaceRuleRecord>) = withContext(Dispatchers.IO) {
        if (rules.isEmpty()) return@withContext
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            for (r in rules) {
                db.insertWithOnConflict(
                    "replace_rules",
                    null,
                    replaceRuleContentValues(r),
                    SQLiteDatabase.CONFLICT_REPLACE,
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    override suspend fun setEnabled(id: String, enabled: Boolean, updatedAt: Long) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("enabled", if (enabled) 1 else 0)
            put("updated_at", updatedAt)
        }
        helper.writableDatabase.update("replace_rules", cv, "id = ?", arrayOf(id))
        Unit
    }

    override suspend fun softDelete(id: String, updatedAt: Long) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("deleted", 1)
            put("updated_at", updatedAt)
        }
        helper.writableDatabase.update("replace_rules", cv, "id = ?", arrayOf(id))
        Unit
    }

    override suspend fun isBookReplaceEnabled(bookId: String): Boolean = withContext(Dispatchers.IO) {
        helper.readableDatabase.query(
            "book_replace_prefs",
            arrayOf("enabled"),
            "book_id = ?",
            arrayOf(bookId),
            null,
            null,
            null,
        ).use { c ->
            if (c.moveToFirst()) c.getInt(0) != 0 else true
        }
    }

    override suspend fun setBookReplaceEnabled(bookId: String, enabled: Boolean) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("book_id", bookId)
            put("enabled", if (enabled) 1 else 0)
        }
        helper.writableDatabase.insertWithOnConflict(
            "book_replace_prefs",
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE,
        )
        Unit
    }

    override suspend fun deleteBookReplacePref(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("book_replace_prefs", "book_id = ?", arrayOf(bookId))
        Unit
    }
}

internal class SqliteCustomThemeDao(private val helper: OmniReaderSqliteHelper) : CustomThemeDao {
    override suspend fun listActive(): List<CustomThemeRecord> = withContext(Dispatchers.IO) {
        val out = mutableListOf<CustomThemeRecord>()
        helper.readableDatabase.query(
            "custom_themes",
            null,
            "deleted = 0",
            null,
            null,
            null,
            "updated_at DESC, created_at ASC",
        ).use { c ->
            while (c.moveToNext()) out.add(readCustomThemeRow(c))
        }
        out
    }

    override suspend fun listAll(): List<CustomThemeRecord> = withContext(Dispatchers.IO) {
        val out = mutableListOf<CustomThemeRecord>()
        helper.readableDatabase.query(
            "custom_themes",
            null,
            null,
            null,
            null,
            null,
            "updated_at DESC, created_at ASC",
        ).use { c ->
            while (c.moveToNext()) out.add(readCustomThemeRow(c))
        }
        out
    }

    override suspend fun getById(themeId: String): CustomThemeRecord? = withContext(Dispatchers.IO) {
        helper.readableDatabase.query(
            "custom_themes",
            null,
            "theme_id = ?",
            arrayOf(themeId),
            null,
            null,
            null,
        ).use { c ->
            if (c.moveToFirst()) readCustomThemeRow(c) else null
        }
    }

    override suspend fun upsert(theme: CustomThemeRecord) = withContext(Dispatchers.IO) {
        helper.writableDatabase.insertWithOnConflict(
            "custom_themes",
            null,
            customThemeContentValues(theme),
            SQLiteDatabase.CONFLICT_REPLACE,
        )
        Unit
    }

    override suspend fun upsertAll(themes: List<CustomThemeRecord>) = withContext(Dispatchers.IO) {
        if (themes.isEmpty()) return@withContext
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            for (t in themes) {
                db.insertWithOnConflict(
                    "custom_themes",
                    null,
                    customThemeContentValues(t),
                    SQLiteDatabase.CONFLICT_REPLACE,
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    override suspend fun softDelete(themeId: String, updatedAt: Long) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("deleted", 1)
            put("updated_at", updatedAt)
        }
        helper.writableDatabase.update("custom_themes", cv, "theme_id = ?", arrayOf(themeId))
        Unit
    }
}
