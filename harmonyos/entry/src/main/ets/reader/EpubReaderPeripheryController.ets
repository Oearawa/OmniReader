import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import {
  AnnotationColor,
  AppStatePersistenceCoordinator,
  Book,
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  EpubFootnoteEntry,
  FeatureModuleConfig,
  HighlightNoteRecord,
  HighlightRecord,
  HighlightStyle,
  Locator,
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  ReaderSettings,
  ReadingJumpPoint,
  SyncRecord,
  clampAutoTurnIntervalSec,
  findFootnoteReferenceInText,
  formatAnnotationsMarkdown,
  popJumpPoint,
  pushJumpPoint,
  resolveActiveCustomTheme,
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
  EpubFlowMode,
  EpubReaderEngine,
  EpubTheme,
  EpubTocItem,
  TxtReaderEngine,
  extractEpubStructuredTextWithAnchors,
  resolveEpubAnchorOffset,
} from 'engine_reader';
import { applyWindowBrightness } from '../common/WindowSystemBarHelper';
import { TtsChapterProvider } from '../tts/TtsPlaybackEngine';
import { ReaderShortcutDispatcher } from '../workspace/ReaderShortcutDispatcher';
import {
  EpubExtractedTtsChapterProvider,
  findExtractedFileCaseInsensitive,
  loadEpubChapterFootnotes,
} from './EpubPurifiedHelper';
import { TxtEngineTtsChapterProvider } from './TxtReaderAdapters';
import { EpubReaderController } from './EpubReaderController';
import { buildEpubHighlightRecord } from './EpubReaderHelpers';
import { HarmonyCustomFontManager } from './HarmonyCustomFontManager';
import { HarmonyDualColumnHostHandle } from './HarmonyDualColumnPageHost';
import { HarmonyScrollListHandle } from './HarmonyScrollListReader';
import { isVolumeKeyAppForeground } from './HarmonyVolumeKeyController';
import { OmniAuditBridge, isAppDebugBuild } from './OmniAuditBridge';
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
import { ReaderLayoutSpec } from './ReaderKitConfigMapper';
import { LookupResult, ReaderLookupService } from './ReaderLookupService';
import { ReaderHudSheet } from './WeReadReaderHud';

export interface EpubReaderPeripheryHost {
  getBook: () => Book;
  getInitialReaderSettings: () => ReaderSettings;
  getFeatureModules: () => FeatureModuleConfig;
  getEngine: () => EpubReaderEngine;
  getPurifiedEngine: () => TxtReaderEngine;
  getController: () => EpubReaderController;
  getPersistenceCoordinator: () => AppStatePersistenceCoordinator | null;
  getWebDavConfig: () => WebDavConfig | null;
  getSyncCoordinator: () => SyncCoordinator | null;
  getDualColumnHandle: () => HarmonyDualColumnHostHandle;
  getScrollListHandle: () => HarmonyScrollListHandle;
  getFontManager: () => HarmonyCustomFontManager | null;
  ensureFontManagerLoaded: () => void;
  getHostContext: () => common.UIAbilityContext | null;
  isDisposed: () => boolean;
  isPurifiedMode: () => boolean;
  isPurifiedReady: () => boolean;
  getExtractedDir: () => string;

  getTheme: () => EpubTheme;
  setTheme: (v: EpubTheme) => void;
  getThemeWire: () => string;
  setThemeWire: (v: string) => void;
  getLastDayTheme: () => string;
  setLastDayTheme: (v: string) => void;
  isCurrentThemeDark: () => boolean;
  getEffectiveCustomThemes: () => CustomThemeRecord[];
  getFontSizePx: () => number;
  setFontSizePx: (v: number) => void;
  getMarginPx: () => number;
  setMarginPx: (v: number) => void;
  getLineHeight: () => number;
  setLineHeight: (v: number) => void;
  getParagraphSpacingEm: () => number;
  setParagraphSpacingEm: (v: number) => void;
  setFirstLineIndent: (v: boolean) => void;
  getFontFamily: () => string;
  setFontFamily: (v: string) => void;
  getCustomFonts: () => CustomFontRecord[];
  setCustomFonts: (v: CustomFontRecord[]) => void;
  getPageTurnMode: () => ReaderPageTurnMode;
  setPageTurnMode: (v: ReaderPageTurnMode) => void;
  setFlowMode: (v: EpubFlowMode) => void;
  setCurrentDualColumnMode: (v: ReaderDualColumnMode) => void;
  setWindowBrightness: (v: number) => void;
  getLayoutSpec: () => ReaderLayoutSpec;
  getTopSafeAreaVp: () => number;
  getBottomSafeAreaVp: () => number;
  getLeftSafeAreaVp: () => number;
  getRightSafeAreaVp: () => number;
  getReaderAreaWidthVp: () => number;
  getWindowWidthVp: () => number;

  getTocItems: () => EpubTocItem[];
  getCurrentSpineIndex: () => number;
  getChapterTitle: () => string;
  getBookFraction: () => number;
  getCurrentCfi: () => string;
  setSettledInitialCfi: (v: string) => void;
  setOpenedSpineIndexSnapshot: (v: number) => void;
  getShowHud: () => boolean;
  setShowHud: (v: boolean) => void;
  getActiveSheet: () => ReaderHudSheet;
  setActiveSheet: (v: ReaderHudSheet) => void;

