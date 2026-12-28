import { BookGroupRecord, isReservedStatusGroupId } from './BookshelfAndBackupModels';
import { ReplaceRuleRecord } from './ReplaceRuleAndSourceCheckModels';
import { CustomThemeRecord } from './CustomThemeAndHeatmapModels';
import { Book, Locator, decodeLocator, encodeLocator } from './BookModels';
import { ReadingSessionRecord, ReadingStatsSnapshot, computeReadingStatsSnapshot, epochMsToLocalDateKey, mergeBookmarks, mergeHighlightNotes, mergeReadingSessions } from './ReadingStatsAndSyncMerge';
import { LocalPersistenceStore } from './LocalPersistenceStore';
import { AnnotationColor, BookBookmarkRecord, BookFileCleanupHandler, HighlightNoteRecord, HighlightStyle, NoOpBookFileCleanupHandler, PersistedAnnotationRecord, PersistedBookRecord, PersistedProgressRecord, RawReaderSettingsInput, ReaderSettings, clampReaderSettings, formatAnnotationsMarkdown, sanitizeReaderSettings } from './PersistenceModels';

export interface HydratedAppState {
  books: Book[];
  settings: ReaderSettings;
  pendingSyncBookIds: string[];
}

/**
 * Pure ArkTS coordinator orchestrating cold-start hydration, idempotent book/source/progress/annotation
 * persistence, settings clamping, and cascading book deletion.
 */
export class AppStatePersistenceCoordinator {
  private readonly store: LocalPersistenceStore;
  private readonly cleanupHandler: BookFileCleanupHandler;

  constructor(
    store: LocalPersistenceStore,
    cleanupHandler: BookFileCleanupHandler = new NoOpBookFileCleanupHandler(),
  ) {
    this.store = store;
    this.cleanupHandler = cleanupHandler;
  }

  async hydrateColdStart(): Promise<HydratedAppState> {
    const persistedBooks = await this.store.books.getAllBooks();
    const allProgress = await this.store.progress.getAllProgress();
    const progressByBook = new Map<string, PersistedProgressRecord>();
    const pendingSyncBookIds: string[] = [];

    for (let i = 0; i < allProgress.length; i++) {
      const p = allProgress[i];
      progressByBook.set(p.bookId, p);
      if (p.pendingSync) {
        pendingSyncBookIds.push(p.bookId);
      }
    }

    const hydratedBooks: Book[] = [];
    for (let i = 0; i < persistedBooks.length; i++) {
      const rec = persistedBooks[i];
      const prog = progressByBook.get(rec.bookId);
      let locator: Locator | null = null;
      if (prog !== undefined) {
        try {
          locator = decodeLocator(prog.locatorJson);
        } catch {
          locator = null;
        }
      }
      const derivedPartialHash = /^local:[0-9a-f]{64}$/.test(rec.bookId)
        ? rec.bookId.substring(6)
        : null;
      hydratedBooks.push({
        bookId: rec.bookId,
        format: rec.format,
        title: rec.title,
        author: rec.author,
        coverUri: rec.coverPath,
        sourceType: rec.sourceType,
        localPath: rec.localPath,
        partialHash: derivedPartialHash,
        bookUrl: rec.bookUrl,
        totalChapters: rec.totalChapters,
        addedAt: rec.addedAt,
        lastReadAt: Math.max(rec.lastOpenedAt, prog !== undefined ? prog.updatedAt : 0),
        progressRatio: locator !== null ? locator.progressRatio : rec.progressRatio,
        currentLocator: locator,
        inBookshelf: rec.inBookshelf !== false,
        isPinned: rec.isPinned === true,
        chapterRegexOverride: rec.chapterRegexOverride ?? null,
      });
    }
    hydratedBooks.sort((a: Book, b: Book) => b.lastReadAt - a.lastReadAt);

    const hydratedSettings = sanitizeReaderSettings(await this.store.settings.loadSettings());
    return {
      books: hydratedBooks,
      settings: hydratedSettings,
      pendingSyncBookIds,
    };
  }

