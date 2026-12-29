import { common } from '@kit.AbilityKit';
import {
  AnnotationColor,
  AppStatePersistenceCoordinator,
  Book,
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  FeatureModuleConfig,
  HighlightNoteRecord,
  HighlightStyle,
  Locator,
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  ReaderSettings,
  ReaderThemeMode,
  ReadingJumpPoint,
  SyncRecord,
  clampAutoTurnIntervalSec,
  formatAnnotationsMarkdown,
  popJumpPoint,
  pushJumpPoint,
  sanitizeFontFamilyWire,
  sanitizeThemeWire,
} from 'core_model';
import {
  SyncCoordinator,
  SyncOutcome,
  WebDavConfig,
} from 'core_sync';
import {
  BookSearchHit,
  ChapterIndex,
  TxtReaderEngine,
} from 'engine_reader';
import {
  applySystemBarTheme,
  applyWindowBrightness,
} from '../common/WindowSystemBarHelper';
import { TtsChapterProvider } from '../tts/TtsPlaybackEngine';
import { ReaderShortcutDispatcher } from '../workspace/ReaderShortcutDispatcher';
import { HarmonyCustomFontManager } from './HarmonyCustomFontManager';
import { OmniAuditBridge, isAppDebugBuild } from './OmniAuditBridge';
import {
  ChapterWindowSwitchCoordinator,
  ReaderLayoutSpec,
} from './ReaderKitConfigMapper';
import {
  buildReaderSyncRecord,
  deleteReaderBookmark,
  deleteReaderHighlight,
  extractSpreadBookmarkExcerpt,
  hasBookLocalProgress,
  publishReaderAuditMeta,
  saveReaderHighlight,
  toggleReaderBookmark,
  updateReaderHighlight,
} from './ReaderAnnotationActions';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  adjustSelectionRange,
  computeSelectionRectsOnSpread,
  copyTextToPasteboard,
  expandSelectionToParagraph,
  expandSelectionToSentence,
  extendSelectionToNextPage,
  extractHighlightContext,
} from './ReaderAnnotationSupport';
import { LookupResult, ReaderLookupService } from './ReaderLookupService';
import { isPaletteDark, resolveTxtThemePalette } from './TxtPageTurnRenderer';
import { TxtEngineTtsChapterProvider } from './TxtReaderAdapters';
import { buildTxtHighlightRecord } from './TxtReaderAnnotationOverlays';
import {
  buildBookWithCharsetOverride,
  resolveEffectiveTxtChapterRules,
} from './TxtReaderLocalHelpers';
import { ReaderHudSheet } from './WeReadReaderHud';

export interface TxtReaderPeripheryHost {
  getBook: () => Book;
  getFallbackSampleText: () => string;
  getInitialReaderSettings: () => ReaderSettings;
  getFeatureModules: () => FeatureModuleConfig;
  getEngine: () => TxtReaderEngine;
  getPersistenceCoordinator: () => AppStatePersistenceCoordinator | null;
  getWebDavConfig: () => WebDavConfig | null;
  getSyncCoordinator: () => SyncCoordinator | null;
  getChapterSwitchCoord: () => ChapterWindowSwitchCoordinator;
  getFontManager: () => HarmonyCustomFontManager | null;
  ensureFontManagerLoaded: () => void;
  getHostContext: () => common.UIAbilityContext | null;
  isDisposed: () => boolean;
  getOpenSessionGeneration: () => number;
  bumpOpenSessionGeneration: () => number;
  setActiveBookId: (id: string) => void;
  setIsBookContentLoading: (v: boolean) => void;
  getIsBookContentLoading: () => boolean;
  getErrorMessage: () => string;
  setErrorMessage: (v: string) => void;
  getChapterLoadError: () => string;
  setIsSwitchingChapter: (v: boolean) => void;
  setCurrentChapterIndex: (v: number) => void;
  setChapterTitle: (v: string) => void;
  setBoundaryNotice: (v: string) => void;
  setInitialSyncDone: (v: boolean) => void;
  setShowOnlineCacheDrawer: (v: boolean) => void;
  getShowOnlineCacheDrawer: () => boolean;
  getShowTrialShelfDialog: () => boolean;
  setShowTrialShelfDialog: (v: boolean) => void;
  getLookupResult: () => LookupResult | null;
  getMarkdownPreview: () => string;
  getEditingHighlightTarget: () => HighlightNoteRecord | null;
  getCreatingNoteTarget: () => LongPressedParagraphTarget | null;
  scheduleProgressUpload: () => void;
  startOpenWatchdog: (gen: number) => void;

