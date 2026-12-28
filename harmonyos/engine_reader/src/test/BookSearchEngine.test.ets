import { describe, it, expect } from '@ohos/hypium';
import { Book } from 'core_model';
import {
  BookSearchHit,
  SearchableChapterText,
  TxtReaderEngine,
  searchChaptersText,
} from '../../Index';

export default function bookSearchEngineTest(): void {
  describe('BookSearchEngineTest', () => {
    it('searchInBook_matchesChineseEnglishCaseInsensitiveAndEmptyQuery', 0, async () => {
      const book: Book = {
        bookId: 'local:hm_search',
        format: 'TXT',
        title: '龙族测试',
        author: '江南',
        sourceType: 'LOCAL',
        totalChapters: 2,
        addedAt: 100,
        lastReadAt: 100,
        progressRatio: 0,
      };
      const engine = new TxtReaderEngine();
      const rawText =
        '第一章 卡塞尔之门\n' +
        '雨夜里，卡塞尔学院的钟声突然敲响。Before Cassell College opened, CASSELL stood ready.\n' +
        '第二章 自由一日\n' +
        '第二天清晨，卡塞尔学院派出的专列停靠在站台。\n';
      await engine.openWithRawText(book, rawText);

      const cnHits: BookSearchHit[] = await engine.searchInBook('卡塞尔学院');
      expect(cnHits.length >= 2).assertTrue();
      expect(cnHits[0].chapterIndex).assertEqual(0);
      expect(cnHits[cnHits.length - 1].chapterIndex).assertEqual(1);
      for (let i = 0; i < cnHits.length; i++) {
        const hit = cnHits[i];
        const matched = hit.snippet.slice(hit.matchStart, hit.matchStart + hit.matchLength);
        expect(matched).assertEqual('卡塞尔学院');
      }

      const enHits: BookSearchHit[] = await engine.searchInBook('cassell');
      expect(enHits.length).assertEqual(2);
      for (let i = 0; i < enHits.length; i++) {
        const hit = enHits[i];
        const matched = hit.snippet.slice(hit.matchStart, hit.matchStart + hit.matchLength);
        expect(matched.toLowerCase()).assertEqual('cassell');
      }

      const emptyHits = await engine.searchInBook('   ');
      expect(emptyHits.length).assertEqual(0);
    });

    it('searchChaptersText_respectsLimitAndCancellation', 0, () => {
      const parts: string[] = [];
      for (let i = 1; i <= 600; i++) {
        parts.push(`alpha_${i}`);
      }
      const chapters: SearchableChapterText[] = [
        { chapterIndex: 0, chapterTitle: '高频章', text: parts.join(' ') },
      ];
      const capped = searchChaptersText(chapters, 'alpha', 500);
      expect(capped.length).assertEqual(500);

      let checks = 0;
      const cancelled = searchChaptersText(chapters, 'alpha', 500, (): boolean => {
        checks += 1;
        return checks > 2;
      });
      expect(cancelled.length < 5).assertTrue();
    });
  });
}
