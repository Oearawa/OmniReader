package com.omnireader.feature.ui.persistence

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

private const val DB_NAME = "omnireader_local.db"
private const val DB_SCHEMA_VERSION = 12

private const val CREATE_CUSTOM_THEMES_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS custom_themes (
        theme_id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        background_hex TEXT NOT NULL,
        text_hex TEXT NOT NULL,
        secondary_text_hex TEXT NOT NULL,
        accent_hex TEXT NOT NULL,
        is_dark INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        deleted INTEGER NOT NULL DEFAULT 0
    )
"""

private const val CREATE_REPLACE_RULES_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS replace_rules (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        group_name TEXT NOT NULL DEFAULT '',
        pattern TEXT NOT NULL,
        replacement TEXT NOT NULL DEFAULT '',
        is_regex INTEGER NOT NULL DEFAULT 1,
        enabled INTEGER NOT NULL DEFAULT 1,
        scope TEXT NOT NULL DEFAULT '',
        exclude_scope TEXT NOT NULL DEFAULT '',
        apply_to_title INTEGER NOT NULL DEFAULT 0,
        apply_to_content INTEGER NOT NULL DEFAULT 1,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        deleted INTEGER NOT NULL DEFAULT 0
    )
"""

private const val CREATE_BOOK_REPLACE_PREFS_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS book_replace_prefs (
        book_id TEXT PRIMARY KEY NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1
    )
"""

private const val CREATE_OPDS_CATALOGS_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS opds_catalogs (
        catalog_id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        username TEXT,
        password TEXT,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0
    )
"""

private const val CREATE_BOOK_GROUPS_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS book_groups (
        group_id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        deleted INTEGER NOT NULL DEFAULT 0
    )
"""

private const val CREATE_BOOK_GROUP_MEMBERSHIPS_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS book_group_memberships (
        book_id TEXT NOT NULL,
        group_id TEXT NOT NULL,
        PRIMARY KEY (book_id, group_id)
    )
"""

private const val CREATE_READING_SESSIONS_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS reading_sessions (
        session_id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL,
        book_fingerprint TEXT NOT NULL DEFAULT '',
        book_title TEXT NOT NULL DEFAULT '',
        date_key TEXT NOT NULL,
        duration_sec INTEGER NOT NULL DEFAULT 0,
        started_at INTEGER NOT NULL,
        ended_at INTEGER NOT NULL,
        device_id TEXT NOT NULL DEFAULT ''
    )
"""

private const val CREATE_BOOKMARKS_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS bookmarks (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL,
        book_fingerprint TEXT NOT NULL DEFAULT '',
        chapter_index INTEGER NOT NULL DEFAULT 0,
        chapter_title TEXT NOT NULL DEFAULT '',
        char_offset INTEGER NOT NULL DEFAULT 0,
        cfi TEXT,
        excerpt TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0
    )
"""

private const val CREATE_HIGHLIGHT_NOTES_TABLE_SQL = """
    CREATE TABLE IF NOT EXISTS highlight_notes (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL,
        book_fingerprint TEXT NOT NULL DEFAULT '',
        chapter_index INTEGER NOT NULL DEFAULT 0,
        chapter_title TEXT NOT NULL DEFAULT '',
        start_char_offset INTEGER NOT NULL DEFAULT 0,
        end_char_offset INTEGER NOT NULL DEFAULT 0,
        cfi_range TEXT,
        quote_text TEXT NOT NULL DEFAULT '',
        note_text TEXT NOT NULL DEFAULT '',
        color TEXT NOT NULL DEFAULT 'yellow',
        style TEXT NOT NULL DEFAULT 'marker',
        tags_json TEXT NOT NULL DEFAULT '[]',
        context_prefix TEXT NOT NULL DEFAULT '',
        context_suffix TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0
    )
"""

internal class OmniReaderSqliteHelper(context: Context) : SQLiteOpenHelper(context, DB_NAME, null, DB_SCHEMA_VERSION) {
    private fun ensureF020AnnotationTables(db: SQLiteDatabase) {
        db.execSQL(CREATE_BOOKMARKS_TABLE_SQL.trimIndent())
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_bookmarks_book_active ON bookmarks(book_id, deleted)")
        db.execSQL(CREATE_HIGHLIGHT_NOTES_TABLE_SQL.trimIndent())
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_highlight_notes_book_active ON highlight_notes(book_id, deleted)")
    }

    private fun ensureF021ReadingStatsTable(db: SQLiteDatabase) {
        db.execSQL(CREATE_READING_SESSIONS_TABLE_SQL.trimIndent())
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_reading_sessions_date_key ON reading_sessions(date_key)")
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_reading_sessions_book_fp ON reading_sessions(book_fingerprint)")
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_reading_sessions_book_id ON reading_sessions(book_id)")
    }

