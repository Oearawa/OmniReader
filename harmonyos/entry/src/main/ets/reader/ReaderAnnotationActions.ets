import {
  AnnotationColor,
  AppStatePersistenceCoordinator,
  Book,
  BookBookmarkRecord,
  BookFormat,
  ChineseConversionMode,
  HighlightNoteRecord,
  HighlightRecord,
  HighlightStyle,
  Locator,
  ReaderPageTurnMode,
  ReplaceRuleContext,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  SyncConflictSummary,
  SyncRecord,
  convertChineseScript,
  formatConflictTimestamp,
  sanitizeChineseConversionMode,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import { RenderedPage } from 'engine_reader';
import { OmniAuditBridge, isAppDebugBuild } from './OmniAuditBridge';
import { ReaderLayoutSpec } from './ReaderKitConfigMapper';

export interface BookmarkToggleResult {
  added: boolean;
  bookmarks: BookBookmarkRecord[];
}

export function extractSpreadBookmarkExcerpt(
  firstPage: RenderedPage | null,
  fallbackExcerpt: string,
): string {
  if (firstPage === null) {
    return fallbackExcerpt;
  }
  let excerpt = '';
  const takeCount = Math.min(2, firstPage.lines.length);
  for (let i = 0; i < takeCount; i++) {
    excerpt += firstPage.lines[i].text;
  }
  return excerpt.trim();
}

export async function toggleReaderBookmark(
  coordinator: AppStatePersistenceCoordinator | null,
  currentBookmarks: BookBookmarkRecord[],
  bookId: string,
  bookFingerprint: string,
  chapterIndex: number,
  chapterTitle: string,
  charOffset: number,
  cfi: string | null,
  excerpt: string,
  pageStart: number,
  pageEnd: number,
  now: number,
): Promise<BookmarkToggleResult> {
  if (coordinator !== null) {
    const added = await coordinator.toggleBookmark(
      bookId,
      bookFingerprint,
      chapterIndex,
      chapterTitle,
      charOffset,
      cfi,
      excerpt,
      pageStart,
      pageEnd,
      now,
    );
    const bookmarks = await coordinator.loadBookmarks(bookId);
    return { added, bookmarks };
  }
  const nextBm: BookBookmarkRecord[] = [];
  let found = false;
  for (let i = 0; i < currentBookmarks.length; i++) {
    const b = currentBookmarks[i];
    if (!b.deleted && b.chapterIndex === chapterIndex && b.charOffset >= pageStart && b.charOffset <= pageEnd) {
      found = true;
    } else {
      nextBm.push(b);
    }
  }
  if (found) {
    return { added: false, bookmarks: nextBm };
  }
  nextBm.push({
    id: `bm-${chapterIndex}-${pageStart}-${now}`,
    bookId,
    bookFingerprint,
    chapterIndex,
    chapterTitle,
    charOffset: Math.max(0, charOffset),
    cfi,
    excerpt,
    createdAt: now,
    updatedAt: now,
    deleted: false,
  });
  return { added: true, bookmarks: nextBm };
}

export async function deleteReaderBookmark(
  coordinator: AppStatePersistenceCoordinator | null,
  currentBookmarks: BookBookmarkRecord[],
  bookId: string,
  recordId: string,
  now: number,
): Promise<BookBookmarkRecord[]> {
  if (coordinator !== null) {
    await coordinator.deleteBookmark(recordId, now);
    return coordinator.loadBookmarks(bookId);
  }
  return currentBookmarks.filter((item: BookBookmarkRecord) => item.id !== recordId);
}

export async function deleteReaderHighlight(
  coordinator: AppStatePersistenceCoordinator | null,
  currentHighlights: HighlightNoteRecord[],
  bookId: string,
  recordId: string,
  now: number,
): Promise<HighlightNoteRecord[]> {
  if (coordinator !== null) {
    await coordinator.deleteHighlight(recordId, now);
    return coordinator.loadHighlights(bookId);
  }
  return currentHighlights.filter((item: HighlightNoteRecord) => item.id !== recordId);
}

export async function saveReaderHighlight(
  coordinator: AppStatePersistenceCoordinator | null,
  currentHighlights: HighlightNoteRecord[],
  bookId: string,
  rec: HighlightNoteRecord,
): Promise<HighlightNoteRecord[]> {
  if (coordinator !== null) {
    await coordinator.upsertHighlight(rec);
    return coordinator.loadHighlights(bookId);
  }
  const next = currentHighlights.slice();
  next.push(rec);
  return next;
}

export async function updateReaderHighlight(
  coordinator: AppStatePersistenceCoordinator | null,
  currentHighlights: HighlightNoteRecord[],
  bookId: string,
  targetId: string,
  noteText: string,
  color: AnnotationColor,
  now: number,
  style?: HighlightStyle,
  tags?: string[],
): Promise<HighlightNoteRecord[]> {
  if (coordinator !== null) {
    await coordinator.updateHighlightNoteAndColor(targetId, noteText, color, now, style, tags);
    return coordinator.loadHighlights(bookId);
  }
  return currentHighlights.map((item: HighlightNoteRecord) => {
    if (item.id === targetId) {
      return {
        id: item.id,
        bookId: item.bookId,
        bookFingerprint: item.bookFingerprint,
        chapterIndex: item.chapterIndex,
        chapterTitle: item.chapterTitle,
        startCharOffset: item.startCharOffset,
        endCharOffset: item.endCharOffset,
        cfiRange: item.cfiRange,
        quoteText: item.quoteText,
        noteText,
        color,
        style: style ?? item.style,
        tags: tags ?? item.tags,
        contextPrefix: item.contextPrefix,
        contextSuffix: item.contextSuffix,
        createdAt: item.createdAt,
        updatedAt: now,
        deleted: item.deleted,
      };
    }
    return item;
  });
}

export function buildReaderConflictSummary(
  localDeviceName: string,
  localChapterLabel: string,
  localProgressRatio: number,
  localUpdatedAtMs: number,
  remoteDeviceName: string,
  remoteChapterLabel: string,
  remoteProgressRatio: number,
  remoteUpdatedAtMs: number,
): SyncConflictSummary {
  return {
    local: {
      deviceName: localDeviceName,
      chapterLabel: localChapterLabel,
      progressPercent: Math.max(0, Math.min(100, Math.round(localProgressRatio * 100))),
      updatedAtMs: localUpdatedAtMs,
      formattedTime: formatConflictTimestamp(localUpdatedAtMs),
    },
    remote: {
      deviceName: remoteDeviceName.length > 0 ? remoteDeviceName : '其他设备',
      chapterLabel: remoteChapterLabel.length > 0 ? remoteChapterLabel : '云端进度',
      progressPercent: Math.max(0, Math.min(100, Math.round(remoteProgressRatio * 100))),
      updatedAtMs: remoteUpdatedAtMs,
      formattedTime: formatConflictTimestamp(remoteUpdatedAtMs),
    },
  };
}

export function buildReaderSyncRecord(
  book: Book,
  formatOverride: BookFormat,
  webDavConfig: WebDavConfig | null,
  locator: Locator | null,
  updatedAtOverride: number,
  highlights?: HighlightRecord[],
): SyncRecord | null {
  if (webDavConfig === null || locator === null) {
    return null;
  }
  const record: SyncRecord = {
    schemaVersion: 1,
    bookId: book.bookId,
    bookTitle: book.title,
    bookAuthor: book.author,
    format: formatOverride,
    deviceId: webDavConfig.deviceId,
    deviceName: webDavConfig.deviceName,
    platform: 'HARMONYOS',
    updatedAt: updatedAtOverride >= 0 ? updatedAtOverride : Date.now(),
    locator,
  };
  if (highlights !== undefined) {
    record.highlights = highlights;
  }
  return record;
}

export function hasBookLocalProgress(book: Book): boolean {
  return book.currentLocator !== undefined && book.currentLocator !== null &&
    (book.progressRatio > 0 || book.lastReadAt > book.addedAt);
}

export interface ReplaceRuleTransformPair {
  revisionKey: number;
  contentTransform: ((raw: string) => string) | null;
  titleTransform: ((raw: string) => string) | null;
}

export function buildReaderReplaceRuleTransforms(
  book: Book,
  replaceRules: ReplaceRuleRecord[],
  bookReplaceEnabled: boolean,
  rev: number,
  chineseConversionMode: ChineseConversionMode = 'off',
): ReplaceRuleTransformPair {
  const activeRules = bookReplaceEnabled
    ? replaceRules.filter((r: ReplaceRuleRecord) => !r.deleted && r.enabled)
    : [];
  const scriptMode = sanitizeChineseConversionMode(chineseConversionMode);
  const hasScript = scriptMode !== 'off';
  const contentTransform = activeRules.length === 0 && !hasScript
    ? null
    : (raw: string): string => {
        let out = raw;
        if (activeRules.length > 0) {
          const ctx: ReplaceRuleContext = {
            bookTitle: book.title,
            bookId: book.bookId,
            sourceId: '',
            target: 'content',
          };
          out = ReplaceRuleEngine.applyToText(out, activeRules, ctx, rev).text;
        }
        return hasScript ? convertChineseScript(out, scriptMode) : out;
      };
  const titleTransform = activeRules.length === 0 && !hasScript
    ? null
    : (raw: string): string => {
        let out = raw;
        if (activeRules.length > 0) {
          const ctx: ReplaceRuleContext = {
            bookTitle: book.title,
            bookId: book.bookId,
            sourceId: '',
            target: 'title',
          };
          out = ReplaceRuleEngine.applyToText(out, activeRules, ctx, rev).text;
        }
        return hasScript ? convertChineseScript(out, scriptMode) : out;
      };
  const scriptSalt = scriptMode === 's2t' ? 1000000 : (scriptMode === 't2s' ? 2000000 : 0);
  const revisionKey = (contentTransform === null && titleTransform === null)
    ? 0
    : (rev + (bookReplaceEnabled ? 1 : 100000) + scriptSalt);
  return {
    revisionKey,
    contentTransform,
    titleTransform,
  };
}

export function publishReaderAuditMeta(
  ready: boolean,
  bookTitle: string,
  chapter: number,
  pageIndex: number,
  totalPages: number,
  charOffset: number,
  layoutSpec: ReaderLayoutSpec,
  mode: ReaderPageTurnMode,
  theme: string,
  topSafeAreaVp: number,
  bottomSafeAreaVp: number,
  leftSafeAreaVp: number,
  rightSafeAreaVp: number,
): void {
  if (!isAppDebugBuild()) {
    return;
  }
  OmniAuditBridge.updateMeta({
    ready,
    platform: 'harmony',
    book: bookTitle,
    chapter,
    pageIndex,
    totalPages: Math.max(1, totalPages),
    charOffset,
    columnCount: layoutSpec.effectiveColumnCount,
    mode,
    theme,
    viewport: `${Math.round(layoutSpec.viewportWidthVp)}x${Math.round(layoutSpec.viewportHeightVp)}`,
    safeArea: `${Math.round(topSafeAreaVp)},${Math.round(bottomSafeAreaVp)},${Math.round(leftSafeAreaVp)},${Math.round(rightSafeAreaVp)}`,
  });
}
