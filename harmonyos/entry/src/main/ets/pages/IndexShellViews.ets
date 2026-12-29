import {
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  CustomThemeRecord,
  FeatureModuleConfig,
  HighlightNoteRecord,
  Locator,
  NotesStatsSnapshot,
  ReaderSettings,
  ReplaceRuleRecord,
  TtsSkipRuleConfig,
  computeNotesStatsSnapshot,
  computeReadingStatsSnapshot,
  createDefaultBookshelfFilterState,
  createDefaultReaderSettings,
  createDefaultTtsSkipRuleConfig,
  createEmptyNotesStatsSnapshot,
  epochMsToLocalDateKey,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import { BookImportProgress, createIdleBookImportProgress } from '../reader';
import {
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  resolveMotionDurationMs,
} from '../common/OmniDesignTokens';
import { HarmonyPersistenceFacade } from '../persistence';
import { formatCacheBytes } from '../settings';
import {
  TtsChapterProvider,
  TtsEngineSnapshot,
  TtsPlaybackEngine,
  TtsSleepTimerController,
  TtsSleepTimerMode,
} from '../tts';
import { ReadingStatsTabView } from '../stats/ReadingStatsView';
import { BookshelfTabView } from './BookshelfTabView';
import { BackupUiState } from './HarmonySyncAndBackupService';
import { IndexBookshelfController } from './IndexBookshelfController';
import {
  buildBookProgressJson,
  buildTrialHistoryBooks,
  findBookDurationSec,
} from './IndexBookshelfHelpers';
import { IndexBookshelfModals } from './IndexBookshelfModals';
import {
  BookshelfSortMode,
  SAMPLE_TXT_CONTENT,
  SettingsSubPage,
} from './IndexControllerTypes';
import { IndexGlobalOverlays } from './IndexGlobalOverlays';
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
import { IndexSettingsRouter } from './IndexSettingsRouter';
import { IndexTtsAndTimerController } from './IndexTtsAndTimerController';
import { ReaderSessionHost } from './ReaderSessionHost';

@Component
export struct IndexMainTabHost {
  @Prop @Watch('onTabOrBooksChanged') selectedTabIndex: number = 0;
  @Prop tabSlideDirection: number = 0;
  @Prop topSafeAreaVp: number = 0;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop @Watch('onTabOrBooksChanged') books: Book[] = [];
  @Prop cachedFilteredSortedBooks: Book[] = [];
  @Prop bookGroups: BookGroupRecord[] = [];
  @Prop bookshelfFilterState: BookshelfFilterState = createDefaultBookshelfFilterState();
  @Prop columnsTemplate: string = '1fr 1fr 1fr';
  @Prop sortMode: BookshelfSortMode = 'RECENT';
  @Prop settingsSubPage: SettingsSubPage = 'NONE';
  @Prop readerSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop cacheSizeBytes: number = 0;
  @Prop backupUiState: BackupUiState = {
    preview: { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 },
    busy: false,
    statusMessage: '',
  };
  @Prop statsData: ReadingStatsUiData = {
    snapshot: computeReadingStatsSnapshot([], epochMsToLocalDateKey(Date.now())),
    sessions: [],
  };
  @Prop replaceRulesState: ReplaceRulesUiState = { rules: [], revision: 1, bookEnabledMap: {} };
  @Prop sourcesState: SourcesUiState = { snapshot: [], revision: 0 };
  @Prop cloudSyncState: CloudSyncUiState = { webDavConfig: null, unreadUpdatesMap: {}, isRefreshingUpdates: false };

  @Link selectionMode: boolean;
  @Link selectedBookIds: string[];
  @Link showSearchBar: boolean;
  @Link bookshelfSearchQuery: string;
  @Link showBookshelfMoreMenu: boolean;

  persistence: HarmonyPersistenceFacade | null = null;
  bookshelfCtrl: IndexBookshelfController | null = null;
  settingsCtrl: IndexSettingsAndStatsController | null = null;
  ttsCtrl: IndexTtsAndTimerController | null = null;

  onBookshelfWidthChanged: (w: number) => void = () => {};
  onChangeSortMode: (mode: BookshelfSortMode) => void = () => {};
  onUpdateFilterState: (next: BookshelfFilterState) => void = () => {};
  onOpenOverlay: (overlay: IndexActiveOverlay) => void = () => {};
  onOpenActionSheet: (book: Book) => void = () => {};
  onSelectSettingsSubPage: (sub: SettingsSubPage) => void = () => {};
  @State private notesStatsSnapshot: NotesStatsSnapshot = createEmptyNotesStatsSnapshot();
  @State private notesInitialBookId: string = '';

  onSelectTab: (index: number) => void = () => {};

  aboutToAppear(): void {
    this.reloadNotesStats();
  }

  private onTabOrBooksChanged(): void {
    if (this.selectedTabIndex === 3 || this.selectedTabIndex === 2) {
      this.reloadNotesStats();
    }
    if (this.selectedTabIndex === 2 && this.settingsSubPage === 'NONE') {
      this.notesInitialBookId = '';
    }
  }

  private reloadNotesStats(): void {
    if (this.persistence === null) {
      return;
    }
    this.persistence.getCoordinator().loadAllActiveHighlights(this.books).then((loaded: HighlightNoteRecord[]) => {
      this.notesStatsSnapshot = computeNotesStatsSnapshot(loaded, this.books, epochMsToLocalDateKey(Date.now()));
    }).catch(() => {});
  }

  private openNotesManagerForBook(bookId: string): void {
    this.notesInitialBookId = bookId;
    this.onSelectTab(2);
    this.onSelectSettingsSubPage('NOTES_MANAGER');
  }

  private fm(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  private tabContentTransition(): TransitionEffect {
    const durationMs: number = resolveMotionDurationMs(OMNI_MOTION.tabSwitchMs, this.reduceMotion);
    if (durationMs === 0) {
      return TransitionEffect.IDENTITY;
    }
    const enterShiftVp: number = this.tabSlideDirection * OMNI_MOTION.tabShiftVp;
    const appearEffect: TransitionEffect = enterShiftVp === 0
      ? TransitionEffect.OPACITY.animation({ duration: durationMs, curve: Curve.FastOutSlowIn })
      : TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: enterShiftVp }))
        .animation({ duration: durationMs, curve: Curve.FastOutSlowIn });
    const disappearEffect: TransitionEffect = TransitionEffect.OPACITY
      .animation({ duration: durationMs, curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appearEffect, disappearEffect);
  }

  build() {
    Stack() {
      if (this.selectedTabIndex === 0) {
        Column() {
          BookshelfTabView({
          topSafeAreaVp: this.topSafeAreaVp,
          filteredBooks: this.cachedFilteredSortedBooks,
          bookGroups: this.bookGroups,
          bookshelfFilterState: this.bookshelfFilterState,
          readingStatsSnapshot: this.statsData.snapshot,
          columnsTemplate: this.columnsTemplate,
          unreadUpdatesMap: this.cloudSyncState.unreadUpdatesMap,
          transferAndOpdsEnabled: this.fm().transferAndOpdsEnabled,
          statsAndCustomStylingEnabled: this.fm().statsAndCustomStylingEnabled,
          sortMode: this.sortMode,
          selectionMode: $selectionMode,
          selectedBookIds: $selectedBookIds,
          showSearchBar: $showSearchBar,
          bookshelfSearchQuery: $bookshelfSearchQuery,
          showBookshelfMoreMenu: $showBookshelfMoreMenu,
          getBookDurationSec: (bookId: string): number => findBookDurationSec(this.statsData.snapshot.bookRankings, bookId),
          onBookshelfWidthChanged: (w: number): void => this.onBookshelfWidthChanged(w),
          onUpdateFilterState: (next: BookshelfFilterState): void => this.onUpdateFilterState(next),
          onOpenGroupManager: (): void => this.onOpenOverlay('GROUP_MANAGER'),
          onOpenReadingStats: (): void => {
            this.settingsCtrl?.refreshReadingStatsSnapshot();
            this.onOpenOverlay('READING_STATS');
          },
          onOpenBook: (book: Book): void => {
            this.bookshelfCtrl?.openBookInWorkspace(book);
          },
          onOpenActionSheet: (book: Book): void => this.onOpenActionSheet(book),
          onImportLocalTxt: (): void => {
            this.bookshelfCtrl?.handleImportLocalTxt();
          },
          onChangeSortMode: (mode: 'RECENT' | 'TITLE'): void => this.onChangeSortMode(mode),
          onOpenBackupDialog: (): void => {
            this.settingsCtrl?.ensureSyncService().refreshBookshelfGroupsAndBackup(true, false);
            this.onOpenOverlay('BACKUP_DIALOG');
          },
          onOpenLanTransfer: (): void => this.onOpenOverlay('LAN_TRANSFER'),
          onOpenReplaceRules: (): void => {
            this.settingsCtrl?.ensureReplaceRulesLoaded().catch(() => {});
            this.onOpenOverlay('REPLACE_RULES');
          },
          onCheckOnlineUpdates: (): void => {},
          isRefreshingUpdates: this.cloudSyncState.isRefreshingUpdates,
          onOpenAllNotes: (): void => this.openNotesManagerForBook(''),
          onOpenTrialHistory: (): void => this.onOpenOverlay('TRIAL_HISTORY'),
          onExportAllNotes: (): void => {
            this.settingsCtrl?.ensureSyncService().launchAllBooksNotesExport();
          },
          onOpenAssignGroupDialog: (): void => this.onOpenOverlay('ASSIGN_GROUP'),
          onOpenBatchDeleteConfirm: (): void => this.onOpenOverlay('BATCH_DELETE'),
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.tabContentTransition())
      } else if (this.selectedTabIndex === 3) {
        Column() {
          ReadingStatsTabView({
            topSafeAreaVp: this.topSafeAreaVp,
            snapshot: this.statsData.snapshot,
            sessions: this.statsData.sessions,
            notesStats: this.notesStatsSnapshot,
            bookProgressJson: buildBookProgressJson(this.books),
            onOpenBook: (bookId: string): void => {
              const found = this.books.find((b: Book) => b.bookId === bookId);
              if (found !== undefined) {
                this.bookshelfCtrl?.openBookInWorkspace(found);
              }
            },
            onOpenNotesManager: (): void => {
              this.openNotesManagerForBook('');
            },
            onOpenNotesForBook: (bookId: string): void => {
              this.openNotesManagerForBook(bookId);
            },
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.tabContentTransition())
      } else if (this.settingsCtrl !== null) {
        Column() {
          IndexSettingsRouter({
          settingsSubPage: this.settingsSubPage,
          topSafeAreaVp: this.topSafeAreaVp,
          backupPreview: this.backupUiState.preview,
          backupBusy: this.backupUiState.busy,
          backupStatusMessage: this.backupUiState.statusMessage,
          settingsOverview: this.settingsCtrl.buildSettingsOverview(),
          readerSettings: this.readerSettings,
          replaceRuleCount: this.replaceRulesState.rules.length,
          webDavConfigured: this.cloudSyncState.webDavConfig !== null &&
            this.cloudSyncState.webDavConfig.baseUrl.trim().length > 0,
          cacheSizeLabel: formatCacheBytes(this.cacheSizeBytes),
          appVersionLabel: 'v1.3.0',
          books: this.books,
          notesInitialBookId: this.notesInitialBookId,
          persistenceCoordinator: this.persistence !== null ? this.persistence.getCoordinator() : null,
          credentialStore: this.settingsCtrl.getCredentialStore(),
          onJumpToNote: (note: HighlightNoteRecord): void => {
            const targetBook = this.books.find((b: Book) => b.bookId === note.bookId);
            if (targetBook === undefined) {
              this.settingsCtrl?.showToastBanner('该书籍已从书架移除，无法打开原文');
              return;
            }
            const jumpLocator: Locator = {
              format: targetBook.format,
              chapterIndex: note.chapterIndex,
              chapterTitle: note.chapterTitle,
              charOffset: note.startCharOffset,
              progressRatio: targetBook.progressRatio,
              epubCfi: note.cfiRange ?? undefined,
              anchorText: note.quoteText.substring(0, Math.min(32, note.quoteText.length)),
            };
            this.bookshelfCtrl?.openBookInWorkspace(targetBook, jumpLocator);
          },
          onExportBookMarkdown: (_title: string, md: string): void => {
            this.settingsCtrl?.ensureSyncService().onExportMarkdownDirect(md);
          },
          onBackToSettingsRoot: (): void => this.onSelectSettingsSubPage('NONE'),
          onSelectSettingsSubPage: (sub: SettingsSubPage): void => this.onSelectSettingsSubPage(sub),
          onOpenReplaceRules: (): void => {
            this.settingsCtrl?.ensureReplaceRulesLoaded().catch(() => {});
            this.onOpenOverlay('REPLACE_RULES');
          },
          onExportLocalBackup: (): void => {
            this.settingsCtrl?.ensureSyncService().handleExportLocalBackup(this.backupUiState.preview);
          },
          onImportLocalBackup: (): void => {
            this.settingsCtrl?.ensureSyncService().handleImportLocalBackup(this.backupUiState.preview);
          },
          onWebDavConfigSaved: (cfg: WebDavConfig): void => this.settingsCtrl?.onWebDavConfigSaved(cfg),
          onWebDavSyncNow: async (): Promise<string> => {
            if (this.settingsCtrl === null) {
              return '';
            }
            return this.settingsCtrl.ensureSyncService().syncAllBooksNow(this.cloudSyncState.webDavConfig);
          },
          onUpdateSettings: (next: ReaderSettings): void => {
            this.settingsCtrl?.persistReaderSettingsObject(next);
            const engine = this.ttsCtrl?.getTtsEngine() ?? null;
            if (engine !== null) {
              engine.setSpeed(next.ttsSpeechRate);
            }
          },
          onOpenReadingStats: (): void => {
            this.settingsCtrl?.refreshReadingStatsSnapshot().then(() => {
              this.onOpenOverlay('READING_STATS');
            }).catch(() => {
              this.onOpenOverlay('READING_STATS');
            });
          },
          onOpenTtsSettings: (): void => {
            this.ttsCtrl?.openTtsVoiceOverlay();
          },
          onOpenWebDavSync: (): void => {
            if (!this.fm().syncAndBackupEnabled) {
              return;
            }
            this.settingsCtrl?.ensureWebDavConfigLoaded().catch(() => {});
            this.onSelectSettingsSubPage('WEBDAV_SYNC');
          },
          onOpenLanTransfer: (): void => this.onOpenOverlay('LAN_TRANSFER'),
          onImportLocalBook: (): void => {
            this.bookshelfCtrl?.handleImportLocalTxt();
          },
          onOpenLocalBackup: (): void => {
            this.settingsCtrl?.ensureSyncService().refreshBookshelfGroupsAndBackup(true, false).catch(() => {});
            this.onOpenOverlay('BACKUP_DIALOG');
          },
          onOpenAllNotes: (): void => this.openNotesManagerForBook(''),
          onExportAllNotes: (): void => {
            this.settingsCtrl?.ensureSyncService().launchAllBooksNotesExport();
          },
          onClearCache: (): void => this.settingsCtrl?.handleClearCache(),
          onOpenSupportAuthor: (): void => this.onSelectSettingsSubPage('SUPPORT_AUTHOR'),
          onShowToast: (msg: string): void => this.settingsCtrl?.showToastBanner(msg),
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.tabContentTransition())
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
  }
}

@Component
export struct IndexShellOverlaysHost {
  @Prop activeOverlay: IndexActiveOverlay = 'NONE';
  @Prop selectedBook: Book | null = null;
  @Prop books: Book[] = [];
  @Prop appIsDark: boolean = false;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop readerSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop customThemes: CustomThemeRecord[] = [];
  @Prop replaceRulesState: ReplaceRulesUiState = { rules: [], revision: 1, bookEnabledMap: {} };
  @Prop bannerState: IndexBannerState = { syncBannerMessage: '', exitPromptMessage: '', continuationBannerMessage: '' };
  @Prop exportAllNotesMarkdown: string = '';
  @Prop ttsSnapshot: TtsEngineSnapshot = {
    status: 'IDLE', bookId: '', bookTitle: '', bookAuthor: '', chapterIndex: 0, chapterTitle: '',
    sentenceIndex: 0, totalSentences: 0, currentSentenceText: '', currentCharOffset: 0, speed: 1.0, pitch: 1.0, errorMessage: '',
  };
  @Prop ttsSkipConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  @Prop openingOverlay: BookOpeningUiState = { isOpeningBook: false, openingStageMessage: '' };
  @Prop importProgress: BookImportProgress = createIdleBookImportProgress();
  @Prop statsData: ReadingStatsUiData = {
    snapshot: computeReadingStatsSnapshot([], epochMsToLocalDateKey(Date.now())),
    sessions: [],
  };
  @Prop actionSheetBook: Book | null = null;
  @Prop detailsModalBook: Book | null = null;
  @Prop bookGroups: BookGroupRecord[] = [];
  @Prop bookshelfFilterState: BookshelfFilterState = createDefaultBookshelfFilterState();
  @Prop selectedBookIds: string[] = [];
  @Prop backupUiState: BackupUiState = {
    preview: { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 },
    busy: false,
    statusMessage: '',
  };
  @Prop cloudSyncState: CloudSyncUiState = { webDavConfig: null, unreadUpdatesMap: {}, isRefreshingUpdates: false };

  persistence: HarmonyPersistenceFacade | null = null;
  bookshelfCtrl: IndexBookshelfController | null = null;
  ttsCtrl: IndexTtsAndTimerController | null = null;
  settingsCtrl: IndexSettingsAndStatsController | null = null;

  onDismissOverlay: () => void = () => {};
  onOpenOverlay: (overlay: IndexActiveOverlay) => void = () => {};
  onDismissActionSheet: () => void = () => {};
  onDismissDetailsModal: () => void = () => {};
  onOpenDetails: (book: Book) => void = () => {};
  onMoveToGroup: (book: Book) => void = () => {};
  onStartBatchManage: (book: Book) => void = () => {};
  onResetFilterState: (reset: BookshelfFilterState) => void = () => {};
  onAssignBooksDone: () => void = () => {};
  onClearExportMarkdown: () => void = () => {};
  onOpenNotesManager: (bookId: string) => void = () => {};

  private fm(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.selectedBook === null) {
        IndexBookshelfModals({
          activeOverlay: this.activeOverlay,
          appIsDark: this.appIsDark,
          bottomSafeAreaVp: this.bottomSafeAreaVp,
          syncAndBackupEnabled: this.fm().syncAndBackupEnabled,
          books: this.books,
          trialBooks: buildTrialHistoryBooks(this.books),
          bookProgressJson: buildBookProgressJson(this.books),
          statsData: this.statsData,
          actionSheetBook: this.actionSheetBook,
          detailsModalBook: this.detailsModalBook,
          bookGroups: this.bookGroups,
          bookshelfFilterState: this.bookshelfFilterState,
          selectedBookIds: this.selectedBookIds,
          backupUiState: this.backupUiState,
          webDavConfig: this.cloudSyncState.webDavConfig,
          persistenceCoordinator: this.persistence !== null ? this.persistence.getCoordinator() : null,
          arkDataStore: this.persistence !== null ? this.persistence.getArkDataStore() : null,
          onDismissOverlay: () => this.onDismissOverlay(),
          onDismissActionSheet: () => this.onDismissActionSheet(),
          onDismissDetailsModal: () => this.onDismissDetailsModal(),
          onPickImportSourceFile: () => {},
          onImportSourceJson: (_payload: string) => {},
          onOpenBook: (book: Book, overrideLocator?: Locator) => {
            this.bookshelfCtrl?.openBookInWorkspace(book, overrideLocator ?? null).catch(() => {});
          },
          onExportAllNotes: () => {
            this.settingsCtrl?.ensureSyncService().launchAllBooksNotesExport();
          },
          onOpenNotesManager: () => {
            this.onOpenNotesManager('');
          },
          onOpenNotesForBook: (bookId: string) => {
            this.onOpenNotesManager(bookId);
          },
          onOpenDetails: (book: Book) => this.onOpenDetails(book),
          onTogglePin: (book: Book) => {
            this.bookshelfCtrl?.togglePinBook(book);
          },
          onSyncBook: (book: Book) => {
            if (!this.fm().syncAndBackupEnabled) {
              return;
            }
            this.settingsCtrl?.ensureWebDavConfigLoaded().then((cfg: WebDavConfig | null) => {
              this.settingsCtrl?.ensureSyncService().syncSingleBookNow(book, cfg);
            }).catch(() => {});
          },
          onMoveToGroup: (book: Book) => this.onMoveToGroup(book),
          onStartBatchManage: (book: Book) => this.onStartBatchManage(book),
          onRemoveFromShelf: (book: Book) => this.bookshelfCtrl?.confirmDeleteBook(book),
          onSaveEditedBook: async (updated: Book) => {
            if (this.bookshelfCtrl !== null) {
              await this.bookshelfCtrl.saveEditedBookDetails(updated);
            }
          },
          onShowToast: (msg: string) => this.settingsCtrl?.showToastBanner(msg),
          onPromoteTrialBook: (book: Book) => {
            this.bookshelfCtrl?.promoteBookToBookshelf(book).catch(() => {});
          },
          onDeleteTrialBook: (bookId: string) => this.bookshelfCtrl?.deleteTrialBook(bookId),
          onClearAllTrialBooks: (targets: Book[]) => this.bookshelfCtrl?.clearAllTrialBooks(targets),
          onRefreshGroupsAndBackup: async () => {
            if (this.settingsCtrl !== null) {
              await this.settingsCtrl.ensureSyncService().refreshBookshelfGroupsAndBackup(
                this.fm().syncAndBackupEnabled,
                false,
              );
            }
          },
          onResetFilterState: async (reset: BookshelfFilterState) => {
            this.onResetFilterState(reset);
            await this.persistence?.saveBookshelfFilterState(reset);
          },
          onAssignBooksDone: () => this.onAssignBooksDone(),
          onBatchDeleteBooks: async (idsToDelete: string[]) => {
            if (this.bookshelfCtrl !== null) {
              await this.bookshelfCtrl.batchDeleteBooks(idsToDelete);
            }
          },
          onExportBackup: () => {
            this.settingsCtrl?.ensureSyncService().handleExportLocalBackup(this.backupUiState.preview);
          },
          onImportBackup: () => {
            this.settingsCtrl?.ensureSyncService().handleImportLocalBackup(this.backupUiState.preview);
          },
        })
      }

      IndexGlobalOverlays({
        activeOverlay: this.activeOverlay,
        selectedBook: this.selectedBook,
        books: this.books,
        appIsDark: this.appIsDark,
        bottomSafeAreaVp: this.bottomSafeAreaVp,
        readerSettings: this.readerSettings,
        customThemes: this.customThemes,
        replaceRulesState: this.replaceRulesState,
        currentBookReplaceEnabled: this.selectedBook !== null && this.settingsCtrl !== null
          ? this.settingsCtrl.isCurrentBookReplaceEnabled(this.selectedBook.bookId)
          : true,
        bannerState: this.bannerState,
        exportAllNotesMarkdown: this.exportAllNotesMarkdown,
        ttsSnapshot: this.ttsSnapshot,
        ttsSkipConfig: this.ttsSkipConfig,
        openingOverlay: this.openingOverlay,
        importProgress: this.importProgress,
        persistenceCoordinator: this.persistence !== null ? this.persistence.getCoordinator() : null,
        arkDataStore: this.persistence !== null ? this.persistence.getArkDataStore() : null,
        getTtsEngine: (): TtsPlaybackEngine | null => this.ttsCtrl !== null ? this.ttsCtrl.getTtsEngine() : null,
        getSleepTimerController: (): TtsSleepTimerController | null =>
          this.ttsCtrl !== null ? this.ttsCtrl.ensureTtsSleepTimerController() : null,
        onDismissOverlay: () => this.onDismissOverlay(),
        onOpenOverlay: (overlay: IndexActiveOverlay) => {
          if (overlay === 'TTS_VOICE') {
            this.ttsCtrl?.openTtsVoiceOverlay();
            return;
          }
          this.onOpenOverlay(overlay);
        },
        onBookImported: async (book: Book, isManagedCopy: boolean): Promise<void> => {
          if (this.bookshelfCtrl !== null) {
            await this.bookshelfCtrl.onBookImported(book, isManagedCopy);
          }
        },
        onOpenBook: (book: Book): void => {
          this.bookshelfCtrl?.openBookInWorkspace(book);
        },
        onOpenBookById: (bookId: string): void => {
          const found = this.books.find((b: Book) => b.bookId === bookId);
          if (found !== undefined) {
            this.bookshelfCtrl?.openBookInWorkspace(found);
          }
        },
        onToggleBookReplaceEnabled: (enabled: boolean): void => this.settingsCtrl?.toggleBookReplaceEnabled(enabled),
        onReplaceRulesChanged: (rules: ReplaceRuleRecord[]): void => this.settingsCtrl?.onReplaceRulesChanged(rules),
        onSetSyncBannerMessage: (msg: string): void => this.settingsCtrl?.setSyncBannerMessage(msg),
        onClearExportAllNotesMarkdown: (): void => this.onClearExportMarkdown(),
        onExportNotesMarkdownToFile: (markdown: string): void => {
          this.settingsCtrl?.ensureSyncService().exportNotesMarkdownToFile(markdown).catch(() => {});
        },
        onCycleTtsSpeed: (nextSpeed: number): void => this.ttsCtrl?.onCycleTtsSpeed(nextSpeed),
        onSelectSleepTimerMode: (mode: TtsSleepTimerMode): void => this.ttsCtrl?.onSelectSleepTimerMode(mode),
        onCloseTts: (): void => this.ttsCtrl?.onCloseTts(),
        onSaveTtsSkipConfig: (cfg: TtsSkipRuleConfig): void => this.ttsCtrl?.onSaveTtsSkipConfig(cfg),
        onCancelOpeningBook: (): void => this.bookshelfCtrl?.cancelOpeningBook(),
      })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

@Component
export struct IndexReaderSessionBinder {
  @Prop selectedBook: Book;
  @Prop readerSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop customThemes: CustomThemeRecord[] = [];
  @Prop replaceRulesState: ReplaceRulesUiState = { rules: [], revision: 1, bookEnabledMap: {} };
  @Prop webDavConfig: WebDavConfig | null = null;
  @Prop ttsSnapshot: TtsEngineSnapshot = {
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

  persistence: HarmonyPersistenceFacade | null = null;
  bookshelfCtrl: IndexBookshelfController | null = null;
  ttsCtrl: IndexTtsAndTimerController | null = null;
  settingsCtrl: IndexSettingsAndStatsController | null = null;

  onOpenReplaceRules: () => void = () => {};
  onBookMetadataUpdated: (updated: Book) => void = () => {};

  build() {
    Column() {
      ReaderSessionHost({
        book: this.selectedBook,
        fallbackSampleText: SAMPLE_TXT_CONTENT,
        webDavConfig: this.webDavConfig,
        readerSettings: this.readerSettings,
        persistenceCoordinator: this.persistence !== null ? this.persistence.getCoordinator() : null,
        arkDataStore: this.persistence !== null ? this.persistence.getArkDataStore() : null,
        replaceRules: this.replaceRulesState.rules,
        replaceRulesRevision: this.replaceRulesState.revision,
        bookReplaceEnabled: this.settingsCtrl !== null
          ? this.settingsCtrl.isCurrentBookReplaceEnabled(this.selectedBook.bookId)
          : true,
        customThemes: this.customThemes,
        ttsSnapshot: this.ttsSnapshot,
        onUpsertCustomTheme: async (record: CustomThemeRecord): Promise<void> => {
          if (this.settingsCtrl !== null) {
            await this.settingsCtrl.upsertCustomTheme(record);
          }
        },
        onDeleteCustomTheme: async (themeId: string): Promise<void> => {
          if (this.settingsCtrl !== null) {
            await this.settingsCtrl.deleteCustomTheme(themeId);
          }
        },
        onOpenReplaceRules: () => {
          this.settingsCtrl?.ensureReplaceRulesLoaded().catch(() => {});
          this.onOpenReplaceRules();
        },
        onCloseBook: () => this.bookshelfCtrl?.closeActiveBook(),
        onPromoteToBookshelf: (targetBook: Book) => {
          this.bookshelfCtrl?.promoteBookToBookshelf(targetBook).catch(() => {});
        },
        onRefreshOnlineUpdates: () => {},
        onBookMetadataUpdated: (updated: Book) => this.onBookMetadataUpdated(updated),
        onLocatorUpdated: (loc: Locator) => {
          this.bookshelfCtrl?.publishContinuationSnapshot(this.selectedBook, loc);
        },
        onReaderSettingsChanged: (updated: ReaderSettings) => {
          this.settingsCtrl?.persistReaderSettingsObject(updated);
        },
        onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => {
          this.bookshelfCtrl?.setActiveReaderOverlayDismiss(dismissFn);
        },
        onRequestStartTts: (
          book: Book,
          chapterIndex: number,
          chapterTitle: string,
          chapterText: string,
          charOffset: number,
          provider: TtsChapterProvider,
        ) => {
          this.ttsCtrl?.handleRequestStartTts(book, chapterIndex, chapterTitle, chapterText, charOffset, provider);
        },
      })
    }
    .width('100%')
    .layoutWeight(1)
    .onTouch(() => {
      this.ttsCtrl?.onUserInteraction();
    })
  }
}
