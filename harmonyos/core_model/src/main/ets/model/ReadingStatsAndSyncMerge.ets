import { Book } from './BookModels';
import { BookGroupRecord, ReadingSessionRecord } from './CoreRecordTypes';
import {
  BookBookmarkRecord,
  HighlightNoteRecord,
  ReaderSettings,
  clampReaderSettings,
  normalizeAnnotationColor,
  normalizeHighlightStyle,
  normalizeHighlightTags,
} from './PersistenceModels';
import { ReplaceRuleRecord } from './ReplaceRuleAndSourceCheckModels';

export { ReadingSessionRecord } from './CoreRecordTypes';

export interface DailyReadingBar {
  dateKey: string;
  label: string;
  durationSec: number;
}

export interface BookReadingRank {
  bookKey: string;
  bookId: string;
  bookFingerprint: string;
  bookTitle: string;
  totalDurationSec: number;
  lastReadAt: number;
}

export interface ReadingStatsSnapshot {
  todayDurationSec: number;
  weekDurationSec: number;
  totalDurationSec: number;
  streakDays: number;
  last7Days: DailyReadingBar[];
  bookRankings: BookReadingRank[];
}

export interface ReadingStatsDao {
  upsertSession(record: ReadingSessionRecord): Promise<void>;
  listAllSessions(): Promise<ReadingSessionRecord[]>;
  listSessionsByDateRange(startDateKey: string, endDateKey: string): Promise<ReadingSessionRecord[]>;
  getBookTotalDurationSec(bookId: string, bookFingerprint?: string): Promise<number>;
  deleteByBookId(bookId: string): Promise<void>;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function epochMsToLocalDateKey(epochMs: number): string {
  const d = new Date(epochMs);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

export function shiftDateKey(dateKey: string, deltaDays: number): string {
  const parts = dateKey.split('-');
  if (parts.length !== 3) {
    return dateKey;
  }
  const y = Number.parseInt(parts[0], 10);
  const m = Number.parseInt(parts[1], 10);
  const day = Number.parseInt(parts[2], 10);
  if (Number.isNaN(y) || Number.isNaN(m) || Number.isNaN(day)) {
    return dateKey;
  }
  const utcMs = Date.UTC(y, m - 1, day) + deltaDays * 86400000;
  const d = new Date(utcMs);
  return `${d.getUTCFullYear()}-${pad2(d.getUTCMonth() + 1)}-${pad2(d.getUTCDate())}`;
}

function compareStrings(a: string, b: string): number {
  if (a === b) return 0;
  return a > b ? 1 : -1;
}

function compareBookmarkTie(a: BookBookmarkRecord, b: BookBookmarkRecord): number {
  if (a.deleted !== b.deleted) {
    return a.deleted ? 1 : -1;
  }
  if (a.excerpt !== b.excerpt) {
    return compareStrings(a.excerpt, b.excerpt);
  }
  if (a.chapterTitle !== b.chapterTitle) {
    return compareStrings(a.chapterTitle, b.chapterTitle);
  }
  return 0;
}

export function mergeBookmarks(
  localList: BookBookmarkRecord[],
  remoteList: BookBookmarkRecord[],
): BookBookmarkRecord[] {
  const map = new Map<string, BookBookmarkRecord>();
  const ingest = (item: BookBookmarkRecord): void => {
    if (!item || typeof item.id !== 'string' || item.id.length === 0) {
      return;
    }
    const normalized: BookBookmarkRecord = {
      id: item.id,
      bookId: item.bookId ?? '',
      bookFingerprint: item.bookFingerprint ?? '',
      chapterIndex: item.chapterIndex ?? 0,
      chapterTitle: item.chapterTitle ?? '',
      charOffset: item.charOffset ?? 0,
      cfi: item.cfi ?? null,
      excerpt: item.excerpt ?? '',
      createdAt: item.createdAt ?? 0,
      updatedAt: item.updatedAt ?? 0,
      deleted: item.deleted === true,
    };
    const prev = map.get(normalized.id);
    if (prev === undefined) {
      map.set(normalized.id, normalized);
    } else if (normalized.updatedAt > prev.updatedAt) {
      map.set(normalized.id, normalized);
    } else if (normalized.updatedAt === prev.updatedAt && compareBookmarkTie(normalized, prev) > 0) {
      map.set(normalized.id, normalized);
    }
  };
  for (let i = 0; i < localList.length; i++) {
    ingest(localList[i]);
  }
  for (let i = 0; i < remoteList.length; i++) {
    ingest(remoteList[i]);
  }
  const out: BookBookmarkRecord[] = [];
  map.forEach((v: BookBookmarkRecord) => {
    out.push(v);
  });
  out.sort((a: BookBookmarkRecord, b: BookBookmarkRecord): number => {
    if (a.chapterIndex !== b.chapterIndex) {
      return a.chapterIndex - b.chapterIndex;
    }
    if (a.charOffset !== b.charOffset) {
      return a.charOffset - b.charOffset;
    }
    return compareStrings(a.id, b.id);
  });
  return out;
}

function compareHighlightNoteTie(a: HighlightNoteRecord, b: HighlightNoteRecord): number {
  if (a.deleted !== b.deleted) {
    return a.deleted ? 1 : -1;
  }
  if (a.noteText.length !== b.noteText.length) {
    return a.noteText.length > b.noteText.length ? 1 : -1;
  }
  if (a.noteText !== b.noteText) {
    return compareStrings(a.noteText, b.noteText);
  }
  if (a.color !== b.color) {
    return compareStrings(a.color, b.color);
  }
  const styleA = normalizeHighlightStyle(a.style);
  const styleB = normalizeHighlightStyle(b.style);
  if (styleA !== styleB) {
    return compareStrings(styleA, styleB);
  }
  const tagsLenA = a.tags !== undefined ? a.tags.length : 0;
  const tagsLenB = b.tags !== undefined ? b.tags.length : 0;
  if (tagsLenA !== tagsLenB) {
    return tagsLenA > tagsLenB ? 1 : -1;
  }
  return 0;
}

export function mergeHighlightNotes(
  localList: HighlightNoteRecord[],
  remoteList: HighlightNoteRecord[],
): HighlightNoteRecord[] {
  const map = new Map<string, HighlightNoteRecord>();
  const ingest = (item: HighlightNoteRecord): void => {
    if (!item || typeof item.id !== 'string' || item.id.length === 0) {
      return;
    }
    const normalized: HighlightNoteRecord = {
      id: item.id,
      bookId: item.bookId ?? '',
      bookFingerprint: item.bookFingerprint ?? '',
      chapterIndex: item.chapterIndex ?? 0,
      chapterTitle: item.chapterTitle ?? '',
      startCharOffset: item.startCharOffset ?? 0,
      endCharOffset: item.endCharOffset ?? 0,
      cfiRange: item.cfiRange ?? null,
      quoteText: item.quoteText ?? '',
      noteText: item.noteText ?? '',
      color: normalizeAnnotationColor(item.color),
      style: normalizeHighlightStyle(item.style),
      tags: normalizeHighlightTags(item.tags),
      contextPrefix: item.contextPrefix ?? '',
      contextSuffix: item.contextSuffix ?? '',
      createdAt: item.createdAt ?? 0,
      updatedAt: item.updatedAt ?? 0,
      deleted: item.deleted === true,
    };
    const prev = map.get(normalized.id);
    if (prev === undefined) {
      map.set(normalized.id, normalized);
    } else if (normalized.updatedAt > prev.updatedAt) {
      map.set(normalized.id, normalized);
    } else if (normalized.updatedAt === prev.updatedAt && compareHighlightNoteTie(normalized, prev) > 0) {
      map.set(normalized.id, normalized);
    }
  };
  for (let i = 0; i < localList.length; i++) {
    ingest(localList[i]);
  }
  for (let i = 0; i < remoteList.length; i++) {
    ingest(remoteList[i]);
  }
  const out: HighlightNoteRecord[] = [];
  map.forEach((v: HighlightNoteRecord) => {
    out.push(v);
  });
  out.sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
    if (a.chapterIndex !== b.chapterIndex) {
      return a.chapterIndex - b.chapterIndex;
    }
    if (a.startCharOffset !== b.startCharOffset) {
      return a.startCharOffset - b.startCharOffset;
    }
    return compareStrings(a.id, b.id);
  });
  return out;
}

