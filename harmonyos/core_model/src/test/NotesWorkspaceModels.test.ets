import { describe, expect, it } from '@ohos/hypium';
import {
  Book,
  HighlightNoteRecord,
  computeNotesStatsSnapshot,
  filterAndGroupNotesForWorkspace,
  formatBookNotesExportMarkdown,
} from '../../Index';

function epochAtLocal(year: number, month1Based: number, day: number): number {
  return new Date(year, month1Based - 1, day, 12, 0, 0, 0).getTime();
}

export default function notesWorkspaceModelsTest(): void {
  describe('NotesWorkspaceModelsTest', () => {
    it('filterAndGroupNotesForWorkspace_supportsKindColorSortAndBookScope', 0, () => {
      const b1: Book = {
        bookId: 'b1',
        format: 'TXT',
        title: '三体',
        author: '刘慈欣',
        sourceType: 'LOCAL',
        totalChapters: 3,
        addedAt: 1000,
        lastReadAt: 2000,
        progressRatio: 0.5,
      };
      const b2: Book = {
        bookId: 'b2',
        format: 'EPUB',
        title: '人类简史',
        author: '赫拉利',
        sourceType: 'LOCAL',
        totalChapters: 5,
        addedAt: 1000,
        lastReadAt: 3000,
        progressRatio: 0.2,
      };
      const notes: HighlightNoteRecord[] = [
        {
          id: 'n1', bookId: 'b1', bookFingerprint: 'fp1', chapterIndex: 2, chapterTitle: '第三章',
          startCharOffset: 10, endCharOffset: 30, quoteText: '给岁月以文明', noteText: '震撼',
          color: 'blue', createdAt: 1000, updatedAt: 3000, deleted: false,
        },
        {
          id: 'n2', bookId: 'b1', bookFingerprint: 'fp1', chapterIndex: 0, chapterTitle: '第一章',
          startCharOffset: 5, endCharOffset: 20, quoteText: '不要回答', noteText: '',
          color: 'yellow', createdAt: 900, updatedAt: 1500, deleted: false,
        },
        {
          id: 'n3', bookId: 'b2', bookFingerprint: 'fp2', chapterIndex: 1, chapterTitle: '认知革命',
          startCharOffset: 0, endCharOffset: 18, quoteText: '虚构的故事', noteText: '很有启发',
          color: 'blue', createdAt: 2000, updatedAt: 4000, deleted: false,
        },
        {
          id: 'n4', bookId: 'b2', bookFingerprint: 'fp2', chapterIndex: 2, chapterTitle: '农业革命',
          startCharOffset: 0, endCharOffset: 12, quoteText: '已删除', noteText: 'x',
          color: 'pink', createdAt: 2500, updatedAt: 5000, deleted: true,
        },
      ];

      const recent = filterAndGroupNotesForWorkspace(notes, [b1, b2]);
      expect(recent.length).assertEqual(2);
      expect(recent[0].bookId).assertEqual('b2');
      expect(recent[1].bookId).assertEqual('b1');
      expect(recent[1].totalCount).assertEqual(2);
      expect(recent[1].thoughtCount).assertEqual(1);
      expect(recent[1].highlightOnlyCount).assertEqual(1);

      const thoughtsOnly = filterAndGroupNotesForWorkspace(notes, [b1, b2], 'all', 'thoughts');
      let thoughtSum = 0;
      for (let i = 0; i < thoughtsOnly.length; i++) {
        thoughtSum += thoughtsOnly[i].totalCount;
      }
      expect(thoughtSum).assertEqual(2);

      const chapterScoped = filterAndGroupNotesForWorkspace(notes, [b1, b2], 'all', 'all', 'chapter', '', 'b1');
      expect(chapterScoped.length).assertEqual(1);
      expect(chapterScoped[0].notes[0].id).assertEqual('n2');
      expect(chapterScoped[0].notes[1].id).assertEqual('n1');

      const byCount = filterAndGroupNotesForWorkspace(notes, [b1, b2], 'all', 'all', 'book_count');
      expect(byCount[0].bookId).assertEqual('b1');
    });

    it('computeNotesStatsSnapshot_aggregatesCountsColorsTrendAndTopBooks', 0, () => {
      const b1: Book = {
        bookId: 'b1', format: 'TXT', title: '三体', author: '刘慈欣', sourceType: 'LOCAL',
        totalChapters: 3, addedAt: 1000, lastReadAt: 2000, progressRatio: 0.5,
      };
      const b2: Book = {
        bookId: 'b2', format: 'EPUB', title: '沙丘', author: '赫伯特', sourceType: 'LOCAL',
        totalChapters: 4, addedAt: 1000, lastReadAt: 2000, progressRatio: 0.3,
      };
      const today = epochAtLocal(2026, 12, 28);
      const twoDaysAgo = epochAtLocal(2026, 12, 26);
      const tenDaysAgo = epochAtLocal(2026, 12, 18);

      const notes: HighlightNoteRecord[] = [
        {
          id: 'n1', bookId: 'b1', bookFingerprint: '', chapterIndex: 0, chapterTitle: 'c1',
          startCharOffset: 0, endCharOffset: 10, quoteText: 'q1', noteText: '想法1',
          color: 'yellow', createdAt: today, updatedAt: today, deleted: false,
        },
        {
          id: 'n2', bookId: 'b1', bookFingerprint: '', chapterIndex: 1, chapterTitle: 'c2',
          startCharOffset: 0, endCharOffset: 10, quoteText: 'q2', noteText: '',
          color: 'blue', createdAt: twoDaysAgo, updatedAt: twoDaysAgo, deleted: false,
        },
        {
          id: 'n3', bookId: 'b2', bookFingerprint: '', chapterIndex: 0, chapterTitle: 'c1',
          startCharOffset: 0, endCharOffset: 10, quoteText: 'q3', noteText: '想法2',
          color: 'green', createdAt: tenDaysAgo, updatedAt: tenDaysAgo, deleted: false,
        },
        {
          id: 'n4', bookId: 'b2', bookFingerprint: '', chapterIndex: 0, chapterTitle: 'c1',
          startCharOffset: 0, endCharOffset: 10, quoteText: 'deleted', noteText: 'x',
          color: 'pink', createdAt: today, updatedAt: today, deleted: true,
        },
      ];

      const stats = computeNotesStatsSnapshot(notes, [b1, b2], '2026-12-28');
      expect(stats.totalNotesCount).assertEqual(3);
      expect(stats.thoughtsCount).assertEqual(2);
      expect(stats.highlightOnlyCount).assertEqual(1);
      expect(stats.annotatedBooksCount).assertEqual(2);
      expect(stats.todayNotesCount).assertEqual(1);
      expect(stats.weekNotesCount).assertEqual(2);
      expect(stats.last7Days.length).assertEqual(7);
      expect(stats.topBooks[0].bookId).assertEqual('b1');
      expect(stats.topBooks[0].totalCount).assertEqual(2);
    });

    it('formatBookNotesExportMarkdown_includesFrontmatterAndThoughts', 0, () => {
      const md = formatBookNotesExportMarkdown(
        '三体',
        '刘慈欣',
        [
          {
            id: 'n1', bookId: 'b1', bookFingerprint: '', chapterIndex: 0, chapterTitle: '第一章',
            startCharOffset: 0, endCharOffset: 10, quoteText: '给岁月以文明', noteText: '经典句子',
            color: 'blue', createdAt: 100, updatedAt: 100, deleted: false,
          },
        ],
        [],
        '2026-12-28',
        true,
      );
      expect(md.indexOf('---') >= 0).assertTrue();
      expect(md.indexOf('title: "三体"') >= 0).assertTrue();
      expect(md.indexOf('author: "刘慈欣"') >= 0).assertTrue();
      expect(md.indexOf('highlights: 1') >= 0).assertTrue();
      expect(md.indexOf('thoughts: 1') >= 0).assertTrue();
      expect(md.indexOf('> **想法**：经典句子') >= 0).assertTrue();
      expect(md.indexOf('_海蓝_') >= 0).assertTrue();
    });
  });
}
