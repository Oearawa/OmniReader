import { SyncRecord } from './BookModels';

export interface TocDisplayEntry {
  id: string;
  title: string;
  isCurrent: boolean;
  originalIndex: number;
  isCached?: boolean;
  isVolume?: boolean;
}

export interface ProgressPreviewInfo {
  chapterIndex: number;
  chapterTitle: string;
  percent: number;
}

export interface SyncConflictEndpoint {
  deviceName: string;
  chapterLabel: string;
  progressPercent: number;
  updatedAtMs: number;
  formattedTime: string;
}

export interface SyncConflictSummary {
  local: SyncConflictEndpoint;
  remote: SyncConflictEndpoint;
}

export interface ReadingJumpPoint {
  chapterIndex: number;
  chapterTitle: string;
  charOffset: number;
  progressRatio: number;
  reason: string;
  timestampMs: number;
}

export interface JumpPopResult {
  point: ReadingJumpPoint | null;
  remaining: ReadingJumpPoint[];
}

function padTwo(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function filterAndSortTocEntries(
  entries: TocDisplayEntry[],
  query: string,
  descending: boolean,
): TocDisplayEntry[] {
  const needle = query.trim().toLowerCase();
  const filtered: TocDisplayEntry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e = entries[i];
    if (needle.length === 0 || e.title.toLowerCase().indexOf(needle) >= 0) {
      filtered.push(e);
    }
  }
  if (!descending) {
    return filtered;
  }
  const reversed: TocDisplayEntry[] = [];
  for (let i = filtered.length - 1; i >= 0; i--) {
    reversed.push(filtered[i]);
  }
  return reversed;
}

export function findCurrentTocDisplayIndex(displayEntries: TocDisplayEntry[]): number {
  for (let i = 0; i < displayEntries.length; i++) {
    if (displayEntries[i].isCurrent) {
      return i;
    }
  }
  return -1;
}

export function previewChapterAtFraction(
  titles: string[],
  fraction: number,
  fallbackTitle: string = '',
): ProgressPreviewInfo {
  const clamped = Math.max(0, Math.min(1, fraction));
  const pct = Math.max(0, Math.min(100, Math.round(clamped * 100)));
  if (titles.length === 0) {
    return {
      chapterIndex: 0,
      chapterTitle: fallbackTitle,
      percent: pct,
    };
  }
  const idx = Math.max(0, Math.min(titles.length - 1, Math.round(clamped * (titles.length - 1))));
  const rawTitle = titles[idx];
  return {
    chapterIndex: idx,
    chapterTitle: rawTitle.trim().length > 0 ? rawTitle : `第 ${idx + 1} 章`,
    percent: pct,
  };
}

export function formatConflictTimestamp(epochMs: number): string {
  if (epochMs <= 0) {
    return '未知时间';
  }
  const d = new Date(epochMs);
  const month = padTwo(d.getMonth() + 1);
  const day = padTwo(d.getDate());
  const hour = padTwo(d.getHours());
  const minute = padTwo(d.getMinutes());
  return `${month}-${day} ${hour}:${minute}`;
}

export function buildSyncConflictSummary(
  localDeviceName: string,
  localChapterLabel: string,
  localProgress: number,
  localUpdatedAtMs: number,
  remoteRecord: SyncRecord,
  remoteChapterLabelOverride: string = '',
): SyncConflictSummary {
  const localPct = Math.max(0, Math.min(100, Math.round(Math.max(0, Math.min(1, localProgress)) * 100)));
  const remotePct = Math.max(
    0,
    Math.min(100, Math.round(Math.max(0, Math.min(1, remoteRecord.locator.progressRatio)) * 100)),
  );
  let remoteLabel = remoteChapterLabelOverride.trim();
  if (remoteLabel.length === 0 && remoteRecord.locator.chapterTitle !== undefined && remoteRecord.locator.chapterTitle !== null && remoteRecord.locator.chapterTitle.trim().length > 0) {
    remoteLabel = remoteRecord.locator.chapterTitle.trim();
  }
  if (remoteLabel.length === 0 && remoteRecord.locator.pageIndex !== undefined && remoteRecord.locator.pageIndex !== null) {
    remoteLabel = `第 ${remoteRecord.locator.pageIndex + 1} 页`;
  }
  if (remoteLabel.length === 0 && remoteRecord.locator.chapterIndex !== undefined && remoteRecord.locator.chapterIndex !== null) {
    remoteLabel = `第 ${remoteRecord.locator.chapterIndex + 1} 章`;
  }
  if (remoteLabel.length === 0) {
    remoteLabel = '云端进度';
  }

  return {
    local: {
      deviceName: localDeviceName.trim().length > 0 ? localDeviceName : '本机',
      chapterLabel: localChapterLabel.trim().length > 0 ? localChapterLabel : '当前章节',
      progressPercent: localPct,
      updatedAtMs: localUpdatedAtMs,
      formattedTime: formatConflictTimestamp(localUpdatedAtMs),
    },
    remote: {
      deviceName: remoteRecord.deviceName.trim().length > 0 ? remoteRecord.deviceName : '其他设备',
      chapterLabel: remoteLabel,
      progressPercent: remotePct,
      updatedAtMs: remoteRecord.updatedAt,
      formattedTime: formatConflictTimestamp(remoteRecord.updatedAt),
    },
  };
}

/**
 * Whitelist guard: returns true if a relative app-data path MUST NEVER be deleted by cache cleanup.
 * Strictly protects imported local books (`books/`), user custom fonts (`fonts/`),
 * databases/RDB (`databases/`, `rdb/`), and WebDAV credential/preference stores.
 */
