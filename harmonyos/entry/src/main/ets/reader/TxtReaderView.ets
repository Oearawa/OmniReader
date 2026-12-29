import { common } from '@kit.AbilityKit';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  FeatureModuleConfig,
  HighlightNoteRecord,
  Locator,
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  ReaderSettings,
  ReaderTapAction,
  ReaderThemeMode,
  ReadingJumpPoint,
  ReplaceRuleRecord,
  clampAutoTurnIntervalSec,
  createDefaultReaderSettings,
  resolveActiveCustomTheme,
  sanitizeChineseConversionMode,
  sanitizeFeatureModuleConfig,
  sanitizeFontFamilyWire,
  sanitizeReaderSettings,
} from 'core_model';
import {
  DebouncedSyncUploader,
  StandardWebDavClient,
  SyncCoordinator,
  WebDavConfig,
} from 'core_sync';
import {
  BookSearchHit,
  ChapterIndex,
  TxtReaderEngine,
  TypographyConfig,
  cloneTypographyConfig,
  createDefaultTypographyConfig,
  getCurrentSpreadNumber,
  getTotalSpreads,
} from 'engine_reader';
import { BREAKPOINT_STORAGE_KEY, BreakpointType } from '../common/BreakpointSystem';
import { OMNI_REDUCE_MOTION_STORAGE_KEY } from '../common/OmniDesignTokens';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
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
import { HarmonyCustomFontManager } from './HarmonyCustomFontManager';
import { HarmonyDualColumnHostHandle, HarmonyDualColumnPageHost } from './HarmonyDualColumnPageHost';
import { HarmonyScrollListHandle, HarmonyScrollListReader } from './HarmonyScrollListReader';
import { HarmonyVolumeKeyController } from './HarmonyVolumeKeyController';
import { AUDIT_JUMP_SEQ_KEY } from './OmniAuditBridge';
import { buildReaderReplaceRuleTransforms } from './ReaderAnnotationActions';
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
  ChapterWindowSwitchCoordinator,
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
import {
  buildSanitizedTxtReaderSettings,
} from './TxtReaderLocalHelpers';
import { TxtReaderOverlaysHost } from './TxtReaderOverlaysHost';
import { TxtReaderPeripheryController, TxtReaderPeripheryHost } from './TxtReaderPeripheryController';
import { ReaderHudSheet } from './WeReadReaderHud';

export type PageTurnMode = ReaderPageTurnMode;

@Component
export struct TxtReaderView {
  @Prop @Watch('onBookChanged') book: Book;
  @Prop fallbackSampleText: string = '';
  @Prop webDavConfig: WebDavConfig | null = null;
  @Prop initialPageTurnMode: ReaderPageTurnMode = 'slide';
  @Prop initialReaderSettings: ReaderSettings = createDefaultReaderSettings();
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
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
  onPromoteToBookshelf: () => void = () => {};
  onBack: () => void = () => {};
  onBookMetadataUpdated: (updated: Book) => void = () => {};
  onLocatorUpdated: (locator: Locator) => void = () => {};
  onPageTurnModeChanged: (mode: ReaderPageTurnMode) => void = () => {};
  onReaderSettingsChanged: (settings: ReaderSettings) => void = () => {};
  onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => void = () => {};
  onStartTts: (
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider,
  ) => void = () => {};