export function mergeReaderSettings(
  localSettings: ReaderSettings,
  remoteSettings: ReaderSettings | null,
): ReaderSettings {
  const localSafe = clampReaderSettings({
    theme: localSettings.theme,
    fontSizeSp: localSettings.fontSizeSp,
    lineHeightMultiplier: localSettings.lineHeightMultiplier,
    letterSpacingEm: localSettings.letterSpacingEm,
    paragraphSpacingDp: localSettings.paragraphSpacingDp,
    pageTurnMode: localSettings.pageTurnMode,
    dualColumnMode: localSettings.dualColumnMode,
    ttsSpeechRate: localSettings.ttsSpeechRate,
    horizontalMarginDp: localSettings.horizontalMarginDp,
    paragraphSpacingEm: localSettings.paragraphSpacingEm,
    firstLineIndent: localSettings.firstLineIndent,
    fontFamily: localSettings.fontFamily,
    typographyMode: localSettings.typographyMode,
    darkMode: localSettings.darkMode,
    keepScreenOn: localSettings.keepScreenOn,
    volumeKeyTurn: localSettings.volumeKeyTurn,
    volumeKeyInvert: localSettings.volumeKeyInvert,
    leftTapNextPage: localSettings.leftTapNextPage,
    preloadChapterCount: localSettings.preloadChapterCount,
    chineseConversionMode: localSettings.chineseConversionMode,
    tapZonePreset: localSettings.tapZonePreset,
    nineGridTapActions: localSettings.nineGridTapActions,
    autoTurnIntervalSec: localSettings.autoTurnIntervalSec,
    featureModules: localSettings.featureModules,
    updatedAt: localSettings.updatedAt,
  });
  if (remoteSettings === null) {
    return localSafe;
  }
  const remoteTs = remoteSettings.updatedAt ?? 0;
  const localTs = localSafe.updatedAt ?? 0;
  if (remoteTs > localTs) {
    return clampReaderSettings({
      theme: remoteSettings.theme,
      fontSizeSp: remoteSettings.fontSizeSp,
      lineHeightMultiplier: remoteSettings.lineHeightMultiplier,
      letterSpacingEm: remoteSettings.letterSpacingEm,
      paragraphSpacingDp: remoteSettings.paragraphSpacingDp,
      pageTurnMode: remoteSettings.pageTurnMode,
      dualColumnMode: localSafe.dualColumnMode,
      ttsSpeechRate: remoteSettings.ttsSpeechRate,
      horizontalMarginDp: remoteSettings.horizontalMarginDp,
      paragraphSpacingEm: remoteSettings.paragraphSpacingEm,
      firstLineIndent: remoteSettings.firstLineIndent,
      fontFamily: remoteSettings.fontFamily,
      typographyMode: remoteSettings.typographyMode,
      darkMode: remoteSettings.darkMode,
      keepScreenOn: remoteSettings.keepScreenOn,
      volumeKeyTurn: remoteSettings.volumeKeyTurn,
      volumeKeyInvert: remoteSettings.volumeKeyInvert,
      leftTapNextPage: remoteSettings.leftTapNextPage,
      preloadChapterCount: remoteSettings.preloadChapterCount,
      chineseConversionMode: remoteSettings.chineseConversionMode,
      tapZonePreset: remoteSettings.tapZonePreset,
      nineGridTapActions: remoteSettings.nineGridTapActions,
      autoTurnIntervalSec: remoteSettings.autoTurnIntervalSec,
      featureModules: remoteSettings.featureModules ?? localSafe.featureModules,
      updatedAt: remoteTs,
    });
  }
  return localSafe;
}

