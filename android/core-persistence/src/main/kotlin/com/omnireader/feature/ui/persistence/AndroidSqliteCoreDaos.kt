package com.omnireader.feature.ui.persistence

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.AnnotationDao
import com.omnireader.core.model.AnnotationType
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.BookDao
import com.omnireader.core.model.BookGroupDao
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookmarkDao
import com.omnireader.core.model.HighlightNoteDao
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightStyle
import com.omnireader.core.model.normalizeHighlightTags
import org.json.JSONArray
import com.omnireader.core.model.PersistedAnnotationRecord
import com.omnireader.core.model.PersistedBookRecord
import com.omnireader.core.model.PersistedProgressRecord
import com.omnireader.core.model.ProgressDao
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingStatsDao
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class SqliteBookDao(private val helper: OmniReaderSqliteHelper) : BookDao {
    override suspend fun getAllBooks(): List<PersistedBookRecord> = withContext(Dispatchers.IO) {
        val list = mutableListOf<PersistedBookRecord>()
        helper.readableDatabase.query(
            "books", null, null, null, null, null, "last_opened_at DESC",
        ).use { c ->
            while (c.moveToNext()) {
                list.add(readBookRow(c))
            }
        }
        list
    }

    override suspend fun getBook(bookId: String): PersistedBookRecord? = withContext(Dispatchers.IO) {
        helper.readableDatabase.query(
            "books", null, "book_id = ?", arrayOf(bookId), null, null, null,
        ).use { c ->
            if (c.moveToFirst()) readBookRow(c) else null
        }
    }

    override suspend fun upsertBook(record: PersistedBookRecord) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("book_id", record.bookId)
            put("source_type", record.sourceType.name)
            put("format", record.format.name)
            put("title", record.title)
            put("author", record.author)
            put("local_path", record.localPath)
            put("is_managed_copy", if (record.isManagedCopy) 1 else 0)
            put("source_url", record.sourceUrl)
            put("book_url", record.bookUrl)
            put("cover_path", record.coverPath)
            put("total_chapters", record.totalChapters)
            put("added_at", record.addedAt)
            put("last_opened_at", record.lastOpenedAt)
            put("progress_ratio", record.progressRatio)
            put("in_bookshelf", if (record.inBookshelf) 1 else 0)
            put("is_pinned", if (record.isPinned) 1 else 0)
            put("chapter_regex_override", record.chapterRegexOverride)
        }
        helper.writableDatabase.insertWithOnConflict("books", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun deleteBook(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("books", "book_id = ?", arrayOf(bookId))
        Unit
    }
}

internal class SqliteProgressDao(private val helper: OmniReaderSqliteHelper) : ProgressDao {
    override suspend fun getProgress(bookId: String): PersistedProgressRecord? = withContext(Dispatchers.IO) {
        helper.readableDatabase.query(
            "reading_progress", null, "book_id = ?", arrayOf(bookId), null, null, null,
        ).use { c ->
            if (c.moveToFirst()) readProgressRow(c) else null
        }
    }

    override suspend fun getAllProgress(): List<PersistedProgressRecord> = withContext(Dispatchers.IO) {
        val list = mutableListOf<PersistedProgressRecord>()
        helper.readableDatabase.query("reading_progress", null, null, null, null, null, null).use { c ->
            while (c.moveToNext()) {
                list.add(readProgressRow(c))
            }
        }
        list
    }

    override suspend fun upsertProgress(record: PersistedProgressRecord) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("book_id", record.bookId)
            put("locator_json", record.locatorJson)
            put("updated_at", record.updatedAt)
            put("device_id", record.deviceId)
            put("pending_sync", if (record.pendingSync) 1 else 0)
        }
        helper.writableDatabase.insertWithOnConflict("reading_progress", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun markSynced(bookId: String) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply { put("pending_sync", 0) }
        helper.writableDatabase.update("reading_progress", cv, "book_id = ?", arrayOf(bookId))
        Unit
    }

    override suspend fun deleteProgress(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("reading_progress", "book_id = ?", arrayOf(bookId))
        Unit
    }
}