  getThemeMode: () => ReaderThemeMode;
  setThemeMode: (mode: ReaderThemeMode) => void;
  getLastDayTheme: () => ReaderThemeMode;
  setLastDayTheme: (mode: ReaderThemeMode) => void;
  getEffectiveCustomThemes: () => CustomThemeRecord[];
  getFontSizeVp: () => number;
  setFontSizeVp: (v: number) => void;
  getHorizontalMarginVp: () => number;
  setHorizontalMarginVp: (v: number) => void;
  getLineHeightMultiplier: () => number;
  setLineHeightMultiplier: (v: number) => void;
  getParagraphSpacingEm: () => number;
  setParagraphSpacingEm: (v: number) => void;
  setParagraphSpacingVp: (v: number) => void;
  setFirstLineIndent: (v: boolean) => void;
  getFontFamily: () => string;
  setFontFamily: (v: string) => void;
  getCustomFonts: () => CustomFontRecord[];
  setCustomFonts: (v: CustomFontRecord[]) => void;
  getPageTurnMode: () => ReaderPageTurnMode;
  setPageTurnMode: (v: ReaderPageTurnMode) => void;
  getDualColumnMode: () => ReaderDualColumnMode;
  setDualColumnMode: (v: ReaderDualColumnMode) => void;
  getWindowBrightness: () => number;
  setWindowBrightness: (v: number) => void;
  getLayoutSpec: () => ReaderLayoutSpec;
  getTopSafeAreaVp: () => number;
  getBottomSafeAreaVp: () => number;
  getReaderAreaWidthVp: () => number;
  getWindowWidthVp: () => number;

  getChapters: () => ChapterIndex[];
  getCurrentChapterIndex: () => number;
  getChapterTitle: () => string;
  getShowHud: () => boolean;
  setShowHud: (v: boolean) => void;
  getActiveSheet: () => ReaderHudSheet;
  setActiveSheet: (v: ReaderHudSheet) => void;
  getShowSourceSwitcher: () => boolean;
  setShowSourceSwitcher: (v: boolean) => void;
  getActiveSourceUrl: () => string;
  setActiveSourceUrl: (v: string) => void;
  getSearchingSwitchSources: () => boolean;
  setSearchingSwitchSources: (v: boolean) => void;
  getCachedChapterIndices: () => Set<number>;
  setCachedChapterIndices: (v: Set<number>) => void;
  setChapterLoadError: (v: string) => void;
  getPrefetchedNextChapterIndex: () => number;
  setPrefetchedNextChapter: (idx: number, title: string, body: string) => void;
  setSelectedCharsetOverride: (v: string) => void;

  getBookmarks: () => BookBookmarkRecord[];
  setBookmarks: (v: BookBookmarkRecord[]) => void;
  getHighlightNotes: () => HighlightNoteRecord[];
  setHighlightNotes: (v: HighlightNoteRecord[]) => void;
  bumpAnnotationRevision: () => void;
  getLongPressedParagraph: () => LongPressedParagraphTarget | null;
  setLongPressedParagraph: (v: LongPressedParagraphTarget | null) => void;
  setSelectionRects: (v: SelectionRectVp[]) => void;
  setCreatingNoteTarget: (v: LongPressedParagraphTarget | null) => void;
  setEditingHighlightTarget: (v: HighlightNoteRecord | null) => void;
  setLookupResult: (v: LookupResult | null) => void;
  setMarkdownPreview: (v: string) => void;

  getSearchQuery: () => string;
  setSearchQuery: (v: string) => void;
  setSearchResults: (v: BookSearchHit[]) => void;
  setIsSearching: (v: boolean) => void;
  setHasSearched: (v: boolean) => void;

  getConflictLocator: () => Locator | null;
  setConflictLocator: (v: Locator | null) => void;
  setConflictMeta: (deviceName: string, chapterLabel: string, updatedAt: number) => void;
  getJumpBackStack: () => ReadingJumpPoint[];
  setJumpBackStack: (v: ReadingJumpPoint[]) => void;
  getAutoTurnIntervalSec: () => number;
  setAutoTurnIntervalSec: (v: number) => void;
  getAutoTurnPaused: () => boolean;
  setAutoTurnPaused: (v: boolean) => void;

  setHasUserNavigated: (v: boolean) => void;
  setScrollAnchor: (chapterIndex: number, charOffset: number) => void;
  clearOpenWatchdog: () => void;
  syncStateFromEngine: (persistProgress?: boolean, expectedSeq?: number, bumpDualColumnRev?: boolean) => void;
  reconcileReaderLayout: (forceRelayout?: boolean) => void;
  persistCurrentReaderSettings: () => void;
  showBoundaryHint: (message: string) => void;
  turnPage: (forward: boolean) => void;
  jumpToChapter: (index: number) => Promise<void>;
  hasAnyReaderOverlayOpen: () => boolean;
  onBookMetadataUpdated: (updated: Book) => void;
  onStartTts: (
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider,
  ) => void;
}

/**
 * Peripheral controller for TxtReaderView: online source switching/caching,
 * annotations/bookmarks/lookup, search, sync conflict, TTS handoff,
 * keyboard shortcuts, auto-turn timer, audit bridge, and HUD settings mutations.
 */
export class TxtReaderPeripheryController {
  private readonly host: TxtReaderPeripheryHost;
  private readonly shortcutDispatcher: ReaderShortcutDispatcher = new ReaderShortcutDispatcher();
  private autoTurnTimerId: number = -1;
  private searchSeq: number = 0;
  private lastAppliedAuditJumpSeq: number = 0;
  private lookupSourceTarget: LongPressedParagraphTarget | null = null;

  constructor(host: TxtReaderPeripheryHost) {
    this.host = host;
  }

  dispose(): void {
    this.stopAutoTurnTimer();
  }

  getBookFingerprint(): string {
    const b = this.host.getBook();
    return b.partialHash !== undefined && b.partialHash !== null && b.partialHash.length > 0
      ? b.partialHash
      : b.bookId;
  }

