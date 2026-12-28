import { describe, it, expect } from '@ohos/hypium';
import {
  ChapterIndex,
  DetectedCharset,
  EpubPackage,
  FileHashScanResult,
  TxtFileScanResult,
  parseEpubPackage,
} from 'engine_reader';
import {
  BatchImportReport,
  ImportMetadataDependencies,
  buildBatchImportUserMessage,
  buildImportedEpubBook,
  detectBookFormat,
  extractFileNameFromUri,
  resolveAndBuildImportedBook,
  safeBookFileStem,
  stripExtension,
} from '../main/ets/reader/LocalTxtImporter';

function makeDeps(
  probeResult: EpubPackage | null,
  pdfPages: number = 12,
  hashHex: string = 'abcd1234'
): ImportMetadataDependencies {
  return {
    probeEpub: async (_filePath: string): Promise<EpubPackage | null> => probeResult,
    countPdfPages: async (_filePath: string): Promise<number> => pdfPages,
    hashFile: async (_filePath: string): Promise<FileHashScanResult> => {
      const res: FileHashScanResult = {
        fileSize: 4096,
        partialHash: hashHex,
      };
      return res;
    },
    scanTxtFile: async (_filePath: string): Promise<TxtFileScanResult> => {
      const detected: DetectedCharset = {
        encoding: 'UTF-8',
        bomLength: 3,
      };
      const ch1: ChapterIndex = { chapterIndex: 0, title: '第一章 启程', startByteOffset: 0, endByteOffset: 1024 };
      const ch2: ChapterIndex = { chapterIndex: 1, title: '第二章 远方', startByteOffset: 1024, endByteOffset: 2048 };
      const chapters: ChapterIndex[] = [ch1, ch2];
      const scanRes: TxtFileScanResult = {
        fileSize: 2048,
        partialHash: hashHex,
        detected: detected,
        chapters: chapters,
      };
      return scanRes;
    },
  };
}

