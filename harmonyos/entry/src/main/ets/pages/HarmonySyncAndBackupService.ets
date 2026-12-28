import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  CustomThemeRecord,
  Locator,
  ReaderSettings,
  ReplaceRuleRecord,
  SyncRecord,
  pruneExpiredTrialBooks,
  sanitizeReaderSettings,
} from 'core_model';
import {
  FullSyncSummary,
  StandardWebDavClient,
  SyncCoordinator,
  WebDavConfig,
  formatFullSyncSummaryText,
  secondsToRoundedMinutes,
} from 'core_sync';
import { HarmonyArkDataPersistenceStore } from '../persistence/HarmonyArkDataPersistenceStore';
import { BackupPreviewCounts, LocalBackupManager } from '../persistence/LocalBackupManager';
import { extractAndCacheBookCover } from '../reader/EpubCoverCache';
import { BookNotesExportItem, formatAllBooksAnnotationsMarkdown } from '../reader/ReaderLookupService';

export function isLocalBookFileAccessible(localPath: string): boolean {
  if (localPath.length === 0) {
    return true;
  }
  try {
    return fileIo.accessSync(localPath);
  } catch {
    return false;
  }
}

export interface BackupUiState {
  preview: BackupPreviewCounts;
  busy: boolean;
  statusMessage: string;
}

export interface BookshelfGroupsBackupResult {
  filterState: BookshelfFilterState;
  bookGroups: BookGroupRecord[];
  groupMembershipMap: Record<string, string[]>;
  backupPreview: BackupPreviewCounts | null;
  unreadUpdatesMap: Record<string, number>;
}

export interface HarmonySyncServiceHost {
  getHostContext: () => common.UIAbilityContext | null;
  getPersistenceCoordinator: () => AppStatePersistenceCoordinator;
  getOrCreateArkDataStore: () => HarmonyArkDataPersistenceStore | null;
  getLocalBackupManager: () => LocalBackupManager | null;
  getBooks: () => Book[];
  setBooks: (next: Book[]) => void;
  getBookGroups: () => BookGroupRecord[];
  setBookGroups: (next: BookGroupRecord[]) => void;
  getGroupMembershipMap: () => Record<string, string[]>;
  setGroupMembershipMap: (next: Record<string, string[]>) => void;
  getReaderSettings: () => ReaderSettings;
  applyMergedReaderSettings: (merged: ReaderSettings) => Promise<void>;
  onReplaceRulesUpdated: (rules: ReplaceRuleRecord[]) => void;
  onCustomThemesUpdated: (themes: CustomThemeRecord[]) => void;
  persistProgressForBook: (
    book: Book,
    locator: Locator,
    updatedAtMs: number,
    pendingSync: boolean,
  ) => void;
  refreshReadingStatsSnapshot: () => Promise<void>;
  onBackupUiStateChanged: (next: BackupUiState) => void;
  onGroupsAndBackupRefreshed: (result: BookshelfGroupsBackupResult) => void;
  onUnreadUpdatesChanged: (next: Record<string, number>) => void;
  onRefreshUpdatesBusyChanged: (busy: boolean) => void;
  onExportAllNotesMarkdownReady: (markdown: string) => void;
  showToastBanner: (message: string) => void;
}

export class HarmonySyncAndBackupService {
  private readonly host: HarmonySyncServiceHost;
  private silentSyncCoordinator: SyncCoordinator | null = null;
  private silentSyncConfigKey: string = '';
  private readonly coverBackfillAttempted: Set<string> = new Set<string>();

  constructor(host: HarmonySyncServiceHost) {
    this.host = host;
  }