internal class SqliteAnnotationDao(private val helper: OmniReaderSqliteHelper) : AnnotationDao {
    override suspend fun getAnnotationsForBook(bookId: String): List<PersistedAnnotationRecord> =
        withContext(Dispatchers.IO) {
            val list = mutableListOf<PersistedAnnotationRecord>()
            helper.readableDatabase.query(
                "annotations", null, "book_id = ?", arrayOf(bookId), null, null, "created_at ASC",
            ).use { c ->
                while (c.moveToNext()) {
                    list.add(
                        PersistedAnnotationRecord(
                            id = c.getString(c.getColumnIndexOrThrow("id")),
                            bookId = c.getString(c.getColumnIndexOrThrow("book_id")),
                            type = AnnotationType.valueOf(c.getString(c.getColumnIndexOrThrow("type"))),
                            locatorJson = c.getString(c.getColumnIndexOrThrow("locator_json")),
                            startCfi = c.getString(c.getColumnIndexOrThrow("start_cfi")),
                            endCfi = c.getString(c.getColumnIndexOrThrow("end_cfi")),
                            selectedText = c.getString(c.getColumnIndexOrThrow("selected_text")),
                            note = c.getString(c.getColumnIndexOrThrow("note")),
                            color = c.getString(c.getColumnIndexOrThrow("color")),
                            createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
                        ),
                    )
                }
            }
            list
        }

    override suspend fun upsertAnnotation(record: PersistedAnnotationRecord) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("id", record.id)
            put("book_id", record.bookId)
            put("type", record.type.name)
            put("locator_json", record.locatorJson)
            put("start_cfi", record.startCfi)
            put("end_cfi", record.endCfi)
            put("selected_text", record.selectedText)
            put("note", record.note)
            put("color", record.color)
            put("created_at", record.createdAt)
        }
        helper.writableDatabase.insertWithOnConflict("annotations", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun deleteAnnotation(id: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("annotations", "id = ?", arrayOf(id))
        Unit
    }

    override suspend fun deleteAnnotationsForBook(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("annotations", "book_id = ?", arrayOf(bookId))
        Unit
    }
}

internal class SqliteBookmarkDao(private val helper: OmniReaderSqliteHelper) : BookmarkDao {
    override suspend fun upsert(record: BookBookmarkRecord) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("id", record.id)
            put("book_id", record.bookId)
            put("book_fingerprint", record.bookFingerprint)
            put("chapter_index", record.chapterIndex)
            put("chapter_title", record.chapterTitle)
            put("char_offset", record.charOffset)
            put("cfi", record.cfi)
            put("excerpt", record.excerpt)
            put("created_at", record.createdAt)
            put("updated_at", record.updatedAt)
            put("deleted", if (record.deleted) 1 else 0)
        }
        helper.writableDatabase.insertWithOnConflict("bookmarks", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun listActiveByBookId(bookId: String): List<BookBookmarkRecord> = withContext(Dispatchers.IO) {
        queryBookmarks("book_id = ? AND deleted = 0", arrayOf(bookId))
    }

    override suspend fun listAllByBookId(bookId: String): List<BookBookmarkRecord> = withContext(Dispatchers.IO) {
        queryBookmarks("book_id = ?", arrayOf(bookId))
    }

    override suspend fun softDelete(id: String, updatedAt: Long) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("deleted", 1)
            put("updated_at", updatedAt)
        }
        helper.writableDatabase.update("bookmarks", cv, "id = ?", arrayOf(id))
        Unit
    }

    override suspend fun deleteByBookId(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("bookmarks", "book_id = ?", arrayOf(bookId))
        Unit
    }

    private fun queryBookmarks(selection: String, selectionArgs: Array<String>): List<BookBookmarkRecord> {
        val list = mutableListOf<BookBookmarkRecord>()
        helper.readableDatabase.query(
            "bookmarks",
            null,
            selection,
            selectionArgs,
            null,
            null,
            "chapter_index ASC, char_offset ASC, created_at DESC",
        ).use { c ->
            while (c.moveToNext()) {
                list.add(
                    BookBookmarkRecord(
                        id = c.getString(c.getColumnIndexOrThrow("id")),
                        bookId = c.getString(c.getColumnIndexOrThrow("book_id")),
                        bookFingerprint = c.getString(c.getColumnIndexOrThrow("book_fingerprint")),
                        chapterIndex = c.getInt(c.getColumnIndexOrThrow("chapter_index")),
                        chapterTitle = c.getString(c.getColumnIndexOrThrow("chapter_title")),
                        charOffset = c.getInt(c.getColumnIndexOrThrow("char_offset")),
                        cfi = c.getString(c.getColumnIndexOrThrow("cfi")),
                        excerpt = c.getString(c.getColumnIndexOrThrow("excerpt")),
                        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
                        updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
                        deleted = c.getInt(c.getColumnIndexOrThrow("deleted")) != 0,
                    ),
                )
            }
        }
        return list
    }
}

