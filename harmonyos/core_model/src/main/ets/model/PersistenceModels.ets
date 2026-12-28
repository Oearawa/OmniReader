import { BookFormat, BookOriginType } from './BookModels';
import { ChineseConversionMode, sanitizeChineseConversionMode } from './ChineseScriptConverter';
import { sanitizeThemeWire } from './CoreRecordTypes';
import { sanitizeFontFamilyWire } from './CustomFontModels';
import {
  DEFAULT_NINE_GRID_TAP_ACTIONS,
  clampAutoTurnIntervalSec,
  sanitizeNineGridTapActions,
} from './ReaderUxHelpers';

export type ReaderThemeMode = string;
export type ReaderPageTurnMode = 'slide' | 'simulation' | 'scroll' | 'none';
export type ReaderDualColumnMode = 'auto' | 'single' | 'double';
export type ReaderFontFamily = string;
export type ReaderTypographyMode = 'purified';
export type AppDarkMode = 'system' | 'light' | 'dark';

export interface FeatureModuleConfig {
  ttsEnabled: boolean;
  syncAndBackupEnabled: boolean;
  transferAndOpdsEnabled: boolean;
  statsAndCustomStylingEnabled: boolean;
}

export interface RawFeatureModuleConfigInput {
  ttsEnabled?: boolean;
  syncAndBackupEnabled?: boolean;
  transferAndOpdsEnabled?: boolean;
  statsAndCustomStylingEnabled?: boolean;
}

export function createDefaultFeatureModuleConfig(): FeatureModuleConfig {
  return {
    ttsEnabled: true,
    syncAndBackupEnabled: true,
    transferAndOpdsEnabled: true,
    statsAndCustomStylingEnabled: true,
  };
}

export function sanitizeFeatureModuleConfig(raw?: RawFeatureModuleConfigInput | FeatureModuleConfig): FeatureModuleConfig {
  if (raw === undefined || raw === null) {
    return createDefaultFeatureModuleConfig();
  }
  return {
    ttsEnabled: typeof raw.ttsEnabled === 'boolean' ? raw.ttsEnabled : true,
    syncAndBackupEnabled: typeof raw.syncAndBackupEnabled === 'boolean' ? raw.syncAndBackupEnabled : true,
    transferAndOpdsEnabled: typeof raw.transferAndOpdsEnabled === 'boolean' ? raw.transferAndOpdsEnabled : true,
    statsAndCustomStylingEnabled: typeof raw.statsAndCustomStylingEnabled === 'boolean'
      ? raw.statsAndCustomStylingEnabled
      : true,
  };
}

export interface ReaderSettings {
  schemaVersion: number;
  theme: ReaderThemeMode;
  fontSizeSp: number;
  lineHeightMultiplier: number;
  letterSpacingEm: number;
  paragraphSpacingDp: number;
  pageTurnMode: ReaderPageTurnMode;
  dualColumnMode: ReaderDualColumnMode;
  ttsSpeechRate: number;
  horizontalMarginDp?: number;
  paragraphSpacingEm?: number;
  firstLineIndent?: boolean;
  fontFamily?: ReaderFontFamily;
  typographyMode?: ReaderTypographyMode;
  darkMode?: AppDarkMode;
  appTheme?: string;
  keepScreenOn?: boolean;
  volumeKeyTurn?: boolean;
  volumeKeyInvert?: boolean;
  leftTapNextPage?: boolean;
  preloadChapterCount?: number;
  chineseConversionMode?: ChineseConversionMode;
  tapZonePreset?: string;
  nineGridTapActions?: string;
  autoTurnIntervalSec?: number;
  featureModules?: FeatureModuleConfig;
  updatedAt?: number;
}