export default function localTxtImporterTest(): void {
  describe('LocalTxtImporterTest', () => {
    it('detectBookFormat_sniffsPdfZipShortAndUtf8BomHeaders', 0, () => {
      const pdfHeader = new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x37]); // "%PDF-1.7"
      const zipHeader = new Uint8Array([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00]); // "PK\x03\x04"
      const shortTxtHeader = new Uint8Array([0x68, 0x69]); // "hi" (< 8 bytes)
      const utf8BomHeader = new Uint8Array([0xEF, 0xBB, 0xBF, 0xE7, 0xAC, 0xAC, 0xE4, 0xB8]); // UTF-8 BOM + "第"
      const pngHeader = new Uint8Array([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

      // 1. Magic %PDF- overrides missing or mismatched .txt extension
      expect(detectBookFormat('download_1234', 'application/octet-stream', pdfHeader)).assertEqual('PDF');
      expect(detectBookFormat('mislabeled.txt', 'text/plain', pdfHeader)).assertEqual('PDF');

      // 2. ZIP magic + .epub extension or epub MIME
      expect(detectBookFormat('三体.epub', 'application/zip', zipHeader)).assertEqual('EPUB');
      expect(detectBookFormat('novel.EPUB', 'application/octet-stream', zipHeader)).assertEqual('EPUB');

      // 2b. MOBI / AZW3 / FB2 extensions (including .fb2.zip with ZIP header)
      const emptyHeader = new Uint8Array(0);
      expect(detectBookFormat('book.mobi', 'application/octet-stream', emptyHeader)).assertEqual('MOBI');
      expect(detectBookFormat('old.prc', 'application/octet-stream', emptyHeader)).assertEqual('MOBI');
      expect(detectBookFormat('kindle.azw3', 'application/octet-stream', emptyHeader)).assertEqual('AZW3');
      expect(detectBookFormat('legacy.azw', 'application/octet-stream', emptyHeader)).assertEqual('AZW3');
      expect(detectBookFormat('classic.fb2', 'application/octet-stream', emptyHeader)).assertEqual('FB2');
      expect(detectBookFormat('packed.fb2.zip', 'application/zip', zipHeader)).assertEqual('FB2');

      // 3. Plain .zip without EPUB container must NOT be misclassified as EPUB or TXT
      expect(detectBookFormat('archive.zip', 'application/zip', zipHeader) === null).assertTrue();

      // 4. Short (< 8 bytes) and UTF-8 BOM plain text files
      expect(detectBookFormat('short.txt', 'application/octet-stream', shortTxtHeader)).assertEqual('TXT');
      expect(detectBookFormat('bom_novel.txt', 'text/plain', utf8BomHeader)).assertEqual('TXT');

      // 5. Unsupported binary and extensionless unknown file
      expect(detectBookFormat('photo.png', 'image/png', pngHeader) === null).assertTrue();
      expect(detectBookFormat('noext_unknown', 'application/octet-stream', shortTxtHeader) === null).assertTrue();
    });

    it('buildImportedEpubBook_extractsOpfMetadataAndHandlesMissingAuthorOrTitle', 0, () => {
      const containerXml =
        '<?xml version="1.0"?><container version="1.0"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>';
      const opfFull =
        '<?xml version="1.0"?><package version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>龙族全套</dc:title><dc:creator>江南</dc:creator></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>';
      const navXml =
        '<html xmlns="http://www.w3.org/1999/xhtml"><nav><ul><li><a href="ch1.xhtml">序章 白帝城</a></li></ul></nav></html>';

      const pkg = parseEpubPackage(containerXml, opfFull, navXml);
      const book = buildImportedEpubBook('test_renamed.bin', '/books/local_h1.epub', 6500000, 'h1', pkg, 1700000000000);
      expect(book.title).assertEqual('龙族全套');
      expect(book.author).assertEqual('江南');
      expect(book.totalChapters).assertEqual(2);
      expect(book.currentLocator?.chapterTitle).assertEqual('序章 白帝城');
      expect(book.currentLocator?.epubCfi?.includes('c1')).assertTrue();

      // Missing author & missing title -> falls back to stripped filename & '本地 EPUB'
      const opfMinimal =
        '<?xml version="1.0"?><package version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"></metadata><manifest><item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/></spine></package>';
      const minPkg = parseEpubPackage(containerXml, opfMinimal, null);
      const minBook = buildImportedEpubBook('未命名测试书.epub', '/books/local_h2.epub', 1024, 'h2', minPkg, 1700000000000);
      expect(minBook.title).assertEqual('未命名测试书');
      expect(minBook.author).assertEqual('本地 EPUB');
    });

    it('resolveAndBuildImportedBook_handlesRenamedEpubCorruptZipAndPlainZip', 0, async () => {
      const zipHeader = new Uint8Array([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00]);
      const movedPairs: string[] = [];
      const noopMove = (src: string, dst: string): void => {
        movedPairs.push(`${src}->${dst}`);
      };

      const containerXml =
        '<?xml version="1.0"?><container version="1.0"><rootfiles><rootfile full-path="content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>';
      const opfXml =
        '<?xml version="1.0"?><package version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>测试精排</dc:title><dc:creator>作者甲</dc:creator></metadata><manifest><item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/></spine></package>';
      const parsedPkg = parseEpubPackage(containerXml, opfXml, null);

      // 1. Renamed EPUB (.bin / .txt) recovered via ZIP container probe
      const renamedRes = await resolveAndBuildImportedBook(
        '/books/.staging_1.tmp',
        'test_renamed.bin',
        'application/octet-stream',
        zipHeader,
        '/books',
        makeDeps(parsedPkg, 1, 'hash_epub_1'),
        noopMove
      );
      expect(renamedRes.status).assertEqual('SUCCESS');
      if (renamedRes.status === 'SUCCESS') {
        expect(renamedRes.book.format).assertEqual('EPUB');
        expect(renamedRes.book.title).assertEqual('测试精排');
        expect(renamedRes.book.author).assertEqual('作者甲');
        expect(renamedRes.book.localPath).assertEqual('/books/local_hash_epub_1.epub');
      }

      // 2. Corrupted .epub ZIP (probe returns null) falls back cleanly without crashing
      const corruptRes = await resolveAndBuildImportedBook(
        '/books/.staging_2.tmp',
        'broken_book.epub',
        'application/epub+zip',
        zipHeader,
        '/books',
        makeDeps(null, 1, 'hash_corrupt'),
        noopMove
      );
      expect(corruptRes.status).assertEqual('SUCCESS');
      if (corruptRes.status === 'SUCCESS') {
        expect(corruptRes.book.format).assertEqual('EPUB');
        expect(corruptRes.book.title).assertEqual('broken_book');
        expect(corruptRes.book.author).assertEqual('本地 EPUB');
      }

      // 3. Non-EPUB plain .zip or .zip renamed to .txt is rejected cleanly
      const plainZipRes = await resolveAndBuildImportedBook(
        '/books/.staging_3.tmp',
        'archive.zip',
        'application/zip',
        zipHeader,
        '/books',
        makeDeps(null, 1, 'hash_zip'),
        noopMove
      );
      expect(plainZipRes.status).assertEqual('UNSUPPORTED');

      const fakeTxtZipRes = await resolveAndBuildImportedBook(
        '/books/.staging_4.tmp',
        'fake_zip.txt',
        'text/plain',
        zipHeader,
        '/books',
        makeDeps(null, 1, 'hash_fake_txt'),
        noopMove
      );
      expect(fakeTxtZipRes.status).assertEqual('UNSUPPORTED');

      // 4. PDF renamed to .txt uses %PDF- magic & populates page count
      const pdfHeader = new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34]);
      const pdfRes = await resolveAndBuildImportedBook(
        '/books/.staging_5.tmp',
        'manual_renamed.txt',
        'text/plain',
        pdfHeader,
        '/books',
        makeDeps(null, 38, 'hash_pdf'),
        noopMove
      );
      expect(pdfRes.status).assertEqual('SUCCESS');
      if (pdfRes.status === 'SUCCESS') {
        expect(pdfRes.book.format).assertEqual('PDF');
        expect(pdfRes.book.totalChapters).assertEqual(38);
        expect(pdfRes.book.localPath).assertEqual('/books/local_hash_pdf.pdf');
      }

      // 5. TXT with UTF-8 BOM populates charset and chapters
      const bomHeader = new Uint8Array([0xEF, 0xBB, 0xBF, 0xE7, 0xAC, 0xAC]);
      const txtRes = await resolveAndBuildImportedBook(
        '/books/.staging_6.tmp',
        'story.txt',
        'text/plain',
        bomHeader,
        '/books',
        makeDeps(null, 1, 'hash_txt'),
        noopMove
      );
      expect(txtRes.status).assertEqual('SUCCESS');
      if (txtRes.status === 'SUCCESS') {
        expect(txtRes.book.format).assertEqual('TXT');
        expect(txtRes.book.charset).assertEqual('UTF-8');
        expect(txtRes.book.totalChapters).assertEqual(2);
      }

      // 6. Fast import for MOBI / AZW3 / FB2 (including .fb2.zip)
      const emptyHeader = new Uint8Array(0);
      const mobiRes = await resolveAndBuildImportedBook(
        '/books/.staging_7.tmp',
        'dune.mobi',
        'application/x-mobipocket-ebook',
        emptyHeader,
        '/books',
        makeDeps(null, 1, 'hash_mobi'),
        noopMove
      );
      expect(mobiRes.status).assertEqual('SUCCESS');
      if (mobiRes.status === 'SUCCESS') {
        expect(mobiRes.book.format).assertEqual('MOBI');
        expect(mobiRes.book.title).assertEqual('dune');
        expect(mobiRes.book.author).assertEqual('本地 MOBI');
        expect(mobiRes.book.localPath).assertEqual('/books/local_hash_mobi.mobi');
      }

      const azw3Res = await resolveAndBuildImportedBook(
        '/books/.staging_8.tmp',
        'foundation.azw3',
        'application/vnd.amazon.ebook',
        emptyHeader,
        '/books',
        makeDeps(null, 1, 'hash_azw3'),
        noopMove
      );
      expect(azw3Res.status).assertEqual('SUCCESS');
      if (azw3Res.status === 'SUCCESS') {
        expect(azw3Res.book.format).assertEqual('AZW3');
        expect(azw3Res.book.title).assertEqual('foundation');
        expect(azw3Res.book.author).assertEqual('本地 AZW3');
        expect(azw3Res.book.localPath).assertEqual('/books/local_hash_azw3.azw3');
      }

      const fb2Res = await resolveAndBuildImportedBook(
        '/books/.staging_9.tmp',
        'solaris.fb2',
        'application/x-fictionbook+xml',
        emptyHeader,
        '/books',
        makeDeps(null, 1, 'hash_fb2'),
        noopMove
      );
      expect(fb2Res.status).assertEqual('SUCCESS');
      if (fb2Res.status === 'SUCCESS') {
        expect(fb2Res.book.format).assertEqual('FB2');
        expect(fb2Res.book.title).assertEqual('solaris');
        expect(fb2Res.book.author).assertEqual('本地 FB2');
        expect(fb2Res.book.localPath).assertEqual('/books/local_hash_fb2.fb2');
      }

      const fb2ZipRes = await resolveAndBuildImportedBook(
        '/books/.staging_10.tmp',
        'war_and_peace.fb2.zip',
        'application/zip',
        zipHeader,
        '/books',
        makeDeps(null, 1, 'hash_fb2zip'),
        noopMove
      );
      expect(fb2ZipRes.status).assertEqual('SUCCESS');
      if (fb2ZipRes.status === 'SUCCESS') {
        expect(fb2ZipRes.book.format).assertEqual('FB2');
        expect(fb2ZipRes.book.title).assertEqual('war_and_peace');
        expect(fb2ZipRes.book.author).assertEqual('本地 FB2');
        expect(fb2ZipRes.book.localPath).assertEqual('/books/local_hash_fb2zip.fb2');
      }

      expect(movedPairs.length).assertEqual(8);
    });

    it('helperUtilities_formatNamesAndBatchMessagesCorrectly', 0, () => {
      expect(safeBookFileStem('local:abc/123')).assertEqual('local_abc_123');
      expect(stripExtension('龙族.epub')).assertEqual('龙族');
      expect(stripExtension('novel.fb2.zip')).assertEqual('novel');
      expect(stripExtension('三体.FB2.ZIP')).assertEqual('三体');
      expect(stripExtension('noext')).assertEqual('noext');
      expect(extractFileNameFromUri('file://docs/storage/data/storage/el2/base/files/Documents/%E9%BE%99%E6%97%8F.epub'))
        .assertEqual('龙族.epub');
      const report: BatchImportReport = {
        imported: [],
        unsupportedNames: ['archive.zip'],
        failedMessages: [],
      };
      expect(buildBatchImportUserMessage(report))
        .assertEqual('不支持格式（archive.zip），仅支持 TXT/EPUB/MOBI/AZW3/FB2/PDF');
    });
  });
}
