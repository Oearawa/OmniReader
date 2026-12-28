import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  CustomThemeRecord,
  Locator,
  ReaderSettings,
  ReplaceRuleRecord,
  sanitizeFeatureModuleConfig,
  sanitizeReaderSettings,
} from 'core_model';
import {
  HarmonyAssetCredentialStore,
  WebDavConfig,
} from 'core_sync';
import { APP_THEME_STORAGE_KEY, OMNI_REDUCE_MOTION_STORAGE_KEY } from '../common/OmniDesignTokens';
import { APP_IS_DARK_STORAGE_KEY } from '../common/WeReadTheme';
import {
  SYSTEM_COLOR_MODE_IS_DARK_KEY,
  applySystemBarTheme,
} from '../common/WindowSystemBarHelper';
import {
  HarmonyArkDataPersistenceStore,
  HarmonyPersistenceFacade,
  LocalBackupManager,
} from '../persistence';
import {
  HarmonyCustomFontManager,
  upsertCustomThemeInList,
} from '../reader';
import {
  SettingsOverviewStats,
  clearAppCacheBytes,
  computeAppCacheSizeBytes,
  formatCacheBytes,
} from '../settings';
import {
  BackupUiState,
  BookshelfGroupsBackupResult,
  HarmonySyncAndBackupService,
} from './HarmonySyncAndBackupService';
import {
  buildSettingsOverviewStats,
  buildStampedReaderSettings,
  toReaderSettingsSavePayload,
} from './IndexBookshelfHelpers';
import { IndexUiBridge } from './IndexControllerTypes';
import { cloneReaderSettingsWithTheme } from './IndexGlobalOverlays';

/**
 * Domain controller for settings persistence, feature module reconciliation,
 * dark mode sync, reading stats, cache management, custom themes, WebDAV & backups,
 * and toast/banner messaging.
 */
export class IndexSettingsAndStatsController {
  private readonly persistence: HarmonyPersistenceFacade;
  private readonly ui: IndexUiBridge;
  private readonly onTtsDisabled: () => void;

  private readonly credentialStore: HarmonyAssetCredentialStore = new HarmonyAssetCredentialStore();
  private localBackupManager: LocalBackupManager | null = null;
  private syncService: HarmonySyncAndBackupService | null = null;
  private customThemesLoaded: boolean = false;
  private replaceRulesLoaded: boolean = false;
  private webDavConfigLoaded: boolean = false;
  private exitPromptTimerId: number = -1;
  private syncBannerTimerId: number = -1;

  constructor(
    persistence: HarmonyPersistenceFacade,
    ui: IndexUiBridge,
    onTtsDisabled: () => void,
  ) {
    this.persistence = persistence;
    this.ui = ui;
    this.onTtsDisabled = onTtsDisabled;
  }

  getCredentialStore(): HarmonyAssetCredentialStore {
    return this.credentialStore;
  }

  ensureLocalBackupManager(): LocalBackupManager | null {
    if (this.localBackupManager !== null) {
      return this.localBackupManager;
    }
    try {
      const ctx = this.ui.getHostAbilityContext();
      if (ctx === null) {
        return null;
      }
      const store = this.persistence.getOrCreateArkDataStore(ctx);
      if (store === null) {
        return null;
      }
      const fontMgr = new HarmonyCustomFontManager(ctx.filesDir);
      this.localBackupManager = new LocalBackupManager(ctx, store, fontMgr);
      return this.localBackupManager;
    } catch {
      return null;
    }
  }

