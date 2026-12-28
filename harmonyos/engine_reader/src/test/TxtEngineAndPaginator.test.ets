import { describe, it, expect } from '@ohos/hypium';
import { Book, utf8Encode } from 'core_model';
import {
  LINE_END_FORBIDDEN,
  LINE_START_FORBIDDEN,
  MemoryChapterByteSource,
  PureArkTsByteDecoder,
  TextMeasurer,
  TxtChapterRepository,
  TxtReaderEngine,
  TypographyConfig,
  createDefaultTypographyConfig,
  detectTxtCharset,
  detectTxtCharsetWithMidSample,
  getActiveSpreadPages,
  indexTxtBytes,
  paginateTxtChapter,
  parseTxtChapterRules,
  splitTxtText,
} from '../../Index';
import {
  TXT_CHAPTER_RULES_JSON,
  TXT_CHAPTER_SPLIT_VECTORS_JSON,
} from './TxtChapterVectors.generated';

interface ExpectedChapter {
  index: number;
  title: string;
  startsWith: string;
}

interface ChapterSplitCase {
  id: string;
  rawText: string;
  fallbackChunkCharsOverride?: number;
  expectedNormalizedNewlines?: boolean;
  expectedChapters: ExpectedChapter[];
}

interface ChapterSplitVectorFile {
  cases: ChapterSplitCase[];
}

class MockTextMeasurer implements TextMeasurer {
  readonly lineHeightPx: number;
  private readonly cjkWidth: number;
  private readonly asciiWidth: number;

  constructor(cjkWidth: number = 20, asciiWidth: number = 10, lineHeightPx: number = 24) {
    this.cjkWidth = cjkWidth;
    this.asciiWidth = asciiWidth;
    this.lineHeightPx = lineHeightPx;
  }

  measureCharWidth(ch: string): number {
    return ch.charCodeAt(0) <= 0x7f ? this.asciiWidth : this.cjkWidth;
  }

  measureTextWidth(text: string): number {
    let total = 0;
    for (let i = 0; i < text.length; i++) {
      total += this.measureCharWidth(text.charAt(i));
    }
    return total;
  }
}

function createSampleBook(): Book {
  return {
    bookId: 'local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845',
    format: 'TXT',
    title: '测试小说',
    author: '测试作者',
    sourceType: 'LOCAL',
    fileSize: 2048,
    partialHash: '1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845',
    charset: 'UTF-8',
    totalChapters: 2,
    addedAt: 1730000000000,
    lastReadAt: 1730000100000,
    progressRatio: 0,
  };
}

