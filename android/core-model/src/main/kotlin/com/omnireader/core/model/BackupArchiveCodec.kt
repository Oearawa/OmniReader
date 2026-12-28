package com.omnireader.core.model

import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlin.math.max

private val BackupJson: Json = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
    explicitNulls = false
}

data class DecodedBackupArchive(
    val bundle: BackupBundlePayload,
    val fontBytesByPath: Map<String, ByteArray>,
)

object BackupArchiveCodec {

    suspend fun buildBackupBundle(
        store: LocalPersistenceStore,
        partialHashesByBookId: Map<String, String> = emptyMap(),
        customFonts: List<BackupFontMetadata> = emptyList(),
        nowMs: Long = System.currentTimeMillis(),
        platform: String = "ANDROID",
    ): BackupBundlePayload {
        val books = store.books.getAllBooks()
        val memberships = store.bookGroups.listAllBookGroupMemberships()
        val groups = store.bookGroups.listAllGroups()
        val allBookmarks = mutableListOf<BookBookmarkRecord>()
        val allHighlights = mutableListOf<HighlightNoteRecord>()
        for (b in books) {
            allBookmarks.addAll(store.bookmarks.listAllByBookId(b.bookId))
            allHighlights.addAll(store.highlightNotes.listAllByBookId(b.bookId))
        }
        val sessions = store.readingStats.listAllSessions()
        val progressRecords = store.progress.getAllProgress()
        val settings = store.settings.loadSettings().clamped()
        val replaceRules = store.replaceRules.listAll()
        val customThemes = store.customThemes.listAll()

        val backupBooks = books.map { b ->
            BackupBookItem(
                bookId = b.bookId,
                sourceType = b.sourceType,
                format = b.format,
                title = b.title,
                author = b.author,
                localPath = b.localPath,
                isManagedCopy = b.isManagedCopy,
                sourceUrl = b.sourceUrl,
                bookUrl = b.bookUrl,
                coverPath = b.coverPath,
                totalChapters = b.totalChapters,
                addedAt = b.addedAt,
                lastOpenedAt = b.lastOpenedAt,
                progressRatio = b.progressRatio,
                partialHash = partialHashesByBookId[b.bookId].orEmpty(),
                groupIds = memberships[b.bookId].orEmpty(),
                inBookshelf = b.inBookshelf,
                isPinned = b.isPinned,
                chapterRegexOverride = b.chapterRegexOverride,
            )
        }
        val fontFiles = customFonts.map { f ->
            BackupFontFileEntry(
                fontId = f.fontId,
                archivePath = f.archivePath,
                format = f.format,
            )
        }
        val manifest = LocalBackupManifest(
            schemaVersion = 1,
            appFormat = "omni-reader-backup/v1",
            exportedAt = nowMs,
            platform = platform,
            counts = BackupCounts(
                books = backupBooks.size,
                groups = groups.count { !it.deleted },
                bookmarks = allBookmarks.count { !it.deleted },
                highlights = allHighlights.count { !it.deleted },
                sessions = sessions.size,
                fonts = customFonts.size,
            ),
            fontFiles = fontFiles,
        )
        return BackupBundlePayload(
            manifest = manifest,
            books = backupBooks,
            groups = groups,
            bookmarks = allBookmarks,
            highlights = allHighlights,
            sessions = sessions,
            readerSettings = settings,
            customFonts = customFonts,
            replaceRules = replaceRules,
            customThemes = customThemes,
            progress = progressRecords,
        )
    }

