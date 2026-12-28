import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  CustomThemeRecord,
  InMemoryPersistenceStore,
  Locator,
  RawReaderSettingsInput,
  ReaderSettings,
  ReadingSessionRecord,
  ReadingStatsSnapshot,
  ReplaceRuleRecord,
  TtsSkipRuleConfig,
  createDefaultBookshelfFilterState,
  createDefaultTtsSkipRuleConfig,
} from 'core_model';
import {
  HarmonyArkDataPersistenceStore,
  HarmonyBookFileCleanupHandler,
} from './HarmonyArkDataPersistenceStore';

export interface HydratedBooksAndSettings {
  books: Book[];
  settings: ReaderSettings;
}

/**
 * High-level persistence facade wrapping HarmonyArkDataPersistenceStore and
 * AppStatePersistenceCoordinator so UI pages and domain controllers do not
 * directly couple to low-level ArkData DAO details.
 */
export class HarmonyPersistenceFacade {
  private arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  private coordinator: AppStatePersistenceCoordinator =
    new AppStatePersistenceCoordinator(new InMemoryPersistenceStore());

  initialize(hostContext: common.UIAbilityContext | null): void {
    if (hostContext === null) {
      this.coordinator = new AppStatePersistenceCoordinator(new InMemoryPersistenceStore());
      return;
    }
    try {
      const store = new HarmonyArkDataPersistenceStore(hostContext);
      this.arkDataStore = store;
      this.coordinator = new AppStatePersistenceCoordinator(
        store,
        new HarmonyBookFileCleanupHandler(hostContext.cacheDir, hostContext.filesDir),
      );
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'HarmonyPersistenceFacade.initialize failed: %{public}s', `${err}`);
      this.coordinator = new AppStatePersistenceCoordinator(new InMemoryPersistenceStore());
    }
  }

  getCoordinator(): AppStatePersistenceCoordinator {
    return this.coordinator;
  }

  getOrCreateArkDataStore(hostContext: common.UIAbilityContext | null): HarmonyArkDataPersistenceStore | null {
    if (this.arkDataStore !== null) {
      return this.arkDataStore;
    }
    if (hostContext === null) {
      return null;
    }
    this.arkDataStore = new HarmonyArkDataPersistenceStore(hostContext);
    return this.arkDataStore;
  }

  getArkDataStore(): HarmonyArkDataPersistenceStore | null {
    return this.arkDataStore;
  }

  async hydrateBooksAndSettingsOnly(): Promise<HydratedBooksAndSettings> {
    return this.coordinator.hydrateBooksAndSettingsOnly();
  }

  async upsertBook(book: Book, isManagedCopy: boolean, allowOverwriteMetadata: boolean = false): Promise<void> {
    await this.coordinator.upsertBook(book, isManagedCopy, allowOverwriteMetadata);
  }

  async deleteBookCompletely(bookId: string): Promise<void> {
    await this.coordinator.deleteBookCompletely(bookId);
  }

  saveReaderSettings(raw: RawReaderSettingsInput): void {
    this.coordinator.saveReaderSettings(raw);
  }

  async loadReadingProgress(bookId: string): Promise<Locator | null> {
    return this.coordinator.loadReadingProgress(bookId);
  }

  saveReadingProgress(
    bookId: string,
    locator: Locator,
    deviceId: string,
    updatedAtMs: number,
    pendingSync: boolean,
  ): void {
    this.coordinator.saveReadingProgress(bookId, locator, deviceId, updatedAtMs, pendingSync);
  }

  async loadBookshelfFilterState(): Promise<BookshelfFilterState> {
    if (this.arkDataStore === null) {
      return createDefaultBookshelfFilterState();
    }
    return this.arkDataStore.loadBookshelfFilterState();
  }

  async saveBookshelfFilterState(state: BookshelfFilterState): Promise<void> {
    if (this.arkDataStore !== null) {
      await this.arkDataStore.saveBookshelfFilterState(state);
    }
  }

  async listActiveBookGroups(): Promise<BookGroupRecord[]> {
    return this.coordinator.listActiveBookGroups();
  }

  async listAllBookGroupMemberships(): Promise<Record<string, string[]>> {
    return this.coordinator.listAllBookGroupMemberships();
  }

  async listActiveReplaceRules(): Promise<ReplaceRuleRecord[]> {
    return this.coordinator.listActiveReplaceRules();
  }

  async isBookReplaceEnabled(bookId: string): Promise<boolean> {
    return this.coordinator.isBookReplaceEnabled(bookId);
  }

  async setBookReplaceEnabled(bookId: string, enabled: boolean): Promise<void> {
    await this.coordinator.setBookReplaceEnabled(bookId, enabled);
  }

  async listActiveCustomThemes(): Promise<CustomThemeRecord[]> {
    return this.coordinator.listActiveCustomThemes();
  }

  async upsertCustomTheme(record: CustomThemeRecord): Promise<void> {
    await this.coordinator.upsertCustomTheme(record);
  }

  async softDeleteCustomTheme(themeId: string): Promise<void> {
    await this.coordinator.softDeleteCustomTheme(themeId);
  }

  async loadTtsSkipRuleConfig(): Promise<TtsSkipRuleConfig> {
    if (this.arkDataStore === null) {
      return createDefaultTtsSkipRuleConfig();
    }
    return this.arkDataStore.loadTtsSkipRuleConfig();
  }

  async saveTtsSkipRuleConfig(cfg: TtsSkipRuleConfig): Promise<void> {
    if (this.arkDataStore !== null) {
      await this.arkDataStore.saveTtsSkipRuleConfig(cfg);
    }
  }

  async loadTtsVoiceId(): Promise<string | null> {
    if (this.arkDataStore === null) {
      return null;
    }
    return this.arkDataStore.loadTtsVoiceId();
  }

  async recordReadingSession(record: ReadingSessionRecord): Promise<void> {
    await this.coordinator.recordReadingSession(record);
  }

  async getReadingStatsSnapshot(): Promise<ReadingStatsSnapshot> {
    return this.coordinator.getReadingStatsSnapshot();
  }

  async listAllReadingSessions(): Promise<ReadingSessionRecord[]> {
    return this.coordinator.listAllReadingSessions();
  }
}
