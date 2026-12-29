import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  DiskCacheLruManager,
  EpubFootnoteEntry,
  FeatureModuleConfig,
  HighlightNoteRecord,
  HighlightRecord,
  Locator,
  ReaderDualColumnMode,
  ReaderFontFamily,
  ReaderPageTurnMode,
  ReaderSettings,
  ReaderTapAction,
  ReaderTypographyMode,
  ReadingJumpPoint,
  ReplaceRuleRecord,
  clampAutoTurnIntervalSec,
  createDefaultReaderSettings,
  resolveActiveCustomTheme,
  sanitizeChineseConversionMode,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import {
  DebouncedSyncUploader,
  StandardWebDavClient,
  SyncCoordinator,
  WebDavConfig,
} from 'core_sync';
import {
  BookSearchHit,
  EpubCustomThemeColors,
  EpubFlowMode,
  EpubReaderEngine,
  EpubRenderConfig,
  EpubTheme,
  EpubTocItem,
  NoOpEpubWebBridge,
  TxtReaderEngine,
  TypographyConfig,
  cloneTypographyConfig,
  createDefaultEpubRenderConfig,
  createDefaultTypographyConfig,
  getCurrentSpreadNumber,
  getTotalSpreads,
  mapReaderSettingsToEpubRenderConfig,
} from 'engine_reader';
import { BREAKPOINT_STORAGE_KEY, BreakpointType } from '../common/BreakpointSystem';
import { OMNI_REDUCE_MOTION_STORAGE_KEY } from '../common/OmniDesignTokens';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  LEFT_SAFE_AREA_VP_KEY,
  RIGHT_SAFE_AREA_VP_KEY,
  TOP_SAFE_AREA_VP_KEY,
  WINDOW_HEIGHT_VP_KEY,
  WINDOW_WIDTH_VP_KEY,
  applyImmersiveSystemBars,
  applySystemBarTheme,
  applyWindowBrightness,
  restoreAppSystemBarTheme,
  shouldHideScrollSystemBars,
} from '../common/WindowSystemBarHelper';
import { TtsChapterProvider } from '../tts/TtsPlaybackEngine';
import { EpubIllustrationPixelMapCache } from './EpubIllustrationLightbox';
import {
  buildEpubSpineChapterTitles,
  cacheCoverFromExtractedDir,
  decodeEpubSlotIllustrations,
  extractAndParseEpubArchive,
} from './EpubPackageExtractHelper';
import {
  EPUB_HILOG_DOMAIN,
  EPUB_HILOG_TAG,
  EpubStructuredChapterSource,
} from './EpubPurifiedHelper';
import { EpubReaderController } from './EpubReaderController';
import { EpubReaderOverlaysHost } from './EpubReaderOverlaysHost';
import {
  EpubReaderPeripheryController,
  EpubReaderPeripheryHost,
} from './EpubReaderPeripheryController';
import { HarmonyCustomFontManager } from './HarmonyCustomFontManager';
import { HarmonyDualColumnHostHandle, HarmonyDualColumnPageHost } from './HarmonyDualColumnPageHost';
import { HarmonyScrollListHandle, HarmonyScrollListReader } from './HarmonyScrollListReader';
import { HarmonyVolumeKeyController } from './HarmonyVolumeKeyController';
import { AUDIT_JUMP_SEQ_KEY } from './OmniAuditBridge';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  buildSelectionTargetFromOffsets,
  computeSelectionRectsOnSpread,
  hitTestCharOffsetOnSpread,
  hitTestWordOrPhraseOnSpread,
  reanchorChapterHighlights,
  shouldAutoTurnNextPageForSelection,
  updateSelectionEndpointFromPoint,
} from './ReaderAnnotationSupport';
import {
  HarmonyReaderRenderRoute,
  ReaderLayoutSpec,
  resolveReaderLayoutSpec,
} from './ReaderKitConfigMapper';
import { LookupResult } from './ReaderLookupService';
import { ReaderErrorFallbackView, ReaderLoadingOverlay } from './ReaderStatusOverlays';
import {
  CanvasTextMeasurer,
  isPaletteDark,
  resolveTxtThemePalette,
  upsertCustomThemeInList,
} from './TxtPageTurnRenderer';
import { ReaderHudSheet } from './WeReadReaderHud';

export { findExtractedFileCaseInsensitive } from './EpubPurifiedHelper';

@Component
export struct EpubReaderView {
  @Prop @Watch('onBookChanged') book: Book;
  @Prop webDavConfig: WebDavConfig | null = null;
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  @Prop initialReaderSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop replaceRules: ReplaceRuleRecord[] = [];
  @Prop @Watch('onReplaceRulesChanged') replaceRulesRevision: number = 0;
  @Prop @Watch('onReplaceRulesChanged') bookReplaceEnabled: boolean = true;
  @Prop @Watch('onCustomThemesChanged') customThemes: CustomThemeRecord[] = [];
  @Prop @Watch('onTtsFollowChanged') ttsFollowChapterIndex: number = -1;
  @Prop @Watch('onTtsFollowChanged') ttsFollowCharOffset: number = -1;
  @Prop @Watch('onTtsFollowChanged') ttsFollowEndOffset: number = -1;
  @Prop ttsFollowAutoTurn: boolean = false;
  onUpsertCustomTheme: ((record: CustomThemeRecord) => void) | null = null;
  onDeleteCustomTheme: ((themeId: string) => void) | null = null;
  onOpenReplaceRulesClick: () => void = () => {};
  onBack: () => void = () => {};
  onBookMetadataUpdated: (updated: Book) => void = () => {};
  onLocatorUpdated: (locator: Locator) => void = () => {};
  onReaderSettingsChanged: (settings: ReaderSettings) => void = () => {};
  onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => void = () => {};
  onStartTts: (
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider
  ) => void = () => {};