    fun encodeBackupEntries(
        bundle: BackupBundlePayload,
        fontBytesByPath: Map<String, ByteArray> = emptyMap(),
    ): Map<String, ByteArray> {
        val out = linkedMapOf<String, ByteArray>()
        out["manifest.json"] = BackupJson.encodeToString(bundle.manifest).toByteArray(Charsets.UTF_8)
        out["books.json"] = BackupJson.encodeToString(bundle.books).toByteArray(Charsets.UTF_8)
        out["groups.json"] = BackupJson.encodeToString(bundle.groups).toByteArray(Charsets.UTF_8)
        out["bookmarks.json"] = BackupJson.encodeToString(bundle.bookmarks).toByteArray(Charsets.UTF_8)
        out["highlight_notes.json"] = BackupJson.encodeToString(bundle.highlights).toByteArray(Charsets.UTF_8)
        out["reading_sessions.json"] = BackupJson.encodeToString(bundle.sessions).toByteArray(Charsets.UTF_8)
        if (bundle.readerSettings != null) {
            out["reader_settings.json"] = BackupJson.encodeToString(bundle.readerSettings).toByteArray(Charsets.UTF_8)
        }
        out["custom_fonts.json"] = BackupJson.encodeToString(bundle.customFonts).toByteArray(Charsets.UTF_8)
        if (bundle.replaceRules.isNotEmpty()) {
            out["replace_rules.json"] = BackupJson.encodeToString(bundle.replaceRules).toByteArray(Charsets.UTF_8)
        }
        if (bundle.customThemes.isNotEmpty()) {
            out["custom_themes.json"] = BackupJson.encodeToString(bundle.customThemes).toByteArray(Charsets.UTF_8)
        }
        if (bundle.progress.isNotEmpty()) {
            out["progress.json"] = BackupJson.encodeToString(bundle.progress).toByteArray(Charsets.UTF_8)
        }
        for ((path, bytes) in fontBytesByPath) {
            if (validateBackupEntryPath(path)) {
                out[path] = bytes
            }
        }
        return out
    }