export function mergeReadingSessions(
  localList: ReadingSessionRecord[],
  remoteList: ReadingSessionRecord[],
): ReadingSessionRecord[] {
  const map = new Map<string, ReadingSessionRecord>();
  const ingest = (item: ReadingSessionRecord): void => {
    if (item.sessionId.length === 0) {
      return;
    }
    const prev = map.get(item.sessionId);
    if (prev === undefined) {
      map.set(item.sessionId, item);
    } else {
      map.set(item.sessionId, {
        sessionId: prev.sessionId,
        bookId: prev.bookId.length > 0 ? prev.bookId : item.bookId,
        bookFingerprint: item.bookFingerprint.length > 0 ? item.bookFingerprint : prev.bookFingerprint,
        bookTitle: item.bookTitle.length > 0 ? item.bookTitle : prev.bookTitle,
        dateKey: prev.dateKey.length > 0 ? prev.dateKey : item.dateKey,
        durationSec: Math.max(prev.durationSec, item.durationSec),
        startedAt: Math.min(prev.startedAt, item.startedAt),
        endedAt: Math.max(prev.endedAt, item.endedAt),
        deviceId: prev.deviceId.length > 0 ? prev.deviceId : item.deviceId,
      });
    }
  };
  for (let i = 0; i < localList.length; i++) {
    ingest(localList[i]);
  }
  for (let i = 0; i < remoteList.length; i++) {
    ingest(remoteList[i]);
  }
  const out: ReadingSessionRecord[] = [];
  map.forEach((v: ReadingSessionRecord) => {
    out.push(v);
  });
  out.sort((a: ReadingSessionRecord, b: ReadingSessionRecord): number => {
    if (a.startedAt !== b.startedAt) {
      return a.startedAt - b.startedAt;
    }
    return compareStrings(a.sessionId, b.sessionId);
  });
  return out;
}

