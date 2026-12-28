import { describe, it, expect } from '@ohos/hypium';
import {
  BookNotesExportItem,
  LookupDefinition,
  LookupHttpTransport,
  LookupResult,
  ReaderLookupService,
  formatAllBooksAnnotationsMarkdown,
  normalizeLookupQuery,
} from '../main/ets/reader/ReaderLookupService';
import { MediaSessionCommandCallbacks } from '../main/ets/tts/TtsPlaybackEngine';
import { TtsMediaCommandDispatcher } from '../main/ets/tts/TtsMediaSessionController';
import {
  PageCharRange,
  TtsSleepTimerController,
  formatSleepTimerShortLabel,
  locateSentenceOnPages,
} from '../main/ets/tts/TtsSleepTimerController';

class MockMediaCallbacks implements MediaSessionCommandCallbacks {
  readonly events: string[] = [];
  onPlay(): void { this.events.push('play'); }
  onPause(): void { this.events.push('pause'); }
  onStop(): void { this.events.push('stop'); }
  onNext(): void { this.events.push('next'); }
  onPrevious(): void { this.events.push('prev'); }
}

class MockLookupTransport implements LookupHttpTransport {
  async fetchDefinition(q: string): Promise<LookupResult | null> {
    const def: LookupDefinition = { partOfSpeech: 'n.', meaning: 'Mock在线释义' };
    return {
      rawQuery: q,
      normalizedQuery: q,
      source: 'online',
      summary: 'n. Mock在线释义',
      definitions: [def],
      externalUrl: `https://mock.dict/${q}`,
    };
  }
}

export default function ttsAndLookupFlowTest(): void {
  describe('TtsAndLookupFlowTest', () => {
    it('sleepTimerController_countsDownAndStopsAtChapterEnd', 0, () => {
      let fakeNow = 100000;
      let expiredMsg = '';
      const controller = new TtsSleepTimerController(
        () => fakeNow,
        (msg: string) => {
          expiredMsg = msg;
        },
      );

      controller.setMode('minutes_15', 2);
      expect(controller.getState().remainingSec).assertEqual(900);
      expect(formatSleepTimerShortLabel(controller.getState())).assertEqual('15:00');

      fakeNow += 60000;
      expect(controller.onTick(2, false)).assertFalse();
      expect(controller.getState().remainingSec).assertEqual(840);
      expect(formatSleepTimerShortLabel(controller.getState())).assertEqual('14:00');

      fakeNow = 100000 + 15 * 60000;
      expect(controller.onTick(2, false)).assertTrue();
      expect(controller.getState().mode).assertEqual('off');
      expect(expiredMsg.includes('定时关闭')).assertTrue();

      expiredMsg = '';
      controller.setMode('end_of_chapter', 3);
      expect(formatSleepTimerShortLabel(controller.getState())).assertEqual('本章末停');
      expect(controller.onTick(3, false)).assertFalse();
      expect(controller.onChapterCompleted(3)).assertTrue();
      expect(controller.getState().mode).assertEqual('off');
      expect(expiredMsg.includes('定时关闭')).assertTrue();
    });

    it('locateSentenceOnPages_andMediaCommandDispatcher_workDeterministically', 0, () => {
      const pages: PageCharRange[] = [
        { pageIndex: 0, startCharOffset: 0, endCharOffset: 100 },
        { pageIndex: 1, startCharOffset: 100, endCharOffset: 200 },
      ];
      const exact = locateSentenceOnPages(pages, 110, 150);
      expect(exact.pageIndex).assertEqual(1);
      expect(exact.highlightStart).assertEqual(110);
      expect(exact.highlightEnd).assertEqual(150);

      const cross = locateSentenceOnPages(pages, 80, 120);
      expect(cross.pageIndex).assertEqual(0);
      expect(cross.highlightStart).assertEqual(80);
      expect(cross.highlightEnd).assertEqual(100);

      const cbs = new MockMediaCallbacks();
      const dispatcher = new TtsMediaCommandDispatcher(cbs);
      dispatcher.dispatch('PLAY');
      dispatcher.dispatch('PAUSE');
      dispatcher.dispatch('HEADPHONE_DISCONNECTED');
      dispatcher.dispatch('NEXT');
      dispatcher.dispatch('PREVIOUS');
      dispatcher.dispatch('STOP');
      expect(cbs.events.join(',')).assertEqual('play,pause,pause,next,prev,stop');
    });

    it('readerLookupService_andAllBooksMarkdownExport_workOfflineAndWithMock', 0, async () => {
      expect(normalizeLookupQuery('  “Algorithm”！\n ')).assertEqual('Algorithm');
      expect(normalizeLookupQuery('【画蛇添足】。')).assertEqual('画蛇添足');

      const offlineSvc = new ReaderLookupService();
      const offRes = await offlineSvc.lookup('  "resilient"! ');
      expect(offRes.source).assertEqual('offline');
      expect(offRes.normalizedQuery).assertEqual('resilient');
      expect(offRes.summary.includes('有弹性')).assertTrue();

      const mockTransport = new MockLookupTransport();
      const onlineSvc = new ReaderLookupService(mockTransport);
      const onRes = await onlineSvc.lookup('quantum', true);
      expect(onRes.source).assertEqual('online');
      expect(onRes.summary.includes('Mock在线释义')).assertTrue();

      const items: BookNotesExportItem[] = [
        {
          bookId: 'b1',
          bookTitle: '测试书一',
          bookAuthor: '作者甲',
          bookmarks: [
            {
              id: 'bm1', bookId: 'b1', bookFingerprint: 'fp1', chapterIndex: 1, chapterTitle: '第二章',
              charOffset: 20, cfi: null, excerpt: '书签摘录', createdAt: 1, updatedAt: 1, deleted: false,
            },
            {
              id: 'bm2', bookId: 'b1', bookFingerprint: 'fp1', chapterIndex: 0, chapterTitle: '第一章',
              charOffset: 0, cfi: null, excerpt: '已删书签', createdAt: 1, updatedAt: 2, deleted: true,
            },
          ],
          highlights: [
            {
              id: 'hl1', bookId: 'b1', bookFingerprint: 'fp1', chapterIndex: 0, chapterTitle: '第一章',
              startCharOffset: 10, endCharOffset: 18, cfiRange: null, quoteText: '高亮原文', noteText: '我的想法',
              color: 'blue', createdAt: 1, updatedAt: 1, deleted: false,
            },
          ],
        },
        {
          bookId: 'b2',
          bookTitle: '空书',
          bookAuthor: '作者乙',
          bookmarks: [],
          highlights: [],
        },
      ];
      const md = formatAllBooksAnnotationsMarkdown(items, '2026-11-28');
      expect(md.includes('书籍总数：1')).assertTrue();
      expect(md.includes('## 《测试书一》 · 作者甲')).assertTrue();
      expect(md.includes('高亮原文')).assertTrue();
      expect(md.includes('我的想法')).assertTrue();
      expect(md.includes('已删书签')).assertFalse();
      expect(md.includes('空书')).assertFalse();
    });
  });
}
