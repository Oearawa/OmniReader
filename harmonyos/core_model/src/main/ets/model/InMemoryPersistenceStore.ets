import { BookGroupDao, BookGroupRecord } from './BookshelfAndBackupModels';
import { OpdsCatalogConfig, OpdsCatalogDao } from './OpdsAndLanModels';
import { ReplaceRuleDao, ReplaceRuleRecord } from './ReplaceRuleAndSourceCheckModels';
import { CustomThemeDao, CustomThemeRecord } from './CustomThemeAndHeatmapModels';
import { ReadingSessionRecord, ReadingStatsDao } from './ReadingStatsAndSyncMerge';
import { LocalPersistenceStore } from './LocalPersistenceStore';
import { AnnotationColor, AnnotationDao, BookBookmarkRecord, BookDao, BookmarkDao, HighlightNoteDao, HighlightNoteRecord, HighlightStyle, PersistedAnnotationRecord, PersistedBookRecord, PersistedProgressRecord, ProgressDao, ReaderSettings, ReaderSettingsStore, createDefaultReaderSettings, normalizeAnnotationColor, normalizeHighlightStyle, normalizeHighlightTags, sanitizeReaderSettings } from './PersistenceModels';

class InMemoryBookDao implements BookDao {
  private readonly map: Map<string, PersistedBookRecord> = new Map<string, PersistedBookRecord>();

  async getAllBooks(): Promise<PersistedBookRecord[]> {
    const out: PersistedBookRecord[] = [];
    this.map.forEach((v: PersistedBookRecord) => {
      out.push(v);
    });
    out.sort((a: PersistedBookRecord, b: PersistedBookRecord) => b.lastOpenedAt - a.lastOpenedAt);
    return out;
  }

  async getBook(bookId: string): Promise<PersistedBookRecord | null> {
    return this.map.get(bookId) ?? null;
  }

  async upsertBook(record: PersistedBookRecord): Promise<void> {
    this.map.set(record.bookId, record);
  }

  async deleteBook(bookId: string): Promise<void> {
    this.map.delete(bookId);
  }
}

class InMemoryProgressDao implements ProgressDao {
  private readonly map: Map<string, PersistedProgressRecord> = new Map<string, PersistedProgressRecord>();

  async getProgress(bookId: string): Promise<PersistedProgressRecord | null> {
    return this.map.get(bookId) ?? null;
  }

  async getAllProgress(): Promise<PersistedProgressRecord[]> {
    const out: PersistedProgressRecord[] = [];
    this.map.forEach((v: PersistedProgressRecord) => {
      out.push(v);
    });
    return out;
  }

  async upsertProgress(record: PersistedProgressRecord): Promise<void> {
    this.map.set(record.bookId, record);
  }

  async markSynced(bookId: string): Promise<void> {
    const existing = this.map.get(bookId);
    if (existing !== undefined) {
      this.map.set(bookId, {
        bookId: existing.bookId,
        locatorJson: existing.locatorJson,
        updatedAt: existing.updatedAt,
        deviceId: existing.deviceId,
        pendingSync: false,
      });
    }
  }

  async deleteProgress(bookId: string): Promise<void> {
    this.map.delete(bookId);
  }
}

class InMemoryAnnotationDao implements AnnotationDao {
  private readonly map: Map<string, PersistedAnnotationRecord> = new Map<string, PersistedAnnotationRecord>();

  async getAnnotationsForBook(bookId: string): Promise<PersistedAnnotationRecord[]> {
    const out: PersistedAnnotationRecord[] = [];
    this.map.forEach((v: PersistedAnnotationRecord) => {
      if (v.bookId === bookId) {
        out.push(v);
      }
    });
    out.sort((a: PersistedAnnotationRecord, b: PersistedAnnotationRecord) => a.createdAt - b.createdAt);
    return out;
  }

  async upsertAnnotation(record: PersistedAnnotationRecord): Promise<void> {
    this.map.set(record.id, record);
  }

  async deleteAnnotation(id: string): Promise<void> {
    this.map.delete(id);
  }

  async deleteAnnotationsForBook(bookId: string): Promise<void> {
    const toDelete: string[] = [];
    this.map.forEach((v: PersistedAnnotationRecord, k: string) => {
      if (v.bookId === bookId) {
        toDelete.push(k);
      }
    });
    for (let i = 0; i < toDelete.length; i++) {
      this.map.delete(toDelete[i]);
    }
  }
}

class InMemorySettingsStore implements ReaderSettingsStore {
  private current: ReaderSettings = createDefaultReaderSettings();