export interface SessionBookCanonicalLookup {
  bookIdToFp: Map<string, string>;
  titleToUniqueFp: Map<string, string>;
}

export function buildSessionBookCanonicalLookup(
  sessions: ReadingSessionRecord[],
): SessionBookCanonicalLookup {
  const bookIdToFp = new Map<string, string>();
  const titleToFpSet = new Map<string, Set<string>>();
  for (let i = 0; i < sessions.length; i++) {
    const s = sessions[i];
    if (s.durationSec <= 0) {
      continue;
    }
    const fp = s.bookFingerprint.trim();
    if (fp.length === 0) {
      continue;
    }
    const bid = s.bookId.trim();
    if (bid.length > 0 && !bookIdToFp.has(bid)) {
      bookIdToFp.set(bid, fp);
    }
    const normTitle = s.bookTitle.trim().toLowerCase();
    if (normTitle.length > 0) {
      let set = titleToFpSet.get(normTitle);
      if (set === undefined) {
        set = new Set<string>();
        titleToFpSet.set(normTitle, set);
      }
      set.add(fp);
    }
  }
  const titleToUniqueFp = new Map<string, string>();
  titleToFpSet.forEach((fpSet: Set<string>, titleKey: string) => {
    if (fpSet.size === 1) {
      fpSet.forEach((onlyFp: string) => {
        titleToUniqueFp.set(titleKey, onlyFp);
      });
    }
  });
  return { bookIdToFp, titleToUniqueFp };
}

export function resolveCanonicalSessionBookKey(
  s: ReadingSessionRecord,
  lookup: SessionBookCanonicalLookup,
): string {
  const fp = s.bookFingerprint.trim();
  if (fp.length > 0) {
    return fp;
  }
  const bid = s.bookId.trim();
  if (bid.length > 0) {
    const mappedById = lookup.bookIdToFp.get(bid);
    if (mappedById !== undefined && mappedById.length > 0) {
      return mappedById;
    }
  }
  const normTitle = s.bookTitle.trim().toLowerCase();
  if (normTitle.length > 0) {
    const mappedByTitle = lookup.titleToUniqueFp.get(normTitle);
    if (mappedByTitle !== undefined && mappedByTitle.length > 0) {
      return mappedByTitle;
    }
  }
  return bid.length > 0 ? bid : s.bookTitle.trim();
}