  ensureSyncService(): HarmonySyncAndBackupService {
    if (this.syncService !== null) {
      return this.syncService;
    }
    this.syncService = new HarmonySyncAndBackupService({
      getHostContext: (): common.UIAbilityContext | null => this.ui.getHostAbilityContext(),
      getPersistenceCoordinator: (): AppStatePersistenceCoordinator => this.persistence.getCoordinator(),
      getOrCreateArkDataStore: (): HarmonyArkDataPersistenceStore | null =>
        this.persistence.getOrCreateArkDataStore(this.ui.getHostAbilityContext()),
      getLocalBackupManager: (): LocalBackupManager | null => this.ensureLocalBackupManager(),
      getBooks: (): Book[] => this.ui.getBooks(),
      setBooks: (next: Book[]): void => {
        this.ui.setBooks(next);
      },
      getBookGroups: (): BookGroupRecord[] => this.ui.getBookGroups(),
      setBookGroups: (next: BookGroupRecord[]): void => {
        this.ui.setBookGroups(next);
      },
      getGroupMembershipMap: (): Record<string, string[]> => this.ui.getGroupMembershipMap(),
      setGroupMembershipMap: (next: Record<string, string[]>): void => {
        this.ui.setGroupMembershipMap(next);
      },
      getReaderSettings: (): ReaderSettings => this.ui.getReaderSettings(),
      applyMergedReaderSettings: async (merged: ReaderSettings): Promise<void> => {
        await this.applyMergedReaderSettings(merged);
      },
      onReplaceRulesUpdated: (rules: ReplaceRuleRecord[]): void => {
        const cur = this.ui.getReplaceRulesState();
        this.ui.setReplaceRulesState({
          rules,
          revision: cur.revision + 1,
          bookEnabledMap: cur.bookEnabledMap,
        });
        this.ui.refreshTtsReplacePreprocessor();
      },
      onCustomThemesUpdated: (themes: CustomThemeRecord[]): void => {
        this.ui.setCustomThemes(themes);
      },
      persistProgressForBook: (
        book: Book,
        locator: Locator,
        updatedAtMs: number,
        pendingSync: boolean,
      ): void => {
        this.ui.persistProgressForBook(book, locator, updatedAtMs, pendingSync);
      },
      refreshReadingStatsSnapshot: async (): Promise<void> => {
        await this.refreshReadingStatsSnapshot();
      },
      onBackupUiStateChanged: (next: BackupUiState): void => {
        this.ui.setBackupUiState(next);
      },
      onGroupsAndBackupRefreshed: (result: BookshelfGroupsBackupResult): void => {
        this.ui.setBookshelfFilterState(result.filterState);
        this.ui.setBookGroups(result.bookGroups);
        this.ui.setGroupMembershipMap(result.groupMembershipMap);
        if (result.backupPreview !== null) {
          const curBackup = this.ui.getBackupUiState();
          this.ui.setBackupUiState({
            preview: result.backupPreview,
            busy: curBackup.busy,
            statusMessage: curBackup.statusMessage,
          });
        }
        const curSync = this.ui.getCloudSyncState();
        this.ui.setCloudSyncState({
          webDavConfig: curSync.webDavConfig,
          unreadUpdatesMap: result.unreadUpdatesMap,
          isRefreshingUpdates: curSync.isRefreshingUpdates,
        });
      },
      onUnreadUpdatesChanged: (next: Record<string, number>): void => {
        const curSync = this.ui.getCloudSyncState();
        this.ui.setCloudSyncState({
          webDavConfig: curSync.webDavConfig,
          unreadUpdatesMap: next,
          isRefreshingUpdates: curSync.isRefreshingUpdates,
        });
      },
      onRefreshUpdatesBusyChanged: (busy: boolean): void => {
        const curSync = this.ui.getCloudSyncState();
        this.ui.setCloudSyncState({
          webDavConfig: curSync.webDavConfig,
          unreadUpdatesMap: curSync.unreadUpdatesMap,
          isRefreshingUpdates: busy,
        });
      },
      onExportAllNotesMarkdownReady: (markdown: string): void => {
        this.ui.setExportAllNotesMarkdown(markdown);
      },
      showToastBanner: (message: string): void => {
        this.showToastBanner(message);
      },
    });
    return this.syncService;
  }

