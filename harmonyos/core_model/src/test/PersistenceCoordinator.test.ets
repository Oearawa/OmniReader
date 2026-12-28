import { describe, it, expect } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookFileCleanupHandler,
  InMemoryPersistenceStore,
  Locator,
  RawReaderSettingsInput,
  ReaderSettings,
  clampReaderSettings,
  createDefaultReaderSettings,
  decodeReaderSettings,
  encodeLocator,
  sanitizeReaderSettings,
} from '../../Index';
import { READER_SETTINGS_VECTORS_JSON } from './SharedVectorsData.generated';

interface ClampingCase {
  id: string;
  input: RawReaderSettingsInput;
  expected: ReaderSettings;
}

interface ReaderSettingsVectorsFile {
  clampingCases: ClampingCase[];
}

interface CleanupCall {
  bookId: string;
  localPath: string | null;
  isManagedCopy: boolean;
}

class RecordingCleanupHandler implements BookFileCleanupHandler {
  calls: CleanupCall[] = [];

  async cleanupBookFiles(bookId: string, localPath: string | null, isManagedCopy: boolean): Promise<void> {
    this.calls.push({ bookId, localPath, isManagedCopy });
  }
}

export default function persistenceCoordinatorTest(): void {
  describe('PersistenceCoordinatorTest', () => {
    it('readerSettings_clampsSharedVectorBoundaries', 0, () => {
      const parsed = JSON.parse(READER_SETTINGS_VECTORS_JSON) as ReaderSettingsVectorsFile;
      expect(parsed.clampingCases.length > 0).assertTrue();
      for (let i = 0; i < parsed.clampingCases.length; i++) {
        const c = parsed.clampingCases[i];
        const actual = clampReaderSettings(c.input);
        expect(actual.theme).assertEqual(c.expected.theme);
        expect(actual.fontSizeSp).assertEqual(c.expected.fontSizeSp);
        expect(actual.lineHeightMultiplier).assertEqual(c.expected.lineHeightMultiplier);
        expect(actual.letterSpacingEm).assertEqual(c.expected.letterSpacingEm);
        expect(actual.paragraphSpacingDp).assertEqual(c.expected.paragraphSpacingDp);
        expect(actual.pageTurnMode).assertEqual(c.expected.pageTurnMode);
        expect(actual.dualColumnMode).assertEqual(c.expected.dualColumnMode);
        expect(actual.ttsSpeechRate).assertEqual(c.expected.ttsSpeechRate);
      }
    });

    it('coldStartHydration_restoresBooksProgressAnnotationsSettings_andCascadesDelete', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const cleanup = new RecordingCleanupHandler();
      const session1 = new AppStatePersistenceCoordinator(store, cleanup);

      const localBook: Book = {
        bookId: 'local:hm_abc123',
        format: 'TXT',
        title: '斗破苍穹',
        author: '天蚕土豆',
        sourceType: 'LOCAL',
        localPath: '/sandbox/books/hm_abc123.txt',
        totalChapters: 100,
        addedAt: 1000,
        lastReadAt: 2000,
        progressRatio: 0,
      };
      await session1.upsertBook(localBook, true);
      // Duplicate import with same bookId must update idempotently without duplicating shelf row
      await session1.upsertBook({
        bookId: localBook.bookId,
        format: localBook.format,
        title: '斗破苍穹（精校）',
        author: localBook.author,
        sourceType: localBook.sourceType,
        localPath: localBook.localPath,
        totalChapters: localBook.totalChapters,
        addedAt: localBook.addedAt,
        lastReadAt: 2500,
        progressRatio: 0,
      }, true);

      const loc: Locator = {
        format: 'TXT',
        progressRatio: 0.42,
        chapterIndex: 12,
        chapterTitle: '第十二章 斗气大陆',
        charOffset: 310,
        anchorText: '萧炎抬头望向夜空',
      };
      await session1.saveReadingProgress(localBook.bookId, loc, 'dev-harmony', 5000, true);

      await session1.saveAnnotation({
        id: 'hl_01',
        bookId: localBook.bookId,
        type: 'HIGHLIGHT',
        locatorJson: encodeLocator(loc),
        startCfi: null,
        endCfi: null,
        selectedText: '萧炎抬头望向夜空',
        note: '精彩段落',
        color: '#FDE047',
        createdAt: 6000,
      });

      await session1.saveReaderSettings({
        theme: 'dark',
        fontSizeSp: 22,
        ttsSpeechRate: 1.5,
      });

      // Simulate cold start with a brand-new Coordinator on the same backing store
      const session2 = new AppStatePersistenceCoordinator(store, cleanup);
      const hydrated = await session2.hydrateColdStart();

      expect(hydrated.books.length).assertEqual(1);
      expect(hydrated.books[0].title).assertEqual('斗破苍穹（精校）');
      expect(hydrated.books[0].currentLocator?.chapterIndex).assertEqual(12);
      expect(hydrated.books[0].currentLocator?.charOffset).assertEqual(310);
      expect(hydrated.pendingSyncBookIds.indexOf(localBook.bookId) >= 0).assertTrue();

      expect(hydrated.settings.theme).assertEqual('dark');
      expect(hydrated.settings.fontSizeSp).assertEqual(22);
      expect(hydrated.settings.ttsSpeechRate).assertEqual(1.5);

      const annotations = await session2.getAnnotations(localBook.bookId);
      expect(annotations.length).assertEqual(1);
      expect(annotations[0].note).assertEqual('精彩段落');

      await session2.markProgressSynced(localBook.bookId);
      const afterSync = await session2.hydrateColdStart();
      expect(afterSync.pendingSyncBookIds.length).assertEqual(0);

      // Cascading delete clears book, progress, annotations, and triggers managed file cleanup
      const deleted = await session2.deleteBookCompletely(localBook.bookId);
      expect(deleted).assertTrue();
      expect((await session2.hydrateColdStart()).books.length).assertEqual(0);
      expect((await store.progress.getProgress(localBook.bookId)) === null).assertTrue();
      expect((await session2.getAnnotations(localBook.bookId)).length).assertEqual(0);
      expect(cleanup.calls.length).assertEqual(1);
      expect(cleanup.calls[0].bookId).assertEqual(localBook.bookId);
      expect(cleanup.calls[0].isManagedCopy).assertTrue();
    });

    it('reader_settings_green_theme_publishing_typography_and_legacy_9field_json', 0, () => {
      const defaults: ReaderSettings = createDefaultReaderSettings();
      expect(defaults.lineHeightMultiplier).assertEqual(1.7);
      expect(defaults.horizontalMarginDp).assertEqual(24);
      expect(defaults.paragraphSpacingEm).assertEqual(0.5);
      expect(defaults.firstLineIndent).assertTrue();
      expect(defaults.fontFamily).assertEqual('system');

      const legacyJson: string =
        '{"schemaVersion":1,"theme":"sepia","fontSizeSp":18,"lineHeightMultiplier":1.6,"letterSpacingEm":0.02,"paragraphSpacingDp":12,"pageTurnMode":"cover","dualColumnMode":"auto","ttsSpeechRate":1.0}';
      const decodedLegacy: ReaderSettings = decodeReaderSettings(legacyJson);
      expect(decodedLegacy.theme).assertEqual('sepia');
      expect(decodedLegacy.pageTurnMode).assertEqual('slide');
      expect(decodedLegacy.horizontalMarginDp).assertEqual(24);
      expect(decodedLegacy.paragraphSpacingEm).assertEqual(0.5);
      expect(decodedLegacy.firstLineIndent).assertTrue();
      expect(decodedLegacy.fontFamily).assertEqual('system');

      const customInput: RawReaderSettingsInput = {
        theme: 'green',
        horizontalMarginDp: 6,
        paragraphSpacingEm: 2.5,
        firstLineIndent: false,
        fontFamily: 'serif',
      };
      const customClamped: ReaderSettings = clampReaderSettings(customInput);
      expect(customClamped.theme).assertEqual('green');
      expect(customClamped.horizontalMarginDp).assertEqual(12);
      expect(customClamped.paragraphSpacingEm).assertEqual(1.2);
      expect(customClamped.firstLineIndent).assertFalse();
      expect(customClamped.fontFamily).assertEqual('serif');
    });
  });
}