export interface RawReaderSettingsInput {
  theme?: string;
  fontSizeSp?: number;
  lineHeightMultiplier?: number;
  letterSpacingEm?: number;
  paragraphSpacingDp?: number;
  pageTurnMode?: string;
  dualColumnMode?: string;
  ttsSpeechRate?: number;
  horizontalMarginDp?: number;
  paragraphSpacingEm?: number;
  firstLineIndent?: boolean;
  fontFamily?: string;
  typographyMode?: string;
  darkMode?: string;
  appTheme?: string;
  keepScreenOn?: boolean;
  volumeKeyTurn?: boolean;
  volumeKeyInvert?: boolean;
  leftTapNextPage?: boolean;
  preloadChapterCount?: number;
  chineseConversionMode?: string;
  tapZonePreset?: string;
  nineGridTapActions?: string;
  autoTurnIntervalSec?: number;
  featureModules?: RawFeatureModuleConfigInput | FeatureModuleConfig;
  updatedAt?: number;
}

function round2(v: number): number {
  return Math.round(v * 100) / 100;
}

function clampNum(v: number | undefined, min: number, max: number, fallback: number): number {
  const n = v !== undefined && !Number.isNaN(v) ? v : fallback;
  return round2(Math.max(min, Math.min(max, n)));
}

export function createDefaultReaderSettings(): ReaderSettings {
  return {
    schemaVersion: 1,
    theme: 'sepia',
    fontSizeSp: 18,
    lineHeightMultiplier: 1.7,
    letterSpacingEm: 0.02,
    paragraphSpacingDp: 10,
    pageTurnMode: 'slide',
    dualColumnMode: 'auto',
    ttsSpeechRate: 1.0,
    horizontalMarginDp: 24,
    paragraphSpacingEm: 0.5,
    firstLineIndent: true,
    fontFamily: 'system',
    typographyMode: 'purified',
    darkMode: 'system',
    keepScreenOn: false,
    volumeKeyTurn: false,
    volumeKeyInvert: false,
    leftTapNextPage: false,
    preloadChapterCount: 5,
    chineseConversionMode: 'off',
    tapZonePreset: 'default',
    nineGridTapActions: DEFAULT_NINE_GRID_TAP_ACTIONS,
    autoTurnIntervalSec: 0,
    featureModules: createDefaultFeatureModuleConfig(),
    updatedAt: 0,
  };
}

