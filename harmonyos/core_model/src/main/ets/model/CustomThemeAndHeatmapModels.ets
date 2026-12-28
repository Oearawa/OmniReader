import {
  CUSTOM_THEME_PREFIX,
  ReadingSessionRecord,
} from './CoreRecordTypes';
import {
  buildSessionBookCanonicalLookup,
  resolveCanonicalSessionBookKey,
  shiftDateKey,
} from './ReadingStatsAndSyncMerge';

export { CUSTOM_THEME_PREFIX, isValidThemeWire, sanitizeThemeWire } from './CoreRecordTypes';

const CUSTOM_THEME_WIRE_REGEX: RegExp = /^custom:[a-zA-Z0-9_-]{1,64}$/;
const HEX_6_REGEX: RegExp = /^#([0-9A-Fa-f]{6})$/;
const DATE_KEY_REGEX: RegExp = /^(\d{4})-(\d{2})-(\d{2})$/;

const URL_OR_EMAIL_REGEX: RegExp =
  /(?:https?:\/\/|www\.)\S+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/gi;
const BRACKETED_NOTE_REGEX: RegExp =
  /[（(\[【]\s*(?:PS|P\.S\.|注|作者有话说|作者说|题外话)\s*[:：]?[^）)\]】]*[）)\]】]/gi;
const SYMBOL_ONLY_LINE_REGEX: RegExp =
  /^[\s\-_=*~·•—–+=#@$%^&|\\\/.,:;!?<>《》「」『』【】()\[\]{}…]+$/;

export interface CustomThemeRecord {
  themeId: string;
  name: string;
  backgroundHex: string;
  textHex: string;
  secondaryTextHex: string;
  accentHex: string;
  isDark: boolean;
  createdAt: number;
  updatedAt: number;
  deleted: boolean;
}

export interface TtsVoiceOption {
  voiceId: string;
  displayName: string;
  locale: string;
  quality: number;
  isNetworkRequired: boolean;
}

export interface TtsSkipRuleConfig {
  skipBracketedNotes: boolean;
  skipUrlsAndEmails: boolean;
  skipSymbolOnlyLines: boolean;
  customSkipPatterns: string[];
}

export function createDefaultTtsSkipRuleConfig(): TtsSkipRuleConfig {
  return {
    skipBracketedNotes: true,
    skipUrlsAndEmails: true,
    skipSymbolOnlyLines: true,
    customSkipPatterns: [],
  };
}

export interface ReadingHeatmapCell {
  dateKey: string;
  durationSec: number;
  level: number;
  bookCount: number;
}

export interface ReadingHeatmapSummary {
  totalActiveDays: number;
  longestStreakDays: number;
  currentStreakDays: number;
  totalDurationSec: number;
  cells: ReadingHeatmapCell[];
}

export interface DayBookReadingItem {
  bookId: string;
  bookTitle: string;
  durationSec: number;
}

export interface CustomThemeDao {
  listAll(): Promise<CustomThemeRecord[]>;
  listActive(): Promise<CustomThemeRecord[]>;
  getById(themeId: string): Promise<CustomThemeRecord | null>;
  upsert(record: CustomThemeRecord): Promise<void>;
  upsertAll(records: CustomThemeRecord[]): Promise<void>;
  softDelete(themeId: string, updatedAt: number): Promise<void>;
}

export function extractCustomThemeId(themeWire?: string | null): string | null {
  if (themeWire === undefined || themeWire === null || !CUSTOM_THEME_WIRE_REGEX.test(themeWire)) {
    return null;
  }
  return themeWire.slice(CUSTOM_THEME_PREFIX.length);
}

export function isValidHex6(hex?: string | null): boolean {
  if (hex === undefined || hex === null) {
    return false;
  }
  return HEX_6_REGEX.test(hex.trim());
}

export function normalizeHex6(raw: string, fallback: string): string {
  const trimmed = raw.trim();
  const withHash = trimmed.startsWith('#') ? trimmed : `#${trimmed}`;
  if (HEX_6_REGEX.test(withHash)) {
    return withHash.toUpperCase();
  }
  return fallback;
}

export function resolveActiveCustomTheme(
  themeWire: string | null | undefined,
  customThemes: CustomThemeRecord[],
): CustomThemeRecord | null {
  const id = extractCustomThemeId(themeWire);
  if (id === null) {
    return null;
  }
  for (let i = 0; i < customThemes.length; i++) {
    const t = customThemes[i];
    if (!t.deleted && t.themeId === id) {
      return t;
    }
  }
  return null;
}

function srgbChannelToLinear(byteVal: number): number {
  const s = byteVal / 255.0;
  return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
}

function relativeLuminance(hex: string): number {
  const m = HEX_6_REGEX.exec(hex.trim());
  if (m === null) {
    return 0;
  }
  const value = Number.parseInt(m[1], 16);
  const r = (value >> 16) & 0xff;
  const g = (value >> 8) & 0xff;
  const b = value & 0xff;
  return (
    0.2126 * srgbChannelToLinear(r) +
    0.7152 * srgbChannelToLinear(g) +
    0.0722 * srgbChannelToLinear(b)
  );
}

/**
 * WCAG 2.1 contrast ratio `(L1 + 0.05) / (L2 + 0.05)`, rounded to 2 decimal places.
 */
export function computeContrastRatio(fgHex: string, bgHex: string): number {
  if (!isValidHex6(fgHex) || !isValidHex6(bgHex)) {
    return 1.0;
  }
  const l1 = relativeLuminance(fgHex);
  const l2 = relativeLuminance(bgHex);
  const hi = Math.max(l1, l2);
  const lo = Math.min(l1, l2);
  const ratio = (hi + 0.05) / (lo + 0.05);
  return Math.round(ratio * 100) / 100;
}

/**
 * TTS-only narration skip filter (chained after F027 replace rules).
 * Never mutates visual reading content.
 */
export function applyTtsSkipRules(text: string, config?: TtsSkipRuleConfig | null): string {
  if (text.length === 0) {
    return '';
  }
  const cfg = config ?? createDefaultTtsSkipRuleConfig();
  let current = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n');

  if (cfg.skipBracketedNotes) {
    current = current.replace(BRACKETED_NOTE_REGEX, '');
  }
  if (cfg.skipUrlsAndEmails) {
    current = current.replace(URL_OR_EMAIL_REGEX, '');
  }
  if (cfg.customSkipPatterns.length > 0) {
    for (let i = 0; i < cfg.customSkipPatterns.length; i++) {
      const rawPat = cfg.customSkipPatterns[i].trim();
      if (rawPat.length === 0 || rawPat.length > 256) {
        continue;
      }
      try {
        const re = new RegExp(rawPat, 'gm');
        current = current.replace(re, '');
      } catch {
        // Safely skip malformed regex patterns
      }
    }
  }

  const lines = current.split('\n');
  const keptLines: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    const trimmed = lines[i].trim();
    if (trimmed.length === 0) {
      continue;
    }
    if (cfg.skipSymbolOnlyLines && SYMBOL_ONLY_LINE_REGEX.test(trimmed)) {
      continue;
    }
    keptLines.push(trimmed.replace(/[ \t]{2,}/g, ' '));
  }
  return keptLines.join('\n');
}

