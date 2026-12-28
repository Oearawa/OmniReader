export type BookFormat = 'TXT' | 'EPUB' | 'MOBI' | 'AZW3' | 'FB2' | 'PDF' | 'WEB';

export function isReflowableContainerFormat(format: BookFormat): boolean {
  return format === 'EPUB' || format === 'MOBI' || format === 'AZW3' || format === 'FB2';
}

export type BookOriginType = 'LOCAL';

export type SyncPlatform = 'ANDROID' | 'HARMONYOS';

export interface Locator {
  format: BookFormat;
  progressRatio: number;
  chapterIndex?: number | null;
  chapterTitle?: string | null;
  charOffset?: number | null;
  anchorText?: string | null;
  epubCfi?: string | null;
  pageIndex?: number | null;
  scrollYRatio?: number | null;
}

export interface Book {
  bookId: string;
  format: BookFormat;
  title: string;
  author: string;
  coverUri?: string | null;
  sourceType: BookOriginType;
  localPath?: string | null;
  fileSize?: number | null;
  partialHash?: string | null;
  charset?: string | null;
  bookUrl?: string | null;
  totalChapters: number;
  addedAt: number;
  lastReadAt: number;
  progressRatio: number;
  currentLocator?: Locator | null;
  groupName?: string | null;
  inBookshelf?: boolean;
  isPinned?: boolean;
  chapterRegexOverride?: string | null;
}

export function validateCustomChapterRegex(pattern: string | null | undefined): string | null {
  const trimmed = (pattern ?? '').trim();
  if (trimmed.length === 0 || trimmed.length > 160) {
    return null;
  }
  if (/\([^)]*(?:[+*]|\{\d*,\d*\})[^)]*\)(?:[+*]|\{\d*,\d*\})/.test(trimmed)) {
    return null;
  }
  if (/\(\([^)]*(?:[+*]|\{\d*,\d*\})[^)]*\)\)(?:[+*]|\{\d*,\d*\})/.test(trimmed)) {
    return null;
  }
  try {
    new RegExp(trimmed);
    return trimmed;
  } catch (_e) {
    return null;
  }
}

export function applyBookMetadataEdit(
  book: Book,
  newTitle: string,
  newAuthor: string,
  newCoverUri: string | null,
): Book {
  const safeTitle = newTitle.trim().length > 0 ? newTitle.trim() : book.title;
  const safeAuthor = newAuthor.trim().length > 0 ? newAuthor.trim() : '未知作者';
  const trimmedCover = (newCoverUri ?? '').trim();
  const safeCover = trimmedCover.length > 0 ? trimmedCover : null;
  return {
    bookId: book.bookId,
    format: book.format,
    title: safeTitle,
    author: safeAuthor,
    coverUri: safeCover,
    sourceType: book.sourceType,
    localPath: book.localPath,
    fileSize: book.fileSize,
    partialHash: book.partialHash,
    charset: book.charset,
    bookUrl: book.bookUrl,
    totalChapters: book.totalChapters,
    addedAt: book.addedAt,
    lastReadAt: book.lastReadAt,
    progressRatio: book.progressRatio,
    currentLocator: book.currentLocator,
    groupName: book.groupName,
    inBookshelf: book.inBookshelf,
    isPinned: book.isPinned,
    chapterRegexOverride: book.chapterRegexOverride,
  };
}

export function isBookVisibleInBookshelf(book: Book): boolean {
  return book.inBookshelf !== false;
}

/**
 * Pure GC helper for temporary trial-reading records (`inBookshelf === false`).
 * Strictly protects all `inBookshelf !== false` books from eviction, and returns
 * trial records exceeding `maxAgeDays` or `maxTrialCount` (sorted newest first).
 */
export function pruneExpiredTrialBooks(
  books: Book[],
  nowMs: number,
  maxAgeDays: number = 30,
  maxTrialCount: number = 50,
): Book[] {
  const trials: Book[] = [];
  for (let i = 0; i < books.length; i++) {
    if (books[i].inBookshelf === false) {
      trials.push(books[i]);
    }
  }
  if (trials.length === 0) {
    return [];
  }
  trials.sort((a: Book, b: Book): number => {
    if (b.lastReadAt !== a.lastReadAt) {
      return b.lastReadAt - a.lastReadAt;
    }
    if (b.addedAt !== a.addedAt) {
      return b.addedAt - a.addedAt;
    }
    return a.bookId < b.bookId ? -1 : (a.bookId > b.bookId ? 1 : 0);
  });
  const maxAgeMs = maxAgeDays > 0 ? maxAgeDays * 86400000 : Number.MAX_SAFE_INTEGER;
  const safeLimit = Math.max(0, maxTrialCount);
  const evicted: Book[] = [];
  for (let i = 0; i < trials.length; i++) {
    const b = trials[i];
    const ageMs = Math.max(0, nowMs - b.lastReadAt);
    const expiredByAge = maxAgeDays > 0 && ageMs > maxAgeMs;
    const exceededCount = i >= safeLimit;
    if (expiredByAge || exceededCount) {
      evicted.push(b);
    }
  }
  return evicted;
}

export interface BookmarkRecord {
  id: string;
  createdAt: number;
  note?: string | null;
  locator: Locator;
}

export interface HighlightRecord {
  id: string;
  createdAt: number;
  color: string;
  quote: string;
  note?: string | null;
  locator: Locator;
  endLocator?: Locator | null;
}

export interface SyncRecord {
  schemaVersion: number;
  bookId: string;
  bookTitle: string;
  bookAuthor: string;
  format: BookFormat;
  deviceId: string;
  deviceName: string;
  platform: SyncPlatform;
  updatedAt: number;
  locator: Locator;
  bookmarks?: BookmarkRecord[];
  highlights?: HighlightRecord[];
}

export function encodeLocator(locator: Locator): string {
  return JSON.stringify(locator);
}

export function decodeLocator(raw: string): Locator {
  return JSON.parse(raw) as Locator;
}

export function encodeBook(book: Book): string {
  return JSON.stringify(book);
}

export function decodeBook(raw: string): Book {
  const parsed = JSON.parse(raw) as Book;
  if (parsed.inBookshelf === undefined) {
    parsed.inBookshelf = true;
  }
  if (parsed.isPinned === undefined) {
    parsed.isPinned = false;
  }
  return parsed;
}

export function encodeSyncRecord(record: SyncRecord): string {
  return JSON.stringify(record);
}

export function decodeSyncRecord(raw: string): SyncRecord {
  return JSON.parse(raw) as SyncRecord;
}