  getBookmarks: () => BookBookmarkRecord[];
  setBookmarks: (v: BookBookmarkRecord[]) => void;
  getHighlightNotes: () => HighlightNoteRecord[];
  setHighlightNotes: (v: HighlightNoteRecord[]) => void;
  bumpAnnotationRevision: () => void;
  getLongPressedParagraph: () => LongPressedParagraphTarget | null;
  setLongPressedParagraph: (v: LongPressedParagraphTarget | null) => void;
  setSelectionRects: (v: SelectionRectVp[]) => void;
  getActiveFootnoteForSelection: () => EpubFootnoteEntry | null;
  setActiveFootnoteForSelection: (v: EpubFootnoteEntry | null) => void;
  getActiveFootnotePopup: () => EpubFootnoteEntry | null;
  setActiveFootnotePopup: (v: EpubFootnoteEntry | null) => void;
  getCreatingNoteTarget: () => LongPressedParagraphTarget | null;
  setCreatingNoteTarget: (v: LongPressedParagraphTarget | null) => void;
  getEditingHighlightTarget: () => HighlightNoteRecord | null;
  setEditingHighlightTarget: (v: HighlightNoteRecord | null) => void;
  getLookupResult: () => LookupResult | null;
  setLookupResult: (v: LookupResult | null) => void;
  getLightboxImageRelPath: () => string;
  setLightboxImage: (relPath: string, altText: string) => void;
  getMarkdownPreview: () => string;
  setMarkdownPreview: (v: string) => void;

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
  clearEpubOpenWatchdog: () => void;
  resolveActiveLocator: () => Locator | null;
  applyCurrentConfig: (persistSettings?: boolean, explicitDualColumnMode?: ReaderDualColumnMode | null) => void;
  reconcileReaderLayout: (forceRelayout?: boolean) => void;
  syncPurifiedStateFromEngine: (persistProgress?: boolean, bumpDualColumnRev?: boolean) => void;
  syncUiFromEngine: (persistProgress?: boolean) => void;
  scheduleProgressUpload: () => void;
  showBoundaryHint: (message: string) => void;
  hasAnyReaderOverlayOpen: () => boolean;
  onStartTts: (
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider,
  ) => void;
}

/**
 * Peripheral controller for EpubReaderView: annotations, footnotes, bookmarks,
 * word lookup, search, sync conflict, auto-turn timer, typography/theme HUD actions,
 * TTS handoff, keyboard shortcuts, and audit bridge.
 */
export class EpubReaderPeripheryController {
  private readonly host: EpubReaderPeripheryHost;
  private readonly shortcutDispatcher: ReaderShortcutDispatcher = new ReaderShortcutDispatcher();
  private autoTurnTimerId: number = -1;
  private searchSeq: number = 0;
  private lastAppliedAuditJumpSeq: number = -1;
  private lookupSourceTarget: LongPressedParagraphTarget | null = null;
  private currentChapterFootnotes: EpubFootnoteEntry[] = [];
  private footnotesChapterIndex: number = -1;

