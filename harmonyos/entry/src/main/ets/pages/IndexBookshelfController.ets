import { AbilityConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  Book,
  GlobalBackCoordinator,
  Locator,
  STATUS_GROUP_FINISHED,
  isReservedStatusGroupId,
  sanitizeReaderSettings,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import { BookOpeningGuard } from '../common/BookOpeningGuard';
import {
  ProgressPersistencePayload,
  ReadingProgressPersistenceCoalescer,
} from '../common/ReadingProgressCoalescer';
import { applySystemBarTheme } from '../common/WindowSystemBarHelper';
import {
  ActiveReadingSnapshot,
  CONTINUATION_ACTIVE_SNAPSHOT_KEY,
  ContinuationCoordinator,
} from '../continuation/ContinuationCoordinator';
import { HarmonyPersistenceFacade, seedDebugBooksOnLaunch } from '../persistence';
import {
  AuditJumpRequest,
  BookImportProgress,
  createIdleBookImportProgress,
  importLocalBooksWithReport,
  isAppDebugBuild,
} from '../reader';
import {
  buildAuditAdjustedSettings,
  buildBookWithUpdatedProgress,
  buildHydratedBookWithLocator,
  buildPinnedBookCopy,
  buildPromotedBookshelfBook,
  mergeIncomingBookWithExisting,
  removeBooksByIds,
} from './IndexBookshelfHelpers';
import { IndexUiBridge } from './IndexControllerTypes';
import { IndexSettingsAndStatsController } from './IndexSettingsAndStatsController';
import { IndexTtsAndTimerController } from './IndexTtsAndTimerController';

/**
 * Domain controller for bookshelf & book lifecycle: cold-start hydration,
 * book opening/closing with BookOpeningGuard, reading progress coalescing,
 * import/delete/pin/edit, continuation handoff, tab navigation, and global back handling.
 */
export class IndexBookshelfController {
  private readonly persistence: HarmonyPersistenceFacade;
  private readonly ui: IndexUiBridge;
  private readonly ttsCtrl: IndexTtsAndTimerController;
  private readonly settingsCtrl: IndexSettingsAndStatsController;

  private readonly bookOpeningGuard: BookOpeningGuard = new BookOpeningGuard();
  private readonly continuationCoordinator: ContinuationCoordinator = new ContinuationCoordinator();
  private readonly backCoordinator: GlobalBackCoordinator = new GlobalBackCoordinator(2000);
  private readonly progressCoalescer: ReadingProgressPersistenceCoalescer;

  private missionContinueActive: boolean = false;
  private activeReaderOverlayDismiss: (() => boolean) | null = null;
  private isDeleteDialogOpen: boolean = false;
  private lastKnownLocator: Locator | null = null;
  private pendingAuditJumpAfterHydrate: AuditJumpRequest | null = null;
  private trialGcScheduled: boolean = false;

  constructor(
    persistence: HarmonyPersistenceFacade,
    ui: IndexUiBridge,
    ttsCtrl: IndexTtsAndTimerController,
    settingsCtrl: IndexSettingsAndStatsController,
  ) {
    this.persistence = persistence;
    this.ui = ui;
    this.ttsCtrl = ttsCtrl;
    this.settingsCtrl = settingsCtrl;
    this.progressCoalescer = new ReadingProgressPersistenceCoalescer(
      (payload: ProgressPersistencePayload) => {
        this.persistProgressForBook(payload.book, payload.locator, payload.updatedAtMs, payload.pendingSync);
      },
      500,
    );
  }

  setActiveReaderOverlayDismiss(dismissFn: (() => boolean) | null): void {
    this.activeReaderOverlayDismiss = dismissFn;
  }

  onBooksRefreshed(): void {
    if (this.pendingAuditJumpAfterHydrate !== null && this.ui.getBooks().length > 0) {
      const deferred = this.pendingAuditJumpAfterHydrate;
      this.pendingAuditJumpAfterHydrate = null;
      void this.handleAuditJump(deferred);
    }
  }

  async hydrateColdStart(): Promise<void> {
    try {
      const hydrated = await this.persistence.hydrateBooksAndSettingsOnly();
      if (hydrated.books.length > 0) {
        const curBooks = this.ui.getBooks();
        const merged: Book[] = [];
        const seen = new Set<string>();
        for (let i = 0; i < hydrated.books.length; i++) {
          merged.push(hydrated.books[i]);
          seen.add(hydrated.books[i].bookId);
        }
        for (let i = 0; i < curBooks.length; i++) {
          if (!seen.has(curBooks[i].bookId)) {
            merged.push(curBooks[i]);
          }
        }
        this.ui.setBooks(merged);
      }
      const safeSettings = sanitizeReaderSettings(hydrated.settings);
      this.ui.setReaderSettings(safeSettings);
      this.settingsCtrl.syncAppDarkMode(safeSettings.darkMode);
      this.settingsCtrl.reconcileFeatureModuleState(safeSettings);
      await this.settingsCtrl.ensureSyncService().refreshBookshelfGroupsAndBackup(false, false);
      if (safeSettings.theme.startsWith('custom:')) {
        await this.settingsCtrl.ensureCustomThemesLoaded();
      }
      if (isAppDebugBuild()) {
        try {
          const ctx = this.ui.getHostAbilityContext();
          if (ctx !== null) {
            const seedRes = await seedDebugBooksOnLaunch(ctx, this.persistence.getCoordinator());
            if (seedRes.seededBooks.length > 0) {
              const nextBooks = this.ui.getBooks().slice();
              for (let i = 0; i < seedRes.seededBooks.length; i++) {
                const seeded = seedRes.seededBooks[i];
                if (!nextBooks.some((b: Book) => b.bookId === seeded.bookId)) {
                  nextBooks.unshift(seeded);
                }
              }
              this.ui.setBooks(nextBooks);
            }
          }
        } catch {
          // Ignore debug book seed errors in previewer
        }
      }
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'hydrateBooksAndSettingsOnly failed: %{public}s', `${err}`);
    }
    this.consumePendingContinuation();
    this.settingsCtrl.ensureSyncService().backfillMissingEpubCovers().catch(() => {});
  }

  async handleAuditJump(req: AuditJumpRequest): Promise<void> {
    if (!isAppDebugBuild()) {
      return;
    }
    const nextSettings = buildAuditAdjustedSettings(this.ui.getReaderSettings(), req, Date.now());
    this.settingsCtrl.persistReaderSettingsObject(nextSettings);

    let targetBook: Book | null = this.ui.getSelectedBook();
    if (req.book.length > 0) {
      const needle = req.book.toLowerCase();
      const books = this.ui.getBooks();
      targetBook = null;
      for (let i = 0; i < books.length; i++) {
        const b = books[i];
        if (b.title.toLowerCase().indexOf(needle) >= 0 || b.bookId.toLowerCase().indexOf(needle) >= 0) {
          targetBook = b;
          break;
        }
      }
      if (targetBook === null) {
        this.pendingAuditJumpAfterHydrate = req;
        return;
      }
    }
    this.pendingAuditJumpAfterHydrate = null;
    if (targetBook === null) {
      return;
    }
    this.ui.setActiveOverlay('NONE');
    this.ui.setActionSheetBook(null);
    this.ui.setDetailsModalBook(null);
    const overrideLoc: Locator | null = (req.chapter >= 0 || req.charOffset >= 0)
      ? {
          format: targetBook.format,
          progressRatio: targetBook.progressRatio,
          chapterIndex: req.chapter >= 0 ? req.chapter : (targetBook.currentLocator?.chapterIndex ?? 0),
          charOffset: req.charOffset >= 0 ? req.charOffset : (targetBook.currentLocator?.charOffset ?? 0),
          chapterTitle: targetBook.currentLocator?.chapterTitle ?? '',
        }
      : null;
    const sel = this.ui.getSelectedBook();
    if (sel === null || sel.bookId !== targetBook.bookId) {
      await this.openBookInWorkspaceInternal(targetBook, overrideLoc, -1);
    }
  }

  private runWithTimeout<T>(promise: Promise<T>, timeoutMs: number, timeoutMessage: string): Promise<T> {
    let timerId: number = -1;
    const timeoutPromise = new Promise<T>((_resolve, reject) => {
      timerId = setTimeout(() => {
        reject(new Error(timeoutMessage));
      }, timeoutMs);
    });
    return Promise.race([promise, timeoutPromise]).finally(() => {
      if (timerId >= 0) {
        clearTimeout(timerId);
      }
    });
  }

  async openBookInWorkspace(book: Book, overrideLocator: Locator | null = null): Promise<void> {
    if (book.format === 'WEB') {
      this.settingsCtrl.showToastBanner(`《${book.title}》为非本地书籍，当前版本仅支持本地书籍阅读`);
      return;
    }
    const stage = `正在打开《${book.title}》…`;
    if (!this.bookOpeningGuard.beginOpen(book.title, stage)) {
      return;
    }
    const gen = this.bookOpeningGuard.getGeneration();
    this.ui.setOpeningOverlay({ isOpeningBook: true, openingStageMessage: this.bookOpeningGuard.openingStageMessage });
    try {
      await this.runWithTimeout(
        this.openBookInWorkspaceInternal(book, overrideLocator, gen),
        8000,
        `打开《${book.title}》超时，请重试`,
      );
      if (this.bookOpeningGuard.isActiveGeneration(gen)) {
        this.bookOpeningGuard.markReady(gen);
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : '打开书籍失败';
      if (this.bookOpeningGuard.isActiveGeneration(gen)) {
        this.bookOpeningGuard.markError(msg, gen);
        this.settingsCtrl.showToastBanner(`打开《${book.title}》失败：${msg}`);
      }
    } finally {
      if (this.bookOpeningGuard.getGeneration() === gen || !this.bookOpeningGuard.isOpeningBook) {
        this.ui.setOpeningOverlay({ isOpeningBook: false, openingStageMessage: '' });
      }
    }
  }

  private async openBookInWorkspaceInternal(
    book: Book,
    overrideLocator: Locator | null = null,
    openGen: number = -1,
  ): Promise<void> {
    let restoredLoc: Locator | null = overrideLocator ?? book.currentLocator ?? null;
    if (overrideLocator === null) {
      try {
        const persisted = await this.runWithTimeout(
          this.persistence.loadReadingProgress(book.bookId),
          2500,
          '读取阅读进度超时',
        );
        if (persisted !== null) {
          restoredLoc = persisted;
        }
      } catch (err) {
        hilog.warn(0x0000, 'YueDu', 'loadReadingProgress fallback: %{public}s', `${err}`);
      }
    }
    if (openGen >= 0 && !this.bookOpeningGuard.isActiveGeneration(openGen)) {
      return;
    }
    const hydratedBook: Book = restoredLoc !== null
      ? buildHydratedBookWithLocator(book, restoredLoc)
      : book;
    const fm = this.ui.getFeatureModules();
    this.settingsCtrl.ensureReplaceRulesLoaded().catch(() => {});
    if (fm.statsAndCustomStylingEnabled || this.ui.getReaderSettings().theme.startsWith('custom:')) {
      this.settingsCtrl.ensureCustomThemesLoaded().catch(() => {});
    }
    this.lastKnownLocator = null;
    this.ui.setSelectedBook(hydratedBook);
    if (this.ui.getReplaceRulesState().bookEnabledMap[hydratedBook.bookId] === undefined) {
      this.persistence.isBookReplaceEnabled(hydratedBook.bookId).then((on: boolean) => {
        this.settingsCtrl.setBookReplaceEnabledInMap(hydratedBook.bookId, on);
        this.ttsCtrl.refreshTtsReplacePreprocessor();
      }).catch(() => {});
    }
    this.ttsCtrl.startReadingTimerForBook(hydratedBook);
    if (restoredLoc !== null) {
      const snap: ActiveReadingSnapshot = { book: hydratedBook, locator: restoredLoc };
      AppStorage.setOrCreate<ActiveReadingSnapshot>(CONTINUATION_ACTIVE_SNAPSHOT_KEY, snap);
    }
    this.updateMissionContinueState(true);
  }



  closeActiveBook(): void {
    this.ttsCtrl.stopReadingTimerAndRefresh();
    this.flushActiveProgressNow();
    this.activeReaderOverlayDismiss = null;
    this.lastKnownLocator = null;
    this.ui.setSelectedBook(null);
    AppStorage.delete(CONTINUATION_ACTIVE_SNAPSHOT_KEY);
    this.updateMissionContinueState(false);
    applySystemBarTheme(this.ui.getAppIsDark());
  }

  cancelOpeningBook(): void {
    this.bookOpeningGuard.cancel('用户取消打开');
    this.ui.setOpeningOverlay({ isOpeningBook: false, openingStageMessage: '' });
  }

  private updateMissionContinueState(active: boolean): void {
    if (this.missionContinueActive === active) {
      return;
    }
    this.missionContinueActive = active;
    try {
      const hostContext = this.ui.getHostAbilityContext();
      if (hostContext !== null) {
        const state = active
          ? AbilityConstant.ContinueState.ACTIVE
          : AbilityConstant.ContinueState.INACTIVE;
        hostContext.setMissionContinueState(state).catch(() => {});
      }
    } catch {
      // Ignore in previewer/unit-test environments
    }
  }

  publishContinuationSnapshot(book: Book, locator: Locator): void {
    this.ttsCtrl.onUserInteraction();
    this.lastKnownLocator = locator;
    const latestBook = this.ui.getBooks().find((b: Book): boolean => b.bookId === book.bookId) ?? book;
    const snap: ActiveReadingSnapshot = { book: latestBook, locator };
    AppStorage.setOrCreate<ActiveReadingSnapshot>(CONTINUATION_ACTIVE_SNAPSHOT_KEY, snap);
    this.updateMissionContinueState(true);
    this.progressCoalescer.schedule(latestBook, locator, Date.now(), true);
  }

  flushActiveProgressNow(): void {
    this.progressCoalescer.flushNow();
  }

  persistProgressForBook(
    book: Book,
    locator: Locator,
    updatedAtMs: number = Date.now(),
    pendingSync: boolean = true,
  ): void {
    this.ttsCtrl.onUserInteraction();
    this.lastKnownLocator = locator;
    const updatedBook: Book = buildBookWithUpdatedProgress(book, locator, updatedAtMs);
    const books = this.ui.getBooks();
    const nextBooks: Book[] = [];
    for (let i = 0; i < books.length; i++) {
      if (books[i].bookId === book.bookId) {
        nextBooks.push(updatedBook);
      } else {
        nextBooks.push(books[i]);
      }
    }
    this.ui.setBooks(nextBooks);
    const currentGroupMap = this.ui.getGroupMembershipMap();
    const existingGroups = currentGroupMap[book.bookId] ?? [];
    const shouldAutoArchiveFinished =
      locator.progressRatio >= 0.995 && existingGroups.indexOf(STATUS_GROUP_FINISHED) < 0;
    if (shouldAutoArchiveFinished) {
      const nextGroups: string[] = [];
      for (let i = 0; i < existingGroups.length; i++) {
        if (!isReservedStatusGroupId(existingGroups[i])) {
          nextGroups.push(existingGroups[i]);
        }
      }
      nextGroups.push(STATUS_GROUP_FINISHED);
      const nextMap: Record<string, string[]> = {};
      const keys = Object.keys(currentGroupMap);
      for (let i = 0; i < keys.length; i++) {
        nextMap[keys[i]] = currentGroupMap[keys[i]];
      }
      nextMap[book.bookId] = nextGroups;
      this.ui.setGroupMembershipMap(nextMap);
      this.settingsCtrl.showToastBanner(`《${book.title}》已读完，已自动归档`);
    }
    const cfg = this.ui.getCloudSyncState().webDavConfig;
    const devId = cfg !== null ? cfg.deviceId : '';
    this.persistence.upsertBook(updatedBook, false).then(() => {
      this.persistence.saveReadingProgress(book.bookId, locator, devId, updatedAtMs, pendingSync);
      if (shouldAutoArchiveFinished) {
        this.persistence.getCoordinator().addBooksToGroup([book.bookId], STATUS_GROUP_FINISHED).catch(() => {});
      }
    }).catch(() => {});
  }

  consumePendingContinuation(): void {
    const raw = this.ui.getPendingContinuationPayload();
    if (raw.trim().length === 0) {
      return;
    }
    this.ui.setPendingContinuationPayload('');
    const books = this.ui.getBooks();
    const restored = this.continuationCoordinator.resolveRestore(raw, books);
    if ((restored.status === 'RESTORED_LOCAL' || restored.status === 'RESTORED_WEB') && restored.book !== null) {
      const targetBook = restored.book;
      const filtered: Book[] = books.filter((b: Book) => b.bookId !== targetBook.bookId);
      this.ui.setBooks([targetBook, ...filtered]);
      this.openBookInWorkspace(targetBook).catch(() => {});
      this.settingsCtrl.setContinuationBannerMessage(restored.message);
    } else {
      this.settingsCtrl.setContinuationBannerMessage(restored.message);
    }
  }

  async handleImportLocalTxt(): Promise<void> {
    try {
      const hostContext = this.ui.getHostAbilityContext();
      if (hostContext === null) {
        return;
      }
      const report = await importLocalBooksWithReport(hostContext, (progress: BookImportProgress) => {
        this.ui.setImportProgress({
          isImporting: true,
          currentIndex: progress.currentIndex,
          totalCount: progress.totalCount,
          fileName: progress.fileName,
          stage: progress.stage,
          fraction: Math.max(0.02, Math.min(0.92, progress.fraction * 0.92)),
        });
      });
      const importedList: Book[] = report.imported;
      if (importedList.length > 0) {
        const total = Math.max(1, importedList.length);
        this.ui.setImportProgress({
          isImporting: true,
          currentIndex: total,
          totalCount: total,
          fileName: importedList[importedList.length - 1].title,
          stage: '正在写入书架…',
          fraction: 0.96,
        });
        let updated: Book[] = [...this.ui.getBooks()];
        for (let i = 0; i < importedList.length; i++) {
          const item = importedList[i];
          const existing = updated.find((b: Book) => b.bookId === item.bookId);
          const mergedItem = mergeIncomingBookWithExisting(existing, item);
          updated = [mergedItem, ...updated.filter((b: Book) => b.bookId !== mergedItem.bookId)];
          await this.persistence.upsertBook(mergedItem, true);
        }
        this.ui.setBooks(updated);
        this.settingsCtrl.ensureSyncService().backfillMissingEpubCovers().catch(() => {});
        const msg = importedList.length === 1
          ? `已导入《${importedList[0].title}》`
          : `已导入 ${importedList.length} 本书籍`;
        this.settingsCtrl.showToastBanner(msg);
      } else if (report.unsupportedNames.length > 0 || report.failedMessages.length > 0) {
        this.settingsCtrl.showToastBanner('未导入有效书籍，请检查文件格式');
      }
    } catch {
      // User cancelled picker or storage access failed
    } finally {
      this.ui.setImportProgress(createIdleBookImportProgress());
    }
  }

  async onBookImported(book: Book, isManagedCopy: boolean): Promise<void> {
    const books = this.ui.getBooks();
    const existing = books.find((b: Book) => b.bookId === book.bookId);
    const mergedBook = mergeIncomingBookWithExisting(existing, book);
    const filtered = books.filter((b: Book) => b.bookId !== mergedBook.bookId);
    this.ui.setBooks([mergedBook, ...filtered]);
    await this.persistence.upsertBook(mergedBook, isManagedCopy);
    const fm = this.ui.getFeatureModules();
    await this.settingsCtrl.ensureSyncService().refreshBookshelfGroupsAndBackup(fm.syncAndBackupEnabled, false);
  }

  async promoteBookToBookshelf(targetBook: Book): Promise<void> {
    const promoted: Book = buildPromotedBookshelfBook(targetBook);
    const filtered: Book[] = this.ui.getBooks().filter((b: Book) => b.bookId !== promoted.bookId);
    this.ui.setBooks([promoted, ...filtered]);
    const sel = this.ui.getSelectedBook();
    if (sel !== null && sel.bookId === promoted.bookId) {
      this.ui.setSelectedBook(promoted);
    }
    await this.persistence.upsertBook(promoted, false);
    this.settingsCtrl.showToastBanner(`已将《${promoted.title}》加入书架`);
  }

  async togglePinBook(book: Book): Promise<void> {
    const nextPinned = book.isPinned !== true;
    const updated: Book = buildPinnedBookCopy(book, nextPinned);
    this.ui.setBooks(this.ui.getBooks().map((b: Book) => (b.bookId === book.bookId ? updated : b)));
    try {
      await this.persistence.upsertBook(updated, false);
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'persistBookInfo failed: %{public}s', `${err}`);
    }
    this.settingsCtrl.showToastBanner(nextPinned ? `已置顶《${book.title}》` : `已取消置顶《${book.title}》`);
  }

  async saveEditedBookDetails(updated: Book): Promise<void> {
    this.ui.setBooks(this.ui.getBooks().map((b: Book) => (b.bookId === updated.bookId ? updated : b)));
    this.ui.setDetailsModalBook(null);
    try {
      await this.persistence.upsertBook(updated, false, true);
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'persistBookInfo failed: %{public}s', `${err}`);
    }
    this.settingsCtrl.showToastBanner(`已更新《${updated.title}》信息`);
  }

  confirmDeleteBook(book: Book): void {
    try {
      this.isDeleteDialogOpen = true;
      this.ui.getUIContext().showAlertDialog({
        title: '移出书架',
        message: `确定要将《${book.title}》移出书架吗？将同时清理本地缓存与进度。`,
        cancel: () => {
          this.isDeleteDialogOpen = false;
        },
        primaryButton: {
          value: '取消',
          action: () => {
            this.isDeleteDialogOpen = false;
          },
        },
        secondaryButton: {
          value: '移除',
          fontColor: '#DC2626',
          action: () => {
            this.isDeleteDialogOpen = false;
            this.handleDeleteBook(book).catch(() => {});
          },
        },
      });
    } catch {
      this.isDeleteDialogOpen = false;
      this.handleDeleteBook(book).catch(() => {});
    }
  }

  async handleDeleteBook(book: Book): Promise<void> {
    const sel = this.ui.getSelectedBook();
    if (sel !== null && sel.bookId === book.bookId) {
      this.closeActiveBook();
    }
    this.ui.setBooks(this.ui.getBooks().filter((b: Book) => b.bookId !== book.bookId));
    const fm = this.ui.getFeatureModules();
    // Run cascading DB + async cache cleanup in background after UI frame commits,
    // and skip heavy LocalBackupManager.collectPreviewCounts() on the delete hot path.
    setTimeout(() => {
      void this.persistence.deleteBookCompletely(book.bookId).then(() => {
        return this.settingsCtrl.ensureSyncService().refreshBookshelfGroupsAndBackup(false, false);
      }).catch(() => {});
    }, 0);
  }

  deleteTrialBook(bookId: string): void {
    this.ui.setBooks(removeBooksByIds(this.ui.getBooks(), [bookId]));
    this.persistence.deleteBookCompletely(bookId).catch(() => {});
  }

  clearAllTrialBooks(targets: Book[]): void {
    const ids = targets.map((t: Book) => t.bookId);
    for (let i = 0; i < ids.length; i++) {
      this.persistence.deleteBookCompletely(ids[i]).catch(() => {});
    }
    this.ui.setBooks(removeBooksByIds(this.ui.getBooks(), ids));
    this.settingsCtrl.showToastBanner('已清空浏览历史');
  }

  async batchDeleteBooks(idsToDelete: string[]): Promise<void> {
    this.ui.setSelectionMode(false);
    this.ui.setSelectedBookIds([]);
    this.ui.setBooks(removeBooksByIds(this.ui.getBooks(), idsToDelete));
    const fm = this.ui.getFeatureModules();
    const idsCopy = idsToDelete.slice();
    setTimeout(() => {
      void (async (): Promise<void> => {
        for (let i = 0; i < idsCopy.length; i++) {
          await this.persistence.deleteBookCompletely(idsCopy[i]);
        }
        await this.settingsCtrl.ensureSyncService().refreshBookshelfGroupsAndBackup(false, false);
      })().catch(() => {});
    }, 0);
  }

  handleSelectBottomTab(index: number): void {
    const fm = this.ui.getFeatureModules();
    if (index === 1) {
      this.ui.setSelectedTabIndex(0);
      return;
    }
    if (index === 3 && !fm.statsAndCustomStylingEnabled) {
      this.ui.setSelectedTabIndex(0);
      return;
    }
    this.ui.setSelectedTabIndex(index);
    if (index === 3) {
      this.settingsCtrl.refreshReadingStatsSnapshot().catch(() => {});
      return;
    }
    if (index === 2) {
      this.ui.setSettingsSubPage('NONE');
      this.settingsCtrl.refreshCacheSize();
      if (fm.syncAndBackupEnabled) {
        this.settingsCtrl.ensureWebDavConfigLoaded().catch(() => {});
      }
      if (fm.statsAndCustomStylingEnabled) {
        this.settingsCtrl.refreshReadingStatsSnapshot().catch(() => {});
      }
      this.settingsCtrl.ensureReplaceRulesLoaded().catch(() => {});
      this.settingsCtrl.ensureSyncService().refreshBookshelfGroupsAndBackup(fm.syncAndBackupEnabled, false).catch(() => {});
    }
  }

  onPageShow(): void {
    if (this.ui.getSelectedBook() !== null) {
      this.ttsCtrl.onForeground();
    }
    if (this.ui.getFeatureModules().syncAndBackupEnabled) {
      this.settingsCtrl.ensureWebDavConfigLoaded().then((cfg: WebDavConfig | null) => {
        if (cfg !== null && this.ui.getFeatureModules().syncAndBackupEnabled) {
          this.settingsCtrl.ensureSyncService().triggerSilentAutoSyncIfReady(cfg);
        }
      }).catch(() => {});
    }
  }

  onPageHide(): void {
    if (this.ui.getSelectedBook() !== null) {
      this.ttsCtrl.onBackground();
    }
    this.flushActiveProgressNow();
  }

  onAppBackgroundFlush(): void {
    this.ttsCtrl.onBackground();
    this.flushActiveProgressNow();
  }

  private activeTabName(): string {
    const tab = this.ui.getSelectedTabIndex();
    if (tab === 3 && this.ui.getFeatureModules().statsAndCustomStylingEnabled) {
      return 'STATS';
    }
    if (tab === 2) {
      return 'SETTINGS';
    }
    return 'BOOKSHELF';
  }

  handleBackPress(): boolean {
    if (this.ui.getOpeningOverlay().isOpeningBook) {
      this.cancelOpeningBook();
      return true;
    }
    if (this.ui.getExportAllNotesMarkdown().length > 0) {
      this.ui.setExportAllNotesMarkdown('');
      return true;
    }
    if (this.ui.getDetailsModalBook() !== null) {
      this.ui.setDetailsModalBook(null);
      return true;
    }
    if (this.ui.getActiveOverlay() !== 'NONE') {
      this.ui.setActiveOverlay('NONE');
      return true;
    }
    if (this.ui.getActionSheetBook() !== null) {
      this.ui.setActionSheetBook(null);
      return true;
    }
    if (this.ui.getShowBookshelfMoreMenu()) {
      this.ui.setShowBookshelfMoreMenu(false);
      return true;
    }
    if (this.ui.getSelectionMode()) {
      this.ui.setSelectionMode(false);
      this.ui.setSelectedBookIds([]);
      return true;
    }
    const isReading = this.ui.getSelectedBook() !== null;
    if (this.isDeleteDialogOpen) {
      this.isDeleteDialogOpen = false;
      this.backCoordinator.handleBackPress(true, false, isReading, false, this.activeTabName());
      return true;
    }
    if (this.activeReaderOverlayDismiss !== null && this.activeReaderOverlayDismiss()) {
      this.backCoordinator.handleBackPress(false, true, isReading, false, this.activeTabName());
      return true;
    }
    if (!isReading && this.ui.getSelectedTabIndex() === 2 && this.ui.getSettingsSubPage() !== 'NONE') {
      this.ui.setSettingsSubPage('NONE');
      return true;
    }
    const decision = this.backCoordinator.handleBackPress(
      false,
      false,
      isReading,
      false,
      this.activeTabName(),
      Date.now(),
    );
    if (decision.action === 'CLOSE_READER' || decision.action === 'EXIT_FOCUS_MODE') {
      this.flushActiveProgressNow();
      this.closeActiveBook();
      return true;
    }
    if (decision.action === 'SWITCH_TO_BOOKSHELF') {
      this.ui.setSelectedTabIndex(0);
      return true;
    }
    if (decision.action === 'PROMPT_EXIT') {
      this.settingsCtrl.showExitPromptToast();
      return true;
    }
    this.flushActiveProgressNow();
    return false;
  }
}
