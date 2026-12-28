import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import {
  AnnotationDao,
  BookDao,
  BookGroupDao,
  BookmarkDao,
  BookshelfFilterState,
  CustomThemeDao,
  HighlightNoteDao,
  LocalPersistenceStore,
  OpdsCatalogDao,
  ProgressDao,
  ReaderSettingsStore,
  ReadingStatsDao,
  ReplaceRuleDao,
  TtsSkipRuleConfig,
  createDefaultBookshelfFilterState,
  createDefaultTtsSkipRuleConfig,
} from 'core_model';
import { PREFS_NAME, RdbHolder } from './HarmonyRdbHolder';
import {
  ArkDataAnnotationDao,
  ArkDataBookDao,
  ArkDataPreferencesSettingsStore,
  ArkDataProgressDao,
  HarmonyBookFileCleanupHandler,
} from './HarmonyCoreDaos';
import {
  ArkDataBookGroupDao,
  ArkDataBookmarkDao,
  ArkDataHighlightNoteDao,
  ArkDataReadingStatsDao,
} from './HarmonyReadingDaos';
import {
  ArkDataCustomThemeDao,
  ArkDataOpdsCatalogDao,
  ArkDataReplaceRuleDao,
} from './HarmonyEcosystemDaos';

export { HarmonyBookFileCleanupHandler };

/**
 * Production HarmonyOS `@kit.ArkData` (`relationalStore` + `preferences`) persistence store.
 * Strict ArkTS (zero `any`/`unknown`); all database and preference I/O runs asynchronously.
 */
export class HarmonyArkDataPersistenceStore implements LocalPersistenceStore {
  readonly books: BookDao;
  readonly progress: ProgressDao;
  readonly annotations: AnnotationDao;
  readonly bookmarks: BookmarkDao;
  readonly highlightNotes: HighlightNoteDao;
  readonly readingStats: ReadingStatsDao;
  readonly bookGroups: BookGroupDao;
  readonly opdsCatalogs: OpdsCatalogDao;
  readonly replaceRules: ReplaceRuleDao;
  readonly customThemes: CustomThemeDao;
  readonly settings: ReaderSettingsStore;
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    const holder = new RdbHolder(context);
    this.books = new ArkDataBookDao(holder);
    this.progress = new ArkDataProgressDao(holder);
    this.annotations = new ArkDataAnnotationDao(holder);
    this.bookmarks = new ArkDataBookmarkDao(holder);
    this.highlightNotes = new ArkDataHighlightNoteDao(holder);
    this.readingStats = new ArkDataReadingStatsDao(holder);
    this.bookGroups = new ArkDataBookGroupDao(holder);
    this.opdsCatalogs = new ArkDataOpdsCatalogDao(holder);
    this.replaceRules = new ArkDataReplaceRuleDao(holder);
    this.customThemes = new ArkDataCustomThemeDao(holder);
    this.settings = new ArkDataPreferencesSettingsStore(context);
  }

  async loadBookshelfFilterState(): Promise<BookshelfFilterState> {
    try {
      const pref = await preferences.getPreferences(this.context, PREFS_NAME);
      const raw = await pref.get('bookshelf_filter_state_json', '');
      if (typeof raw !== 'string' || raw.length === 0) {
        return createDefaultBookshelfFilterState();
      }
      const parsed = JSON.parse(raw) as BookshelfFilterState;
      return {
        statusFilter: parsed.statusFilter ?? 'all',
        formatFilter: parsed.formatFilter ?? 'ALL',
        groupId: parsed.groupId ?? null,
        sortBy: parsed.sortBy ?? 'recent',
        viewMode: parsed.viewMode ?? 'grid',
      };
    } catch (_err) {
      return createDefaultBookshelfFilterState();
    }
  }

  async saveBookshelfFilterState(state: BookshelfFilterState): Promise<void> {
    const pref = await preferences.getPreferences(this.context, PREFS_NAME);
    await pref.put('bookshelf_filter_state_json', JSON.stringify(state));
    await pref.flush();
  }

  async loadTtsVoiceId(): Promise<string | null> {
    try {
      const pref = await preferences.getPreferences(this.context, PREFS_NAME);
      const raw = await pref.get('tts_selected_voice_id', '');
      if (typeof raw === 'string' && raw.trim().length > 0) {
        return raw.trim();
      }
      return null;
    } catch (_err) {
      return null;
    }
  }

  async saveTtsVoiceId(voiceId: string | null): Promise<void> {
    const pref = await preferences.getPreferences(this.context, PREFS_NAME);
    await pref.put('tts_selected_voice_id', voiceId ?? '');
    await pref.flush();
  }

  async loadTtsSkipRuleConfig(): Promise<TtsSkipRuleConfig> {
    try {
      const pref = await preferences.getPreferences(this.context, PREFS_NAME);
      const raw = await pref.get('tts_skip_rule_config_json', '');
      if (typeof raw !== 'string' || raw.length === 0) {
        return createDefaultTtsSkipRuleConfig();
      }
      const parsed = JSON.parse(raw) as TtsSkipRuleConfig;
      return {
        skipBracketedNotes: parsed.skipBracketedNotes !== false,
        skipUrlsAndEmails: parsed.skipUrlsAndEmails !== false,
        skipSymbolOnlyLines: parsed.skipSymbolOnlyLines !== false,
        customSkipPatterns: Array.isArray(parsed.customSkipPatterns) ? parsed.customSkipPatterns : [],
      };
    } catch (_err) {
      return createDefaultTtsSkipRuleConfig();
    }
  }

  async saveTtsSkipRuleConfig(config: TtsSkipRuleConfig): Promise<void> {
    const pref = await preferences.getPreferences(this.context, PREFS_NAME);
    await pref.put('tts_skip_rule_config_json', JSON.stringify(config));
    await pref.flush();
  }
}
