import { describe, it, expect } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  Book,
  HighlightNoteRecord,
  InMemoryPersistenceStore,
  formatAnnotationsMarkdown,
} from '../../Index';

export default function annotationsPersistenceTest(): void {
  describe('AnnotationsPersistenceTest', () => {
    it('bookmarkToggle_highlightNoteUpdate_softDeleteAndCascadeDelete', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const coordinator = new AppStatePersistenceCoordinator(store);
      const bookId = 'local:hm_f020';

      const book: Book = {
        bookId,
        format: 'TXT',
        title: '龙族Ⅰ 火之晨曦',
        author: '江南',
        sourceType: 'LOCAL',
        totalChapters: 12,
        addedAt: 100,
        lastReadAt: 200,
        progressRatio: 0,
      };
      await coordinator.upsertBook(book);

      const added = await coordinator.toggleBookmark(
        bookId,
        'fp1',
        1,
        '第一幕 卡塞尔之门',
        120,
        null,
        '路明非推开窗，看到雨幕笼罩着整座学院。',
        100,
        300,
        1000,
      );
      expect(added).assertTrue();
      expect((await coordinator.loadBookmarks(bookId)).length).assertEqual(1);

      const removed = await coordinator.toggleBookmark(
        bookId,
        'fp1',
        1,
        '第一幕 卡塞尔之门',
        140,
        null,
        '路明非推开窗',
        100,
        300,
        2000,
      );
      expect(removed).assertFalse();
      expect((await coordinator.loadBookmarks(bookId)).length).assertEqual(0);
      const allBm = await store.bookmarks.listAllByBookId(bookId);
      expect(allBm.length).assertEqual(1);
      expect(allBm[0].deleted).assertTrue();
      expect(allBm[0].updatedAt).assertEqual(2000);

      const hl: HighlightNoteRecord = {
        id: 'hl-1',
        bookId,
        bookFingerprint: 'fp1',
        chapterIndex: 1,
        chapterTitle: '第一幕 卡塞尔之门',
        startCharOffset: 50,
        endCharOffset: 72,
        cfiRange: null,
        quoteText: '你也有过孤独的时候吗？',
        noteText: '',
        color: 'yellow',
        createdAt: 3000,
        updatedAt: 3000,
        deleted: false,
      };
      await coordinator.upsertHighlight(hl);
      await coordinator.updateHighlightNoteAndColor('hl-1', '青春里的第一声叹息。', 'blue', 3500);
      const loadedHl = await coordinator.loadHighlights(bookId);
      expect(loadedHl.length).assertEqual(1);
      expect(loadedHl[0].color).assertEqual('blue');
      expect(loadedHl[0].noteText).assertEqual('青春里的第一声叹息。');
      expect(loadedHl[0].updatedAt).assertEqual(3500);

      await coordinator.deleteHighlight('hl-1', 4000);
      expect((await coordinator.loadHighlights(bookId)).length).assertEqual(0);
      const allHl = await store.highlightNotes.listAllByBookId(bookId);
      expect(allHl[0].deleted).assertTrue();
      expect(allHl[0].updatedAt).assertEqual(4000);

      expect(await coordinator.deleteBookCompletely(bookId)).assertTrue();
      expect((await store.bookmarks.listAllByBookId(bookId)).length).assertEqual(0);
      expect((await store.highlightNotes.listAllByBookId(bookId)).length).assertEqual(0);
    });

    it('formatAnnotationsMarkdown_groupsByChapterAndExcludesDeleted', 0, () => {
      const md = formatAnnotationsMarkdown('龙族Ⅰ 火之晨曦', [
        {
          id: 'hl-late',
          bookId: 'b1',
          bookFingerprint: 'fp1',
          chapterIndex: 2,
          chapterTitle: '第二幕 自由一日',
          startCharOffset: 100,
          endCharOffset: 120,
          quoteText: '凯撒举起了沙漠之鹰。',
          noteText: '',
          color: 'green',
          createdAt: 200,
          updatedAt: 200,
          deleted: false,
        },
        {
          id: 'hl-deleted',
          bookId: 'b1',
          bookFingerprint: 'fp1',
          chapterIndex: 1,
          chapterTitle: '第一幕 卡塞尔之门',
          startCharOffset: 10,
          endCharOffset: 20,
          quoteText: '已删除的划线',
          noteText: '不应导出',
          color: 'pink',
          createdAt: 100,
          updatedAt: 300,
          deleted: true,
        },
        {
          id: 'hl-early',
          bookId: 'b1',
          bookFingerprint: 'fp1',
          chapterIndex: 1,
          chapterTitle: '第一幕 卡塞尔之门',
          startCharOffset: 50,
          endCharOffset: 70,
          quoteText: '你也有过孤独的时候吗？',
          noteText: '青春里的第一声叹息。',
          color: 'yellow',
          createdAt: 150,
          updatedAt: 150,
          deleted: false,
        },
      ]);
      const expected =
        '# 龙族Ⅰ 火之晨曦\n\n## 第一幕 卡塞尔之门\n\n> 你也有过孤独的时候吗？\n\n想法：青春里的第一声叹息。\n\n## 第二幕 自由一日\n\n> 凯撒举起了沙漠之鹰。';
      expect(md).assertEqual(expected);
    });
  });
}
