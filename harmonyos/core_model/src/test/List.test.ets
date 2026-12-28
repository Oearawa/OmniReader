import annotationsPersistenceTest from './AnnotationsPersistence.test';
import cacheLruAndBenchmarkTest from './CacheLruAndBenchmark.test';
import persistenceCoordinatorTest from './PersistenceCoordinator.test';
import readerInteractionControllersTest from './ReaderInteractionControllers.test';
import readingStatsAndMergeTest from './ReadingStatsAndMerge.test';
import screenLayoutPolicyTest from './ScreenLayoutPolicy.test';
import sharedTestVectorsTest from './SharedTestVectors.test';
import customFontRegistryTest from './CustomFontRegistry.test';
import bookshelfAndBackupTest from './BookshelfAndBackup.test';
import opdsAndLanModelsTest from './OpdsAndLanModels.test';
import replaceRuleAndSourceCheckModelsTest from './ReplaceRuleAndSourceCheckModels.test';
import customThemeAndHeatmapModelsTest from './CustomThemeAndHeatmapModels.test';
import featureModulesContractTest from './FeatureModulesContract.test';
import notesWorkspaceModelsTest from './NotesWorkspaceModels.test';

export default function testsuite(): void {
  sharedTestVectorsTest();
  persistenceCoordinatorTest();
  annotationsPersistenceTest();
  cacheLruAndBenchmarkTest();
  readerInteractionControllersTest();
  readingStatsAndMergeTest();
  screenLayoutPolicyTest();
  customFontRegistryTest();
  bookshelfAndBackupTest();
  opdsAndLanModelsTest();
  replaceRuleAndSourceCheckModelsTest();
  customThemeAndHeatmapModelsTest();
  featureModulesContractTest();
  notesWorkspaceModelsTest();
}
