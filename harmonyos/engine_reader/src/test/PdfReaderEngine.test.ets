import { describe, it, expect } from '@ohos/hypium';
import { Book, Locator } from 'core_model';
import {
  PDF_MAX_ZOOM,
  PDF_MIN_ZOOM,
  PdfDocumentMeta,
  PdfEngine,
  PdfPageLayoutMode,
  PdfPlatformAdapter,
  PdfReaderEngine,
  PdfSearchMatch,
  ReaderEngineRouter,
  TxtEngine,
} from '../../Index';

class FakePdfPlatformAdapter implements PdfPlatformAdapter {
  private readonly totalPages: number;
  private readonly searchIndex: Map<string, PdfSearchMatch[]>;
  lastPageIndex: number = -1;
  lastScrollY: number = -1;
  lastLayout: PdfPageLayoutMode = 'SINGLE';
  lastZoom: number = 1.0;
  closed: boolean = false;

  constructor(totalPages: number = 10, searchIndex: Map<string, PdfSearchMatch[]> = new Map()) {
    this.totalPages = totalPages;
    this.searchIndex = searchIndex;
  }

  async openDocument(_localPath: string, _initialPageIndex: number): Promise<PdfDocumentMeta> {
    return { totalPages: this.totalPages, title: 'Sample PDF' };
  }

  goToPage(pageIndex: number, scrollYRatio: number): void {
    this.lastPageIndex = pageIndex;
    this.lastScrollY = scrollYRatio;
  }

  setPageLayout(layoutMode: PdfPageLayoutMode): void {
    this.lastLayout = layoutMode;
  }

  setZoom(zoomScale: number): void {
    this.lastZoom = zoomScale;
  }

  async searchText(query: string): Promise<PdfSearchMatch[]> {
    return this.searchIndex.get(query) ?? [];
  }

  clearSearch(): void {}

  closeDocument(): void {
    this.closed = true;
  }
}

function createSamplePdfBook(): Book {
  return {
    bookId: 'local:01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950',
    format: 'PDF',
    title: '深入理解计算机系统',
    author: 'Randal E. Bryant',
    sourceType: 'LOCAL',
    localPath: '/data/storage/sample.pdf',
    fileSize: 131072,
    partialHash: '01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950',
    totalChapters: 10,
    addedAt: 1730000000000,
    lastReadAt: 1730000300000,
    progressRatio: 0,
  };
}

export default function pdfReaderEngineTest(): void {
  describe('PdfReaderEngineTest', () => {
    it('router_isolatesTxtAndPdfEngines', 0, () => {
      const router = new ReaderEngineRouter();
      expect(router.engineFor('TXT') instanceof TxtEngine).assertTrue();
      expect(router.engineFor('PDF') instanceof PdfEngine).assertTrue();
    });

    it('pdfEngine_clampsPageIndexScrollYAndZoomBounds', 0, async () => {
      const adapter = new FakePdfPlatformAdapter(10);
      const engine = new PdfReaderEngine(adapter);

      const overflowLoc: Locator = {
        format: 'PDF',
        progressRatio: 0,
        pageIndex: 999,
        scrollYRatio: 2.5,
      };
      await engine.open(createSamplePdfBook(), overflowLoc);
      expect(engine.getState().currentPageIndex).assertEqual(9);
      expect(engine.getState().scrollYRatio).assertEqual(1.0);
      expect(adapter.lastPageIndex).assertEqual(9);

      const negativeLoc: Locator = {
        format: 'PDF',
        progressRatio: 0,
        pageIndex: -4,
        scrollYRatio: Number.NaN,
      };
      await engine.goTo(negativeLoc);
      expect(engine.getState().currentPageIndex).assertEqual(0);
      expect(engine.getState().scrollYRatio).assertEqual(0);

      engine.setZoom(10.0);
      expect(engine.getState().zoomScale).assertEqual(PDF_MAX_ZOOM);
      engine.setZoom(0.1);
      expect(engine.getState().zoomScale).assertEqual(PDF_MIN_ZOOM);
      engine.resetZoom();
      expect(engine.getState().zoomScale).assertEqual(1.0);
    });

    it('pdfEngine_singleAndDoublePageStepping_andSearchNavigation', 0, async () => {
      const searchMap: Map<string, PdfSearchMatch[]> = new Map<string, PdfSearchMatch[]>();
      searchMap.set('cache', [
        { pageIndex: 2, matchIndex: 0, snippet: 'cache' },
        { pageIndex: 6, matchIndex: 1, snippet: 'cache' },
        { pageIndex: 8, matchIndex: 2, snippet: 'cache' },
      ]);
      const adapter = new FakePdfPlatformAdapter(10, searchMap);
      const engine = new PdfReaderEngine(adapter);

      await engine.open(createSamplePdfBook(), null);
      expect(engine.getState().currentPageIndex).assertEqual(0);
      expect(engine.previousPage()).assertFalse();

      // Single-page stepping
      expect(engine.nextPage()).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(1);

      // Double-page layout stepping (step = 2) preserving position
      engine.setLayoutMode('DOUBLE');
      expect(adapter.lastLayout).assertEqual('DOUBLE');
      expect(engine.getState().currentPageIndex).assertEqual(1);

      expect(engine.nextPage()).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(3);
      expect(engine.previousPage()).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(1);

      // Search navigation
      const matches = await engine.search('cache');
      expect(matches.length).assertEqual(3);
      expect(engine.getState().currentPageIndex).assertEqual(2);
      expect(engine.nextSearchMatch()).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(6);
      expect(engine.previousSearchMatch()).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(2);

      engine.clearSearch();
      expect(engine.getState().searchMatches.length).assertEqual(0);
    });
  });
}