  resolveWebTargetLocator(remote: Locator): Locator {
    return remote;
  }

  buildCurrentSyncRecord(updatedAtOverride: number = -1): SyncRecord | null {
    const b = this.host.getBook();
    return buildReaderSyncRecord(
      b,
      b.format,
      this.host.getWebDavConfig(),
      this.host.getEngine().getCurrentLocator(),
      updatedAtOverride,
    );
  }

  buildInitialSyncRecord(): SyncRecord | null {
    const b = this.host.getBook();
    return hasBookLocalProgress(b) ? this.buildCurrentSyncRecord(b.lastReadAt) : null;
  }

  async syncInitialCloudBook(gen: number): Promise<void> {
    const coordinator = this.host.getSyncCoordinator();
    if (coordinator === null) {
      return;
    }
    const localRecord = this.buildInitialSyncRecord();
    const outcome: SyncOutcome = await coordinator.syncBook(localRecord, this.host.getBook().bookId);
    if (this.host.isDisposed() || gen !== this.host.getOpenSessionGeneration()) {
      return;
    }
    if (outcome.type === 'PROMPT_REMOTE_JUMP' && outcome.locator !== undefined && outcome.locator !== null) {
      this.host.setConflictMeta(
        outcome.deviceName ?? '其他设备',
        outcome.chapterTitle ?? `第 ${(outcome.chapterIndex ?? 0) + 1} 章`,
        outcome.remoteRecord?.updatedAt ?? Date.now(),
      );
      this.host.setConflictLocator(outcome.locator);
    } else if (
      outcome.type === 'APPLIED_REMOTE_SILENT' &&
      outcome.locator !== undefined &&
      outcome.locator !== null
    ) {
      await this.host.getEngine().goTo(this.resolveWebTargetLocator(outcome.locator));
      this.host.syncStateFromEngine(true);
    }
  }

  async acceptRemoteJump(): Promise<void> {
    const target = this.host.getConflictLocator();
    this.host.setConflictLocator(null);
    if (target !== null) {
      this.host.setHasUserNavigated(false);
      await this.host.getEngine().goTo(this.resolveWebTargetLocator(target));
      this.host.syncStateFromEngine(true);
      this.host.setScrollAnchor(
        this.host.getCurrentChapterIndex(),
        this.host.getEngine().getCurrentLocator()?.charOffset ?? 0,
      );
    }
  }

  stopAutoTurnTimer(): void {
    if (this.autoTurnTimerId >= 0) {
      clearInterval(this.autoTurnTimerId);
      this.autoTurnTimerId = -1;
    }
  }

  syncAutoTurnTimer(): void {
    this.stopAutoTurnTimer();
    const sec = this.host.getAutoTurnIntervalSec();
    if (this.host.isDisposed() || sec <= 0 || this.host.getAutoTurnPaused()) {
      return;
    }
    this.autoTurnTimerId = setInterval(() => {
      if (
        this.host.isDisposed() ||
        this.host.getAutoTurnPaused() ||
        this.host.getAutoTurnIntervalSec() <= 0 ||
        this.host.hasAnyReaderOverlayOpen()
      ) {
        return;
      }
      this.host.turnPage(true);
    }, sec * 1000);
  }

  persistAutoTurnDisabled(): void {
    this.host.setAutoTurnIntervalSec(0);
    this.host.setAutoTurnPaused(false);
    this.stopAutoTurnTimer();
    this.host.persistCurrentReaderSettings();
  }

  setAutoTurnInterval(sec: number): void {
    const safe = clampAutoTurnIntervalSec(sec);
    this.host.setAutoTurnIntervalSec(safe);
    this.host.setAutoTurnPaused(safe <= 0);
    this.syncAutoTurnTimer();
    this.host.persistCurrentReaderSettings();
  }

  async loadAnnotationsForBook(): Promise<void> {
    const coord = this.host.getPersistenceCoordinator();
    if (coord === null) {
      return;
    }
    try {
      const bookId = this.host.getBook().bookId;
      this.host.setBookmarks(await coord.loadBookmarks(bookId));
      this.host.setHighlightNotes(await coord.loadHighlights(bookId));
    } catch {
      // Ignore persistence read errors
    }
  }

  recordJumpOrigin(reason: string): void {
    const engine = this.host.getEngine();
    const s = engine.getState();
    const spreadPages = s.frameSlots.current?.pages ?? [];
    const curOffset = spreadPages.length > 0
      ? spreadPages[0].startCharOffset
      : (engine.getCurrentLocator()?.charOffset ?? 0);
    this.host.setJumpBackStack(pushJumpPoint(this.host.getJumpBackStack(), {
      chapterIndex: s.currentChapterIndex,
      chapterTitle: s.currentChapterTitle,
      charOffset: curOffset,
      progressRatio: engine.getCurrentLocator()?.progressRatio ?? 0,
      reason,
      timestampMs: Date.now(),
    }));
  }