export function classifyHeatmapLevel(durationSec: number): number {
  const sec = Math.max(0, Math.floor(durationSec));
  if (sec <= 0) return 0;
  if (sec < 900) return 1;
  if (sec < 1800) return 2;
  if (sec < 3600) return 3;
  return 4;
}

export function buildReadingHeatmap(
  sessions: ReadingSessionRecord[],
  endDateKey: string,
  daysCount: number = 84,
): ReadingHeatmapSummary {
  const safeDays = Math.max(1, Math.min(366, Math.floor(daysCount)));
  const durationByDate = new Map<string, number>();
  const booksByDate = new Map<string, Set<string>>();

  for (let i = 0; i < sessions.length; i++) {
    const s = sessions[i];
    if (s.dateKey.length === 0 || !DATE_KEY_REGEX.test(s.dateKey)) {
      continue;
    }
    const sec = Math.max(0, Math.floor(s.durationSec));
    if (sec <= 0) {
      continue;
    }
    durationByDate.set(s.dateKey, (durationByDate.get(s.dateKey) ?? 0) + sec);
    let bookSet = booksByDate.get(s.dateKey);
    if (bookSet === undefined) {
      bookSet = new Set<string>();
      booksByDate.set(s.dateKey, bookSet);
    }
    const bookKey = s.bookFingerprint.trim().length > 0 ? s.bookFingerprint.trim() : s.bookId;
    if (bookKey.length > 0) {
      bookSet.add(bookKey);
    }
  }

  const cells: ReadingHeatmapCell[] = [];
  let totalActiveDays = 0;
  let longestStreakDays = 0;
  let runningStreak = 0;
  let totalDurationSec = 0;

  for (let i = safeDays - 1; i >= 0; i--) {
    const dk = shiftDateKey(endDateKey, -i);
    const dur = durationByDate.get(dk) ?? 0;
    const bookSet = booksByDate.get(dk);
    const bookCount = bookSet !== undefined ? bookSet.size : 0;
    const level = classifyHeatmapLevel(dur);
    cells.push({
      dateKey: dk,
      durationSec: dur,
      level,
      bookCount,
    });
    if (dur > 0) {
      totalActiveDays += 1;
      totalDurationSec += dur;
      runningStreak += 1;
      if (runningStreak > longestStreakDays) {
        longestStreakDays = runningStreak;
      }
    } else {
      runningStreak = 0;
    }
  }

  let currentStreakDays = 0;
  let cursor = endDateKey;
  if ((durationByDate.get(cursor) ?? 0) <= 0) {
    cursor = shiftDateKey(endDateKey, -1);
  }
  while ((durationByDate.get(cursor) ?? 0) > 0 && currentStreakDays < 3650) {
    currentStreakDays += 1;
    cursor = shiftDateKey(cursor, -1);
  }

  return {
    totalActiveDays,
    longestStreakDays,
    currentStreakDays,
    totalDurationSec,
    cells,
  };
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function buildMonthlyReadingHeatmap(
  sessions: ReadingSessionRecord[],
  year: number,
  month1To12: number,
): ReadingHeatmapSummary {
  const safeMonth = Math.max(1, Math.min(12, Math.floor(month1To12)));
  const safeYear = Math.max(1970, Math.min(2100, Math.floor(year)));
  const daysInMonth = new Date(Date.UTC(safeYear, safeMonth, 0)).getUTCDate();
  const endDateKey = `${safeYear}-${pad2(safeMonth)}-${pad2(daysInMonth)}`;
  return buildReadingHeatmap(sessions, endDateKey, daysInMonth);
}

interface DayBookAgg {
  bookId: string;
  bookTitle: string;
  durationSec: number;
}

export function listBooksForDate(
  sessions: ReadingSessionRecord[],
  dateKey: string,
): DayBookReadingItem[] {
  const byKey = new Map<string, DayBookAgg>();
  const canonicalLookup = buildSessionBookCanonicalLookup(sessions);
  for (let i = 0; i < sessions.length; i++) {
    const s = sessions[i];
    if (s.dateKey !== dateKey) {
      continue;
    }
    const sec = Math.max(0, Math.floor(s.durationSec));
    if (sec <= 0) {
      continue;
    }
    const key = resolveCanonicalSessionBookKey(s, canonicalLookup);
    const existing = byKey.get(key);
    if (existing === undefined) {
      byKey.set(key, {
        bookId: s.bookId,
        bookTitle: s.bookTitle.trim().length > 0 ? s.bookTitle.trim() : s.bookId,
        durationSec: sec,
      });
    } else {
      existing.durationSec += sec;
      if (s.bookTitle.trim().length > 0) {
        existing.bookTitle = s.bookTitle.trim();
      }
      if (s.bookId.trim().length > 0) {
        existing.bookId = s.bookId;
      }
    }
  }
  const out: DayBookReadingItem[] = [];
  byKey.forEach((v: DayBookAgg) => {
    out.push({
      bookId: v.bookId,
      bookTitle: v.bookTitle,
      durationSec: v.durationSec,
    });
  });
  out.sort((a: DayBookReadingItem, b: DayBookReadingItem): number => {
    if (b.durationSec !== a.durationSec) {
      return b.durationSec - a.durationSec;
    }
    return a.bookId < b.bookId ? -1 : (a.bookId > b.bookId ? 1 : 0);
  });
  return out;
}

export function mergeCustomThemes(
  local: CustomThemeRecord[],
  remote: CustomThemeRecord[],
): CustomThemeRecord[] {
  const byId = new Map<string, CustomThemeRecord>();
  const upsert = (item: CustomThemeRecord): void => {
    if (item.themeId.trim().length === 0) {
      return;
    }
    const existing = byId.get(item.themeId);
    if (
      existing === undefined ||
      item.updatedAt > existing.updatedAt ||
      (item.updatedAt === existing.updatedAt && item.deleted && !existing.deleted)
    ) {
      byId.set(item.themeId, {
        themeId: item.themeId,
        name: item.name,
        backgroundHex: normalizeHex6(item.backgroundHex, '#F5EFE4'),
        textHex: normalizeHex6(item.textHex, '#2C261E'),
        secondaryTextHex: normalizeHex6(item.secondaryTextHex, '#8A7D6B'),
        accentHex: normalizeHex6(item.accentHex, '#1B88EE'),
        isDark: item.isDark === true,
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
        deleted: item.deleted === true,
      });
    }
  };
  for (let i = 0; i < local.length; i++) {
    upsert(local[i]);
  }
  for (let i = 0; i < remote.length; i++) {
    upsert(remote[i]);
  }
  const out = Array.from(byId.values());
  out.sort((a: CustomThemeRecord, b: CustomThemeRecord): number => {
    if (a.createdAt !== b.createdAt) {
      return a.createdAt - b.createdAt;
    }
    return a.themeId < b.themeId ? -1 : (a.themeId > b.themeId ? 1 : 0);
  });
  return out;
}