  async upsertBook(
    book: Book,
    isManagedCopy: boolean = false,
    allowClearMetadata: boolean = false,
  ): Promise<void> {
    const existing = await this.store.books.getBook(book.bookId);
    const existingProgress = existing !== null ? await this.store.progress.getProgress(book.bookId) : null;
    const incomingProgressRatio = book.currentLocator !== undefined && book.currentLocator !== null
      ? book.currentLocator.progressRatio
      : book.progressRatio;
    const preserveExistingProgress = existing !== null &&
      existing.progressRatio > 0 &&
      incomingProgressRatio <= 0 &&
      book.lastReadAt <= existing.lastOpenedAt;
    const record: PersistedBookRecord = {
      bookId: book.bookId,
      sourceType: book.sourceType,
      format: book.format,
      title: book.title,
      author: book.author,
      localPath: book.localPath ?? (existing !== null ? existing.localPath : null),
      isManagedCopy: isManagedCopy || (existing !== null && existing.isManagedCopy),
      sourceUrl: existing !== null ? existing.sourceUrl : null,
      bookUrl: book.bookUrl ?? (existing !== null ? existing.bookUrl : null),
      coverPath: allowClearMetadata
        ? (book.coverUri ?? null)
        : (book.coverUri ?? (existing !== null ? existing.coverPath : null)),
      totalChapters: Math.max(book.totalChapters, existing !== null ? existing.totalChapters : 0),
      addedAt: existing !== null ? existing.addedAt : book.addedAt,
      lastOpenedAt: Math.max(book.lastReadAt, existing !== null ? existing.lastOpenedAt : 0),
      progressRatio: preserveExistingProgress ? existing.progressRatio : incomingProgressRatio,
      inBookshelf: (book.inBookshelf !== false) || (existing !== null && existing.inBookshelf !== false),
      isPinned: book.isPinned === true,
      chapterRegexOverride: allowClearMetadata
        ? (book.chapterRegexOverride ?? null)
        : (book.chapterRegexOverride ?? (existing !== null ? (existing.chapterRegexOverride ?? null) : null)),
    };
    await this.store.books.upsertBook(record);
    if (
      book.currentLocator !== undefined &&
      book.currentLocator !== null &&
      !(preserveExistingProgress && existingProgress !== null)
    ) {
      await this.saveReadingProgress(book.bookId, book.currentLocator, '', book.lastReadAt, false);
    }
  }

  async saveReadingProgress(
    bookId: string,
    locator: Locator,
    deviceId: string = '',
    updatedAt: number = Date.now(),
    pendingSync: boolean = true,
  ): Promise<void> {
    await this.store.progress.upsertProgress({
      bookId,
      locatorJson: encodeLocator(locator),
      updatedAt,
      deviceId,
      pendingSync,
    });
    const existing = await this.store.books.getBook(bookId);
    if (existing !== null) {
      await this.store.books.upsertBook({
        bookId: existing.bookId,
        sourceType: existing.sourceType,
        format: existing.format,
        title: existing.title,
        author: existing.author,
        localPath: existing.localPath,
        isManagedCopy: existing.isManagedCopy,
        sourceUrl: existing.sourceUrl,
        bookUrl: existing.bookUrl,
        coverPath: existing.coverPath,
        totalChapters: existing.totalChapters,
        addedAt: existing.addedAt,
        lastOpenedAt: Math.max(existing.lastOpenedAt, updatedAt),
        progressRatio: locator.progressRatio,
        inBookshelf: existing.inBookshelf !== false,
        isPinned: existing.isPinned === true,
        chapterRegexOverride: existing.chapterRegexOverride ?? null,
      });
    }
  }

  async loadReadingProgress(bookId: string): Promise<Locator | null> {
    const rec = await this.store.progress.getProgress(bookId);
    if (rec === null) {
      return null;
    }
    try {
      return decodeLocator(rec.locatorJson);
    } catch {
      return null;
    }
  }

  async markProgressSynced(bookId: string): Promise<void> {
    await this.store.progress.markSynced(bookId);
  }