  ensureSilentSyncCoordinator(webDavConfig: WebDavConfig | null): SyncCoordinator | null {
    if (webDavConfig === null || webDavConfig.baseUrl.trim().length === 0) {
      this.silentSyncCoordinator = null;
      this.silentSyncConfigKey = '';
      return null;
    }
    const key = `${webDavConfig.baseUrl}|${webDavConfig.username}|${webDavConfig.password}|${webDavConfig.deviceId}|${webDavConfig.deviceName}`;
    if (this.silentSyncCoordinator === null || this.silentSyncConfigKey !== key) {
      this.silentSyncCoordinator = new SyncCoordinator(new StandardWebDavClient(webDavConfig));
      this.silentSyncConfigKey = key;
    }
    return this.silentSyncCoordinator;
  }

  triggerSilentAutoSyncIfReady(webDavConfig: WebDavConfig | null): void {
    const coordinator = this.ensureSilentSyncCoordinator(webDavConfig);
    if (webDavConfig === null || coordinator === null) {
      return;
    }
    const cfg = webDavConfig;
    coordinator.triggerSilentAutoSyncIfEligible(Date.now(), 5 * 60 * 1000, async () => {
      const summary = await this.runFullCloudSyncSummary(coordinator, cfg);
      return summary.errors.length === 0;
    }).catch((err: Error) => {
      hilog.warn(0x0000, 'YueDu', 'silentAutoSync failed: %{public}s', err.message);
    });
  }