  constructor(host: EpubReaderPeripheryHost) {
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

  resolveFootnoteForSelection(quoteText: string): EpubFootnoteEntry | null {
    const ch = this.host.getCurrentSpineIndex();
    if (this.footnotesChapterIndex !== ch) {
      const pkg = this.host.getEngine().getState().epubPackage;
      this.currentChapterFootnotes = loadEpubChapterFootnotes(this.host.getExtractedDir(), pkg, ch);
      this.footnotesChapterIndex = ch;
    }
    return findFootnoteReferenceInText(quoteText, this.currentChapterFootnotes);
  }

  async loadAnnotationsForBook(): Promise<void> {
    const ctrl = this.host.getController();
    const gen = ctrl.currentGeneration();
    try {
      const outcome = await ctrl.loadAnnotations(
        this.host.getPersistenceCoordinator(),
        this.host.getBook().bookId,
        gen,
      );
      if (!outcome.accepted) {
        return;
      }
      this.host.setBookmarks(outcome.bookmarks);
      this.host.setHighlightNotes(outcome.highlightNotes);
      if (outcome.legacyHighlights.length > 0) {
        this.host.getEngine().restoreHighlights(outcome.legacyHighlights);
      }
    } catch {
      // Ignore persistence read errors
    }
  }

  buildCurrentSyncRecord(updatedAtOverride: number = -1): SyncRecord | null {
    const book = this.host.getBook();
    return buildReaderSyncRecord(
      book,
      book.format,
      this.host.getWebDavConfig(),
      this.host.resolveActiveLocator(),
      updatedAtOverride,
      this.host.getEngine().getState().highlights,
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
    const localRec = this.buildInitialSyncRecord();
    const outcome: SyncOutcome = await coordinator.syncBook(localRec, this.host.getBook().bookId);
    if (!this.host.getController().isSessionValid(gen)) {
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
      this.host.setSettledInitialCfi(outcome.locator.epubCfi ?? '');
      await this.host.getEngine().goTo(outcome.locator);
      if (this.host.isPurifiedReady()) {
        await this.host.getPurifiedEngine().goTo(outcome.locator);
        this.host.syncPurifiedStateFromEngine(true);
        this.host.setOpenedSpineIndexSnapshot(this.host.getCurrentSpineIndex());
        this.host.reconcileReaderLayout(true);
      }
      this.host.syncUiFromEngine(true);
    }
  }

  async acceptRemoteJump(): Promise<void> {
    const target = this.host.getConflictLocator();
    this.host.setConflictLocator(null);
    if (target !== null) {
      this.host.setSettledInitialCfi(target.epubCfi ?? '');
      this.host.setHasUserNavigated(false);
      await this.host.getEngine().goTo(target);
      if (this.host.isPurifiedReady()) {
        await this.host.getPurifiedEngine().goTo(target);
        this.host.syncPurifiedStateFromEngine(true);
      }
      this.host.syncUiFromEngine(true);
    }
  }

  dismissConflict(): void {
    this.host.setConflictLocator(null);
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
      if (this.host.isDisposed() || this.host.getAutoTurnPaused() || !isVolumeKeyAppForeground() || this.host.hasAnyReaderOverlayOpen()) {
        return;
      }
      if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
        this.host.getPurifiedEngine().nextPage().then((moved: boolean) => {
          if (this.host.isDisposed()) { return; }
          if (!moved) {
            this.host.setAutoTurnPaused(true);
            this.stopAutoTurnTimer();
            this.host.showBoundaryHint('已是最后一页，自动翻页已停止');
            return;
          }
          this.host.syncPurifiedStateFromEngine(false);
        }).catch(() => {});
      } else {
        const moved = this.host.getEngine().nextPage();
        if (!moved) {
          this.host.setAutoTurnPaused(true);
          this.stopAutoTurnTimer();
          this.host.showBoundaryHint('已是最后一页，自动翻页已停止');
          return;
        }
        this.host.syncUiFromEngine(false);
      }
    }, sec * 1000);
  }

  toggleAutoTurnPause(): void {
    this.host.setAutoTurnPaused(!this.host.getAutoTurnPaused());
    this.syncAutoTurnTimer();
  }

  persistAutoTurnDisabled(): void {
    this.host.setAutoTurnIntervalSec(0);
    this.host.setAutoTurnPaused(true);
    this.stopAutoTurnTimer();
    this.host.applyCurrentConfig(true);
  }

  setAutoTurnInterval(sec: number): void {
    const safe = clampAutoTurnIntervalSec(sec);
    this.host.setAutoTurnIntervalSec(safe);
    this.host.setAutoTurnPaused(safe <= 0);
    this.syncAutoTurnTimer();
    this.host.applyCurrentConfig(true);
  }

  recordJumpOrigin(reason: string): void {
    const pEngine = this.host.getPurifiedEngine();
    const pState = pEngine.getState();
    const isPurified = this.host.isPurifiedMode();
    const spreadPages = isPurified ? (pState.frameSlots.current?.pages ?? []) : [];
    const curOffset = spreadPages.length > 0
      ? spreadPages[0].startCharOffset
      : (isPurified ? (pEngine.getCurrentLocator()?.charOffset ?? 0) : 0);
    this.host.setJumpBackStack(pushJumpPoint(this.host.getJumpBackStack(), {
      chapterIndex: this.host.getCurrentSpineIndex(),
      chapterTitle: this.host.getChapterTitle(),
      charOffset: curOffset,
      progressRatio: isPurified ? (pEngine.getCurrentLocator()?.progressRatio ?? 0) : this.host.getBookFraction(),
      reason,
      timestampMs: Date.now(),
    }));
  }

  async popAndJumpBack(): Promise<void> {
    const popRes = popJumpPoint(this.host.getJumpBackStack());
    this.host.setJumpBackStack(popRes.remaining);
    if (popRes.point !== null) {
      if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
        await this.host.getPurifiedEngine().goToChapter(popRes.point.chapterIndex, popRes.point.charOffset, null);
        this.host.syncPurifiedStateFromEngine(true);
        this.host.setScrollAnchor(popRes.point.chapterIndex, popRes.point.charOffset);
      } else {
        this.host.getEngine().goToSpine(popRes.point.chapterIndex);
        this.host.syncUiFromEngine(true);
      }
    }
  }

  dismissJumpBack(): void {
    this.host.setJumpBackStack([]);
  }

  selectThemeWire(wire: string): void {
    const safeWire = sanitizeThemeWire(wire);
    const matched = resolveActiveCustomTheme(safeWire, this.host.getEffectiveCustomThemes());
    this.host.setThemeWire(safeWire);
    if (matched !== null) {
      this.host.setTheme(matched.isDark ? 'dark' : 'sepia');
      if (!matched.isDark) { this.host.setLastDayTheme(safeWire); }
    } else {
      const nextTheme: EpubTheme =
        safeWire === 'light' ? 'light' : (safeWire === 'green' ? 'green' : (safeWire === 'dark' ? 'dark' : 'sepia'));
      this.host.setTheme(nextTheme);
      if (nextTheme !== 'dark') { this.host.setLastDayTheme(nextTheme); }
    }
    this.host.applyCurrentConfig();
  }

  toggleDayNight(): void {
    const curDark = this.host.isCurrentThemeDark();
    const lastDay = this.host.getLastDayTheme();
    const nextWire = curDark ? (lastDay !== 'dark' ? lastDay : 'sepia') : 'dark';
    if (!curDark) { this.host.setLastDayTheme(this.host.getThemeWire()); }
    this.host.setThemeWire(nextWire);
    const matched = resolveActiveCustomTheme(nextWire, this.host.getEffectiveCustomThemes());
    if (matched !== null) {
      this.host.setTheme(matched.isDark ? 'dark' : 'sepia');
    } else {
      this.host.setTheme(nextWire === 'light' ? 'light' : (nextWire === 'green' ? 'green' : (nextWire === 'dark' ? 'dark' : 'sepia')));
    }
    this.host.applyCurrentConfig();
  }

  onBrightnessChange(val: number): void {
    const clamped = Math.max(0.1, Math.min(1.0, val));
    this.host.setWindowBrightness(clamped);
    applyWindowBrightness(clamped);
  }

  onFontSizeChange(sizePx: number): void { this.host.setFontSizePx(Math.max(12, Math.min(36, sizePx))); this.host.applyCurrentConfig(); }
  onHorizontalMarginChange(marginDp: number): void { this.host.setMarginPx(Math.max(12, Math.min(40, marginDp))); this.host.applyCurrentConfig(); }
  onLineHeightChange(lh: number): void { this.host.setLineHeight(Math.max(1.2, Math.min(2.4, lh))); this.host.applyCurrentConfig(); }
  onParagraphSpacingChange(spacingEm: number): void { this.host.setParagraphSpacingEm(Math.max(0.2, Math.min(1.2, spacingEm))); this.host.applyCurrentConfig(); }
  onFirstLineIndentChange(enabled: boolean): void { this.host.setFirstLineIndent(enabled); this.host.applyCurrentConfig(); }
  onFontFamilyChange(wire: string): void { this.host.setFontFamily(sanitizeFontFamilyWire(wire)); this.host.applyCurrentConfig(); }

  onSelectColumnCount(cols: number): void {
    const nextMode: 'auto' | 'single' | 'double' = cols === 2 ? 'double' : (cols === 1 ? 'single' : 'auto');
    this.host.applyCurrentConfig(true, nextMode);
  }

  onSelectPageTurnOption(wire: string): void {
    const nextMode: ReaderPageTurnMode =
      wire === 'simulation' ? 'simulation' : (wire === 'scroll' ? 'scroll' : (wire === 'none' ? 'none' : 'slide'));
    this.host.setPageTurnMode(nextMode);
    this.host.setFlowMode(nextMode === 'scroll' ? 'scrolled' : 'paginated');
    this.host.applyCurrentConfig();
  }

  async importCustomFont(): Promise<void> {
    this.host.ensureFontManagerLoaded();
    const mgr = this.host.getFontManager();
    const ctx = this.host.getHostContext();
    if (mgr === null || ctx === null) { return; }
    const imported = await mgr.pickAndImportFont(ctx);
    this.host.setCustomFonts(await mgr.listFonts());
    if (imported !== null) {
      this.host.setFontFamily(`custom:${imported.fontId}`);
      this.host.applyCurrentConfig();
      this.host.showBoundaryHint(`已导入字体：${imported.displayName}`);
    } else {
      this.host.showBoundaryHint('仅支持有效的 .ttf / .otf 字体文件');
    }
  }

  async deleteCustomFont(fontId: string): Promise<void> {
    const mgr = this.host.getFontManager();
    if (mgr === null) { return; }
    await mgr.deleteFont(fontId);
    this.host.setCustomFonts(await mgr.listFonts());
    if (this.host.getFontFamily() === `custom:${fontId}`) {
      this.host.setFontFamily('system');
      this.host.applyCurrentConfig();
    }
  }

  private resolveTocFragmentOffset(spineIndex: number, fragment: string | null): number {
    if (fragment === null || fragment.trim().length === 0) {
      return 0;
    }
    const extractedDir = this.host.getExtractedDir();
    const pkg = this.host.getEngine().getState().epubPackage;
    if (extractedDir.length === 0 || pkg === null || spineIndex < 0 || spineIndex >= pkg.spine.length) {
      return 0;
    }
    const spineItem = pkg.spine[spineIndex];
    const diskPath = findExtractedFileCaseInsensitive(extractedDir, spineItem.href);
    if (diskPath === null) {
      return 0;
    }
    try {
      const rawHtml = fileIo.readTextSync(diskPath);
      const extracted = extractEpubStructuredTextWithAnchors(rawHtml, spineItem.href);
      const off = resolveEpubAnchorOffset(extracted.anchorOffsets, fragment);
      return off !== null ? off : 0;
    } catch {
      return 0;
    }
  }

  async selectTocIndex(index: number): Promise<void> {
    const toc = this.host.getTocItems();
    if (index < 0 || index >= toc.length) { return; }
    const tocItem = toc[index];
    if (tocItem.spineIndex !== this.host.getCurrentSpineIndex() || (tocItem.fragment !== null && tocItem.fragment.length > 0)) {
      this.recordJumpOrigin('目录');
    }
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    this.host.setHasUserNavigated(true);
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      const targetOffset = this.resolveTocFragmentOffset(tocItem.spineIndex, tocItem.fragment);
      await this.host.getPurifiedEngine().goToChapter(tocItem.spineIndex, targetOffset, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(this.host.getPurifiedEngine().getState().currentChapterIndex, targetOffset);
      this.host.scheduleProgressUpload();
    } else {
      this.host.getEngine().goToTocItem(tocItem);
      this.host.syncUiFromEngine(true);
    }
  }

  async selectHighlight(record: HighlightRecord): Promise<void> {
    this.recordJumpOrigin('笔记');
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    this.host.setHasUserNavigated(true);
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      const pEngine = this.host.getPurifiedEngine();
      await pEngine.goTo(record.locator);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(pEngine.getState().currentChapterIndex, pEngine.getCurrentLocator()?.charOffset ?? 0);
    } else {
      this.host.getEngine().goTo(record.locator);
      this.host.syncUiFromEngine(true);
    }
  }

  async toggleBookmark(): Promise<void> {
    const isPurified = this.host.isPurifiedMode();
    const pEngine = this.host.getPurifiedEngine();
    const pState = pEngine.getState();
    const curPages = isPurified ? (pState.frameSlots.current?.pages ?? []) : [];
    const firstPage = curPages.length > 0 ? curPages[0] : null;
    const lastPage = curPages.length > 0 ? curPages[curPages.length - 1] : null;
    const charOff = firstPage !== null
      ? firstPage.startCharOffset
      : (isPurified ? (pEngine.getCurrentLocator()?.charOffset ?? 0) : 0);
    const pageStart = firstPage !== null ? firstPage.startCharOffset : charOff;
    const pageEnd = lastPage !== null ? lastPage.endCharOffset : pageStart + 200;
    const excerpt = extractSpreadBookmarkExcerpt(
      firstPage,
      this.host.getEngine().getCurrentLocator()?.anchorText ?? this.host.getChapterTitle(),
    );
    const cfi = this.host.getCurrentCfi();
    const bmCfi = isPurified ? null : (cfi.length > 0 ? cfi : null);
    const res = await toggleReaderBookmark(
      this.host.getPersistenceCoordinator(),
      this.host.getBookmarks(),
      this.host.getBook().bookId,
      this.getBookFingerprint(),
      this.host.getCurrentSpineIndex(),
      this.host.getChapterTitle(),
      charOff,
      bmCfi,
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
    this.host.setHasUserNavigated(true);
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      await this.host.getPurifiedEngine().goToChapter(record.chapterIndex, record.charOffset, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(record.chapterIndex, record.charOffset);
    } else {
      await this.host.getEngine().goTo({
        format: 'EPUB',
        progressRatio: 0,
        chapterIndex: record.chapterIndex,
        chapterTitle: record.chapterTitle,
        charOffset: record.charOffset,
        epubCfi: record.cfi ?? null,
      });
      this.host.syncUiFromEngine(true);
    }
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
    this.host.setHasUserNavigated(true);
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      await this.host.getPurifiedEngine().goToChapter(record.chapterIndex, record.startCharOffset, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(record.chapterIndex, record.startCharOffset);
    } else {
      await this.host.getEngine().goTo({
        format: 'EPUB',
        progressRatio: 0,
        chapterIndex: record.chapterIndex,
        chapterTitle: record.chapterTitle,
        charOffset: record.startCharOffset,
        epubCfi: record.cfiRange ?? null,
      });
      this.host.syncUiFromEngine(true);
    }
  }

  async deleteHighlightNote(record: HighlightNoteRecord): Promise<void> {
    const next = await deleteReaderHighlight(
      this.host.getPersistenceCoordinator(),
      this.host.getHighlightNotes(),
      this.host.getBook().bookId,
      record.id,
      Date.now(),
    );
    this.host.setHighlightNotes(next);
    this.host.bumpAnnotationRevision();
    this.host.getEngine().restoreHighlights(this.host.getController().toLegacyHighlights(next));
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
    if (q.trim().length === 0 || !this.host.isPurifiedReady()) {
      this.host.setSearchResults([]);
      this.host.setIsSearching(false);
      this.host.setHasSearched(false);
      return;
    }
    this.host.setIsSearching(true);
    this.host.setHasSearched(true);
    const hits = await this.host.getPurifiedEngine().searchInBook(q, 500, (): boolean => this.searchSeq !== mySeq);
    if (this.searchSeq === mySeq) {
      this.host.setSearchResults(hits);
      this.host.setIsSearching(false);
    }
  }

  async selectSearchHit(hit: BookSearchHit): Promise<void> {
    this.recordJumpOrigin('搜索');
    this.host.setActiveSheet('NONE');
    this.host.setShowHud(false);
    this.host.setHasUserNavigated(true);
    if (this.host.isPurifiedReady()) {
      await this.host.getPurifiedEngine().goToChapter(hit.chapterIndex, hit.charOffset, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(hit.chapterIndex, hit.charOffset);
      this.host.clearEpubOpenWatchdog();
    }
  }

  async prevChapter(): Promise<void> {
    const cur = this.host.getCurrentSpineIndex();
    if (cur <= 0) { return; }
    this.host.setHasUserNavigated(true);
    const target = cur - 1;
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      await this.host.getPurifiedEngine().goToChapter(target, 0, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(target, 0);
      this.host.scheduleProgressUpload();
    } else {
      this.host.getEngine().goToSpine(target);
      this.host.syncUiFromEngine(true);
    }
  }

  async nextChapter(): Promise<void> {
    const totalSpines = Math.max(1, this.host.getEngine().getState().epubPackage?.spine.length ?? this.host.getTocItems().length);
    const cur = this.host.getCurrentSpineIndex();
    if (cur + 1 >= totalSpines) { return; }
    this.host.setHasUserNavigated(true);
    const target = cur + 1;
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      await this.host.getPurifiedEngine().goToChapter(target, 0, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(target, 0);
      this.host.scheduleProgressUpload();
    } else {
      this.host.getEngine().goToSpine(target);
      this.host.syncUiFromEngine(true);
    }
  }

  async scrubProgressFraction(fraction: number): Promise<void> {
    const totalSpines = Math.max(1, this.host.getEngine().getState().epubPackage?.spine.length ?? this.host.getTocItems().length);
    const targetSpine = Math.max(0, Math.min(totalSpines - 1, Math.round(fraction * Math.max(0, totalSpines - 1))));
    if (Math.abs(targetSpine - this.host.getCurrentSpineIndex()) >= 1) {
      this.recordJumpOrigin('进度');
    }
    this.host.setHasUserNavigated(true);
    if (this.host.isPurifiedMode() && this.host.isPurifiedReady()) {
      const targetOffset = (fraction >= 0.995 && targetSpine >= totalSpines - 1) ? 0x3fffffff : 0;
      await this.host.getPurifiedEngine().goToChapter(targetSpine, targetOffset, null);
      this.host.syncPurifiedStateFromEngine(true);
      this.host.setScrollAnchor(targetSpine, targetOffset);
      this.host.scheduleProgressUpload();
    } else {
      this.host.getEngine().goToSpine(targetSpine);
      this.host.syncUiFromEngine(true);
    }
  }

  async saveNewEpubHighlight(rec: HighlightNoteRecord, hint: string, restoreLegacy: boolean): Promise<void> {
    const next = await saveReaderHighlight(
      this.host.getPersistenceCoordinator(),
      this.host.getHighlightNotes(),
      this.host.getBook().bookId,
      rec,
    );
    this.host.setHighlightNotes(next);
    this.host.bumpAnnotationRevision();
    if (restoreLegacy) {
      this.host.getEngine().restoreHighlights(this.host.getController().toLegacyHighlights(next));
    }
    this.host.showBoundaryHint(hint);
  }

  async updateExistingEpubHighlight(
    targetId: string,
    noteText: string,
    color: AnnotationColor,
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void> {
    const next = await updateReaderHighlight(
      this.host.getPersistenceCoordinator(),
      this.host.getHighlightNotes(),
      this.host.getBook().bookId,
      targetId,
      noteText,
      color,
      Date.now(),
      style,
      tags,
    );
    this.host.setHighlightNotes(next);
    this.host.bumpAnnotationRevision();
    this.host.getEngine().restoreHighlights(this.host.getController().toLegacyHighlights(next));
    this.host.showBoundaryHint('已更新笔记');
  }

  dismissLongPress(): void {
    this.host.setLongPressedParagraph(null);
    this.host.setSelectionRects([]);
    this.host.setActiveFootnoteForSelection(null);
  }

  private applyUpdatedSelection(updated: LongPressedParagraphTarget): void {
    this.host.setLongPressedParagraph(updated);
    this.host.setActiveFootnoteForSelection(this.resolveFootnoteForSelection(updated.quoteText));
    const s = this.host.getPurifiedEngine().getState();
    const widthVp = this.host.getReaderAreaWidthVp() > 0 ? this.host.getReaderAreaWidthVp() : this.host.getWindowWidthVp();
    this.host.setSelectionRects(computeSelectionRectsOnSpread(
      s.frameSlots.current, s.typography, widthVp, updated.startCharOffset, updated.endCharOffset,
    ));
  }

  adjustSelection(startDelta: number, endDelta: number): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return; }
    this.applyUpdatedSelection(adjustSelectionRange(cur, this.host.getPurifiedEngine().getState().currentChapterText, startDelta, endDelta));
  }

  expandSelectionSentence(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return; }
    this.applyUpdatedSelection(expandSelectionToSentence(cur, this.host.getPurifiedEngine().getState().currentChapterText));
  }

  expandSelectionParagraph(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return; }
    this.applyUpdatedSelection(expandSelectionToParagraph(cur, this.host.getPurifiedEngine().getState().currentChapterText));
  }

  canExtendSelectionNextPage(): boolean {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return false; }
    const s = this.host.getPurifiedEngine().getState();
    const pages = s.frameSlots.current?.pages ?? [];
    const spreadEnd = pages.length > 0 ? pages[pages.length - 1].endCharOffset : s.currentChapterText.length;
    return spreadEnd < s.currentChapterText.length;
  }

  extendSelectionNextPage(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur === null) { return; }
    const engine = this.host.getPurifiedEngine();
    const s = engine.getState();
    const updated = extendSelectionToNextPage(cur, s.currentChapterText, s.frameSlots.current);
    this.applyUpdatedSelection(updated);
    void engine.nextPage().then(() => {
      this.host.syncPurifiedStateFromEngine(false, true);
      this.applyUpdatedSelection(updated);
    });
  }

  async pickHighlightColor(color: AnnotationColor, style: HighlightStyle = 'marker'): Promise<void> {
    const target = this.host.getLongPressedParagraph();
    this.dismissLongPress();
    if (target === null) { return; }
    const chapterText = this.host.getPurifiedEngine().getState().currentChapterText;
    const ctx = extractHighlightContext(chapterText, target.startCharOffset, target.endCharOffset);
    const rec = buildEpubHighlightRecord(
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
    await this.saveNewEpubHighlight(rec, '已添加划线', false);
  }

  openWriteNote(): void {
    this.host.setCreatingNoteTarget(this.host.getLongPressedParagraph());
    this.dismissLongPress();
  }

  async lookupLongPress(): Promise<void> {
    const target = this.host.getLongPressedParagraph();
    this.dismissLongPress();
    if (target !== null) {
      const svc = new ReaderLookupService();
      this.host.setLookupResult(await svc.lookup(target.quoteText));
      this.lookupSourceTarget = target;
    }
  }

  openFootnote(): void {
    const note = this.host.getActiveFootnoteForSelection();
    this.dismissLongPress();
    if (note !== null) { this.host.setActiveFootnotePopup(note); }
  }

  jumpToFootnoteSource(): void {
    const note = this.host.getActiveFootnotePopup();
    this.host.setActiveFootnotePopup(null);
    if (note !== null) {
      this.recordJumpOrigin('脚注');
      void this.host.getPurifiedEngine().goToChapter(note.chapterIndex, 0, null).then(() => {
        this.host.syncPurifiedStateFromEngine(true);
        this.host.setScrollAnchor(note.chapterIndex, 0);
      });
    }
  }

  copyLongPress(): void {
    const cur = this.host.getLongPressedParagraph();
    if (cur !== null) { copyTextToPasteboard(cur.quoteText); }
    this.dismissLongPress();
    this.host.showBoundaryHint('已复制');
  }

  async confirmCreatingNote(
    noteText: string,
    color: AnnotationColor,
    style: HighlightStyle = 'marker',
    tags: string[] = [],
  ): Promise<void> {
    const target = this.host.getCreatingNoteTarget();
    this.host.setCreatingNoteTarget(null);
    if (target === null) { return; }
    const chapterText = this.host.getPurifiedEngine().getState().currentChapterText;
    const ctx = extractHighlightContext(chapterText, target.startCharOffset, target.endCharOffset);
    const rec = buildEpubHighlightRecord(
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
    await this.saveNewEpubHighlight(rec, '已保存想法', false);
  }

  async confirmEditingHighlight(
    noteText: string,
    color: AnnotationColor,
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void> {
    const target = this.host.getEditingHighlightTarget();
    this.host.setEditingHighlightTarget(null);
    if (target === null) { return; }
    await this.updateExistingEpubHighlight(target.id, noteText, color, style, tags);
  }

  async saveLookupToNote(): Promise<void> {
    const res = this.host.getLookupResult();
    const target = this.lookupSourceTarget;
    this.host.setLookupResult(null);
    this.lookupSourceTarget = null;
    if (res === null || target === null) { return; }
    const rec = buildEpubHighlightRecord(
      this.host.getBook().bookId, this.getBookFingerprint(), target,
      `${res.normalizedQuery}：${res.summary}`, 'blue', Date.now(),
    );
    await this.saveNewEpubHighlight(rec, '已记入笔记', true);
  }

  copyLookupDefinition(): void {
    const res = this.host.getLookupResult();
    if (res !== null) { copyTextToPasteboard(res.summary); }
    this.host.setLookupResult(null);
    this.lookupSourceTarget = null;
    this.host.showBoundaryHint('已复制释义');
  }

  dismissLookup(): void {
    this.host.setLookupResult(null);
    this.lookupSourceTarget = null;
  }

  async triggerStartTts(): Promise<void> {
    if (this.host.isPurifiedReady()) {
      const pEngine = this.host.getPurifiedEngine();
      const s = pEngine.getState();
      const loc = pEngine.getCurrentLocator();
      if (s.currentChapterText.length > 0) {
        this.host.onStartTts(
          s.currentChapterIndex,
          s.currentChapterTitle.length > 0 ? s.currentChapterTitle : this.host.getChapterTitle(),
          s.currentChapterText,
          loc?.charOffset ?? 0,
          new TxtEngineTtsChapterProvider(pEngine),
        );
        return;
      }
    }
    const pkg = this.host.getEngine().getState().epubPackage;
    const provider = new EpubExtractedTtsChapterProvider(this.host.getExtractedDir(), pkg);
    const spine = this.host.getCurrentSpineIndex();
    const payload = await provider.loadChapter(spine);
    const chTitle = this.host.getChapterTitle();
    const text = payload !== null ? payload.chapterText : (chTitle.length > 0 ? chTitle : this.host.getBook().title);
    const title = payload !== null ? payload.chapterTitle : chTitle;
    this.host.onStartTts(spine, title, text, 0, provider);
  }

  handleOverlayDismiss(): boolean {
    if (this.host.getActiveFootnotePopup() !== null) { this.host.setActiveFootnotePopup(null); return true; }
    if (this.host.getLookupResult() !== null) { this.dismissLookup(); return true; }
    if (this.host.getLightboxImageRelPath().length > 0) { this.host.setLightboxImage('', ''); return true; }
    if (this.host.getMarkdownPreview().length > 0) { this.host.setMarkdownPreview(''); return true; }
    if (this.host.getEditingHighlightTarget() !== null) { this.host.setEditingHighlightTarget(null); return true; }
    if (this.host.getCreatingNoteTarget() !== null) { this.host.setCreatingNoteTarget(null); return true; }
    if (this.host.getLongPressedParagraph() !== null) { this.dismissLongPress(); return true; }
    if (this.host.getActiveSheet() !== 'NONE') { this.host.setActiveSheet('NONE'); return true; }
    if (this.host.getShowHud()) { this.host.setShowHud(false); return true; }
    return false;
  }

  handleKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down) { return; }
    let ctrlPressed = false;
    try {
      if (event.getModifierKeyState !== undefined) { ctrlPressed = event.getModifierKeyState(['Ctrl']); }
    } catch { ctrlPressed = false; }
    const action = this.shortcutDispatcher.resolve(event.keyCode, ctrlPressed, false);
    const route = this.host.getLayoutSpec().renderRoute;
    if (action === 'NEXT_PAGE') {
      if (route === 'DUAL_COLUMN_CANVAS') { this.host.getDualColumnHandle().flipPage(true); }
      else if (route === 'SCROLL_WATERFALL') { this.host.setHasUserNavigated(true); this.host.getScrollListHandle().scrollViewport(true); }
    } else if (action === 'PREV_PAGE') {
      if (route === 'DUAL_COLUMN_CANVAS') { this.host.getDualColumnHandle().flipPage(false); }
      else if (route === 'SCROLL_WATERFALL') { this.host.setHasUserNavigated(true); this.host.getScrollListHandle().scrollViewport(false); }
    } else if (action === 'ZOOM_OR_FONT_INCREASE') {
      this.host.setFontSizePx(Math.min(36, this.host.getFontSizePx() + 2));
      this.host.applyCurrentConfig();
    } else if (action === 'ZOOM_OR_FONT_DECREASE') {
      this.host.setFontSizePx(Math.max(12, this.host.getFontSizePx() - 2));
      this.host.applyCurrentConfig();
    } else if (action === 'ZOOM_OR_FONT_RESET') {
      this.host.setFontSizePx(18);
      this.host.applyCurrentConfig();
    } else if (action === 'ESCAPE') {
      if (this.host.getActiveSheet() !== 'NONE') { this.host.setActiveSheet('NONE'); }
      else if (this.host.getShowHud()) { this.host.setShowHud(false); }
    }
  }

  onAuditJumpSeqChanged(): void {
    if (this.host.isDisposed() || !isAppDebugBuild()) { return; }
    const req = OmniAuditBridge.getLatestJump();
    if (req === null || req.seq === this.lastAppliedAuditJumpSeq) { return; }
    this.lastAppliedAuditJumpSeq = req.seq;
    this.host.setShowHud(false);
    this.host.setActiveSheet('NONE');
    this.host.setLongPressedParagraph(null);
    if (req.columnCount === 1) { this.host.setCurrentDualColumnMode('single'); }
    else if (req.columnCount === 2) { this.host.setCurrentDualColumnMode('double'); }
    if (req.mode === 'simulation' || req.mode === 'slide' || req.mode === 'none' || req.mode === 'scroll') {
      this.host.setPageTurnMode(req.mode);
    }
    if (req.theme === 'light' || req.theme === 'sepia' || req.theme === 'green' || req.theme === 'dark') {
      this.host.setThemeWire(req.theme);
    }
    this.host.applyCurrentConfig(false);
    this.host.reconcileReaderLayout(true);
    if ((req.chapter >= 0 || req.charOffset >= 0) && this.host.isPurifiedReady()) {
      const pEngine = this.host.getPurifiedEngine();
      const ch = req.chapter >= 0 ? req.chapter : pEngine.getState().currentChapterIndex;
      const off = req.charOffset >= 0 ? req.charOffset : 0;
      void pEngine.goToChapter(ch, off, null).then(() => {
        this.host.syncPurifiedStateFromEngine(false);
        this.publishAuditMeta();
      });
    } else {
      this.publishAuditMeta();
    }
    OmniAuditBridge.consumePendingJump(req.seq);
  }

  publishAuditMeta(): void {
    const pEngine = this.host.getPurifiedEngine();
    const pState = pEngine.getState();
    const loc = pEngine.getCurrentLocator();
    publishReaderAuditMeta(
      this.host.isPurifiedReady() && pState.pages.length > 0,
      this.host.getBook().title,
      pState.currentChapterIndex,
      pState.currentPageIndex,
      pState.pages.length,
      loc?.charOffset ?? 0,
      this.host.getLayoutSpec(),
      this.host.getPageTurnMode(),
      this.host.getThemeWire(),
      this.host.getTopSafeAreaVp(),
      this.host.getBottomSafeAreaVp(),
      this.host.getLeftSafeAreaVp(),
      this.host.getRightSafeAreaVp(),
    );
  }
}
