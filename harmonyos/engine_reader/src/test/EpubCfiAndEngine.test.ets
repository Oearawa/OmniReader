import { describe, it, expect } from '@ohos/hypium';
import { Book, HighlightRecord, ReaderSettings } from 'core_model';
import {
  EPUB_VIRTUAL_ORIGIN,
  EpubEngine,
  EpubPackage,
  EpubReaderEngine,
  EpubRenderConfig,
  EpubTocItem,
  EpubWebBridge,
  ReaderEngineRouter,
  buildEpubCfi,
  classifyEpubVirtualRoute,
  compareEpubCfi,
  decodeFoliateTocItemsJson,
  extractSpineIndexFromCfi,
  extractSpineIndexFromHostCfi,
  mapReaderSettingsToEpubRenderConfig,
  matchEpubSpineIndex,
  normalizeEpubResourcePath,
  parseEpubCfi,
  parseEpubPackage,
  resolveEpubTocHref,
  extractEpubPlainText,
} from '../../Index';
import { EPUB_CFI_VECTORS_JSON } from './EpubCfiVectors.generated';

interface CfiCase {
  id: string;
  cfi: string;
  expectValid: boolean;
  expectedSpineIndex: number;
  expectedSpineStep?: number;
  expectedIdAssertion?: string | null;
  expectedCharOffset?: number;
}

interface OrderingCase {
  id: string;
  a: string;
  b: string;
  expected: number;
}

interface ContainerCase {
  id: string;
  containerXml: string;
  opfPath: string;
  opfXml: string;
  tocXml: string;
  expectedTitle: string;
  expectedAuthor: string;
  expectedCoverHref: string | null;
  expectedSpineHrefs: string[];
  expectedTocTitles: string[];
}

interface TocResolutionCase {
  id: string;
  tocFilePath: string;
  rawHref: string;
  spineHrefs: string[];
  expectedPath: string;
  expectedFragment: string | null;
  expectedSpineIndex: number;
}

interface ResourceUrlCase {
  id: string;
  virtualUrl: string;
  expectedNormalizedPath: string;
}

interface EpubVectorFile {
  cfiCases: CfiCase[];
  orderingCases: OrderingCase[];
  containerCases: ContainerCase[];
  tocResolutionCases?: TocResolutionCase[];
  resourceUrlCases?: ResourceUrlCase[];
}

class FakeEpubWebBridge implements EpubWebBridge {
  readonly loadedUrls: string[] = [];
  readonly appliedConfigs: EpubRenderConfig[] = [];
  readonly jumpedCfis: string[] = [];
  readonly jumpedFragments: string[] = [];
  scrolledToLastPageCount: number = 0;
  restoredHighlights: HighlightRecord[] = [];
  canNextInChapter: boolean = false;
  canPrevInChapter: boolean = false;

  loadChapterUrl(url: string, _spineIndex: number, _spineId: string): void {
    this.loadedUrls.push(url);
  }

  applyConfig(config: EpubRenderConfig, _spineIndex: number, _spineId: string): void {
    this.appliedConfigs.push(config);
  }

  goToCfi(cfi: string): void {
    this.jumpedCfis.push(cfi);
  }

  goToFragment(fragmentId: string): void {
    this.jumpedFragments.push(fragmentId);
  }

  scrollToLastPage(): void {
    this.scrolledToLastPageCount += 1;
  }

  nextPage(): boolean {
    return this.canNextInChapter;
  }

  prevPage(): boolean {
    return this.canPrevInChapter;
  }

  restoreHighlights(highlights: HighlightRecord[]): void {
    this.restoredHighlights = highlights;
  }
}

class FakeFoliateBridge implements EpubWebBridge {
  readonly supportsSinglePageHost: boolean = true;
  readonly loadedUrls: string[] = [];
  readonly openedLocations: Array<string | null> = [];
  readonly goToTargets: string[] = [];

  loadChapterUrl(url: string, _spineIndex: number, _spineId: string): void {
    this.loadedUrls.push(url);
  }

  openBookInHost(
    _bookBaseUrl: string,
    lastLocation: string | null,
    _config: EpubRenderConfig,
    _highlights: HighlightRecord[]
  ): void {
    this.openedLocations.push(lastLocation);
  }

  applyConfig(_config: EpubRenderConfig, _spineIndex: number, _spineId: string): void {}

  goToTarget(target: string): void {
    this.goToTargets.push(target);
  }

