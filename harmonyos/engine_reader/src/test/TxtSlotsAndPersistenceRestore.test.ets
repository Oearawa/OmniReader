import { describe, it, expect } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  Book,
  InMemoryPersistenceStore,
  Locator,
  SLOT_CURRENT,
  SLOT_NEXT,
  SLOT_PREV,
  ThreeSlotBufferPool,
} from 'core_model';
import {
  EpubPackage,
  EpubReaderEngine,
  PageTurnFrameSnapshot,
  PdfDocumentMeta,
  PdfPageLayoutMode,
  PdfPlatformAdapter,
  PdfReaderEngine,
  PdfSearchMatch,
  TextMeasurer,
  TxtReaderEngine,
  buildEpubCfi,
  createDefaultTypographyConfig,
} from '../../Index';

class FixedWidthMeasurer implements TextMeasurer {
  readonly lineHeightPx: number = 28;
  private readonly charWidth: number = 20;

  measureCharWidth(_ch: string): number {
    return this.charWidth;
  }

  measureTextWidth(text: string): number {
    return text.length * this.charWidth;
  }
}

class StubPdfAdapter implements PdfPlatformAdapter {
  private readonly total: number;
  lastOpenedPage: number = -1;

  constructor(total: number) {
    this.total = total;
  }

  async openDocument(_localPath: string, initialPageIndex: number): Promise<PdfDocumentMeta> {
    this.lastOpenedPage = initialPageIndex;
    return { totalPages: this.total, title: 'Stub PDF' };
  }

  goToPage(_pageIndex: number, _scrollYRatio: number): void {}
  setPageLayout(_layoutMode: PdfPageLayoutMode): void {}
  setZoom(_zoomScale: number): void {}
  async searchText(_query: string): Promise<PdfSearchMatch[]> {
    return [];
  }
  clearSearch(): void {}
  closeDocument(): void {}
}

