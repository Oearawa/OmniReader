import { BookFormat, BookOriginType } from './BookModels';
import { BookGroupRecord, ReadingSessionRecord } from './CoreRecordTypes';
import {
  BookBookmarkRecord,
  HighlightNoteRecord,
  PersistedBookRecord,
  PersistedProgressRecord,
  ReaderSettings,
} from './PersistenceModels';
import { ReplaceRuleRecord } from './ReplaceRuleAndSourceCheckModels';
import { CustomThemeRecord } from './CustomThemeAndHeatmapModels';

export { BookGroupRecord } from './CoreRecordTypes';

export type BookshelfStatusFilter = 'all' | 'reading' | 'unread' | 'finished';
export type BookshelfFormatFilter = 'ALL' | 'EPUB' | 'MOBI' | 'AZW3' | 'FB2' | 'TXT' | 'PDF' | 'WEB';
export type BookshelfSortBy = 'recent' | 'added' | 'title' | 'progress';
export type BookshelfViewMode = 'grid' | 'list';

export interface BookshelfFilterState {
  statusFilter: BookshelfStatusFilter;
  formatFilter: BookshelfFormatFilter;
  groupId: string | null;
  sortBy: BookshelfSortBy;
  viewMode: BookshelfViewMode;
}

export function createDefaultBookshelfFilterState(): BookshelfFilterState {
  return {
    statusFilter: 'all',
    formatFilter: 'ALL',
    groupId: null,
    sortBy: 'recent',
    viewMode: 'grid',
  };
}

export interface BackupFontFileEntry {
  fontId: string;
  archivePath: string;
  format: string;
}

export interface BackupCounts {
  books: number;
  groups: number;
  bookmarks: number;
  highlights: number;
  sessions: number;
  fonts: number;
}

export interface LocalBackupManifest {
  schemaVersion: number;
  appFormat: string;
  exportedAt: number;
  platform: string;
  counts: BackupCounts;
  fontFiles: BackupFontFileEntry[];
}

export interface BackupBookItem {
  bookId: string;
  sourceType: BookOriginType;
  format: BookFormat;
  title: string;
  author: string;
  localPath: string | null;
  isManagedCopy: boolean;
  sourceUrl: string | null;
  bookUrl: string | null;
  coverPath: string | null;
  totalChapters: number;
  addedAt: number;
  lastOpenedAt: number;
  progressRatio: number;
  partialHash: string;
  groupIds: string[];
  inBookshelf?: boolean;
  isPinned?: boolean;
  chapterRegexOverride?: string | null;
}

export interface BackupFontMetadata {
  fontId: string;
  displayName: string;
  format: string;
  fileSizeBytes: number;
  importedAt: number;
  archivePath: string;
}

export interface BackupBundlePayload {
  manifest: LocalBackupManifest;
  books: BackupBookItem[];
  groups: BookGroupRecord[];
  bookmarks: BookBookmarkRecord[];
  highlights: HighlightNoteRecord[];
  sessions: ReadingSessionRecord[];
  readerSettings: ReaderSettings | null;
  customFonts: BackupFontMetadata[];
  replaceRules?: ReplaceRuleRecord[];
  customThemes?: CustomThemeRecord[];
  progress?: PersistedProgressRecord[];
}

export interface BackupRestoreSummary {
  matchedBooks: number;
  addedBooks: number;
  mergedGroups: number;
  mergedAnnotations: number;
  addedDurationSec: number;
  restoredFonts: number;
}

export interface BookGroupDao {
  listAllGroups(): Promise<BookGroupRecord[]>;
  listActiveGroups(): Promise<BookGroupRecord[]>;
  upsertGroup(group: BookGroupRecord): Promise<void>;
  softDeleteGroup(groupId: string, updatedAt: number): Promise<void>;
  listBookGroupIds(bookId: string): Promise<string[]>;
  listAllBookGroupMemberships(): Promise<Record<string, string[]>>;
  setBookGroups(bookId: string, groupIds: string[]): Promise<void>;
  addBooksToGroup(bookIds: string[], groupId: string): Promise<void>;
  removeBookMemberships(bookId: string): Promise<void>;
}

export const STATUS_GROUP_PREFIX = '__status__:';
export const STATUS_GROUP_READING = `${STATUS_GROUP_PREFIX}reading`;
export const STATUS_GROUP_UNREAD = `${STATUS_GROUP_PREFIX}unread`;
export const STATUS_GROUP_FINISHED = `${STATUS_GROUP_PREFIX}finished`;

export function isReservedStatusGroupId(groupId: string): boolean {
  return groupId === STATUS_GROUP_READING ||
    groupId === STATUS_GROUP_UNREAD ||
    groupId === STATUS_GROUP_FINISHED;
}

export function resolveBookEffectiveStatus(
  progressRatio: number,
  bookGroupIds: string[] = [],
): BookshelfStatusFilter {
  if (bookGroupIds.indexOf(STATUS_GROUP_FINISHED) >= 0) {
    return 'finished';
  }
  if (bookGroupIds.indexOf(STATUS_GROUP_READING) >= 0) {
    return 'reading';
  }
  if (bookGroupIds.indexOf(STATUS_GROUP_UNREAD) >= 0) {
    return 'unread';
  }
  if (progressRatio >= 0.995) {
    return 'finished';
  }
  if (progressRatio > 0.0) {
    return 'reading';
  }
  return 'unread';
}