  async popAndJumpBack(): Promise<void> {
    const popRes = popJumpPoint(this.host.getJumpBackStack());
    this.host.setJumpBackStack(popRes.remaining);
    if (popRes.point !== null) {
      await this.host.getEngine().goToChapter(popRes.point.chapterIndex, popRes.point.charOffset, null);
      this.host.syncStateFromEngine(true);
      this.host.setScrollAnchor(popRes.point.chapterIndex, popRes.point.charOffset);
    }
  }

  async toggleBookmark(): Promise<void> {
    const engine = this.host.getEngine();
    const s = engine.getState();
    const spreadPages = s.frameSlots.current?.pages ?? [];
    const firstPage = spreadPages.length > 0 ? spreadPages[0] : null;
    const lastPage = spreadPages.length > 0 ? spreadPages[spreadPages.length - 1] : null;
    const pageStart = firstPage !== null ? firstPage.startCharOffset : (engine.getCurrentLocator()?.charOffset ?? 0);
    const pageEnd = lastPage !== null ? lastPage.endCharOffset : pageStart + 200;
    const excerpt = extractSpreadBookmarkExcerpt(firstPage, '');
    const res = await toggleReaderBookmark(
      this.host.getPersistenceCoordinator(),
      this.host.getBookmarks(),
      this.host.getBook().bookId,
      this.getBookFingerprint(),
      s.currentChapterIndex,
      s.currentChapterTitle,
      pageStart,
      null,
      excerpt,
      pageStart,
      pageEnd,
      Date.now(),
    );
    this.host.setBookmarks(res.bookmarks);
    this.host.showBoundaryHint(res.added ? '已添加书签' : '已移除书签');
  }

  async selectBookmark(record: BookBookmarkRecord): Promise<void> {
    this.recordJumpOrigin('书签');
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    await this.host.getEngine().goToChapter(record.chapterIndex, record.charOffset, null);
    this.host.syncStateFromEngine(true);
    this.host.setScrollAnchor(record.chapterIndex, record.charOffset);
  }

  async deleteBookmark(record: BookBookmarkRecord): Promise<void> {
    this.host.setBookmarks(await deleteReaderBookmark(
      this.host.getPersistenceCoordinator(),
      this.host.getBookmarks(),
      this.host.getBook().bookId,
      record.id,
      Date.now(),
    ));
  }

  async selectHighlightNote(record: HighlightNoteRecord): Promise<void> {
    this.recordJumpOrigin('笔记');
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    await this.host.getEngine().goToChapter(record.chapterIndex, record.startCharOffset, null);
    this.host.syncStateFromEngine(true);
    this.host.setScrollAnchor(record.chapterIndex, record.startCharOffset);
  }

  async deleteHighlightNote(record: HighlightNoteRecord): Promise<void> {
    this.host.setHighlightNotes(await deleteReaderHighlight(
      this.host.getPersistenceCoordinator(),
      this.host.getHighlightNotes(),
      this.host.getBook().bookId,
      record.id,
      Date.now(),
    ));
    this.host.bumpAnnotationRevision();
  }

  exportAnnotationsMarkdown(): void {
    const md = formatAnnotationsMarkdown(
      this.host.getBook().title,
      this.host.getHighlightNotes(),
      this.host.getBookmarks(),
    );
    copyTextToPasteboard(md);
    this.host.setMarkdownPreview(md);
  }

  async saveNewHighlightRecord(rec: HighlightNoteRecord, hint: string): Promise<void> {
    this.host.setHighlightNotes(await saveReaderHighlight(
      this.host.getPersistenceCoordinator(),
      this.host.getHighlightNotes(),
      this.host.getBook().bookId,
      rec,
    ));
    this.host.bumpAnnotationRevision();
    this.host.showBoundaryHint(hint);
  }

