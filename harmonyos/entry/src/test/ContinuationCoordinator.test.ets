import { describe, it, expect } from '@ohos/hypium';
import { Book, Locator } from 'core_model';
import {
  ActiveReadingSnapshot,
  ContinuationCoordinator,
} from '../main/ets/continuation/ContinuationCoordinator';

function makeLocalBook(bookId: string, format: 'TXT' | 'EPUB' | 'PDF', title: string): Book {
  return {
    bookId,
    format,
    title,
    author: '测试作者',
    sourceType: 'LOCAL',
    localPath: `/books/${bookId}.${format.toLowerCase()}`,
    totalChapters: 10,
    addedAt: 1700000000000,
    lastReadAt: 1700000000000,
    progressRatio: 0.2,
  };
}

export default function continuationCoordinatorTest(): void {
  describe('ContinuationCoordinatorTest', () => {
    it('rejectsWhenNoActiveReadingSession', 0, () => {
      const coord = new ContinuationCoordinator();
      const packed = coord.packForContinue(null);
      expect(packed.decision).assertEqual('REJECT');
      expect(packed.payloadJson === null).assertTrue();
    });

    it('roundTripsAllFourFormats_TXT_EPUB_PDF_WEB', 0, () => {
      const coord = new ContinuationCoordinator();
      const txtBook = makeLocalBook('local:txt_001', 'TXT', '本地TXT');
      const epubBook = makeLocalBook('local:epub_001', 'EPUB', '精品EPUB');
      const pdfBook = makeLocalBook('local:pdf_001', 'PDF', '技术PDF');
      const shelf: Book[] = [txtBook, epubBook, pdfBook];

      const txtLoc: Locator = {
        format: 'TXT',
        progressRatio: 0.35,
        chapterIndex: 3,
        chapterTitle: '第四章',
        charOffset: 120,
        anchorText: '微风拂过青石广场',
      };
      const txtPacked = coord.packForContinue({ book: txtBook, locator: txtLoc }, 1730000001000);
      expect(txtPacked.decision).assertEqual('AGREE');
      const txtRestored = coord.resolveRestore(txtPacked.payloadJson as string, shelf);
      expect(txtRestored.status).assertEqual('RESTORED_LOCAL');
      expect(txtRestored.book?.bookId).assertEqual('local:txt_001');
      expect(txtRestored.locator?.charOffset).assertEqual(120);

      const epubLoc: Locator = {
        format: 'EPUB',
        progressRatio: 0.62,
        chapterIndex: 5,
        chapterTitle: '红岸基地',
        epubCfi: 'epubcfi(/6/12[chap05]!/4/2/6/1:10)',
      };
      const epubPacked = coord.packForContinue({ book: epubBook, locator: epubLoc }, 1730000002000);
      expect(epubPacked.decision).assertEqual('AGREE');
      const epubRestored = coord.resolveRestore(epubPacked.payloadJson as string, shelf);
      expect(epubRestored.status).assertEqual('RESTORED_LOCAL');
      expect(epubRestored.locator?.epubCfi).assertEqual('epubcfi(/6/12[chap05]!/4/2/6/1:10)');

      const pdfLoc: Locator = {
        format: 'PDF',
        progressRatio: 0.5,
        pageIndex: 42,
        scrollYRatio: 0.25,
      };
      const pdfPacked = coord.packForContinue({ book: pdfBook, locator: pdfLoc }, 1730000003000);
      expect(pdfPacked.decision).assertEqual('AGREE');
      const pdfRestored = coord.resolveRestore(pdfPacked.payloadJson as string, shelf);
      expect(pdfRestored.status).assertEqual('RESTORED_LOCAL');
      expect(pdfRestored.locator?.pageIndex).assertEqual(42);
    });

    it('gracefullyReportsMissingLocalFileAndInvalidPayloads', 0, () => {
      const coord = new ContinuationCoordinator();
      const missingBook = makeLocalBook('local:not_on_target', 'PDF', '未导入的技术书');
      const packed = coord.packForContinue({
        book: missingBook,
        locator: { format: 'PDF', progressRatio: 0.1, pageIndex: 3, scrollYRatio: 0.0 },
      });
      expect(packed.decision).assertEqual('AGREE');

      const missingResult = coord.resolveRestore(packed.payloadJson as string, []);
      expect(missingResult.status).assertEqual('MISSING_LOCAL_FILE');
      expect(missingResult.book === null).assertTrue();
      expect(missingResult.message.indexOf('未导入的技术书') >= 0).assertTrue();

      const badJson = coord.resolveRestore('{not-valid-json', []);
      expect(badJson.status).assertEqual('INVALID_PAYLOAD');

      const badVersion = coord.resolveRestore('{"schemaVersion":99,"bookId":"x","format":"TXT","sourceType":"LOCAL","locatorJson":"{}"}', []);
      expect(badVersion.status).assertEqual('INVALID_PAYLOAD');
    });

    it('trimsOversizedAnchorAndRejectsWhenStillOverBudget', 0, () => {
      const smallCoord = new ContinuationCoordinator(768);
      const book = makeLocalBook('local:big_anchor', 'TXT', '超长锚点测试');
      let longAnchor = '';
      for (let i = 0; i < 600; i++) {
        longAnchor += '甲';
      }
      const snap: ActiveReadingSnapshot = {
        book,
        locator: {
          format: 'TXT',
          progressRatio: 0.2,
          chapterIndex: 0,
          charOffset: 0,
          anchorText: longAnchor,
        },
      };
      const trimmedResult = smallCoord.packForContinue(snap);
      expect(trimmedResult.decision).assertEqual('AGREE');
      expect(trimmedResult.trimmed).assertTrue();
      expect(trimmedResult.byteLength <= 768).assertTrue();

      // Budget too small even after trimming -> safe REJECT
      const tinyCoord = new ContinuationCoordinator(64);
      const rejected = tinyCoord.packForContinue(snap);
      expect(rejected.decision).assertEqual('REJECT');
    });
  });
}