export function clampReaderSettings(raw: RawReaderSettingsInput): ReaderSettings {
  const safeTheme: ReaderThemeMode = sanitizeThemeWire(raw.theme);
  const safePageTurn: ReaderPageTurnMode =
    raw.pageTurnMode === 'slide' ||
    raw.pageTurnMode === 'simulation' ||
    raw.pageTurnMode === 'scroll' ||
    raw.pageTurnMode === 'none'
      ? raw.pageTurnMode
      : 'slide';
  const safeDualCol: ReaderDualColumnMode =
    raw.dualColumnMode === 'auto' || raw.dualColumnMode === 'single' || raw.dualColumnMode === 'double'
      ? raw.dualColumnMode
      : 'auto';
  const safeFontFamily: ReaderFontFamily = sanitizeFontFamilyWire(raw.fontFamily);
  const safeTypographyMode: ReaderTypographyMode = 'purified';
  const safeDarkMode: AppDarkMode =
    raw.darkMode === 'system' || raw.darkMode === 'light' || raw.darkMode === 'dark'
      ? raw.darkMode
      : 'system';
  const safeAppTheme: string =
    raw.appTheme === 'ivory' ||
    raw.appTheme === 'sage' ||
    raw.appTheme === 'mist' ||
    raw.appTheme === 'sakura' ||
    raw.appTheme === 'obsidian'
      ? raw.appTheme
      : 'paper';

  return {
    schemaVersion: 1,
    theme: safeTheme,
    fontSizeSp: clampNum(raw.fontSizeSp, 12, 36, 18),
    lineHeightMultiplier: clampNum(raw.lineHeightMultiplier, 1.2, 2.4, 1.7),
    letterSpacingEm: clampNum(raw.letterSpacingEm, 0.0, 0.3, 0.02),
    paragraphSpacingDp: clampNum(raw.paragraphSpacingDp, 0, 32, 10),
    pageTurnMode: safePageTurn,
    dualColumnMode: safeDualCol,
    ttsSpeechRate: clampNum(raw.ttsSpeechRate, 0.5, 2.0, 1.0),
    horizontalMarginDp: clampNum(raw.horizontalMarginDp, 12, 40, 24),
    paragraphSpacingEm: clampNum(raw.paragraphSpacingEm, 0.2, 1.2, 0.5),
    firstLineIndent: typeof raw.firstLineIndent === 'boolean' ? raw.firstLineIndent : true,
    fontFamily: safeFontFamily,
    typographyMode: safeTypographyMode,
    darkMode: safeDarkMode,
    appTheme: safeAppTheme,
    keepScreenOn: typeof raw.keepScreenOn === 'boolean' ? raw.keepScreenOn : false,
    volumeKeyTurn: typeof raw.volumeKeyTurn === 'boolean' ? raw.volumeKeyTurn : false,
    volumeKeyInvert: typeof raw.volumeKeyInvert === 'boolean' ? raw.volumeKeyInvert : false,
    leftTapNextPage: typeof raw.leftTapNextPage === 'boolean' ? raw.leftTapNextPage : false,
    preloadChapterCount: raw.preloadChapterCount !== undefined && !Number.isNaN(raw.preloadChapterCount)
      ? Math.max(0, Math.min(20, Math.floor(raw.preloadChapterCount)))
      : 5,
    chineseConversionMode: sanitizeChineseConversionMode(raw.chineseConversionMode),
    tapZonePreset: raw.tapZonePreset === 'left_next' || raw.tapZonePreset === 'right_hand' || raw.tapZonePreset === 'nine_grid'
      ? raw.tapZonePreset
      : 'default',
    nineGridTapActions: sanitizeNineGridTapActions(raw.nineGridTapActions),
    autoTurnIntervalSec: clampAutoTurnIntervalSec(raw.autoTurnIntervalSec),
    featureModules: sanitizeFeatureModuleConfig(raw.featureModules),
    updatedAt: raw.updatedAt !== undefined && !Number.isNaN(raw.updatedAt) ? Math.max(0, Math.floor(raw.updatedAt)) : 0,
  };
}

export function sanitizeReaderSettings(s: ReaderSettings): ReaderSettings {
  return clampReaderSettings({
    theme: s.theme,
    fontSizeSp: s.fontSizeSp,
    lineHeightMultiplier: s.lineHeightMultiplier,
    letterSpacingEm: s.letterSpacingEm,
    paragraphSpacingDp: s.paragraphSpacingDp,
    pageTurnMode: s.pageTurnMode,
    dualColumnMode: s.dualColumnMode,
    ttsSpeechRate: s.ttsSpeechRate,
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
    chineseConversionMode: s.chineseConversionMode,
    tapZonePreset: s.tapZonePreset,
    nineGridTapActions: s.nineGridTapActions,
    autoTurnIntervalSec: s.autoTurnIntervalSec,
    featureModules: s.featureModules,
    updatedAt: s.updatedAt,
  });
}

export function encodeReaderSettings(settings: ReaderSettings): string {
  return JSON.stringify(sanitizeReaderSettings(settings));
}

export function decodeReaderSettings(rawJson: string): ReaderSettings {
  try {
    const parsed = JSON.parse(rawJson) as RawReaderSettingsInput;
    return clampReaderSettings(parsed);
  } catch {
    return createDefaultReaderSettings();
  }
}

export type AnnotationType = 'BOOKMARK' | 'HIGHLIGHT';
export type AnnotationColor = 'yellow' | 'blue' | 'green' | 'pink' | 'purple';
export type HighlightStyle = 'marker' | 'underline' | 'wave';

