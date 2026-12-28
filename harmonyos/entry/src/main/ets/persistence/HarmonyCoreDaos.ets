import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { AnnotationDao, AnnotationType, BookDao, BookFileCleanupHandler, BookFormat, BookOriginType, PersistedAnnotationRecord, PersistedBookRecord, PersistedProgressRecord, ProgressDao, ReaderSettings, ReaderSettingsStore, createDefaultReaderSettings, decodeReaderSettings, encodeReaderSettings } from 'core_model';
import { PREFS_NAME, PREFS_SETTINGS_KEY, RdbHolder } from './HarmonyRdbHolder';

export class ArkDataBookDao implements BookDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async getAllBooks(): Promise<PersistedBookRecord[]> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('books');
    predicates.orderByDesc('last_opened_at');
    const rs = await db.query(predicates);
    const out: PersistedBookRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async getBook(bookId: string): Promise<PersistedBookRecord | null> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('books');
    predicates.equalTo('book_id', bookId);
    const rs = await db.query(predicates);
    try {
      if (rs.goToFirstRow()) {
        return this.readRow(rs);
      }
      return null;
    } finally {
      rs.close();
    }
  }

  async upsertBook(record: PersistedBookRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'book_id': record.bookId,
      'source_type': record.sourceType,
      'format': record.format,
      'title': record.title,
      'author': record.author,
      'local_path': record.localPath,
      'is_managed_copy': record.isManagedCopy ? 1 : 0,
      'source_url': record.sourceUrl,
      'book_url': record.bookUrl,
      'cover_path': record.coverPath,
      'total_chapters': record.totalChapters,
      'added_at': record.addedAt,
      'last_opened_at': record.lastOpenedAt,
      'progress_ratio': record.progressRatio,
      'in_bookshelf': record.inBookshelf !== false ? 1 : 0,
      'is_pinned': record.isPinned === true ? 1 : 0,
      'chapter_regex_override': record.chapterRegexOverride ?? null,
    };
    await db.insert('books', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteBook(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('books');
    predicates.equalTo('book_id', bookId);
    await db.delete(predicates);
  }

  private readRow(rs: relationalStore.ResultSet): PersistedBookRecord {
    const lpIdx = rs.getColumnIndex('local_path');
    const suIdx = rs.getColumnIndex('source_url');
    const buIdx = rs.getColumnIndex('book_url');
    const cpIdx = rs.getColumnIndex('cover_path');
    let inBookshelfVal = true;
    try {
      const ibIdx = rs.getColumnIndex('in_bookshelf');
      if (ibIdx >= 0 && !rs.isColumnNull(ibIdx)) {
        inBookshelfVal = rs.getLong(ibIdx) !== 0;
      }
    } catch {
      inBookshelfVal = true;
    }
    let isPinnedVal = false;
    try {
      const ipIdx = rs.getColumnIndex('is_pinned');
      if (ipIdx >= 0 && !rs.isColumnNull(ipIdx)) {
        isPinnedVal = rs.getLong(ipIdx) !== 0;
      }
    } catch {
      isPinnedVal = false;
    }
    let chapterRegexOverrideVal: string | null = null;
    try {
      const crIdx = rs.getColumnIndex('chapter_regex_override');
      if (crIdx >= 0 && !rs.isColumnNull(crIdx)) {
        const rawCr = rs.getString(crIdx);
        chapterRegexOverrideVal = rawCr.trim().length > 0 ? rawCr : null;
      }
    } catch {
      chapterRegexOverrideVal = null;
    }
    return {
      bookId: rs.getString(rs.getColumnIndex('book_id')),
      sourceType: rs.getString(rs.getColumnIndex('source_type')) as BookOriginType,
      format: rs.getString(rs.getColumnIndex('format')) as BookFormat,
      title: rs.getString(rs.getColumnIndex('title')),
      author: rs.getString(rs.getColumnIndex('author')),
      localPath: rs.isColumnNull(lpIdx) ? null : rs.getString(lpIdx),
      isManagedCopy: rs.getLong(rs.getColumnIndex('is_managed_copy')) !== 0,
      sourceUrl: rs.isColumnNull(suIdx) ? null : rs.getString(suIdx),
      bookUrl: rs.isColumnNull(buIdx) ? null : rs.getString(buIdx),
      coverPath: rs.isColumnNull(cpIdx) ? null : rs.getString(cpIdx),
      totalChapters: rs.getLong(rs.getColumnIndex('total_chapters')),
      addedAt: rs.getLong(rs.getColumnIndex('added_at')),
      lastOpenedAt: rs.getLong(rs.getColumnIndex('last_opened_at')),
      progressRatio: rs.getDouble(rs.getColumnIndex('progress_ratio')),
      inBookshelf: inBookshelfVal,
      isPinned: isPinnedVal,
      chapterRegexOverride: chapterRegexOverrideVal,
    };
  }
}

export class ArkDataProgressDao implements ProgressDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async getProgress(bookId: string): Promise<PersistedProgressRecord | null> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('reading_progress');
    predicates.equalTo('book_id', bookId);
    const rs = await db.query(predicates);
    try {
      if (rs.goToFirstRow()) {
        return this.readRow(rs);
      }
      return null;
    } finally {
      rs.close();
    }
  }

  async getAllProgress(): Promise<PersistedProgressRecord[]> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('reading_progress');
    const rs = await db.query(predicates);
    const out: PersistedProgressRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertProgress(record: PersistedProgressRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'book_id': record.bookId,
      'locator_json': record.locatorJson,
      'updated_at': record.updatedAt,
      'device_id': record.deviceId,
      'pending_sync': record.pendingSync ? 1 : 0,
    };
    await db.insert('reading_progress', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async markSynced(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('reading_progress');
    predicates.equalTo('book_id', bookId);
    const bucket: relationalStore.ValuesBucket = { 'pending_sync': 0 };
    await db.update(bucket, predicates);
  }

  async deleteProgress(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('reading_progress');
    predicates.equalTo('book_id', bookId);
    await db.delete(predicates);
  }

  private readRow(rs: relationalStore.ResultSet): PersistedProgressRecord {
    return {
      bookId: rs.getString(rs.getColumnIndex('book_id')),
      locatorJson: rs.getString(rs.getColumnIndex('locator_json')),
      updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
      deviceId: rs.getString(rs.getColumnIndex('device_id')),
      pendingSync: rs.getLong(rs.getColumnIndex('pending_sync')) !== 0,
    };
  }
}