  async updateExistingHighlightRecord(
    targetId: string,
    noteText: string,
    color: AnnotationColor,
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void> {
    this.host.setHighlightNotes(await updateReaderHighlight(
      this.host.getPersistenceCoordinator(),
      this.host.getHighlightNotes(),
      this.host.getBook().bookId,
      targetId,
      noteText,
      color,
      Date.now(),
      style,
      tags,
    ));
    this.host.bumpAnnotationRevision();
    this.host.showBoundaryHint('已更新笔记');
  }

  adjustSelection(startDelta: number, endDelta: number): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) {
      return;
    }
    const s = this.host.getEngine().getState();
    const updated = adjustSelectionRange(cur, s.currentChapterText, startDelta, endDelta);
    this.applyUpdatedSelection(updated);
  }

  expandSelectionSentence(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) {
      return;
    }
    const s = this.host.getEngine().getState();
    this.applyUpdatedSelection(expandSelectionToSentence(cur, s.currentChapterText));
  }

  expandSelectionParagraph(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) {
      return;
    }
    const s = this.host.getEngine().getState();
    this.applyUpdatedSelection(expandSelectionToParagraph(cur, s.currentChapterText));
  }

  canExtendSelectionNextPage(): boolean {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return false; }
    const s = this.host.getEngine().getState();
    const pages = s.frameSlots.current?.pages ?? [];
    const spreadEnd = pages.length > 0 ? pages[pages.length - 1].endCharOffset : s.currentChapterText.length;
    return spreadEnd < s.currentChapterText.length;
  }

  extendSelectionNextPage(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return; }
    const engine = this.host.getEngine();
    const s = engine.getState();
    const updated = extendSelectionToNextPage(cur, s.currentChapterText, s.frameSlots.current);
    this.applyUpdatedSelection(updated);
    void engine.nextPage().then(() => {
      this.host.syncStateFromEngine(false);
      this.applyUpdatedSelection(updated);
    });
  }

  private applyUpdatedSelection(updated: LongPressedParagraphTarget): void {
    this.host.setLongPressedParagraph(updated);
    const s = this.host.getEngine().getState();
    const widthVp = this.host.getReaderAreaWidthVp() > 0
      ? this.host.getReaderAreaWidthVp()
      : this.host.getWindowWidthVp();
    this.host.setSelectionRects(computeSelectionRectsOnSpread(
      s.frameSlots.current,
      s.typography,
      widthVp,
      updated.startCharOffset,
      updated.endCharOffset,
    ));
  }

  async pickHighlightColor(
    target: LongPressedParagraphTarget,
    color: AnnotationColor,
    style: HighlightStyle = 'marker',
  ): Promise<void> {
    this.host.setLongPressedParagraph(null);
    this.host.setSelectionRects([]);
    const chapterText = this.host.getEngine().getState().currentChapterText;
    const ctx = extractHighlightContext(chapterText, target.startCharOffset, target.endCharOffset);
    const rec = buildTxtHighlightRecord(
      this.host.getBook().bookId,
      this.getBookFingerprint(),
      target,
      '',
      color,
      Date.now(),
      style,
      [],
      ctx.prefix,
      ctx.suffix,
    );
    await this.saveNewHighlightRecord(rec, '已添加划线');
  }

  async confirmCreatingNote(
    target: LongPressedParagraphTarget,
    noteText: string,
    color: AnnotationColor,
    style: HighlightStyle = 'marker',
    tags: string[] = [],
  ): Promise<void> {
    this.host.setCreatingNoteTarget(null);
    const chapterText = this.host.getEngine().getState().currentChapterText;
    const ctx = extractHighlightContext(chapterText, target.startCharOffset, target.endCharOffset);
    const rec = buildTxtHighlightRecord(
      this.host.getBook().bookId,
      this.getBookFingerprint(),
      target,
      noteText,
      color,
      Date.now(),
      style,
      tags,
      ctx.prefix,
      ctx.suffix,
    );
    await this.saveNewHighlightRecord(rec, '已保存想法');
  }

  async startLookup(target: LongPressedParagraphTarget): Promise<void> {
    this.host.setLongPressedParagraph(null);
    this.host.setSelectionRects([]);
    const svc = new ReaderLookupService();
    this.host.setLookupResult(await svc.lookup(target.quoteText));
    this.lookupSourceTarget = target;
  }

  async saveLookupToNote(res: LookupResult): Promise<void> {
    const target = this.lookupSourceTarget;
    this.host.setLookupResult(null);
    this.lookupSourceTarget = null;
    if (target === null) {
      return;
    }
    const rec = buildTxtHighlightRecord(
      this.host.getBook().bookId,
      this.getBookFingerprint(),
      target,
      `${res.normalizedQuery}：${res.summary}`,
      'blue',
      Date.now(),
    );
    await this.saveNewHighlightRecord(rec, '已记入笔记');
  }

  dismissLookup(): void {
    this.host.setLookupResult(null);
    this.lookupSourceTarget = null;
  }

  onSearchQueryChange(q: string): void {
    this.host.setSearchQuery(q);
    if (q.trim().length === 0) {
      this.searchSeq += 1;
      this.host.setSearchResults([]);
      this.host.setIsSearching(false);
      this.host.setHasSearched(false);
    }
  }

  async executeSearch(q: string): Promise<void> {
    this.searchSeq += 1;
    const mySeq = this.searchSeq;
    if (q.trim().length === 0) {
      this.host.setSearchResults([]);
      this.host.setIsSearching(false);
      this.host.setHasSearched(false);
      return;
    }
    this.host.setIsSearching(true);
    this.host.setHasSearched(true);
    const hits = await this.host.getEngine().searchInBook(q, 500, (): boolean => this.searchSeq !== mySeq);
    if (this.searchSeq === mySeq) {
      this.host.setSearchResults(hits);
      this.host.setIsSearching(false);
    }
  }

  async selectSearchHit(hit: BookSearchHit): Promise<void> {
    this.recordJumpOrigin('搜索');
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    await this.host.getEngine().goToChapter(hit.chapterIndex, hit.charOffset, null);
    this.host.syncStateFromEngine(true);
    this.host.setScrollAnchor(hit.chapterIndex, hit.charOffset);
    this.host.clearOpenWatchdog();
  }

  selectCharset(nextCharset: string | null): void {
    const b = this.host.getBook();
    if (b.format !== 'TXT') {
      return;
    }
    this.host.setSelectedCharsetOverride(nextCharset ?? '');
    this.host.getEngine().reloadWithCharset(nextCharset).then(() => {
      this.host.syncStateFromEngine(false);
      const updated = buildBookWithCharsetOverride(
        b,
        nextCharset,
        this.host.getChapters().length,
        this.host.getEngine().getCurrentLocator(),
      );
      this.host.onBookMetadataUpdated(updated);
      this.host.getPersistenceCoordinator()?.upsertBook(updated, false).catch(() => {});
    }).catch(() => {});
  }

  selectThemeWire(wire: string): void {
    const nextTheme: ReaderThemeMode = sanitizeThemeWire(wire);
    const nextPal = resolveTxtThemePalette(nextTheme, this.host.getEffectiveCustomThemes());
    if (!isPaletteDark(nextPal)) {
      this.host.setLastDayTheme(nextTheme);
    }
    this.host.setThemeMode(nextTheme);
    applySystemBarTheme(isPaletteDark(nextPal));
    this.host.persistCurrentReaderSettings();
  }

  toggleDayNight(): void {
    const effectiveThemes = this.host.getEffectiveCustomThemes();
    const curMode = this.host.getThemeMode();
    const curPal = resolveTxtThemePalette(curMode, effectiveThemes);
    const lastDay = this.host.getLastDayTheme();
    const nextTheme: ReaderThemeMode = isPaletteDark(curPal)
      ? (lastDay !== 'dark' ? lastDay : 'sepia')
      : 'dark';
    if (!isPaletteDark(curPal)) {
      this.host.setLastDayTheme(curMode);
    }
    const nextPal = resolveTxtThemePalette(nextTheme, effectiveThemes);
    this.host.setThemeMode(nextTheme);
    applySystemBarTheme(isPaletteDark(nextPal));
    this.host.persistCurrentReaderSettings();
  }

  onBrightnessChange(val: number): void {
    const clamped = Math.max(0.1, Math.min(1.0, val));
    this.host.setWindowBrightness(clamped);
    applyWindowBrightness(clamped);
  }

  onFontSizeChange(sizePx: number): void {
    this.host.setFontSizeVp(Math.max(12, Math.min(36, sizePx)));
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onHorizontalMarginChange(marginDp: number): void {
    this.host.setHorizontalMarginVp(Math.max(12, Math.min(40, marginDp)));
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onLineHeightChange(lh: number): void {
    this.host.setLineHeightMultiplier(Math.max(1.3, Math.min(2.2, lh)));
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onParagraphSpacingChange(em: number): void {
    const clamped = Math.max(0.2, Math.min(1.2, em));
    this.host.setParagraphSpacingEm(clamped);
    this.host.setParagraphSpacingVp(Math.max(6, Math.round(this.host.getFontSizeVp() * clamped)));
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onFirstLineIndentChange(enabled: boolean): void {
    this.host.setFirstLineIndent(enabled);
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onFontFamilyChange(wire: string): void {
    this.host.setFontFamily(sanitizeFontFamilyWire(wire));
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onSelectColumnCount(cols: number): void {
    const nextMode: ReaderDualColumnMode = cols === 2 ? 'double' : (cols === 1 ? 'single' : 'auto');
    this.host.setDualColumnMode(nextMode);
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  onSelectPageTurnOption(wire: string): void {
    const mode: ReaderPageTurnMode =
      wire === 'simulation' ? 'simulation' : (wire === 'scroll' ? 'scroll' : (wire === 'none' ? 'none' : 'slide'));
    this.host.setPageTurnMode(mode);
    this.host.persistCurrentReaderSettings();
    this.host.reconcileReaderLayout(true);
  }

  dismissConflict(): void { this.host.setConflictLocator(null); }
  dismissSourceSwitcher(): void { this.host.setShowSourceSwitcher(false); }
  dismissCacheDrawer(): void { this.host.setShowOnlineCacheDrawer(false); }
  openOnlineCacheDrawer(): void { this.host.setShowHud(false); this.host.setActiveSheet('NONE'); this.host.setShowOnlineCacheDrawer(true); }
  toggleAutoTurnPause(): void { this.host.setAutoTurnPaused(!this.host.getAutoTurnPaused()); this.syncAutoTurnTimer(); }
  dismissJumpBack(): void { this.host.setJumpBackStack([]); }
  dismissLongPress(): void { this.host.setLongPressedParagraph(null); this.host.setSelectionRects([]); }
  startWriteNote(target: LongPressedParagraphTarget): void {
    this.host.setCreatingNoteTarget(target);
    this.host.setLongPressedParagraph(null);
    this.host.setSelectionRects([]);
  }
  dismissCreatingNote(): void { this.host.setCreatingNoteTarget(null); }
  editHighlightNote(rec: HighlightNoteRecord): void { this.host.setEditingHighlightTarget(rec); }
  dismissEditingHighlight(): void { this.host.setEditingHighlightTarget(null); }
  dismissMarkdownPreview(): void { this.host.setMarkdownPreview(''); }

  handleOverlayDismiss(): boolean {
    if (this.host.getLookupResult() !== null) { this.dismissLookup(); return true; }
    if (this.host.getShowTrialShelfDialog()) { this.host.setShowTrialShelfDialog(false); return true; }
    if (this.host.getMarkdownPreview().length > 0) { this.host.setMarkdownPreview(''); return true; }
    if (this.host.getEditingHighlightTarget() !== null) { this.host.setEditingHighlightTarget(null); return true; }
    if (this.host.getCreatingNoteTarget() !== null) { this.host.setCreatingNoteTarget(null); return true; }
    if (this.host.getLongPressedParagraph() !== null) { this.dismissLongPress(); return true; }
    if (this.host.getShowOnlineCacheDrawer()) { this.host.setShowOnlineCacheDrawer(false); return true; }
    if (this.host.getShowSourceSwitcher()) { this.host.setShowSourceSwitcher(false); return true; }
    if (this.host.getActiveSheet() !== 'NONE') { this.host.setActiveSheet('NONE'); return true; }
    if (this.host.getShowHud()) { this.host.setShowHud(false); return true; }
    return false;
  }

  async retryOnlineError(): Promise<void> {
    this.host.setChapterLoadError('');
    await this.host.getEngine().goToChapter(this.host.getCurrentChapterIndex(), 0, null);
    this.host.syncStateFromEngine(false);
    this.host.reconcileReaderLayout(true);
  }

  async openCurrentBook(): Promise<void> {
    const gen = this.host.bumpOpenSessionGeneration();
    const book = this.host.getBook();
    this.host.setActiveBookId(book.bookId);
    this.host.setChapterLoadError('');
    this.host.setIsBookContentLoading(true);
    this.host.startOpenWatchdog(gen);
    try {
      const engine = this.host.getEngine();
      if (book.format === 'WEB') {
        this.host.setErrorMessage('当前版本仅支持本地书籍阅读');
      } else if (book.localPath && book.localPath.length > 0) {
        engine.setChapterRules(resolveEffectiveTxtChapterRules(book));
        await engine.open(book, book.currentLocator ?? null);
      } else {
        engine.setChapterRules(resolveEffectiveTxtChapterRules(book));
        await engine.openWithRawText(book, this.host.getFallbackSampleText(), book.currentLocator ?? null);
      }
      if (this.host.isDisposed() || gen !== this.host.getOpenSessionGeneration()) { return; }
      this.host.syncStateFromEngine(false);
      this.host.reconcileReaderLayout(true);
      this.loadAnnotationsForBook();
    } catch (err) {
      if (!this.host.isDisposed() && gen === this.host.getOpenSessionGeneration()) {
        const msg = err instanceof Error ? err.message : '';
        if (book.format === 'WEB') {
          this.host.setChapterLoadError(msg.length > 0 ? `加载失败：${msg}` : '章节加载失败，请重试');
        } else {
          this.host.setErrorMessage(msg.length > 0 ? `加载失败：${msg}` : '章节排版失败，请重试或返回书架');
        }
      }
    } finally {
      this.host.clearOpenWatchdog();
      if (!this.host.isDisposed() && gen === this.host.getOpenSessionGeneration()) {
        this.host.setIsBookContentLoading(false);
      }
    }
    await this.syncInitialCloudBook(gen);
    this.host.setInitialSyncDone(true);
  }

  async jumpToChapter(index: number, charOffset: number = 0): Promise<void> {
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    this.host.setShowSourceSwitcher(false);
    this.host.setHasUserNavigated(true);
    const chapters = this.host.getChapters();
    const safeIdx = chapters.length > 0 ? Math.max(0, Math.min(index, chapters.length - 1)) : Math.max(0, index);
    const targetTitle = safeIdx < chapters.length ? chapters[safeIdx].title : '';
    const coord = this.host.getChapterSwitchCoord();
    const seq = coord.beginChapterSwitch(safeIdx, targetTitle);
    this.host.setChapterLoadError('');
    this.host.setPrefetchedNextChapter(-1, '', '');
    this.host.setCurrentChapterIndex(safeIdx);
    if (targetTitle.length > 0) { this.host.setChapterTitle(targetTitle); }

    try {
      const engine = this.host.getEngine();
      await engine.goToChapter(safeIdx, charOffset, null);
      if (this.host.isDisposed() || seq !== coord.chapterLoadSeq) { return; }
      this.host.syncStateFromEngine(true, seq);
      if (engine.getState().currentChapterText.trim().length > 0) {
        this.host.setChapterLoadError('');
        this.host.setBoundaryNotice('');
      }
      this.host.setScrollAnchor(this.host.getCurrentChapterIndex(), charOffset);
      this.host.scheduleProgressUpload();
    } catch {
      const curState = this.host.getEngine().getState();
      const alreadyLoadedTarget = curState.currentChapterIndex === safeIdx && curState.currentChapterText.trim().length > 0;
      if (!this.host.isDisposed() && seq === coord.chapterLoadSeq && !alreadyLoadedTarget) {
        this.host.showBoundaryHint('章节加载失败，请重试');
      }
    } finally {
      if (!this.host.isDisposed() && seq === coord.chapterLoadSeq) {
        this.host.setIsSwitchingChapter(false);
      }
    }
  }

  async importCustomFont(): Promise<void> {
    this.host.ensureFontManagerLoaded();
    const mgr = this.host.getFontManager();
    const ctx = this.host.getHostContext();
    if (mgr === null || ctx === null) {
      return;
    }
    const imported = await mgr.pickAndImportFont(ctx);
    this.host.setCustomFonts(await mgr.listFonts());
    if (imported !== null) {
      this.host.setFontFamily(`custom:${imported.fontId}`);
      this.host.persistCurrentReaderSettings();
      this.host.reconcileReaderLayout(true);
      this.host.showBoundaryHint(`已导入字体：${imported.displayName}`);
    } else {
      this.host.showBoundaryHint('仅支持有效的 .ttf / .otf 字体文件');
    }
  }

  async deleteCustomFont(fontId: string): Promise<void> {
    const mgr = this.host.getFontManager();
    if (mgr === null) {
      return;
    }
    await mgr.deleteFont(fontId);
    this.host.setCustomFonts(await mgr.listFonts());
    if (this.host.getFontFamily() === `custom:${fontId}`) {
      this.host.setFontFamily('system');
      this.host.persistCurrentReaderSettings();
      this.host.reconcileReaderLayout(true);
    }
  }

  openSourceSwitcherWithSearch(): void {}
  async refreshSwitchCandidates(): Promise<void> {}
  async startRangeCache(_count: number, _explicitStartIndex?: number): Promise<void> {}
  async reloadCurrentChapter(): Promise<void> {}
  async clearChapterCache(): Promise<void> {}
  prefetchNextChapterForWindow(_baseChapterIndex: number): void {}

  triggerStartTts(): void {
    const engine = this.host.getEngine();
    const s = engine.getState();
    const loc = engine.getCurrentLocator();
    this.host.onStartTts(
      s.currentChapterIndex,
      s.currentChapterTitle,
      s.currentChapterText,
      loc?.charOffset ?? 0,
      new TxtEngineTtsChapterProvider(engine),
    );
  }

  handleKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    let ctrlPressed = false;
    try {
      if (event.getModifierKeyState !== undefined) {
        ctrlPressed = event.getModifierKeyState(['Ctrl']);
      }
    } catch {
      ctrlPressed = false;
    }
    const action = this.shortcutDispatcher.resolve(event.keyCode, ctrlPressed, false);
    if (action === 'NEXT_PAGE') {
      this.host.turnPage(true);
    } else if (action === 'PREV_PAGE') {
      this.host.turnPage(false);
    } else if (action === 'ZOOM_OR_FONT_INCREASE') {
      this.host.setFontSizeVp(Math.min(36, this.host.getFontSizeVp() + 2));
      this.host.persistCurrentReaderSettings();
      this.host.reconcileReaderLayout(true);
    } else if (action === 'ZOOM_OR_FONT_DECREASE') {
      this.host.setFontSizeVp(Math.max(12, this.host.getFontSizeVp() - 2));
      this.host.persistCurrentReaderSettings();
      this.host.reconcileReaderLayout(true);
    } else if (action === 'ZOOM_OR_FONT_RESET') {
      this.host.setFontSizeVp(18);
      this.host.persistCurrentReaderSettings();
      this.host.reconcileReaderLayout(true);
    } else if (action === 'TOGGLE_TTS') {
      this.triggerStartTts();
    } else if (action === 'ESCAPE') {
      if (this.host.getShowSourceSwitcher()) {
        this.host.setShowSourceSwitcher(false);
      } else if (this.host.getActiveSheet() !== 'NONE') {
        this.host.setActiveSheet('NONE');
      } else if (this.host.getShowHud()) {
        this.host.setShowHud(false);
      }
    }
  }

  onAuditJumpSeqChanged(): void {
    if (this.host.isDisposed() || !isAppDebugBuild()) {
      return;
    }
    const req = OmniAuditBridge.getLatestJump();
    if (req === null || req.seq === this.lastAppliedAuditJumpSeq) {
      return;
    }
    this.lastAppliedAuditJumpSeq = req.seq;
    this.host.setShowHud(false);
    this.host.setActiveSheet('NONE');
    this.host.setShowSourceSwitcher(false);
    this.host.setLongPressedParagraph(null);
    if (req.columnCount === 1) {
      this.host.setDualColumnMode('single');
    } else if (req.columnCount === 2) {
      this.host.setDualColumnMode('double');
    }
    if (req.mode === 'simulation' || req.mode === 'slide' || req.mode === 'none' || req.mode === 'scroll') {
      this.host.setPageTurnMode(req.mode);
    }
    if (req.theme === 'light' || req.theme === 'sepia' || req.theme === 'green' || req.theme === 'dark') {
      this.host.setThemeMode(req.theme);
    }
    this.host.reconcileReaderLayout(true);
    if (req.chapter >= 0 || req.charOffset >= 0) {
      const ch = req.chapter >= 0 ? req.chapter : this.host.getEngine().getState().currentChapterIndex;
      const off = req.charOffset >= 0 ? req.charOffset : 0;
      void this.host.getEngine().goToChapter(ch, off, null).then(() => {
        this.host.syncStateFromEngine(false);
        this.publishAuditMeta();
      });
    } else {
      this.publishAuditMeta();
    }
    OmniAuditBridge.consumePendingJump(req.seq);
  }

  publishAuditMeta(): void {
    const engine = this.host.getEngine();
    const s = engine.getState();
    const loc = engine.getCurrentLocator();
    publishReaderAuditMeta(
      s.pages.length > 0 && !s.isLoading,
      this.host.getBook().title,
      s.currentChapterIndex,
      s.currentPageIndex,
      s.pages.length,
      loc?.charOffset ?? 0,
      this.host.getLayoutSpec(),
      this.host.getPageTurnMode(),
      this.host.getThemeMode(),
      this.host.getTopSafeAreaVp(),
      this.host.getBottomSafeAreaVp(),
      0,
      0,
    );
  }
}