  async loadSettings(): Promise<ReaderSettings> {
    return sanitizeReaderSettings(this.current);
  }

  async saveSettings(settings: ReaderSettings): Promise<void> {
    this.current = sanitizeReaderSettings(settings);
  }
}

class InMemoryBookmarkDao implements BookmarkDao {
  private readonly map: Map<string, BookBookmarkRecord> = new Map<string, BookBookmarkRecord>();

  async upsert(record: BookBookmarkRecord): Promise<void> {
    this.map.set(record.id, record);
  }

  async listActiveByBookId(bookId: string): Promise<BookBookmarkRecord[]> {
    const out: BookBookmarkRecord[] = [];
    this.map.forEach((v: BookBookmarkRecord) => {
      if (v.bookId === bookId && !v.deleted) {
        out.push(v);
      }
    });
    out.sort((a: BookBookmarkRecord, b: BookBookmarkRecord): number => {
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      if (a.charOffset !== b.charOffset) {
        return a.charOffset - b.charOffset;
      }
      return b.createdAt - a.createdAt;
    });
    return out;
  }

  async listAllByBookId(bookId: string): Promise<BookBookmarkRecord[]> {
    const out: BookBookmarkRecord[] = [];
    this.map.forEach((v: BookBookmarkRecord) => {
      if (v.bookId === bookId) {
        out.push(v);
      }
    });
    out.sort((a: BookBookmarkRecord, b: BookBookmarkRecord): number => {
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      if (a.charOffset !== b.charOffset) {
        return a.charOffset - b.charOffset;
      }
      return b.createdAt - a.createdAt;
    });
    return out;
  }

  async softDelete(id: string, updatedAt: number): Promise<void> {
    const existing = this.map.get(id);
    if (existing !== undefined) {
      this.map.set(id, {
        id: existing.id,
        bookId: existing.bookId,
        bookFingerprint: existing.bookFingerprint,
        chapterIndex: existing.chapterIndex,
        chapterTitle: existing.chapterTitle,
        charOffset: existing.charOffset,
        cfi: existing.cfi ?? null,
        excerpt: existing.excerpt,
        createdAt: existing.createdAt,
        updatedAt,
        deleted: true,
      });
    }
  }

  async deleteByBookId(bookId: string): Promise<void> {
    const toDelete: string[] = [];
    this.map.forEach((v: BookBookmarkRecord, k: string) => {
      if (v.bookId === bookId) {
        toDelete.push(k);
      }
    });
    for (let i = 0; i < toDelete.length; i++) {
      this.map.delete(toDelete[i]);
    }
  }
}

class InMemoryHighlightNoteDao implements HighlightNoteDao {
  private readonly map: Map<string, HighlightNoteRecord> = new Map<string, HighlightNoteRecord>();

  async upsert(record: HighlightNoteRecord): Promise<void> {
    this.map.set(record.id, {
      id: record.id,
      bookId: record.bookId,
      bookFingerprint: record.bookFingerprint,
      chapterIndex: record.chapterIndex,
      chapterTitle: record.chapterTitle,
      startCharOffset: record.startCharOffset,
      endCharOffset: record.endCharOffset,
      cfiRange: record.cfiRange ?? null,
      quoteText: record.quoteText,
      noteText: record.noteText,
      color: normalizeAnnotationColor(record.color),
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
      deleted: record.deleted,
    });
  }

