import { describe, it, expect } from '@ohos/hypium';
import {
  Book,
  applyBookMetadataEdit,
  extractFootnotesFromHtml,
  extractInternalLinksFromHtml,
  findFootnoteReferenceInText,
  resolveInternalLinkTarget,
  validateCustomChapterRegex,
} from 'core_model';
import {
  buildTxtChapterRulesWithCustomPattern,
  splitTxtText,
} from 'engine_reader';

export default function wave3CoreReaderCapabilitiesTest() {
  describe('Wave3CoreReaderCapabilities', () => {
    it('extracts EPUB footnotes and resolves intra-book links', 0, () => {
      const sampleHtml = '<html><body>' +
        '<p>正文引用<a href="#fn1">[1]</a>与下一章<a href="../Text/ch02.xhtml#sec-a">跳转</a>以及<a href="https://example.com">外链</a></p>' +
        '<aside epub:type="footnote" id="fn1"><p>这是第一条&amp;脚注说明。</p></aside>' +
        '<div class="footnote" id="note-2">第二条注释内容</div>' +
        '</body></html>';

      const notes = extractFootnotesFromHtml(sampleHtml, 0);
      expect(notes.length).assertEqual(2);
      expect(notes[0].id).assertEqual('fn1');
      expect(notes[0].label).assertEqual('注 1');
      expect(notes[0].content.includes('这是第一条&脚注说明')).assertTrue();
      expect(notes[1].id).assertEqual('note-2');

      const byBracket = findFootnoteReferenceInText('[1]', notes);
      expect(byBracket !== null).assertTrue();
      if (byBracket !== null) {
        expect(byBracket.id).assertEqual('fn1');
      }

      const byCircled = findFootnoteReferenceInText('②', notes);
      expect(byCircled !== null).assertTrue();
      if (byCircled !== null) {
        expect(byCircled.id).assertEqual('note-2');
      }

      const links = extractInternalLinksFromHtml(sampleHtml);
      expect(links.length).assertEqual(2);
      expect(links[0].anchorId).assertEqual('fn1');

      const chapterHrefs = ['Text/ch01.xhtml', 'Text/ch02.xhtml', 'Text/ch03.xhtml'];
      const resolved = resolveInternalLinkTarget('../Text/ch02.xhtml#sec-a', 0, chapterHrefs);
      expect(resolved !== null).assertTrue();
      if (resolved !== null) {
        expect(resolved.resolvedChapterIndex).assertEqual(1);
        expect(resolved.anchorId).assertEqual('sec-a');
      }
    });

    it('validates custom TXT chapter regex and splits text cleanly', 0, () => {
      expect(validateCustomChapterRegex('')).assertNull();
      expect(validateCustomChapterRegex('[invalid')).assertNull();
      expect(validateCustomChapterRegex('(a+)+$')).assertNull();
      expect(validateCustomChapterRegex('((a+))+')).assertNull();
      expect(validateCustomChapterRegex('(a{1,5}){2,}')).assertNull();
      expect(validateCustomChapterRegex('  ^==\\s*第.+节\\s*==$  ')).assertEqual('^==\\s*第.+节\\s*==$');

      const customRules = buildTxtChapterRulesWithCustomPattern('^==\\s*第.+节.*==$');
      const raw = '引子内容\n== 第一节 初遇 ==\n正文第一段\n== 第二节 别离 ==\n正文第二段';
      const slices = splitTxtText(raw, customRules);
      expect(slices.length).assertEqual(3);
      expect(slices[1].title).assertEqual('== 第一节 初遇 ==');
      expect(slices[2].title).assertEqual('== 第二节 别离 ==');
    });

    it('edits local book metadata and cover cleanly', 0, () => {
      const original: Book = {
        bookId: 'b1',
        format: 'TXT',
        title: '旧书名',
        author: '旧作者',
        coverUri: null,
        sourceType: 'LOCAL',
        localPath: '/tmp/a.txt',
        fileSize: 100,
        partialHash: null,
        charset: 'UTF-8',
        bookUrl: null,
        totalChapters: 10,
        addedAt: 1,
        lastReadAt: 2,
        progressRatio: 0.25,
        inBookshelf: true,
      };
      const edited = applyBookMetadataEdit(original, '  新书名  ', '  ', '  /storage/cover.jpg  ');
      expect(edited.title).assertEqual('新书名');
      expect(edited.author).assertEqual('未知作者');
      expect(edited.coverUri).assertEqual('/storage/cover.jpg');

      const cleared = applyBookMetadataEdit(edited, '  ', '作者甲', '   ');
      expect(cleared.title).assertEqual('新书名');
      expect(cleared.author).assertEqual('作者甲');
      expect(cleared.coverUri).assertNull();
    });
  });
}