export default function txtEngineAndPaginatorTest(): void {
  describe('TxtEngineAndPaginatorTest', () => {
    it('charsetDetector_detectsUtf8BomUtf8NoBomUtf16AndGb18030', 0, () => {
      const sampleUtf8 = utf8Encode('第一章 陨落的天才\n萧炎看着测验魔石碑。');
      const detUtf8 = detectTxtCharset(sampleUtf8);
      expect(detUtf8.encoding).assertEqual('UTF-8');
      expect(detUtf8.bomLength).assertEqual(0);

      // UTF-8 with BOM
      const withBom = new Uint8Array(sampleUtf8.length + 3);
      withBom[0] = 0xef;
      withBom[1] = 0xbb;
      withBom[2] = 0xbf;
      withBom.set(sampleUtf8, 3);
      const detBom = detectTxtCharset(withBom);
      expect(detBom.encoding).assertEqual('UTF-8');
      expect(detBom.bomLength).assertEqual(3);

      // UTF-16LE with BOM
      const utf16Le = new Uint8Array([0xff, 0xfe, 0x41, 0x00, 0x42, 0x00]);
      const detLe = detectTxtCharset(utf16Le);
      expect(detLe.encoding).assertEqual('UTF-16LE');
      expect(detLe.bomLength).assertEqual(2);

      // UTF-16BE with BOM
      const utf16Be = new Uint8Array([0xfe, 0xff, 0x00, 0x41, 0x00, 0x42]);
      const detBe = detectTxtCharset(utf16Be);
      expect(detBe.encoding).assertEqual('UTF-16BE');
      expect(detBe.bomLength).assertEqual(2);

      // GB18030 bytes for "第一章" (0xB5 0xDA 0xD2 0xBB 0xD5 0xC2) — invalid UTF-8
      const gbSample = new Uint8Array([0xb5, 0xda, 0xd2, 0xbb, 0xd5, 0xc2, 0x0a]);
      const detGb = detectTxtCharset(gbSample);
      expect(detGb.encoding).assertEqual('GB18030');
      expect(detGb.bomLength).assertEqual(0);
    });

    it('chapterIndexer_matchesAllSharedChapterSplitVectors', 0, () => {
      const rules = parseTxtChapterRules(TXT_CHAPTER_RULES_JSON);
      const vectors = JSON.parse(TXT_CHAPTER_SPLIT_VECTORS_JSON) as ChapterSplitVectorFile;
      expect(vectors.cases.length >= 6).assertTrue();

      for (let i = 0; i < vectors.cases.length; i++) {
        const c = vectors.cases[i];
        const actual = splitTxtText(
          c.rawText,
          rules,
          c.fallbackChunkCharsOverride !== undefined ? c.fallbackChunkCharsOverride : null
        );
        expect(actual.length).assertEqual(c.expectedChapters.length);
        for (let j = 0; j < c.expectedChapters.length; j++) {
          const exp = c.expectedChapters[j];
          const act = actual[j];
          expect(act.index).assertEqual(exp.index);
          expect(act.title).assertEqual(exp.title);
          expect(act.content.startsWith(exp.startsWith)).assertTrue();
          if (c.expectedNormalizedNewlines) {
            expect(act.content.indexOf('\r')).assertEqual(-1);
          }
        }
      }
    });

    it('streamingIndexAndLruRepository_prefetchAdjacentChapters', 0, async () => {
      const rawText =
        '前言 简介\r\n这是简介内容。\r\n' +
        '第一章 初入江湖\r\n少年背负长剑踏上旅途。\r\n' +
        '第二章 客栈风云\r\n夜雨潇潇，客栈中暗流涌动。\r\n' +
        '第三章 剑气如虹\r\n一剑光寒十九州。\r\n';
      const bodyBytes = utf8Encode(rawText);
      const withBom = new Uint8Array(bodyBytes.length + 3);
      withBom[0] = 0xef;
      withBom[1] = 0xbb;
      withBom[2] = 0xbf;
      withBom.set(bodyBytes, 3);

      const detected = detectTxtCharset(withBom);
      const decoder = new PureArkTsByteDecoder();
      const chapters = indexTxtBytes(withBom, detected, decoder);
      expect(chapters.length).assertEqual(4);
      expect(chapters[0].startByteOffset).assertEqual(3);
      expect(chapters[1].title).assertEqual('第一章 初入江湖');
      expect(chapters[2].title).assertEqual('第二章 客栈风云');

      const repo = new TxtChapterRepository(
        new MemoryChapterByteSource(withBom),
        detected,
        chapters,
        decoder,
        5
      );
      const ch1 = await repo.loadChapter(1, true);
      expect(ch1.startsWith('第一章 初入江湖\n少年背负长剑')).assertTrue();
      expect(ch1.indexOf('\r')).assertEqual(-1);

      // Yield microtask queue so async N-1 / N+1 prefetch completes
      await Promise.resolve();
      await Promise.resolve();
      expect(repo.isCached(0)).assertTrue();
      expect(repo.isCached(2)).assertTrue();
      repo.close();
    });

    it('paginator_enforcesChineseKinsokuLineStartAndLineEndForbidden', 0, () => {
      const measurer = new MockTextMeasurer(20, 10, 24);
      const text = '一二三四五六七八九十。甲乙丙丁戊己庚辛《书名》继续阅读测试。';
      const config: TypographyConfig = {
        fontSizeVp: 18,
        lineSpacingMultiplier: 1.0,
        letterSpacingVp: 0,
        paragraphSpacingVp: 0,
        firstLineIndentEm: 0,
        paddingHorizontalVp: 0,
        paddingVerticalVp: 0,
        columnGutterVp: 0,
        columnCount: 1,
      };

      const pages = paginateTxtChapter(0, text, 200, 400, measurer, config);
      expect(pages.length).assertEqual(1);
      const lines = pages[0].lines;
      expect(lines.length >= 3).assertTrue();

      let joined = '';
      for (let i = 0; i < lines.length; i++) {
        const lineText = lines[i].text;
        expect(LINE_START_FORBIDDEN.has(lineText.charAt(0))).assertFalse();
        expect(LINE_END_FORBIDDEN.has(lineText.charAt(lineText.length - 1))).assertFalse();
        joined += lineText;
      }
      expect(joined).assertEqual(text);
    });

    it('txtEngine_preservesCharOffsetAcrossSingleAndDualColumnSwitch', 0, async () => {
      const measurer = new MockTextMeasurer(20, 10, 24);
      let rawText = '第一章 苍穹之下\n';
      for (let p = 1; p <= 14; p++) {
        rawText += `这是第${p}段测试正文，用于验证单双栏切换与窗口尺寸变化时能否依据字符偏移与锚点精准保持当前阅读位置。\n`;
      }
      rawText += '第二章 风起云涌\n';
      for (let p = 1; p <= 8; p++) {
        rawText += `第二章第${p}段正文内容，用来验证跨章向前与向后翻页状态机的正确性。\n`;
      }

      const engine = new TxtReaderEngine();
      await engine.openWithRawText(createSampleBook(), rawText);
      const smConfig = createDefaultTypographyConfig(1);
      smConfig.paddingHorizontalVp = 20;
      smConfig.paddingVerticalVp = 20;
      engine.updateLayout(560, 320, measurer, smConfig);

      expect(engine.getState().pages.length >= 4).assertTrue();
      expect(await engine.nextPage()).assertTrue();
      expect(await engine.nextPage()).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(2);

      const savedLocator = engine.getCurrentLocator();
      expect(savedLocator !== null).assertTrue();
      const savedOffset = savedLocator?.charOffset ?? -1;
      expect(savedOffset > 0).assertTrue();

      // Simulate folding/unfolding to lg dual-column viewport (1100vp)
      const lgConfig = createDefaultTypographyConfig(2);
      lgConfig.paddingHorizontalVp = 20;
      lgConfig.paddingVerticalVp = 20;
      engine.updateLayout(1100, 320, measurer, lgConfig);

      const dualState = engine.getState();
      expect(dualState.typography.columnCount).assertEqual(2);
      expect(dualState.currentPageIndex % 2).assertEqual(0);
      const activeSpread = getActiveSpreadPages(dualState);
      expect(activeSpread.length >= 1).assertTrue();
      const spreadStart = activeSpread[0].startCharOffset;
      const spreadEnd = activeSpread[activeSpread.length - 1].endCharOffset;
      expect(savedOffset >= spreadStart && savedOffset < spreadEnd).assertTrue();

      // Switch back to single-column mode
      engine.setColumnCount(1);
      const singleState = engine.getState();
      expect(singleState.typography.columnCount).assertEqual(1);
      const singlePages = getActiveSpreadPages(singleState);
      const restoredOffset = engine.getCurrentLocator()?.charOffset ?? -1;
      expect(
        restoredOffset >= singlePages[0].startCharOffset &&
          restoredOffset < singlePages[0].endCharOffset
      ).assertTrue();
    });

    it('txtEngine_crossChapterPaginationStateMachine_worksForwardAndBackward', 0, async () => {
      const measurer = new MockTextMeasurer(20, 10, 24);
      const rawText =
        '第一章 起点\n' +
        '第一章正文内容，包含足够文字以便分页测试。第一段结束。\n' +
        '第一章第二段内容，继续补充文字以便形成多页。\n' +
        '第二章 终点\n' +
        '第二章正文内容，跨章翻页后应该到达这里。\n';

      const engine = new TxtReaderEngine();
      await engine.openWithRawText(createSampleBook(), rawText);
      const cfg = createDefaultTypographyConfig(1);
      cfg.paddingHorizontalVp = 16;
      cfg.paddingVerticalVp = 16;
      engine.updateLayout(300, 140, measurer, cfg);

      expect(engine.getState().currentChapterIndex).assertEqual(0);
      expect(await engine.previousPage()).assertFalse();

      let steps = 0;
      while (engine.getState().currentChapterIndex === 0 && steps < 20) {
        expect(await engine.nextPage()).assertTrue();
        steps += 1;
      }
      expect(engine.getState().currentChapterIndex).assertEqual(1);
      expect(engine.getState().currentChapterTitle).assertEqual('第二章 终点');
      expect(engine.getState().currentPageIndex).assertEqual(0);

      expect(await engine.previousPage()).assertTrue();
      expect(engine.getState().currentChapterIndex).assertEqual(0);
      expect(engine.getState().currentPageIndex).assertEqual(engine.getState().pages.length - 1);
    });

    it('paginator_preventsOrphanHeadingKeepsImageCaptionAndProtectsAsciiWords', 0, () => {
      const measurer = new MockTextMeasurer(20, 10, 24);
      const cfg: TypographyConfig = {
        fontSizeVp: 18,
        lineSpacingMultiplier: 1.25,
        letterSpacingVp: 0,
        paragraphSpacingVp: 10,
        firstLineIndentEm: 2,
        paddingHorizontalVp: 0,
        paddingVerticalVp: 0,
        columnGutterVp: 0,
        columnCount: 1,
      };

      // 1. Orphan heading pushed to next page together with following body paragraph
      const orphanText = [
        '第一段短正文。',
        '第二段短正文。',
        '第三段短正文。',
        '[[OMNI_H2]]孤立小节标题',
        '小节后的首段正文。',
      ].join('\n');
      const orphanPages = paginateTxtChapter(0, orphanText, 300, 160, measurer, cfg);
      expect(orphanPages.length >= 2).assertTrue();
      expect(orphanPages[0].lines.some((l) => l.text === '孤立小节标题')).assertFalse();
      expect(orphanPages[1].lines.some((l) => l.text === '孤立小节标题')).assertTrue();
      expect(orphanPages[1].lines.some((l) => l.text.indexOf('小节后的首段正文') >= 0)).assertTrue();

      // 2. Image + caption kept together on same page
      const imgCapText = [
        '占据上半页的文字一。',
        '占据上半页的文字二。',
        '[[OMNI_IMG:OEBPS/Images/fig.png|图1]]',
        '[[OMNI_CAPTION]]图1：关键插图说明文字',
      ].join('\n');
      const imgCapPages = paginateTxtChapter(
        0,
        imgCapText,
        300,
        220,
        measurer,
        cfg,
        (_relPath: string): number | null => 2.0,
      );
      const imgPageIdx = imgCapPages.findIndex((p) => (p.images ?? []).length > 0);
      const capPageIdx = imgCapPages.findIndex((p) =>
        p.lines.some((l) => l.text.indexOf('图1：关键插图说明文字') >= 0)
      );
      expect(imgPageIdx >= 0).assertTrue();
      expect(capPageIdx).assertEqual(imgPageIdx);

      // 3. ASCII word & decimal number not split mid-token, and safe justify cap applied
      const mixedCfg: TypographyConfig = {
        fontSizeVp: 18,
        lineSpacingMultiplier: 1.25,
        letterSpacingVp: 0,
        paragraphSpacingVp: 10,
        firstLineIndentEm: 0,
        paddingHorizontalVp: 0,
        paddingVerticalVp: 0,
        columnGutterVp: 0,
        columnCount: 1,
      };
      const mixedText = '这是测试 Nonviolent Communication 3.14159 与中文混排断行效果。';
      const mixedPages = paginateTxtChapter(0, mixedText, 220, 400, measurer, mixedCfg);
      const mixedLines = mixedPages[0].lines;
      expect(mixedLines.length >= 2).assertTrue();
      expect(mixedLines.some((l) => l.text.indexOf('Nonviolent') >= 0)).assertTrue();
      expect(mixedLines.some((l) => l.text.indexOf('3.14159') >= 0)).assertTrue();
      for (let i = 0; i < mixedLines.length; i++) {
        expect((mixedLines[i].extraLetterSpacingVp ?? 0) <= 20 * 0.14 + 0.01).assertTrue();
      }

      // 4. Plain TXT chapter-initial heading -> H1 and scene break '***' -> HR
      const plainTxt = '第一章 山雨欲来\n\n普通正文段落。\n***\n转场后的正文。';
      const plainPages = paginateTxtChapter(0, plainTxt, 300, 400, measurer, cfg);
      const plainLines = plainPages[0].lines;
      expect(plainLines[0].isBold === true && (plainLines[0].fontScale ?? 1) >= 1.2 && plainLines[0].x === 0).assertTrue();
      expect(plainLines.some((l) => l.blockKind === 'HR')).assertTrue();
    });

    it('charsetMidSampleContinuation_andSurrogatePairNotSplit', 0, () => {
      // 1. Mid-file UTF-8 slice starting on continuation bytes (0x80..0xBF) must still detect UTF-8
      const asciiHead = utf8Encode('Preface: pure ASCII header before CJK chapter body.\n');
      const validChinese = utf8Encode('第一章 风云再起，这是完整的中文正文内容。');
      const slicedMid = validChinese.slice(1); // starts mid-3-byte UTF-8 sequence
      const detected = detectTxtCharsetWithMidSample(asciiHead, slicedMid);
      expect(detected.encoding).assertEqual('UTF-8');

      // 2. UTF-16 surrogate pair (emoji) must never be split into lone surrogates across lines
      const measurer = new MockTextMeasurer(20, 10, 24);
      const cfg: TypographyConfig = {
        fontSizeVp: 18,
        lineSpacingMultiplier: 1.25,
        letterSpacingVp: 0,
        paragraphSpacingVp: 10,
        firstLineIndentEm: 0,
        paddingHorizontalVp: 0,
        paddingVerticalVp: 0,
        columnGutterVp: 0,
        columnCount: 1,
      };
      const emojiText = '测试字符😀😀😀😀😀😀😀😀😀😀结束';
      const pages = paginateTxtChapter(0, emojiText, 75, 400, measurer, cfg);
      for (let pi = 0; pi < pages.length; pi++) {
        const lines = pages[pi].lines;
        for (let li = 0; li < lines.length; li++) {
          const t = lines[li].text;
          if (t.length > 0) {
            const firstCode = t.charCodeAt(0);
            const lastCode = t.charCodeAt(t.length - 1);
            expect(lastCode >= 0xD800 && lastCode <= 0xDBFF).assertFalse();
            expect(firstCode >= 0xDC00 && firstCode <= 0xDFFF).assertFalse();
          }
        }
      }
    });
  });
}
