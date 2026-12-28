import { describe, expect, it } from '@ohos/hypium';
import {
  ReadingJumpPoint,
  formatJumpBackLabel,
  popJumpPoint,
  pushJumpPoint,
} from 'core_model';
import {
  LongPressedParagraphTarget,
  adjustSelectionRange,
  estimateCharOffsetInLine,
  expandSelectionToParagraph,
  expandSelectionToSentence,
} from '../main/ets/reader/ReaderAnnotationSupport';
import {
  LookupHttpTransport,
  LookupResult,
  ReaderLookupService,
  parseEnglishDictionaryApiJson,
  parseZhWikipediaSummaryJson,
} from '../main/ets/reader/ReaderLookupService';

class CountingLookupTransport implements LookupHttpTransport {
  public fetchCount: number = 0;

  async fetchDefinition(normalizedQuery: string): Promise<LookupResult | null> {
    this.fetchCount += 1;
    return {
      rawQuery: normalizedQuery,
      normalizedQuery,
      source: 'online',
      summary: `释义:${normalizedQuery}`,
      definitions: [{ partOfSpeech: '释义', meaning: '在线释义' }],
      externalUrl: '',
    };
  }
}

export default function wave1CoreReaderCapabilitiesTest(): void {
  describe('Wave1CoreReaderCapabilitiesTest', () => {
    it('jumpBackStackPushesDedupsBoundsAndPops', 0, () => {
      let stack: ReadingJumpPoint[] = [];
      stack = pushJumpPoint(stack, {
        chapterIndex: 2,
        chapterTitle: '第三章 夜雨',
        charOffset: 120,
        progressRatio: 0.2,
        reason: '目录',
        timestampMs: 1000,
      });
      expect(stack.length).assertEqual(1);

      stack = pushJumpPoint(stack, {
        chapterIndex: 2,
        chapterTitle: '第三章 夜雨',
        charOffset: 120,
        progressRatio: 0.2,
        reason: '搜索',
        timestampMs: 2000,
      });
      expect(stack.length).assertEqual(1);

      for (let i = 0; i < 25; i++) {
        stack = pushJumpPoint(stack, {
          chapterIndex: i + 5,
          chapterTitle: `第${i + 6}章`,
          charOffset: i * 10,
          progressRatio: 0.5,
          reason: '目录',
          timestampMs: 3000 + i,
        }, 10);
      }
      expect(stack.length).assertEqual(10);

      const label = formatJumpBackLabel(stack[stack.length - 1]);
      expect(label.startsWith('返回「')).assertTrue();

      const popped = popJumpPoint(stack);
      expect(popped.point !== null).assertTrue();
      expect(popped.remaining.length).assertEqual(9);

      const emptyPop = popJumpPoint([]);
      expect(emptyPop.point === null).assertTrue();
      expect(emptyPop.remaining.length).assertEqual(0);
    });

    it('lookupParsersExpandedOfflineDictAndLruCacheWork', 0, async () => {
      const dictJson = '[{"word":"solitude","phonetic":"/sɒl.ɪ.tjuːd/","meanings":[{"partOfSpeech":"noun","definitions":[{"definition":"The state of being alone."}]}]}]';
      const dictRes = parseEnglishDictionaryApiJson(dictJson, 'solitude', '');
      expect(dictRes !== null).assertTrue();
      expect(dictRes?.source).assertEqual('online');
      expect((dictRes?.summary ?? '').includes('alone')).assertTrue();

      const wikiJson = '{"type":"standard","description":"成语","extract":"沧海桑田比喻世事变化很大。"}';
      const wikiRes = parseZhWikipediaSummaryJson(wikiJson, '沧海桑田', '');
      expect(wikiRes !== null).assertTrue();
      expect(wikiRes?.source).assertEqual('online');
      expect(wikiRes?.definitions.length).assertEqual(2);

      const transport = new CountingLookupTransport();
      const service = new ReaderLookupService(transport, 2);
      const first = await service.lookup('ephemeral', true);
      const second = await service.lookup('ephemeral', true);
      expect(first.source).assertEqual('online');
      expect(second.source).assertEqual('online');
      expect(transport.fetchCount).assertEqual(1);

      const offlineHit = await service.lookup('沧海桑田', false);
      expect(offlineHit.source).assertEqual('offline');
      expect(offlineHit.summary.includes('大海变成农田')).assertTrue();
    });

    it('wordSelectionAdjustAndSentenceParagraphExpandWork', 0, () => {
      const chapterText = '第一段第一句。第一段第二句，含有一个词。\n第二段开始。第二段结束！';
      const base: LongPressedParagraphTarget = {
        chapterIndex: 0,
        chapterTitle: '第一章',
        startCharOffset: 15,
        endCharOffset: 18,
        quoteText: chapterText.slice(15, 18),
        anchorXVp: 100,
        anchorYVp: 200,
      };
      const widened = adjustSelectionRange(base, chapterText, -1, 1);
      expect(widened.startCharOffset).assertEqual(14);
      expect(widened.endCharOffset).assertEqual(19);
      expect(widened.quoteText).assertEqual(chapterText.slice(14, 19));

      const sentence = expandSelectionToSentence(base, chapterText);
      expect(sentence.quoteText.includes('第一段第二句')).assertTrue();
      expect(sentence.quoteText.includes('第二段开始')).assertFalse();

      const paragraph = expandSelectionToParagraph(base, chapterText);
      expect(paragraph.quoteText).assertEqual('第一段第一句。第一段第二句，含有一个词。');

      const est = estimateCharOffsetInLine({
        text: '你好世界',
        x: 0,
        y: 20,
        startCharOffset: 0,
        endCharOffset: 4,
        isParagraphFirstLine: false,
        contentWidthPx: 80,
        targetWidthPx: 80,
      }, 45);
      expect(est >= 1 && est <= 3).assertTrue();
    });
  });
}
