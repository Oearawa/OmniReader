import {
  Book,
  BookReadingRank,
  BookshelfFilterState,
  Locator,
  PersistedBookRecord,
  RawReaderSettingsInput,
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  ReaderSettings,
  ReadingSessionRecord,
  epochMsToLocalDateKey,
  filterAndSortBooks,
  resolveBookEffectiveStatus,
  sanitizeReaderSettings,
} from 'core_model';
import { AuditJumpRequest } from '../reader/OmniAuditBridge';
import { SettingsOverviewStats } from '../settings/SettingsTabView';

export function buildTrialHistoryBooks(books: Book[]): Book[] {
  const res: Book[] = [];
  for (let i = 0; i < books.length; i++) {
    if (books[i].inBookshelf === false) {
      res.push(books[i]);
    }
  }
  res.sort((a: Book, b: Book) => b.lastReadAt - a.lastReadAt);
  return res;
}

export function mergeIncomingBookWithExisting(
  existing: Book | undefined,
  incoming: Book,
): Book {
  if (existing === undefined) {
    return incoming;
  }
  const keepExistingProgress: boolean = existing.progressRatio > 0 && incoming.progressRatio <= 0;
  const mergedProgress: number = keepExistingProgress
    ? existing.progressRatio
    : Math.max(existing.progressRatio, incoming.progressRatio);
  const mergedLocator: Locator | null | undefined = keepExistingProgress
    ? (existing.currentLocator ?? incoming.currentLocator)
    : (incoming.currentLocator ?? existing.currentLocator);
  const incomingAuthor: string = incoming.author.trim();
  const isPlaceholderAuthor: boolean =
    incomingAuthor.length === 0 ||
    incomingAuthor.startsWith('本地') ||
    incomingAuthor === '未知作者';
  const preserveMeta: boolean = existing.title.trim().length > 0 && (keepExistingProgress || isPlaceholderAuthor);
  const mergedTitle: string = preserveMeta ? existing.title : incoming.title;
  const existingAuthor: string = existing.author.trim();
  const mergedAuthor: string = (
    preserveMeta &&
    existingAuthor.length > 0 &&
    !existingAuthor.startsWith('本地') &&
    existingAuthor !== '未知作者'
  )
    ? existing.author
    : incoming.author;
  const incomingCover: string | null | undefined =
    incoming.coverUri !== undefined && incoming.coverUri !== null && incoming.coverUri.trim().length > 0
      ? incoming.coverUri
      : existing.coverUri;
  const incomingGroup: string | null | undefined =
    incoming.groupName !== undefined && incoming.groupName !== null && incoming.groupName.trim().length > 0
      ? incoming.groupName
      : existing.groupName;
  const incomingRegex: string | null | undefined =
    incoming.chapterRegexOverride !== undefined &&
    incoming.chapterRegexOverride !== null &&
    incoming.chapterRegexOverride.trim().length > 0
      ? incoming.chapterRegexOverride
      : existing.chapterRegexOverride;
  return {
    bookId: incoming.bookId,
    format: incoming.format,
    title: mergedTitle,
    author: mergedAuthor,
    coverUri: incomingCover,
    sourceType: incoming.sourceType,
    localPath: incoming.localPath ?? existing.localPath,
    fileSize: (incoming.fileSize ?? 0) > 0 ? incoming.fileSize : existing.fileSize,
    partialHash: incoming.partialHash ?? existing.partialHash,
    charset: incoming.charset ?? existing.charset,
    bookUrl: incoming.bookUrl ?? existing.bookUrl,
    totalChapters: Math.max(existing.totalChapters, incoming.totalChapters),
    addedAt: existing.addedAt > 0 ? existing.addedAt : incoming.addedAt,
    lastReadAt: Math.max(existing.lastReadAt, incoming.lastReadAt),
    progressRatio: mergedProgress,
    currentLocator: mergedLocator,
    groupName: incomingGroup,
    inBookshelf: incoming.inBookshelf !== false || existing.inBookshelf !== false,
    isPinned: incoming.isPinned === true || existing.isPinned === true,
    chapterRegexOverride: incomingRegex,
  };
}