  async syncSingleBookNow(book: Book, webDavConfig: WebDavConfig | null): Promise<void> {
    if (webDavConfig === null) {
      this.host.showToastBanner('请先在“设置 → 云同步（WebDAV）”配置 WebDAV');
      return;
    }
    const cfg = webDavConfig;
    const coordinator = new SyncCoordinator(new StandardWebDavClient(cfg));
    const hasLocalProgress = book.currentLocator !== undefined && book.currentLocator !== null &&
      (book.progressRatio > 0 || book.lastReadAt > book.addedAt);
    const rec: SyncRecord | null = hasLocalProgress && book.currentLocator
      ? {
          schemaVersion: 1,
          bookId: book.bookId,
          bookTitle: book.title,
          bookAuthor: book.author,
          format: book.format,
          deviceId: cfg.deviceId,
          deviceName: cfg.deviceName,
          platform: 'HARMONYOS',
          updatedAt: book.lastReadAt,
          locator: book.currentLocator,
        }
      : null;
    try {
      const outcome = await coordinator.syncBook(rec, book.bookId);
      if (outcome.type === 'PUSHED_LOCAL') {
        const persistence = this.host.getPersistenceCoordinator();
        if (persistence !== null) {
          await persistence.markProgressSynced(book.bookId);
        }
        this.host.showToastBanner(`《${book.title}》进度已上传云端`);
      } else if (outcome.type === 'APPLIED_REMOTE_SILENT' && outcome.remoteRecord && outcome.remoteRecord.locator) {
        this.host.persistProgressForBook(book, outcome.remoteRecord.locator, outcome.remoteRecord.updatedAt, false);
        this.host.showToastBanner(`《${book.title}》已更新为云端最新进度`);
      } else if (outcome.type === 'PROMPT_REMOTE_JUMP' && outcome.remoteRecord && outcome.remoteRecord.locator) {
        this.host.persistProgressForBook(book, outcome.remoteRecord.locator, outcome.remoteRecord.updatedAt, false);
        const dev = outcome.deviceName && outcome.deviceName.length > 0 ? outcome.deviceName : '其他设备';
        this.host.showToastBanner(`《${book.title}》已同步最新进度（来自 ${dev}）`);
      } else if (outcome.type === 'ERROR') {
        this.host.showToastBanner(`同步失败：${outcome.errorMessage ?? '网络错误'}`);
      } else {
        this.host.showToastBanner(`《${book.title}》已是最新进度`);
      }
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'syncSingleBookNow failed: %{public}s', `${err}`);
      this.host.showToastBanner('同步失败，请检查 WebDAV 网络连接');
    }
  }

  async syncAllBooksNow(webDavConfig: WebDavConfig | null): Promise<string> {
    if (webDavConfig === null) {
      return '请先保存 WebDAV 配置';
    }
    const cfg = webDavConfig;
    const coordinator = this.ensureSilentSyncCoordinator(cfg) ?? new SyncCoordinator(new StandardWebDavClient(cfg));
    const summary = await this.runFullCloudSyncSummary(coordinator, cfg);
    return formatFullSyncSummaryText(summary);
  }

  async runFullCloudSyncSummary(
    coordinator: SyncCoordinator,
    cfg: WebDavConfig,
  ): Promise<FullSyncSummary> {
    const persistence = this.host.getPersistenceCoordinator();
    const store = this.host.getOrCreateArkDataStore();
    const summary: FullSyncSummary = {
      progressSyncedCount: 0,
      annotationsTotalCount: 0,
      settingsUpdated: false,
      statsAddedMinutes: 0,
      errors: [],
    };

    try {
      const localGroups = store !== null
        ? await store.bookGroups.listAllGroups()
        : await persistence.listActiveBookGroups();
      const mergedGroups = await coordinator.syncBookGroups(localGroups);
      for (let i = 0; i < mergedGroups.length; i++) {
        await persistence.upsertBookGroup(mergedGroups[i]);
      }
      this.host.setBookGroups(await persistence.listActiveBookGroups());
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'syncBookGroups skipped: %{public}s', `${err}`);
    }

    // Online bookshelf and book source sync disabled (online book source feature detached).

    try {
      const localRules = store !== null
        ? await store.replaceRules.listAll()
        : await persistence.listActiveReplaceRules();
      const mergedRules = await coordinator.syncReplaceRules(localRules);
      await persistence.upsertReplaceRules(mergedRules);
      this.host.onReplaceRulesUpdated(await persistence.listActiveReplaceRules());
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'syncReplaceRules skipped: %{public}s', `${err}`);
    }

    const currentBooks = this.host.getBooks();
    if (cfg.syncProgress !== false) {
      for (let i = 0; i < currentBooks.length; i++) {
        const book = currentBooks[i];
        const hasLocalProgress = book.currentLocator !== undefined && book.currentLocator !== null &&
          (book.progressRatio > 0 || book.lastReadAt > book.addedAt);
        const rec: SyncRecord | null = hasLocalProgress && book.currentLocator
          ? {
              schemaVersion: 1,
              bookId: book.bookId,
              bookTitle: book.title,
              bookAuthor: book.author,
              format: book.format,
              deviceId: cfg.deviceId,
              deviceName: cfg.deviceName,
              platform: 'HARMONYOS',
              updatedAt: book.lastReadAt,
              locator: book.currentLocator,
            }
          : null;
        const outcome = await coordinator.syncBook(rec, book.bookId);
        if (outcome.type === 'PUSHED_LOCAL') {
          await persistence.markProgressSynced(book.bookId);
          summary.progressSyncedCount += 1;
        } else if (
          (outcome.type === 'APPLIED_REMOTE_SILENT' || outcome.type === 'PROMPT_REMOTE_JUMP') &&
          outcome.remoteRecord &&
          outcome.remoteRecord.locator
        ) {
          this.host.persistProgressForBook(book, outcome.remoteRecord.locator, outcome.remoteRecord.updatedAt, false);
          summary.progressSyncedCount += 1;
        } else if (outcome.type === 'ERROR') {
          summary.errors.push(outcome.errorMessage ?? '进度同步失败');
        }
      }
    }

    if (cfg.syncAnnotations !== false) {
      for (let i = 0; i < currentBooks.length; i++) {
        const book = currentBooks[i];
        const localBm = await persistence.listAllBookmarksForSync(book.bookId);
        const localHl = await persistence.listAllHighlightNotesForSync(book.bookId);
        const res = await coordinator.syncBookAnnotations(
          book.bookId,
          book.partialHash ?? '',
          localBm,
          localHl,
        );
        if (res.error !== undefined) {
          summary.errors.push(res.error);
        } else {
          await persistence.mergeRemoteBookmarks(book.bookId, res.mergedBookmarks);
          await persistence.mergeRemoteHighlightNotes(book.bookId, res.mergedHighlights);
          let activeCount = 0;
          for (let j = 0; j < res.mergedBookmarks.length; j++) {
            if (!res.mergedBookmarks[j].deleted) {
              activeCount += 1;
            }
          }
          for (let j = 0; j < res.mergedHighlights.length; j++) {
            if (!res.mergedHighlights[j].deleted) {
              activeCount += 1;
            }
          }
          summary.annotationsTotalCount += activeCount;
        }
      }
    }

    if (cfg.syncSettings !== false) {
      const sRes = await coordinator.syncReaderSettings(this.host.getReaderSettings());
      if (sRes.error !== undefined) {
        summary.errors.push(sRes.error);
      } else if (sRes.updatedLocal) {
        await this.host.applyMergedReaderSettings(sRes.mergedSettings);
        summary.settingsUpdated = true;
      }
    }

    if (cfg.syncStats !== false) {
      const localSessions = await persistence.listAllReadingSessions();
      const stRes = await coordinator.syncReadingSessions(localSessions);
      if (stRes.error !== undefined) {
        summary.errors.push(stRes.error);
      } else {
        await persistence.mergeRemoteReadingSessions(stRes.mergedSessions);
        summary.statsAddedMinutes = secondsToRoundedMinutes(stRes.addedDurationSec);
        await this.host.refreshReadingStatsSnapshot();
      }
    }

    return summary;
  }

  async gcExpiredTrialBooks(): Promise<void> {
    const booksSnapshot = this.host.getBooks();
    const evicted = pruneExpiredTrialBooks(booksSnapshot, Date.now());
    if (evicted.length === 0) {
      return;
    }
    const persistence = this.host.getPersistenceCoordinator();
    const evictedIds = new Set<string>();
    for (let i = 0; i < evicted.length; i++) {
      const id = evicted[i].bookId;
      evictedIds.add(id);
      try {
        await persistence.deleteBookCompletely(id);
      } catch (err) {
        hilog.warn(0x0000, 'YueDu', 'gcExpiredTrialBooks delete failed: %{public}s', `${err}`);
      }
    }
    this.host.setBooks(this.host.getBooks().filter((b: Book) => !evictedIds.has(b.bookId)));
  }

  async refreshOnlineUpdates(): Promise<void> {
    this.host.onUnreadUpdatesChanged({});
  }

  async handleCheckOnlineUpdates(_isCurrentlyRefreshing: boolean): Promise<void> {
  }

  async refreshBookshelfGroupsAndBackup(
    includeBackupPreview: boolean = true,
    _includeOnlineUpdates: boolean = false,
  ): Promise<void> {
    try {
      const store = this.host.getOrCreateArkDataStore();
      if (store === null) {
        return;
      }
      const persistence = this.host.getPersistenceCoordinator();
      const filterState = await store.loadBookshelfFilterState();
      const bookGroups = await persistence.listActiveBookGroups();
      const groupMembershipMap = await persistence.listAllBookGroupMemberships();
      let backupPreview: BackupPreviewCounts | null = null;
      if (includeBackupPreview) {
        const mgr = this.host.getLocalBackupManager();
        backupPreview = mgr !== null ? await mgr.collectPreviewCounts() : null;
      }
      const unreadUpdatesMap: Record<string, number> = {};
      this.host.onGroupsAndBackupRefreshed({
        filterState,
        bookGroups,
        groupMembershipMap,
        backupPreview,
        unreadUpdatesMap,
      });
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'refreshBookshelfGroupsAndBackup failed: %{public}s', `${err}`);
    }
  }

  async handleExportLocalBackup(currentPreview: BackupPreviewCounts): Promise<void> {
    const mgr = this.host.getLocalBackupManager();
    if (mgr === null) {
      return;
    }
    this.host.onBackupUiStateChanged({
      preview: currentPreview,
      busy: true,
      statusMessage: '正在打包备份...',
    });
    let nextPreview = currentPreview;
    let nextStatus = '';
    try {
      const manifest = await mgr.pickAndExportBackup();
      if (manifest !== null) {
        nextPreview = await mgr.collectPreviewCounts();
        nextStatus = `导出成功：${manifest.counts.books} 本书 · ${manifest.counts.groups} 个分组 · ${manifest.counts.fonts} 个字体`;
      }
    } catch (err) {
      nextStatus = `导出失败：${err}`;
    } finally {
      this.host.onBackupUiStateChanged({
        preview: nextPreview,
        busy: false,
        statusMessage: nextStatus,
      });
    }
  }

  async handleImportLocalBackup(currentPreview: BackupPreviewCounts): Promise<void> {
    const mgr = this.host.getLocalBackupManager();
    if (mgr === null) {
      return;
    }
    const persistence = this.host.getPersistenceCoordinator();
    this.host.onBackupUiStateChanged({
      preview: currentPreview,
      busy: true,
      statusMessage: '正在校验并还原备份...',
    });
    let nextPreview = currentPreview;
    let nextStatus = '';
    try {
      const summary = await mgr.pickAndImportBackup();
      if (summary !== null) {
        const hydrated = await persistence.hydrateColdStart();
        this.host.setBooks(hydrated.books);
        await this.host.applyMergedReaderSettings(sanitizeReaderSettings(hydrated.settings));
        this.host.onReplaceRulesUpdated(await persistence.listActiveReplaceRules());
        this.host.onCustomThemesUpdated(await persistence.listActiveCustomThemes());
        await this.host.refreshReadingStatsSnapshot();
        await this.refreshBookshelfGroupsAndBackup();
        nextPreview = await mgr.collectPreviewCounts();
        nextStatus =
          `已还原：匹配书籍 ${summary.matchedBooks} 本 · 新增 ${summary.addedBooks} 本 · 分组 ${summary.mergedGroups} 个 · 书签笔记 ${summary.mergedAnnotations} 条 · 时长 +${Math.floor(summary.addedDurationSec / 60)} 分钟 · 字体 ${summary.restoredFonts} 个`;
      }
    } catch (err) {
      nextStatus = `恢复失败：${err}`;
    } finally {
      this.host.onBackupUiStateChanged({
        preview: nextPreview,
        busy: false,
        statusMessage: nextStatus,
      });
    }
  }

  async launchAllBooksNotesExport(): Promise<void> {
    const persistence = this.host.getPersistenceCoordinator();
    const booksSnapshot = this.host.getBooks();
    const items: BookNotesExportItem[] = [];
    for (let i = 0; i < booksSnapshot.length; i++) {
      const b = booksSnapshot[i];
      const bms = await persistence.loadBookmarks(b.bookId);
      const hls = await persistence.loadHighlights(b.bookId);
      items.push({
        bookId: b.bookId,
        bookTitle: b.title,
        bookAuthor: b.author,
        bookmarks: bms,
        highlights: hls,
      });
    }
    const now = new Date();
    const yyyy = now.getFullYear();
    const mm = `${now.getMonth() + 1}`.padStart(2, '0');
    const dd = `${now.getDate()}`.padStart(2, '0');
    const md = formatAllBooksAnnotationsMarkdown(items, `${yyyy}-${mm}-${dd}`);
    if (!md.includes('## 《')) {
      this.host.showToastBanner('暂无可导出的书签或笔记');
      return;
    }
    this.host.onExportAllNotesMarkdownReady(md);
  }

  onExportMarkdownDirect(markdown: string): void {
    this.host.onExportAllNotesMarkdownReady(markdown);
  }

  async exportNotesMarkdownToFile(markdown: string): Promise<void> {
    try {
      const ctx = this.host.getHostContext();
      if (ctx === null) {
        this.host.showToastBanner('导出 Markdown 失败');
        return;
      }
      const now = new Date();
      const yyyy = now.getFullYear();
      const mm = `${now.getMonth() + 1}`.padStart(2, '0');
      const dd = `${now.getDate()}`.padStart(2, '0');
      const hh = `${now.getHours()}`.padStart(2, '0');
      const min = `${now.getMinutes()}`.padStart(2, '0');
      const opts = new picker.DocumentSaveOptions();
      opts.newFileNames = [`OmniReader_Notes_${yyyy}${mm}${dd}_${hh}${min}.md`];
      const docPicker = new picker.DocumentViewPicker(ctx);
      const uris = await docPicker.save(opts);
      if (uris.length > 0) {
        const f = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        try {
          fileIo.writeSync(f.fd, markdown);
        } finally {
          fileIo.closeSync(f);
        }
        this.host.onExportAllNotesMarkdownReady('');
        this.host.showToastBanner('全部笔记已导出为 Markdown 文件');
      }
    } catch (_err) {
      this.host.showToastBanner('导出 Markdown 失败');
    }
  }

  private hasValidCoverFile(coverUri: string | undefined | null): boolean {
    if (coverUri === undefined || coverUri === null || coverUri.trim().length === 0) {
      return false;
    }
    try {
      return fileIo.accessSync(coverUri) && fileIo.statSync(coverUri).size > 0;
    } catch {
      return false;
    }
  }

  async backfillMissingEpubCovers(): Promise<void> {
    const hostContext = this.host.getHostContext();
    if (hostContext === null) {
      return;
    }
    const persistence = this.host.getPersistenceCoordinator();
    const snapshot = [...this.host.getBooks()];
    for (let i = 0; i < snapshot.length; i++) {
      const target = snapshot[i];
      if (
        target.format !== 'EPUB' &&
        target.format !== 'MOBI' &&
        target.format !== 'AZW3' &&
        target.format !== 'FB2'
      ) {
        continue;
      }
      const localPath = target.localPath ?? '';
      if (localPath.length === 0 || this.coverBackfillAttempted.has(target.bookId)) {
        continue;
      }
      if (this.hasValidCoverFile(target.coverUri)) {
        this.coverBackfillAttempted.add(target.bookId);
        continue;
      }
      this.coverBackfillAttempted.add(target.bookId);
      try {
        const extracted = await extractAndCacheBookCover(
          hostContext.filesDir,
          hostContext.cacheDir,
          target.bookId,
          target.format,
          localPath,
        );
        if (extracted !== null && extracted.length > 0) {
          let updatedTarget: Book | null = null;
          const nextBooks: Book[] = [];
          const latestBooks = this.host.getBooks();
          for (let j = 0; j < latestBooks.length; j++) {
            const cur = latestBooks[j];
            if (cur.bookId === target.bookId) {
              const patched: Book = {
                bookId: cur.bookId,
                format: cur.format,
                title: cur.title,
                author: cur.author,
                coverUri: extracted,
                sourceType: cur.sourceType,
                localPath: cur.localPath,
                fileSize: cur.fileSize,
                partialHash: cur.partialHash,
                charset: cur.charset,
                bookUrl: cur.bookUrl,
                totalChapters: cur.totalChapters,
                addedAt: cur.addedAt,
                lastReadAt: cur.lastReadAt,
                progressRatio: cur.progressRatio,
                currentLocator: cur.currentLocator,
                groupName: cur.groupName,
                inBookshelf: cur.inBookshelf,
                isPinned: cur.isPinned,
                chapterRegexOverride: cur.chapterRegexOverride,
              };
              updatedTarget = patched;
              nextBooks.push(patched);
            } else {
              nextBooks.push(cur);
            }
          }
          this.host.setBooks(nextBooks);
          if (updatedTarget !== null) {
            await persistence.upsertBook(updatedTarget, false);
          }
        }
      } catch (err) {
        hilog.warn(0x0000, 'YueDu', 'backfillMissingEpubCovers non-fatal: %{public}s', `${err}`);
      }
    }
  }

}