export function computeReadingStatsSnapshot(
  sessions: ReadingSessionRecord[],
  todayDateKey: string,
): ReadingStatsSnapshot {
  const dailyMap = new Map<string, number>();
  const bookMap = new Map<string, BookReadingRank>();
  const canonicalLookup = buildSessionBookCanonicalLookup(sessions);
  let totalDurationSec = 0;

  for (let i = 0; i < sessions.length; i++) {
    const s = sessions[i];
    if (s.durationSec <= 0) {
      continue;
    }
    const dur = Math.floor(s.durationSec);
    totalDurationSec += dur;
    if (s.dateKey.length > 0) {
      dailyMap.set(s.dateKey, (dailyMap.get(s.dateKey) ?? 0) + dur);
    }
    const key = resolveCanonicalSessionBookKey(s, canonicalLookup);
    if (key.length > 0) {
      const prev = bookMap.get(key);
      if (prev === undefined) {
        bookMap.set(key, {
          bookKey: key,
          bookId: s.bookId,
          bookFingerprint: s.bookFingerprint.trim().length > 0 ? s.bookFingerprint.trim() : (key !== s.bookId ? key : ''),
          bookTitle: s.bookTitle.length > 0 ? s.bookTitle : '未命名书籍',
          totalDurationSec: dur,
          lastReadAt: s.endedAt,
        });
      } else {
        const newer = s.endedAt >= prev.lastReadAt;
        bookMap.set(key, {
          bookKey: prev.bookKey,
          bookId: newer && s.bookId.length > 0 ? s.bookId : prev.bookId,
          bookFingerprint: prev.bookFingerprint.length > 0 ? prev.bookFingerprint : s.bookFingerprint.trim(),
          bookTitle: newer && s.bookTitle.length > 0 ? s.bookTitle : prev.bookTitle,
          totalDurationSec: prev.totalDurationSec + dur,
          lastReadAt: Math.max(prev.lastReadAt, s.endedAt),
        });
      }
    }
  }

  const todayDurationSec = dailyMap.get(todayDateKey) ?? 0;
  const last7Days: DailyReadingBar[] = [];
  let weekDurationSec = 0;
  for (let offset = -6; offset <= 0; offset++) {
    const dk = shiftDateKey(todayDateKey, offset);
    const dur = dailyMap.get(dk) ?? 0;
    weekDurationSec += dur;
    last7Days.push({
      dateKey: dk,
      label: dk.length >= 10 ? dk.substring(5) : dk,
      durationSec: dur,
    });
  }

  let streakDays = 0;
  const yesterdayKey = shiftDateKey(todayDateKey, -1);
  let cursorKey: string | null = null;
  if (todayDurationSec > 0) {
    cursorKey = todayDateKey;
  } else if ((dailyMap.get(yesterdayKey) ?? 0) > 0) {
    cursorKey = yesterdayKey;
  }
  while (cursorKey !== null && (dailyMap.get(cursorKey) ?? 0) > 0 && streakDays < 3650) {
    streakDays += 1;
    cursorKey = shiftDateKey(cursorKey, -1);
  }

  const bookRankings: BookReadingRank[] = [];
  bookMap.forEach((v: BookReadingRank) => {
    bookRankings.push(v);
  });
  bookRankings.sort((a: BookReadingRank, b: BookReadingRank): number => {
    if (b.totalDurationSec !== a.totalDurationSec) {
      return b.totalDurationSec - a.totalDurationSec;
    }
    return b.lastReadAt - a.lastReadAt;
  });

  return {
    todayDurationSec,
    weekDurationSec,
    totalDurationSec,
    streakDays,
    last7Days,
    bookRankings,
  };
}

export class ReadingTimerTracker {
  private readonly clockMs: () => number;
  private readonly dateKeyProvider: (epochMs: number) => string;
  private readonly idleTimeoutMs: number;
  private readonly flushIntervalMs: number;
  private readonly minRecordSec: number;
  private readonly onFlush: (record: ReadingSessionRecord) => void;

  private activeBookId: string | null = null;
  private activeBookFingerprint: string = '';
  private activeBookTitle: string = '';
  private activeDeviceId: string = 'harmony-default';
  private sessionId: string = '';
  private dateKey: string = '';
  private startedAt: number = 0;
  private lastTickMs: number = 0;
  private lastInteractionMs: number = 0;
  private lastFlushMs: number = 0;
  private accumulatedActiveMs: number = 0;
  private isBackgrounded: boolean = false;
  private sessionCounter: number = 0;

  constructor(
    clockMs: () => number = (): number => Date.now(),
    dateKeyProvider: (epochMs: number) => string = epochMsToLocalDateKey,
    idleTimeoutMs: number = 180000,
    flushIntervalMs: number = 60000,
    minRecordSec: number = 5,
    onFlush: (record: ReadingSessionRecord) => void = (): void => {},
  ) {
    this.clockMs = clockMs;
    this.dateKeyProvider = dateKeyProvider;
    this.idleTimeoutMs = idleTimeoutMs;
    this.flushIntervalMs = flushIntervalMs;
    this.minRecordSec = minRecordSec;
    this.onFlush = onFlush;
  }