internal class SqliteHighlightNoteDao(private val helper: OmniReaderSqliteHelper) : HighlightNoteDao {
    private fun encodeTagsJson(tags: List<String>): String {
        val norm = normalizeHighlightTags(tags)
        if (norm.isEmpty()) return "[]"
        val arr = JSONArray()
        for (t in norm) arr.put(t)
        return arr.toString()
    }

    private fun decodeTagsJson(raw: String?): List<String> {
        if (raw.isNullOrBlank()) return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            val out = ArrayList<String>(arr.length())
            for (i in 0 until arr.length()) {
                val s = arr.optString(i, "").trim()
                if (s.isNotEmpty()) out.add(s)
            }
            normalizeHighlightTags(out)
        }.getOrElse { emptyList() }
    }

    override suspend fun upsert(record: HighlightNoteRecord) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("id", record.id)
            put("book_id", record.bookId)
            put("book_fingerprint", record.bookFingerprint)
            put("chapter_index", record.chapterIndex)
            put("chapter_title", record.chapterTitle)
            put("start_char_offset", record.startCharOffset)
            put("end_char_offset", record.endCharOffset)
            put("cfi_range", record.cfiRange)
            put("quote_text", record.quoteText)
            put("note_text", record.noteText)
            put("color", AnnotationColor.fromWireValue(record.color).wireValue)
            put("style", HighlightStyle.fromWireValue(record.style).wireValue)
            put("tags_json", encodeTagsJson(record.tags))
            put("context_prefix", record.contextPrefix)
            put("context_suffix", record.contextSuffix)
            put("created_at", record.createdAt)
            put("updated_at", record.updatedAt)
            put("deleted", if (record.deleted) 1 else 0)
        }
        helper.writableDatabase.insertWithOnConflict("highlight_notes", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun listActiveByBookId(bookId: String): List<HighlightNoteRecord> = withContext(Dispatchers.IO) {
        queryHighlights("book_id = ? AND deleted = 0", arrayOf(bookId))
    }

    override suspend fun listAllByBookId(bookId: String): List<HighlightNoteRecord> = withContext(Dispatchers.IO) {
        queryHighlights("book_id = ?", arrayOf(bookId))
    }

    override suspend fun updateNoteAndColor(
        id: String,
        noteText: String,
        color: String,
        updatedAt: Long,
        style: String?,
        tags: List<String>?,
    ) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("note_text", noteText)
            put("color", AnnotationColor.fromWireValue(color).wireValue)
            if (style != null) {
                put("style", HighlightStyle.fromWireValue(style).wireValue)
            }
            if (tags != null) {
                put("tags_json", encodeTagsJson(tags))
            }
            put("updated_at", updatedAt)
        }
        helper.writableDatabase.update("highlight_notes", cv, "id = ?", arrayOf(id))
        Unit
    }

    override suspend fun softDelete(id: String, updatedAt: Long) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("deleted", 1)
            put("updated_at", updatedAt)
        }
        helper.writableDatabase.update("highlight_notes", cv, "id = ?", arrayOf(id))
        Unit
    }

    override suspend fun deleteByBookId(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("highlight_notes", "book_id = ?", arrayOf(bookId))
        Unit
    }

    private fun queryHighlights(selection: String, selectionArgs: Array<String>): List<HighlightNoteRecord> {
        val list = mutableListOf<HighlightNoteRecord>()
        helper.readableDatabase.query(
            "highlight_notes",
            null,
            selection,
            selectionArgs,
            null,
            null,
            "chapter_index ASC, start_char_offset ASC, created_at ASC",
        ).use { c ->
            val styleIdx = c.getColumnIndex("style")
            val tagsIdx = c.getColumnIndex("tags_json")
            val prefixIdx = c.getColumnIndex("context_prefix")
            val suffixIdx = c.getColumnIndex("context_suffix")
            while (c.moveToNext()) {
                list.add(
                    HighlightNoteRecord(
                        id = c.getString(c.getColumnIndexOrThrow("id")),
                        bookId = c.getString(c.getColumnIndexOrThrow("book_id")),
                        bookFingerprint = c.getString(c.getColumnIndexOrThrow("book_fingerprint")),
                        chapterIndex = c.getInt(c.getColumnIndexOrThrow("chapter_index")),
                        chapterTitle = c.getString(c.getColumnIndexOrThrow("chapter_title")),
                        startCharOffset = c.getInt(c.getColumnIndexOrThrow("start_char_offset")),
                        endCharOffset = c.getInt(c.getColumnIndexOrThrow("end_char_offset")),
                        cfiRange = c.getString(c.getColumnIndexOrThrow("cfi_range")),
                        quoteText = c.getString(c.getColumnIndexOrThrow("quote_text")),
                        noteText = c.getString(c.getColumnIndexOrThrow("note_text")),
                        color = AnnotationColor.fromWireValue(c.getString(c.getColumnIndexOrThrow("color"))).wireValue,
                        style = if (styleIdx >= 0 && !c.isNull(styleIdx)) HighlightStyle.fromWireValue(c.getString(styleIdx)).wireValue else HighlightStyle.MARKER.wireValue,
                        tags = if (tagsIdx >= 0 && !c.isNull(tagsIdx)) decodeTagsJson(c.getString(tagsIdx)) else emptyList(),
                        contextPrefix = if (prefixIdx >= 0 && !c.isNull(prefixIdx)) c.getString(prefixIdx) else "",
                        contextSuffix = if (suffixIdx >= 0 && !c.isNull(suffixIdx)) c.getString(suffixIdx) else "",
                        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
                        updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
                        deleted = c.getInt(c.getColumnIndexOrThrow("deleted")) != 0,
                    ),
                )
            }
        }
        return list
    }
}