export function normalizeAnnotationColor(raw?: string | null): AnnotationColor {
  if (raw === undefined || raw === null) {
    return 'yellow';
  }
  const norm = raw.trim().toLowerCase();
  if (norm === 'blue' || norm === 'green' || norm === 'pink' || norm === 'purple' || norm === 'yellow') {
    return norm;
  }
  return 'yellow';
}

export function normalizeHighlightStyle(raw?: string | null): HighlightStyle {
  if (raw === undefined || raw === null) {
    return 'marker';
  }
  const norm = raw.trim().toLowerCase();
  if (norm === 'underline' || norm === 'wave' || norm === 'marker') {
    return norm;
  }
  return 'marker';
}

export function normalizeHighlightTags(raw?: string[] | null): string[] {
  if (raw === undefined || raw === null || raw.length === 0) {
    return [];
  }
  const seen = new Set<string>();
  const out: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    const cleaned = raw[i].trim().replace(/^#+/, '').trim().slice(0, 24);
    if (cleaned.length > 0 && !seen.has(cleaned)) {
      seen.add(cleaned);
      out.push(cleaned);
      if (out.length >= 8) {
        break;
      }
    }
  }
  return out;
}

export interface BookBookmarkRecord {
  id: string;
  bookId: string;
  bookFingerprint: string;
  chapterIndex: number;
  chapterTitle: string;
  charOffset: number;
  cfi?: string | null;
  excerpt: string;
  createdAt: number;
  updatedAt: number;
  deleted: boolean;
}

export interface HighlightNoteRecord {
  id: string;
  bookId: string;
  bookFingerprint: string;
  chapterIndex: number;
  chapterTitle: string;
  startCharOffset: number;
  endCharOffset: number;
  cfiRange?: string | null;
  quoteText: string;
  noteText: string;
  color: AnnotationColor;
  style?: HighlightStyle;
  tags?: string[];
  contextPrefix?: string;
  contextSuffix?: string;
  createdAt: number;
  updatedAt: number;
  deleted: boolean;
}

export interface PersistedBookRecord {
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
  inBookshelf?: boolean;
  isPinned?: boolean;
  chapterRegexOverride?: string | null;
}

export interface PersistedProgressRecord {
  bookId: string;
  locatorJson: string;
  updatedAt: number;
  deviceId: string;
  pendingSync: boolean;
}

export interface PersistedAnnotationRecord {
  id: string;
  bookId: string;
  type: AnnotationType;
  locatorJson: string;
  startCfi: string | null;
  endCfi: string | null;
  selectedText: string;
  note: string | null;
  color: string;
  createdAt: number;
}

export interface BookDao {
  getAllBooks(): Promise<PersistedBookRecord[]>;
  getBook(bookId: string): Promise<PersistedBookRecord | null>;
  upsertBook(record: PersistedBookRecord): Promise<void>;
  deleteBook(bookId: string): Promise<void>;
}

export interface ProgressDao {
  getProgress(bookId: string): Promise<PersistedProgressRecord | null>;
  getAllProgress(): Promise<PersistedProgressRecord[]>;
  upsertProgress(record: PersistedProgressRecord): Promise<void>;
  markSynced(bookId: string): Promise<void>;
  deleteProgress(bookId: string): Promise<void>;
}

export interface AnnotationDao {
  getAnnotationsForBook(bookId: string): Promise<PersistedAnnotationRecord[]>;
  upsertAnnotation(record: PersistedAnnotationRecord): Promise<void>;
  deleteAnnotation(id: string): Promise<void>;
  deleteAnnotationsForBook(bookId: string): Promise<void>;
}

export interface BookmarkDao {
  upsert(record: BookBookmarkRecord): Promise<void>;
  listActiveByBookId(bookId: string): Promise<BookBookmarkRecord[]>;
  listAllByBookId(bookId: string): Promise<BookBookmarkRecord[]>;
  softDelete(id: string, updatedAt: number): Promise<void>;
  deleteByBookId(bookId: string): Promise<void>;
}