  async ensureReplaceRulesLoaded(): Promise<void> {
    if (this.replaceRulesLoaded) {
      return;
    }
    try {
      const loadedRules = await this.persistence.listActiveReplaceRules();
      const cur = this.ui.getReplaceRulesState();
      this.ui.setReplaceRulesState({
        rules: loadedRules,
        revision: cur.revision + 1,
        bookEnabledMap: cur.bookEnabledMap,
      });
      this.replaceRulesLoaded = true;
      this.ui.refreshTtsReplacePreprocessor();
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'ensureReplaceRulesLoaded failed: %{public}s', `${err}`);
    }
  }

  isCurrentBookReplaceEnabled(bookId: string): boolean {
    return this.ui.getReplaceRulesState().bookEnabledMap[bookId] !== false;
  }

  setBookReplaceEnabledInMap(bookId: string, enabled: boolean): void {
    const cur = this.ui.getReplaceRulesState();
    const next: Record<string, boolean> = {};
    const keys = Object.keys(cur.bookEnabledMap);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = cur.bookEnabledMap[keys[i]];
    }
    next[bookId] = enabled;
    this.ui.setReplaceRulesState({
      rules: cur.rules,
      revision: cur.revision + 1,
      bookEnabledMap: next,
    });
  }

  toggleBookReplaceEnabled(enabled: boolean): void {
    const selected = this.ui.getSelectedBook();
    if (selected !== null) {
      const bid = selected.bookId;
      this.setBookReplaceEnabledInMap(bid, enabled);
      this.ui.refreshTtsReplacePreprocessor();
      this.persistence.setBookReplaceEnabled(bid, enabled).catch(() => {});
    }
  }

  onReplaceRulesChanged(rules: ReplaceRuleRecord[]): void {
    const cur = this.ui.getReplaceRulesState();
    this.ui.setReplaceRulesState({
      rules,
      revision: cur.revision + 1,
      bookEnabledMap: cur.bookEnabledMap,
    });
    this.ui.refreshTtsReplacePreprocessor();
  }

  async ensureCustomThemesLoaded(): Promise<void> {
    if (this.customThemesLoaded) {
      return;
    }
    try {
      this.ui.setCustomThemes(await this.persistence.listActiveCustomThemes());
      this.customThemesLoaded = true;
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'ensureCustomThemesLoaded failed: %{public}s', `${err}`);
    }
  }

  async upsertCustomTheme(record: CustomThemeRecord): Promise<void> {
    this.ui.setCustomThemes(upsertCustomThemeInList(this.ui.getCustomThemes(), record));
    try {
      await this.persistence.upsertCustomTheme(record);
      this.ui.setCustomThemes(await this.persistence.listActiveCustomThemes());
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'upsertCustomTheme failed: %{public}s', `${err}`);
    }
  }

  async deleteCustomTheme(themeId: string): Promise<void> {
    this.ui.setCustomThemes(
      this.ui.getCustomThemes().filter((ct: CustomThemeRecord): boolean => ct.themeId !== themeId),
    );
    try {
      await this.persistence.softDeleteCustomTheme(themeId);
      this.ui.setCustomThemes(await this.persistence.listActiveCustomThemes());
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'softDeleteCustomTheme failed: %{public}s', `${err}`);
    }
    if (this.ui.getReaderSettings().theme === `custom:${themeId}`) {
      this.persistReaderSettingsObject(cloneReaderSettingsWithTheme(this.ui.getReaderSettings(), 'sepia'));
    }
  }

  async ensureWebDavConfigLoaded(): Promise<WebDavConfig | null> {
    if (!this.ui.getFeatureModules().syncAndBackupEnabled) {
      return null;
    }
    if (this.webDavConfigLoaded) {
      return this.ui.getCloudSyncState().webDavConfig;
    }
    try {
      const cfg = await this.credentialStore.load();
      const cur = this.ui.getCloudSyncState();
      this.ui.setCloudSyncState({
        webDavConfig: cfg,
        unreadUpdatesMap: cur.unreadUpdatesMap,
        isRefreshingUpdates: cur.isRefreshingUpdates,
      });
      this.webDavConfigLoaded = true;
      return cfg;
    } catch {
      return null;
    }
  }

  onWebDavConfigSaved(cfg: WebDavConfig): void {
    const cur = this.ui.getCloudSyncState();
    this.ui.setCloudSyncState({
      webDavConfig: cfg,
      unreadUpdatesMap: cur.unreadUpdatesMap,
      isRefreshingUpdates: cur.isRefreshingUpdates,
    });
    this.webDavConfigLoaded = true;
  }

  async refreshReadingStatsSnapshot(): Promise<void> {
    try {
      const snapshot = await this.persistence.getReadingStatsSnapshot();
      const sessions = await this.persistence.listAllReadingSessions();
      this.ui.setStatsData({ snapshot, sessions });
    } catch {
      // Keep existing snapshot on previewer/error
    }
  }

  onSystemColorModeChanged(): void {
    if ((this.ui.getReaderSettings().darkMode ?? 'system') === 'system') {
      this.syncAppDarkMode('system');
    }
  }

  syncAppDarkMode(mode?: string): void {
    let isDark = false;
    if (mode === 'dark') {
      isDark = true;
    } else if (mode === 'light') {
      isDark = false;
    } else if (AppStorage.has(SYSTEM_COLOR_MODE_IS_DARK_KEY)) {
      isDark = this.ui.getSystemColorModeIsDark();
    } else {
      const ctx = this.ui.getHostAbilityContext();
      isDark = ctx !== null ? ctx.config.colorMode === 0 : false;
    }
    this.ui.setAppIsDark(isDark);
    AppStorage.setOrCreate<boolean>(APP_IS_DARK_STORAGE_KEY, isDark);
    AppStorage.setOrCreate<string>(APP_THEME_STORAGE_KEY, this.ui.getReaderSettings().appTheme ?? 'paper');
    if (!AppStorage.has(OMNI_REDUCE_MOTION_STORAGE_KEY)) {
      AppStorage.setOrCreate<boolean>(OMNI_REDUCE_MOTION_STORAGE_KEY, false);
    }
    if (this.ui.getSelectedBook() === null) {
      applySystemBarTheme(isDark);
    }
  }

  refreshCacheSize(): void {
    try {
      const ctx = this.ui.getHostAbilityContext();
      if (ctx !== null) {
        this.ui.setCacheSizeBytes(computeAppCacheSizeBytes(ctx.cacheDir, ctx.filesDir));
      }
    } catch {
      this.ui.setCacheSizeBytes(0);
    }
  }

  handleClearCache(): void {
    try {
      const ctx = this.ui.getHostAbilityContext();
      if (ctx === null) {
        this.showToastBanner('暂无可清理缓存');
        return;
      }
      const freed = clearAppCacheBytes(ctx.cacheDir, ctx.filesDir);
      this.ui.setCacheSizeBytes(computeAppCacheSizeBytes(ctx.cacheDir, ctx.filesDir));
      this.showToastBanner(freed > 0 ? `已清理 ${formatCacheBytes(freed)} 缓存` : '暂无可清理缓存');
    } catch {
      this.showToastBanner('暂无可清理缓存');
    }
  }

  persistReaderSettingsObject(next: ReaderSettings): void {
    const stamped = buildStampedReaderSettings(next, Date.now());
    this.ui.setReaderSettings(stamped);
    this.syncAppDarkMode(stamped.darkMode);
    this.reconcileFeatureModuleState(stamped);
    this.persistence.saveReaderSettings(toReaderSettingsSavePayload(stamped));
  }

  async applyMergedReaderSettings(merged: ReaderSettings): Promise<void> {
    const safe = sanitizeReaderSettings(merged);
    this.ui.setReaderSettings(safe);
    this.syncAppDarkMode(safe.darkMode);
    this.reconcileFeatureModuleState(safe);
    this.persistence.saveReaderSettings(toReaderSettingsSavePayload(safe));
  }

  reconcileFeatureModuleState(settings: ReaderSettings): void {
    const fm = sanitizeFeatureModuleConfig(settings.featureModules);
    if (this.ui.getSelectedTabIndex() === 1) {
      this.ui.setSelectedTabIndex(0);
    }
    const ov = this.ui.getActiveOverlay();
    if (ov === 'QUICK_IMPORT_SOURCE') {
      this.ui.setActiveOverlay('NONE');
    }
    if (!fm.ttsEnabled) {
      this.onTtsDisabled();
      if (this.ui.getActiveOverlay() === 'TTS_VOICE') {
        this.ui.setActiveOverlay('NONE');
      }
    }
    if (!fm.syncAndBackupEnabled) {
      if (this.ui.getSettingsSubPage() === 'WEBDAV_SYNC') {
        this.ui.setSettingsSubPage('NONE');
      }
      if (this.ui.getActiveOverlay() === 'BACKUP_DIALOG') {
        this.ui.setActiveOverlay('NONE');
      }
    }
    if (!fm.transferAndOpdsEnabled) {
      const ov = this.ui.getActiveOverlay();
      if (ov === 'LAN_TRANSFER' || ov === 'OPDS_CATALOG') {
        this.ui.setActiveOverlay('NONE');
      }
    }
    if (!fm.statsAndCustomStylingEnabled) {
      if (this.ui.getActiveOverlay() === 'READING_STATS') {
        this.ui.setActiveOverlay('NONE');
      }
    }
  }

  buildSettingsOverview(): SettingsOverviewStats {
    const stats = this.ui.getStatsData();
    return buildSettingsOverviewStats(
      stats.snapshot.totalDurationSec,
      stats.sessions,
      this.ui.getBooks(),
      this.ui.getBackupUiState().preview.highlights ?? 0,
      Date.now(),
      this.ui.getGroupMembershipMap(),
    );
  }

  setSyncBannerMessage(message: string): void {
    const cur = this.ui.getBannerState();
    this.ui.setBannerState({
      syncBannerMessage: message,
      exitPromptMessage: cur.exitPromptMessage,
      continuationBannerMessage: cur.continuationBannerMessage,
    });
  }

  setExitPromptMessage(message: string): void {
    const cur = this.ui.getBannerState();
    this.ui.setBannerState({
      syncBannerMessage: cur.syncBannerMessage,
      exitPromptMessage: message,
      continuationBannerMessage: cur.continuationBannerMessage,
    });
  }

  setContinuationBannerMessage(message: string): void {
    const cur = this.ui.getBannerState();
    this.ui.setBannerState({
      syncBannerMessage: cur.syncBannerMessage,
      exitPromptMessage: cur.exitPromptMessage,
      continuationBannerMessage: message,
    });
  }

  showToastBanner(message: string): void {
    this.setSyncBannerMessage(message);
    if (this.syncBannerTimerId >= 0) {
      clearTimeout(this.syncBannerTimerId);
    }
    this.syncBannerTimerId = setTimeout(() => {
      this.setSyncBannerMessage('');
      this.syncBannerTimerId = -1;
    }, 2400);
  }

  showExitPromptToast(): void {
    this.setExitPromptMessage('再按一次退出 OmniReader');
    if (this.exitPromptTimerId >= 0) {
      clearTimeout(this.exitPromptTimerId);
    }
    this.exitPromptTimerId = setTimeout(() => {
      this.setExitPromptMessage('');
      this.exitPromptTimerId = -1;
    }, 2000);
  }

  dispose(): void {
    if (this.exitPromptTimerId >= 0) {
      clearTimeout(this.exitPromptTimerId);
      this.exitPromptTimerId = -1;
    }
    if (this.syncBannerTimerId >= 0) {
      clearTimeout(this.syncBannerTimerId);
      this.syncBannerTimerId = -1;
    }
  }
}
