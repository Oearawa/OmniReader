import { describe, it, expect } from '@ohos/hypium';
import {
  HR_MARKER,
  RenderedImageBlock,
  RichBlockKind,
  RichTextAlign,
  TextMeasurer,
  TypographyConfig,
  computeContentHeight,
  createDefaultTypographyConfig,
  extractEpubPlainText,
  extractEpubStructuredText,
  paginateTxtChapter,
  parseStructuredBlockLine,
} from '../../Index';

class MockIllustrationMeasurer implements TextMeasurer {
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

export default function epubIllustrationPaginationTest(): void {
  describe('EpubIllustrationPaginationTest', () => {
    it('extractEpubStructuredText_resolvesImagesAndKeepsTtsPlainClean', 0, () => {
      const xhtml = [
        '<html><body>',
        '<p>第一段正文。</p>',
        '<p><img src="../Images/fig%201.png" alt="插图一"/></p>',
        '<svg viewBox="0 0 100 100"><image xlink:href="../Images/cover.jpg"/></svg>',
        '<img src="../../../etc/passwd" alt="非法路径"/>',
        '<p>第二段正文。</p>',
        '</body></html>',
      ].join('\n');

      const structured = extractEpubStructuredText(xhtml, 'OEBPS/Text/chapter01.xhtml');
      expect(structured.indexOf('[[OMNI_IMG:OEBPS/Images/fig 1.png|插图一]]') >= 0).assertTrue();
      expect(structured.indexOf('[[OMNI_IMG:OEBPS/Images/cover.jpg|]]') >= 0).assertTrue();
      expect(structured.indexOf('etc/passwd') < 0).assertTrue();
      expect(structured.indexOf('第一段正文。') >= 0).assertTrue();
      expect(structured.indexOf('第二段正文。') >= 0).assertTrue();

      const plain = extractEpubPlainText(xhtml);
      expect(plain.indexOf('[[OMNI_IMG:') < 0).assertTrue();
      expect(plain.indexOf('第一段正文。') >= 0).assertTrue();
    });

    it('paginateTxtChapter_scalesIllustrationProportionallyAndPushesWholeBlock', 0, () => {
      const lines: string[] = [];
      for (let i = 0; i < 6; i++) {
        lines.push(`这是第${i + 1}行用于占据页面上半部分高度的测试段落文本内容。`);
      }
      lines.push('[[OMNI_IMG:OEBPS/Images/tall.png|竖版插图]]');
      lines.push('插图后的结语文字。');
      const text = lines.join('\n');

      const cfg: TypographyConfig = createDefaultTypographyConfig(1);
      cfg.fontSizeVp = 18;
      cfg.lineSpacingMultiplier = 1.4;
      cfg.paragraphSpacingVp = 10;
      cfg.firstLineIndentEm = 2;
      cfg.paddingHorizontalVp = 20;
      cfg.paddingVerticalVp = 20;

      const viewportW = 400;
      const viewportH = 400;
      const colHeight = computeContentHeight(viewportH, cfg);

      const pages = paginateTxtChapter(
        0,
        text,
        viewportW,
        viewportH,
        new MockIllustrationMeasurer(),
        cfg,
        (relPath: string): number | null => {
          return relPath === 'OEBPS/Images/tall.png' ? 0.5 : null;
        },
      );

      expect(pages.length >= 2).assertTrue();
      expect((pages[0].images ?? []).length).assertEqual(0);

      const allImages: RenderedImageBlock[] = [];
      for (let i = 0; i < pages.length; i++) {
        const imgs = pages[i].images ?? [];
        for (let j = 0; j < imgs.length; j++) {
          allImages.push(imgs[j]);
        }
      }
      expect(allImages.length).assertEqual(1);
      const img = allImages[0];
      expect(img.relPath).assertEqual('OEBPS/Images/tall.png');
      expect(img.height <= colHeight * 0.70 + 0.5).assertTrue();
      expect(Math.abs(img.width - img.height * 0.5) <= 1.5).assertTrue();
    });

    it('extractStructuredText_cleansIndentZeroWidthListsTablesSceneBreaksAndDuplicateHeading', 0, () => {
      const xhtml = [
        '<html><body>',
        '<h1>第一章<br/>初遇</h1>',
        '<p>第一章 初遇</p>',
        '<p>　　这是带全角缩进与&#x200B;零宽字符的段落，温度 25&deg;C &plusmn; 1&deg;C，售价 &euro;10。</p>',
        '<p class="no-indent">无缩进段落</p>',
        '<div class="wrapper"><p>外层普通段落</p><p class="center">真正居中行</p></div>',
        '<ul><li>第一项要点</li><li>• 已有项目符号</li></ul>',
        '<table><tr><th>项目</th><th>数值</th></tr><tr><td>高度</td><td>100</td></tr></table>',
        '<p>* * *</p>',
        '<p>---</p>',
        '</body></html>',
      ].join('\n');

      const structured = extractEpubStructuredText(xhtml, 'OEBPS/Text/ch1.xhtml');
      const lines = structured.split('\n').filter((l: string) => l.length > 0);

      const h1Parsed = parseStructuredBlockLine(lines[0]);
      expect(h1Parsed.kind).assertEqual('H1');
      expect(h1Parsed.plainText).assertEqual('第一章 初遇');
      const headingCount = lines.filter((l: string) => l.indexOf('第一章 初遇') >= 0).length;
      expect(headingCount).assertEqual(1);

      const bodyLine = lines.find((l: string) => l.indexOf('这是带全角缩进') >= 0) ?? '';
      expect(bodyLine.startsWith('　')).assertFalse();
      expect(bodyLine.indexOf('\u200B') < 0).assertTrue();
      expect(bodyLine.indexOf('25°C ± 1°C') >= 0).assertTrue();
      expect(bodyLine.indexOf('€10') >= 0).assertTrue();

      const noIndentLine = lines.find((l: string) => l.indexOf('无缩进段落') >= 0) ?? '';
      const noIndentParsed = parseStructuredBlockLine(noIndentLine);
      expect(noIndentParsed.noIndent === true).assertTrue();
      expect(noIndentParsed.plainText).assertEqual('无缩进段落');

      const outerLine = lines.find((l: string) => l.indexOf('外层普通段落') >= 0) ?? '';
      expect(parseStructuredBlockLine(outerLine).align).assertEqual('LEFT');
      const centerLine = lines.find((l: string) => l.indexOf('真正居中行') >= 0) ?? '';
      expect(parseStructuredBlockLine(centerLine).align).assertEqual('CENTER');

      const li1 = parseStructuredBlockLine(lines.find((l: string) => l.indexOf('第一项要点') >= 0) ?? '');
      expect(li1.noIndent === true).assertTrue();
      expect(li1.plainText).assertEqual('• 第一项要点');
      const li2 = parseStructuredBlockLine(lines.find((l: string) => l.indexOf('已有项目符号') >= 0) ?? '');
      expect(li2.noIndent === true).assertTrue();
      expect(li2.plainText).assertEqual('• 已有项目符号');

      const row1 = parseStructuredBlockLine(lines.find((l: string) => l.indexOf('数值') >= 0) ?? '');
      expect(row1.noIndent === true).assertTrue();
      expect(row1.plainText).assertEqual('项目 · 数值');

      const hrCount = lines.filter((l: string) => l === HR_MARKER).length;
      expect(hrCount).assertEqual(1);
    });

    it('extractStructuredText_stripsNestedInternalMarkersInsideHeadingAndBold', 0, () => {
      const xhtml = [
        '<html><body>',
        '<h3 align="center"><font size="5"><b><p width="2em" align="center">前言</p></b></font></h3>',
        '<p>正文段落</p>',
        '</body></html>',
      ].join('\n');

      const structured = extractEpubStructuredText(xhtml, 'OEBPS/Text/preface.xhtml');
      expect(structured.indexOf('[[OMNI_CENTER]]前言') < 0).assertTrue();

      const lines = structured.split('\n').filter((l: string) => l.length > 0);
      const heading = parseStructuredBlockLine(lines[0]);
      expect(heading.kind).assertEqual('H3');
      expect(heading.align).assertEqual('CENTER');
      expect(heading.plainText).assertEqual('前言');
      expect(heading.inlineSpans.some((s) => s.bold && s.start === 0 && s.end === 2)).assertTrue();

      const defense = parseStructuredBlockLine('[[OMNI_H3]][[OMNI_CENTER]]\uE001[[OMNI_CENTER]]前言\uE002');
      expect(defense.kind).assertEqual('H3');
      expect(defense.align).assertEqual('CENTER');
      expect(defense.plainText).assertEqual('前言');
      expect(defense.inlineSpans.some((s) => s.bold && s.start === 0 && s.end === 2)).assertTrue();
    });
  });
}