  async listActiveByBookId(bookId: string): Promise<HighlightNoteRecord[]> {
    const out: HighlightNoteRecord[] = [];
    this.map.forEach((v: HighlightNoteRecord) => {
      if (v.bookId === bookId && !v.deleted) {
        out.push(v);
      }
    });
    out.sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      if (a.startCharOffset !== b.startCharOffset) {
        return a.startCharOffset - b.startCharOffset;
      }
      return a.createdAt - b.createdAt;
    });
    return out;
  }

  async listAllByBookId(bookId: string): Promise<HighlightNoteRecord[]> {
    const out: HighlightNoteRecord[] = [];
    this.map.forEach((v: HighlightNoteRecord) => {
      if (v.bookId === bookId) {
        out.push(v);
      }
    });
    out.sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      if (a.startCharOffset !== b.startCharOffset) {
        return a.startCharOffset - b.startCharOffset;
      }
      return a.createdAt - b.createdAt;
    });
    return out;
  }

  async updateNoteAndColor(
    id: string,
    noteText: string,
    color: AnnotationColor,
    updatedAt: number,
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void> {
    const existing = this.map.get(id);
    if (existing !== undefined) {
      this.map.set(id, {
        id: existing.id,
        bookId: existing.bookId,
        bookFingerprint: existing.bookFingerprint,
        chapterIndex: existing.chapterIndex,
        chapterTitle: existing.chapterTitle,
        startCharOffset: existing.startCharOffset,
        endCharOffset: existing.endCharOffset,
        cfiRange: existing.cfiRange ?? null,
        quoteText: existing.quoteText,
        noteText,
        color: normalizeAnnotationColor(color),
        style: style !== undefined ? normalizeHighlightStyle(style) : normalizeHighlightStyle(existing.style),
        tags: tags !== undefined ? normalizeHighlightTags(tags) : normalizeHighlightTags(existing.tags),
        contextPrefix: existing.contextPrefix ?? '',
        contextSuffix: existing.contextSuffix ?? '',
        createdAt: existing.createdAt,
        updatedAt,
        deleted: existing.deleted,
      });
    }
  }

  async softDelete(id: string, updatedAt: number): Promise<void> {
    const existing = this.map.get(id);
    if (existing !== undefined) {
      this.map.set(id, {
        id: existing.id,
        bookId: existing.bookId,
        bookFingerprint: existing.bookFingerprint,
        chapterIndex: existing.chapterIndex,
        chapterTitle: existing.chapterTitle,
        startCharOffset: existing.startCharOffset,
        endCharOffset: existing.endCharOffset,
        cfiRange: existing.cfiRange ?? null,
        quoteText: existing.quoteText,
        noteText: existing.noteText,
        color: existing.color,
        createdAt: existing.createdAt,
        updatedAt,
        deleted: true,
      });
    }
  }

  async deleteByBookId(bookId: string): Promise<void> {
    const toDelete: string[] = [];
    this.map.forEach((v: HighlightNoteRecord, k: string) => {
      if (v.bookId === bookId) {
        toDelete.push(k);
      }
    });
    for (let i = 0; i < toDelete.length; i++) {
      this.map.delete(toDelete[i]);
    }
  }
}

class InMemoryReadingStatsDao implements ReadingStatsDao {
  private readonly map: Map<string, ReadingSessionRecord> = new Map<string, ReadingSessionRecord>();

  async upsertSession(record: ReadingSessionRecord): Promise<void> {
    const prev = this.map.get(record.sessionId);
    if (prev === undefined) {
      this.map.set(record.sessionId, record);
    } else {
      this.map.set(record.sessionId, {
        sessionId: prev.sessionId,
        bookId: prev.bookId,
        bookFingerprint: record.bookFingerprint.length > 0 ? record.bookFingerprint : prev.bookFingerprint,
        bookTitle: record.bookTitle.length > 0 ? record.bookTitle : prev.bookTitle,
        dateKey: prev.dateKey,
        durationSec: Math.max(prev.durationSec, record.durationSec),
        startedAt: Math.min(prev.startedAt, record.startedAt),
        endedAt: Math.max(prev.endedAt, record.endedAt),
        deviceId: prev.deviceId,
      });
    }
  }

  async listAllSessions(): Promise<ReadingSessionRecord[]> {
    const out: ReadingSessionRecord[] = [];
    this.map.forEach((v: ReadingSessionRecord) => {
      out.push(v);
    });
    out.sort((a: ReadingSessionRecord, b: ReadingSessionRecord): number => {
      if (a.startedAt !== b.startedAt) {
        return a.startedAt - b.startedAt;
      }
      return a.sessionId > b.sessionId ? 1 : (a.sessionId < b.sessionId ? -1 : 0);
    });
    return out;
  }

  async listSessionsByDateRange(startDateKey: string, endDateKey: string): Promise<ReadingSessionRecord[]> {
    const all = await this.listAllSessions();
    const out: ReadingSessionRecord[] = [];
    for (let i = 0; i < all.length; i++) {
      const s = all[i];
      if (s.dateKey >= startDateKey && s.dateKey <= endDateKey) {
        out.push(s);
      }
    }
    return out;
  }

  async getBookTotalDurationSec(bookId: string, bookFingerprint: string = ''): Promise<number> {
    let total = 0;
    this.map.forEach((s: ReadingSessionRecord) => {
      if (s.bookId === bookId || (bookFingerprint.length > 0 && s.bookFingerprint === bookFingerprint)) {
        total += s.durationSec;
      }
    });
    return total;
  }

  async deleteByBookId(bookId: string): Promise<void> {
    const toDelete: string[] = [];
    this.map.forEach((v: ReadingSessionRecord, k: string) => {
      if (v.bookId === bookId) {
        toDelete.push(k);
      }
    });
    for (let i = 0; i < toDelete.length; i++) {
      this.map.delete(toDelete[i]);
    }
  }
}

