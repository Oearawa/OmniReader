import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';
import {
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  CustomThemeRecord,
  FeatureModuleConfig,
  Locator,
  ReaderSettings,
  TtsSkipRuleConfig,
  createDefaultBookshelfFilterState,
  createDefaultReaderSettings,
  createDefaultTtsSkipRuleConfig,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import { BREAKPOINT_STORAGE_KEY, BreakpointType, buildColumnsTemplate } from '../common/BreakpointSystem';
import {
  OMNI_BOOK_MORPH_OPENED_ID_KEY,
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  resolveOmniSurfacePalette,
  resolveTabSlideDirection,
} from '../common/OmniDesignTokens';
import { resolveOmniLayoutSpec } from '../common/OmniGridSystem';
import {
  APP_BACKGROUND_FLUSH_TS_KEY,
  BOTTOM_SAFE_AREA_VP_KEY,
  SYSTEM_COLOR_MODE_IS_DARK_KEY,
  TOP_SAFE_AREA_VP_KEY,
} from '../common/WindowSystemBarHelper';
import { CONTINUATION_PENDING_PAYLOAD_KEY } from '../continuation/ContinuationCoordinator';
import { HarmonyPersistenceFacade } from '../persistence';
import {
  AuditJumpRequest,
  BookImportProgress,
  OmniAuditBridge,
  createIdleBookImportProgress,
  isAppDebugBuild,
} from '../reader';
import { resolveTxtThemePalette } from '../reader/TxtPageTurnRenderer';
import {
  BUILT_IN_EDITORIAL_PRESET_THEMES,
  mergeBuiltInAndUserCustomThemes,
} from '../reader/ReaderThemePresets';
import { TtsEngineSnapshot } from '../tts';
import { BackupUiState } from './HarmonySyncAndBackupService';
import {
  BookMorphOverlay,
  BookMorphOverlayState,
  OMNI_INDEX_ROOT_STACK_ID,
  createIdleBookMorphOverlayState,
  measureBookMorphRectVp,
  measureIndexRootSizeVp,
  resolveBookMorphCoverId,
} from './BookMorphOverlay';
import { IndexBookshelfController } from './IndexBookshelfController';
import { filterAndSortBookshelfItems } from './IndexBookshelfHelpers';
import { WeReadBottomNavBar, WeReadNavigationRail } from './IndexBottomNavBar';
import {
  BookshelfSortMode,
  IndexUiBridge,
  SettingsSubPage,
  createInitialBackupUiState,
  createInitialReadingStatsUiData,
  createInitialTtsSnapshot,
} from './IndexControllerTypes';
import {
  BookOpeningUiState,
  CloudSyncUiState,
  IndexActiveOverlay,
  IndexBannerState,
  ReadingStatsUiData,
  ReplaceRulesUiState,
  SourcesUiState,
} from './IndexModalOverlays';
import { IndexSettingsAndStatsController } from './IndexSettingsAndStatsController';
import {
  IndexMainTabHost,
  IndexReaderSessionBinder,
  IndexShellOverlaysHost,
} from './IndexShellViews';
import { IndexTtsAndTimerController } from './IndexTtsAndTimerController';

export { NAV_TABS, NavTabItem } from './IndexBottomNavBar';

@Entry
@Component
struct Index {
  @StorageProp(BREAKPOINT_STORAGE_KEY) currentBreakpoint: BreakpointType = 'sm';
  @StorageProp(CONTINUATION_PENDING_PAYLOAD_KEY) @Watch('onPendingContinuationChanged') pendingContinuationPayload: string = '';
  @StorageProp(APP_BACKGROUND_FLUSH_TS_KEY) @Watch('onAppBackgroundFlush') backgroundFlushTs: number = 0;
  @StorageProp(SYSTEM_COLOR_MODE_IS_DARK_KEY) @Watch('onSystemColorModeChanged') systemColorModeIsDark: boolean = false;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;

  @State selectedTabIndex: number = 0;
  @State tabSlideDirection: number = 0;
  @State @Watch('refreshCachedFilteredBooks') books: Book[] = [];
  @State cachedFilteredSortedBooks: Book[] = [];
  @State selectedBook: Book | null = null;
  @State bookshelfWidthVp: number = 0;
  @State readerSettings: ReaderSettings = createDefaultReaderSettings();
  @State showSearchBar: boolean = false;
  @State @Watch('refreshCachedFilteredBooks') bookshelfSearchQuery: string = '';
  @State showBookshelfMoreMenu: boolean = false;
  @State @Watch('refreshCachedFilteredBooks') sortMode: BookshelfSortMode = 'RECENT';
  @State actionSheetBook: Book | null = null;
  @State detailsModalBook: Book | null = null;
  @State customThemes: CustomThemeRecord[] = BUILT_IN_EDITORIAL_PRESET_THEMES.slice();
  @State ttsSkipConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  @State @Watch('refreshCachedFilteredBooks') bookshelfFilterState: BookshelfFilterState = createDefaultBookshelfFilterState();
  @State bookGroups: BookGroupRecord[] = [];
  @State @Watch('refreshCachedFilteredBooks') groupMembershipMap: Record<string, string[]> = {};
  @State selectionMode: boolean = false;
  @State selectedBookIds: string[] = [];
  @State exportAllNotesMarkdown: string = '';
  @State settingsSubPage: SettingsSubPage = 'NONE';
  @State cacheSizeBytes: number = 0;
  @State appIsDark: boolean = false;
  @State activeOverlay: IndexActiveOverlay = 'NONE';
  @State bannerState: IndexBannerState = { syncBannerMessage: '', exitPromptMessage: '', continuationBannerMessage: '' };
  @State openingOverlay: BookOpeningUiState = { isOpeningBook: false, openingStageMessage: '' };
  @State importProgress: BookImportProgress = createIdleBookImportProgress();
  @State backupUiState: BackupUiState = createInitialBackupUiState();
  @State statsData: ReadingStatsUiData = createInitialReadingStatsUiData();
  @State replaceRulesState: ReplaceRulesUiState = { rules: [], revision: 1, bookEnabledMap: {} };
  @State sourcesState: SourcesUiState = { snapshot: [], revision: 0 };
  @State cloudSyncState: CloudSyncUiState = { webDavConfig: null, unreadUpdatesMap: {}, isRefreshingUpdates: false };
  @State ttsSnapshot: TtsEngineSnapshot = createInitialTtsSnapshot();
  @State private readerMountReady: boolean = false;
  @State private bookMorphState: BookMorphOverlayState = createIdleBookMorphOverlayState();

  private readonly persistence: HarmonyPersistenceFacade = new HarmonyPersistenceFacade();
  private readerMountTimerId: number = -1;
  private morphStepTimerId: number = -1;
  private morphFinishTimerId: number = -1;
  private morphSeq: number = 0;
  private ttsCtrl: IndexTtsAndTimerController | null = null;
  private settingsCtrl: IndexSettingsAndStatsController | null = null;
  private bookshelfCtrl: IndexBookshelfController | null = null;

  private getHostAbilityContext(): common.UIAbilityContext | null {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      return null;
    }
  }

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  private applySelectedTabIndex(nextIndex: number): void {
    this.tabSlideDirection = resolveTabSlideDirection(
      this.selectedTabIndex,
      nextIndex,
      this.reduceMotion,
    );
    this.selectedTabIndex = nextIndex;
  }

  private clearReaderMountTimer(): void {
    if (this.readerMountTimerId >= 0) {
      clearTimeout(this.readerMountTimerId);
      this.readerMountTimerId = -1;
    }
    if (this.morphStepTimerId >= 0) {
      clearTimeout(this.morphStepTimerId);
      this.morphStepTimerId = -1;
    }
    if (this.morphFinishTimerId >= 0) {
      clearTimeout(this.morphFinishTimerId);
      this.morphFinishTimerId = -1;
    }
  }

  private applySelectedBook(book: Book | null): void {
    const prevBook: Book | null = this.selectedBook;
    const prevId: string = prevBook !== null ? prevBook.bookId : '';
    const nextId: string = book !== null ? book.bookId : '';
    if (prevId === nextId) {
      this.selectedBook = book;
      return;
    }
    this.morphSeq += 1;
    const seq: number = this.morphSeq;
    this.clearReaderMountTimer();

    if (this.reduceMotion) {
      this.bookMorphState = createIdleBookMorphOverlayState();
      AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, '');
      this.readerMountReady = book !== null;
      this.selectedBook = book;
      return;
    }

    const uiCtx: UIContext = this.getUIContext();
    const rootRect = measureIndexRootSizeVp(uiCtx);
    const paperBgHex: string = resolveTxtThemePalette(this.readerSettings.theme, this.customThemes).bgHex;

    if (book !== null) {
      const startRect = measureBookMorphRectVp(uiCtx, resolveBookMorphCoverId(book.bookId));
      if (startRect === null || rootRect === null) {
        this.bookMorphState = createIdleBookMorphOverlayState();
        AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, '');
        this.readerMountReady = true;
        this.selectedBook = book;
        return;
      }
      AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, book.bookId);
      this.bookMorphState = {
        active: true,
        book: book,
        paperBgHex: paperBgHex,
        x: startRect.x,
        y: startRect.y,
        width: startRect.width,
        height: startRect.height,
        radius: OMNI_SHAPES.radiusCover,
        coverOpacity: 1,
        paperOpacity: 0,
        shadowRadius: 10,
      };
      this.morphStepTimerId = setTimeout(() => {
        this.morphStepTimerId = -1;
        if (seq !== this.morphSeq) {
          return;
        }
        uiCtx.animateTo(
          {
            curve: curves.springMotion(
              OMNI_MOTION.bookMorphResponse,
              OMNI_MOTION.bookMorphDampingFraction,
            ),
          },
          () => {
            this.bookMorphState = {
              active: true,
              book: book,
              paperBgHex: paperBgHex,
              x: 0,
              y: 0,
              width: rootRect.width,
              height: rootRect.height,
              radius: 0,
              coverOpacity: 0,
              paperOpacity: 1,
              shadowRadius: 0,
            };
          },
        );
        this.readerMountTimerId = setTimeout(() => {
          this.readerMountTimerId = -1;
          if (seq !== this.morphSeq) {
            return;
          }
          this.selectedBook = book;
          this.readerMountReady = true;
          this.morphFinishTimerId = setTimeout(() => {
            this.morphFinishTimerId = -1;
            if (seq !== this.morphSeq) {
              return;
            }
            this.bookMorphState = createIdleBookMorphOverlayState();
            AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, '');
          }, 48);
        }, 230);
      }, 16);
      return;
    }

    // Closing reader -> cover screen with full-screen proxy first, then measure
    // target card rect on the next frame AFTER flushActiveProgressNow's Grid reorder
    // layout has settled so the morph lands directly on the book's final sorted slot.
    if (prevBook === null || rootRect === null) {
      this.bookMorphState = createIdleBookMorphOverlayState();
      AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, '');
      this.readerMountReady = false;
      this.selectedBook = null;
      return;
    }
    AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, prevBook.bookId);
    this.bookMorphState = {
      active: true,
      book: prevBook,
      paperBgHex: paperBgHex,
      x: 0,
      y: 0,
      width: rootRect.width,
      height: rootRect.height,
      radius: 0,
      coverOpacity: 0,
      paperOpacity: 1,
      shadowRadius: 0,
    };
    this.readerMountReady = false;
    this.selectedBook = null;
    this.morphStepTimerId = setTimeout(() => {
      this.morphStepTimerId = -1;
      if (seq !== this.morphSeq) {
        return;
      }
      const targetRect = measureBookMorphRectVp(uiCtx, resolveBookMorphCoverId(prevBook.bookId));
      if (targetRect === null) {
        AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, '');
        this.bookMorphState = createIdleBookMorphOverlayState();
        return;
      }
      uiCtx.animateTo(
        {
          curve: curves.springMotion(
            OMNI_MOTION.bookMorphResponse,
            OMNI_MOTION.bookMorphDampingFraction,
          ),
        },
        () => {
          this.bookMorphState = {
            active: true,
            book: prevBook,
            paperBgHex: paperBgHex,
            x: targetRect.x,
            y: targetRect.y,
            width: targetRect.width,
            height: targetRect.height,
            radius: OMNI_SHAPES.radiusCover,
            coverOpacity: 1,
            paperOpacity: 0,
            shadowRadius: 0,
          };
        },
      );
      this.morphFinishTimerId = setTimeout(() => {
        this.morphFinishTimerId = -1;
        if (seq !== this.morphSeq) {
          return;
        }
        AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_OPENED_ID_KEY, '');
        this.bookMorphState = createIdleBookMorphOverlayState();
      }, 280);
    }, 32);
  }

  private createUiBridge(): IndexUiBridge {
    return {
      getHostAbilityContext: (): common.UIAbilityContext | null => this.getHostAbilityContext(),
      getUIContext: (): UIContext => this.getUIContext(),
      getSelectedTabIndex: (): number => this.selectedTabIndex,
      setSelectedTabIndex: (index: number): void => { this.applySelectedTabIndex(index); },
      getBooks: (): Book[] => this.books,
      setBooks: (books: Book[]): void => { this.books = books; },
      getSelectedBook: (): Book | null => this.selectedBook,
      setSelectedBook: (book: Book | null): void => { this.applySelectedBook(book); },
      getReaderSettings: (): ReaderSettings => this.readerSettings,
      setReaderSettings: (settings: ReaderSettings): void => { this.readerSettings = settings; },
      getFeatureModules: (): FeatureModuleConfig => this.featureModules(),
      getCustomThemes: (): CustomThemeRecord[] => this.customThemes,
      setCustomThemes: (themes: CustomThemeRecord[]): void => {
        this.customThemes = mergeBuiltInAndUserCustomThemes(themes);
      },
      getTtsSkipConfig: (): TtsSkipRuleConfig => this.ttsSkipConfig,
      setTtsSkipConfig: (cfg: TtsSkipRuleConfig): void => { this.ttsSkipConfig = cfg; },
      getBookshelfFilterState: (): BookshelfFilterState => this.bookshelfFilterState,
      setBookshelfFilterState: (state: BookshelfFilterState): void => { this.bookshelfFilterState = state; },
      getBookGroups: (): BookGroupRecord[] => this.bookGroups,
      setBookGroups: (groups: BookGroupRecord[]): void => { this.bookGroups = groups; },
      getGroupMembershipMap: (): Record<string, string[]> => this.groupMembershipMap,
      setGroupMembershipMap: (map: Record<string, string[]>): void => { this.groupMembershipMap = map; },
      getSelectionMode: (): boolean => this.selectionMode,
      setSelectionMode: (on: boolean): void => { this.selectionMode = on; },
      getSelectedBookIds: (): string[] => this.selectedBookIds,
      setSelectedBookIds: (ids: string[]): void => { this.selectedBookIds = ids; },
      getShowBookshelfMoreMenu: (): boolean => this.showBookshelfMoreMenu,
      setShowBookshelfMoreMenu: (show: boolean): void => { this.showBookshelfMoreMenu = show; },
      getActionSheetBook: (): Book | null => this.actionSheetBook,
      setActionSheetBook: (book: Book | null): void => { this.actionSheetBook = book; },
      getDetailsModalBook: (): Book | null => this.detailsModalBook,
      setDetailsModalBook: (book: Book | null): void => { this.detailsModalBook = book; },
      getExportAllNotesMarkdown: (): string => this.exportAllNotesMarkdown,
      setExportAllNotesMarkdown: (md: string): void => { this.exportAllNotesMarkdown = md; },
      getSettingsSubPage: (): SettingsSubPage => this.settingsSubPage,
      setSettingsSubPage: (sub: SettingsSubPage): void => { this.settingsSubPage = sub; },
      getCacheSizeBytes: (): number => this.cacheSizeBytes,
      setCacheSizeBytes: (bytes: number): void => { this.cacheSizeBytes = bytes; },
      getAppIsDark: (): boolean => this.appIsDark,
      setAppIsDark: (isDark: boolean): void => { this.appIsDark = isDark; },
      getSystemColorModeIsDark: (): boolean => this.systemColorModeIsDark,
      getActiveOverlay: (): IndexActiveOverlay => this.activeOverlay,
      setActiveOverlay: (overlay: IndexActiveOverlay): void => { this.activeOverlay = overlay; },
      getBannerState: (): IndexBannerState => this.bannerState,
      setBannerState: (state: IndexBannerState): void => { this.bannerState = state; },
      getOpeningOverlay: (): BookOpeningUiState => this.openingOverlay,
      setOpeningOverlay: (state: BookOpeningUiState): void => { this.openingOverlay = state; },
      setImportProgress: (progress: BookImportProgress): void => { this.importProgress = progress; },
      getBackupUiState: (): BackupUiState => this.backupUiState,
      setBackupUiState: (state: BackupUiState): void => { this.backupUiState = state; },
      getStatsData: (): ReadingStatsUiData => this.statsData,
      setStatsData: (data: ReadingStatsUiData): void => { this.statsData = data; },
      getReplaceRulesState: (): ReplaceRulesUiState => this.replaceRulesState,
      setReplaceRulesState: (state: ReplaceRulesUiState): void => { this.replaceRulesState = state; },
      getSourcesState: (): SourcesUiState => this.sourcesState,
      setSourcesState: (state: SourcesUiState): void => { this.sourcesState = state; },
      getCloudSyncState: (): CloudSyncUiState => this.cloudSyncState,
      setCloudSyncState: (state: CloudSyncUiState): void => { this.cloudSyncState = state; },
      getTtsSnapshot: (): TtsEngineSnapshot => this.ttsSnapshot,
      setTtsSnapshot: (snap: TtsEngineSnapshot): void => { this.ttsSnapshot = snap; },
      getPendingContinuationPayload: (): string => this.pendingContinuationPayload,
      setPendingContinuationPayload: (payload: string): void => { this.pendingContinuationPayload = payload; },
      openBookInWorkspace: async (book: Book, overrideLocator?: Locator | null): Promise<void> => {
        if (this.bookshelfCtrl !== null) { await this.bookshelfCtrl.openBookInWorkspace(book, overrideLocator ?? null); }
      },
      publishContinuationSnapshot: (book: Book, locator: Locator): void => { this.bookshelfCtrl?.publishContinuationSnapshot(book, locator); },
      persistProgressForBook: (book: Book, locator: Locator, updatedAtMs?: number, pendingSync?: boolean): void => {
        this.bookshelfCtrl?.persistProgressForBook(book, locator, updatedAtMs, pendingSync);
      },
      persistReaderSettingsObject: (next: ReaderSettings): void => { this.settingsCtrl?.persistReaderSettingsObject(next); },
      refreshTtsReplacePreprocessor: (): void => { this.ttsCtrl?.refreshTtsReplacePreprocessor(); },
      refreshOnlineUpdates: async (): Promise<void> => {
        if (this.settingsCtrl !== null) { await this.settingsCtrl.ensureSyncService().refreshOnlineUpdates(); }
      },
      gcExpiredTrialBooks: async (): Promise<void> => {
        if (this.settingsCtrl !== null) { await this.settingsCtrl.ensureSyncService().gcExpiredTrialBooks(); }
      },
      showToastBanner: (msg: string): void => { this.settingsCtrl?.showToastBanner(msg); },
      setSyncBannerMessage: (msg: string): void => { this.settingsCtrl?.setSyncBannerMessage(msg); },
    };
  }

  aboutToAppear(): void {
    this.persistence.initialize(this.getHostAbilityContext());
    const ui = this.createUiBridge();
    this.ttsCtrl = new IndexTtsAndTimerController(this.persistence, ui, (): void => { this.settingsCtrl?.refreshReadingStatsSnapshot(); });
    this.settingsCtrl = new IndexSettingsAndStatsController(this.persistence, ui, (): void => { this.ttsCtrl?.stopTtsIfDisabled(); });
    this.bookshelfCtrl = new IndexBookshelfController(this.persistence, ui, this.ttsCtrl, this.settingsCtrl);
    this.refreshCachedFilteredBooks();
    this.bookshelfCtrl.hydrateColdStart();
    if (isAppDebugBuild()) {
      OmniAuditBridge.setJumpHandler((req: AuditJumpRequest): void => { void this.bookshelfCtrl?.handleAuditJump(req); });
    }
  }

  aboutToDisappear(): void {
    this.clearReaderMountTimer();
    this.ttsCtrl?.dispose();
    this.bookshelfCtrl?.flushActiveProgressNow();
    this.settingsCtrl?.dispose();
  }

  onPageShow(): void { this.bookshelfCtrl?.onPageShow(); }
  onPageHide(): void { this.bookshelfCtrl?.onPageHide(); }
  onBackPress(): boolean { return this.bookshelfCtrl !== null ? this.bookshelfCtrl.handleBackPress() : false; }
  private onAppBackgroundFlush(): void { this.bookshelfCtrl?.onAppBackgroundFlush(); }
  private onSystemColorModeChanged(): void { this.settingsCtrl?.onSystemColorModeChanged(); }
  private onPendingContinuationChanged(): void { this.bookshelfCtrl?.consumePendingContinuation(); }

  private refreshCachedFilteredBooks(): void {
    this.cachedFilteredSortedBooks = filterAndSortBookshelfItems(
      this.books,
      this.bookshelfFilterState,
      this.groupMembershipMap,
      this.bookshelfSearchQuery,
    );
    this.bookshelfCtrl?.onBooksRefreshed();
  }

  private getBookshelfColumnsTemplate(): string {
    const measuredWidth = this.bookshelfWidthVp > 0
      ? this.bookshelfWidthVp
      : (this.currentBreakpoint === 'sm' ? 390 : (this.currentBreakpoint === 'md' ? 720 : 1080));
    return buildColumnsTemplate(resolveOmniLayoutSpec(measuredWidth).bookshelfColumns);
  }

  @Builder
  private MainTabBody() {
    IndexMainTabHost({
      selectedTabIndex: this.selectedTabIndex,
      tabSlideDirection: this.tabSlideDirection,
      topSafeAreaVp: this.topSafeAreaVp,
      books: this.books,
      cachedFilteredSortedBooks: this.cachedFilteredSortedBooks,
      bookGroups: this.bookGroups,
      bookshelfFilterState: this.bookshelfFilterState,
      columnsTemplate: this.getBookshelfColumnsTemplate(),
      sortMode: this.sortMode,
      settingsSubPage: this.settingsSubPage,
      readerSettings: this.readerSettings,
      cacheSizeBytes: this.cacheSizeBytes,
      backupUiState: this.backupUiState,
      statsData: this.statsData,
      replaceRulesState: this.replaceRulesState,
      sourcesState: this.sourcesState,
      cloudSyncState: this.cloudSyncState,
      selectionMode: $selectionMode,
      selectedBookIds: $selectedBookIds,
      showSearchBar: $showSearchBar,
      bookshelfSearchQuery: $bookshelfSearchQuery,
      showBookshelfMoreMenu: $showBookshelfMoreMenu,
      persistence: this.persistence,
      bookshelfCtrl: this.bookshelfCtrl,
      settingsCtrl: this.settingsCtrl,
      ttsCtrl: this.ttsCtrl,
      onBookshelfWidthChanged: (w: number): void => {
        if (Math.abs(w - this.bookshelfWidthVp) >= 2) {
          this.bookshelfWidthVp = w;
        }
      },
      onChangeSortMode: (mode: BookshelfSortMode): void => {
        this.sortMode = mode;
        const nextFilter: BookshelfFilterState = {
          statusFilter: this.bookshelfFilterState.statusFilter,
          formatFilter: this.bookshelfFilterState.formatFilter,
          groupId: this.bookshelfFilterState.groupId,
          sortBy: mode === 'TITLE' ? 'title' : 'recent',
          viewMode: this.bookshelfFilterState.viewMode,
        };
        this.bookshelfFilterState = nextFilter;
        this.persistence.saveBookshelfFilterState(nextFilter).catch(() => {});
      },
      onUpdateFilterState: (next: BookshelfFilterState): void => {
        this.bookshelfFilterState = next;
        this.persistence.saveBookshelfFilterState(next).catch(() => {});
      },
      onOpenOverlay: (overlay: IndexActiveOverlay): void => { this.activeOverlay = overlay; },
      onOpenActionSheet: (book: Book): void => { this.actionSheetBook = book; },
      onSelectSettingsSubPage: (sub: SettingsSubPage): void => { this.settingsSubPage = sub; },
      onSelectTab: (index: number): void => { this.applySelectedTabIndex(index); },
    })
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        if (this.bannerState.continuationBannerMessage.length > 0) {
          Row({ space: 8 }) {
            Text(this.bannerState.continuationBannerMessage)
              .fontSize(13)
              .fontColor(this.appIsDark ? '#DBEAFE' : '#1E3A8A')
              .layoutWeight(1)
              .maxLines(2)
            Button('知道了')
              .fontSize(12)
              .height(28)
              .onClick(() => { this.settingsCtrl?.setContinuationBannerMessage(''); })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(this.appIsDark ? '#1E3A5F' : '#DBEAFE')
        }

        Stack() {
          Column() {
            if (this.currentBreakpoint === 'sm') {
              Column() {
                Column() { this.MainTabBody() }
                  .width('100%')
                  .layoutWeight(1)
                Column() {
                  WeReadBottomNavBar({
                    selectedTabIndex: this.selectedTabIndex,
                    appIsDark: this.appIsDark,
                    bottomSafeAreaVp: this.bottomSafeAreaVp,
                    showExploreTab: false,
                    showStatsTab: this.featureModules().statsAndCustomStylingEnabled,
                    onSelectTab: (index: number) => { this.bookshelfCtrl?.handleSelectBottomTab(index); },
                  })
                }
                .width('100%')
              }
              .width('100%')
              .height('100%')
            } else {
              Row() {
                Column() {
                  WeReadNavigationRail({
                    selectedTabIndex: this.selectedTabIndex,
                    appIsDark: this.appIsDark,
                    topSafeAreaVp: this.topSafeAreaVp,
                    bottomSafeAreaVp: this.bottomSafeAreaVp,
                    showExploreTab: false,
                    showStatsTab: this.featureModules().statsAndCustomStylingEnabled,
                    onSelectTab: (index: number) => { this.bookshelfCtrl?.handleSelectBottomTab(index); },
                  })
                }
                .height('100%')
                Column() { this.MainTabBody() }
                  .layoutWeight(1)
                  .height('100%')
              }
              .width('100%')
              .height('100%')
            }
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(this.selectedBook !== null ? HitTestMode.None : HitTestMode.Default)

          if (this.selectedBook !== null) {
            Column() {
              if (this.readerMountReady) {
                IndexReaderSessionBinder({
                  selectedBook: this.selectedBook,
                  readerSettings: this.readerSettings,
                  customThemes: this.customThemes,
                  replaceRulesState: this.replaceRulesState,
                  webDavConfig: this.cloudSyncState.webDavConfig,
                  persistence: this.persistence,
                  bookshelfCtrl: this.bookshelfCtrl,
                  ttsCtrl: this.ttsCtrl,
                  settingsCtrl: this.settingsCtrl,
                  ttsSnapshot: this.ttsSnapshot,
                  onOpenReplaceRules: () => { this.activeOverlay = 'REPLACE_RULES'; },
                  onBookMetadataUpdated: (updated: Book) => {
                    if (this.selectedBook !== null && this.selectedBook.bookId === updated.bookId) {
                      this.selectedBook = updated;
                    }
                    this.books = this.books.map((b: Book): Book => b.bookId === updated.bookId ? updated : b);
                  },
                })
              }
            }
            .width('100%')
            .height('100%')
            .zIndex(20)
            .clip(true)
            .backgroundColor(resolveTxtThemePalette(this.readerSettings.theme, this.customThemes).bgHex)
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(resolveOmniSurfacePalette(this.appIsDark).paperCanvas)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      IndexShellOverlaysHost({
        activeOverlay: this.activeOverlay,
        selectedBook: this.selectedBook,
        books: this.books,
        appIsDark: this.appIsDark,
        bottomSafeAreaVp: this.bottomSafeAreaVp,
        readerSettings: this.readerSettings,
        customThemes: this.customThemes,
        replaceRulesState: this.replaceRulesState,
        bannerState: this.bannerState,
        exportAllNotesMarkdown: this.exportAllNotesMarkdown,
        ttsSnapshot: this.ttsSnapshot,
        ttsSkipConfig: this.ttsSkipConfig,
        openingOverlay: this.openingOverlay,
        importProgress: this.importProgress,
        statsData: this.statsData,
        actionSheetBook: this.actionSheetBook,
        detailsModalBook: this.detailsModalBook,
        bookGroups: this.bookGroups,
        bookshelfFilterState: this.bookshelfFilterState,
        selectedBookIds: this.selectedBookIds,
        backupUiState: this.backupUiState,
        cloudSyncState: this.cloudSyncState,
        persistence: this.persistence,
        bookshelfCtrl: this.bookshelfCtrl,
        ttsCtrl: this.ttsCtrl,
        settingsCtrl: this.settingsCtrl,
        onDismissOverlay: () => { this.activeOverlay = 'NONE'; },
        onOpenOverlay: (overlay: IndexActiveOverlay) => { this.activeOverlay = overlay; },
        onDismissActionSheet: () => { this.actionSheetBook = null; },
        onDismissDetailsModal: () => { this.detailsModalBook = null; },
        onOpenDetails: (book: Book) => { this.detailsModalBook = book; },
        onMoveToGroup: (book: Book) => { this.selectedBookIds = [book.bookId]; this.activeOverlay = 'ASSIGN_GROUP'; },
        onStartBatchManage: (book: Book) => { this.selectionMode = true; this.selectedBookIds = [book.bookId]; },
        onResetFilterState: (reset: BookshelfFilterState) => { this.bookshelfFilterState = reset; },
        onAssignBooksDone: () => { this.selectionMode = false; this.selectedBookIds = []; },
        onClearExportMarkdown: () => { this.exportAllNotesMarkdown = ''; },
        onOpenNotesManager: (_bookId: string) => {
          this.activeOverlay = 'NONE';
          this.selectedTabIndex = 2;
          this.settingsSubPage = 'NOTES_MANAGER';
        },
      })
      BookMorphOverlay({
        morphState: this.bookMorphState,
      })
        .zIndex(50)
    }
    .id(OMNI_INDEX_ROOT_STACK_ID)
    .width('100%')
    .height('100%')
    .backgroundColor(resolveOmniSurfacePalette(this.appIsDark).paperCanvas)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
