import { common } from '@kit.AbilityKit';
import { describe, expect, it } from '@ohos/hypium';
import {
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  CustomThemeRecord,
  FeatureModuleConfig,
  GlobalBackCoordinator,
  Locator,
  ReaderSettings,
  TtsSkipRuleConfig,
  createDefaultBookshelfFilterState,
  createDefaultReaderSettings,
  createDefaultTtsSkipRuleConfig,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import { HarmonyPersistenceFacade } from '../main/ets/persistence';
import { BookImportProgress } from '../main/ets/reader';
import { TtsEngineSnapshot } from '../main/ets/tts';
import { buildBookshelfOverflowMenuItems } from '../main/ets/pages/BookshelfTabView';
import { BackupUiState } from '../main/ets/pages/HarmonySyncAndBackupService';
import { IndexBookshelfController } from '../main/ets/pages/IndexBookshelfController';
import { NavTabItem, resolveVisibleNavTabs } from '../main/ets/pages/IndexBottomNavBar';
import {
  IndexUiBridge,
  SettingsSubPage,
  createInitialBackupUiState,
  createInitialReadingStatsUiData,
  createInitialTtsSnapshot,
} from '../main/ets/pages/IndexControllerTypes';
import {
  BookOpeningUiState,
  CloudSyncUiState,
  IndexActiveOverlay,
  IndexBannerState,
  ReadingStatsUiData,
  ReplaceRulesUiState,
  SourcesUiState,
} from '../main/ets/pages/IndexModalOverlays';
import { IndexSettingsAndStatsController } from '../main/ets/pages/IndexSettingsAndStatsController';
import { IndexTtsAndTimerController } from '../main/ets/pages/IndexTtsAndTimerController';

interface MockIndexState {
  selectedTabIndex: number;
  books: Book[];
  selectedBook: Book | null;
  readerSettings: ReaderSettings;
  customThemes: CustomThemeRecord[];
  ttsSkipConfig: TtsSkipRuleConfig;
  bookshelfFilterState: BookshelfFilterState;
  bookGroups: BookGroupRecord[];
  groupMembershipMap: Record<string, string[]>;
  selectionMode: boolean;
  selectedBookIds: string[];
  showBookshelfMoreMenu: boolean;
  actionSheetBook: Book | null;
  detailsModalBook: Book | null;
  exportAllNotesMarkdown: string;
  settingsSubPage: SettingsSubPage;
  cacheSizeBytes: number;
  appIsDark: boolean;
  activeOverlay: IndexActiveOverlay;
  bannerState: IndexBannerState;
  openingOverlay: BookOpeningUiState;
  backupUiState: BackupUiState;
  statsData: ReadingStatsUiData;
  replaceRulesState: ReplaceRulesUiState;
  sourcesState: SourcesUiState;
  cloudSyncState: CloudSyncUiState;
  ttsSnapshot: TtsEngineSnapshot;
  pendingContinuationPayload: string;
  toastMessages: string[];
  refreshOnlineUpdatesCalls: number;
}

function createMockIndexState(initialModules?: FeatureModuleConfig): MockIndexState {
  const baseSettings = createDefaultReaderSettings();
  const settings: ReaderSettings = initialModules !== undefined
    ? {
        schemaVersion: baseSettings.schemaVersion,
        theme: baseSettings.theme,
        fontSizeSp: baseSettings.fontSizeSp,
        lineHeightMultiplier: baseSettings.lineHeightMultiplier,
        letterSpacingEm: baseSettings.letterSpacingEm,
        paragraphSpacingDp: baseSettings.paragraphSpacingDp,
        pageTurnMode: baseSettings.pageTurnMode,
        dualColumnMode: baseSettings.dualColumnMode,
        ttsSpeechRate: baseSettings.ttsSpeechRate,
        featureModules: initialModules,
        updatedAt: baseSettings.updatedAt,
      }
    : baseSettings;
  return {
    selectedTabIndex: 0,
    books: [],
    selectedBook: null,
    readerSettings: settings,
    customThemes: [],
    ttsSkipConfig: createDefaultTtsSkipRuleConfig(),
    bookshelfFilterState: createDefaultBookshelfFilterState(),
    bookGroups: [],
    groupMembershipMap: {},
    selectionMode: false,
    selectedBookIds: [],
    showBookshelfMoreMenu: false,
    actionSheetBook: null,
    detailsModalBook: null,
    exportAllNotesMarkdown: '',
    settingsSubPage: 'NONE',
    cacheSizeBytes: 0,
    appIsDark: false,
    activeOverlay: 'NONE',
    bannerState: { syncBannerMessage: '', exitPromptMessage: '', continuationBannerMessage: '' },
    openingOverlay: { isOpeningBook: false, openingStageMessage: '' },
    backupUiState: createInitialBackupUiState(),
    statsData: createInitialReadingStatsUiData(),
    replaceRulesState: { rules: [], revision: 1, bookEnabledMap: {} },
    sourcesState: { snapshot: [], revision: 0 },
    cloudSyncState: { webDavConfig: null, unreadUpdatesMap: {}, isRefreshingUpdates: false },
    ttsSnapshot: createInitialTtsSnapshot(),
    pendingContinuationPayload: '',
    toastMessages: [],
    refreshOnlineUpdatesCalls: 0,
  };
}

function createMockUiBridge(state: MockIndexState): IndexUiBridge {
  return {
    getHostAbilityContext: (): common.UIAbilityContext | null => null,
    getUIContext: (): UIContext => {
      throw new Error('No UIContext in unit test');
    },
    getSelectedTabIndex: (): number => state.selectedTabIndex,
    setSelectedTabIndex: (index: number): void => { state.selectedTabIndex = index; },
    getBooks: (): Book[] => state.books,
    setBooks: (books: Book[]): void => { state.books = books; },
    getSelectedBook: (): Book | null => state.selectedBook,
    setSelectedBook: (book: Book | null): void => { state.selectedBook = book; },
    getReaderSettings: (): ReaderSettings => state.readerSettings,
    setReaderSettings: (settings: ReaderSettings): void => { state.readerSettings = settings; },
    getFeatureModules: (): FeatureModuleConfig => sanitizeFeatureModuleConfig(state.readerSettings.featureModules),
    getCustomThemes: (): CustomThemeRecord[] => state.customThemes,
    setCustomThemes: (themes: CustomThemeRecord[]): void => { state.customThemes = themes; },
    getTtsSkipConfig: (): TtsSkipRuleConfig => state.ttsSkipConfig,
    setTtsSkipConfig: (cfg: TtsSkipRuleConfig): void => { state.ttsSkipConfig = cfg; },
    getBookshelfFilterState: (): BookshelfFilterState => state.bookshelfFilterState,
    setBookshelfFilterState: (f: BookshelfFilterState): void => { state.bookshelfFilterState = f; },
    getBookGroups: (): BookGroupRecord[] => state.bookGroups,
    setBookGroups: (groups: BookGroupRecord[]): void => { state.bookGroups = groups; },
    getGroupMembershipMap: (): Record<string, string[]> => state.groupMembershipMap,
    setGroupMembershipMap: (map: Record<string, string[]>): void => { state.groupMembershipMap = map; },
    getSelectionMode: (): boolean => state.selectionMode,
    setSelectionMode: (on: boolean): void => { state.selectionMode = on; },
    getSelectedBookIds: (): string[] => state.selectedBookIds,
    setSelectedBookIds: (ids: string[]): void => { state.selectedBookIds = ids; },
    getShowBookshelfMoreMenu: (): boolean => state.showBookshelfMoreMenu,
    setShowBookshelfMoreMenu: (show: boolean): void => { state.showBookshelfMoreMenu = show; },
    getActionSheetBook: (): Book | null => state.actionSheetBook,
    setActionSheetBook: (book: Book | null): void => { state.actionSheetBook = book; },
    getDetailsModalBook: (): Book | null => state.detailsModalBook,
    setDetailsModalBook: (book: Book | null): void => { state.detailsModalBook = book; },
    getExportAllNotesMarkdown: (): string => state.exportAllNotesMarkdown,
    setExportAllNotesMarkdown: (md: string): void => { state.exportAllNotesMarkdown = md; },
    getSettingsSubPage: (): SettingsSubPage => state.settingsSubPage,
    setSettingsSubPage: (sub: SettingsSubPage): void => { state.settingsSubPage = sub; },
    getCacheSizeBytes: (): number => state.cacheSizeBytes,
    setCacheSizeBytes: (bytes: number): void => { state.cacheSizeBytes = bytes; },
    getAppIsDark: (): boolean => state.appIsDark,
    setAppIsDark: (isDark: boolean): void => { state.appIsDark = isDark; },
    getSystemColorModeIsDark: (): boolean => false,
    getActiveOverlay: (): IndexActiveOverlay => state.activeOverlay,
    setActiveOverlay: (overlay: IndexActiveOverlay): void => { state.activeOverlay = overlay; },
    getBannerState: (): IndexBannerState => state.bannerState,
    setBannerState: (banner: IndexBannerState): void => { state.bannerState = banner; },
    getOpeningOverlay: (): BookOpeningUiState => state.openingOverlay,
    setOpeningOverlay: (opening: BookOpeningUiState): void => { state.openingOverlay = opening; },
    setImportProgress: (_progress: BookImportProgress): void => {},
    getBackupUiState: (): BackupUiState => state.backupUiState,
    setBackupUiState: (backup: BackupUiState): void => { state.backupUiState = backup; },
    getStatsData: (): ReadingStatsUiData => state.statsData,
    setStatsData: (data: ReadingStatsUiData): void => { state.statsData = data; },
    getReplaceRulesState: (): ReplaceRulesUiState => state.replaceRulesState,
    setReplaceRulesState: (rules: ReplaceRulesUiState): void => { state.replaceRulesState = rules; },
    getSourcesState: (): SourcesUiState => state.sourcesState,
    setSourcesState: (sources: SourcesUiState): void => { state.sourcesState = sources; },
    getCloudSyncState: (): CloudSyncUiState => state.cloudSyncState,
    setCloudSyncState: (sync: CloudSyncUiState): void => { state.cloudSyncState = sync; },
    getTtsSnapshot: (): TtsEngineSnapshot => state.ttsSnapshot,
    setTtsSnapshot: (snap: TtsEngineSnapshot): void => { state.ttsSnapshot = snap; },
    getPendingContinuationPayload: (): string => state.pendingContinuationPayload,
    setPendingContinuationPayload: (payload: string): void => { state.pendingContinuationPayload = payload; },
    openBookInWorkspace: async (_book: Book, _overrideLocator?: Locator | null): Promise<void> => {},
    publishContinuationSnapshot: (_book: Book, _locator: Locator): void => {},
    persistProgressForBook: (_book: Book, _locator: Locator, _updatedAtMs?: number, _pendingSync?: boolean): void => {},
    persistReaderSettingsObject: (next: ReaderSettings): void => { state.readerSettings = next; },
    refreshTtsReplacePreprocessor: (): void => {},
    refreshOnlineUpdates: async (): Promise<void> => { state.refreshOnlineUpdatesCalls += 1; },
    gcExpiredTrialBooks: async (): Promise<void> => {},
    showToastBanner: (msg: string): void => { state.toastMessages.push(msg); },
    setSyncBannerMessage: (msg: string): void => { state.bannerState.syncBannerMessage = msg; },
  };
}

export default function m1FeatureModulesAndLazyLoadTest(): void {
  describe('M1FeatureModulesAndLazyLoadTest', () => {
    it('tts_controller_lazy_initialization_stays_null_before_use_and_when_disabled', 0, async () => {
      const persistence = new HarmonyPersistenceFacade();
      persistence.initialize(null);
      const state = createMockIndexState({
        ttsEnabled: false,
        syncAndBackupEnabled: true,
        transferAndOpdsEnabled: true,
        statsAndCustomStylingEnabled: true,
      });
      const ui = createMockUiBridge(state);
      const ttsCtrl = new IndexTtsAndTimerController(persistence, ui, () => {});

      expect(ttsCtrl.getTtsEngine() === null).assertTrue();
      const engineWhenDisabled = await ttsCtrl.ensureTtsInitialized();
      expect(engineWhenDisabled === null).assertTrue();
      expect(ttsCtrl.getTtsEngine() === null).assertTrue();
    });

    it('hides_removed_tab_and_falls_back_to_bookshelf', 0, () => {
      const allTabs: NavTabItem[] = resolveVisibleNavTabs(true);
      expect(allTabs.length).assertEqual(4);
      expect(allTabs[1].index).assertEqual(3);
      expect(allTabs[2].index).assertEqual(1);

      const visibleWhenDisabled: NavTabItem[] = resolveVisibleNavTabs(false);
      expect(visibleWhenDisabled.length).assertEqual(3);
      expect(visibleWhenDisabled[0].index).assertEqual(0);
      expect(visibleWhenDisabled[1].index).assertEqual(3);
      expect(visibleWhenDisabled[2].index).assertEqual(2);

      // Controller reconciliation falls back from tab 1 to Bookshelf (0)
      const persistence = new HarmonyPersistenceFacade();
      persistence.initialize(null);
      const state = createMockIndexState();
      state.selectedTabIndex = 1;
      state.settingsSubPage = 'NONE';
      state.activeOverlay = 'QUICK_IMPORT_SOURCE';
      const ui = createMockUiBridge(state);
      const settingsCtrl = new IndexSettingsAndStatsController(persistence, ui, () => {});

      const disabledSettings = createDefaultReaderSettings();
      disabledSettings.featureModules = {
        ttsEnabled: true,
        syncAndBackupEnabled: true,
        transferAndOpdsEnabled: true,
        statsAndCustomStylingEnabled: true,
      };
      settingsCtrl.reconcileFeatureModuleState(disabledSettings);

      expect(state.selectedTabIndex).assertEqual(0);
      expect(state.settingsSubPage).assertEqual('NONE');
      expect(state.activeOverlay).assertEqual('NONE');

      const backCoord = new GlobalBackCoordinator(2000);
      const decision = backCoord.handleBackPress(false, false, false, false, 'SETTINGS', 1000);
      expect(decision.action).assertEqual('SWITCH_TO_BOOKSHELF');
    });

    it('clicking_web_book_triggers_local_only_intercept', 0, async () => {
      const persistence = new HarmonyPersistenceFacade();
      persistence.initialize(null);
      const state = createMockIndexState({
        ttsEnabled: true,
        syncAndBackupEnabled: true,
        transferAndOpdsEnabled: true,
        statsAndCustomStylingEnabled: true,
      });
      const ui = createMockUiBridge(state);
      const ttsCtrl = new IndexTtsAndTimerController(persistence, ui, () => {});
      const settingsCtrl = new IndexSettingsAndStatsController(persistence, ui, () => {});
      const bookshelfCtrl = new IndexBookshelfController(persistence, ui, ttsCtrl, settingsCtrl);

      const webBook: Book = {
        bookId: 'web_test_1',
        format: 'WEB',
        title: '测试网文',
        author: '作者',
        sourceType: 'LOCAL',
        bookUrl: 'https://example.com/book/1',
        totalChapters: 100,
        addedAt: 1000,
        lastReadAt: 1000,
        progressRatio: 0.2,
      };

      await bookshelfCtrl.openBookInWorkspace(webBook, null);

      expect(state.selectedBook === null).assertTrue();
      expect(state.bannerState.syncBannerMessage.indexOf('仅支持本地书籍阅读') >= 0).assertTrue();
    });

    it('bookshelf_overflow_menu_contains_only_local_actions', 0, () => {
      const items = buildBookshelfOverflowMenuItems('RECENT');
      expect(items.length).assertEqual(2);
      expect(items.some((item) => item.id === 'group_manage')).assertTrue();
      expect(items.some((item) => item.id === 'batch_manage')).assertTrue();
      expect(items.some((item) => item.id === 'all_notes')).assertFalse();
      expect(items.some((item) => item.id === 'check_updates')).assertFalse();
      expect(items.some((item) => item.id === 'trial_history')).assertFalse();
    });
  });
}