class InMemoryBookGroupDao implements BookGroupDao {
  private readonly groups: Map<string, BookGroupRecord> = new Map<string, BookGroupRecord>();
  private readonly memberships: Map<string, Set<string>> = new Map<string, Set<string>>();

  async listAllGroups(): Promise<BookGroupRecord[]> {
    const out = Array.from(this.groups.values());
    out.sort((a: BookGroupRecord, b: BookGroupRecord): number => {
      if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
      return a.groupId < b.groupId ? -1 : (a.groupId > b.groupId ? 1 : 0);
    });
    return out;
  }

  async listActiveGroups(): Promise<BookGroupRecord[]> {
    const all = await this.listAllGroups();
    return all.filter((g: BookGroupRecord) => !g.deleted);
  }

  async upsertGroup(group: BookGroupRecord): Promise<void> {
    this.groups.set(group.groupId, group);
  }

  async softDeleteGroup(groupId: string, updatedAt: number): Promise<void> {
    const existing = this.groups.get(groupId);
    if (existing !== undefined) {
      this.groups.set(groupId, {
        groupId: existing.groupId,
        name: existing.name,
        sortOrder: existing.sortOrder,
        createdAt: existing.createdAt,
        updatedAt,
        deleted: true,
      });
    }
    this.memberships.forEach((set: Set<string>) => {
      set.delete(groupId);
    });
  }

  async listBookGroupIds(bookId: string): Promise<string[]> {
    const set = this.memberships.get(bookId);
    return set === undefined ? [] : Array.from(set.values()).sort();
  }

  async listAllBookGroupMemberships(): Promise<Record<string, string[]>> {
    const out: Record<string, string[]> = {};
    this.memberships.forEach((set: Set<string>, bid: string) => {
      out[bid] = Array.from(set.values()).sort();
    });
    return out;
  }

  async setBookGroups(bookId: string, groupIds: string[]): Promise<void> {
    if (groupIds.length === 0) {
      this.memberships.delete(bookId);
      return;
    }
    const set = new Set<string>();
    for (let i = 0; i < groupIds.length; i++) {
      set.add(groupIds[i]);
    }
    this.memberships.set(bookId, set);
  }

  async addBooksToGroup(bookIds: string[], groupId: string): Promise<void> {
    for (let i = 0; i < bookIds.length; i++) {
      const bid = bookIds[i];
      let set = this.memberships.get(bid);
      if (set === undefined) {
        set = new Set<string>();
        this.memberships.set(bid, set);
      }
      set.add(groupId);
    }
  }

  async removeBookMemberships(bookId: string): Promise<void> {
    this.memberships.delete(bookId);
  }
}

class InMemoryOpdsCatalogDao implements OpdsCatalogDao {
  private readonly map: Map<string, OpdsCatalogConfig> = new Map<string, OpdsCatalogConfig>();

  async listAll(): Promise<OpdsCatalogConfig[]> {
    const out: OpdsCatalogConfig[] = [];
    this.map.forEach((v: OpdsCatalogConfig) => {
      out.push(v);
    });
    out.sort((a: OpdsCatalogConfig, b: OpdsCatalogConfig) => b.updatedAt - a.updatedAt);
    return out;
  }

  async getById(catalogId: string): Promise<OpdsCatalogConfig | null> {
    return this.map.get(catalogId) ?? null;
  }

  async upsert(catalog: OpdsCatalogConfig): Promise<void> {
    this.map.set(catalog.catalogId, catalog);
  }

  async deleteById(catalogId: string): Promise<void> {
    this.map.delete(catalogId);
  }
}

class InMemoryReplaceRuleDao implements ReplaceRuleDao {
  private readonly map: Map<string, ReplaceRuleRecord> = new Map<string, ReplaceRuleRecord>();
  private readonly bookPrefs: Map<string, boolean> = new Map<string, boolean>();

  async listAll(): Promise<ReplaceRuleRecord[]> {
    const out = Array.from(this.map.values());
    out.sort((a: ReplaceRuleRecord, b: ReplaceRuleRecord): number => {
      if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
      return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
    });
    return out;
  }

  async listActive(): Promise<ReplaceRuleRecord[]> {
    const all = await this.listAll();
    return all.filter((r: ReplaceRuleRecord) => !r.deleted);
  }

  async upsert(rule: ReplaceRuleRecord): Promise<void> {
    this.map.set(rule.id, rule);
  }

  async upsertAll(rules: ReplaceRuleRecord[]): Promise<void> {
    for (let i = 0; i < rules.length; i++) {
      this.map.set(rules[i].id, rules[i]);
    }
  }

