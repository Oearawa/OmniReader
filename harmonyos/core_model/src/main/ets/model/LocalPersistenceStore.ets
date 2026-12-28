import { BookGroupDao } from './BookshelfAndBackupModels';
import { CustomThemeDao } from './CustomThemeAndHeatmapModels';
import { OpdsCatalogDao } from './OpdsAndLanModels';
import {
  AnnotationDao,
  BookDao,
  BookmarkDao,
  HighlightNoteDao,
  ProgressDao,
  ReaderSettingsStore,
} from './PersistenceModels';
import { ReadingStatsDao } from './ReadingStatsAndSyncMerge';
import { ReplaceRuleDao } from './ReplaceRuleAndSourceCheckModels';

export interface LocalPersistenceStore {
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
}