  async hydrateBooksAndSettingsOnly(): Promise<HydratedAppState> {
    const persistedBooks = await this.store.books.getAllBooks();
    const persistedProgress = await this.store.progress.getAllProgress();
    const progressByBook = new Map<string, PersistedProgressRecord>();
    const pendingSyncBookIds: string[] = [];

    for (let i = 0; i < persistedProgress.length; i++) {
      const p = persistedProgress[i];
      progressByBook.set(p.bookId, p);
      if (p.pendingSync) {
        pendingSyncBookIds.push(p.bookId);
      }
    }

    const hydratedBooks: Book[] = [];
    for (let i = 0; i < persistedBooks.length; i++) {
      const rec = persistedBooks[i];
      const prog = progressByBook.get(rec.bookId);
      let locator: Locator | undefined = undefined;
      if (prog !== undefined) {
        try {
          locator = decodeLocator(prog.locatorJson);
        } catch {
          locator = undefined;
        }
      }
      const derivedPartialHash = /^local:[0-9a-f]{64}$/.test(rec.bookId)
        ? rec.bookId.substring(6)
        : null;
      hydratedBooks.push({
        bookId: rec.bookId,
        format: rec.format,
        title: rec.title,
        author: rec.author,
        coverUri: rec.coverPath ?? undefined,
        sourceType: rec.sourceType,
        localPath: rec.localPath ?? undefined,
        partialHash: derivedPartialHash,
        bookUrl: rec.bookUrl ?? undefined,
        totalChapters: rec.totalChapters,
        addedAt: rec.addedAt,
        lastReadAt: Math.max(rec.lastOpenedAt, prog !== undefined ? prog.updatedAt : 0),
        progressRatio: locator !== undefined ? locator.progressRatio : rec.progressRatio,
        currentLocator: locator,
        inBookshelf: rec.inBookshelf !== false,
        isPinned: rec.isPinned === true,
        chapterRegexOverride: rec.chapterRegexOverride ?? null,
      });
    }
    hydratedBooks.sort((a: Book, b: Book) => b.lastReadAt - a.lastReadAt);

    const hydratedSettings = sanitizeReaderSettings(await this.store.settings.loadSettings());
    return {
      books: hydratedBooks,
      settings: hydratedSettings,
      pendingSyncBookIds,
    };
  }

  async saveAnnotation(record: PersistedAnnotationRecord): Promise<void> {
    await this.store.annotations.upsertAnnotation(record);
  }

  async getAnnotations(bookId: string): Promise<PersistedAnnotationRecord[]> {
    return this.store.annotations.getAnnotationsForBook(bookId);
  }

  async loadBookmarks(bookId: string): Promise<BookBookmarkRecord[]> {
    return this.store.bookmarks.listActiveByBookId(bookId);
  }

  async upsertBookmark(record: BookBookmarkRecord): Promise<void> {
    await this.store.bookmarks.upsert(record);
  }

  async deleteBookmark(id: string, updatedAt: number = Date.now()): Promise<void> {
    await this.store.bookmarks.softDelete(id, updatedAt);
  }

  async toggleBookmark(
    bookId: string,
    bookFingerprint: string,
    chapterIndex: number,
    chapterTitle: string,
    charOffset: number,
    cfi: string | null,
    excerpt: string,
    pageStartCharOffset: number = charOffset,
    pageEndCharOffset: number = charOffset + 200,
    nowMs: number = Date.now(),
  ): Promise<boolean> {
    const active = await this.store.bookmarks.listActiveByBookId(bookId);
    let existingOnPage: BookBookmarkRecord | null = null;
    for (let i = 0; i < active.length; i++) {
      const bm = active[i];
      if (cfi !== null && cfi.length > 0 && bm.cfi !== undefined && bm.cfi !== null && bm.cfi.length > 0) {
        if (bm.chapterIndex === chapterIndex && bm.cfi === cfi) {
          existingOnPage = bm;
          break;
        }
      } else if (bm.chapterIndex === chapterIndex && bm.charOffset >= pageStartCharOffset && bm.charOffset <= pageEndCharOffset) {
        existingOnPage = bm;
        break;
      }
    }
    if (existingOnPage !== null) {
      await this.store.bookmarks.softDelete(existingOnPage.id, nowMs);
      return false;
    }
    await this.store.bookmarks.upsert({
      id: `bm-${chapterIndex}-${Math.max(0, charOffset)}-${nowMs}`,
      bookId,
      bookFingerprint,
      chapterIndex,
      chapterTitle,
      charOffset: Math.max(0, charOffset),
      cfi,
      excerpt,
      createdAt: nowMs,
      updatedAt: nowMs,
      deleted: false,
    });
    return true;
  }

  async loadHighlights(bookId: string): Promise<HighlightNoteRecord[]> {
    return this.store.highlightNotes.listActiveByBookId(bookId);
  }

  async loadAllActiveHighlights(books: Book[]): Promise<HighlightNoteRecord[]> {
    const all: HighlightNoteRecord[] = [];
    for (let i = 0; i < books.length; i++) {
      const list = await this.store.highlightNotes.listActiveByBookId(books[i].bookId);
      for (let j = 0; j < list.length; j++) {
        all.push(list[j]);
      }
    }
    return all;
  }

