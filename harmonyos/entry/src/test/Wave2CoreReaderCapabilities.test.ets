import { describe, it, expect } from '@ohos/hypium';
import {
  Book,
  LEFT_NEXT_NINE_GRID_TAP_ACTIONS,
  RIGHT_HAND_NINE_GRID_TAP_ACTIONS,
  clampAutoTurnIntervalSec,
  convertChineseScript,
  createDefaultReaderSettings,
  decodeReaderSettings,
  encodeReaderSettings,
  evaluateNineGridTapZone,
  mergeReaderSettings,
  resolveTapZonePresetGrid,
  sanitizeChineseConversionMode,
} from 'core_model';
import { buildReaderReplaceRuleTransforms } from '../main/ets/reader/ReaderAnnotationActions';

export default function wave2CoreReaderCapabilitiesTest() {
  describe('Wave2CoreReaderCapabilities', () => {
    it('converts simplified and traditional chinese scripts', 0, () => {
      const simplified = '阅读本书时可以自由转换简体和繁体文字，体验极佳。';
      const traditional = convertChineseScript(simplified, 's2t');
      expect(traditional.includes('閱讀')).assertTrue();
      expect(traditional.includes('書')).assertTrue();
      expect(convertChineseScript(simplified, 'off')).assertEqual(simplified);

      const backToSimp = convertChineseScript('閱讀書籍與體會', 't2s');
      expect(backToSimp.includes('阅读')).assertTrue();
      expect(backToSimp.includes('书')).assertTrue();
      expect(sanitizeChineseConversionMode('invalid')).assertEqual('off');
    });

    it('evaluates nine-grid tap zones and auto-turn interval clamping', 0, () => {
      const defaultGrid = resolveTapZonePresetGrid('default');
      expect(evaluateNineGridTapZone(0.1, 0.5, defaultGrid, false, false)).assertEqual('PREV_PAGE');
      expect(evaluateNineGridTapZone(0.5, 0.5, defaultGrid, false, false)).assertEqual('TOGGLE_HUD');
      expect(evaluateNineGridTapZone(0.9, 0.5, defaultGrid, false, false)).assertEqual('NEXT_PAGE');

      const leftNext = resolveTapZonePresetGrid('left_next');
      expect(evaluateNineGridTapZone(0.1, 0.5, leftNext, false, false)).assertEqual('NEXT_PAGE');

      const rightHand = resolveTapZonePresetGrid('right_hand');
      expect(evaluateNineGridTapZone(0.5, 0.1, rightHand, false, false)).assertEqual('NEXT_PAGE');
      expect(evaluateNineGridTapZone(0.5, 0.9, rightHand, false, false)).assertEqual('NEXT_PAGE');

      expect(clampAutoTurnIntervalSec(-5)).assertEqual(0);
      expect(clampAutoTurnIntervalSec(1)).assertEqual(3);
      expect(clampAutoTurnIntervalSec(120)).assertEqual(60);
    });

    it('round-trips and merges Wave 2 ReaderSettings fields', 0, () => {
      const local = createDefaultReaderSettings();
      local.chineseConversionMode = 's2t';
      local.tapZonePreset = 'right_hand';
      local.nineGridTapActions = RIGHT_HAND_NINE_GRID_TAP_ACTIONS.slice();
      local.autoTurnIntervalSec = 15;
      local.updatedAt = 100;

      const remote = createDefaultReaderSettings();
      remote.chineseConversionMode = 't2s';
      remote.tapZonePreset = 'left_next';
      remote.nineGridTapActions = LEFT_NEXT_NINE_GRID_TAP_ACTIONS.slice();
      remote.autoTurnIntervalSec = 10;
      remote.updatedAt = 200;

      const merged = mergeReaderSettings(local, remote);
      expect(merged.chineseConversionMode).assertEqual('t2s');
      expect(merged.tapZonePreset).assertEqual('left_next');
      expect(merged.autoTurnIntervalSec).assertEqual(10);

      const roundTripped = decodeReaderSettings(encodeReaderSettings(merged));
      expect(roundTripped.chineseConversionMode).assertEqual('t2s');
      expect(roundTripped.autoTurnIntervalSec).assertEqual(10);
    });

    it('chains chinese script conversion inside replace-rule transform pair', 0, () => {
      const book: Book = {
        bookId: 'b1',
        format: 'TXT',
        title: '测试书',
        author: '作者',
        coverUri: null,
        sourceType: 'LOCAL',
        localPath: '/tmp/test.txt',
        fileSize: 100,
        partialHash: null,
        charset: 'UTF-8',
        bookUrl: null,
        totalChapters: 1,
        progressRatio: 0,
        lastReadAt: 0,
        addedAt: 0,
        inBookshelf: true,
      };
      const pair = buildReaderReplaceRuleTransforms(book, [], true, 1, 's2t');
      expect(pair.contentTransform !== null).assertTrue();
      if (pair.contentTransform !== null) {
        expect(pair.contentTransform('阅读体验').includes('閱讀')).assertTrue();
      }
    });
  });
}