  @StorageProp(BREAKPOINT_STORAGE_KEY) @Watch('onBreakpointChanged') currentBreakpoint: BreakpointType = 'sm';
  @StorageProp(WINDOW_WIDTH_VP_KEY) @Watch('onViewportChanged') windowWidthVp: number = 0;
  @StorageProp(WINDOW_HEIGHT_VP_KEY) @Watch('onViewportChanged') windowHeightVp: number = 0;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) @Watch('onViewportChanged') topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) @Watch('onViewportChanged') bottomSafeAreaVp: number = 0;
  @StorageProp(AUDIT_JUMP_SEQ_KEY) @Watch('onAuditJumpSeqChanged') private auditJumpSeq: number = 0;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) private reduceMotion: boolean = false;

  @State @Watch('syncVolumeKeyBinding') private showOnlineCacheDrawer: boolean = false;
  @State private isBookInShelf: boolean = true;
  @State @Watch('syncVolumeKeyBinding') private showTrialShelfDialog: boolean = false;
  @State private chapterLoadError: string = '';
  @State private searchingSwitchSources: boolean = false;
  @State private dualColumnRenderRev: number = 0;
  @State private selectedCharsetOverride: string = '';
  @State private cachedChapterIndices: Set<number> = new Set<number>();
  @State private pendingCustomTheme: CustomThemeRecord | null = null;
  @State private isSwitchingChapter: boolean = false;
  @State private scrollJumpRevision: number = 0;
  @State private containerWidthVp: number = 0;
  @State private containerHeightVp: number = 0;
  @State private dualColumnMode: ReaderDualColumnMode = 'auto';
  @State private layoutSpec: ReaderLayoutSpec = resolveReaderLayoutSpec({
    containerWidthVp: 0, containerHeightVp: 0, windowWidthVp: 360, windowHeightVp: 800,
    breakpoint: 'sm', dualColumnMode: 'auto', pageTurnMode: 'slide', readerKitEligible: false,
    fontSizeSp: 18, lineHeight: 1.7, horizontalMarginVp: 24, paragraphSpacingEm: 0.5,
    firstLineIndent: true, fontFamily: 'system', themeSignature: 'sepia_0',
    safeTopVp: 0, safeBottomVp: 0, safeLeftVp: 0, safeRightVp: 0,
  });
  @State @Watch('syncVolumeKeyBinding') volumeKeyTurn: boolean = false;
  @State @Watch('syncVolumeKeyBinding') volumeKeyInvert: boolean = false;
  @State @Watch('syncImmersiveSystemBars') showHud: boolean = false;
  @State @Watch('syncImmersiveSystemBars') activeSheet: ReaderHudSheet = 'NONE';
  @State windowBrightness: number = 0.7;
  @State horizontalMarginVp: number = 24;
  @State lastDayTheme: ReaderThemeMode = 'sepia';
  @State @Watch('syncVolumeKeyBinding') showSourceSwitcher: boolean = false;
  @State boundaryNotice: string = '';
  @State activeSourceUrl: string = '';
  @State @Watch('syncImmersiveSystemBars') pageTurnMode: ReaderPageTurnMode = 'slide';
  @State themeMode: ReaderThemeMode = 'sepia';
  @State fontSizeVp: number = 18;
  @State lineHeightMultiplier: number = 1.7;
  @State paragraphSpacingEm: number = 0.5;
  @State firstLineIndent: boolean = true;
  @State fontFamily: string = 'system';
  @State customFonts: CustomFontRecord[] = [];
  @State chapterTitle: string = '';
  @State charsetLabel: string = 'UTF-8';
  @State chapters: ChapterIndex[] = [];
  @State currentChapterIndex: number = 0;
  @State spreadNumber: number = 1;
  @State totalSpreads: number = 1;
  @State isBookContentLoading: boolean = true;
  @State errorMessage: string = '';
  @State conflictDeviceName: string = '';
  @State conflictChapterLabel: string = '';
  @State conflictUpdatedAt: number = 0;
  @State @Watch('syncVolumeKeyBinding') conflictLocator: Locator | null = null;
  @State bookmarks: BookBookmarkRecord[] = [];
  @State highlightNotes: HighlightNoteRecord[] = [];
  @State private annotationRevision: number = 0;
  @State @Watch('syncVolumeKeyBinding') longPressedParagraph: LongPressedParagraphTarget | null = null;
  @State selectionRects: SelectionRectVp[] = [];
  @State private isDraggingSelection: boolean = false;
  private selectionAnchorOffset: number = -1;
  @State jumpBackStack: ReadingJumpPoint[] = [];
  @State autoTurnIntervalSec: number = 0;
  @State autoTurnPaused: boolean = false;
  @State @Watch('syncVolumeKeyBinding') lookupResult: LookupResult | null = null;
  @State @Watch('syncVolumeKeyBinding') creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @State @Watch('syncVolumeKeyBinding') editingHighlightTarget: HighlightNoteRecord | null = null;
  @State searchQuery: string = '';
  @State searchResults: BookSearchHit[] = [];
  @State isSearching: boolean = false;
  @State hasSearched: boolean = false;
  @State @Watch('syncVolumeKeyBinding') markdownPreview: string = '';

  private readonly engine: TxtReaderEngine = new TxtReaderEngine();
  private readonly chapterSwitchCoord: ChapterWindowSwitchCoordinator = new ChapterWindowSwitchCoordinator();
  private readonly dualColumnHandle: HarmonyDualColumnHostHandle = new HarmonyDualColumnHostHandle();
  private readonly measureOffscreenCanvas: OffscreenCanvas = new OffscreenCanvas(16, 16);
  private readonly volumeKeyController: HarmonyVolumeKeyController = new HarmonyVolumeKeyController();
  private readonly scrollListHandle: HarmonyScrollListHandle = new HarmonyScrollListHandle();

  private periphery: TxtReaderPeripheryController | null = null;
  private prefetchedNextChapterIndex: number = -1;
  private prefetchedNextChapterTitle: string = '';
  private prefetchedNextChapterBody: string = '';
  private scrollAnchorChapterIndex: number = 0;
  private scrollAnchorCharOffset: number = 0;
  private fontManager: HarmonyCustomFontManager | null = null;
  private syncCoordinator: SyncCoordinator | null = null;
  private uploader: DebouncedSyncUploader | null = null;
  private boundaryTimerId: number = -1;
  private resizeDebounceTimerId: number = -1;
  private progressPersistTimer: number = -1;
  private lastAppliedLayoutSignature: string = '';
  private activeRenderRoute: HarmonyReaderRenderRoute = 'DUAL_COLUMN_CANVAS';
  private paragraphSpacingVp: number = 14;
  private readerAreaWidthVp: number = 0;
  private lastAutoSelectionPageTurnMs: number = 0;
  private isDisposed: boolean = false;
  private openWatchdogTimerId: number = -1;
  private openSessionGeneration: number = 0;
  private hasUserNavigated: boolean = false;
  private initialSyncDone: boolean = false;
  private activeBookId: string = '';

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.initialReaderSettings.featureModules);
  }

  private createPeripheryHost(): TxtReaderPeripheryHost {
    return {
      getBook: (): Book => this.book,
      getFallbackSampleText: (): string => this.fallbackSampleText,
      getInitialReaderSettings: (): ReaderSettings => this.initialReaderSettings,
      getFeatureModules: (): FeatureModuleConfig => this.featureModules(),
      getEngine: (): TxtReaderEngine => this.engine,
      getPersistenceCoordinator: (): AppStatePersistenceCoordinator | null => this.persistenceCoordinator,
      getWebDavConfig: (): WebDavConfig | null => this.webDavConfig,
      getSyncCoordinator: (): SyncCoordinator | null => this.syncCoordinator,
      getChapterSwitchCoord: (): ChapterWindowSwitchCoordinator => this.chapterSwitchCoord,
      getFontManager: (): HarmonyCustomFontManager | null => this.fontManager,
      ensureFontManagerLoaded: (): void => { this.ensureFontManagerLoaded(); },
      getHostContext: (): common.UIAbilityContext | null => {
        try { return this.getUIContext().getHostContext() as common.UIAbilityContext; } catch { return null; }
      },
      isDisposed: (): boolean => this.isDisposed,
      getOpenSessionGeneration: (): number => this.openSessionGeneration,
      bumpOpenSessionGeneration: (): number => { this.openSessionGeneration += 1; return this.openSessionGeneration; },
      setActiveBookId: (id: string): void => { this.activeBookId = id; },
      setIsBookContentLoading: (v: boolean): void => { this.isBookContentLoading = v; },
      getIsBookContentLoading: (): boolean => this.isBookContentLoading,
      getErrorMessage: (): string => this.errorMessage,
      setErrorMessage: (v: string): void => { this.errorMessage = v; },
      getChapterLoadError: (): string => this.chapterLoadError,
      setIsSwitchingChapter: (v: boolean): void => { this.isSwitchingChapter = v; },
      setCurrentChapterIndex: (v: number): void => { this.currentChapterIndex = v; },
      setChapterTitle: (v: string): void => { this.chapterTitle = v; },
      setBoundaryNotice: (v: string): void => { this.boundaryNotice = v; },
      setInitialSyncDone: (v: boolean): void => { this.initialSyncDone = v; },
      setShowOnlineCacheDrawer: (v: boolean): void => { this.showOnlineCacheDrawer = v; },
      getShowOnlineCacheDrawer: (): boolean => this.showOnlineCacheDrawer,
      getShowTrialShelfDialog: (): boolean => this.showTrialShelfDialog,
      setShowTrialShelfDialog: (v: boolean): void => { this.showTrialShelfDialog = v; },
      getLookupResult: (): LookupResult | null => this.lookupResult,
      getMarkdownPreview: (): string => this.markdownPreview,
      getEditingHighlightTarget: (): HighlightNoteRecord | null => this.editingHighlightTarget,
      getCreatingNoteTarget: (): LongPressedParagraphTarget | null => this.creatingNoteTarget,
      scheduleProgressUpload: (): void => { this.scheduleProgressUpload(); },
      startOpenWatchdog: (gen: number): void => { this.startOpenWatchdog(gen); },
      getThemeMode: (): ReaderThemeMode => this.themeMode, setThemeMode: (m: ReaderThemeMode): void => { this.themeMode = m; },
      getLastDayTheme: (): ReaderThemeMode => this.lastDayTheme, setLastDayTheme: (m: ReaderThemeMode): void => { this.lastDayTheme = m; },
      getEffectiveCustomThemes: (): CustomThemeRecord[] => this.getEffectiveCustomThemes(),
      getFontSizeVp: (): number => this.fontSizeVp, setFontSizeVp: (v: number): void => { this.fontSizeVp = v; },
      getHorizontalMarginVp: (): number => this.horizontalMarginVp, setHorizontalMarginVp: (v: number): void => { this.horizontalMarginVp = v; },
      getLineHeightMultiplier: (): number => this.lineHeightMultiplier, setLineHeightMultiplier: (v: number): void => { this.lineHeightMultiplier = v; },
      getParagraphSpacingEm: (): number => this.paragraphSpacingEm, setParagraphSpacingEm: (v: number): void => { this.paragraphSpacingEm = v; },
      setParagraphSpacingVp: (v: number): void => { this.paragraphSpacingVp = v; }, setFirstLineIndent: (v: boolean): void => { this.firstLineIndent = v; },
      getFontFamily: (): string => this.fontFamily, setFontFamily: (v: string): void => { this.fontFamily = v; },
      getCustomFonts: (): CustomFontRecord[] => this.customFonts, setCustomFonts: (v: CustomFontRecord[]): void => { this.customFonts = v; },
      getPageTurnMode: (): ReaderPageTurnMode => this.pageTurnMode, setPageTurnMode: (v: ReaderPageTurnMode): void => { this.pageTurnMode = v; },
      getDualColumnMode: (): ReaderDualColumnMode => this.dualColumnMode, setDualColumnMode: (v: ReaderDualColumnMode): void => { this.dualColumnMode = v; },
      getWindowBrightness: (): number => this.windowBrightness, setWindowBrightness: (v: number): void => { this.windowBrightness = v; },
      getLayoutSpec: (): ReaderLayoutSpec => this.layoutSpec, getTopSafeAreaVp: (): number => this.topSafeAreaVp,
      getBottomSafeAreaVp: (): number => this.bottomSafeAreaVp, getReaderAreaWidthVp: (): number => this.resolveSelectionCanvasWidthVp(),
      getWindowWidthVp: (): number => this.windowWidthVp, getChapters: (): ChapterIndex[] => this.chapters,
      getCurrentChapterIndex: (): number => this.currentChapterIndex, getChapterTitle: (): string => this.chapterTitle,
      getShowHud: (): boolean => this.showHud, setShowHud: (v: boolean): void => { this.showHud = v; },
      getActiveSheet: (): ReaderHudSheet => this.activeSheet, setActiveSheet: (v: ReaderHudSheet): void => { this.activeSheet = v; },
      getShowSourceSwitcher: (): boolean => this.showSourceSwitcher, setShowSourceSwitcher: (v: boolean): void => { this.showSourceSwitcher = v; },
      getActiveSourceUrl: (): string => this.activeSourceUrl, setActiveSourceUrl: (v: string): void => { this.activeSourceUrl = v; },
      getSearchingSwitchSources: (): boolean => this.searchingSwitchSources, setSearchingSwitchSources: (v: boolean): void => { this.searchingSwitchSources = v; },
      getCachedChapterIndices: (): Set<number> => this.cachedChapterIndices, setCachedChapterIndices: (v: Set<number>): void => { this.cachedChapterIndices = v; },
      setChapterLoadError: (v: string): void => { this.chapterLoadError = v; }, getPrefetchedNextChapterIndex: (): number => this.prefetchedNextChapterIndex,
      setPrefetchedNextChapter: (idx: number, title: string, body: string): void => {
        this.prefetchedNextChapterIndex = idx; this.prefetchedNextChapterTitle = title; this.prefetchedNextChapterBody = body;
      },
      setSelectedCharsetOverride: (v: string): void => { this.selectedCharsetOverride = v; },
      getBookmarks: (): BookBookmarkRecord[] => this.bookmarks, setBookmarks: (v: BookBookmarkRecord[]): void => { this.bookmarks = v; },
      getHighlightNotes: (): HighlightNoteRecord[] => this.highlightNotes, setHighlightNotes: (v: HighlightNoteRecord[]): void => { this.highlightNotes = v; },
      bumpAnnotationRevision: (): void => { this.annotationRevision += 1; },
      getLongPressedParagraph: (): LongPressedParagraphTarget | null => this.longPressedParagraph, setLongPressedParagraph: (v: LongPressedParagraphTarget | null): void => { this.longPressedParagraph = v; },
      setSelectionRects: (v: SelectionRectVp[]): void => { this.selectionRects = v; }, setCreatingNoteTarget: (v: LongPressedParagraphTarget | null): void => { this.creatingNoteTarget = v; },
      setEditingHighlightTarget: (v: HighlightNoteRecord | null): void => { this.editingHighlightTarget = v; }, setLookupResult: (v: LookupResult | null): void => { this.lookupResult = v; },
      setMarkdownPreview: (v: string): void => { this.markdownPreview = v; },
      getSearchQuery: (): string => this.searchQuery, setSearchQuery: (v: string): void => { this.searchQuery = v; },
      setSearchResults: (v: BookSearchHit[]): void => { this.searchResults = v; }, setIsSearching: (v: boolean): void => { this.isSearching = v; },
      setHasSearched: (v: boolean): void => { this.hasSearched = v; },
      getConflictLocator: (): Locator | null => this.conflictLocator, setConflictLocator: (v: Locator | null): void => { this.conflictLocator = v; },
      setConflictMeta: (deviceName: string, chapterLabel: string, updatedAt: number): void => {
        this.conflictDeviceName = deviceName; this.conflictChapterLabel = chapterLabel; this.conflictUpdatedAt = updatedAt;
      },
      getJumpBackStack: (): ReadingJumpPoint[] => this.jumpBackStack, setJumpBackStack: (v: ReadingJumpPoint[]): void => { this.jumpBackStack = v; },
      getAutoTurnIntervalSec: (): number => this.autoTurnIntervalSec, setAutoTurnIntervalSec: (v: number): void => { this.autoTurnIntervalSec = v; },
      getAutoTurnPaused: (): boolean => this.autoTurnPaused, setAutoTurnPaused: (v: boolean): void => { this.autoTurnPaused = v; },
      setHasUserNavigated: (v: boolean): void => { this.hasUserNavigated = v; },
      setScrollAnchor: (chapterIndex: number, charOffset: number): void => {
        this.scrollAnchorChapterIndex = chapterIndex;
        this.scrollAnchorCharOffset = charOffset;
        this.scrollJumpRevision += 1;
      },
      clearOpenWatchdog: (): void => { this.clearOpenWatchdog(); },
      syncStateFromEngine: (persistProgress?: boolean, expectedSeq?: number, bumpDualColumnRev?: boolean): void => {
        this.syncStateFromEngine(persistProgress, expectedSeq, bumpDualColumnRev);
      },
      reconcileReaderLayout: (forceRelayout?: boolean): void => { this.reconcileReaderLayout(forceRelayout); },
      persistCurrentReaderSettings: (): void => { this.persistCurrentReaderSettings(); },
      showBoundaryHint: (message: string): void => { this.showBoundaryHint(message); },
      turnPage: (forward: boolean): void => { this.turnPage(forward); },
      jumpToChapter: (index: number): Promise<void> => this.periphery !== null ? this.periphery.jumpToChapter(index) : Promise.resolve(),
      hasAnyReaderOverlayOpen: (): boolean => this.hasAnyReaderOverlayOpen(),
      onBookMetadataUpdated: (updated: Book): void => { this.onBookMetadataUpdated(updated); },
      onStartTts: (chIdx: number, chTitle: string, chText: string, charOff: number, prov: TtsChapterProvider): void => {
        this.onStartTts(chIdx, chTitle, chText, charOff, prov);
      },
    };
  }

  private buildCurrentLayoutSpec(): ReaderLayoutSpec {
    return resolveReaderLayoutSpec({
      containerWidthVp: this.containerWidthVp, containerHeightVp: this.containerHeightVp,
      windowWidthVp: this.windowWidthVp, windowHeightVp: this.windowHeightVp,
      breakpoint: this.currentBreakpoint, dualColumnMode: this.dualColumnMode,
      pageTurnMode: this.pageTurnMode, readerKitEligible: false,
      fontSizeSp: this.fontSizeVp, lineHeight: this.lineHeightMultiplier,
      horizontalMarginVp: this.horizontalMarginVp, paragraphSpacingEm: this.paragraphSpacingEm,
      firstLineIndent: this.firstLineIndent, fontFamily: this.fontFamily,
      themeSignature: `${this.themeMode}_${this.getEffectiveCustomThemes().length}`,
      safeTopVp: this.topSafeAreaVp, safeBottomVp: this.bottomSafeAreaVp, safeLeftVp: 0, safeRightVp: 0,
    });
  }

  private syncVolumeKeyBinding(): void {
    const hasBlockingOverlay = this.hasAnyReaderOverlayOpen() || this.conflictLocator !== null;
    this.volumeKeyController.syncState(
      this.volumeKeyTurn, this.volumeKeyInvert, false, hasBlockingOverlay,
      (forward: boolean) => { this.turnPage(forward); },
    );
  }

  private syncImmersiveSystemBars(): void {
    applyImmersiveSystemBars(shouldHideScrollSystemBars(this.pageTurnMode, this.showHud || this.activeSheet !== 'NONE'));
    this.syncVolumeKeyBinding();
  }

  private getEffectiveCustomThemes(): CustomThemeRecord[] {
    return this.pendingCustomTheme !== null
      ? upsertCustomThemeInList(this.customThemes, this.pendingCustomTheme)
      : this.customThemes;
  }

  private onTtsFollowChanged(): void {
    if (this.ttsFollowChapterIndex < 0 || this.ttsFollowCharOffset < 0 || this.chapters.length === 0) {
      this.dualColumnRenderRev += 1;
      return;
    }
    const curState = this.engine.getState();
    const curSlot = this.engine.getFrameSlots().current;
    const curPages = curSlot !== null ? curSlot.pages : [];
    const inCurrentSpread = curState.currentChapterIndex === this.ttsFollowChapterIndex &&
      curPages.length > 0 &&
      this.ttsFollowCharOffset >= curPages[0].startCharOffset &&
      this.ttsFollowCharOffset < curPages[curPages.length - 1].endCharOffset;
    if (!inCurrentSpread && this.ttsFollowAutoTurn) {
      if (this.periphery !== null) {
        void this.periphery.jumpToChapter(this.ttsFollowChapterIndex, this.ttsFollowCharOffset);
      }
    } else {
      this.dualColumnRenderRev += 1;
    }
  }

  private onCustomThemesChanged(): void {
    if (
      this.pendingCustomTheme !== null &&
      resolveActiveCustomTheme(`custom:${this.pendingCustomTheme.themeId}`, this.customThemes) !== null
    ) {
      this.pendingCustomTheme = null;
    }
    const effectiveThemes = this.getEffectiveCustomThemes();
    if (this.themeMode.startsWith('custom:') && resolveActiveCustomTheme(this.themeMode, effectiveThemes) === null) {
      this.themeMode = 'sepia';
    }
    applySystemBarTheme(isPaletteDark(resolveTxtThemePalette(this.themeMode, effectiveThemes)));
  }

  private onReplaceRulesChanged(): void {
    this.applyReplaceRulesToEngine(true);
  }

  private applyReplaceRulesToEngine(reloadIfOpen: boolean): void {
    const scriptMode = sanitizeChineseConversionMode(this.initialReaderSettings.chineseConversionMode);
    const pair = buildReaderReplaceRuleTransforms(
      this.book, this.replaceRules, this.bookReplaceEnabled, this.replaceRulesRevision, scriptMode,
    );
    const changed = this.engine.setReplaceRuleTransform(pair.revisionKey, pair.contentTransform, pair.titleTransform);
    if (reloadIfOpen && changed && this.chapters.length > 0) {
      this.engine.reloadCurrentChapterForReplaceRules().then(() => {
        this.syncStateFromEngine(false);
        this.reconcileReaderLayout(true);
      }).catch(() => {});
    }
  }

  private ensureFontManagerLoaded(): void {
    if (this.fontManager !== null) {
      return;
    }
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
    this.periphery = new TxtReaderPeripheryController(this.createPeripheryHost());
    this.isBookInShelf = this.book.inBookshelf !== false;
    this.applyReplaceRulesToEngine(false);
    const safeSettings = sanitizeReaderSettings(this.initialReaderSettings);
    this.themeMode = safeSettings.theme;
    if (safeSettings.theme !== 'dark') { this.lastDayTheme = safeSettings.theme; }
    this.fontSizeVp = safeSettings.fontSizeSp;
    this.lineHeightMultiplier = safeSettings.lineHeightMultiplier;
    this.paragraphSpacingEm = Math.max(0.2, Math.min(1.2, safeSettings.paragraphSpacingEm ?? 0.5));
    this.paragraphSpacingVp = Math.max(6, Math.round(this.fontSizeVp * this.paragraphSpacingEm));
    this.firstLineIndent = safeSettings.firstLineIndent !== false;
    this.horizontalMarginVp = Math.max(12, Math.min(40, Math.round(safeSettings.horizontalMarginDp ?? 24)));
    this.fontFamily = sanitizeFontFamilyWire(safeSettings.fontFamily);
    this.pageTurnMode = safeSettings.pageTurnMode;
    this.dualColumnMode = safeSettings.dualColumnMode;
    this.volumeKeyTurn = safeSettings.volumeKeyTurn ?? false;
    this.volumeKeyInvert = safeSettings.volumeKeyInvert ?? false;
    this.autoTurnIntervalSec = clampAutoTurnIntervalSec(safeSettings.autoTurnIntervalSec);
    this.autoTurnPaused = false;
    this.periphery.syncAutoTurnTimer();
    const initSpec = this.buildCurrentLayoutSpec();
    this.layoutSpec = initSpec;
    this.activeRenderRoute = initSpec.renderRoute;
    this.lastAppliedLayoutSignature = initSpec.layoutSignature;
    applySystemBarTheme(this.themeMode === 'dark');
    this.syncImmersiveSystemBars();
    this.onRegisterOverlayDismiss((): boolean => this.periphery !== null ? this.periphery.handleOverlayDismiss() : false);
    if (this.webDavConfig !== null) {
      this.syncCoordinator = new SyncCoordinator(new StandardWebDavClient(this.webDavConfig));
      this.uploader = new DebouncedSyncUploader(this.syncCoordinator, 1500);
    }
    this.activeSourceUrl = '';
    if (this.fontFamily.startsWith('custom:')) { this.ensureFontManagerLoaded(); }
    this.periphery.openCurrentBook();
  }

  aboutToDisappear(): void {
    this.isDisposed = true;
    this.volumeKeyController.release();
    this.periphery?.dispose();
    this.openSessionGeneration += 1;
    this.onRegisterOverlayDismiss(null);
    restoreAppSystemBarTheme();
    applyImmersiveSystemBars(false);
    applyWindowBrightness(-1);
    this.clearOpenWatchdog();
    if (this.boundaryTimerId >= 0) { clearTimeout(this.boundaryTimerId); this.boundaryTimerId = -1; }
    if (this.resizeDebounceTimerId >= 0) { clearTimeout(this.resizeDebounceTimerId); this.resizeDebounceTimerId = -1; }
    if (this.progressPersistTimer >= 0) { clearTimeout(this.progressPersistTimer); this.progressPersistTimer = -1; }
    if (this.hasUserNavigated) {
      const lastLoc = this.engine.getCurrentLocator();
      if (lastLoc !== null) { this.onLocatorUpdated(lastLoc); }
      const finalRecord = this.periphery?.buildCurrentSyncRecord() ?? null;
      if (finalRecord !== null && this.conflictLocator === null && this.uploader !== null) {
        this.uploader.flushNow(finalRecord);
      }
    }
    if (this.uploader !== null) { this.uploader.close(); this.uploader = null; }
    this.engine.close();
  }

  private scheduleProgressUpload(): void {
    if (!this.initialSyncDone || !this.hasUserNavigated || this.conflictLocator !== null || this.uploader === null) {
      return;
    }
    const rec = this.periphery?.buildCurrentSyncRecord() ?? null;
    if (rec !== null) { this.uploader.scheduleUpload(rec); }
  }

  private onBreakpointChanged(): void { this.onViewportChanged(); }
  private onAuditJumpSeqChanged(): void { this.periphery?.onAuditJumpSeqChanged(); }

  private onViewportChanged(): void {
    if (
      this.windowWidthVp > 0 && this.windowHeightVp > 0 &&
      (this.containerWidthVp <= 0 || this.containerHeightVp <= 0 ||
        (this.containerWidthVp > this.containerHeightVp) !== (this.windowWidthVp > this.windowHeightVp))
    ) {
      this.containerWidthVp = this.windowWidthVp;
      this.containerHeightVp = this.windowHeightVp;
    }
    this.reconcileReaderLayout(false);
  }

  private onRootAreaChanged(widthVp: number, heightVp: number): void {
    if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) || widthVp <= 0 || heightVp <= 0) { return; }
    if (Math.abs(widthVp - this.containerWidthVp) >= 1 || Math.abs(heightVp - this.containerHeightVp) >= 1) {
      this.containerWidthVp = widthVp;
      this.containerHeightVp = heightVp;
      this.reconcileReaderLayout(false);
    }
  }



  private persistCurrentReaderSettings(): void {
    this.onReaderSettingsChanged(buildSanitizedTxtReaderSettings(
      this.initialReaderSettings, this.themeMode, this.fontSizeVp, this.lineHeightMultiplier,
      this.paragraphSpacingVp, this.horizontalMarginVp, this.paragraphSpacingEm,
      this.firstLineIndent, this.fontFamily, this.pageTurnMode, this.dualColumnMode,
      this.autoTurnIntervalSec, this.volumeKeyTurn, this.volumeKeyInvert,
    ));
  }

  private onBookChanged(): void {
    if (this.book.bookId === this.activeBookId) {
      this.isBookInShelf = this.book.inBookshelf !== false;
      return;
    }
    this.activeBookId = this.book.bookId;
    this.isBookInShelf = this.book.inBookshelf !== false;
    this.showTrialShelfDialog = false;
    this.showHud = false;
    this.activeSheet = 'NONE';
    this.showSourceSwitcher = false;
    this.conflictLocator = null;
    this.hasUserNavigated = false;
    this.initialSyncDone = this.syncCoordinator === null;
    this.periphery?.openCurrentBook();
  }

  private clearOpenWatchdog(): void {
    if (this.openWatchdogTimerId >= 0) { clearTimeout(this.openWatchdogTimerId); this.openWatchdogTimerId = -1; }
  }

  private startOpenWatchdog(gen: number): void {
    this.clearOpenWatchdog();
    this.openWatchdogTimerId = setTimeout(() => {
      this.openWatchdogTimerId = -1;
      if (!this.isDisposed && gen === this.openSessionGeneration && this.isBookContentLoading) {
        this.isBookContentLoading = false;
        if (this.book.format === 'WEB') {
          if (this.chapterLoadError.length === 0) { this.chapterLoadError = '章节加载超时，请重试'; }
        } else if (this.errorMessage.length === 0 && this.chapters.length === 0) {
          this.errorMessage = '本地文本排版超时，请重试或返回书架';
        }
      }
    }, 10000);
  }

  private scheduleDebouncedProgressPersist(): void {
    if (this.progressPersistTimer >= 0) { clearTimeout(this.progressPersistTimer); }
    this.progressPersistTimer = setTimeout(() => {
      this.progressPersistTimer = -1;
      const loc = this.engine.getCurrentLocator();
      if (loc !== null) { this.onLocatorUpdated(loc); }
    }, 350);
  }

  private onDualColumnPageStepped(): void {
    this.hasUserNavigated = true;
    if (this.showHud || this.activeSheet !== 'NONE') { this.syncStateFromEngine(false, -1, false); }
    this.scheduleDebouncedProgressPersist();
    this.scheduleProgressUpload();
    this.periphery?.publishAuditMeta();
  }

  private syncStateFromEngine(persistProgress: boolean = false, expectedSeq: number = -1, bumpDualColumnRev: boolean = true): void {
    const s = this.engine.getState();
    if (expectedSeq >= 0 && expectedSeq !== this.chapterSwitchCoord.chapterLoadSeq) { return; }
    this.chapterTitle = s.currentChapterTitle;
    this.charsetLabel = s.detectedCharsetName;
    this.chapters = s.chapters;
    this.currentChapterIndex = s.currentChapterIndex;
    this.spreadNumber = getCurrentSpreadNumber(s);
    this.totalSpreads = getTotalSpreads(s);
    this.errorMessage = s.errorMessage ?? '';
    if (bumpDualColumnRev) { this.dualColumnRenderRev += 1; }
    if (s.currentChapterText.trim().length > 0) {
      this.chapterSwitchCoord.chapterLoadError = '';
      this.chapterLoadError = '';
    }
    if (this.book.format === 'WEB' || !this.book.localPath || this.book.localPath.length === 0) {
      const hasPrefetchedNext =
        this.book.format === 'WEB' &&
        this.prefetchedNextChapterIndex === s.currentChapterIndex + 1 &&
        this.prefetchedNextChapterBody.length > 0;
      const activeSeq = expectedSeq >= 0 ? expectedSeq : this.chapterSwitchCoord.chapterLoadSeq;
      this.chapterSwitchCoord.completeChapterSwitch(
        activeSeq, s.currentChapterIndex, s.currentChapterTitle, s.currentChapterText,
        hasPrefetchedNext ? this.prefetchedNextChapterTitle : '',
        hasPrefetchedNext ? this.prefetchedNextChapterBody : '',
      );
      if (this.book.format === 'WEB' && !hasPrefetchedNext) {
        this.periphery?.prefetchNextChapterForWindow(s.currentChapterIndex);
      }
    }
    if (persistProgress) {
      const loc = this.engine.getCurrentLocator();
      if (loc !== null) { this.onLocatorUpdated(loc); }
    }
    this.refreshSelectionRectsForCurrentSpread();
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
    const s = this.engine.getState();
    const widthVp: number = this.resolveSelectionCanvasWidthVp();
    const nextRects: SelectionRectVp[] = computeSelectionRectsOnSpread(
      s.frameSlots.current, s.typography, widthVp, curSel.startCharOffset, curSel.endCharOffset,
    );
    if (nextRects.length > 0) {
      this.selectionRects = nextRects;
    } else {
      this.longPressedParagraph = null;
      this.selectionRects = [];
      this.isDraggingSelection = false;
      this.selectionAnchorOffset = -1;
    }
  }

  private maybeAutoTurnNextPageForSelection(xVp: number, yVp: number, isForward: boolean): void {
    if (!isForward || this.longPressedParagraph === null) {
      return;
    }
    const nowMs: number = Date.now();
    if (nowMs - this.lastAutoSelectionPageTurnMs < 750) {
      return;
    }
    const s = this.engine.getState();
    const widthVp: number = this.resolveSelectionCanvasWidthVp();
    const heightVp: number = this.containerHeightVp > 0 ? this.containerHeightVp : this.windowHeightVp;
    if (shouldAutoTurnNextPageForSelection(
      s.frameSlots.current, s.currentChapterText, s.typography, widthVp, heightVp, xVp, yVp,
    )) {
      this.lastAutoSelectionPageTurnMs = nowMs;
      this.periphery?.extendSelectionNextPage();
    }
  }

  private updateTxtLayoutFromSpec(spec: ReaderLayoutSpec): void {
    if (spec.viewportWidthVp <= 0 || spec.viewportHeightVp <= 0) { return; }
    const fontCss = this.fontManager !== null
      ? this.fontManager.resolveCanvasFontFamily(this.fontFamily, this.customFonts)
      : ((this.fontFamily === 'serif' || this.fontFamily === 'kai') ? 'serif' : 'sans-serif');
    const baseConfig: TypographyConfig = createDefaultTypographyConfig(spec.effectiveColumnCount);
    baseConfig.firstLineIndentEm = this.firstLineIndent ? 2 : 0;
    baseConfig.fontFamilyCss = fontCss;
    const config = cloneTypographyConfig(
      baseConfig, this.fontSizeVp, this.lineHeightMultiplier,
      spec.effectiveColumnCount, this.paragraphSpacingVp, this.horizontalMarginVp,
    );
    config.fontFamilyCss = fontCss;
    config.safeTopVp = this.topSafeAreaVp;
    config.safeBottomVp = this.bottomSafeAreaVp;
    const measurer = new CanvasTextMeasurer(this.measureOffscreenCanvas.getContext('2d'), this.fontSizeVp, fontCss);
    this.engine.updateLayout(spec.viewportWidthVp, spec.viewportHeightVp, measurer, config);
    this.syncStateFromEngine(false);
  }

  private reconcileReaderLayout(forceRelayout: boolean = false): void {
    const nextSpec = this.buildCurrentLayoutSpec();
    if (!forceRelayout && nextSpec.layoutSignature === this.lastAppliedLayoutSignature) { return; }
    const prevRoute = this.activeRenderRoute;
    const nextRoute = nextSpec.renderRoute;
    let deferredChapterSync = false;
    if (prevRoute === 'SCROLL_WATERFALL' && nextRoute !== 'SCROLL_WATERFALL') {
      this.syncEngineToScrollCharOffset();
      this.syncStateFromEngine(true);
    } else if (prevRoute !== 'SCROLL_WATERFALL' && nextRoute === 'SCROLL_WATERFALL') {
      const targetCh = Math.max(0, this.currentChapterIndex);
      this.scrollAnchorChapterIndex = targetCh;
      this.scrollAnchorCharOffset = this.engine.getCurrentLocator()?.charOffset ?? 0;
      this.scrollJumpRevision += 1;
      if (this.book.format !== 'WEB' && this.chapters.length > 0 && this.engine.getState().currentChapterIndex !== targetCh) {
        deferredChapterSync = true;
        void this.engine.goToChapter(targetCh, 0, null).then(() => {
          this.syncStateFromEngine(false);
          this.updateTxtLayoutFromSpec(this.layoutSpec);
        });
      }
    }
    this.layoutSpec = nextSpec;
    this.activeRenderRoute = nextRoute;
    this.lastAppliedLayoutSignature = nextSpec.layoutSignature;
    if (!deferredChapterSync && (nextRoute === 'DUAL_COLUMN_CANVAS' || nextRoute === 'SCROLL_WATERFALL')) {
      this.updateTxtLayoutFromSpec(nextSpec);
    }
  }

  private hasAnyReaderOverlayOpen(): boolean {
    return this.showHud || this.activeSheet !== 'NONE' || this.showSourceSwitcher ||
      this.showOnlineCacheDrawer || this.showTrialShelfDialog || this.longPressedParagraph !== null ||
      this.creatingNoteTarget !== null || this.editingHighlightTarget !== null ||
      this.lookupResult !== null || this.markdownPreview.length > 0;
  }

  private handleRequestBack(): void {
    if (this.book.format === 'WEB' && !this.isBookInShelf) {
      this.showHud = false;
      this.activeSheet = 'NONE';
      this.showTrialShelfDialog = true;
    } else {
      this.onBack();
    }
  }

  private showBoundaryHint(message: string): void {
    this.boundaryNotice = message;
    if (this.boundaryTimerId >= 0) { clearTimeout(this.boundaryTimerId); }
    this.boundaryTimerId = setTimeout(() => { this.boundaryNotice = ''; this.boundaryTimerId = -1; }, 1400);
  }

  private syncEngineToScrollCharOffset(): void {
    const ch = this.scrollAnchorChapterIndex >= 0 ? this.scrollAnchorChapterIndex : this.engine.getState().currentChapterIndex;
    if (!this.engine.syncScrollLocatorLightweight(ch, this.scrollAnchorCharOffset)) { return; }
    const s = this.engine.getState();
    const loc = this.engine.getCurrentLocator();
    if (this.currentChapterIndex !== s.currentChapterIndex) { this.currentChapterIndex = s.currentChapterIndex; }
    if (this.chapterTitle !== s.currentChapterTitle) { this.chapterTitle = s.currentChapterTitle; }
    if (loc !== null) { this.onLocatorUpdated(loc); }
  }

  private turnPage(forward: boolean): void {
    if (this.layoutSpec.renderRoute === 'DUAL_COLUMN_CANVAS') {
      this.dualColumnHandle.flipPage(forward);
    } else if (this.layoutSpec.renderRoute === 'SCROLL_WATERFALL') {
      this.hasUserNavigated = true;
      this.scrollListHandle.scrollViewport(forward);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.errorMessage.length > 0) {
        ReaderErrorFallbackView({
          message: this.errorMessage,
          bgHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).bgHex,
          textHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).textHex,
          metaHex: '#DC2626',
          dividerHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).dividerHex,
          onBack: () => { this.onBack(); },
        })
      } else if (this.layoutSpec.renderRoute === 'DUAL_COLUMN_CANVAS') {
        HarmonyDualColumnPageHost({
          engine: this.engine,
          hostHandle: this.dualColumnHandle,
          illustrationCache: null,
          renderRevision: this.dualColumnRenderRev,
          annotationRevision: this.annotationRevision,
          pageTurnMode: this.pageTurnMode,
          palette: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()),
          themeSignature: `${this.themeMode}_${this.getEffectiveCustomThemes().length}`,
          typographySignature: `${this.fontSizeVp}_${this.lineHeightMultiplier}_${this.horizontalMarginVp}_${this.paragraphSpacingEm}_${this.firstLineIndent}_${this.fontFamily}_${this.layoutSpec.effectiveColumnCount}`,
          layoutSignature: this.layoutSpec.layoutSignature,
          leftTapNextPage: this.initialReaderSettings.leftTapNextPage ?? false,
          highlightNotes: reanchorChapterHighlights(this.engine.getState().currentChapterText, this.highlightNotes, this.engine.getState().currentChapterIndex),
          searchPulseChapter: -1, searchPulseStart: -1, searchPulseEnd: -1,
          ttsHighlightChapter: this.ttsFollowChapterIndex,
          ttsHighlightStart: this.ttsFollowCharOffset,
          ttsHighlightEnd: this.ttsFollowEndOffset,
          hasOverlayOpen: (): boolean => this.hasAnyReaderOverlayOpen(),
          onTapAction: (action: ReaderTapAction) => {
            if (action === 'DISMISS_OVERLAY') {
              this.showHud = false; this.activeSheet = 'NONE';
              this.showSourceSwitcher = false; this.longPressedParagraph = null;
            } else if (action === 'TOGGLE_HUD') {
              this.syncStateFromEngine(false, -1, false);
              this.showHud = true;
            }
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
            const curState = this.engine.getState();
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
              const stepPromise = isFirst ? this.engine.previousPage() : this.engine.nextPage();
              void stepPromise.then(() => {
                if (this.isDisposed) { return; }
                this.syncStateFromEngine(true);
                this.dualColumnRenderRev += 1;
              });
            }
          },
          onTapHighlight: (hlHit: HighlightNoteRecord) => {
            this.showHud = false;
            this.activeSheet = 'NONE';
            this.editingHighlightTarget = hlHit;
          },
          onLongPressPoint: (xVp: number, yVp: number) => {
            if (this.hasAnyReaderOverlayOpen()) { return; }
            const s = this.engine.getState();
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
              this.selectionRects = computeSelectionRectsOnSpread(
                s.frameSlots.current, s.typography, widthVp, target.startCharOffset, target.endCharOffset,
              );
            }
          },
          onLongPressMovePoint: (xVp: number, yVp: number) => {
            if (this.selectionAnchorOffset < 0) { return; }
            const s = this.engine.getState();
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
      } else {
        HarmonyScrollListReader({
          engine: this.engine,
          scrollHandle: this.scrollListHandle,
          bookTitle: this.book.title,
          chapterIndex: this.currentChapterIndex,
          chapterTitle: this.chapterTitle,
          chapterText: this.engine.getState().currentChapterIndex === this.currentChapterIndex
            ? this.engine.getState().currentChapterText
            : (this.engine.getCachedChapterText(this.currentChapterIndex) ?? ''),
          progressLabel: `${Math.max(0, Math.min(100, Math.round((this.engine.getCurrentLocator()?.progressRatio ?? 0) * 100)))}%`,
          typography: this.engine.getState().typography,
          palette: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()),
          initialCharOffset: this.engine.getCurrentLocator()?.charOffset ?? 0,
          scrollJumpRevision: this.scrollJumpRevision,
          hasOverlayOpen: (): boolean => this.hasAnyReaderOverlayOpen(),
          onTapAction: (action: ReaderTapAction) => {
            if (action === 'DISMISS_OVERLAY') {
              this.showHud = false; this.activeSheet = 'NONE';
              this.showSourceSwitcher = false; this.longPressedParagraph = null;
            } else if (action === 'TOGGLE_HUD') { this.showHud = true; }
          },
          onScrollSyncCharOffset: (chIdx: number, charOff: number) => {
            this.scrollAnchorChapterIndex = chIdx;
            this.scrollAnchorCharOffset = charOff;
            this.syncEngineToScrollCharOffset();
          },
          onAreaMeasured: (_w: number, _h: number) => {},
        })
      }

      if (this.errorMessage.length === 0 && this.isBookContentLoading && this.chapterLoadError.length === 0) {
        ReaderLoadingOverlay({
          message: this.book.format === 'WEB' ? '正在加载目录与正文…' : '正在排版章节…',
          bgHex: resolveTxtThemePalette(this.themeMode, this.customThemes).bgHex,
          textHex: resolveTxtThemePalette(this.themeMode, this.customThemes).textHex,
          metaHex: resolveTxtThemePalette(this.themeMode, this.customThemes).metaHex,
          dividerHex: resolveTxtThemePalette(this.themeMode, this.customThemes).dividerHex,
          onBack: () => { this.onBack(); },
        })
      }

      if (
        this.errorMessage.length === 0 &&
        (this.isBookContentLoading || this.chapters.length === 0 || this.containerWidthVp <= 0 || this.containerHeightVp <= 0)
      ) {
        Column() {
          ReaderLoadingOverlay({
            message: '正在排版章节…',
            bgHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).bgHex,
            textHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).textHex,
            metaHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).metaHex,
            dividerHex: resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).dividerHex,
            isDark: isPaletteDark(resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes())),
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

      TxtReaderOverlaysHost({
        book: this.book,
        webDavConfig: this.webDavConfig,
        topSafeAreaVp: this.topSafeAreaVp,
        bottomSafeAreaVp: this.bottomSafeAreaVp,
        boundaryNotice: this.boundaryNotice,
        conflictLocator: this.conflictLocator,
        conflictDeviceName: this.conflictDeviceName,
        conflictChapterLabel: this.conflictChapterLabel,
        conflictUpdatedAt: this.conflictUpdatedAt,
        showHud: this.showHud,
        activeSheet: this.activeSheet,
        isBookInShelf: this.isBookInShelf,
        chapterTitle: this.chapterTitle,
        charsetLabel: this.charsetLabel,
        spreadNumber: this.spreadNumber,
        totalSpreads: this.totalSpreads,
        themeMode: this.themeMode,
        effectiveCustomThemes: this.getEffectiveCustomThemes(),
        featureModules: this.featureModules(),
        windowBrightness: this.windowBrightness,
        fontSizeVp: this.fontSizeVp,
        horizontalMarginVp: this.horizontalMarginVp,
        lineHeightMultiplier: this.lineHeightMultiplier,
        paragraphSpacingEm: this.paragraphSpacingEm,
        firstLineIndent: this.firstLineIndent,
        fontFamily: this.fontFamily,
        customFonts: this.customFonts,
        layoutSpec: this.layoutSpec,
        dualColumnMode: this.dualColumnMode,
        pageTurnMode: this.pageTurnMode,
        chapters: this.chapters,
        currentChapterIndex: this.currentChapterIndex,
        cachedChapterIndices: this.cachedChapterIndices,
        bookmarks: this.bookmarks,
        highlightNotes: this.highlightNotes,
        searchQuery: this.searchQuery,
        searchResults: this.searchResults,
        isSearching: this.isSearching,
        hasSearched: this.hasSearched,
        selectedCharsetOverride: this.selectedCharsetOverride,
        supportsReloadChapter: false,
        chapterLoadError: this.chapterLoadError,
        isBookContentLoading: this.isBookContentLoading,
        isSwitchingChapter: this.isSwitchingChapter,
        showSourceSwitcher: this.showSourceSwitcher,
        activeSourceUrl: this.activeSourceUrl,
        searchingSwitchSources: this.searchingSwitchSources,
        showCacheDrawer: this.showOnlineCacheDrawer,
        jumpBackStack: this.jumpBackStack,
        autoTurnIntervalSec: this.autoTurnIntervalSec,
        autoTurnPaused: this.autoTurnPaused,
        longPressedParagraph: this.longPressedParagraph,
        selectionRects: this.selectionRects,
        isDraggingSelection: this.isDraggingSelection,
        creatingNoteTarget: this.creatingNoteTarget,
        editingHighlightTarget: this.editingHighlightTarget,
        lookupResult: this.lookupResult,
        showTrialShelfDialog: this.showTrialShelfDialog,
        markdownPreview: this.markdownPreview,
        engine: this.engine,
        chapterSwitchCoord: this.chapterSwitchCoord,
        periphery: this.periphery,
        onPromoteToBookshelf: () => {
          this.isBookInShelf = true;
          this.onPromoteToBookshelf();
          this.showBoundaryHint('已加入书架');
        },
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
        onRequestBack: () => { this.handleRequestBack(); },
        onOpenReplaceRulesClick: () => { this.showHud = false; this.activeSheet = 'NONE'; this.onOpenReplaceRulesClick(); },
        onDismissTrialShelf: () => { this.showTrialShelfDialog = false; },
        onBackWithoutPromote: () => { this.showTrialShelfDialog = false; this.onBack(); },
        onPromoteAndBack: () => { this.isBookInShelf = true; this.showTrialShelfDialog = false; this.onPromoteToBookshelf(); this.onBack(); },
        onDragSelectionHandle: (isStartHandle: boolean, xVp: number, yVp: number) => {
          const curSel = this.longPressedParagraph;
          if (curSel === null) { return; }
          const s = this.engine.getState();
          const widthVp = this.resolveSelectionCanvasWidthVp();
          const updated = updateSelectionEndpointFromPoint(
            curSel, isStartHandle, s.frameSlots.current, s.currentChapterText, s.typography, widthVp, xVp, yVp,
          );
          this.longPressedParagraph = updated;
          this.selectionRects = computeSelectionRectsOnSpread(
            s.frameSlots.current, s.typography, widthVp, updated.startCharOffset, updated.endCharOffset,
          );
          this.maybeAutoTurnNextPageForSelection(xVp, yVp, !isStartHandle || updated.endCharOffset > curSel.endCharOffset);
        },
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(resolveTxtThemePalette(this.themeMode, this.getEffectiveCustomThemes()).bgHex)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .focusable(true)
    .defaultFocus(true)
    .onAreaChange((_oldArea: Area, newArea: Area) => { this.onRootAreaChanged(Number(newArea.width), Number(newArea.height)); })
    .onKeyEvent((event: KeyEvent) => { this.periphery?.handleKeyEvent(event); })
  }
}