  startSession(
    bookId: string,
    bookFingerprint: string,
    bookTitle: string,
    deviceId: string,
  ): void {
    if (this.activeBookId === bookId && this.activeBookId !== null) {
      this.activeBookFingerprint = bookFingerprint;
      this.activeBookTitle = bookTitle;
      if (deviceId.length > 0) {
        this.activeDeviceId = deviceId;
      }
      this.onUserInteraction();
      return;
    }
    if (this.activeBookId !== null) {
      this.stopAndFlush();
    }
    const now = this.clockMs();
    this.initNewSession(
      bookId,
      bookFingerprint,
      bookTitle,
      deviceId.length > 0 ? deviceId : 'harmony-default',
      now,
    );
  }

  private initNewSession(
    bookId: string,
    bookFingerprint: string,
    bookTitle: string,
    deviceId: string,
    now: number,
  ): void {
    this.sessionCounter += 1;
    this.activeBookId = bookId;
    this.activeBookFingerprint = bookFingerprint;
    this.activeBookTitle = bookTitle;
    this.activeDeviceId = deviceId;
    this.dateKey = this.dateKeyProvider(now);
    this.sessionId = `rs-${deviceId}-${now}-${this.sessionCounter}`;
    this.startedAt = now;
    this.lastTickMs = now;
    this.lastInteractionMs = now;
    this.lastFlushMs = now;
    this.accumulatedActiveMs = 0;
    this.isBackgrounded = false;
  }

  isBackgroundedNow(): boolean {
    return this.isBackgrounded;
  }

  onUserInteraction(): void {
    if (this.activeBookId === null || this.isBackgrounded) {
      return;
    }
    const now = this.clockMs();
    this.advanceClock(now);
    this.lastInteractionMs = now;
  }

  onBackground(): void {
    if (this.activeBookId === null || this.isBackgrounded) {
      return;
    }
    const now = this.clockMs();
    this.advanceClock(now);
    this.isBackgrounded = true;
    this.flushIfNeeded(true);
  }

  onForeground(): void {
    if (this.activeBookId === null) {
      return;
    }
    const now = this.clockMs();
    const newDateKey = this.dateKeyProvider(now);
    if (newDateKey !== this.dateKey) {
      this.flushCurrentRecord(now);
      const bid = this.activeBookId;
      if (bid !== null) {
        this.initNewSession(bid, this.activeBookFingerprint, this.activeBookTitle, this.activeDeviceId, now);
      }
      return;
    }
    this.lastTickMs = now;
    this.lastInteractionMs = now;
    this.isBackgrounded = false;
  }

  flushIfNeeded(force: boolean = false): ReadingSessionRecord | null {
    if (this.activeBookId === null) {
      return null;
    }
    const now = this.clockMs();
    this.advanceClock(now);
    const currentDateKey = this.dateKeyProvider(now);
    if (currentDateKey !== this.dateKey) {
      const rolled = this.flushCurrentRecord(now);
      const bid = this.activeBookId;
      if (bid !== null) {
        this.initNewSession(bid, this.activeBookFingerprint, this.activeBookTitle, this.activeDeviceId, now);
      }
      return rolled;
    }
    if (!force && (now - this.lastFlushMs) < this.flushIntervalMs) {
      return null;
    }
    return this.flushCurrentRecord(now);
  }

  stopAndFlush(): ReadingSessionRecord | null {
    if (this.activeBookId === null) {
      return null;
    }
    const now = this.clockMs();
    this.advanceClock(now);
    const emitted = this.flushCurrentRecord(now);
    this.activeBookId = null;
    this.accumulatedActiveMs = 0;
    this.isBackgrounded = false;
    return emitted;
  }

  currentActiveSeconds(): number {
    if (this.activeBookId === null) {
      return 0;
    }
    this.advanceClock(this.clockMs());
    return Math.floor(this.accumulatedActiveMs / 1000);
  }

  private advanceClock(now: number): void {
    if (this.isBackgrounded || now <= this.lastTickMs) {
      this.lastTickMs = Math.max(this.lastTickMs, now);
      return;
    }
    const idleCutoff = this.lastInteractionMs + this.idleTimeoutMs;
    const effectiveEnd = Math.min(now, idleCutoff);
    if (effectiveEnd > this.lastTickMs) {
      this.accumulatedActiveMs += (effectiveEnd - this.lastTickMs);
    }
    this.lastTickMs = now;
  }

