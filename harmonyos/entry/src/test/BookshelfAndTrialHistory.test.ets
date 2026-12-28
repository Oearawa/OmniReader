import { describe, expect, it } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  Book,
  HighlightNoteRecord,
  InMemoryPersistenceStore,
  PersistedBookRecord,
  createDefaultBookshelfFilterState,
  decodeBook,
  filterAndSortBooks,
  groupAndFilterAllNotes,
  isBookVisibleInBookshelf,
  pruneExpiredTrialBooks,
} from 'core_model';
import { buildBookshelfOverflowMenuItems } from '../main/ets/pages/BookshelfTabView';

export default function bookshelfAndTrialHistoryTest(): void {
  describe('BookshelfAndTrialHistoryTest', () => {
    it('bookshelf_overflow_menu_max_four_items_and_no_moved_out_entries', 0, () => {
      const movedOut: string[] = [
        '导入本地书籍',
        '本地备份与还原',
        'Wi-Fi 传书',
        'OPDS 书库',
        '替换净化',
        '导出全部笔记（Markdown）',
      ];

      const localOnly = buildBookshelfOverflowMenuItems('RECENT');
      expect(localOnly.length).assertEqual(3);
      expect(localOnly[0].id).assertEqual('group_manage');
      expect(localOnly[1].id).assertEqual('batch_manage');
      expect(localOnly[2].id).assertEqual('all_notes');
      for (let i = 0; i < localOnly.length; i++) {
        expect(movedOut.indexOf(localOnly[i].label) < 0).assertTrue();
      }

      const byTitle = buildBookshelfOverflowMenuItems('TITLE');
      expect(byTitle.length).assertEqual(3);
      expect(byTitle[0].id).assertEqual('group_manage');
      expect(byTitle[1].id).assertEqual('batch_manage');
      expect(byTitle[2].id).assertEqual('all_notes');
    });


    it('bugfix_trial_reading_in_bookshelf_isolation_promotion_and_legacy_default', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const coordinator = new AppStatePersistenceCoordinator(store);

      const trialBook: Book = {
        bookId: 'local:trial_001',
        format: 'TXT',
        title: '剑来',
        author: '烽火戏诸侯',
        sourceType: 'LOCAL',
        bookUrl: null,
        totalChapters: 100,
        addedAt: 1000,
        lastReadAt: 2000,
        progressRatio: 0.25,
        inBookshelf: false,
      };
      await coordinator.upsertBook(trialBook, false);
      const hydrated1 = await coordinator.hydrateColdStart();
      const visible1 = hydrated1.books.filter((b: Book) => isBookVisibleInBookshelf(b));
      expect(visible1.length).assertEqual(0);

      // Promoting updates in-place with zero duplicates
      const promoted: Book = {
        bookId: trialBook.bookId,
        format: trialBook.format,
        title: trialBook.title,
        author: trialBook.author,
        sourceType: trialBook.sourceType,
        bookUrl: trialBook.bookUrl,
        totalChapters: trialBook.totalChapters,
        addedAt: trialBook.addedAt,
        lastReadAt: trialBook.lastReadAt,
        progressRatio: trialBook.progressRatio,
        inBookshelf: true,
      };
      await coordinator.upsertBook(promoted, false);
      const hydrated2 = await coordinator.hydrateColdStart();
      expect(hydrated2.books.length).assertEqual(1);
      const visible2 = hydrated2.books.filter((b: Book) => isBookVisibleInBookshelf(b));
      expect(visible2.length).assertEqual(1);

      // Legacy Book JSON without `inBookshelf` defaults to true
      const legacyJson = '{"bookId":"local:legacy01","format":"TXT","title":"旧书","author":"作者","sourceType":"LOCAL","totalChapters":10,"addedAt":1,"lastReadAt":2,"progressRatio":0.5}';
      const decodedLegacy = decodeBook(legacyJson);
      expect(isBookVisibleInBookshelf(decodedLegacy)).assertTrue();
      expect(decodedLegacy.inBookshelf).assertTrue();
    });

    it('p1a_trialHistoryGc_isPinnedSort_andMetadataEditPersistence', 0, async () => {
      const now = 1765000000000;
      const dayMs = 86400000;
      const books: Book[] = [];
      for (let i = 1; i <= 5; i++) {
        books.push({
          bookId: `shelf-${i}`,
          format: 'TXT',
          title: `在架书${i}`,
          author: '作者',
          sourceType: 'LOCAL',
          totalChapters: 1,
          addedAt: now - 90 * dayMs,
          lastReadAt: now - 90 * dayMs,
          progressRatio: 0,
          inBookshelf: true,
        });
      }
      for (let i = 1; i <= 55; i++) {
        books.push({
          bookId: `trial-${i}`,
          format: 'TXT',
          title: `试读书${i}`,
          author: '作者',
          sourceType: 'LOCAL',
          totalChapters: 1,
          addedAt: now - i * 1000,
          lastReadAt: now - i * 1000,
          progressRatio: 0,
          inBookshelf: false,
        });
      }
      books.push({
        bookId: 'trial-expired',
        format: 'TXT',
        title: '超期试读',
        author: '作者',
        sourceType: 'LOCAL',
        totalChapters: 1,
        addedAt: now - 35 * dayMs,
        lastReadAt: now - 35 * dayMs,
        progressRatio: 0,
        inBookshelf: false,
      });
      const evicted = pruneExpiredTrialBooks(books, now, 30, 50);
      expect(evicted.length).assertEqual(6);
      expect(evicted.some((b) => b.bookId === 'trial-expired')).assertTrue();
      expect(evicted.some((b) => b.bookId === 'trial-55')).assertTrue();
      expect(evicted.some((b) => b.bookId.startsWith('shelf-'))).assertFalse();

      const rec1: PersistedBookRecord = {
        bookId: 'b1',
        format: 'TXT',
        title: '普通新书',
        author: '甲',
        sourceType: 'LOCAL',
        localPath: null,
        isManagedCopy: false,
        sourceUrl: null,
        bookUrl: null,
        coverPath: null,
        totalChapters: 1,
        addedAt: 100,
        lastOpenedAt: 9000,
        progressRatio: 0,
        isPinned: false,
      };
      const rec2: PersistedBookRecord = {
        bookId: 'b2',
        format: 'TXT',
        title: '置顶旧书',
        author: '乙',
        sourceType: 'LOCAL',
        localPath: null,
        isManagedCopy: false,
        sourceUrl: null,
        bookUrl: null,
        coverPath: null,
        totalChapters: 1,
        addedAt: 100,
        lastOpenedAt: 1000,
        progressRatio: 0.45,
        isPinned: true,
      };
      const sorted = filterAndSortBooks([rec1, rec2], createDefaultBookshelfFilterState(), {});
      expect(sorted[0].bookId).assertEqual('b2');

      const b2: Book = {
        bookId: 'b2',
        format: 'TXT',
        title: '置顶旧书',
        author: '乙',
        sourceType: 'LOCAL',
        totalChapters: 1,
        addedAt: 100,
        lastReadAt: 1000,
        progressRatio: 0.45,
        isPinned: true,
        inBookshelf: true,
        currentLocator: { format: 'TXT', chapterIndex: 4, charOffset: 120, progressRatio: 0.45 },
      };

      const decoded = decodeBook('{"bookId":"legacy","format":"TXT","title":"老书","author":"丙","addedAt":10,"lastReadAt":20,"progressRatio":0.3}');
      expect(decoded.isPinned).assertFalse();
      expect(decoded.inBookshelf).assertTrue();

      const store = new InMemoryPersistenceStore();
      const coordinator = new AppStatePersistenceCoordinator(store);
      await coordinator.upsertBook(b2, false);
      const edited: Book = {
        bookId: b2.bookId,
        format: b2.format,
        title: '修订书名',
        author: '修订作者',
        sourceType: b2.sourceType,
        totalChapters: b2.totalChapters,
        addedAt: b2.addedAt,
        lastReadAt: b2.lastReadAt,
        progressRatio: b2.progressRatio,
        isPinned: true,
        inBookshelf: true,
        currentLocator: b2.currentLocator,
      };
      await coordinator.upsertBook(edited, false);
      const reloaded = await store.books.getBook('b2');
      expect(reloaded !== null).assertTrue();
      expect(reloaded !== null && reloaded.title === '修订书名').assertTrue();
      expect(reloaded !== null && reloaded.author === '修订作者').assertTrue();
      expect(reloaded !== null && reloaded.isPinned === true).assertTrue();
      expect(reloaded !== null && reloaded.inBookshelf === true).assertTrue();
      expect(reloaded !== null && reloaded.progressRatio === 0.45).assertTrue();
    });

    it('phase1_bookshelfMenuAndAllNotesGroupCache_areDeterministicAcrossCalls', 0, () => {
      const menuNoWeb = buildBookshelfOverflowMenuItems('RECENT');
      const menuWithWeb = buildBookshelfOverflowMenuItems('TITLE');
      expect(menuNoWeb.length).assertEqual(3);
      expect(menuWithWeb.length).assertEqual(3);
      expect(menuWithWeb[0].id).assertEqual('group_manage');
      expect(menuWithWeb[2].id).assertEqual('all_notes');

      const sampleBook: Book = {
        bookId: 'phase1_cache_book',
        format: 'TXT',
        title: '缓存稳定性测试',
        author: '作者A',
        sourceType: 'LOCAL',
        totalChapters: 1,
        addedAt: 1000,
        lastReadAt: 1000,
        progressRatio: 0.2,
      };
      const noteA: HighlightNoteRecord = {
        id: 'hl_p1_1',
        bookId: 'phase1_cache_book',
        bookFingerprint: 'fp_p1',
        chapterIndex: 0,
        chapterTitle: '第一章',
        quoteText: '关键句子一',
        noteText: '笔记想法一',
        color: 'yellow',
        startCharOffset: 0,
        endCharOffset: 5,
        createdAt: 1000,
        updatedAt: 2000,
        deleted: false,
      };
      const noteB: HighlightNoteRecord = {
        id: 'hl_p1_2',
        bookId: 'phase1_cache_book',
        bookFingerprint: 'fp_p1',
        chapterIndex: 0,
        chapterTitle: '第一章',
        quoteText: '关键句子二',
        noteText: '',
        color: 'blue',
        startCharOffset: 10,
        endCharOffset: 15,
        createdAt: 1500,
        updatedAt: 3000,
        deleted: false,
      };
      const sampleNotes: HighlightNoteRecord[] = [noteA, noteB];
      const allA = groupAndFilterAllNotes(sampleNotes, [sampleBook], 'all', '');
      const allB = groupAndFilterAllNotes(sampleNotes, [sampleBook], 'all', '');
      expect(allA.length).assertEqual(1);
      expect(allA[0].notes.length).assertEqual(2);
      expect(allB[0].notes.length).assertEqual(2);
      const blueOnly = groupAndFilterAllNotes(sampleNotes, [sampleBook], 'blue', '句子二');
      expect(blueOnly.length).assertEqual(1);
      expect(blueOnly[0].notes[0].id).assertEqual('hl_p1_2');
    });
  });
}