  async upsertHighlight(record: HighlightNoteRecord): Promise<void> {
    await this.store.highlightNotes.upsert(record);
  }

  async updateHighlightNoteAndColor(
    id: string,
    noteText: string,
    color: AnnotationColor,
    updatedAt: number = Date.now(),
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void> {
    await this.store.highlightNotes.updateNoteAndColor(id, noteText, color, updatedAt, style, tags);
  }

  async deleteHighlight(id: string, updatedAt: number = Date.now()): Promise<void> {
    await this.store.highlightNotes.softDelete(id, updatedAt);
  }

  async exportAnnotationsMarkdown(bookTitle: string, bookId: string): Promise<string> {
    const highlights = await this.store.highlightNotes.listActiveByBookId(bookId);
    const bookmarks = await this.store.bookmarks.listActiveByBookId(bookId);
    return formatAnnotationsMarkdown(bookTitle, highlights, bookmarks);
  }

  async listAllBookmarksForSync(bookId: string): Promise<BookBookmarkRecord[]> {
    return this.store.bookmarks.listAllByBookId(bookId);
  }

  async listAllHighlightNotesForSync(bookId: string): Promise<HighlightNoteRecord[]> {
    return this.store.highlightNotes.listAllByBookId(bookId);
  }

  async mergeRemoteBookmarks(bookId: string, remote: BookBookmarkRecord[]): Promise<BookBookmarkRecord[]> {
    const local = await this.store.bookmarks.listAllByBookId(bookId);
    const merged = mergeBookmarks(local, remote);
    for (let i = 0; i < merged.length; i++) {
      const m = merged[i];
      await this.store.bookmarks.upsert({
        id: m.id,
        bookId,
        bookFingerprint: m.bookFingerprint,
        chapterIndex: m.chapterIndex,
        chapterTitle: m.chapterTitle,
        charOffset: m.charOffset,
        cfi: m.cfi ?? null,
        excerpt: m.excerpt,
        createdAt: m.createdAt,
        updatedAt: m.updatedAt,
        deleted: m.deleted === true,
      });
    }
    return merged;
  }

  async mergeRemoteHighlightNotes(bookId: string, remote: HighlightNoteRecord[]): Promise<HighlightNoteRecord[]> {
    const local = await this.store.highlightNotes.listAllByBookId(bookId);
    const merged = mergeHighlightNotes(local, remote);
    for (let i = 0; i < merged.length; i++) {
      const m = merged[i];
      await this.store.highlightNotes.upsert({
        id: m.id,
        bookId,
        bookFingerprint: m.bookFingerprint,
        chapterIndex: m.chapterIndex,
        chapterTitle: m.chapterTitle,
        startCharOffset: m.startCharOffset,
        endCharOffset: m.endCharOffset,
        cfiRange: m.cfiRange ?? null,
        quoteText: m.quoteText,
        noteText: m.noteText,
        color: m.color,
        createdAt: m.createdAt,
        updatedAt: m.updatedAt,
        deleted: m.deleted === true,
      });
    }
    return merged;
  }

  async recordReadingSession(record: ReadingSessionRecord): Promise<void> {
    if (record.durationSec <= 0) {
      return;
    }
    await this.store.readingStats.upsertSession(record);
  }

  async listAllReadingSessions(): Promise<ReadingSessionRecord[]> {
    return this.store.readingStats.listAllSessions();
  }

  async mergeRemoteReadingSessions(remote: ReadingSessionRecord[]): Promise<ReadingSessionRecord[]> {
    const local = await this.store.readingStats.listAllSessions();
    const merged = mergeReadingSessions(local, remote);
    for (let i = 0; i < merged.length; i++) {
      await this.store.readingStats.upsertSession(merged[i]);
    }
    return merged;
  }

  async getReadingStatsSnapshot(todayDateKey: string = epochMsToLocalDateKey(Date.now())): Promise<ReadingStatsSnapshot> {
    const sessions = await this.store.readingStats.listAllSessions();
    return computeReadingStatsSnapshot(sessions, todayDateKey);
  }

  async getBookTotalReadingSec(bookId: string, bookFingerprint: string = ''): Promise<number> {
    return this.store.readingStats.getBookTotalDurationSec(bookId, bookFingerprint);
  }

  async saveReaderSettings(settings: RawReaderSettingsInput): Promise<ReaderSettings> {
    const clamped = clampReaderSettings(settings);
    await this.store.settings.saveSettings(clamped);
    return clamped;
  }

  async loadReaderSettings(): Promise<ReaderSettings> {
    return sanitizeReaderSettings(await this.store.settings.loadSettings());
  }

  async listActiveBookGroups(): Promise<BookGroupRecord[]> {
    return this.store.bookGroups.listActiveGroups();
  }

  async upsertBookGroup(group: BookGroupRecord): Promise<void> {
    await this.store.bookGroups.upsertGroup(group);
  }

  async deleteBookGroup(groupId: string, updatedAt: number = Date.now()): Promise<void> {
    await this.store.bookGroups.softDeleteGroup(groupId, updatedAt);
  }

  async listAllBookGroupMemberships(): Promise<Record<string, string[]>> {
    return this.store.bookGroups.listAllBookGroupMemberships();
  }

  async setBookGroups(bookId: string, groupIds: string[]): Promise<void> {
    await this.store.bookGroups.setBookGroups(bookId, groupIds);
  }

  async addBooksToGroup(bookIds: string[], groupId: string): Promise<void> {
    if (isReservedStatusGroupId(groupId)) {
      for (let i = 0; i < bookIds.length; i++) {
        const bid = bookIds[i];
        if (bid.length === 0) { continue; }
        const existing = await this.store.bookGroups.listBookGroupIds(bid);
        const updated: string[] = [];
        for (let j = 0; j < existing.length; j++) {
          if (!isReservedStatusGroupId(existing[j])) {
            updated.push(existing[j]);
          }
        }
        updated.push(groupId);
        await this.store.bookGroups.setBookGroups(bid, updated);
      }
    } else {
      await this.store.bookGroups.addBooksToGroup(bookIds, groupId);
    }
  }

  async listActiveReplaceRules(): Promise<ReplaceRuleRecord[]> {
    return this.store.replaceRules.listActive();
  }

  async upsertReplaceRule(rule: ReplaceRuleRecord): Promise<void> {
    await this.store.replaceRules.upsert(rule);
  }

  async upsertReplaceRules(rules: ReplaceRuleRecord[]): Promise<void> {
    await this.store.replaceRules.upsertAll(rules);
  }

  async setReplaceRuleEnabled(id: string, enabled: boolean, updatedAt: number = Date.now()): Promise<void> {
    await this.store.replaceRules.setEnabled(id, enabled, updatedAt);
  }

  async softDeleteReplaceRule(id: string, updatedAt: number = Date.now()): Promise<void> {
    await this.store.replaceRules.softDelete(id, updatedAt);
  }

  async isBookReplaceEnabled(bookId: string): Promise<boolean> {
    return this.store.replaceRules.isBookReplaceEnabled(bookId);
  }

  async setBookReplaceEnabled(bookId: string, enabled: boolean): Promise<void> {
    await this.store.replaceRules.setBookReplaceEnabled(bookId, enabled);
  }

  async listActiveCustomThemes(): Promise<CustomThemeRecord[]> {
    return this.store.customThemes.listActive();
  }

  async listAllCustomThemes(): Promise<CustomThemeRecord[]> {
    return this.store.customThemes.listAll();
  }

  async upsertCustomTheme(record: CustomThemeRecord): Promise<void> {
    await this.store.customThemes.upsert(record);
  }

  async softDeleteCustomTheme(themeId: string, updatedAt: number = Date.now()): Promise<void> {
    await this.store.customThemes.softDelete(themeId, updatedAt);
  }

  async deleteBookCompletely(bookId: string): Promise<boolean> {
    const existing = await this.store.books.getBook(bookId);
    await this.store.annotations.deleteAnnotationsForBook(bookId);
    await this.store.bookmarks.deleteByBookId(bookId);
    await this.store.highlightNotes.deleteByBookId(bookId);
    await this.store.progress.deleteProgress(bookId);
    await this.store.bookGroups.removeBookMemberships(bookId);
    if (this.store.replaceRules.deleteBookReplacePref !== undefined) {
      await this.store.replaceRules.deleteBookReplacePref(bookId);
    }
    await this.store.books.deleteBook(bookId);
    await this.cleanupHandler.cleanupBookFiles(
      bookId,
      existing !== null ? existing.localPath : null,
      existing !== null && existing.isManagedCopy,
    );
    return existing !== null;
  }
}