    fun decodeAndValidateBackupEntries(entries: Map<String, ByteArray>): DecodedBackupArchive {
        for (path in entries.keys) {
            require(validateBackupEntryPath(path)) { "非法备份条目路径：$path" }
        }
        val manifestRaw = entries["manifest.json"]?.toString(Charsets.UTF_8)
            ?: error("备份文件缺少 manifest.json")
        val manifest = BackupJson.decodeFromString<LocalBackupManifest>(manifestRaw)
        require(manifest.appFormat == "omni-reader-backup/v1" && manifest.schemaVersion == 1) {
            "不支持的备份格式：${manifest.appFormat} v${manifest.schemaVersion}"
        }
        val books = entries["books.json"]?.let {
            BackupJson.decodeFromString<List<BackupBookItem>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val groups = entries["groups.json"]?.let {
            BackupJson.decodeFromString<List<BookGroupRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val bookmarks = entries["bookmarks.json"]?.let {
            BackupJson.decodeFromString<List<BookBookmarkRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val highlights = entries["highlight_notes.json"]?.let {
            BackupJson.decodeFromString<List<HighlightNoteRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val sessions = entries["reading_sessions.json"]?.let {
            BackupJson.decodeFromString<List<ReadingSessionRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val settings = entries["reader_settings.json"]?.let {
            BackupJson.decodeFromString<ReaderSettings>(it.toString(Charsets.UTF_8)).clamped()
        }
        val customFonts = entries["custom_fonts.json"]?.let {
            BackupJson.decodeFromString<List<BackupFontMetadata>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val replaceRules = entries["replace_rules.json"]?.let {
            BackupJson.decodeFromString<List<ReplaceRuleRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val customThemes = entries["custom_themes.json"]?.let {
            BackupJson.decodeFromString<List<CustomThemeRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val progressRecords = entries["progress.json"]?.let {
            BackupJson.decodeFromString<List<PersistedProgressRecord>>(it.toString(Charsets.UTF_8))
        }.orEmpty()
        val fontBytes = entries.filterKeys { it.startsWith("fonts/") }
        return DecodedBackupArchive(
            bundle = BackupBundlePayload(
                manifest = manifest,
                books = books,
                groups = groups,
                bookmarks = bookmarks,
                highlights = highlights,
                sessions = sessions,
                readerSettings = settings,
                customFonts = customFonts,
                replaceRules = replaceRules,
                customThemes = customThemes,
                progress = progressRecords,
            ),
            fontBytesByPath = fontBytes,
        )
    }

    suspend fun restoreBackupIntoStore(
        store: LocalPersistenceStore,
        decoded: DecodedBackupArchive,
        localPartialHashesByBookId: Map<String, String> = emptyMap(),
        isLocalFileValid: (String?) -> Boolean = { !it.isNullOrBlank() },
        onRestoreFont: suspend (BackupFontMetadata, ByteArray) -> Boolean = { _, _ -> false },
    ): BackupRestoreSummary {
        val bundle = decoded.bundle
        val localGroups = store.bookGroups.listAllGroups()
        val mergedGroups = mergeBookGroups(localGroups, bundle.groups)
        for (g in mergedGroups) {
            store.bookGroups.upsertGroup(g)
        }

        val localBooks = store.books.getAllBooks()
        val byHash = linkedMapOf<String, PersistedBookRecord>()
        val byId = linkedMapOf<String, PersistedBookRecord>()
        for (lb in localBooks) {
            byId[lb.bookId] = lb
            val fp = localPartialHashesByBookId[lb.bookId]
            if (!fp.isNullOrBlank()) {
                byHash[fp] = lb
            }
        }

        val backupBookIdToLocalId = linkedMapOf<String, String>()
        var matchedBooks = 0
        var addedBooks = 0
        for (rb in bundle.books) {
            val matched = (rb.partialHash.takeIf { it.isNotBlank() }?.let { byHash[it] }) ?: byId[rb.bookId]
            if (matched != null) {
                matchedBooks += 1
                backupBookIdToLocalId[rb.bookId] = matched.bookId
                val useRemoteProgress = rb.lastOpenedAt > matched.lastOpenedAt ||
                    (rb.lastOpenedAt == matched.lastOpenedAt && rb.progressRatio > matched.progressRatio)
                val preservedLocalPath = if (isLocalFileValid(matched.localPath)) matched.localPath else rb.localPath
                val updated = matched.copy(
                    localPath = preservedLocalPath,
                    progressRatio = if (useRemoteProgress) rb.progressRatio else matched.progressRatio,
                    lastOpenedAt = max(matched.lastOpenedAt, rb.lastOpenedAt),
                    totalChapters = max(matched.totalChapters, rb.totalChapters),
                    inBookshelf = matched.inBookshelf || rb.inBookshelf,
                    isPinned = matched.isPinned || rb.isPinned,
                    chapterRegexOverride = rb.chapterRegexOverride ?: matched.chapterRegexOverride,
                )
                store.books.upsertBook(updated)
                if (rb.groupIds.isNotEmpty()) {
                    val existingGroups = store.bookGroups.listBookGroupIds(matched.bookId)
                    store.bookGroups.setBookGroups(matched.bookId, (existingGroups + rb.groupIds).distinct())
                }
            } else {
                addedBooks += 1
                backupBookIdToLocalId[rb.bookId] = rb.bookId
                store.books.upsertBook(
                    PersistedBookRecord(
                        bookId = rb.bookId,
                        sourceType = rb.sourceType,
                        format = rb.format,
                        title = rb.title,
                        author = rb.author,
                        localPath = rb.localPath,
                        isManagedCopy = rb.isManagedCopy,
                        sourceUrl = rb.sourceUrl,
                        bookUrl = rb.bookUrl,
                        coverPath = rb.coverPath,
                        totalChapters = rb.totalChapters,
                        addedAt = rb.addedAt,
                        lastOpenedAt = rb.lastOpenedAt,
                        progressRatio = rb.progressRatio,
                        inBookshelf = rb.inBookshelf,
                        isPinned = rb.isPinned,
                        chapterRegexOverride = rb.chapterRegexOverride,
                    ),
                )
                if (rb.groupIds.isNotEmpty()) {
                    store.bookGroups.setBookGroups(rb.bookId, rb.groupIds)
                }
            }
        }

        // Restore exact reading progress locators (LWW by updatedAt, backward compatible)
        if (bundle.progress.isNotEmpty()) {
            val localProgByBook = store.progress.getAllProgress().associateBy { it.bookId }
            for (rp in bundle.progress) {
                val targetBookId = backupBookIdToLocalId[rp.bookId] ?: rp.bookId
                val existingProg = localProgByBook[targetBookId]
                if (existingProg == null || rp.updatedAt > existingProg.updatedAt) {
                    store.progress.upsertProgress(
                        rp.copy(
                            bookId = targetBookId,
                            pendingSync = false,
                        ),
                    )
                }
            }
        }

        // Merge bookmarks & highlights per resolved local bookId
        var mergedAnnCount = 0
        val bmByBook = bundle.bookmarks.groupBy { backupBookIdToLocalId[it.bookId] ?: it.bookId }
        for ((targetBookId, remoteBms) in bmByBook) {
            val localBms = store.bookmarks.listAllByBookId(targetBookId)
            val merged = mergeBookmarks(localBms, remoteBms)
            for (item in merged) {
                store.bookmarks.upsert(item.copy(bookId = targetBookId))
            }
            mergedAnnCount += merged.count { !it.deleted }
        }
        val hlByBook = bundle.highlights.groupBy { backupBookIdToLocalId[it.bookId] ?: it.bookId }
        for ((targetBookId, remoteHls) in hlByBook) {
            val localHls = store.highlightNotes.listAllByBookId(targetBookId)
            val merged = mergeHighlightNotes(localHls, remoteHls)
            for (item in merged) {
                store.highlightNotes.upsert(item.copy(bookId = targetBookId))
            }
            mergedAnnCount += merged.count { !it.deleted }
        }

        // Merge reading sessions
        val localSessions = store.readingStats.listAllSessions()
        val localSec = localSessions.sumOf { max(0, it.durationSec) }
        val mergedSessions = mergeReadingSessions(localSessions, bundle.sessions)
        for (s in mergedSessions) {
            store.readingStats.upsertSession(s)
        }
        val addedDurationSec = max(0, mergedSessions.sumOf { max(0, it.durationSec) } - localSec)

        // Merge settings (preserving local dualColumnMode)
        if (bundle.readerSettings != null) {
            val localSettings = store.settings.loadSettings().clamped()
            val mergedSettings = mergeReaderSettings(localSettings, bundle.readerSettings)
            store.settings.saveSettings(mergedSettings)
        }

        // Restore custom font binaries
        var restoredFonts = 0
        for (meta in bundle.customFonts) {
            val bytes = decoded.fontBytesByPath[meta.archivePath] ?: continue
            if (onRestoreFont(meta, bytes)) {
                restoredFonts += 1
            }
        }

        // Optional F027 replace rules merge (backward compatible when absent in older backups)
        if (bundle.replaceRules.isNotEmpty()) {
            val localRules = store.replaceRules.listAll()
            val mergedRules = ReplaceRuleEngine.mergeReplaceRules(localRules, bundle.replaceRules)
            store.replaceRules.upsertAll(mergedRules)
        }

        // Optional custom themes merge
        if (bundle.customThemes.isNotEmpty()) {
            val localThemes = store.customThemes.listAll()
            val mergedThemes = mergeCustomThemes(localThemes, bundle.customThemes)
            store.customThemes.upsertAll(mergedThemes)
        }

        return BackupRestoreSummary(
            matchedBooks = matchedBooks,
            addedBooks = addedBooks,
            mergedGroups = mergedGroups.count { !it.deleted },
            mergedAnnotations = mergedAnnCount,
            addedDurationSec = addedDurationSec,
            restoredFonts = restoredFonts,
        )
    }
}