export class ArkDataAnnotationDao implements AnnotationDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async getAnnotationsForBook(bookId: string): Promise<PersistedAnnotationRecord[]> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('annotations');
    predicates.equalTo('book_id', bookId);
    predicates.orderByAsc('created_at');
    const rs = await db.query(predicates);
    const out: PersistedAnnotationRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        const scIdx = rs.getColumnIndex('start_cfi');
        const ecIdx = rs.getColumnIndex('end_cfi');
        const noteIdx = rs.getColumnIndex('note');
        out.push({
          id: rs.getString(rs.getColumnIndex('id')),
          bookId: rs.getString(rs.getColumnIndex('book_id')),
          type: rs.getString(rs.getColumnIndex('type')) as AnnotationType,
          locatorJson: rs.getString(rs.getColumnIndex('locator_json')),
          startCfi: rs.isColumnNull(scIdx) ? null : rs.getString(scIdx),
          endCfi: rs.isColumnNull(ecIdx) ? null : rs.getString(ecIdx),
          selectedText: rs.getString(rs.getColumnIndex('selected_text')),
          note: rs.isColumnNull(noteIdx) ? null : rs.getString(noteIdx),
          color: rs.getString(rs.getColumnIndex('color')),
          createdAt: rs.getLong(rs.getColumnIndex('created_at')),
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertAnnotation(record: PersistedAnnotationRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'id': record.id,
      'book_id': record.bookId,
      'type': record.type,
      'locator_json': record.locatorJson,
      'start_cfi': record.startCfi,
      'end_cfi': record.endCfi,
      'selected_text': record.selectedText,
      'note': record.note,
      'color': record.color,
      'created_at': record.createdAt,
    };
    await db.insert('annotations', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteAnnotation(id: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('annotations');
    predicates.equalTo('id', id);
    await db.delete(predicates);
  }

  async deleteAnnotationsForBook(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('annotations');
    predicates.equalTo('book_id', bookId);
    await db.delete(predicates);
  }
}

export class ArkDataPreferencesSettingsStore implements ReaderSettingsStore {
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async loadSettings(): Promise<ReaderSettings> {
    try {
      const pref = await preferences.getPreferences(this.context, PREFS_NAME);
      const raw = await pref.get(PREFS_SETTINGS_KEY, '');
      if (typeof raw === 'string' && raw.length > 0) {
        return decodeReaderSettings(raw);
      }
      return createDefaultReaderSettings();
    } catch {
      return createDefaultReaderSettings();
    }
  }

  async saveSettings(settings: ReaderSettings): Promise<void> {
    try {
      const pref = await preferences.getPreferences(this.context, PREFS_NAME);
      await pref.put(PREFS_SETTINGS_KEY, encodeReaderSettings(settings));
      await pref.flush();
    } catch {
      // Ignore in previewer without Preferences daemon
    }
  }
}

async function removeFileAsync(targetPath: string): Promise<void> {
  try {
    const exists = await fileIo.access(targetPath);
    if (!exists) {
      return;
    }
    await fileIo.unlink(targetPath);
  } catch {
    // Ignore cleanup failure
  }
}

async function removeDirAsync(targetPath: string): Promise<void> {
  try {
    const exists = await fileIo.access(targetPath);
    if (!exists) {
      return;
    }
    await fileIo.rmdir(targetPath);
  } catch {
    // Ignore cleanup failure
  }
}

async function removePathAsync(targetPath: string): Promise<void> {
  try {
    const exists = await fileIo.access(targetPath);
    if (!exists) {
      return;
    }
    const stat = await fileIo.stat(targetPath);
    if (stat.isDirectory()) {
      await fileIo.rmdir(targetPath);
    } else {
      await fileIo.unlink(targetPath);
    }
  } catch {
    // Ignore cleanup failure
  }
}

export class HarmonyBookFileCleanupHandler implements BookFileCleanupHandler {
  private readonly cacheDir: string;
  private readonly filesDir: string;

  constructor(cacheDir: string, filesDir: string = '') {
    this.cacheDir = cacheDir;
    this.filesDir = filesDir;
  }

  async cleanupBookFiles(bookId: string, localPath: string | null, isManagedCopy: boolean): Promise<void> {
    const tasks: Promise<void>[] = [];
    if (isManagedCopy && localPath !== null && localPath.length > 0) {
      tasks.push(removePathAsync(localPath));
    }
    const safeId = bookId.replace(/[^A-Za-z0-9._-]/g, '_');
    if (this.filesDir.length > 0) {
      tasks.push(removeFileAsync(`${this.filesDir}/covers/${safeId}.jpg`));
      tasks.push(removeFileAsync(`${this.filesDir}/covers/${safeId}.tmp.jpg`));
      tasks.push(removeDirAsync(`${this.filesDir}/online_cache/${safeId}`));
    }
    tasks.push(removeDirAsync(`${this.cacheDir}/epub/${safeId}`));
    tasks.push(removeDirAsync(`${this.cacheDir}/epub_cache/${safeId}`));
    await Promise.all(tasks);
  }
}