export function isProtectedFromCacheClear(relativePath: string): boolean {
  let normalized = relativePath.replace(/\\/g, '/').trim().toLowerCase();
  while (normalized.startsWith('/')) {
    normalized = normalized.substring(1);
  }
  if (normalized.length === 0) {
    return true;
  }
  const segments = normalized.split('/');
  for (let i = 0; i < segments.length; i++) {
    if (segments[i] === '..') {
      return true;
    }
  }
  if (normalized === 'online_cache' || normalized.startsWith('online_cache/')) {
    return false;
  }
  if (normalized === 'cache' || normalized.startsWith('cache/')) {
    return false;
  }
  return true;
}

export function pushJumpPoint(
  stack: ReadingJumpPoint[],
  point: ReadingJumpPoint,
  maxDepth: number = 20,
): ReadingJumpPoint[] {
  const safeDepth: number = Math.max(1, Math.floor(maxDepth));
  const safePoint: ReadingJumpPoint = {
    chapterIndex: Math.max(0, Math.floor(point.chapterIndex)),
    chapterTitle: point.chapterTitle,
    charOffset: Math.max(0, Math.floor(point.charOffset)),
    progressRatio: Number.isFinite(point.progressRatio) ? Math.max(0, Math.min(1, point.progressRatio)) : 0,
    reason: point.reason,
    timestampMs: point.timestampMs,
  };
  if (stack.length > 0) {
    const top: ReadingJumpPoint = stack[stack.length - 1];
    if (top.chapterIndex === safePoint.chapterIndex && Math.abs(top.charOffset - safePoint.charOffset) <= 16) {
      return stack;
    }
  }
  const next: ReadingJumpPoint[] = stack.slice();
  next.push(safePoint);
  if (next.length > safeDepth) {
    return next.slice(next.length - safeDepth);
  }
  return next;
}

export function popJumpPoint(stack: ReadingJumpPoint[]): JumpPopResult {
  if (stack.length === 0) {
    return { point: null, remaining: [] };
  }
  return {
    point: stack[stack.length - 1],
    remaining: stack.slice(0, stack.length - 1),
  };
}

export function formatJumpBackLabel(point: ReadingJumpPoint): string {
  const title: string = point.chapterTitle.trim();
  if (title.length > 0) {
    const clipped: string = title.length > 12 ? `${title.substring(0, 12)}…` : title;
    return `返回「${clipped}」`;
  }
  return `返回第 ${point.chapterIndex + 1} 章`;
}

export const DEFAULT_NINE_GRID_TAP_ACTIONS: string = 'prev,prev,next,prev,hud,next,prev,next,next';
export const LEFT_NEXT_NINE_GRID_TAP_ACTIONS: string = 'next,prev,next,next,hud,next,next,next,next';
export const RIGHT_HAND_NINE_GRID_TAP_ACTIONS: string = 'prev,next,next,prev,hud,next,prev,next,next';

export function sanitizeNineGridTapActions(raw: string | undefined): string {
  if (raw === undefined || raw.trim().length === 0) {
    return DEFAULT_NINE_GRID_TAP_ACTIONS;
  }
  const parts = raw.split(',').map((s: string) => s.trim().toLowerCase());
  if (parts.length !== 9) {
    return DEFAULT_NINE_GRID_TAP_ACTIONS;
  }
  const out: string[] = [];
  for (let i = 0; i < 9; i++) {
    const t = parts[i];
    out.push(t === 'prev' || t === 'next' || t === 'hud' || t === 'none' ? t : 'hud');
  }
  return out.join(',');
}

export function resolveTapZonePresetGrid(
  preset: string | undefined,
  leftTapNextPage: boolean = false,
  customGrid: string | undefined = undefined,
): string {
  const norm = (preset ?? '').trim().toLowerCase();
  if (norm === 'left_next') {
    return LEFT_NEXT_NINE_GRID_TAP_ACTIONS;
  }
  if (norm === 'right_hand') {
    return RIGHT_HAND_NINE_GRID_TAP_ACTIONS;
  }
  if (norm === 'nine_grid') {
    return sanitizeNineGridTapActions(customGrid);
  }
  return leftTapNextPage ? LEFT_NEXT_NINE_GRID_TAP_ACTIONS : DEFAULT_NINE_GRID_TAP_ACTIONS;
}

export function evaluateNineGridTapZone(
  tapXRatio: number,
  tapYRatio: number,
  gridWire: string,
  hasOverlayOpen: boolean,
  wasDraggingPastSlop: boolean,
): 'NONE' | 'DISMISS_OVERLAY' | 'PREV_PAGE' | 'NEXT_PAGE' | 'TOGGLE_HUD' {
  if (wasDraggingPastSlop) {
    return 'NONE';
  }
  if (hasOverlayOpen) {
    return 'DISMISS_OVERLAY';
  }
  const col = tapXRatio < 1 / 3 ? 0 : (tapXRatio < 2 / 3 ? 1 : 2);
  const row = tapYRatio < 1 / 3 ? 0 : (tapYRatio < 2 / 3 ? 1 : 2);
  const parts = sanitizeNineGridTapActions(gridWire).split(',');
  const token = parts[row * 3 + col] ?? 'hud';
  if (token === 'prev') return 'PREV_PAGE';
  if (token === 'next') return 'NEXT_PAGE';
  if (token === 'hud') return 'TOGGLE_HUD';
  return 'NONE';
}

export function clampAutoTurnIntervalSec(raw: number | undefined): number {
  if (raw === undefined || Number.isNaN(raw) || raw <= 0) {
    return 0;
  }
  return Math.max(3, Math.min(60, Math.floor(raw)));
}