export function buildPinnedBookCopy(book: Book, nextPinned: boolean): Book {
  return {
    bookId: book.bookId,
    format: book.format,
    title: book.title,
    author: book.author,
    coverUri: book.coverUri,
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
    isPinned: nextPinned,
    chapterRegexOverride: book.chapterRegexOverride,
  };
}

export function buildPromotedBookshelfBook(targetBook: Book): Book {
  return {
    bookId: targetBook.bookId,
    format: targetBook.format,
    title: targetBook.title,
    author: targetBook.author,
    coverUri: targetBook.coverUri,
    sourceType: targetBook.sourceType,
    localPath: targetBook.localPath,
    fileSize: targetBook.fileSize,
    partialHash: targetBook.partialHash,
    charset: targetBook.charset,
    bookUrl: targetBook.bookUrl,
    totalChapters: targetBook.totalChapters,
    addedAt: targetBook.addedAt,
    lastReadAt: targetBook.lastReadAt,
    progressRatio: targetBook.progressRatio,
    currentLocator: targetBook.currentLocator,
    groupName: targetBook.groupName,
    inBookshelf: true,
    isPinned: targetBook.isPinned,
    chapterRegexOverride: targetBook.chapterRegexOverride,
  };
}

export function buildBookWithUpdatedProgress(
  book: Book,
  locator: Locator,
  updatedAtMs: number,
): Book {
  return {
    bookId: book.bookId,
    format: book.format,
    title: book.title,
    author: book.author,
    coverUri: book.coverUri,
    sourceType: book.sourceType,
    localPath: book.localPath,
    fileSize: book.fileSize,
    partialHash: book.partialHash,
    charset: book.charset,
    bookUrl: book.bookUrl,
    totalChapters: book.totalChapters,
    addedAt: book.addedAt,
    lastReadAt: updatedAtMs,
    progressRatio: locator.progressRatio,
    currentLocator: locator,
    groupName: book.groupName,
    inBookshelf: book.inBookshelf,
    isPinned: book.isPinned,
    chapterRegexOverride: book.chapterRegexOverride,
  };
}

export function buildHydratedBookWithLocator(book: Book, restoredLoc: Locator): Book {
  return {
    bookId: book.bookId,
    format: book.format,
    title: book.title,
    author: book.author,
    coverUri: book.coverUri,
    sourceType: book.sourceType,
    localPath: book.localPath,
    fileSize: book.fileSize,
    partialHash: book.partialHash,
    charset: book.charset,
    bookUrl: book.bookUrl,
    totalChapters: book.totalChapters,
    addedAt: book.addedAt,
    lastReadAt: book.lastReadAt,
    progressRatio: restoredLoc.progressRatio,
    currentLocator: restoredLoc,
    groupName: book.groupName,
    inBookshelf: book.inBookshelf,
    isPinned: book.isPinned,
    chapterRegexOverride: book.chapterRegexOverride,
  };
}