export default function txtSlotsAndPersistenceRestoreTest(): void {
  describe('TxtSlotsAndPersistenceRestoreTest', () => {
    it('txtThreePageSlots_prepareCrossChapterNeighborsAndCommitAtomically', 0, async () => {
      let raw = '第一章 风起\n';
      for (let i = 1; i <= 18; i++) {
        raw += `这是第一章第${i}段测试正文内容，用于生成多页分页以便验证三页槽位缓存。\n`;
      }
      raw += '\n第二章 云涌\n';
      for (let i = 1; i <= 18; i++) {
        raw += `这是第二章第${i}段测试正文内容，用于验证跨章节无缝预备与原子切页。\n`;
      }

      const book: Book = {
        bookId: 'local:hm-slots',
        format: 'TXT',
        title: '槽位测试',
        author: '测试',
        sourceType: 'LOCAL',
        totalChapters: 2,
        addedAt: 1,
        lastReadAt: 1,
        progressRatio: 0,
      };
      const engine = new TxtReaderEngine();
      // Calling updateLayout before open() must not emit a bogus 1/1 empty frameSlot
      engine.updateLayout(420, 420, new FixedWidthMeasurer(), createDefaultTypographyConfig(1));
      expect(engine.getFrameSlots().current === null).assertTrue();

      await engine.openWithRawText(book, raw, null);
      engine.updateLayout(420, 420, new FixedWidthMeasurer(), createDefaultTypographyConfig(1));
      await engine.ensureAdjacentSlotsReady();

      const initSlots = engine.getFrameSlots();
      expect(initSlots.prev === null).assertTrue();
      expect(initSlots.current !== null).assertTrue();
      expect(initSlots.next !== null).assertTrue();

      while (engine.getState().currentPageIndex + 1 < engine.getState().pages.length) {
        expect(await engine.nextPage()).assertTrue();
      }
      const endCh0Slots = engine.getFrameSlots();
      expect(endCh0Slots.next !== null).assertTrue();
      expect(endCh0Slots.next?.chapterIndex).assertEqual(1);
      expect(endCh0Slots.next?.startPageIndex).assertEqual(0);

      expect(await engine.nextPage()).assertTrue();
      expect(engine.getState().currentChapterIndex).assertEqual(1);
      expect(engine.getState().currentPageIndex).assertEqual(0);
      expect(engine.getFrameSlots().prev?.chapterIndex).assertEqual(0);

      expect(await engine.previousPage()).assertTrue();
      expect(engine.getState().currentChapterIndex).assertEqual(0);

      const keyBefore = engine.getFrameSlots().current?.slotKey ?? '';
      engine.updateTypography({
        fontSizeVp: 22,
        lineSpacingMultiplier: 1.6,
        letterSpacingVp: 0,
        paragraphSpacingVp: 14,
        firstLineIndentEm: 2,
        paddingHorizontalVp: 24,
        paddingVerticalVp: 28,
        columnGutterVp: 32,
        columnCount: 1,
      });
      const keyAfter = engine.getFrameSlots().current?.slotKey ?? '';
      expect(keyBefore.length > 0 && keyBefore !== keyAfter).assertTrue();
    });

    it('allFormats_persistProgressAndLandOnRestoredPositionOnColdStart', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const session1 = new AppStatePersistenceCoordinator(store);

      // 1. TXT persistence & first-frame restore
      let raw = '第一章 起点\n';
      for (let i = 1; i <= 12; i++) {
        raw += `起点段落 ${i} 内容测试。\n`;
      }
      raw += '\n第二章 归途\n';
      for (let i = 1; i <= 15; i++) {
        raw += `归途关键锚点段落 ${i}：长风破浪会有时，直挂云帆济沧海。\n`;
      }
      const txtBook: Book = {
        bookId: 'local:hm-persist-txt',
        format: 'TXT',
        title: '持久化TXT',
        author: '作者',
        sourceType: 'LOCAL',
        totalChapters: 2,
        addedAt: 100,
        lastReadAt: 100,
        progressRatio: 0,
      };
      await session1.upsertBook(txtBook, true);

      const txtEngine1 = new TxtReaderEngine();
      await txtEngine1.openWithRawText(txtBook, raw, null);
      txtEngine1.updateLayout(420, 360, new FixedWidthMeasurer(), createDefaultTypographyConfig(1));
      await txtEngine1.goToChapter(1, 0, null);
      await txtEngine1.nextPage();
      const savedTxtLoc = txtEngine1.getCurrentLocator();
      expect(savedTxtLoc !== null).assertTrue();
      expect(savedTxtLoc?.chapterIndex).assertEqual(1);
      await session1.saveReadingProgress(txtBook.bookId, savedTxtLoc as Locator, 'hm-1', 200, true);

      const session2 = new AppStatePersistenceCoordinator(store);
      const restoredTxtLoc = await session2.loadReadingProgress(txtBook.bookId);
      expect(restoredTxtLoc !== null).assertTrue();
      const txtEngine2 = new TxtReaderEngine();
      await txtEngine2.openWithRawText(txtBook, raw, restoredTxtLoc);
      txtEngine2.updateLayout(420, 360, new FixedWidthMeasurer(), createDefaultTypographyConfig(1));
      expect(txtEngine2.getState().currentChapterIndex).assertEqual(1);
      expect(txtEngine2.getCurrentLocator()?.charOffset).assertEqual(savedTxtLoc?.charOffset);

      // 2. EPUB persistence & first-frame restore
      const epubPkg: EpubPackage = {
        opfPath: 'OEBPS/content.opf',
        title: '持久化EPUB',
        author: '作者',
        coverHref: null,
        manifest: new Map(),
        spine: [
          { index: 0, idref: 'c1', href: 'OEBPS/ch1.xhtml', mediaType: 'application/xhtml+xml' },
          { index: 1, idref: 'c2', href: 'OEBPS/ch2.xhtml', mediaType: 'application/xhtml+xml' },
          { index: 2, idref: 'c3', href: 'OEBPS/ch3.xhtml', mediaType: 'application/xhtml+xml' },
        ],
        toc: [
          { title: '一', href: 'OEBPS/ch1.xhtml', spineIndex: 0, fragment: null },
          { title: '二', href: 'OEBPS/ch2.xhtml', spineIndex: 1, fragment: null },
          { title: '三', href: 'OEBPS/ch3.xhtml', spineIndex: 2, fragment: null },
        ],
      };
      const epubBook: Book = {
        bookId: 'local:hm-persist-epub',
        format: 'EPUB',
        title: epubPkg.title,
        author: epubPkg.author,
        sourceType: 'LOCAL',
        totalChapters: 3,
        addedAt: 100,
        lastReadAt: 100,
        progressRatio: 0,
      };
      await session1.upsertBook(epubBook, true);
      const savedCfi = buildEpubCfi(2, [4, 8], 16, 'c3');
      await session1.saveReadingProgress(
        epubBook.bookId,
        { format: 'EPUB', progressRatio: 0.78, chapterIndex: 2, chapterTitle: '三', epubCfi: savedCfi },
        'hm-1',
        210,
        true
      );
      const restoredEpubLoc = await session2.loadReadingProgress(epubBook.bookId);
      const epubEngine2 = new EpubReaderEngine();
      epubEngine2.openWithPackage(epubBook, epubPkg, restoredEpubLoc, []);
      expect(epubEngine2.getState().currentSpineIndex).assertEqual(2);
      expect(epubEngine2.getState().currentCfi).assertEqual(savedCfi);

      // 3. PDF persistence & first-frame restore
      const pdfBook: Book = {
        bookId: 'local:hm-persist-pdf',
        format: 'PDF',
        title: '持久化PDF',
        author: '作者',
        sourceType: 'LOCAL',
        localPath: '/tmp/fake.pdf',
        totalChapters: 20,
        addedAt: 100,
        lastReadAt: 100,
        progressRatio: 0,
      };
      await session1.upsertBook(pdfBook, true);
      await session1.saveReadingProgress(
        pdfBook.bookId,
        { format: 'PDF', progressRatio: 0.55, pageIndex: 11, scrollYRatio: 0.42 },
        'hm-1',
        220,
        true
      );
      const restoredPdfLoc = await session2.loadReadingProgress(pdfBook.bookId);
      const pdfAdapter = new StubPdfAdapter(20);
      const pdfEngine2 = new PdfReaderEngine(pdfAdapter);
      await pdfEngine2.open(pdfBook, restoredPdfLoc);
      expect(pdfEngine2.getState().currentPageIndex).assertEqual(11);
      expect(pdfAdapter.lastOpenedPage).assertEqual(11);
      expect(Math.abs(pdfEngine2.getState().scrollYRatio - 0.42) < 0.001).assertTrue();
    });

    it('rapidTurnStress_20ClicksThroughBoundaryAndReverse_keepsDistinctBuffersAndNeverLocks', 0, async () => {
      class BufferBox {
        readonly id: number;
        constructor(id: number) {
          this.id = id;
        }
      }
      let nextBoxId = 1;
      const pool = new ThreeSlotBufferPool<BufferBox>(
        () => new BufferBox(nextBoxId++),
        () => {},
        (buf: BufferBox): BufferBox => buf
      );

      let raw = '第一章 极速\n';
      for (let i = 1; i <= 22; i++) {
        raw += `第${i}段：连续极速翻页测试文本内容，跨章与末页反向恢复验证。\n`;
      }
      raw += '\n第二章 终章\n';
      for (let i = 1; i <= 22; i++) {
        raw += `第二章第${i}段：保证到达最后一页时不卡死、可瞬间反向退回倒数第二页。\n`;
      }

      const book: Book = {
        bookId: 'local:hm-rapid-stress',
        format: 'TXT',
        title: '极速压力',
        author: '测试',
        sourceType: 'LOCAL',
        totalChapters: 2,
        addedAt: 1,
        lastReadAt: 1,
        progressRatio: 0,
      };
      const engine = new TxtReaderEngine();
      await engine.openWithRawText(book, raw, null);
      engine.updateLayout(420, 380, new FixedWidthMeasurer(), createDefaultTypographyConfig(1));
      await engine.goToChapter(1, 0, null);
      await engine.goToChapter(0, 0, null);
      await engine.ensureAdjacentSlotsReady();

      const assertDistinct = (snap: PageTurnFrameSnapshot): void => {
        pool.ensureSlots(
          snap.prev?.slotKey ?? null,
          snap.current?.slotKey ?? null,
          snap.next?.slotKey ?? null,
          420,
          380
        );
        const pBuf = snap.prev !== null ? pool.getSlotBuffer(SLOT_PREV) : null;
        const cBuf = snap.current !== null ? pool.getSlotBuffer(SLOT_CURRENT) : null;
        const nBuf = snap.next !== null ? pool.getSlotBuffer(SLOT_NEXT) : null;
        if (pBuf !== null && cBuf !== null) expect(pBuf !== cBuf).assertTrue();
        if (cBuf !== null && nBuf !== null) expect(cBuf !== nBuf).assertTrue();
        if (pBuf !== null && nBuf !== null) expect(pBuf !== nBuf).assertTrue();
      };

      let prevRank = engine.getState().currentChapterIndex * 1000 + engine.getState().currentPageIndex;
      let hitEnd = false;
      for (let i = 0; i < 20; i++) {
        const res = engine.stepPageSync(true);
        const curRank = engine.getState().currentChapterIndex * 1000 + engine.getState().currentPageIndex;
        assertDistinct(res.frameSlots);
        if (res.status === 'STEPPED') {
          expect(hitEnd).assertFalse();
          if (Math.floor(prevRank / 1000) === engine.getState().currentChapterIndex) {
            expect(curRank).assertEqual(prevRank + 1);
          } else {
            expect(engine.getState().currentChapterIndex).assertEqual(1);
            expect(engine.getState().currentPageIndex).assertEqual(0);
          }
          prevRank = curRank;
        } else {
          expect(res.status).assertEqual('AT_BOUNDARY');
          hitEnd = true;
          expect(res.frameSlots.next === null).assertTrue();
          expect(res.frameSlots.prev !== null).assertTrue();
          expect(curRank).assertEqual(prevRank);
        }
      }
      expect(hitEnd).assertTrue();

      for (let i = 0; i < 10; i++) {
        const beforeCh = engine.getState().currentChapterIndex;
        const beforePg = engine.getState().currentPageIndex;
        const res = engine.stepPageSync(false);
        expect(res.status).assertEqual('STEPPED');
        assertDistinct(res.frameSlots);
        const afterCh = engine.getState().currentChapterIndex;
        const afterPg = engine.getState().currentPageIndex;
        expect(afterCh < beforeCh || (afterCh === beforeCh && afterPg === beforePg - 1)).assertTrue();
      }
    });

    it('updateLayout_schedulesIdleAdjacentPrefetch_and_peekLookaheadSpread_returnsNext2', 0, async () => {
      const ch0 = '第一章 开篇\n' + '这是第一章用于验证旋转与切双栏后第二下翻页不卡顿的测试正文段落。'.repeat(50);
      const ch1 = '第二章 续篇\n' + '这是第二章正文内容，用于验证布局重排后空闲自动预分页。'.repeat(40);
      const ch2 = '第三章 终篇\n' + '这是第三章正文内容。'.repeat(30);
      const raw = `${ch0}\n\n${ch1}\n\n${ch2}`;
      const book: Book = {
        bookId: 'local:hm-second-turn-jank-fix',
        format: 'TXT',
        title: '第二下翻页防卡顿',
        author: '测试',
        sourceType: 'LOCAL',
        totalChapters: 3,
        addedAt: 1,
        lastReadAt: 1,
        progressRatio: 0,
      };
      const engine = new TxtReaderEngine();
      await engine.openWithRawText(book, raw, null);
      engine.updateLayout(420, 380, new FixedWidthMeasurer(), createDefaultTypographyConfig(1));

      // Verify O(1) lookahead returns exact `next2` spread (page index 2 in 1-col mode)
      const lookahead1 = engine.peekLookaheadSpread(true);
      expect(lookahead1 !== null).assertTrue();
      if (lookahead1 !== null) {
        expect(lookahead1.chapterIndex).assertEqual(0);
        expect(lookahead1.startPageIndex).assertEqual(2);
      }
      expect(engine.peekLookaheadSpread(false) === null).assertTrue();

      // Immediately after updateLayout, chapter 1 is cleared; after idle window (>220ms), it is prefetched
      // WITHOUT requiring a first page turn to trigger synchronous chapter pagination on the 2nd turn.
      expect(engine.getCachedChapterPages(1) === null).assertTrue();
      await new Promise<void>((resolve) => {
        setTimeout(() => resolve(), 360);
      });
      expect(engine.getCachedChapterPages(1) !== null).assertTrue();

      // Switch to 2-column mode: verify `next2` advances by 4 pages and idle prefetch repopulates chapter 1
      engine.setColumnCount(2);
      expect(engine.getCachedChapterPages(1) === null).assertTrue();
      const lookahead2 = engine.peekLookaheadSpread(true);
      if (engine.getState().pages.length > 4) {
        expect(lookahead2 !== null).assertTrue();
        if (lookahead2 !== null) {
          expect(lookahead2.startPageIndex).assertEqual(4);
        }
      }
      await new Promise<void>((resolve) => {
        setTimeout(() => resolve(), 360);
      });
      expect(engine.getCachedChapterPages(1) !== null).assertTrue();
      await engine.close();
    });
  });
}
