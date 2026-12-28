import { describe, it, expect } from '@ohos/hypium';
import { Book } from 'core_model';
import {
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
} from '../main/ets/common/OmniDesignTokens';
import { OmniLayoutSpec, resolveOmniLayoutSpec } from '../main/ets/common/OmniGridSystem';
import {
  BookshelfOverflowMenuItemSpec,
  buildBookshelfOverflowMenuItems,
  resolveRecentHeroBook,
} from '../main/ets/pages/BookshelfTabView';

function makeBook(
  bookId: string,
  title: string,
  lastReadAt: number,
  progressRatio: number,
): Book {
  return {
    bookId: bookId,
    format: 'TXT',
    title: title,
    author: '测试作者',
    sourceType: 'LOCAL',
    totalChapters: 10,
    addedAt: 1000,
    lastReadAt: lastReadAt,
    progressRatio: progressRatio,
  };
}

export default function bookshelfPhase2Test(): void {
  describe('BookshelfPhase2Test', () => {
    it('resolveRecentHeroBook_prefersActiveMostRecentAndFallsBack', 0, () => {
      expect(resolveRecentHeroBook([]) === null).assertTrue();

      const unreadA: Book = makeBook('b_unread_a', '未读A', 0, 0);
      const unreadB: Book = makeBook('b_unread_b', '未读B', 0, 0);
      const fallback: Book | null = resolveRecentHeroBook([unreadA, unreadB]);
      expect(fallback !== null && fallback.bookId === 'b_unread_a').assertTrue();

      const progressOnly: Book = makeBook('b_prog', '进度书', 0, 0.35);
      const fromProgress: Book | null = resolveRecentHeroBook([unreadA, progressOnly]);
      expect(fromProgress !== null && fromProgress.bookId === 'b_prog').assertTrue();

      const older: Book = makeBook('b_old', '较早阅读', 1000, 0.8);
      const newer: Book = makeBook('b_new', '最近阅读', 5000, 0.2);
      const mostRecent: Book | null = resolveRecentHeroBook([unreadA, older, newer, progressOnly]);
      expect(mostRecent !== null && mostRecent.bookId === 'b_new').assertTrue();

      const tieLow: Book = makeBook('b_tie_low', '同时间低进度', 5000, 0.2);
      const tieHigh: Book = makeBook('b_tie_high', '同时间高进度', 5000, 0.65);
      const tieWinner: Book | null = resolveRecentHeroBook([tieLow, tieHigh]);
      expect(tieWinner !== null && tieWinner.bookId === 'b_tie_high').assertTrue();
    });

    it('resolveOmniLayoutSpec_bookshelfColumnsAcrossBreakpoints', 0, () => {
      const s280: OmniLayoutSpec = resolveOmniLayoutSpec(280);
      expect(s280.breakpoint).assertEqual('sm');
      expect(s280.bookshelfColumns).assertEqual(2);

      const s390: OmniLayoutSpec = resolveOmniLayoutSpec(390);
      expect(s390.breakpoint).assertEqual('sm');
      expect(s390.bookshelfColumns).assertEqual(3);

      const s600: OmniLayoutSpec = resolveOmniLayoutSpec(600);
      expect(s600.breakpoint).assertEqual('md');
      expect(s600.bookshelfColumns).assertEqual(4);

      const s720: OmniLayoutSpec = resolveOmniLayoutSpec(720);
      expect(s720.breakpoint).assertEqual('md');
      expect(s720.bookshelfColumns).assertEqual(4);

      const s840: OmniLayoutSpec = resolveOmniLayoutSpec(840);
      expect(s840.breakpoint).assertEqual('lg');
      expect(s840.bookshelfColumns).assertEqual(6);

      const s1080: OmniLayoutSpec = resolveOmniLayoutSpec(1080);
      expect(s1080.breakpoint).assertEqual('lg');
      expect(s1080.bookshelfColumns).assertEqual(6);
    });

    it('resolveOmniSurfacePalette_matchesPaperCanvasHexes', 0, () => {
      const light: OmniSurfacePalette = resolveOmniSurfacePalette(false);
      expect(light.isDark).assertFalse();
      expect(light.paperCanvas).assertEqual('#F6F5F1');
      expect(light.paperSurface).assertEqual('#FFFFFF');

      const dark: OmniSurfacePalette = resolveOmniSurfacePalette(true);
      expect(dark.isDark).assertTrue();
      expect(dark.paperCanvas).assertEqual('#111214');
      expect(dark.paperSurface).assertEqual('#1B1C20');
    });

    it('buildBookshelfOverflowMenuItems_reflectsSortMode', 0, () => {
      const localRecent: BookshelfOverflowMenuItemSpec[] = buildBookshelfOverflowMenuItems('RECENT');
      expect(localRecent.length).assertEqual(3);
      expect(localRecent[0].id).assertEqual('group_manage');
      expect(localRecent[1].id).assertEqual('batch_manage');
      expect(localRecent[2].id).assertEqual('all_notes');

      const byTitle: BookshelfOverflowMenuItemSpec[] = buildBookshelfOverflowMenuItems('TITLE');
      expect(byTitle.length).assertEqual(3);
      expect(byTitle[0].id).assertEqual('group_manage');
      expect(byTitle[1].id).assertEqual('batch_manage');
      expect(byTitle[2].id).assertEqual('all_notes');
    });
  });
}