export function buildAuditAdjustedSettings(
  current: ReaderSettings,
  req: AuditJumpRequest,
  nowMs: number,
): ReaderSettings {
  const nextDualCol: ReaderDualColumnMode = req.columnCount === 1
    ? 'single'
    : req.columnCount === 2
      ? 'double'
      : current.dualColumnMode;
  const nextMode: ReaderPageTurnMode = (
    req.mode === 'simulation' || req.mode === 'slide' || req.mode === 'none' || req.mode === 'scroll'
  )
    ? req.mode
    : current.pageTurnMode;
  const nextTheme = req.theme.length > 0 ? req.theme : current.theme;
  return {
    schemaVersion: current.schemaVersion,
    theme: nextTheme,
    fontSizeSp: current.fontSizeSp,
    lineHeightMultiplier: current.lineHeightMultiplier,
    letterSpacingEm: current.letterSpacingEm,
    paragraphSpacingDp: current.paragraphSpacingDp,
    horizontalMarginDp: current.horizontalMarginDp,
    paragraphSpacingEm: current.paragraphSpacingEm,
    firstLineIndent: current.firstLineIndent,
    fontFamily: current.fontFamily,
    typographyMode: current.typographyMode,
    darkMode: current.darkMode,
    keepScreenOn: current.keepScreenOn,
    volumeKeyTurn: current.volumeKeyTurn,
    volumeKeyInvert: current.volumeKeyInvert,
    leftTapNextPage: current.leftTapNextPage,
    preloadChapterCount: current.preloadChapterCount,
    pageTurnMode: nextMode,
    dualColumnMode: nextDualCol,
    ttsSpeechRate: current.ttsSpeechRate,
    chineseConversionMode: current.chineseConversionMode,
    tapZonePreset: current.tapZonePreset,
    nineGridTapActions: current.nineGridTapActions,
    autoTurnIntervalSec: current.autoTurnIntervalSec,
    featureModules: current.featureModules,
    updatedAt: nowMs,
  };
}

export function buildStampedReaderSettings(next: ReaderSettings, nowMs: number): ReaderSettings {
  const safe = sanitizeReaderSettings(next);
  return {
    schemaVersion: safe.schemaVersion,
    theme: safe.theme,
    fontSizeSp: safe.fontSizeSp,
    lineHeightMultiplier: safe.lineHeightMultiplier,
    letterSpacingEm: safe.letterSpacingEm,
    paragraphSpacingDp: safe.paragraphSpacingDp,
    horizontalMarginDp: safe.horizontalMarginDp,
    paragraphSpacingEm: safe.paragraphSpacingEm,
    firstLineIndent: safe.firstLineIndent,
    fontFamily: safe.fontFamily,
    typographyMode: safe.typographyMode,
    darkMode: safe.darkMode,
    appTheme: safe.appTheme,
    keepScreenOn: safe.keepScreenOn,
    volumeKeyTurn: safe.volumeKeyTurn,
    volumeKeyInvert: safe.volumeKeyInvert,
    leftTapNextPage: safe.leftTapNextPage,
    preloadChapterCount: safe.preloadChapterCount,
    pageTurnMode: safe.pageTurnMode,
    dualColumnMode: safe.dualColumnMode,
    ttsSpeechRate: safe.ttsSpeechRate,
    chineseConversionMode: safe.chineseConversionMode,
    tapZonePreset: safe.tapZonePreset,
    nineGridTapActions: safe.nineGridTapActions,
    autoTurnIntervalSec: safe.autoTurnIntervalSec,
    featureModules: safe.featureModules,
    updatedAt: Math.max(safe.updatedAt ?? 0, nowMs),
  };
}

export function toReaderSettingsSavePayload(s: ReaderSettings): RawReaderSettingsInput {
  return {
    theme: s.theme,
    fontSizeSp: s.fontSizeSp,
    lineHeightMultiplier: s.lineHeightMultiplier,
    letterSpacingEm: s.letterSpacingEm,
    paragraphSpacingDp: s.paragraphSpacingDp,
    horizontalMarginDp: s.horizontalMarginDp,
    paragraphSpacingEm: s.paragraphSpacingEm,
    firstLineIndent: s.firstLineIndent,
    fontFamily: s.fontFamily,
    typographyMode: s.typographyMode,
    darkMode: s.darkMode,
    appTheme: s.appTheme,
    keepScreenOn: s.keepScreenOn,
    volumeKeyTurn: s.volumeKeyTurn,
    volumeKeyInvert: s.volumeKeyInvert,
    leftTapNextPage: s.leftTapNextPage,
    preloadChapterCount: s.preloadChapterCount,
    pageTurnMode: s.pageTurnMode,
    dualColumnMode: s.dualColumnMode,
    ttsSpeechRate: s.ttsSpeechRate,
    chineseConversionMode: s.chineseConversionMode,
    tapZonePreset: s.tapZonePreset,
    nineGridTapActions: s.nineGridTapActions,
    autoTurnIntervalSec: s.autoTurnIntervalSec,
    featureModules: s.featureModules,
    updatedAt: s.updatedAt,
  };
}