  @StorageProp(BREAKPOINT_STORAGE_KEY) @Watch('onBreakpointChanged') currentBreakpoint: BreakpointType = 'sm';
  @StorageProp(WINDOW_WIDTH_VP_KEY) @Watch('onViewportChanged') windowWidthVp: number = 0;
  @StorageProp(WINDOW_HEIGHT_VP_KEY) @Watch('onViewportChanged') windowHeightVp: number = 0;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) @Watch('onViewportChanged') topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) @Watch('onViewportChanged') bottomSafeAreaVp: number = 0;
  @StorageProp(LEFT_SAFE_AREA_VP_KEY) @Watch('onViewportChanged') leftSafeAreaVp: number = 0;
  @StorageProp(RIGHT_SAFE_AREA_VP_KEY) @Watch('onViewportChanged') rightSafeAreaVp: number = 0;
  @StorageProp(AUDIT_JUMP_SEQ_KEY) @Watch('onAuditJumpSeqChanged') private auditJumpSeq: number = 0;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) private reduceMotion: boolean = false;

  @State private scrollJumpRevision: number = 0;
  @State private containerWidthVp: number = 0;
  @State private containerHeightVp: number = 0;
  @State private layoutSpec: ReaderLayoutSpec = resolveReaderLayoutSpec({
    containerWidthVp: 0, containerHeightVp: 0, windowWidthVp: 360, windowHeightVp: 800,
    breakpoint: 'sm', dualColumnMode: 'auto', pageTurnMode: 'slide', readerKitEligible: false,
    fontSizeSp: 18, lineHeight: 1.7, horizontalMarginVp: 24, paragraphSpacingEm: 0.5,
    firstLineIndent: true, fontFamily: 'system', themeSignature: 'sepia_0',
    safeTopVp: 0, safeBottomVp: 0, safeLeftVp: 0, safeRightVp: 0,
  });
  @State purifiedReady: boolean = false;
  @State isExtracting: boolean = false;
  @State epubOpenCompleted: boolean = false;
  @State epubLoadError: string = '';
  @State noticeBanner: string = '';
  @State chapterTitle: string = '';
  @State bookFraction: number = 0;
  @State pageInChapter: number = 0;
  @State totalPagesInChapter: number = 1;
  @State currentCfi: string = '';
  @State tocItems: EpubTocItem[] = [];
  @State currentSpineIndex: number = 0;
  @State theme: EpubTheme = 'sepia';
  @State themeWire: string = 'sepia';
  @State @Watch('syncImmersiveSystemBars') pageTurnMode: ReaderPageTurnMode = 'slide';
  @State typographyMode: ReaderTypographyMode = 'purified';
  @State fontSizePx: number = 18;
  @State lineHeight: number = 1.7;
  @State marginPx: number = 24;
  @State paragraphSpacingEm: number = 0.5;
  @State firstLineIndent: boolean = true;
  @State fontFamily: ReaderFontFamily = 'system';
  @State customFonts: CustomFontRecord[] = [];
  @State @Watch('syncVolumeKeyBinding') lightboxImageRelPath: string = '';
  @State lightboxImageAltText: string = '';
  @State columnCount: number = 1;
  @State highlightCount: number = 0;
  @State highlights: HighlightRecord[] = [];
  @State @Watch('syncVolumeKeyBinding') volumeKeyTurn: boolean = false;
  @State @Watch('syncVolumeKeyBinding') volumeKeyInvert: boolean = false;
  @State @Watch('syncImmersiveSystemBars') showHud: boolean = false;
  @State @Watch('syncImmersiveSystemBars') activeSheet: ReaderHudSheet = 'NONE';
  @State windowBrightness: number = 0.7;
  @State lastDayTheme: string = 'sepia';
  @State conflictDeviceName: string = '';
  @State conflictChapterLabel: string = '';
  @State conflictUpdatedAt: number = 0;
  @State @Watch('syncVolumeKeyBinding') conflictLocator: Locator | null = null;
  @State bookmarks: BookBookmarkRecord[] = [];
  @State highlightNotes: HighlightNoteRecord[] = [];
  @State @Watch('syncVolumeKeyBinding') longPressedParagraph: LongPressedParagraphTarget | null = null;
  @State selectionRects: SelectionRectVp[] = [];
  @State private isDraggingSelection: boolean = false;
  private selectionAnchorOffset: number = -1;
  @State activeFootnoteForSelection: EpubFootnoteEntry | null = null;
  @State @Watch('syncVolumeKeyBinding') activeFootnotePopup: EpubFootnoteEntry | null = null;
  @State jumpBackStack: ReadingJumpPoint[] = [];
  @State autoTurnIntervalSec: number = 0;
  @State autoTurnPaused: boolean = false;
  @State @Watch('syncVolumeKeyBinding') creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @State @Watch('syncVolumeKeyBinding') lookupResult: LookupResult | null = null;
  @State @Watch('syncVolumeKeyBinding') editingHighlightTarget: HighlightNoteRecord | null = null;
  @State private annotationRevision: number = 0;
  @State searchQuery: string = '';
  @State searchResults: BookSearchHit[] = [];
  @State isSearching: boolean = false;
  @State hasSearched: boolean = false;
  @State @Watch('syncVolumeKeyBinding') private markdownPreview: string = '';
  @State private pendingCustomTheme: CustomThemeRecord | null = null;
  @State private dualColumnRenderRev: number = 0;

  private readonly webBridge: NoOpEpubWebBridge = new NoOpEpubWebBridge();
  private readonly engine: EpubReaderEngine = new EpubReaderEngine(this.webBridge);
  private readonly purifiedEngine: TxtReaderEngine = new TxtReaderEngine();
  private readonly dualColumnHandle: HarmonyDualColumnHostHandle = new HarmonyDualColumnHostHandle();
  private readonly measureOffscreenCanvas: OffscreenCanvas = new OffscreenCanvas(16, 16);
  private readonly illustrationCache: EpubIllustrationPixelMapCache = new EpubIllustrationPixelMapCache((): string => this.extractedDir);
  private readonly volumeKeyController: HarmonyVolumeKeyController = new HarmonyVolumeKeyController();
  private readonly scrollListHandle: HarmonyScrollListHandle = new HarmonyScrollListHandle();
  private readonly controller: EpubReaderController = new EpubReaderController();

  private periphery: EpubReaderPeripheryController | null = null;
  private scrollAnchorChapterIndex: number = 0;
  private scrollAnchorCharOffset: number = 0;
  private fontManager: HarmonyCustomFontManager | null = null;
  private purifiedSource: EpubStructuredChapterSource | null = null;
  private lastAppliedLayoutSignature: string = '';
  private activeRenderRoute: HarmonyReaderRenderRoute = 'DUAL_COLUMN_CANVAS';
  private noticeTimerId: number = -1;
  private progressPersistTimer: number = -1;
  private prewarmTimer: number = -1;
  private resizeDebounceTimerId: number = -1;
  private epubOpenWatchdogTimerId: number = -1;
  private disposed: boolean = false;
  private syncCoordinator: SyncCoordinator | null = null;
  private uploader: DebouncedSyncUploader | null = null;
  private lruManager: DiskCacheLruManager | null = null;
  private pinnedCacheKey: string = '';
  private extractedDir: string = '';
  private activeBookId: string = '';
  private currentDualColumnMode: ReaderDualColumnMode = 'auto';
  private flowMode: EpubFlowMode = 'paginated';
  private initialSyncDone: boolean = false;
  private hasUserNavigated: boolean = false;
  private settledInitialCfi: string = '';
  private readerAreaWidthVp: number = 0;
  private lastAutoSelectionPageTurnMs: number = 0;
  private openedSpineIndexSnapshot: number = -1;

  private featureModules(): FeatureModuleConfig { return sanitizeFeatureModuleConfig(this.initialReaderSettings.featureModules); }
  private isPurifiedMode(): boolean { return true; }
  private getEffectiveCustomThemes(): CustomThemeRecord[] {
    return this.pendingCustomTheme !== null ? upsertCustomThemeInList(this.customThemes, this.pendingCustomTheme) : this.customThemes;
  }
  private getThemeBackgroundHex(): string { return resolveTxtThemePalette(this.themeWire, this.getEffectiveCustomThemes()).bgHex; }
  private isCurrentThemeDark(): boolean { return isPaletteDark(resolveTxtThemePalette(this.themeWire, this.getEffectiveCustomThemes())); }

  private createPeripheryHost(): EpubReaderPeripheryHost {
    return {
      getBook: (): Book => this.book, getInitialReaderSettings: (): ReaderSettings => this.initialReaderSettings,
      getFeatureModules: (): FeatureModuleConfig => this.featureModules(),
      getEngine: (): EpubReaderEngine => this.engine, getPurifiedEngine: (): TxtReaderEngine => this.purifiedEngine,
      getController: (): EpubReaderController => this.controller,
      getPersistenceCoordinator: (): AppStatePersistenceCoordinator | null => this.persistenceCoordinator,
      getWebDavConfig: (): WebDavConfig | null => this.webDavConfig, getSyncCoordinator: (): SyncCoordinator | null => this.syncCoordinator,
      getDualColumnHandle: (): HarmonyDualColumnHostHandle => this.dualColumnHandle,
      getScrollListHandle: (): HarmonyScrollListHandle => this.scrollListHandle,
      getFontManager: (): HarmonyCustomFontManager | null => this.fontManager,
      ensureFontManagerLoaded: (): void => { this.ensureFontManagerLoaded(); },
      getHostContext: (): common.UIAbilityContext | null => {
        try { return this.getUIContext().getHostContext() as common.UIAbilityContext; } catch { return null; }
      },
      isDisposed: (): boolean => this.disposed, isPurifiedMode: (): boolean => this.isPurifiedMode(),
      isPurifiedReady: (): boolean => this.purifiedReady, getExtractedDir: (): string => this.extractedDir,
      getTheme: (): EpubTheme => this.theme, setTheme: (v: EpubTheme): void => { this.theme = v; },
      getThemeWire: (): string => this.themeWire, setThemeWire: (v: string): void => { this.themeWire = v; },
      getLastDayTheme: (): string => this.lastDayTheme, setLastDayTheme: (v: string): void => { this.lastDayTheme = v; },
      isCurrentThemeDark: (): boolean => this.isCurrentThemeDark(), getEffectiveCustomThemes: (): CustomThemeRecord[] => this.getEffectiveCustomThemes(),
      getFontSizePx: (): number => this.fontSizePx, setFontSizePx: (v: number): void => { this.fontSizePx = v; },
      getMarginPx: (): number => this.marginPx, setMarginPx: (v: number): void => { this.marginPx = v; },
      getLineHeight: (): number => this.lineHeight, setLineHeight: (v: number): void => { this.lineHeight = v; },
      getParagraphSpacingEm: (): number => this.paragraphSpacingEm, setParagraphSpacingEm: (v: number): void => { this.paragraphSpacingEm = v; },
      setFirstLineIndent: (v: boolean): void => { this.firstLineIndent = v; },
      getFontFamily: (): string => this.fontFamily, setFontFamily: (v: string): void => { this.fontFamily = v; },
      getCustomFonts: (): CustomFontRecord[] => this.customFonts, setCustomFonts: (v: CustomFontRecord[]): void => { this.customFonts = v; },
      getPageTurnMode: (): ReaderPageTurnMode => this.pageTurnMode, setPageTurnMode: (v: ReaderPageTurnMode): void => { this.pageTurnMode = v; },
      setFlowMode: (v: EpubFlowMode): void => { this.flowMode = v; },
      setCurrentDualColumnMode: (v: ReaderDualColumnMode): void => { this.currentDualColumnMode = v; },
      setWindowBrightness: (v: number): void => { this.windowBrightness = v; },
      getLayoutSpec: (): ReaderLayoutSpec => this.layoutSpec, getTopSafeAreaVp: (): number => this.topSafeAreaVp,
      getBottomSafeAreaVp: (): number => this.bottomSafeAreaVp, getLeftSafeAreaVp: (): number => this.leftSafeAreaVp,
      getRightSafeAreaVp: (): number => this.rightSafeAreaVp, getReaderAreaWidthVp: (): number => this.resolveSelectionCanvasWidthVp(),
      getWindowWidthVp: (): number => this.windowWidthVp, getTocItems: (): EpubTocItem[] => this.tocItems,
      getCurrentSpineIndex: (): number => this.currentSpineIndex, getChapterTitle: (): string => this.chapterTitle,
      getBookFraction: (): number => this.bookFraction, getCurrentCfi: (): string => this.currentCfi,
      setSettledInitialCfi: (v: string): void => { this.settledInitialCfi = v; },
      setOpenedSpineIndexSnapshot: (v: number): void => { this.openedSpineIndexSnapshot = v; },
      getShowHud: (): boolean => this.showHud, setShowHud: (v: boolean): void => { this.showHud = v; },
      getActiveSheet: (): ReaderHudSheet => this.activeSheet, setActiveSheet: (v: ReaderHudSheet): void => { this.activeSheet = v; },
      getBookmarks: (): BookBookmarkRecord[] => this.bookmarks, setBookmarks: (v: BookBookmarkRecord[]): void => { this.bookmarks = v; },
      getHighlightNotes: (): HighlightNoteRecord[] => this.highlightNotes, setHighlightNotes: (v: HighlightNoteRecord[]): void => { this.highlightNotes = v; },
      bumpAnnotationRevision: (): void => { this.annotationRevision += 1; },
      getLongPressedParagraph: (): LongPressedParagraphTarget | null => this.longPressedParagraph, setLongPressedParagraph: (v: LongPressedParagraphTarget | null): void => { this.longPressedParagraph = v; },
      setSelectionRects: (v: SelectionRectVp[]): void => { this.selectionRects = v; },
      getActiveFootnoteForSelection: (): EpubFootnoteEntry | null => this.activeFootnoteForSelection, setActiveFootnoteForSelection: (v: EpubFootnoteEntry | null): void => { this.activeFootnoteForSelection = v; },
      getActiveFootnotePopup: (): EpubFootnoteEntry | null => this.activeFootnotePopup, setActiveFootnotePopup: (v: EpubFootnoteEntry | null): void => { this.activeFootnotePopup = v; },
      getCreatingNoteTarget: (): LongPressedParagraphTarget | null => this.creatingNoteTarget, setCreatingNoteTarget: (v: LongPressedParagraphTarget | null): void => { this.creatingNoteTarget = v; },
      getEditingHighlightTarget: (): HighlightNoteRecord | null => this.editingHighlightTarget, setEditingHighlightTarget: (v: HighlightNoteRecord | null): void => { this.editingHighlightTarget = v; },
      getLookupResult: (): LookupResult | null => this.lookupResult, setLookupResult: (v: LookupResult | null): void => { this.lookupResult = v; },
      getLightboxImageRelPath: (): string => this.lightboxImageRelPath,
      setLightboxImage: (relPath: string, altText: string): void => { this.lightboxImageRelPath = relPath; this.lightboxImageAltText = altText; },
      getMarkdownPreview: (): string => this.markdownPreview, setMarkdownPreview: (v: string): void => { this.markdownPreview = v; },
      setSearchQuery: (v: string): void => { this.searchQuery = v; }, setSearchResults: (v: BookSearchHit[]): void => { this.searchResults = v; },
      setIsSearching: (v: boolean): void => { this.isSearching = v; }, setHasSearched: (v: boolean): void => { this.hasSearched = v; },
      getConflictLocator: (): Locator | null => this.conflictLocator, setConflictLocator: (v: Locator | null): void => { this.conflictLocator = v; },
      setConflictMeta: (deviceName: string, chapterLabel: string, updatedAt: number): void => {
        this.conflictDeviceName = deviceName; this.conflictChapterLabel = chapterLabel; this.conflictUpdatedAt = updatedAt;
      },
      getJumpBackStack: (): ReadingJumpPoint[] => this.jumpBackStack, setJumpBackStack: (v: ReadingJumpPoint[]): void => { this.jumpBackStack = v; },
      getAutoTurnIntervalSec: (): number => this.autoTurnIntervalSec, setAutoTurnIntervalSec: (v: number): void => { this.autoTurnIntervalSec = v; },
      getAutoTurnPaused: (): boolean => this.autoTurnPaused, setAutoTurnPaused: (v: boolean): void => { this.autoTurnPaused = v; },
      setHasUserNavigated: (v: boolean): void => { this.hasUserNavigated = v; },
      setScrollAnchor: (chapterIndex: number, charOffset: number): void => {
        this.scrollAnchorChapterIndex = chapterIndex; this.scrollAnchorCharOffset = charOffset; this.scrollJumpRevision += 1;
      },
      clearEpubOpenWatchdog: (): void => { this.clearEpubOpenWatchdog(); },
      resolveActiveLocator: (): Locator | null => this.resolveActiveLocator(),
      applyCurrentConfig: (persist?: boolean, explicitDualCol?: ReaderDualColumnMode | null): void => { this.applyCurrentConfig(persist, explicitDualCol); },
      reconcileReaderLayout: (forceRelayout?: boolean): void => { this.reconcileReaderLayout(forceRelayout); },
      syncPurifiedStateFromEngine: (persist?: boolean, bumpRev?: boolean): void => { this.syncPurifiedStateFromEngine(persist, bumpRev); },
      syncUiFromEngine: (persist?: boolean): void => { this.syncUiFromEngine(persist); },
      scheduleProgressUpload: (): void => { this.scheduleProgressUpload(); },
      showBoundaryHint: (message: string): void => { this.showBoundaryHint(message); },
      hasAnyReaderOverlayOpen: (): boolean => this.hasAnyReaderOverlayOpen(),
      onStartTts: (chIdx: number, chTitle: string, chText: string, charOff: number, prov: TtsChapterProvider): void => {
        this.onStartTts(chIdx, chTitle, chText, charOff, prov);
      },
    };
  }

  private onTtsFollowChanged(): void {
    if (this.ttsFollowChapterIndex < 0 || this.ttsFollowCharOffset < 0 || !this.purifiedReady) {
      this.dualColumnRenderRev += 1;
      return;
    }
    const curState = this.purifiedEngine.getState();
    const curSlot = this.purifiedEngine.getFrameSlots().current;
    const curPages = curSlot !== null ? curSlot.pages : [];
    const inCurrentSpread = curState.currentChapterIndex === this.ttsFollowChapterIndex &&
      curPages.length > 0 &&
      this.ttsFollowCharOffset >= curPages[0].startCharOffset &&
      this.ttsFollowCharOffset < curPages[curPages.length - 1].endCharOffset;
    if (!inCurrentSpread && this.ttsFollowAutoTurn) {
      void this.purifiedEngine.goToChapter(this.ttsFollowChapterIndex, this.ttsFollowCharOffset).then(() => {
        this.syncPurifiedStateFromEngine(false, false);
        this.dualColumnRenderRev += 1;
      });
    } else {
      this.dualColumnRenderRev += 1;
    }
  }

  private onCustomThemesChanged(): void {
    if (this.pendingCustomTheme !== null && resolveActiveCustomTheme(`custom:${this.pendingCustomTheme.themeId}`, this.customThemes) !== null) {
      this.pendingCustomTheme = null;
    }
    if (this.themeWire.startsWith('custom:') && resolveActiveCustomTheme(this.themeWire, this.getEffectiveCustomThemes()) === null) {
      this.themeWire = 'sepia'; this.theme = 'sepia';
    }
    this.applyCurrentConfig(false);
  }

  private buildCurrentLayoutSpec(): ReaderLayoutSpec {
    return resolveReaderLayoutSpec({
      containerWidthVp: this.containerWidthVp, containerHeightVp: this.containerHeightVp,
      windowWidthVp: this.windowWidthVp, windowHeightVp: this.windowHeightVp,
      breakpoint: this.currentBreakpoint, dualColumnMode: this.currentDualColumnMode,
      pageTurnMode: this.pageTurnMode, readerKitEligible: false,
      fontSizeSp: this.fontSizePx, lineHeight: this.lineHeight,
      horizontalMarginVp: this.marginPx, paragraphSpacingEm: this.paragraphSpacingEm,
      firstLineIndent: this.firstLineIndent, fontFamily: this.fontFamily,
      themeSignature: `${this.themeWire}_${this.getEffectiveCustomThemes().length}`,
      safeTopVp: this.topSafeAreaVp, safeBottomVp: this.bottomSafeAreaVp,
      safeLeftVp: this.leftSafeAreaVp, safeRightVp: this.rightSafeAreaVp,
    });
  }

  private hydrateConfigFromSettings(): EpubRenderConfig {
    this.currentDualColumnMode = this.initialReaderSettings.dualColumnMode;
    const spec = this.buildCurrentLayoutSpec();
    this.layoutSpec = spec;
    this.activeRenderRoute = spec.renderRoute;
    this.lastAppliedLayoutSignature = spec.layoutSignature;
    const mapped = mapReaderSettingsToEpubRenderConfig(
      this.initialReaderSettings, spec.canUseDualColumn, this.flowMode,
      Math.max(0, Math.ceil(this.leftSafeAreaVp)), Math.max(0, Math.ceil(this.rightSafeAreaVp)), this.customThemes,
    );
    mapped.columnCount = spec.effectiveColumnCount;
    this.theme = mapped.theme;
    this.themeWire = mapped.themeWire ?? mapped.theme;
    if (!this.isCurrentThemeDark()) { this.lastDayTheme = this.themeWire; }
    this.fontSizePx = mapped.fontSizePx;
    this.lineHeight = mapped.lineHeight;
    this.marginPx = mapped.marginPx;
    this.paragraphSpacingEm = mapped.paragraphSpacingEm ?? 0.5;
    this.firstLineIndent = mapped.firstLineIndent !== false;
    this.fontFamily = mapped.fontFamily ?? 'system';
    this.pageTurnMode = mapped.pageTurnMode ?? 'slide';
    this.typographyMode = mapped.typographyMode ?? 'purified';
    this.flowMode = mapped.flow ?? (this.pageTurnMode === 'scroll' ? 'scrolled' : 'paginated');
    this.columnCount = spec.effectiveColumnCount;
    mapped.pageTurnMode = this.pageTurnMode;
    mapped.flow = this.flowMode;
    mapped.animated = this.pageTurnMode !== 'none';
    return mapped;
  }

  private hasAnyReaderOverlayOpen(): boolean {
    return this.showHud || this.activeSheet !== 'NONE' || this.lightboxImageRelPath.length > 0 ||
      this.longPressedParagraph !== null || this.creatingNoteTarget !== null ||
      this.editingHighlightTarget !== null || this.lookupResult !== null ||
      this.activeFootnotePopup !== null || this.markdownPreview.length > 0;
  }

  private showBoundaryHint(message: string): void {
    this.noticeBanner = message;
    if (this.noticeTimerId >= 0) { clearTimeout(this.noticeTimerId); }
    this.noticeTimerId = setTimeout(() => { this.noticeTimerId = -1; this.noticeBanner = ''; }, 1600);
  }

  private resolveActiveLocator(): Locator | null {
    return this.purifiedEngine.getCurrentLocator() ?? this.engine.getCurrentLocator();
  }

  private onReplaceRulesChanged(): void { this.applyReplaceRulesToPurifiedEngine(true); }

  private applyReplaceRulesToPurifiedEngine(reloadIfOpen: boolean): void {
    const scriptMode = sanitizeChineseConversionMode(this.initialReaderSettings.chineseConversionMode);
    const pair = this.controller.buildReplaceRuleTransforms(
      this.book, this.replaceRules, this.replaceRulesRevision, this.bookReplaceEnabled, scriptMode,
    );
    const changed = this.purifiedEngine.setReplaceRuleTransform(pair.revisionKey, pair.contentTransform, pair.titleTransform);
    if (reloadIfOpen && changed && this.purifiedReady) {
      const gen = this.controller.currentGeneration();
      this.purifiedEngine.reloadCurrentChapterForReplaceRules().then(() => {
        if (this.controller.isSessionValid(gen)) { this.syncPurifiedStateFromEngine(false); }
      }).catch(() => {});
    }
  }

  private ensureFontManagerLoaded(): void {
    if (this.fontManager !== null) { return; }
    try {
      const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.fontManager = new HarmonyCustomFontManager(hostContext.filesDir);
      this.fontManager.listFonts().then((fonts: CustomFontRecord[]) => {
        this.customFonts = fonts;
        this.reconcileReaderLayout(true);
      }).catch(() => {});
    } catch {
      // Ignore in previewer
    }
  }

  aboutToAppear(): void {
    this.periphery = new EpubReaderPeripheryController(this.createPeripheryHost());
    this.applyReplaceRulesToPurifiedEngine(false);
    this.activeBookId = this.book.bookId;
    this.hydrateConfigFromSettings();
    this.volumeKeyTurn = this.initialReaderSettings.volumeKeyTurn ?? false;
    this.volumeKeyInvert = this.initialReaderSettings.volumeKeyInvert ?? false;
    this.autoTurnIntervalSec = clampAutoTurnIntervalSec(this.initialReaderSettings.autoTurnIntervalSec);
    this.autoTurnPaused = false;
    this.periphery.syncAutoTurnTimer();
    applySystemBarTheme(this.theme === 'dark');
    this.syncImmersiveSystemBars();
    this.purifiedEngine.setImageAspectRatioProvider((relPath: string): number | null => this.illustrationCache.getAspectRatio(relPath));
    if (this.fontFamily.startsWith('custom:')) { this.ensureFontManagerLoaded(); }
    this.onRegisterOverlayDismiss((): boolean => this.periphery !== null ? this.periphery.handleOverlayDismiss() : false);
    if (this.webDavConfig !== null) {
      this.syncCoordinator = new SyncCoordinator(new StandardWebDavClient(this.webDavConfig));
      this.uploader = new DebouncedSyncUploader(this.syncCoordinator, 1500);
    } else {
      this.initialSyncDone = true;
    }
    this.prepareAndOpenEpub();
    this.periphery.loadAnnotationsForBook();
  }

  private onBookChanged(): void {
    if (this.book.bookId === this.activeBookId) { return; }
    this.controller.resetForBookSwitch();
    if (this.progressPersistTimer >= 0) {
      clearTimeout(this.progressPersistTimer); this.progressPersistTimer = -1;
      const lastLoc = this.resolveActiveLocator();
      if (lastLoc !== null) { this.onLocatorUpdated(lastLoc); }
    }
    if (this.prewarmTimer >= 0) { clearTimeout(this.prewarmTimer); this.prewarmTimer = -1; }
    if (this.resizeDebounceTimerId >= 0) { clearTimeout(this.resizeDebounceTimerId); this.resizeDebounceTimerId = -1; }
    this.activeBookId = this.book.bookId;
    this.showHud = false; this.activeSheet = 'NONE'; this.conflictLocator = null;
    this.initialSyncDone = this.syncCoordinator === null;
    this.hasUserNavigated = false; this.settledInitialCfi = '';
    this.engine.close();
    this.hydrateConfigFromSettings();
    this.prepareAndOpenEpub();
    this.periphery?.loadAnnotationsForBook();
  }

  private syncVolumeKeyBinding(): void {
    const hasBlockingOverlay = this.hasAnyReaderOverlayOpen() || this.conflictLocator !== null;
    this.volumeKeyController.syncState(this.volumeKeyTurn, this.volumeKeyInvert, false, hasBlockingOverlay, (forward: boolean) => {
      if (this.layoutSpec.renderRoute === 'DUAL_COLUMN_CANVAS') { this.dualColumnHandle.flipPage(forward); }
      else if (this.layoutSpec.renderRoute === 'SCROLL_WATERFALL') { this.hasUserNavigated = true; this.scrollListHandle.scrollViewport(forward); }
    });
  }

  private syncImmersiveSystemBars(): void {
    applyImmersiveSystemBars(shouldHideScrollSystemBars(this.pageTurnMode, this.showHud || this.activeSheet !== 'NONE'));
    this.syncVolumeKeyBinding();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.volumeKeyController.release();
    this.periphery?.dispose();
    this.controller.dispose();
    this.onRegisterOverlayDismiss(null);
    restoreAppSystemBarTheme();
    applyImmersiveSystemBars(false);
    applyWindowBrightness(-1);
    this.clearEpubOpenWatchdog();
    if (this.noticeTimerId >= 0) { clearTimeout(this.noticeTimerId); this.noticeTimerId = -1; }
    if (this.progressPersistTimer >= 0) { clearTimeout(this.progressPersistTimer); this.progressPersistTimer = -1; }
    if (this.prewarmTimer >= 0) { clearTimeout(this.prewarmTimer); this.prewarmTimer = -1; }
    if (this.resizeDebounceTimerId >= 0) { clearTimeout(this.resizeDebounceTimerId); this.resizeDebounceTimerId = -1; }
    if (this.hasUserNavigated) {
      const lastLoc = this.resolveActiveLocator();
      if (lastLoc !== null) { this.onLocatorUpdated(lastLoc); }
      const finalRec = this.periphery?.buildCurrentSyncRecord() ?? null;
      if (finalRec !== null && this.conflictLocator === null && this.uploader !== null) { this.uploader.flushNow(finalRec); }
    }
    if (this.uploader !== null) { this.uploader.close(); this.uploader = null; }
    this.illustrationCache.clear();
    if (this.lruManager !== null && this.pinnedCacheKey.length > 0) { this.lruManager.unpin(this.pinnedCacheKey); }
    this.purifiedEngine.close();
    this.engine.close();
  }

  private onBreakpointChanged(): void { this.onViewportChanged(); }
  private onAuditJumpSeqChanged(): void { this.periphery?.onAuditJumpSeqChanged(); }

  private onViewportChanged(): void {
    if (
      this.windowWidthVp > 0 && this.windowHeightVp > 0 &&
      (this.containerWidthVp <= 0 || this.containerHeightVp <= 0 ||
        (this.containerWidthVp > this.containerHeightVp) !== (this.windowWidthVp > this.windowHeightVp))
    ) {
      this.containerWidthVp = this.windowWidthVp; this.containerHeightVp = this.windowHeightVp;
    }
    this.reconcileReaderLayout(false);
  }

  private onRootAreaChanged(widthVp: number, heightVp: number): void {
    if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) || widthVp <= 0 || heightVp <= 0) { return; }
    if (Math.abs(widthVp - this.containerWidthVp) >= 1 || Math.abs(heightVp - this.containerHeightVp) >= 1) {
      this.containerWidthVp = widthVp; this.containerHeightVp = heightVp;
      this.reconcileReaderLayout(false);
    }
  }

  private updatePurifiedLayoutFromSpec(spec: ReaderLayoutSpec): void {
    if (!this.purifiedReady || spec.viewportWidthVp <= 0 || spec.viewportHeightVp <= 0) { return; }
    const fontCss = this.fontManager !== null
      ? this.fontManager.resolveCanvasFontFamily(this.fontFamily, this.customFonts)
      : ((this.fontFamily === 'serif' || this.fontFamily === 'kai') ? 'serif' : 'sans-serif');
    const baseConfig: TypographyConfig = createDefaultTypographyConfig(spec.effectiveColumnCount);
    baseConfig.firstLineIndentEm = this.firstLineIndent ? 2 : 0;
    baseConfig.fontFamilyCss = fontCss;
    const config = cloneTypographyConfig(
      baseConfig, this.fontSizePx, this.lineHeight, spec.effectiveColumnCount,
      Math.max(4, Math.round(this.fontSizePx * this.paragraphSpacingEm)), this.marginPx,
    );
    config.fontFamilyCss = fontCss; config.safeTopVp = this.topSafeAreaVp; config.safeBottomVp = this.bottomSafeAreaVp;
    const measurer = new CanvasTextMeasurer(this.measureOffscreenCanvas.getContext('2d'), this.fontSizePx, fontCss);
    this.purifiedEngine.updateLayout(spec.viewportWidthVp, spec.viewportHeightVp, measurer, config);
    this.syncPurifiedStateFromEngine(false);
    this.schedulePurifiedIllustrationsDecode();
    this.periphery?.publishAuditMeta();
  }

  private reconcileReaderLayout(forceRelayout: boolean = false): void {
    const nextSpec = this.buildCurrentLayoutSpec();
    if (!forceRelayout && nextSpec.layoutSignature === this.lastAppliedLayoutSignature) { return; }
    const prevRoute = this.activeRenderRoute;
    const nextRoute = nextSpec.renderRoute;
    let deferredSync = false;
    if (prevRoute === 'SCROLL_WATERFALL' && nextRoute !== 'SCROLL_WATERFALL' && this.purifiedReady) {
      this.syncPurifiedEngineToScrollCharOffset();
      this.syncPurifiedStateFromEngine(true);
    } else if (prevRoute !== 'SCROLL_WATERFALL' && nextRoute === 'SCROLL_WATERFALL' && this.purifiedReady) {
      const targetSpine = Math.max(0, this.currentSpineIndex);
      this.scrollAnchorChapterIndex = targetSpine;
      this.scrollAnchorCharOffset = this.purifiedEngine.getCurrentLocator()?.charOffset ?? 0;
      this.scrollJumpRevision += 1;
      if (this.purifiedEngine.getState().currentChapterIndex !== targetSpine) {
        deferredSync = true;
        void this.purifiedEngine.goToChapter(targetSpine, 0, null).then(() => {
          this.syncPurifiedStateFromEngine(false);
          this.updatePurifiedLayoutFromSpec(this.layoutSpec);
        });
      }
    }
    this.layoutSpec = nextSpec; this.columnCount = nextSpec.effectiveColumnCount;
    this.activeRenderRoute = nextRoute; this.lastAppliedLayoutSignature = nextSpec.layoutSignature;
    const prevCfg = this.engine.getState().renderConfig;
    const safeLeft = Math.max(0, Math.ceil(this.leftSafeAreaVp));
    const safeRight = Math.max(0, Math.ceil(this.rightSafeAreaVp));
    if (prevCfg.columnCount !== nextSpec.effectiveColumnCount || (prevCfg.safeInsetLeftPx ?? 0) !== safeLeft || (prevCfg.safeInsetRightPx ?? 0) !== safeRight) {
      prevCfg.columnCount = nextSpec.effectiveColumnCount; prevCfg.safeInsetLeftPx = safeLeft; prevCfg.safeInsetRightPx = safeRight;
      this.engine.updateRenderConfig(prevCfg);
    }
    if (!deferredSync && (nextRoute === 'DUAL_COLUMN_CANVAS' || nextRoute === 'SCROLL_WATERFALL')) {
      this.updatePurifiedLayoutFromSpec(nextSpec);
    }
  }

  private applyCurrentConfig(persistSettings: boolean = true, explicitDualColumnMode: ReaderDualColumnMode | null = null): void {
    if (explicitDualColumnMode !== null) { this.currentDualColumnMode = explicitDualColumnMode; }
    const spec = this.buildCurrentLayoutSpec();
    this.columnCount = spec.effectiveColumnCount;
    const matchedCustom = resolveActiveCustomTheme(this.themeWire, this.getEffectiveCustomThemes());
    applySystemBarTheme(this.isCurrentThemeDark());
    const cfg: EpubRenderConfig = createDefaultEpubRenderConfig(this.columnCount);
    if (matchedCustom !== null) {
      cfg.theme = matchedCustom.isDark ? 'dark' : 'sepia';
      cfg.themeWire = `custom:${matchedCustom.themeId}`;
      const customColors: EpubCustomThemeColors = {
        background: matchedCustom.backgroundHex, text: matchedCustom.textHex,
        secondary: matchedCustom.secondaryTextHex, accent: matchedCustom.accentHex, isDark: matchedCustom.isDark,
      };
      cfg.customThemeColors = customColors;
      this.theme = cfg.theme;
    } else {
      cfg.theme = this.theme; cfg.themeWire = this.theme; cfg.customThemeColors = null;
    }
    cfg.fontSizePx = this.fontSizePx; cfg.lineHeight = Math.max(1.2, Math.min(2.4, this.lineHeight));
    cfg.marginPx = Math.max(12, Math.min(40, Math.round(this.marginPx)));
    cfg.paragraphSpacingEm = Math.max(0.2, Math.min(1.2, this.paragraphSpacingEm));
    cfg.firstLineIndent = this.firstLineIndent; cfg.fontFamily = this.fontFamily;
    const fontSpec = this.fontManager !== null ? this.fontManager.resolveVirtualFontSpec(this.fontFamily, this.customFonts) : null;
    cfg.customFontUrl = fontSpec !== null ? fontSpec.url : undefined;
    cfg.customFontFormat = fontSpec !== null ? fontSpec.format : undefined;
    cfg.safeInsetLeftPx = Math.max(0, Math.ceil(this.leftSafeAreaVp));
    cfg.safeInsetRightPx = Math.max(0, Math.ceil(this.rightSafeAreaVp));
    cfg.pageTurnMode = this.pageTurnMode; cfg.typographyMode = this.typographyMode;
    cfg.flow = this.pageTurnMode === 'scroll' ? 'scrolled' : 'paginated';
    this.flowMode = cfg.flow; cfg.animated = this.pageTurnMode !== 'none';
    this.engine.updateRenderConfig(cfg);
    this.reconcileReaderLayout(true);
    if (persistSettings) {
      this.onReaderSettingsChanged({
        schemaVersion: this.initialReaderSettings.schemaVersion, theme: cfg.themeWire ?? this.theme,
        fontSizeSp: this.fontSizePx, lineHeightMultiplier: cfg.lineHeight,
        letterSpacingEm: this.initialReaderSettings.letterSpacingEm, paragraphSpacingDp: this.initialReaderSettings.paragraphSpacingDp,
        horizontalMarginDp: cfg.marginPx, paragraphSpacingEm: cfg.paragraphSpacingEm,
        firstLineIndent: cfg.firstLineIndent, fontFamily: this.fontFamily,
        pageTurnMode: this.pageTurnMode, typographyMode: this.typographyMode,
        dualColumnMode: this.currentDualColumnMode, ttsSpeechRate: this.initialReaderSettings.ttsSpeechRate,
        darkMode: this.initialReaderSettings.darkMode, keepScreenOn: this.initialReaderSettings.keepScreenOn,
        volumeKeyTurn: this.volumeKeyTurn, volumeKeyInvert: this.volumeKeyInvert,
        leftTapNextPage: this.initialReaderSettings.leftTapNextPage, preloadChapterCount: this.initialReaderSettings.preloadChapterCount,
        chineseConversionMode: this.initialReaderSettings.chineseConversionMode, tapZonePreset: this.initialReaderSettings.tapZonePreset,
        nineGridTapActions: this.initialReaderSettings.nineGridTapActions, autoTurnIntervalSec: this.autoTurnIntervalSec,
        featureModules: this.initialReaderSettings.featureModules, updatedAt: Date.now(),
      });
    }
  }

  private scheduleProgressUpload(): void {
    if (!this.initialSyncDone || !this.hasUserNavigated || this.conflictLocator !== null || this.uploader === null) { return; }
    const rec = this.periphery?.buildCurrentSyncRecord() ?? null;
    if (rec !== null) { this.uploader.scheduleUpload(rec); }
  }

  private syncUiFromEngine(_persistProgress: boolean = false): void {
    const s = this.engine.getState();
    this.tocItems = s.tocItems.length > 0 ? s.tocItems : (s.epubPackage !== null ? s.epubPackage.toc : []);
    this.highlightCount = s.highlights.length;
    this.highlights = [...s.highlights];
  }

  private scheduleDebouncedPurifiedProgressPersist(): void {
    if (this.progressPersistTimer >= 0) { clearTimeout(this.progressPersistTimer); }
    this.progressPersistTimer = setTimeout(() => {
      this.progressPersistTimer = -1;
      const curLoc = this.resolveActiveLocator();
      if (curLoc !== null) { this.onLocatorUpdated(curLoc); }
    }, 350);
  }

  private onDualColumnPageStepped(): void {
    this.hasUserNavigated = true;
    if (this.showHud || this.activeSheet !== 'NONE') {
      this.syncPurifiedStateFromEngine(true, false);
    } else {
      this.scheduleDebouncedPurifiedProgressPersist();
      const slots = this.purifiedEngine.getFrameSlots();
      const hasImages =
        (slots.current !== null && slots.current.pages.some((p) => (p.images?.length ?? 0) > 0)) ||
        (slots.next !== null && slots.next.pages.some((p) => (p.images?.length ?? 0) > 0)) ||
        (slots.prev !== null && slots.prev.pages.some((p) => (p.images?.length ?? 0) > 0));
      if (hasImages) { this.schedulePurifiedIllustrationsDecode(); }
    }
    this.scheduleProgressUpload();
    this.periphery?.publishAuditMeta();
  }

  private syncPurifiedStateFromEngine(persistProgress: boolean = false, bumpDualColumnRev: boolean = true): void {
    const s = this.purifiedEngine.getState();
    const loc = this.purifiedEngine.getCurrentLocator();
    this.chapterTitle = s.currentChapterTitle;
    this.currentSpineIndex = s.currentChapterIndex;
    this.pageInChapter = Math.max(1, getCurrentSpreadNumber(s)) - 1;
    this.totalPagesInChapter = Math.max(1, getTotalSpreads(s));
    this.bookFraction = loc !== null ? loc.progressRatio : this.bookFraction;
    if (bumpDualColumnRev) { this.dualColumnRenderRev += 1; }
    if (loc !== null && loc.epubCfi !== undefined && loc.epubCfi !== null) { this.currentCfi = loc.epubCfi; }
    hilog.info(EPUB_HILOG_DOMAIN, EPUB_HILOG_TAG, 'onRelocate(spine=%{public}d, page=%{public}d/%{public}d, frac=%{public}s, title=%{public}s)',
      this.currentSpineIndex, this.pageInChapter, this.totalPagesInChapter, this.bookFraction.toFixed(4), this.chapterTitle);
    if (persistProgress) { this.scheduleDebouncedPurifiedProgressPersist(); }
    this.refreshSelectionRectsForCurrentSpread();
    this.schedulePurifiedIllustrationsDecode();
    this.periphery?.publishAuditMeta();
  }

  private resolveSelectionCanvasWidthVp(): number {
    if (this.layoutSpec.viewportWidthVp > 0) {
      return this.layoutSpec.viewportWidthVp;
    }
    if (this.readerAreaWidthVp > 0) {
      return this.readerAreaWidthVp;
    }
    return this.windowWidthVp;
  }

  private refreshSelectionRectsForCurrentSpread(): void {
    const curSel = this.longPressedParagraph;
    if (curSel === null) {
      return;
    }
    const s = this.purifiedEngine.getState();
    const widthVp: number = this.resolveSelectionCanvasWidthVp();
    const nextRects: SelectionRectVp[] = computeSelectionRectsOnSpread(
      s.frameSlots.current, s.typography, widthVp, curSel.startCharOffset, curSel.endCharOffset,
    );
    if (nextRects.length > 0) {
      this.selectionRects = nextRects;
    } else {
      this.longPressedParagraph = null;
      this.activeFootnoteForSelection = null;
      this.selectionRects = [];
      this.isDraggingSelection = false;
      this.selectionAnchorOffset = -1;
    }
  }

  private resolveSelectionCanvasHeightVp(): number {
    if (this.layoutSpec.viewportHeightVp > 0) {
      return this.layoutSpec.viewportHeightVp;
    }
    if (this.containerHeightVp > 0) {
      return this.containerHeightVp;
    }
    return this.windowHeightVp;
  }

  private maybeAutoTurnNextPageForSelection(xVp: number, yVp: number, isForward: boolean): void {
    if (!isForward) {
      return;
    }
    const nowMs: number = Date.now();
    if (nowMs - this.lastAutoSelectionPageTurnMs < 750) {
      return;
    }
    const s = this.purifiedEngine.getState();
    const widthVp: number = this.resolveSelectionCanvasWidthVp();
    const heightVp: number = this.resolveSelectionCanvasHeightVp();
    if (shouldAutoTurnNextPageForSelection(
      s.frameSlots.current, s.currentChapterText, s.typography, widthVp, heightVp, xVp, yVp,
    )) {
      this.lastAutoSelectionPageTurnMs = nowMs;
      this.periphery?.extendSelectionNextPage();
    }
  }

  private async schedulePurifiedIllustrationsDecode(): Promise<void> {
    if (this.extractedDir.length === 0) { return; }
    const decodeRes = await decodeEpubSlotIllustrations(this.purifiedEngine, this.illustrationCache);
    if (decodeRes.anyDecoded || decodeRes.aspectChanged) {
      if (decodeRes.aspectChanged) { await this.purifiedEngine.repaginateForUpdatedImages(); }
      this.syncPurifiedStateFromEngine(false);
      this.dualColumnRenderRev += 1;
    }
  }

  private clearEpubOpenWatchdog(): void {
    if (this.epubOpenWatchdogTimerId >= 0) { clearTimeout(this.epubOpenWatchdogTimerId); this.epubOpenWatchdogTimerId = -1; }
  }

  private async prepareAndOpenEpub(): Promise<void> {
    const gen = this.controller.currentGeneration();
    const openingBookId = this.book.bookId;
    this.epubOpenCompleted = false; this.epubLoadError = '';
    this.clearEpubOpenWatchdog();
    this.epubOpenWatchdogTimerId = setTimeout(() => {
      this.epubOpenWatchdogTimerId = -1;
      if (!this.disposed && this.controller.isSessionValid(gen) && !this.epubOpenCompleted) {
        this.isExtracting = false; this.epubOpenCompleted = true;
        if (!this.purifiedReady && this.epubLoadError.length === 0) { this.epubLoadError = '章节解析或排版超时，请重试或返回书架'; }
      }
    }, 8000);
    const safeLeft = Math.max(0, Math.ceil(this.leftSafeAreaVp));
    const safeRight = Math.max(0, Math.ceil(this.rightSafeAreaVp));
    const initialCfg: EpubRenderConfig = mapReaderSettingsToEpubRenderConfig(
      this.initialReaderSettings, this.layoutSpec.canUseDualColumn, this.flowMode, safeLeft, safeRight, this.customThemes,
    );
    initialCfg.theme = this.theme; initialCfg.fontSizePx = this.fontSizePx;
    initialCfg.columnCount = this.columnCount; initialCfg.safeInsetLeftPx = safeLeft; initialCfg.safeInsetRightPx = safeRight;
    this.engine.updateRenderConfig(initialCfg);
    try {
      const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const extracted = await extractAndParseEpubArchive(
        this.book.bookId, this.book.localPath ?? '', hostContext.cacheDir,
        (extracting: boolean) => { this.isExtracting = extracting; },
        (): boolean => this.controller.isSessionValid(gen) && this.activeBookId === openingBookId,
        this.book.format, this.book.title,
      );
      if (extracted === null) { return; }
      if (extracted.safeKey.length > 0) { this.pinnedCacheKey = extracted.safeKey; }
      if (extracted.lruManager !== null) { this.lruManager = extracted.lruManager; }
      if (extracted.extractedDir.length > 0) { this.extractedDir = extracted.extractedDir; }
      const parsedPkg = extracted.parsedPkg;
      let effectiveBook: Book = this.book;
      if (parsedPkg !== null && this.extractedDir.length > 0 && this.book.format !== 'EPUB') {
        const resolvedTitle = parsedPkg.title.trim().length > 0 ? parsedPkg.title.trim() : this.book.title;
        const resolvedAuthor = parsedPkg.author.trim().length > 0 ? parsedPkg.author.trim() : this.book.author;
        const existingCover = this.book.coverUri ?? null;
        const cachedCover = (existingCover === null || existingCover.trim().length === 0)
          ? cacheCoverFromExtractedDir(hostContext.filesDir, this.book.bookId, this.extractedDir, parsedPkg) : existingCover;
        if (resolvedTitle !== this.book.title || resolvedAuthor !== this.book.author || (cachedCover !== null && cachedCover !== existingCover) || parsedPkg.spine.length > this.book.totalChapters) {
          effectiveBook = {
            bookId: this.book.bookId, format: this.book.format, title: resolvedTitle, author: resolvedAuthor,
            coverUri: cachedCover ?? existingCover, sourceType: this.book.sourceType, localPath: this.book.localPath,
            fileSize: this.book.fileSize, partialHash: this.book.partialHash, charset: this.book.charset,
            bookUrl: this.book.bookUrl,
            totalChapters: Math.max(this.book.totalChapters, parsedPkg.spine.length),
            addedAt: this.book.addedAt, lastReadAt: this.book.lastReadAt, progressRatio: this.book.progressRatio,
            currentLocator: this.book.currentLocator, groupName: this.book.groupName, inBookshelf: this.book.inBookshelf,
            isPinned: this.book.isPinned, chapterRegexOverride: this.book.chapterRegexOverride,
          };
          await this.persistenceCoordinator?.upsertBook(effectiveBook);
          this.onBookMetadataUpdated(effectiveBook);
        }
      }
      this.engine.updateRenderConfig(initialCfg);
      this.engine.openWithPackage(effectiveBook, parsedPkg, effectiveBook.currentLocator ?? null, []);
      this.syncUiFromEngine(false);
      if (parsedPkg !== null && parsedPkg.spine.length > 0 && this.extractedDir.length > 0) {
        const titles = buildEpubSpineChapterTitles(parsedPkg);
        const source = new EpubStructuredChapterSource(this.extractedDir, parsedPkg, titles);
        this.purifiedSource = source;
        await this.purifiedEngine.openWithStructuredChapters(effectiveBook, titles, source, effectiveBook.currentLocator ?? null);
        this.purifiedReady = true;
        this.syncPurifiedStateFromEngine(false);
        this.openedSpineIndexSnapshot = this.currentSpineIndex;
        this.reconcileReaderLayout(true);
      } else {
        this.purifiedReady = false; this.openedSpineIndexSnapshot = this.currentSpineIndex;
        this.epubLoadError = `未能解析 ${this.book.format} 章节结构，请重试或返回书架`;
      }
      this.epubOpenCompleted = true;
      await this.periphery?.syncInitialCloudBook(gen);
      this.initialSyncDone = true;
    } catch (err) {
      this.isExtracting = false; this.epubOpenCompleted = true; this.purifiedReady = false; this.initialSyncDone = true;
      const msg = err instanceof Error ? err.message : '';
      this.epubLoadError = msg.length > 0 ? `${this.book.format} 加载失败：${msg}` : '书籍资源解析失败，请重试';
      this.engine.updateRenderConfig(initialCfg);
      this.engine.openWithPackage(this.book, null, this.book.currentLocator ?? null, []);
      this.syncUiFromEngine(false);
    } finally {
      this.clearEpubOpenWatchdog();
      if (!this.disposed && this.controller.isSessionValid(gen)) { this.isExtracting = false; this.epubOpenCompleted = true; }
    }
  }

  private syncPurifiedEngineToScrollCharOffset(): void {
    const ch = this.scrollAnchorChapterIndex >= 0 ? this.scrollAnchorChapterIndex : this.purifiedEngine.getState().currentChapterIndex;
    if (!this.purifiedEngine.syncScrollLocatorLightweight(ch, this.scrollAnchorCharOffset)) { return; }
    const s = this.purifiedEngine.getState();
    const loc = this.purifiedEngine.getCurrentLocator();
    if (this.currentSpineIndex !== s.currentChapterIndex) { this.currentSpineIndex = s.currentChapterIndex; }
    if (this.chapterTitle !== s.currentChapterTitle) { this.chapterTitle = s.currentChapterTitle; }
    if (loc !== null) {
      if (Math.abs(this.bookFraction - loc.progressRatio) >= 0.0001) { this.bookFraction = loc.progressRatio; }
      if (loc.epubCfi !== undefined && loc.epubCfi !== null && this.currentCfi !== loc.epubCfi) { this.currentCfi = loc.epubCfi; }
      this.onLocatorUpdated(loc);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.layoutSpec.renderRoute === 'DUAL_COLUMN_CANVAS' && this.purifiedReady) {
        HarmonyDualColumnPageHost({
          engine: this.purifiedEngine,
          hostHandle: this.dualColumnHandle,
          illustrationCache: this.illustrationCache,
          renderRevision: this.dualColumnRenderRev,
          annotationRevision: this.annotationRevision,
          pageTurnMode: this.pageTurnMode,
          palette: resolveTxtThemePalette(this.themeWire, this.getEffectiveCustomThemes()),
          themeSignature: `${this.themeWire}_${this.getEffectiveCustomThemes().length}`,
          typographySignature: `${this.fontSizePx}_${this.lineHeight}_${this.marginPx}_${this.paragraphSpacingEm}_${this.firstLineIndent}_${this.fontFamily}_${this.layoutSpec.effectiveColumnCount}`,
          layoutSignature: this.layoutSpec.layoutSignature,
          leftTapNextPage: this.initialReaderSettings.leftTapNextPage ?? false,
          highlightNotes: reanchorChapterHighlights(this.purifiedEngine.getState().currentChapterText, this.highlightNotes, this.purifiedEngine.getState().currentChapterIndex),
          searchPulseChapter: -1, searchPulseStart: -1, searchPulseEnd: -1,
          ttsHighlightChapter: this.ttsFollowChapterIndex,
          ttsHighlightStart: this.ttsFollowCharOffset,
          ttsHighlightEnd: this.ttsFollowEndOffset,
          hasOverlayOpen: (): boolean => this.hasAnyReaderOverlayOpen(),
          onTapAction: (action: ReaderTapAction) => {
            if (action === 'DISMISS_OVERLAY') { this.showHud = false; this.activeSheet = 'NONE'; this.longPressedParagraph = null; }
            else if (action === 'TOGGLE_HUD') { this.syncPurifiedStateFromEngine(false, false); this.showHud = true; }
          },
          onAreaMeasured: (w: number, _h: number) => {
            const changed: boolean = Math.abs(w - this.readerAreaWidthVp) >= 0.5;
            this.readerAreaWidthVp = w;
            if (changed && this.longPressedParagraph !== null) {
              this.refreshSelectionRectsForCurrentSpread();
            }
          },
          onDidStepPage: (_forward: boolean) => { this.onDualColumnPageStepped(); },
          onBoundaryHit: (isFirst: boolean) => {
            const curState = this.purifiedEngine.getState();
            const atRealBoundary = isFirst
              ? (curState.currentChapterIndex <= 0 && curState.currentPageIndex <= 0)
              : (
                (curState.chapters.length === 0 || curState.currentChapterIndex >= curState.chapters.length - 1) &&
                (curState.pages.length === 0 || curState.currentPageIndex + curState.typography.columnCount >= curState.pages.length)
              );
            if (atRealBoundary) {
              this.showBoundaryHint(isFirst ? '已是第一页' : '已是最后一页');
            } else {
              this.hasUserNavigated = true;
              const stepPromise = isFirst ? this.purifiedEngine.previousPage() : this.purifiedEngine.nextPage();
              void stepPromise.then(() => {
                if (this.disposed) { return; }
                this.syncPurifiedStateFromEngine(true);
                this.dualColumnRenderRev += 1;
              });
            }
          },
          onOpenLightbox: (relPath: string, altText: string) => { this.lightboxImageRelPath = relPath; this.lightboxImageAltText = altText; },
          onTapHighlight: (hlHit: HighlightNoteRecord) => {
            this.showHud = false;
            this.activeSheet = 'NONE';
            this.editingHighlightTarget = hlHit;
          },
          onLongPressPoint: (xVp: number, yVp: number) => {
            if (this.hasAnyReaderOverlayOpen()) { return; }
            const s = this.purifiedEngine.getState();
            const widthVp = this.resolveSelectionCanvasWidthVp();
            const target = hitTestWordOrPhraseOnSpread(
              s.frameSlots.current, s.currentChapterText, s.typography, widthVp, xVp, yVp,
            );
            if (target !== null) {
              this.showHud = false;
              this.activeSheet = 'NONE';
              const anchorIdx = hitTestCharOffsetOnSpread(
                s.frameSlots.current, s.currentChapterText, s.typography, widthVp, xVp, yVp,
              );
              this.selectionAnchorOffset = anchorIdx >= 0 ? anchorIdx : target.startCharOffset;
              this.isDraggingSelection = true;
              this.longPressedParagraph = target;
              this.activeFootnoteForSelection = this.periphery !== null ? this.periphery.resolveFootnoteForSelection(target.quoteText) : null;
              this.selectionRects = computeSelectionRectsOnSpread(
                s.frameSlots.current, s.typography, widthVp, target.startCharOffset, target.endCharOffset,
              );
            }
          },
          onLongPressMovePoint: (xVp: number, yVp: number) => {
            if (this.selectionAnchorOffset < 0) { return; }
            const s = this.purifiedEngine.getState();
            const widthVp = this.resolveSelectionCanvasWidthVp();
            const hitIdx = hitTestCharOffsetOnSpread(
              s.frameSlots.current, s.currentChapterText, s.typography, widthVp, xVp, yVp,
            );
            if (hitIdx >= 0) {
              const updated = buildSelectionTargetFromOffsets(
                s.frameSlots.current, s.currentChapterText, this.selectionAnchorOffset, hitIdx, xVp, yVp,
              );
              if (updated !== null) {
                this.longPressedParagraph = updated;
                this.activeFootnoteForSelection = this.periphery !== null ? this.periphery.resolveFootnoteForSelection(updated.quoteText) : null;
                this.selectionRects = computeSelectionRectsOnSpread(
                  s.frameSlots.current, s.typography, widthVp, updated.startCharOffset, updated.endCharOffset,
                );
                this.maybeAutoTurnNextPageForSelection(xVp, yVp, hitIdx >= this.selectionAnchorOffset);
              }
            }
          },
          onLongPressEnd: () => {
            this.isDraggingSelection = false;
            this.selectionAnchorOffset = -1;
            this.lastAutoSelectionPageTurnMs = 0;
          },
        })
      } else if (this.purifiedReady) {
        HarmonyScrollListReader({
          engine: this.purifiedEngine,
          scrollHandle: this.scrollListHandle,
          bookTitle: this.book.title,
          chapterIndex: this.purifiedEngine.getState().currentChapterIndex,
          chapterTitle: this.chapterTitle,
          chapterText: this.purifiedEngine.getState().currentChapterText,
          progressLabel: `${Math.max(0, Math.min(100, Math.round((this.purifiedEngine.getCurrentLocator()?.progressRatio ?? 0) * 100)))}%`,
          typography: this.purifiedEngine.getState().typography,
          palette: resolveTxtThemePalette(this.themeWire, this.getEffectiveCustomThemes()),
          initialCharOffset: this.purifiedEngine.getCurrentLocator()?.charOffset ?? 0,
          scrollJumpRevision: this.scrollJumpRevision,
          extractedDir: this.extractedDir,
          hasOverlayOpen: (): boolean => this.hasAnyReaderOverlayOpen(),
          onTapAction: (action: ReaderTapAction) => {
            if (action === 'DISMISS_OVERLAY') { this.showHud = false; this.activeSheet = 'NONE'; this.longPressedParagraph = null; }
            else if (action === 'TOGGLE_HUD') { this.showHud = true; }
          },
          onScrollSyncCharOffset: (chIdx: number, charOff: number) => {
            this.scrollAnchorChapterIndex = chIdx; this.scrollAnchorCharOffset = charOff;
            this.syncPurifiedEngineToScrollCharOffset();
          },
          onAreaMeasured: (_w: number, _h: number) => {},
          onOpenLightbox: (relPath: string, altText: string) => { this.lightboxImageRelPath = relPath; this.lightboxImageAltText = altText; },
        })
      } else if (!this.isExtracting && this.epubOpenCompleted) {
        ReaderErrorFallbackView({
          title: this.book.title,
          author: this.book.author,
          message: this.epubLoadError.length > 0
            ? this.epubLoadError
            : ((this.book.localPath && this.book.localPath.length > 0)
                ? '章节资源暂不可用，请重试加载或返回书架'
                : '请先通过书架顶部的“导入书籍”导入本地 .epub 文件后再打开阅读'),
          showRetry: Boolean(this.book.localPath && this.book.localPath.length > 0),
          bgHex: this.getThemeBackgroundHex(),
          textHex: resolveTxtThemePalette(this.themeWire, this.customThemes).textHex,
          metaHex: resolveTxtThemePalette(this.themeWire, this.customThemes).metaHex,
          dividerHex: resolveTxtThemePalette(this.themeWire, this.customThemes).dividerHex,
          onRetry: () => { this.epubLoadError = ''; void this.prepareAndOpenEpub(); },
          onBack: () => { this.onBack(); },
        })
      }

      if (
        this.epubLoadError.length === 0 &&
        (
          this.isExtracting ||
          (!this.purifiedReady && !this.epubOpenCompleted) ||
          (this.purifiedReady && (this.containerWidthVp <= 0 || this.containerHeightVp <= 0))
        )
      ) {
        Column() {
          ReaderLoadingOverlay({
            message: this.isExtracting ? '正在解析书籍资源…' : '正在排版章节…',
            bgHex: this.getThemeBackgroundHex(),
            textHex: resolveTxtThemePalette(this.themeWire, this.customThemes).textHex,
            metaHex: resolveTxtThemePalette(this.themeWire, this.customThemes).metaHex,
            dividerHex: resolveTxtThemePalette(this.themeWire, this.customThemes).dividerHex,
            isDark: this.isCurrentThemeDark(),
            onBack: () => { this.onBack(); },
          })
        }
        .width('100%')
        .height('100%')
        .transition(
          this.reduceMotion
            ? TransitionEffect.IDENTITY
            : TransitionEffect.asymmetric(
                TransitionEffect.IDENTITY,
                TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.FastOutSlowIn }),
              ),
        )
      }

      EpubReaderOverlaysHost({
        book: this.book, webDavConfig: this.webDavConfig,
        topSafeAreaVp: this.topSafeAreaVp, bottomSafeAreaVp: this.bottomSafeAreaVp,
        noticeBanner: this.noticeBanner, conflictLocator: this.conflictLocator,
        conflictDeviceName: this.conflictDeviceName, conflictChapterLabel: this.conflictChapterLabel,
        conflictUpdatedAt: this.conflictUpdatedAt, showHud: this.showHud, activeSheet: this.activeSheet,
        chapterTitle: this.chapterTitle, bookFraction: this.bookFraction,
        pageInChapter: this.pageInChapter, totalPagesInChapter: this.totalPagesInChapter,
        themeWire: this.themeWire, isThemeDark: this.isCurrentThemeDark(),
        effectiveCustomThemes: this.getEffectiveCustomThemes(), featureModules: this.featureModules(),
        windowBrightness: this.windowBrightness, fontSizePx: this.fontSizePx, marginPx: this.marginPx,
        lineHeight: this.lineHeight, paragraphSpacingEm: this.paragraphSpacingEm,
        firstLineIndent: this.firstLineIndent, fontFamily: this.fontFamily, customFonts: this.customFonts,
        layoutSpec: this.layoutSpec, pageTurnMode: this.pageTurnMode, dualColumnMode: this.currentDualColumnMode, tocItems: this.tocItems,
        currentSpineIndex: this.currentSpineIndex, highlights: this.highlights, bookmarks: this.bookmarks,
        highlightNotes: this.highlightNotes, purifiedReady: this.purifiedReady,
        searchQuery: this.searchQuery, searchResults: this.searchResults,
        isSearching: this.isSearching, hasSearched: this.hasSearched,
        jumpBackStack: this.jumpBackStack, autoTurnIntervalSec: this.autoTurnIntervalSec,
        autoTurnPaused: this.autoTurnPaused, extractedDir: this.extractedDir,
        longPressedParagraph: this.longPressedParagraph, selectionRects: this.selectionRects,
        isDraggingSelection: this.isDraggingSelection,
        activeFootnoteForSelection: this.activeFootnoteForSelection, activeFootnotePopup: this.activeFootnotePopup,
        creatingNoteTarget: this.creatingNoteTarget, editingHighlightTarget: this.editingHighlightTarget,
        lookupResult: this.lookupResult, lightboxImageRelPath: this.lightboxImageRelPath,
        lightboxImageAltText: this.lightboxImageAltText, markdownPreview: this.markdownPreview,
        engine: this.engine, purifiedEngine: this.purifiedEngine, periphery: this.periphery,
        onUpsertCustomTheme: this.onUpsertCustomTheme !== null
          ? (saved: CustomThemeRecord) => { this.pendingCustomTheme = saved; this.onUpsertCustomTheme?.(saved); }
          : null,
        onDeleteCustomTheme: this.onDeleteCustomTheme !== null
          ? (themeId: string) => {
            if (this.pendingCustomTheme !== null && this.pendingCustomTheme.themeId === themeId) { this.pendingCustomTheme = null; }
            this.onDeleteCustomTheme?.(themeId);
          }
          : null,
        onSelectSheet: (sheet: ReaderHudSheet) => {
          this.activeSheet = sheet;
          if (sheet === 'TYPOGRAPHY' && this.featureModules().statsAndCustomStylingEnabled) { this.ensureFontManagerLoaded(); }
        },
        onDismissHud: () => { this.showHud = false; this.activeSheet = 'NONE'; },
        onBack: () => { this.onBack(); },
        onEditHighlightNote: (rec: HighlightNoteRecord) => { this.editingHighlightTarget = rec; },
        onOpenReplaceRulesClick: () => { this.showHud = false; this.activeSheet = 'NONE'; this.onOpenReplaceRulesClick(); },
        onDismissFootnote: () => { this.activeFootnotePopup = null; },
        onDismissCreatingNote: () => { this.creatingNoteTarget = null; },
        onDismissEditingHighlight: () => { this.editingHighlightTarget = null; },
        onDismissLightbox: () => { this.lightboxImageRelPath = ''; this.lightboxImageAltText = ''; },
        onDismissMarkdown: () => { this.markdownPreview = ''; },
        onShowBoundaryHint: (msg: string) => { this.showBoundaryHint(msg); },
        onDragSelectionHandle: (isStartHandle: boolean, xVp: number, yVp: number) => {
          const curSel = this.longPressedParagraph;
          if (curSel === null) { return; }
          const s = this.purifiedEngine.getState();
          const widthVp = this.resolveSelectionCanvasWidthVp();
          const updated = updateSelectionEndpointFromPoint(
            curSel, isStartHandle, s.frameSlots.current, s.currentChapterText, s.typography, widthVp, xVp, yVp,
          );
          this.longPressedParagraph = updated;
          this.activeFootnoteForSelection = this.periphery !== null ? this.periphery.resolveFootnoteForSelection(updated.quoteText) : null;
          this.selectionRects = computeSelectionRectsOnSpread(
            s.frameSlots.current, s.typography, widthVp, updated.startCharOffset, updated.endCharOffset,
          );
          this.maybeAutoTurnNextPageForSelection(xVp, yVp, !isStartHandle || updated.endCharOffset > curSel.endCharOffset);
        },
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getThemeBackgroundHex())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .focusable(true)
    .defaultFocus(true)
    .onAreaChange((_oldArea: Area, newArea: Area) => { this.onRootAreaChanged(Number(newArea.width), Number(newArea.height)); })
    .onKeyEvent((event: KeyEvent) => { this.periphery?.handleKeyEvent(event); })
  }
}