export function filterAndSortBooks(
  books: PersistedBookRecord[],
  filterState: BookshelfFilterState,
  groupMembershipMap: Record<string, string[]> = {},
): PersistedBookRecord[] {
  const filtered: PersistedBookRecord[] = [];
  for (let i = 0; i < books.length; i++) {
    const book = books[i];
    const groups = groupMembershipMap[book.bookId] ?? [];
    const effectiveStatus = resolveBookEffectiveStatus(book.progressRatio, groups);
    if (filterState.statusFilter === 'reading' && effectiveStatus !== 'reading') {
      continue;
    }
    if (filterState.statusFilter === 'finished' && effectiveStatus !== 'finished') {
      continue;
    }
    if (filterState.statusFilter === 'unread' && effectiveStatus !== 'unread') {
      continue;
    }
    if (filterState.formatFilter !== 'ALL' && book.format !== filterState.formatFilter) {
      continue;
    }
    if (filterState.groupId !== null && filterState.groupId.length > 0) {
      if (groups.indexOf(filterState.groupId) < 0) {
        continue;
      }
    }
    filtered.push(book);
  }
  const collator = new Intl.Collator('zh-CN');
  filtered.sort((a: PersistedBookRecord, b: PersistedBookRecord): number => {
    const aPin = a.isPinned === true ? 1 : 0;
    const bPin = b.isPinned === true ? 1 : 0;
    if (bPin !== aPin) {
      return bPin - aPin;
    }
    let cmp = 0;
    if (filterState.sortBy === 'added') {
      cmp = b.addedAt - a.addedAt;
    } else if (filterState.sortBy === 'title') {
      cmp = collator.compare(a.title, b.title);
    } else if (filterState.sortBy === 'progress') {
      if (Math.abs(b.progressRatio - a.progressRatio) > 1e-6) {
        cmp = b.progressRatio > a.progressRatio ? 1 : -1;
      }
    } else {
      cmp = b.lastOpenedAt - a.lastOpenedAt;
    }
    if (cmp !== 0) {
      return cmp;
    }
    return a.bookId < b.bookId ? -1 : (a.bookId > b.bookId ? 1 : 0);
  });
  return filtered;
}

export function mergeBookGroups(
  localGroups: BookGroupRecord[],
  remoteGroups: BookGroupRecord[],
): BookGroupRecord[] {
  const byId = new Map<string, BookGroupRecord>();
  const upsert = (item: BookGroupRecord): void => {
    if (item.groupId.length === 0) {
      return;
    }
    const existing = byId.get(item.groupId);
    if (existing === undefined) {
      byId.set(item.groupId, {
        groupId: item.groupId,
        name: item.name,
        sortOrder: item.sortOrder,
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
        deleted: item.deleted === true,
      });
      return;
    }
    if (item.updatedAt > existing.updatedAt || (item.updatedAt === existing.updatedAt && item.deleted && !existing.deleted)) {
      byId.set(item.groupId, {
        groupId: item.groupId,
        name: item.name,
        sortOrder: item.sortOrder,
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
        deleted: item.deleted === true,
      });
    }
  };
  for (let i = 0; i < localGroups.length; i++) {
    upsert(localGroups[i]);
  }
  for (let i = 0; i < remoteGroups.length; i++) {
    upsert(remoteGroups[i]);
  }
  const merged = Array.from(byId.values());
  merged.sort((a: BookGroupRecord, b: BookGroupRecord): number => {
    if (a.sortOrder !== b.sortOrder) {
      return a.sortOrder - b.sortOrder;
    }
    return a.groupId < b.groupId ? -1 : (a.groupId > b.groupId ? 1 : 0);
  });
  return merged;
}

const BACKUP_ALLOWED_ROOT_JSON: Set<string> = new Set<string>([
  'manifest.json',
  'books.json',
  'groups.json',
  'bookmarks.json',
  'highlight_notes.json',
  'reading_sessions.json',
  'reader_settings.json',
  'custom_fonts.json',
  'replace_rules.json',
  'custom_themes.json',
  'progress.json',
]);

const BACKUP_FONT_ENTRY_REGEX: RegExp = /^fonts\/[a-zA-Z0-9_-]{1,64}\.(ttf|otf)$/i;

export function validateBackupEntryPath(entryPath: string): boolean {
  if (entryPath.length === 0 || entryPath.length > 200) {
    return false;
  }
  if (
    entryPath.startsWith('/') ||
    entryPath.startsWith('\\') ||
    entryPath.includes('\\') ||
    entryPath.includes('..') ||
    entryPath.includes('\u0000')
  ) {
    return false;
  }
  if (BACKUP_ALLOWED_ROOT_JSON.has(entryPath)) {
    return true;
  }
  return BACKUP_FONT_ENTRY_REGEX.test(entryPath);
}