export function buildSettingsOverviewStats(
  totalDurationSec: number,
  sessions: ReadingSessionRecord[],
  books: Book[],
  annotationsCount: number,
  nowMs: number,
  groupMembershipMap: Record<string, string[]> = {},
): SettingsOverviewStats {
  const monthPrefix = epochMsToLocalDateKey(nowMs).substring(0, 7);
  let monthDurationSec = 0;
  for (let i = 0; i < sessions.length; i++) {
    if (sessions[i].dateKey.startsWith(monthPrefix)) {
      monthDurationSec += sessions[i].durationSec;
    }
  }
  let readingCount = 0;
  let finishedCount = 0;
  for (let i = 0; i < books.length; i++) {
    if (books[i].inBookshelf === false) {
      continue;
    }
    const groups = groupMembershipMap[books[i].bookId] ?? [];
    const status = resolveBookEffectiveStatus(books[i].progressRatio, groups);
    if (status === 'finished') {
      finishedCount++;
    } else if (status === 'reading') {
      readingCount++;
    }
  }
  return {
    totalDurationSec,
    monthDurationSec,
    readingBooksCount: readingCount,
    finishedBooksCount: finishedCount,
    notesCount: annotationsCount,
    enabledSourcesCount: 0,
    totalSourcesCount: 0,
  };
}

export function buildBookProgressJson(books: Book[]): string {
  const entries: string[] = [];
  for (let i = 0; i < books.length; i++) {
    const b = books[i];
    entries.push(`${JSON.stringify(b.bookId)}:${b.progressRatio}`);
    const fp = b.partialHash ?? '';
    if (fp.length > 0) {
      entries.push(`${JSON.stringify(fp)}:${b.progressRatio}`);
    }
  }
  return `{${entries.join(',')}}`;
}

export function filterAndSortBookshelfItems(
  books: Book[],
  filterState: BookshelfFilterState,
  groupMembershipMap: Record<string, string[]>,
  searchQuery: string,
): Book[] {
  const persisted: PersistedBookRecord[] = [];
  const byId = new Map<string, Book>();
  for (let i = 0; i < books.length; i++) {
    const b = books[i];
    if (b.inBookshelf === false) {
      continue;
    }
    byId.set(b.bookId, b);
    persisted.push({
      bookId: b.bookId,
      sourceType: b.sourceType,
      format: b.format,
      title: b.title,
      author: b.author,
      localPath: b.localPath ?? null,
      isManagedCopy: false,
      sourceUrl: null,
      bookUrl: b.bookUrl ?? null,
      coverPath: b.coverUri ?? null,
      totalChapters: b.totalChapters,
      addedAt: b.addedAt,
      lastOpenedAt: b.lastReadAt,
      progressRatio: b.progressRatio,
      isPinned: b.isPinned === true,
    });
  }
  const ordered = filterAndSortBooks(persisted, filterState, groupMembershipMap);
  const q = searchQuery.trim().toLowerCase();
  const out: Book[] = [];
  for (let i = 0; i < ordered.length; i++) {
    const book = byId.get(ordered[i].bookId);
    if (book === undefined) continue;
    if (q.length === 0 || book.title.toLowerCase().includes(q) || book.author.toLowerCase().includes(q)) {
      out.push(book);
    }
  }
  return out;
}

export function findBookDurationSec(rankings: BookReadingRank[], bookId: string): number {
  for (let i = 0; i < rankings.length; i++) {
    if (rankings[i].bookId === bookId) {
      return rankings[i].totalDurationSec;
    }
  }
  return 0;
}

export function removeBooksByIds(books: Book[], idsToRemove: string[]): Book[] {
  const targetIds = new Set<string>(idsToRemove);
  return books.filter((b: Book) => !targetIds.has(b.bookId));
}

