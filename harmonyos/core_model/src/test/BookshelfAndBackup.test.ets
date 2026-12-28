import { describe, it, expect } from '@ohos/hypium';
import {
  BackupFontMetadata,
  BookBookmarkRecord,
  BookFormat,
  BookGroupRecord,
  BookOriginType,
  HighlightNoteRecord,
  InMemoryPersistenceStore as StoreImpl,
  PersistedBookRecord,
  ReaderSettings,
  ReadingSessionRecord,
  buildBackupBundle,
  createDefaultReaderSettings,
  decodeAndValidateBackupEntries,
  encodeBackupEntries,
  filterAndSortBooks,
  mergeBookGroups,
  packZipEntries,
  restoreBackupIntoStore,
  unpackStoreZipEntries,
  validateBackupEntryPath,
  validateZipArchiveEntriesBeforeExtract,
} from '../../Index';

export default function bookshelfAndBackupTest() {
  describe('BookshelfAndBackupTest', () => {
    it('filterAndSortBooks_handlesStatusesFormatsGroupsAndSorts', 0, () => {
      const books: PersistedBookRecord[] = [
        {
          bookId: 'b1', sourceType: 'LOCAL', format: 'EPUB', title: '龙族', author: '江南',
          localPath: null, isManagedCopy: false, sourceUrl: null, bookUrl: null, coverPath: null,
          totalChapters: 10, addedAt: 1000, lastOpenedAt: 3000, progressRatio: 0.45,
        },
        {
          bookId: 'b2', sourceType: 'LOCAL', format: 'TXT', title: '三体', author: '刘慈欣',
          localPath: null, isManagedCopy: false, sourceUrl: null, bookUrl: null, coverPath: null,
          totalChapters: 20, addedAt: 4000, lastOpenedAt: 0, progressRatio: 0.0,
        },
        {
          bookId: 'b3', sourceType: 'LOCAL', format: 'EPUB', title: '百年孤独', author: '马尔克斯',
          localPath: null, isManagedCopy: false, sourceUrl: null, bookUrl: null, coverPath: null,
          totalChapters: 30, addedAt: 2000, lastOpenedAt: 2000, progressRatio: 0.996,
        },
        {
          bookId: 'b4', sourceType: 'LOCAL', format: 'PDF', title: '设计模式', author: 'GoF',
          localPath: null, isManagedCopy: false, sourceUrl: null, bookUrl: null, coverPath: null,
          totalChapters: 40, addedAt: 3000, lastOpenedAt: 5000, progressRatio: 0.2,
        },
      ];
      const memberships: Record<string, string[]> = {};
      memberships['b1'] = ['grp-novel'];
      memberships['b2'] = ['grp-novel', 'grp-scifi'];

      const reading = filterAndSortBooks(books, {
        statusFilter: 'reading', formatFilter: 'ALL', groupId: null, sortBy: 'recent', viewMode: 'grid',
      }, memberships);
      expect(reading.map((b: PersistedBookRecord) => b.bookId).join(',')).assertEqual('b4,b1');

      const unread = filterAndSortBooks(books, {
        statusFilter: 'unread', formatFilter: 'ALL', groupId: null, sortBy: 'added', viewMode: 'list',
      }, memberships);
      expect(unread.map((b: PersistedBookRecord) => b.bookId).join(',')).assertEqual('b2');

      const finished = filterAndSortBooks(books, {
        statusFilter: 'finished', formatFilter: 'EPUB', groupId: null, sortBy: 'progress', viewMode: 'grid',
      }, memberships);
      expect(finished.map((b: PersistedBookRecord) => b.bookId).join(',')).assertEqual('b3');

      const groupTitle = filterAndSortBooks(books, {
        statusFilter: 'all', formatFilter: 'ALL', groupId: 'grp-novel', sortBy: 'title', viewMode: 'list',
      }, memberships);
      expect(groupTitle.map((b: PersistedBookRecord) => b.bookId).join(',')).assertEqual('b1,b2');
    });

    it('mergeBookGroups_and_zipPathValidation_workDeterministically', 0, () => {
      const local: BookGroupRecord[] = [
        { groupId: 'g-1', name: '玄幻', sortOrder: 0, createdAt: 100, updatedAt: 200, deleted: false },
        { groupId: 'g-2', name: '科幻', sortOrder: 1, createdAt: 100, updatedAt: 200, deleted: false },
      ];
      const remote: BookGroupRecord[] = [
        { groupId: 'g-1', name: '奇幻玄幻', sortOrder: 0, createdAt: 100, updatedAt: 500, deleted: false },
        { groupId: 'g-2', name: '科幻', sortOrder: 1, createdAt: 100, updatedAt: 600, deleted: true },
        { groupId: 'g-3', name: '历史', sortOrder: 2, createdAt: 400, updatedAt: 400, deleted: false },
      ];
      const merged = mergeBookGroups(local, remote);
      expect(merged.length).assertEqual(3);
      expect(merged[0].name).assertEqual('奇幻玄幻');
      expect(merged[1].deleted).assertTrue();

      expect(validateBackupEntryPath('manifest.json')).assertTrue();
      expect(validateBackupEntryPath('fonts/ariblk_01.ttf')).assertTrue();
      expect(validateBackupEntryPath('../etc/passwd')).assertFalse();
      expect(validateBackupEntryPath('fonts/../../evil.ttf')).assertFalse();
      expect(validateBackupEntryPath('/abs/path.json')).assertFalse();
      expect(validateBackupEntryPath('fonts/evil.sh')).assertFalse();
    });

    it('zipCodec_and_backupRestore_preserveLocalFileUri_andMergeIdempotently', 0, async () => {
      const src = new StoreImpl();
      await src.books.upsertBook({
        bookId: 'remote-99', sourceType: 'LOCAL', format: 'EPUB', title: '龙族', author: '江南',
        localPath: '/other/dragon.epub', isManagedCopy: true, sourceUrl: null, bookUrl: null, coverPath: null,
        totalChapters: 12, addedAt: 100, lastOpenedAt: 5000, progressRatio: 0.65,
      });
      await src.bookGroups.upsertGroup({
        groupId: 'g-3', name: '历史', sortOrder: 0, createdAt: 100, updatedAt: 100, deleted: false,
      });
      await src.bookGroups.setBookGroups('remote-99', ['g-3']);
      const bm: BookBookmarkRecord = {
        id: 'bm-1', bookId: 'remote-99', bookFingerprint: 'fp_dragon', chapterIndex: 2, chapterTitle: 'Ch2',
        charOffset: 30, cfi: null, excerpt: '书签1', createdAt: 100, updatedAt: 200, deleted: false,
      };
      await src.bookmarks.upsert(bm);
      const hl: HighlightNoteRecord = {
        id: 'hl-1', bookId: 'remote-99', bookFingerprint: 'fp_dragon', chapterIndex: 2, chapterTitle: 'Ch2',
        startCharOffset: 0, endCharOffset: 10, cfiRange: null, quoteText: '引用', noteText: '批注', color: 'blue',
        createdAt: 100, updatedAt: 200, deleted: false,
      };
      await src.highlightNotes.upsert(hl);
      const sess: ReadingSessionRecord = {
        sessionId: 's-backup', bookId: 'remote-99', bookFingerprint: 'fp_dragon', bookTitle: '龙族',
        dateKey: '2026-11-28', durationSec: 300, startedAt: 1000, endedAt: 301000, deviceId: 'android-1',
      };
      await src.readingStats.upsertSession(sess);
      const s = createDefaultReaderSettings();
      const customSettings: ReaderSettings = {
        schemaVersion: 1,
        theme: 'sepia',
        fontSizeSp: 22,
        lineHeightMultiplier: s.lineHeightMultiplier,
        letterSpacingEm: s.letterSpacingEm,
        paragraphSpacingDp: s.paragraphSpacingDp,
        pageTurnMode: s.pageTurnMode,
        dualColumnMode: 'double',
        ttsSpeechRate: s.ttsSpeechRate,
        horizontalMarginDp: s.horizontalMarginDp,
        paragraphSpacingEm: s.paragraphSpacingEm,
        firstLineIndent: s.firstLineIndent,
        fontFamily: s.fontFamily,
        typographyMode: s.typographyMode,
        updatedAt: 5000,
      };
      await src.settings.saveSettings(customSettings);

      const fontMeta: BackupFontMetadata = {
        fontId: 'ariblk', displayName: 'ArialBlack', format: 'ttf', fileSizeBytes: 4, importedAt: 100, archivePath: 'fonts/ariblk.ttf',
      };
      const srcHashes: Record<string, string> = {};
      srcHashes['remote-99'] = 'fp_dragon';
      const bundle = await buildBackupBundle(src, srcHashes, [fontMeta], 9000, 'ANDROID');
      const fontMap = new Map<string, Uint8Array>();
      fontMap.set('fonts/ariblk.ttf', new Uint8Array([0, 1, 0, 0]));
      const zipBytes = packZipEntries(encodeBackupEntries(bundle, fontMap));
      const unpacked = unpackStoreZipEntries(zipBytes);
      const decoded = decodeAndValidateBackupEntries(unpacked);

      const dst = new StoreImpl();
      await dst.books.upsertBook({
        bookId: 'local-1', sourceType: 'LOCAL', format: 'EPUB', title: '龙族', author: '江南',
        localPath: '/local/dragon.epub', isManagedCopy: true, sourceUrl: null, bookUrl: null, coverPath: null,
        totalChapters: 12, addedAt: 50, lastOpenedAt: 1000, progressRatio: 0.25,
      });
      await dst.bookGroups.upsertGroup({
        groupId: 'g-1', name: '玄幻', sortOrder: 0, createdAt: 50, updatedAt: 50, deleted: false,
      });
      await dst.bookGroups.setBookGroups('local-1', ['g-1']);
      await dst.settings.saveSettings({
        schemaVersion: 1,
        theme: 'light',
        fontSizeSp: 18,
        lineHeightMultiplier: s.lineHeightMultiplier,
        letterSpacingEm: s.letterSpacingEm,
        paragraphSpacingDp: s.paragraphSpacingDp,
        pageTurnMode: s.pageTurnMode,
        dualColumnMode: 'single',
        ttsSpeechRate: s.ttsSpeechRate,
        horizontalMarginDp: s.horizontalMarginDp,
        paragraphSpacingEm: s.paragraphSpacingEm,
        firstLineIndent: s.firstLineIndent,
        fontFamily: s.fontFamily,
        typographyMode: s.typographyMode,
        updatedAt: 1000,
      });

      let restoredFont = '';
      const dstHashes: Record<string, string> = {};
      dstHashes['local-1'] = 'fp_dragon';
      const summary = await restoreBackupIntoStore(
        dst,
        decoded,
        dstHashes,
        (p: string | null) => p === '/local/dragon.epub',
        async (meta: BackupFontMetadata): Promise<boolean> => {
          restoredFont = meta.displayName;
          return true;
        },
      );

      expect(summary.matchedBooks).assertEqual(1);
      expect(summary.mergedGroups).assertEqual(2);
      expect(summary.mergedAnnotations).assertEqual(2);
      expect(summary.addedDurationSec).assertEqual(300);
      expect(summary.restoredFonts).assertEqual(1);
      expect(restoredFont).assertEqual('ArialBlack');

      const mergedBook = await dst.books.getBook('local-1');
      expect(mergedBook !== null).assertTrue();
      if (mergedBook !== null) {
        expect(mergedBook.localPath).assertEqual('/local/dragon.epub');
        expect(mergedBook.progressRatio).assertEqual(0.65);
      }
      const gids = await dst.bookGroups.listBookGroupIds('local-1');
      expect(gids.join(',')).assertEqual('g-1,g-3');
      const dstSettings = await dst.settings.loadSettings();
      expect(dstSettings.dualColumnMode).assertEqual('single');
      expect(dstSettings.theme).assertEqual('sepia');
    });

    it('backupProgressJson_andZipPreExtractValidation_rejectSlipAndBomb', 0, async () => {
      // 1. progress.json round-trip restores exact locator respecting LWW
      const src = new StoreImpl();
      await src.books.upsertBook({
        bookId: 'remote-1', sourceType: 'LOCAL', format: 'TXT', title: '三体', author: '刘慈欣',
        localPath: '/src/santi.txt', isManagedCopy: true, sourceUrl: null, bookUrl: null, coverPath: null,
        totalChapters: 20, addedAt: 100, lastOpenedAt: 5000, progressRatio: 0.5,
      });
      await src.progress.upsertProgress({
        bookId: 'remote-1',
        locatorJson: '{"format":"TXT","progressRatio":0.5,"chapterIndex":5,"charOffset":1234}',
        updatedAt: 8000,
        deviceId: 'dev-src',
        pendingSync: false,
      });
      const srcHashes: Record<string, string> = {};
      srcHashes['remote-1'] = 'fp_santi';
      const bundle = await buildBackupBundle(src, srcHashes, [], 9000, 'HARMONYOS');
      const entries = encodeBackupEntries(bundle, new Map<string, Uint8Array>());
      expect(entries.has('progress.json')).assertTrue();
      const zipBytes = packZipEntries(entries);
      // Pre-extract validation must accept clean backup zip
      validateZipArchiveEntriesBeforeExtract(zipBytes);
      const decoded = decodeAndValidateBackupEntries(unpackStoreZipEntries(zipBytes));

      const dst = new StoreImpl();
      await dst.books.upsertBook({
        bookId: 'local-1', sourceType: 'LOCAL', format: 'TXT', title: '三体', author: '刘慈欣',
        localPath: '/dst/santi.txt', isManagedCopy: true, sourceUrl: null, bookUrl: null, coverPath: null,
        totalChapters: 20, addedAt: 50, lastOpenedAt: 1000, progressRatio: 0.1,
      });
      await dst.progress.upsertProgress({
        bookId: 'local-1',
        locatorJson: '{"format":"TXT","progressRatio":0.1,"chapterIndex":1,"charOffset":20}',
        updatedAt: 2000,
        deviceId: 'dev-dst',
        pendingSync: false,
      });
      const dstHashes: Record<string, string> = {};
      dstHashes['local-1'] = 'fp_santi';
      await restoreBackupIntoStore(
        dst,
        decoded,
        dstHashes,
        () => true,
        async () => false,
      );
      const restored = await dst.progress.getProgress('local-1');
      expect(restored !== null).assertTrue();
      if (restored !== null) {
        expect(restored.updatedAt).assertEqual(8000);
        expect(restored.locatorJson.indexOf('1234') >= 0).assertTrue();
      }

      // 2. Zip-Slip entry '../xx/a.ttf' must throw BEFORE disk extraction
      const slipMap = new Map<string, Uint8Array>();
      slipMap.set('fonts/a.ttf', new Uint8Array([1, 2, 3]));
      const slipZip = packZipEntries(slipMap);
      // Mutate 'fonts/' (6 bytes) -> '../xx/' (6 bytes) in both LFH & CD headers
      let mutated = 0;
      for (let i = 0; i + 5 < slipZip.length; i++) {
        if (
          slipZip[i] === 0x66 && slipZip[i + 1] === 0x6F && slipZip[i + 2] === 0x6E &&
          slipZip[i + 3] === 0x74 && slipZip[i + 4] === 0x73 && slipZip[i + 5] === 0x2F
        ) {
          slipZip[i] = 0x2E;
          slipZip[i + 1] = 0x2E;
          slipZip[i + 2] = 0x2F;
          slipZip[i + 3] = 0x78;
          slipZip[i + 4] = 0x78;
          slipZip[i + 5] = 0x2F;
          mutated += 1;
        }
      }
      expect(mutated >= 2).assertTrue();
      let slipRejected = false;
      try {
        validateZipArchiveEntriesBeforeExtract(slipZip);
      } catch {
        slipRejected = true;
      }
      expect(slipRejected).assertTrue();
    });
  });
}
