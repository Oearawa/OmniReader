package com.omnireader.feature.ui.persistence

import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookGroupRecord
import com.omnireader.core.model.BookshelfFilterState
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HydratedAppState
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OpdsCatalogDao
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReadingSessionRecord
import com.omnireader.core.model.ReadingStatsSnapshot
import com.omnireader.core.model.ReplaceRuleRecord
import com.omnireader.core.model.TtsSkipRuleConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * High-level persistence repository facade decoupling UI shell & domain controllers
 * from low-level SQLite DAO internals. Designed for seamless extraction into `:core-persistence`.
 */
class AndroidPersistenceFacade(
    val coordinator: AppStatePersistenceCoordinator,
    val sqliteStore: AndroidSqlitePersistenceStore,
) {
    val opdsCatalogDao: OpdsCatalogDao get() = sqliteStore.opdsCatalogs

    suspend fun hydrateColdStart(): HydratedAppState =
        withContext(Dispatchers.IO) { coordinator.hydrateColdStart() }

    suspend fun saveReaderSettings(settings: ReaderSettings) {
        coordinator.saveReaderSettings(settings)
    }

    suspend fun upsertBook(
        book: Book,
        isManagedCopy: Boolean = false,
        allowClearMetadata: Boolean = false,
    ) {
        withContext(Dispatchers.IO) {
            coordinator.upsertBook(book, isManagedCopy = isManagedCopy, allowClearMetadata = allowClearMetadata)
        }
    }

    suspend fun saveReadingProgress(
        bookId: String,
        locator: Locator,
        deviceId: String,
        updatedAt: Long,
        pendingSync: Boolean,
    ) {
        coordinator.saveReadingProgress(
            bookId = bookId,
            locator = locator,
            deviceId = deviceId,
            updatedAt = updatedAt,
            pendingSync = pendingSync,
        )
    }

    suspend fun loadReadingProgress(bookId: String): Locator? =
        withContext(Dispatchers.IO) { coordinator.loadReadingProgress(bookId) }

    suspend fun deleteBookCompletely(bookId: String) = withContext(Dispatchers.IO) {
        val existing = sqliteStore.deleteBookRowsInTransaction(bookId)
        if (existing != null && existing.isManagedCopy && !existing.localPath.isNullOrBlank()) {
            runCatching { java.io.File(existing.localPath).delete() }
        }
        coordinator.deleteBookCompletely(bookId)
    }

    suspend fun listActiveReplaceRules(): List<ReplaceRuleRecord> =
        withContext(Dispatchers.IO) { coordinator.listActiveReplaceRules() }

    suspend fun isBookReplaceEnabled(bookId: String): Boolean =
        withContext(Dispatchers.IO) { coordinator.isBookReplaceEnabled(bookId) }

    suspend fun setBookReplaceEnabled(bookId: String, enabled: Boolean) {
        coordinator.setBookReplaceEnabled(bookId, enabled)
    }

    suspend fun listActiveCustomThemes(): List<CustomThemeRecord> =
        withContext(Dispatchers.IO) { coordinator.listActiveCustomThemes() }

    suspend fun upsertCustomTheme(theme: CustomThemeRecord) {
        coordinator.upsertCustomTheme(theme)
    }

    suspend fun softDeleteCustomTheme(themeId: String) {
        coordinator.softDeleteCustomTheme(themeId)
    }

    suspend fun getReadingStatsSnapshot(): ReadingStatsSnapshot =
        withContext(Dispatchers.IO) { coordinator.getReadingStatsSnapshot() }

    suspend fun listAllReadingSessions(): List<ReadingSessionRecord> =
        withContext(Dispatchers.IO) { coordinator.listAllReadingSessions() }

    suspend fun loadBookshelfFilterState(): BookshelfFilterState =
        withContext(Dispatchers.IO) { sqliteStore.loadBookshelfFilterState() }

    suspend fun saveBookshelfFilterState(state: BookshelfFilterState) {
        withContext(Dispatchers.IO) { sqliteStore.saveBookshelfFilterState(state) }
    }

    suspend fun listActiveBookGroups(): List<BookGroupRecord> =
        withContext(Dispatchers.IO) { coordinator.listActiveBookGroups() }

    suspend fun listAllBookGroupMemberships(): Map<String, List<String>> =
        withContext(Dispatchers.IO) { coordinator.listAllBookGroupMemberships() }

    suspend fun loadTtsSkipRuleConfig(): TtsSkipRuleConfig =
        withContext(Dispatchers.IO) { sqliteStore.loadTtsSkipRuleConfig() }

    suspend fun saveTtsSkipRuleConfig(config: TtsSkipRuleConfig) {
        withContext(Dispatchers.IO) { sqliteStore.saveTtsSkipRuleConfig(config) }
    }

    suspend fun loadTtsVoiceId(): String? =
        withContext(Dispatchers.IO) { sqliteStore.loadTtsVoiceId() }

    suspend fun saveTtsVoiceId(voiceId: String?) {
        withContext(Dispatchers.IO) { sqliteStore.saveTtsVoiceId(voiceId) }
    }

    suspend fun loadAllActiveHighlights(books: List<Book>): List<HighlightNoteRecord> =
        withContext(Dispatchers.IO) { coordinator.loadAllActiveHighlights(books) }
}