    private fun ensureF023BookGroupTables(db: SQLiteDatabase) {
        db.execSQL(CREATE_BOOK_GROUPS_TABLE_SQL.trimIndent())
        db.execSQL(CREATE_BOOK_GROUP_MEMBERSHIPS_TABLE_SQL.trimIndent())
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_book_group_memberships_group ON book_group_memberships(group_id)")
    }

    private fun ensureF026OpdsCatalogsTable(db: SQLiteDatabase) {
        db.execSQL(CREATE_OPDS_CATALOGS_TABLE_SQL.trimIndent())
    }

    private fun ensureF027ReplaceRuleTables(db: SQLiteDatabase) {
        db.execSQL(CREATE_REPLACE_RULES_TABLE_SQL.trimIndent())
        db.execSQL(CREATE_BOOK_REPLACE_PREFS_TABLE_SQL.trimIndent())
    }

    private fun ensureF028CustomThemesTable(db: SQLiteDatabase) {
        db.execSQL(CREATE_CUSTOM_THEMES_TABLE_SQL.trimIndent())
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS books (
                book_id TEXT PRIMARY KEY NOT NULL,
                source_type TEXT NOT NULL,
                format TEXT NOT NULL,
                title TEXT NOT NULL,
                author TEXT NOT NULL,
                local_path TEXT,
                is_managed_copy INTEGER NOT NULL DEFAULT 0,
                source_url TEXT,
                book_url TEXT,
                cover_path TEXT,
                total_chapters INTEGER NOT NULL DEFAULT 0,
                added_at INTEGER NOT NULL,
                last_opened_at INTEGER NOT NULL,
                progress_ratio REAL NOT NULL DEFAULT 0.0,
                in_bookshelf INTEGER NOT NULL DEFAULT 1,
                is_pinned INTEGER NOT NULL DEFAULT 0,
                chapter_regex_override TEXT
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS reading_progress (
                book_id TEXT PRIMARY KEY NOT NULL,
                locator_json TEXT NOT NULL,
                updated_at INTEGER NOT NULL,
                device_id TEXT NOT NULL DEFAULT '',
                pending_sync INTEGER NOT NULL DEFAULT 0
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS annotations (
                id TEXT PRIMARY KEY NOT NULL,
                book_id TEXT NOT NULL,
                type TEXT NOT NULL,
                locator_json TEXT NOT NULL,
                start_cfi TEXT,
                end_cfi TEXT,
                selected_text TEXT NOT NULL DEFAULT '',
                note TEXT,
                color TEXT NOT NULL DEFAULT '#FDE047',
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_annotations_book_id ON annotations(book_id)")
        ensureF020AnnotationTables(db)
        ensureF021ReadingStatsTable(db)
        ensureF023BookGroupTables(db)
        ensureF026OpdsCatalogsTable(db)
        ensureF027ReplaceRuleTables(db)
        ensureF028CustomThemesTable(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        onCreate(db)
        if (oldVersion < 2) {
            ensureF020AnnotationTables(db)
        }
        if (oldVersion < 3) {
            ensureF021ReadingStatsTable(db)
        }
        if (oldVersion < 4) {
            ensureF023BookGroupTables(db)
        }
        if (oldVersion < 6) {
            ensureF026OpdsCatalogsTable(db)
        }
        if (oldVersion < 7) {
            ensureF027ReplaceRuleTables(db)
        }
        if (oldVersion < 8) {
            ensureF028CustomThemesTable(db)
        }
        if (oldVersion < 9) {
            runCatching {
                db.execSQL("ALTER TABLE books ADD COLUMN in_bookshelf INTEGER NOT NULL DEFAULT 1")
            }
        }
        if (oldVersion < 10) {
            runCatching {
                db.execSQL("ALTER TABLE books ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0")
            }
        }
        if (oldVersion < 11) {
            runCatching {
                db.execSQL("ALTER TABLE books ADD COLUMN chapter_regex_override TEXT")
            }
        }
        if (oldVersion < 12) {
            runCatching { db.execSQL("ALTER TABLE highlight_notes ADD COLUMN style TEXT NOT NULL DEFAULT 'marker'") }
            runCatching { db.execSQL("ALTER TABLE highlight_notes ADD COLUMN tags_json TEXT NOT NULL DEFAULT '[]'") }
            runCatching { db.execSQL("ALTER TABLE highlight_notes ADD COLUMN context_prefix TEXT NOT NULL DEFAULT ''") }
            runCatching { db.execSQL("ALTER TABLE highlight_notes ADD COLUMN context_suffix TEXT NOT NULL DEFAULT ''") }
        }
    }
}
