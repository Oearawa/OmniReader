import { describe, expect, it } from '@ohos/hypium';
import {
  Book,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
} from 'core_model';
import { TxtReaderEngine } from 'engine_reader';

export default function replaceRuleAndHealthCheckerTest(): void {
  describe('ReplaceRuleAndHealthCheckerTest', () => {
    it('txtReaderEngine_applies_and_reloads_replace_rules_with_image_protection', 0, async () => {
      const engine = new TxtReaderEngine();
      const book: Book = {
        bookId: 'txt-f027-h',
        format: 'TXT',
        title: '龙族',
        author: '江南',
        sourceType: 'LOCAL',
        totalChapters: 1,
        addedAt: 1,
        lastReadAt: 1,
        progressRatio: 0,
      };
      const rawText = '第一章 测试\n请记住本站域名:abc.com\n[[OMNI_IMG:img/fig1.png|alt=请记住本站域名:abc.com]]\n正文开始。';
      const rule: ReplaceRuleRecord = {
        id: 'r-ad',
        name: '去域名',
        groupName: '广告',
        pattern: '请记住本站域名[:：]?\\S*',
        replacement: '',
        isRegex: true,
        enabled: true,
        scope: '',
        excludeScope: '',
        applyToTitle: false,
        applyToContent: true,
        sortOrder: 1,
        createdAt: 1,
        updatedAt: 1,
        deleted: false,
      };
      engine.setReplaceRuleTransform(
        1,
        (s: string): string => ReplaceRuleEngine.applyToText(s, [rule], {
          bookTitle: '龙族',
          bookId: 'txt-f027-h',
          sourceId: '',
          target: 'content',
        }, 1).text,
      );
      await engine.openWithRawText(book, rawText);

      const purified = engine.getState().currentChapterText;
      expect(purified.indexOf('[[OMNI_IMG:img/fig1.png|alt=请记住本站域名:abc.com]]') >= 0).assertTrue();
      expect(purified.indexOf('\n请记住本站域名:abc.com\n') < 0).assertTrue();

      engine.setReplaceRuleTransform(2, null);
      await engine.reloadCurrentChapterForReplaceRules();
      expect(engine.getState().currentChapterText.indexOf('\n请记住本站域名:abc.com\n') >= 0).assertTrue();
    });
  });
}
