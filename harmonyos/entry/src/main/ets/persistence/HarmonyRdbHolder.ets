import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';

export const RDB_NAME: string = 'omnireader_local.db';
export const PREFS_NAME: string = 'omnireader_reader_settings';
export const PREFS_SETTINGS_KEY: string = 'reader_settings_json';

export class RdbHolder {
  private readonly context: common.UIAbilityContext;
  private store: relationalStore.RdbStore | null = null;
  private initPromise: Promise<relationalStore.RdbStore> | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async getStore(): Promise<relationalStore.RdbStore> {
    if (this.store !== null) {
      return this.store;
    }
    if (this.initPromise !== null) {
      return this.initPromise;
    }
    this.initPromise = this.initStoreInternal();
    try {
      const db = await this.initPromise;
      this.store = db;
      return db;
    } catch (err) {
      this.initPromise = null;
      throw err as Error;
    }
  }

  private async initStoreInternal(): Promise<relationalStore.RdbStore> {
    const config: relationalStore.StoreConfig = {
      name: RDB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1,
    };
    const db = await relationalStore.getRdbStore(this.context, config);
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS books (' +
        'book_id TEXT PRIMARY KEY NOT NULL,' +
        'source_type TEXT NOT NULL,' +
        'format TEXT NOT NULL,' +
        'title TEXT NOT NULL,' +
        'author TEXT NOT NULL,' +
        'local_path TEXT,' +
        'is_managed_copy INTEGER NOT NULL DEFAULT 0,' +
        'source_url TEXT,' +
        'book_url TEXT,' +
        'cover_path TEXT,' +
        'total_chapters INTEGER NOT NULL DEFAULT 0,' +
        'added_at INTEGER NOT NULL,' +
        'last_opened_at INTEGER NOT NULL,' +
        'progress_ratio REAL NOT NULL DEFAULT 0.0,' +
        'in_bookshelf INTEGER NOT NULL DEFAULT 1,' +
        'is_pinned INTEGER NOT NULL DEFAULT 0,' +
        'chapter_regex_override TEXT' +
      ')',
    );
    try {
      await db.executeSql('ALTER TABLE books ADD COLUMN in_bookshelf INTEGER NOT NULL DEFAULT 1');
    } catch {
      // Column already exists
    }
    try {
      await db.executeSql('ALTER TABLE books ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0');
    } catch {
      // Column already exists
    }
    try {
      await db.executeSql('ALTER TABLE books ADD COLUMN chapter_regex_override TEXT');
    } catch {
      // Column already exists
    }
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS reading_progress (' +
        'book_id TEXT PRIMARY KEY NOT NULL,' +
        'locator_json TEXT NOT NULL,' +
        'updated_at INTEGER NOT NULL,' +
        'device_id TEXT NOT NULL DEFAULT \'\',' +
        'pending_sync INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS annotations (' +
        'id TEXT PRIMARY KEY NOT NULL,' +
        'book_id TEXT NOT NULL,' +
        'type TEXT NOT NULL,' +
        'locator_json TEXT NOT NULL,' +
        'start_cfi TEXT,' +
        'end_cfi TEXT,' +
        'selected_text TEXT NOT NULL DEFAULT \'\',' +
        'note TEXT,' +
        'color TEXT NOT NULL DEFAULT \'#FDE047\',' +
        'created_at INTEGER NOT NULL' +
      ')',
    );
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_annotations_book_id ON annotations(book_id)');
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS bookmarks (' +
        'id TEXT PRIMARY KEY NOT NULL,' +
        'book_id TEXT NOT NULL,' +
        'book_fingerprint TEXT NOT NULL DEFAULT \'\',' +
        'chapter_index INTEGER NOT NULL DEFAULT 0,' +
        'chapter_title TEXT NOT NULL DEFAULT \'\',' +
        'char_offset INTEGER NOT NULL DEFAULT 0,' +
        'cfi TEXT,' +
        'excerpt TEXT NOT NULL DEFAULT \'\',' +
        'created_at INTEGER NOT NULL,' +
        'updated_at INTEGER NOT NULL,' +
        'deleted INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_bookmarks_book_active ON bookmarks(book_id, deleted)');
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS highlight_notes (' +
        'id TEXT PRIMARY KEY NOT NULL,' +
        'book_id TEXT NOT NULL,' +
        'book_fingerprint TEXT NOT NULL DEFAULT \'\',' +
        'chapter_index INTEGER NOT NULL DEFAULT 0,' +
        'chapter_title TEXT NOT NULL DEFAULT \'\',' +
        'start_char_offset INTEGER NOT NULL DEFAULT 0,' +
        'end_char_offset INTEGER NOT NULL DEFAULT 0,' +
        'cfi_range TEXT,' +
        'quote_text TEXT NOT NULL DEFAULT \'\',' +
        'note_text TEXT NOT NULL DEFAULT \'\',' +
        'color TEXT NOT NULL DEFAULT \'yellow\',' +
        'style TEXT NOT NULL DEFAULT \'marker\',' +
        'tags_json TEXT NOT NULL DEFAULT \'[]\',' +
        'context_prefix TEXT NOT NULL DEFAULT \'\',' +
        'context_suffix TEXT NOT NULL DEFAULT \'\',' +
        'created_at INTEGER NOT NULL,' +
        'updated_at INTEGER NOT NULL,' +
        'deleted INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_highlight_notes_book_active ON highlight_notes(book_id, deleted)');
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS reading_sessions (' +
        'session_id TEXT PRIMARY KEY NOT NULL,' +
        'book_id TEXT NOT NULL,' +
        'book_fingerprint TEXT NOT NULL DEFAULT \'\',' +
        'book_title TEXT NOT NULL DEFAULT \'\',' +
        'date_key TEXT NOT NULL,' +
        'duration_sec INTEGER NOT NULL DEFAULT 0,' +
        'started_at INTEGER NOT NULL,' +
        'ended_at INTEGER NOT NULL,' +
        'device_id TEXT NOT NULL DEFAULT \'\'' +
      ')',
    );
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_reading_sessions_date_key ON reading_sessions(date_key)');
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_reading_sessions_book_fp ON reading_sessions(book_fingerprint)');
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS book_groups (' +
        'group_id TEXT PRIMARY KEY NOT NULL,' +
        'name TEXT NOT NULL,' +
        'sort_order INTEGER NOT NULL DEFAULT 0,' +
        'created_at INTEGER NOT NULL DEFAULT 0,' +
        'updated_at INTEGER NOT NULL DEFAULT 0,' +
        'deleted INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS book_group_memberships (' +
        'book_id TEXT NOT NULL,' +
        'group_id TEXT NOT NULL,' +
        'PRIMARY KEY (book_id, group_id)' +
      ')',
    );
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_book_group_memberships_group ON book_group_memberships(group_id)');
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS opds_catalogs (' +
        'catalog_id TEXT PRIMARY KEY NOT NULL,' +
        'name TEXT NOT NULL,' +
        'base_url TEXT NOT NULL,' +
        'username TEXT,' +
        'password TEXT,' +
        'created_at INTEGER NOT NULL DEFAULT 0,' +
        'updated_at INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS replace_rules (' +
        'id TEXT PRIMARY KEY NOT NULL,' +
        'name TEXT NOT NULL,' +
        'group_name TEXT NOT NULL DEFAULT \'\',' +
        'pattern TEXT NOT NULL,' +
        'replacement TEXT NOT NULL DEFAULT \'\',' +
        'is_regex INTEGER NOT NULL DEFAULT 1,' +
        'enabled INTEGER NOT NULL DEFAULT 1,' +
        'scope TEXT NOT NULL DEFAULT \'\',' +
        'exclude_scope TEXT NOT NULL DEFAULT \'\',' +
        'apply_to_title INTEGER NOT NULL DEFAULT 0,' +
        'apply_to_content INTEGER NOT NULL DEFAULT 1,' +
        'sort_order INTEGER NOT NULL DEFAULT 0,' +
        'created_at INTEGER NOT NULL DEFAULT 0,' +
        'updated_at INTEGER NOT NULL DEFAULT 0,' +
        'deleted INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS book_replace_prefs (' +
        'book_id TEXT PRIMARY KEY NOT NULL,' +
        'enabled INTEGER NOT NULL DEFAULT 1' +
      ')',
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS custom_themes (' +
        'theme_id TEXT PRIMARY KEY NOT NULL,' +
        'name TEXT NOT NULL,' +
        'background_hex TEXT NOT NULL,' +
        'text_hex TEXT NOT NULL,' +
        'secondary_text_hex TEXT NOT NULL,' +
        'accent_hex TEXT NOT NULL,' +
        'is_dark INTEGER NOT NULL DEFAULT 0,' +
        'created_at INTEGER NOT NULL DEFAULT 0,' +
        'updated_at INTEGER NOT NULL DEFAULT 0,' +
        'deleted INTEGER NOT NULL DEFAULT 0' +
      ')',
    );
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_books_last_opened ON books(last_opened_at)');
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_reading_sessions_book_id ON reading_sessions(book_id)');
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_replace_rules_deleted_sort ON replace_rules(deleted, sort_order)');
    await db.executeSql('CREATE INDEX IF NOT EXISTS idx_custom_themes_deleted ON custom_themes(deleted)');
    const highlightMigrations: string[] = [
      'ALTER TABLE highlight_notes ADD COLUMN style TEXT NOT NULL DEFAULT \'marker\'',
      'ALTER TABLE highlight_notes ADD COLUMN tags_json TEXT NOT NULL DEFAULT \'[]\'',
      'ALTER TABLE highlight_notes ADD COLUMN context_prefix TEXT NOT NULL DEFAULT \'\'',
      'ALTER TABLE highlight_notes ADD COLUMN context_suffix TEXT NOT NULL DEFAULT \'\'',
    ];
    for (let i = 0; i < highlightMigrations.length; i++) {
      try {
        await db.executeSql(highlightMigrations[i]);
      } catch {
        // Column already exists on upgraded database.
      }
    }
    if (db.version < 2) {
      db.version = 2;
    }
    return db;
  }
}