export interface HighlightNoteDao {
  upsert(record: HighlightNoteRecord): Promise<void>;
  listActiveByBookId(bookId: string): Promise<HighlightNoteRecord[]>;
  listAllByBookId(bookId: string): Promise<HighlightNoteRecord[]>;
  updateNoteAndColor(
    id: string,
    noteText: string,
    color: AnnotationColor,
    updatedAt: number,
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void>;
  softDelete(id: string, updatedAt: number): Promise<void>;
  deleteByBookId(bookId: string): Promise<void>;
}

export function formatAnnotationsMarkdown(
  bookTitle: string,
  highlights: HighlightNoteRecord[],
  bookmarks: BookBookmarkRecord[] = [],
): string {
  const safeTitle = bookTitle.trim().length > 0 ? bookTitle.trim() : '未命名书籍';
  const activeHighlights: HighlightNoteRecord[] = [];
  for (let i = 0; i < highlights.length; i++) {
    const h = highlights[i];
    if (!h.deleted && h.quoteText.trim().length > 0) {
      activeHighlights.push(h);
    }
  }
  activeHighlights.sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
    if (a.chapterIndex !== b.chapterIndex) {
      return a.chapterIndex - b.chapterIndex;
    }
    if (a.startCharOffset !== b.startCharOffset) {
      return a.startCharOffset - b.startCharOffset;
    }
    return a.createdAt - b.createdAt;
  });

  const activeBookmarks: BookBookmarkRecord[] = [];
  for (let i = 0; i < bookmarks.length; i++) {
    if (!bookmarks[i].deleted) {
      activeBookmarks.push(bookmarks[i]);
    }
  }
  activeBookmarks.sort((a: BookBookmarkRecord, b: BookBookmarkRecord): number => {
    if (a.chapterIndex !== b.chapterIndex) {
      return a.chapterIndex - b.chapterIndex;
    }
    return a.charOffset - b.charOffset;
  });

  const lines: string[] = [`# ${safeTitle}`];
  let lastChapterKey: string = '';

  for (let i = 0; i < activeHighlights.length; i++) {
    const hl = activeHighlights[i];
    const chTitle = hl.chapterTitle.trim().length > 0 ? hl.chapterTitle.trim() : `第 ${hl.chapterIndex + 1} 章`;
    const chKey = `${hl.chapterIndex}::${chTitle}`;
    if (chKey !== lastChapterKey) {
      lines.push('', `## ${chTitle}`);
      lastChapterKey = chKey;
    }
    const quoteClean = hl.quoteText.trim().replace(/\r\n/g, '\n').replace(/\n/g, '\n> ');
    lines.push('', `> ${quoteClean}`);
    const noteClean = hl.noteText.trim();
    if (noteClean.length > 0) {
      lines.push('', `想法：${noteClean}`);
    }
  }

  if (activeBookmarks.length > 0) {
    lines.push('', '## 书签');
    for (let i = 0; i < activeBookmarks.length; i++) {
      const bm = activeBookmarks[i];
      const chTitle = bm.chapterTitle.trim().length > 0 ? bm.chapterTitle.trim() : `第 ${bm.chapterIndex + 1} 章`;
      const excerpt = bm.excerpt.trim().replace(/[\r\n]+/g, ' ');
      lines.push('', `- **${chTitle}**：${excerpt.length > 0 ? excerpt : '（书签位置）'}`);
    }
  }

  return lines.join('\n');
}

export interface ReaderSettingsStore {
  loadSettings(): Promise<ReaderSettings>;
  saveSettings(settings: ReaderSettings): Promise<void>;
}

export interface BookFileCleanupHandler {
  cleanupBookFiles(bookId: string, localPath: string | null, isManagedCopy: boolean): Promise<void>;
}

export class NoOpBookFileCleanupHandler implements BookFileCleanupHandler {
  async cleanupBookFiles(_bookId: string, _localPath: string | null, _isManagedCopy: boolean): Promise<void> {}
}

