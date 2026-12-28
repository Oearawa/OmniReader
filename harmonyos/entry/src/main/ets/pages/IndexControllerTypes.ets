import { common } from '@kit.AbilityKit';
import {
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  CustomThemeRecord,
  FeatureModuleConfig,
  Locator,
  ReaderSettings,
  TtsSkipRuleConfig,
  createDefaultTtsSkipRuleConfig,
  epochMsToLocalDateKey,
  computeReadingStatsSnapshot,
} from 'core_model';
import { BookImportProgress } from '../reader';
import { TtsEngineSnapshot } from '../tts/TtsPlaybackEngine';
import { BackupUiState } from './HarmonySyncAndBackupService';
import {
  BookOpeningUiState,
  CloudSyncUiState,
  IndexActiveOverlay,
  IndexBannerState,
  ReadingStatsUiData,
  ReplaceRulesUiState,
  SourcesUiState,
} from './IndexModalOverlays';

export type SettingsSubPage =
  | 'NONE'
  | 'READING_INTERACTION'
  | 'APPEARANCE_LAYOUT'
  | 'FEATURE_MODULES'
  | 'TRANSFER_LIBRARY'
  | 'WEBDAV_SYNC'
  | 'NOTES_MANAGER'
  | 'STATS_STORAGE_ABOUT'
  | 'SUPPORT_AUTHOR';
export type BookshelfSortMode = 'RECENT' | 'TITLE';

export const SAMPLE_TXT_CONTENT: string =
  '第一章 陨落的天才\n' +
  '萧炎看着测验魔石碑上面闪亮得甚至有些刺眼的五个大字，嘴角有着一抹自嘲。\n' +
  '三年之前，他曾是乌坦城最为耀眼的少年，如今却沦为众人茶余饭后的谈资。\n' +
  '微风拂过青石广场，他轻轻攥紧了拳头，转身走向人群之外。\n\n' +
  '第二章 斗气大陆\n' +
  '这片大陆属于斗气的世界，没有花俏艳丽的魔法，有的，仅仅是繁衍到巅峰的斗气。\n' +
  '夜幕降临，后山静谧无声，一枚古朴的黑色戒指在月光下泛起微弱的涟漪。\n';

export function createInitialBackupUiState(): BackupUiState {
  return {
    preview: { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 },
    busy: false,
    statusMessage: '',
  };
}

export function createInitialReadingStatsUiData(): ReadingStatsUiData {
  return {
    snapshot: computeReadingStatsSnapshot([], epochMsToLocalDateKey(Date.now())),
    sessions: [],
  };
}

export function createInitialTtsSnapshot(): TtsEngineSnapshot {
  return {
    status: 'IDLE',
    bookId: '',
    bookTitle: '',
    bookAuthor: '',
    chapterIndex: 0,
    chapterTitle: '',
    sentenceIndex: 0,
    totalSentences: 0,
    currentSentenceText: '',
    currentCharOffset: 0,
    speed: 1.0,
    pitch: 1.0,
    errorMessage: '',
  };
}

export interface IndexUiBridge {
  getHostAbilityContext: () => common.UIAbilityContext | null;
  getUIContext: () => UIContext;

  getSelectedTabIndex: () => number;
  setSelectedTabIndex: (index: number) => void;

  getBooks: () => Book[];
  setBooks: (books: Book[]) => void;

  getSelectedBook: () => Book | null;
  setSelectedBook: (book: Book | null) => void;

  getReaderSettings: () => ReaderSettings;
  setReaderSettings: (settings: ReaderSettings) => void;
  getFeatureModules: () => FeatureModuleConfig;

  getCustomThemes: () => CustomThemeRecord[];
  setCustomThemes: (themes: CustomThemeRecord[]) => void;

  getTtsSkipConfig: () => TtsSkipRuleConfig;
  setTtsSkipConfig: (cfg: TtsSkipRuleConfig) => void;

  getBookshelfFilterState: () => BookshelfFilterState;
  setBookshelfFilterState: (state: BookshelfFilterState) => void;

  getBookGroups: () => BookGroupRecord[];
  setBookGroups: (groups: BookGroupRecord[]) => void;

  getGroupMembershipMap: () => Record<string, string[]>;
  setGroupMembershipMap: (map: Record<string, string[]>) => void;

  getSelectionMode: () => boolean;
  setSelectionMode: (on: boolean) => void;

  getSelectedBookIds: () => string[];
  setSelectedBookIds: (ids: string[]) => void;

  getShowBookshelfMoreMenu: () => boolean;
  setShowBookshelfMoreMenu: (show: boolean) => void;

  getActionSheetBook: () => Book | null;
  setActionSheetBook: (book: Book | null) => void;

  getDetailsModalBook: () => Book | null;
  setDetailsModalBook: (book: Book | null) => void;

  getExportAllNotesMarkdown: () => string;
  setExportAllNotesMarkdown: (md: string) => void;

  getSettingsSubPage: () => SettingsSubPage;
  setSettingsSubPage: (sub: SettingsSubPage) => void;

  getCacheSizeBytes: () => number;
  setCacheSizeBytes: (bytes: number) => void;

  getAppIsDark: () => boolean;
  setAppIsDark: (isDark: boolean) => void;

  getSystemColorModeIsDark: () => boolean;

  getActiveOverlay: () => IndexActiveOverlay;
  setActiveOverlay: (overlay: IndexActiveOverlay) => void;

  getBannerState: () => IndexBannerState;
  setBannerState: (state: IndexBannerState) => void;

  getOpeningOverlay: () => BookOpeningUiState;
  setOpeningOverlay: (state: BookOpeningUiState) => void;
  setImportProgress: (progress: BookImportProgress) => void;

  getBackupUiState: () => BackupUiState;
  setBackupUiState: (state: BackupUiState) => void;

  getStatsData: () => ReadingStatsUiData;
  setStatsData: (data: ReadingStatsUiData) => void;

  getReplaceRulesState: () => ReplaceRulesUiState;
  setReplaceRulesState: (state: ReplaceRulesUiState) => void;

  getSourcesState: () => SourcesUiState;
  setSourcesState: (state: SourcesUiState) => void;

  getCloudSyncState: () => CloudSyncUiState;
  setCloudSyncState: (state: CloudSyncUiState) => void;

  getTtsSnapshot: () => TtsEngineSnapshot;
  setTtsSnapshot: (snap: TtsEngineSnapshot) => void;

  getPendingContinuationPayload: () => string;
  setPendingContinuationPayload: (payload: string) => void;

  openBookInWorkspace: (book: Book, overrideLocator?: Locator | null) => Promise<void>;
  publishContinuationSnapshot: (book: Book, locator: Locator) => void;
  persistProgressForBook: (book: Book, locator: Locator, updatedAtMs?: number, pendingSync?: boolean) => void;
  persistReaderSettingsObject: (next: ReaderSettings) => void;
  refreshTtsReplacePreprocessor: () => void;
  refreshOnlineUpdates: () => Promise<void>;
  gcExpiredTrialBooks: () => Promise<void>;
  showToastBanner: (msg: string) => void;
  setSyncBannerMessage: (msg: string) => void;
}