  goToCfi(cfi: string): void {
    this.goToTargets.push(cfi);
  }

  goToFragment(_fragmentId: string): void {}
  scrollToLastPage(): void {}
  nextPage(): boolean {
    return true;
  }
  prevPage(): boolean {
    return true;
  }
  restoreHighlights(_highlights: HighlightRecord[]): void {}
}

export default function epubCfiAndEngineTest(): void {
  describe('EpubCfiAndEngineTest', () => {
    it('epubCfi_andContainerParser_matchAllSharedTestVectors', 0, () => {
      const vectors = JSON.parse(EPUB_CFI_VECTORS_JSON) as EpubVectorFile;
      expect(vectors.cfiCases.length >= 8).assertTrue();

      for (let i = 0; i < vectors.cfiCases.length; i++) {
        const c = vectors.cfiCases[i];
        const parsed = parseEpubCfi(c.cfi);
        expect(parsed.valid).assertEqual(c.expectValid);
        expect(extractSpineIndexFromCfi(c.cfi)).assertEqual(c.expectedSpineIndex);
        if (c.expectValid) {
          expect(parsed.spineStep).assertEqual(c.expectedSpineStep ?? -1);
          expect(parsed.idAssertion).assertEqual(c.expectedIdAssertion ?? null);
          expect(parsed.charOffset).assertEqual(c.expectedCharOffset ?? 0);
        }
      }

      for (let i = 0; i < vectors.orderingCases.length; i++) {
        const o = vectors.orderingCases[i];
        expect(compareEpubCfi(o.a, o.b)).assertEqual(o.expected);
      }

      for (let i = 0; i < vectors.containerCases.length; i++) {
        const cc = vectors.containerCases[i];
        const pkg = parseEpubPackage(cc.containerXml, cc.opfXml, cc.tocXml);
        expect(pkg.opfPath).assertEqual(cc.opfPath);
        expect(pkg.title).assertEqual(cc.expectedTitle);
        expect(pkg.author).assertEqual(cc.expectedAuthor);
        expect(pkg.coverHref).assertEqual(cc.expectedCoverHref);
        expect(pkg.spine.length).assertEqual(cc.expectedSpineHrefs.length);
        for (let s = 0; s < cc.expectedSpineHrefs.length; s++) {
          expect(pkg.spine[s].href).assertEqual(cc.expectedSpineHrefs[s]);
        }
        expect(pkg.toc.length).assertEqual(cc.expectedTocTitles.length);
        for (let t = 0; t < cc.expectedTocTitles.length; t++) {
          expect(pkg.toc[t].title).assertEqual(cc.expectedTocTitles[t]);
        }
      }

      const tocCases: TocResolutionCase[] = vectors.tocResolutionCases ?? [];
      expect(tocCases.length >= 4).assertTrue();
      for (let i = 0; i < tocCases.length; i++) {
        const tc = tocCases[i];
        const resolved = resolveEpubTocHref(tc.tocFilePath, tc.rawHref);
        expect(resolved.path).assertEqual(tc.expectedPath);
        expect(resolved.fragment).assertEqual(tc.expectedFragment);
        expect(matchEpubSpineIndex(tc.spineHrefs, resolved.path)).assertEqual(tc.expectedSpineIndex);
      }

      const resCases: ResourceUrlCase[] = vectors.resourceUrlCases ?? [];
      expect(resCases.length >= 3).assertTrue();
      for (let i = 0; i < resCases.length; i++) {
        const rc = resCases[i];
        expect(normalizeEpubResourcePath(rc.virtualUrl)).assertEqual(rc.expectedNormalizedPath);
      }
    });

    it('epubReaderEngine_handlesCrossSpinePagingReflowAndHighlights', 0, () => {
      const router = new ReaderEngineRouter();
      expect(router.engineFor('EPUB') instanceof EpubEngine).assertTrue();

      const vectors = JSON.parse(EPUB_CFI_VECTORS_JSON) as EpubVectorFile;
      const epub3 = vectors.containerCases[0];
      const pkg = parseEpubPackage(epub3.containerXml, epub3.opfXml, epub3.tocXml);
      const bridge = new FakeEpubWebBridge();
      const engine = new EpubReaderEngine(bridge);

      const book: Book = {
        bookId: 'local:7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198',
        format: 'EPUB',
        title: pkg.title,
        author: pkg.author,
        sourceType: 'LOCAL',
        fileSize: 65536,
        partialHash: '7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198',
        totalChapters: pkg.spine.length,
        addedAt: 1730000000000,
        lastReadAt: 1730000200000,
        progressRatio: 0,
      };

      engine.openWithPackage(book, pkg, null, []);
      expect(engine.getState().currentSpineIndex).assertEqual(0);
      expect(bridge.loadedUrls[bridge.loadedUrls.length - 1]).assertEqual(
        'https://epub.omnireader.local/OEBPS/text/ch1.xhtml'
      );

      engine.onRuntimeReady(3);
      const midCfi = buildEpubCfi(0, [4, 6], 12, 'c1');
      engine.onLocationChanged(midCfi, 1, 3, 0.5, '科学边界');
      expect(engine.getCurrentLocator()?.epubCfi).assertEqual(midCfi);

      // Reflow to 2-column mode must preserve CFI
      const dualCfg: EpubRenderConfig = {
        theme: 'sepia',
        fontSizePx: 18,
        lineHeight: 1.6,
        columnCount: 2,
        marginPx: 24,
      };
      engine.updateRenderConfig(dualCfg);
      expect(bridge.appliedConfigs[bridge.appliedConfigs.length - 1].columnCount).assertEqual(2);
      expect(bridge.jumpedCfis[bridge.jumpedCfis.length - 1]).assertEqual(midCfi);

      // Highlight persistence
      const endCfi = buildEpubCfi(0, [4, 6], 20, 'c1');
      engine.onHighlightCreated(midCfi, endCfi, '科学边界');
      expect(engine.getState().highlights.length).assertEqual(1);
      expect(bridge.restoredHighlights.length).assertEqual(1);

      // Cross-spine forward & backward
      bridge.canNextInChapter = false;
      expect(engine.nextPage()).assertTrue();
      expect(engine.getState().currentSpineIndex).assertEqual(1);

      bridge.canPrevInChapter = false;
      expect(engine.previousPage()).assertTrue();
      expect(engine.getState().currentSpineIndex).assertEqual(0);
      engine.onRuntimeReady(4);
      expect(engine.getState().pageInChapter).assertEqual(3);
      expect(bridge.scrolledToLastPageCount).assertEqual(1);
      expect(engine.previousPage()).assertFalse();
    });

    it('epubReaderEngine_coverImageBoundaryAndTocFragmentStateMachine', 0, () => {
      const pkg: EpubPackage = {
        opfPath: 'OEBPS/content.opf',
        title: '图文测试',
        author: '测试',
        coverHref: 'OEBPS/Images/cover.jpg',
        manifest: new Map(),
        spine: [
          { index: 0, idref: 'cover', href: 'OEBPS/Text/cover.xhtml', mediaType: 'application/xhtml+xml' },
          { index: 1, idref: 'ch1', href: 'OEBPS/Text/ch01.xhtml', mediaType: 'application/xhtml+xml' },
          { index: 2, idref: 'ch2', href: 'OEBPS/Text/ch02.xhtml', mediaType: 'application/xhtml+xml' },
        ],
        toc: [
          { title: '封面', href: 'OEBPS/Text/cover.xhtml', spineIndex: 0, fragment: null },
          { title: '第一章', href: 'OEBPS/Text/ch01.xhtml', spineIndex: 1, fragment: 'sec1' },
          { title: '第一章·第二节', href: 'OEBPS/Text/ch01.xhtml', spineIndex: 1, fragment: 'sec2' },
          { title: '第二章', href: 'OEBPS/Text/ch02.xhtml', spineIndex: 2, fragment: 'start' },
        ],
      };
      const bridge = new FakeEpubWebBridge();
      const engine = new EpubReaderEngine(bridge);
      const book: Book = {
        bookId: 'local:cover-test',
        format: 'EPUB',
        title: pkg.title,
        author: pkg.author,
        sourceType: 'LOCAL',
        totalChapters: pkg.spine.length,
        addedAt: 1,
        lastReadAt: 1,
        progressRatio: 0,
      };

      // Single-page cover image boundary switches seamlessly to spine 1
      engine.openWithPackage(book, pkg, null, []);
      engine.onRuntimeReady(1);
      expect(engine.onBoundaryReached('next')).assertTrue();
      expect(engine.getState().currentSpineIndex).assertEqual(1);
      expect(bridge.loadedUrls[bridge.loadedUrls.length - 1]).assertEqual(
        'https://epub.omnireader.local/OEBPS/Text/ch01.xhtml'
      );

      // Prev boundary jumps back to cover
      expect(engine.onBoundaryReached('prev')).assertTrue();
      expect(engine.getState().currentSpineIndex).assertEqual(0);
      expect(engine.onBoundaryReached('prev')).assertFalse();

      // Cross-spine TOC jump with fragment loads clean URL, then applies config & goToFragment on ready
      const loadsBeforeCross = bridge.loadedUrls.length;
      engine.goToTocItem(pkg.toc[1]);
      expect(bridge.loadedUrls.length).assertEqual(loadsBeforeCross + 1);
      const loadedUrl = bridge.loadedUrls[bridge.loadedUrls.length - 1];
      expect(loadedUrl).assertEqual('https://epub.omnireader.local/OEBPS/Text/ch01.xhtml');
      expect(loadedUrl.includes('#')).assertFalse();
      const configsBefore = bridge.appliedConfigs.length;
      engine.onRuntimeReady(5);
      expect(bridge.appliedConfigs.length).assertEqual(configsBefore + 1);
      expect(bridge.jumpedFragments[bridge.jumpedFragments.length - 1]).assertEqual('sec1');

      // Same-spine TOC jump with fragment does NOT reload URL
      const loadsBeforeSame = bridge.loadedUrls.length;
      engine.goToTocItem(pkg.toc[2]);
      expect(bridge.loadedUrls.length).assertEqual(loadsBeforeSame);
      expect(bridge.jumpedFragments[bridge.jumpedFragments.length - 1]).assertEqual('sec2');
    });

    it('foliateSinglePageHost_andVirtualRouter_handleBlobPassthroughJsMimeAndRelocate', 0, async () => {
      // 1. Virtual router contract: blob:/data: passthrough, /__omni__/*.js -> application/javascript, /book/*.jpg -> encoding=null
      expect(classifyEpubVirtualRoute('blob:https://epub.omnireader.local/abc-123').kind).assertEqual('PASSTHROUGH');
      expect(classifyEpubVirtualRoute('data:image/png;base64,AAAA').kind).assertEqual('PASSTHROUGH');

      const jsRoute = classifyEpubVirtualRoute(`${EPUB_VIRTUAL_ORIGIN}/__omni__/vendor/foliate-js/view.js`);
      expect(jsRoute.kind).assertEqual('HOST_ASSET');
      expect(jsRoute.subPath).assertEqual('vendor/foliate-js/view.js');
      expect(jsRoute.mimeType).assertEqual('application/javascript');
      expect(jsRoute.encoding).assertEqual('utf-8');

      const imgRoute = classifyEpubVirtualRoute(`${EPUB_VIRTUAL_ORIGIN}/book/OEBPS/Text/../Images/cover.jpg?v=1`);
      expect(imgRoute.kind).assertEqual('BOOK_FILE');
      expect(imgRoute.subPath).assertEqual('OEBPS/Images/cover.jpg');
      expect(imgRoute.mimeType).assertEqual('image/jpeg');
      expect(imgRoute.encoding).assertEqual(null);

      // 2. Single-page foliate-js host bridge never reloads WebView on TOC jump or WebDAV remote jump
      const bridge = new FakeFoliateBridge();
      const engine = new EpubReaderEngine(bridge);
      const savedCfi = 'epubcfi(/6/10[ch2]!/4/2/8/1:14)';
      const book: Book = {
        bookId: 'local:foliate-harmony-test',
        format: 'EPUB',
        title: '三体',
        author: '刘慈欣',
        sourceType: 'LOCAL',
        totalChapters: 10,
        addedAt: 1,
        lastReadAt: 2,
        progressRatio: 0.25,
        currentLocator: {
          format: 'EPUB',
          progressRatio: 0.25,
          chapterIndex: 4,
          chapterTitle: '红岸基地',
          epubCfi: savedCfi,
        },
      };

      engine.openWithPackage(book, null, book.currentLocator ?? null, []);
      expect(bridge.openedLocations.length).assertEqual(0);
      engine.onHostReady();
      expect(bridge.openedLocations.length).assertEqual(1);
      expect(bridge.openedLocations[0]).assertEqual(savedCfi);
      expect(bridge.loadedUrls.length).assertEqual(0);

      const toc: EpubTocItem[] = [
        { title: '第二章 科学边界', href: 'Text/ch02.xhtml', spineIndex: 2, fragment: 'sec-boundary' },
      ];
      engine.onFoliateTocLoaded(toc);
      engine.goToTocItem(toc[0]);
      expect(bridge.goToTargets[bridge.goToTargets.length - 1]).assertEqual('Text/ch02.xhtml#sec-boundary');
      expect(bridge.loadedUrls.length).assertEqual(0);

      const newCfi = 'epubcfi(/6/6[ch02]!/4/12/1:0)';
      engine.onFoliateRelocate(newCfi, 2, '第二章 科学边界', 3, 12, 0.37, '汪淼看着倒计时');
      expect(engine.getCurrentLocator()?.epubCfi).assertEqual(newCfi);
      expect(Math.abs((engine.getCurrentLocator()?.progressRatio ?? 0) - 0.37) < 0.001).assertTrue();

      const remoteCfi = 'epubcfi(/6/14[ch06]!/4/4/1:6)';
      await engine.goTo({
        format: 'EPUB',
        progressRatio: 0.62,
        chapterIndex: 6,
        chapterTitle: '第六章',
        epubCfi: remoteCfi,
      });
      expect(bridge.goToTargets[bridge.goToTargets.length - 1]).assertEqual(remoteCfi);
      expect(bridge.loadedUrls.length).assertEqual(0);
    });

    it('epubRangeCfi_hostReadyPreservation_settingsMapping_tocNullGuard_andChineseUri', 0, async () => {
      // 1. ReaderSettings -> EpubRenderConfig deterministic parity with Android
      const settings: ReaderSettings = {
        schemaVersion: 1,
        theme: 'dark',
        fontSizeSp: 21.6,
        lineHeightMultiplier: 2.8,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 10,
        pageTurnMode: 'slide',
        dualColumnMode: 'auto',
        ttsSpeechRate: 1.0,
      };
      const cfgDual = mapReaderSettingsToEpubRenderConfig(settings, true);
      expect(cfgDual.theme).assertEqual('dark');
      expect(cfgDual.fontSizePx).assertEqual(22);
      expect(Math.abs(cfgDual.lineHeight - 2.4) < 0.0001).assertTrue();
      expect(cfgDual.columnCount).assertEqual(2);
      expect(cfgDual.flow).assertEqual('paginated');

      const singleSettings: ReaderSettings = {
        schemaVersion: 1,
        theme: 'light',
        fontSizeSp: 8,
        lineHeightMultiplier: 0.9,
        letterSpacingEm: 0,
        paragraphSpacingDp: 4,
        pageTurnMode: 'slide',
        dualColumnMode: 'single',
        ttsSpeechRate: 1.0,
      };
      const cfgSingle = mapReaderSettingsToEpubRenderConfig(singleSettings, true, 'scrolled');
      expect(cfgSingle.theme).assertEqual('light');
      expect(cfgSingle.fontSizePx).assertEqual(12);
      expect(Math.abs(cfgSingle.lineHeight - 1.2) < 0.0001).assertTrue();
      expect(cfgSingle.columnCount).assertEqual(1);
      expect(cfgSingle.flow).assertEqual('scrolled');

      // 2. Explicit null / blank / malformed TOC JSON decoding
      const tocJson = '[' +
        '{"title":null,"rawHref":null,"href":"Text/ch01.xhtml","spineIndex":null,"fragment":null},' +
        '{"title":"   ","rawHref":"Text/ch02.xhtml#sec1","href":"Text/ch02.xhtml","spineIndex":2,"fragment":""},' +
        '{"title":"序章 白帝城","rawHref":"Text/ch06.xhtml#top","href":"Text/ch06.xhtml","spineIndex":6,"fragment":"top"},' +
        'null' +
      ']';
      const decodedToc = decodeFoliateTocItemsJson(tocJson);
      expect(decodedToc.length).assertEqual(3);
      expect(decodedToc[0].title).assertEqual('章节 1');
      expect(decodedToc[0].href).assertEqual('Text/ch01.xhtml');
      expect(decodedToc[0].spineIndex).assertEqual(0);
      expect(decodedToc[0].fragment).assertEqual(null);
      expect(decodedToc[1].title).assertEqual('章节 2');
      expect(decodedToc[1].href).assertEqual('Text/ch02.xhtml#sec1');
      expect(decodedToc[1].spineIndex).assertEqual(2);
      expect(decodedToc[1].fragment).assertEqual(null);
      expect(decodedToc[2].title).assertEqual('序章 白帝城');
      expect(decodedToc[2].spineIndex).assertEqual(6);
      expect(decodedToc[2].fragment).assertEqual('top');
      expect(decodeFoliateTocItemsJson('not-json').length).assertEqual(0);
      expect(decodeFoliateTocItemsJson('{"not":"array"}').length).assertEqual(0);

      // 3. EPUB 3 Range CFI spine extraction & hostReady preservation across open()
      const rangeCfi = 'epubcfi(/6/14[ch07]!/4/2/12/1:0,/4/2/30/1:18)';
      expect(extractSpineIndexFromHostCfi(rangeCfi)).assertEqual(6);
      const bridge = new FakeFoliateBridge();
      const engine = new EpubReaderEngine(bridge);
      engine.onHostReady();
      engine.updateRenderConfig(cfgDual);
      const book: Book = {
        bookId: 'local:range-cfi-harmony',
        format: 'EPUB',
        title: '龙族',
        author: '江南',
        sourceType: 'LOCAL',
        totalChapters: 20,
        addedAt: 1,
        lastReadAt: 2,
        progressRatio: 0.04,
        currentLocator: {
          format: 'EPUB',
          progressRatio: 0.04,
          epubCfi: rangeCfi,
        },
      };
      await engine.open(book, book.currentLocator ?? null);
      expect(bridge.openedLocations.length).assertEqual(1);
      expect(bridge.openedLocations[0]).assertEqual(rangeCfi);
      expect(engine.getState().currentSpineIndex).assertEqual(6);

      const jumpRangeCfi = 'epubcfi(/6/18!/4/2,/2/1:0,/6/1:10)';
      await engine.goTo({
        format: 'EPUB',
        progressRatio: 0.5,
        epubCfi: jumpRangeCfi,
      });
      expect(engine.getState().currentSpineIndex).assertEqual(8);
      expect(bridge.goToTargets[bridge.goToTargets.length - 1]).assertEqual(jumpRangeCfi);

      // 4. Chinese + space + fragment + stray '%' per-segment decoding in virtual router
      const cnRoute = classifyEpubVirtualRoute(
        `${EPUB_VIRTUAL_ORIGIN}/book/OEBPS/Text/../Images/%E9%BE%99%20%E6%97%8F.png#cover`
      );
      expect(cnRoute.kind).assertEqual('BOOK_FILE');
      expect(cnRoute.subPath).assertEqual('OEBPS/Images/龙 族.png');
      expect(cnRoute.mimeType).assertEqual('image/png');
      expect(cnRoute.encoding).assertEqual(null);

      const strayPct = normalizeEpubResourcePath(
        `${EPUB_VIRTUAL_ORIGIN}/book/OEBPS/100%raw/%E7%AC%AC%E4%B8%80%E7%AB%A0.xhtml#s1`
      );
      expect(strayPct).assertEqual('book/OEBPS/100%raw/第一章.xhtml');
    });

    it('extractEpubPlainText strips non-content, keeps headings, blockquotes, images, entities', 0, () => {
      const sample = `<?xml version="1.0" encoding="utf-8"?>
        <html>
          <head><title>Hidden</title><style>body{color:#000}</style></head>
          <body>
            <!-- ignored -->
            <h1>第一幕&#160;卡塞尔之门</h1>
            <p><ruby>漢<rp>(</rp><rt>かん</rt><rp>)</rp></ruby>&ldquo;哥哥&hellip;&rdquo;&#xFF0C;&amp;</p>
            <blockquote><p>引用一句</p></blockquote>
            <div><img src="Images/cover.jpg"/></div>
          </body>
        </html>`;
      const extracted = extractEpubPlainText(sample);
      expect(extracted.includes('Hidden')).assertFalse();
      expect(extracted.includes('かん')).assertFalse();
      expect(extracted.includes('ignored')).assertFalse();
      expect(extracted.includes('第一幕 卡塞尔之门')).assertTrue();
      expect(extracted.includes('漢“哥哥…”，&')).assertTrue();
      expect(extracted.includes('> 引用一句')).assertTrue();
      expect(extracted.includes('[插图]')).assertTrue();
      expect(extractEpubPlainText('   \n  ')).assertEqual('');
    });
  });
}