  private flushCurrentRecord(now: number): ReadingSessionRecord | null {
    const bid = this.activeBookId;
    if (bid === null) {
      return null;
    }
    const durationSec = Math.floor(this.accumulatedActiveMs / 1000);
    this.lastFlushMs = now;
    if (durationSec < this.minRecordSec) {
      return null;
    }
    const record: ReadingSessionRecord = {
      sessionId: this.sessionId,
      bookId: bid,
      bookFingerprint: this.activeBookFingerprint,
      bookTitle: this.activeBookTitle.length > 0 ? this.activeBookTitle : '未命名书籍',
      dateKey: this.dateKey,
      durationSec,
      startedAt: this.startedAt,
      endedAt: Math.max(this.startedAt, now),
      deviceId: this.activeDeviceId,
    };
    this.onFlush(record);
    return record;
  }
}

export interface BookGroupsSyncPayload {
  schemaVersion: number;
  updatedAt: number;
  groups: BookGroupRecord[];
}

export interface ReplaceRulesSyncPayload {
  schemaVersion: number;
  updatedAt: number;
  rules: ReplaceRuleRecord[];
}

export interface AllNotesBookGroup {
  bookId: string;
  bookTitle: string;
  bookAuthor: string;
  latestUpdatedAt: number;
  notes: HighlightNoteRecord[];
}

export function groupAndFilterAllNotes(
  notes: HighlightNoteRecord[],
  books: Book[],
  filterColor?: string | null,
  keyword: string = '',
): AllNotesBookGroup[] {
  const bookById = new Map<string, Book>();
  for (let i = 0; i < books.length; i++) {
    bookById.set(books[i].bookId, books[i]);
  }
  const rawColor = (filterColor ?? '').trim().toLowerCase();
  const normalizedColor = rawColor.length > 0 && rawColor !== 'all' ? rawColor : '';
  const kw = keyword.trim().toLowerCase();

  const grouped = new Map<string, HighlightNoteRecord[]>();
  for (let i = 0; i < notes.length; i++) {
    const note = notes[i];
    if (note.deleted) {
      continue;
    }
    if (normalizedColor.length > 0) {
      const noteColor = normalizeAnnotationColor(note.color).toLowerCase();
      if (noteColor !== normalizedColor) {
        continue;
      }
    }
    const book = bookById.get(note.bookId);
    const bookTitle = book !== undefined && book.title.trim().length > 0 ? book.title : '已移除书籍';
    if (kw.length > 0) {
      const matched =
        note.quoteText.toLowerCase().includes(kw) ||
        note.noteText.toLowerCase().includes(kw) ||
        note.chapterTitle.toLowerCase().includes(kw) ||
        bookTitle.toLowerCase().includes(kw);
      if (!matched) {
        continue;
      }
    }
    const existing = grouped.get(note.bookId);
    if (existing !== undefined) {
      existing.push(note);
    } else {
      grouped.set(note.bookId, [note]);
    }
  }

  const result: AllNotesBookGroup[] = [];
  grouped.forEach((list: HighlightNoteRecord[], bookId: string) => {
    const sortedNotes = list.slice().sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
      if (b.updatedAt !== a.updatedAt) {
        return b.updatedAt - a.updatedAt;
      }
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      return a.startCharOffset - b.startCharOffset;
    });
    const book = bookById.get(bookId);
    let latestAt = 0;
    for (let j = 0; j < sortedNotes.length; j++) {
      if (sortedNotes[j].updatedAt > latestAt) {
        latestAt = sortedNotes[j].updatedAt;
      }
    }
    result.push({
      bookId,
      bookTitle: book !== undefined && book.title.trim().length > 0 ? book.title : '已移除书籍',
      bookAuthor: book?.author ?? '',
      latestUpdatedAt: latestAt,
      notes: sortedNotes,
    });
  });

  result.sort((a: AllNotesBookGroup, b: AllNotesBookGroup): number => {
    if (b.latestUpdatedAt !== a.latestUpdatedAt) {
      return b.latestUpdatedAt - a.latestUpdatedAt;
    }
    return compareStrings(a.bookTitle, b.bookTitle);
  });
  return result;
}