  async setEnabled(id: string, enabled: boolean, updatedAt: number): Promise<void> {
    const existing = this.map.get(id);
    if (existing !== undefined) {
      this.map.set(id, {
        id: existing.id,
        name: existing.name,
        groupName: existing.groupName,
        pattern: existing.pattern,
        replacement: existing.replacement,
        isRegex: existing.isRegex,
        enabled,
        scope: existing.scope,
        excludeScope: existing.excludeScope,
        applyToTitle: existing.applyToTitle,
        applyToContent: existing.applyToContent,
        sortOrder: existing.sortOrder,
        createdAt: existing.createdAt,
        updatedAt,
        deleted: existing.deleted,
      });
    }
  }

  async softDelete(id: string, updatedAt: number): Promise<void> {
    const existing = this.map.get(id);
    if (existing !== undefined) {
      this.map.set(id, {
        id: existing.id,
        name: existing.name,
        groupName: existing.groupName,
        pattern: existing.pattern,
        replacement: existing.replacement,
        isRegex: existing.isRegex,
        enabled: existing.enabled,
        scope: existing.scope,
        excludeScope: existing.excludeScope,
        applyToTitle: existing.applyToTitle,
        applyToContent: existing.applyToContent,
        sortOrder: existing.sortOrder,
        createdAt: existing.createdAt,
        updatedAt,
        deleted: true,
      });
    }
  }

  async isBookReplaceEnabled(bookId: string): Promise<boolean> {
    return this.bookPrefs.get(bookId) ?? true;
  }

  async setBookReplaceEnabled(bookId: string, enabled: boolean): Promise<void> {
    this.bookPrefs.set(bookId, enabled);
  }

  async deleteBookReplacePref(bookId: string): Promise<void> {
    this.bookPrefs.delete(bookId);
  }
}

class InMemoryCustomThemeDao implements CustomThemeDao {
  private readonly map: Map<string, CustomThemeRecord> = new Map<string, CustomThemeRecord>();

  async listAll(): Promise<CustomThemeRecord[]> {
    const out = Array.from(this.map.values());
    out.sort((a: CustomThemeRecord, b: CustomThemeRecord): number => {
      if (a.createdAt !== b.createdAt) return a.createdAt - b.createdAt;
      return a.themeId < b.themeId ? -1 : (a.themeId > b.themeId ? 1 : 0);
    });
    return out;
  }

  async listActive(): Promise<CustomThemeRecord[]> {
    const all = await this.listAll();
    return all.filter((t: CustomThemeRecord) => !t.deleted);
  }

  async getById(themeId: string): Promise<CustomThemeRecord | null> {
    return this.map.get(themeId) ?? null;
  }

  async upsert(record: CustomThemeRecord): Promise<void> {
    this.map.set(record.themeId, record);
  }

  async upsertAll(records: CustomThemeRecord[]): Promise<void> {
    for (let i = 0; i < records.length; i++) {
      this.map.set(records[i].themeId, records[i]);
    }
  }

  async softDelete(themeId: string, updatedAt: number): Promise<void> {
    const existing = this.map.get(themeId);
    if (existing !== undefined) {
      this.map.set(themeId, {
        themeId: existing.themeId,
        name: existing.name,
        backgroundHex: existing.backgroundHex,
        textHex: existing.textHex,
        secondaryTextHex: existing.secondaryTextHex,
        accentHex: existing.accentHex,
        isDark: existing.isDark,
        createdAt: existing.createdAt,
        updatedAt,
        deleted: true,
      });
    }
  }
}

export class InMemoryPersistenceStore implements LocalPersistenceStore {
  readonly books: BookDao = new InMemoryBookDao();
  readonly progress: ProgressDao = new InMemoryProgressDao();
  readonly annotations: AnnotationDao = new InMemoryAnnotationDao();
  readonly bookmarks: BookmarkDao = new InMemoryBookmarkDao();
  readonly highlightNotes: HighlightNoteDao = new InMemoryHighlightNoteDao();
  readonly readingStats: ReadingStatsDao = new InMemoryReadingStatsDao();
  readonly bookGroups: BookGroupDao = new InMemoryBookGroupDao();
  readonly opdsCatalogs: OpdsCatalogDao = new InMemoryOpdsCatalogDao();
  readonly replaceRules: ReplaceRuleDao = new InMemoryReplaceRuleDao();
  readonly customThemes: CustomThemeDao = new InMemoryCustomThemeDao();
  readonly settings: ReaderSettingsStore = new InMemorySettingsStore();
}
