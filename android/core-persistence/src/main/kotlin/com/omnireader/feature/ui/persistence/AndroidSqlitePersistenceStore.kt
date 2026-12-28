package com.omnireader.feature.ui.persistence

import android.content.Context
import com.omnireader.core.model.AnnotationDao
import com.omnireader.core.model.BookDao
import com.omnireader.core.model.BookGroupDao
import com.omnireader.core.model.BookmarkDao
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.core.model.CustomThemeDao
import com.omnireader.core.model.HighlightNoteDao
import com.omnireader.core.model.LocalPersistenceStore
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.OpdsCatalogDao
import com.omnireader.core.model.ProgressDao
import com.omnireader.core.model.ReaderSettingsStore
import com.omnireader.core.model.ReadingStatsDao
import com.omnireader.core.model.ReplaceRuleDao
import com.omnireader.core.model.TtsSkipRuleConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File

private val LocalPrefsJson: Json = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
    explicitNulls = false
}

/**
 * Production Android SQLite + Atomic Preferences [LocalPersistenceStore].
 * All database and disk operations execute off the UI thread via [Dispatchers.IO].
 */
class AndroidSqlitePersistenceStore(
    context: Context,
) : LocalPersistenceStore {
    private val appContext = context.applicationContext
    private val helper = OmniReaderSqliteHelper(appContext)

    override val books: BookDao = SqliteBookDao(helper)
    override val progress: ProgressDao = SqliteProgressDao(helper)
    override val annotations: AnnotationDao = SqliteAnnotationDao(helper)
    override val bookmarks: BookmarkDao = SqliteBookmarkDao(helper)
    override val highlightNotes: HighlightNoteDao = SqliteHighlightNoteDao(helper)
    override val readingStats: ReadingStatsDao = SqliteReadingStatsDao(helper)
    override val settings: ReaderSettingsStore =
        AtomicFileReaderSettingsStore(File(appContext.filesDir, "reader_settings.json"))
    override val bookGroups: BookGroupDao = SqliteBookGroupDao(helper)
    override val opdsCatalogs: OpdsCatalogDao = SqliteOpdsCatalogDao(helper)
    override val replaceRules: ReplaceRuleDao = SqliteReplaceRuleDao(helper)
    override val customThemes: CustomThemeDao = SqliteCustomThemeDao(helper)

    /**
     * Deletes all database rows belonging to [bookId] in a single atomic SQLite transaction.
     */
    suspend fun deleteBookRowsInTransaction(bookId: String): com.omnireader.core.model.PersistedBookRecord? =
        withContext(Dispatchers.IO) {
            val db = helper.writableDatabase
            val existing = books.getBook(bookId)
            val arg = arrayOf(bookId)
            db.beginTransaction()
            try {
                db.delete("annotations", "book_id = ?", arg)
                db.delete("bookmarks", "book_id = ?", arg)
                db.delete("highlight_notes", "book_id = ?", arg)
                db.delete("reading_progress", "book_id = ?", arg)
                db.delete("book_group_memberships", "book_id = ?", arg)
                db.delete("book_replace_prefs", "book_id = ?", arg)
                db.delete("books", "book_id = ?", arg)
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
            existing
        }

    suspend fun loadBookshelfFilterState(): BookshelfFilterState = withContext(Dispatchers.IO) {
        val prefs = appContext.getSharedPreferences("omnireader_bookshelf_prefs", Context.MODE_PRIVATE)
        val raw = prefs.getString("filter_state_json", null) ?: return@withContext BookshelfFilterState()
        runCatching { LocalPrefsJson.decodeFromString<BookshelfFilterState>(raw) }.getOrDefault(BookshelfFilterState())
    }

    suspend fun saveBookshelfFilterState(state: BookshelfFilterState) = withContext(Dispatchers.IO) {
        val prefs = appContext.getSharedPreferences("omnireader_bookshelf_prefs", Context.MODE_PRIVATE)
        prefs.edit().putString("filter_state_json", OmniJson.instance.encodeToString(state)).apply()
    }

    suspend fun loadTtsVoiceId(): String? = withContext(Dispatchers.IO) {
        val prefs = appContext.getSharedPreferences("omnireader_tts_prefs", Context.MODE_PRIVATE)
        prefs.getString("selected_voice_id", null)?.takeIf { it.isNotBlank() }
    }

    suspend fun saveTtsVoiceId(voiceId: String?) = withContext(Dispatchers.IO) {
        val prefs = appContext.getSharedPreferences("omnireader_tts_prefs", Context.MODE_PRIVATE)
        if (voiceId.isNullOrBlank()) {
            prefs.edit().remove("selected_voice_id").apply()
        } else {
            prefs.edit().putString("selected_voice_id", voiceId).apply()
        }
    }

    suspend fun loadTtsSkipRuleConfig(): TtsSkipRuleConfig = withContext(Dispatchers.IO) {
        val prefs = appContext.getSharedPreferences("omnireader_tts_prefs", Context.MODE_PRIVATE)
        val raw = prefs.getString("skip_rule_config_json", null) ?: return@withContext TtsSkipRuleConfig()
        runCatching { LocalPrefsJson.decodeFromString<TtsSkipRuleConfig>(raw) }
            .getOrDefault(TtsSkipRuleConfig())
    }

    suspend fun saveTtsSkipRuleConfig(config: TtsSkipRuleConfig) = withContext(Dispatchers.IO) {
        val prefs = appContext.getSharedPreferences("omnireader_tts_prefs", Context.MODE_PRIVATE)
        prefs.edit().putString("skip_rule_config_json", OmniJson.instance.encodeToString(config)).apply()
    }
}