internal class SqliteReadingStatsDao(private val helper: OmniReaderSqliteHelper) : ReadingStatsDao {
    override suspend fun upsertSession(record: ReadingSessionRecord) = withContext(Dispatchers.IO) {
        val existing = querySessions("session_id = ?", arrayOf(record.sessionId)).firstOrNull()
        val merged = if (existing == null) {
            record
        } else {
            existing.copy(
                durationSec = maxOf(existing.durationSec, record.durationSec),
                endedAt = maxOf(existing.endedAt, record.endedAt),
                bookTitle = record.bookTitle.ifBlank { existing.bookTitle },
                bookFingerprint = record.bookFingerprint.ifBlank { existing.bookFingerprint },
            )
        }
        val cv = ContentValues().apply {
            put("session_id", merged.sessionId)
            put("book_id", merged.bookId)
            put("book_fingerprint", merged.bookFingerprint)
            put("book_title", merged.bookTitle)
            put("date_key", merged.dateKey)
            put("duration_sec", merged.durationSec)
            put("started_at", merged.startedAt)
            put("ended_at", merged.endedAt)
            put("device_id", merged.deviceId)
        }
        helper.writableDatabase.insertWithOnConflict("reading_sessions", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun listAllSessions(): List<ReadingSessionRecord> = withContext(Dispatchers.IO) {
        querySessions(null, null)
    }

    override suspend fun listSessionsByDateRange(startDateKey: String, endDateKey: String): List<ReadingSessionRecord> =
        withContext(Dispatchers.IO) {
            querySessions("date_key >= ? AND date_key <= ?", arrayOf(startDateKey, endDateKey))
        }

    override suspend fun getBookTotalDurationSec(bookId: String, bookFingerprint: String): Int =
        withContext(Dispatchers.IO) {
            val sql = if (bookFingerprint.isNotBlank()) {
                "SELECT COALESCE(SUM(duration_sec), 0) FROM reading_sessions WHERE book_id = ? OR book_fingerprint = ?"
            } else {
                "SELECT COALESCE(SUM(duration_sec), 0) FROM reading_sessions WHERE book_id = ?"
            }
            val args = if (bookFingerprint.isNotBlank()) {
                arrayOf(bookId, bookFingerprint)
            } else {
                arrayOf(bookId)
            }
            helper.readableDatabase.rawQuery(sql, args).use { c ->
                if (c.moveToFirst()) c.getInt(0) else 0
            }
        }

    override suspend fun deleteByBookId(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("reading_sessions", "book_id = ?", arrayOf(bookId))
        Unit
    }

    private fun querySessions(selection: String?, selectionArgs: Array<String>?): List<ReadingSessionRecord> {
        val list = mutableListOf<ReadingSessionRecord>()
        helper.readableDatabase.query(
            "reading_sessions",
            null,
            selection,
            selectionArgs,
            null,
            null,
            "started_at ASC, session_id ASC",
        ).use { c ->
            while (c.moveToNext()) {
                list.add(
                    ReadingSessionRecord(
                        sessionId = c.getString(c.getColumnIndexOrThrow("session_id")),
                        bookId = c.getString(c.getColumnIndexOrThrow("book_id")),
                        bookFingerprint = c.getString(c.getColumnIndexOrThrow("book_fingerprint")),
                        bookTitle = c.getString(c.getColumnIndexOrThrow("book_title")),
                        dateKey = c.getString(c.getColumnIndexOrThrow("date_key")),
                        durationSec = c.getInt(c.getColumnIndexOrThrow("duration_sec")),
                        startedAt = c.getLong(c.getColumnIndexOrThrow("started_at")),
                        endedAt = c.getLong(c.getColumnIndexOrThrow("ended_at")),
                        deviceId = c.getString(c.getColumnIndexOrThrow("device_id")),
                    ),
                )
            }
        }
        return list
    }
}

internal class SqliteBookGroupDao(private val helper: OmniReaderSqliteHelper) : BookGroupDao {
    override suspend fun listAllGroups(): List<BookGroupRecord> = withContext(Dispatchers.IO) {
        val out = mutableListOf<BookGroupRecord>()
        helper.readableDatabase.query(
            "book_groups", null, null, null, null, null, "sort_order ASC, group_id ASC",
        ).use { c ->
            while (c.moveToNext()) out.add(readGroupRow(c))
        }
        out
    }

    override suspend fun listActiveGroups(): List<BookGroupRecord> = withContext(Dispatchers.IO) {
        val out = mutableListOf<BookGroupRecord>()
        helper.readableDatabase.query(
            "book_groups", null, "deleted = 0", null, null, null, "sort_order ASC, group_id ASC",
        ).use { c ->
            while (c.moveToNext()) out.add(readGroupRow(c))
        }
        out
    }

    override suspend fun upsertGroup(group: BookGroupRecord) = withContext(Dispatchers.IO) {
        val cv = ContentValues().apply {
            put("group_id", group.groupId)
            put("name", group.name)
            put("sort_order", group.sortOrder)
            put("created_at", group.createdAt)
            put("updated_at", group.updatedAt)
            put("deleted", if (group.deleted) 1 else 0)
        }
        helper.writableDatabase.insertWithOnConflict("book_groups", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override suspend fun softDeleteGroup(groupId: String, updatedAt: Long) = withContext(Dispatchers.IO) {
        val db = helper.writableDatabase
        val cv = ContentValues().apply {
            put("deleted", 1)
            put("updated_at", updatedAt)
        }
        db.update("book_groups", cv, "group_id = ?", arrayOf(groupId))
        db.delete("book_group_memberships", "group_id = ?", arrayOf(groupId))
        Unit
    }

    override suspend fun listBookGroupIds(bookId: String): List<String> = withContext(Dispatchers.IO) {
        val out = mutableListOf<String>()
        helper.readableDatabase.query(
            "book_group_memberships", arrayOf("group_id"), "book_id = ?", arrayOf(bookId), null, null, "group_id ASC",
        ).use { c ->
            while (c.moveToNext()) out.add(c.getString(0))
        }
        out
    }

    override suspend fun listAllBookGroupMemberships(): Map<String, List<String>> = withContext(Dispatchers.IO) {
        val map = linkedMapOf<String, MutableList<String>>()
        helper.readableDatabase.query(
            "book_group_memberships", arrayOf("book_id", "group_id"), null, null, null, null, "book_id ASC, group_id ASC",
        ).use { c ->
            while (c.moveToNext()) {
                map.getOrPut(c.getString(0)) { mutableListOf() }.add(c.getString(1))
            }
        }
        map
    }

    override suspend fun setBookGroups(bookId: String, groupIds: List<String>) = withContext(Dispatchers.IO) {
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            db.delete("book_group_memberships", "book_id = ?", arrayOf(bookId))
            for (gid in groupIds.distinct()) {
                if (gid.isBlank()) continue
                val cv = ContentValues().apply {
                    put("book_id", bookId)
                    put("group_id", gid)
                }
                db.insertWithOnConflict("book_group_memberships", null, cv, SQLiteDatabase.CONFLICT_IGNORE)
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    override suspend fun addBooksToGroup(bookIds: List<String>, groupId: String) = withContext(Dispatchers.IO) {
        if (groupId.isBlank() || bookIds.isEmpty()) return@withContext
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            for (bid in bookIds.distinct()) {
                val cv = ContentValues().apply {
                    put("book_id", bid)
                    put("group_id", groupId)
                }
                db.insertWithOnConflict("book_group_memberships", null, cv, SQLiteDatabase.CONFLICT_IGNORE)
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    override suspend fun removeBookMemberships(bookId: String) = withContext(Dispatchers.IO) {
        helper.writableDatabase.delete("book_group_memberships", "book_id = ?", arrayOf(bookId))
        Unit
    }
}
