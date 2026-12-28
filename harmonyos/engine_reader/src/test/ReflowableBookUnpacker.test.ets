import { describe, it, expect } from '@ohos/hypium';
import {
  UnpackedEbookArchive,
  buildStandardEpubContainerXml,
  buildStandardEpubContentOpf,
  buildStandardEpubTocNcx,
  decodeBase64ToBytes,
  decodeFb2XmlBytes,
  decompressPalmDoc,
  parseEpubPackage,
  parseFb2Xml,
  parseMobiBytes,
  sanitizeHtmlToXhtmlFragment,
  stripMobiTrailingData,
} from '../../Index';

interface ExthEntry {
  type: number;
  data: Uint8Array;
}

interface MinimalMobiOptions {
  compression: number;
  encryptionType: number;
  textRecords: Uint8Array[];
  imageRecords?: Uint8Array[];
  exthEntries?: ExthEntry[];
  coverOffset?: number | null;
  extraDataFlags?: number;
}

function makeSamplePngBytes(): Uint8Array {
  // 16-byte PNG header with valid 8-byte PNG signature + IHDR length/type
  return new Uint8Array([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  ]);
}

function encodeUtf8Bytes(text: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        code = 0x10000 + (((code - 0xD800) << 10) | (next - 0xDC00));
        i += 1;
      }
    }
    if (code <= 0x7F) {
      out.push(code);
    } else if (code <= 0x7FF) {
      out.push(0xC0 | (code >> 6));
      out.push(0x80 | (code & 0x3F));
    } else if (code <= 0xFFFF) {
      out.push(0xE0 | (code >> 12));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18));
      out.push(0x80 | ((code >> 12) & 0x3F));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    }
  }
  return new Uint8Array(out);
}

function encodeUtf16Bytes(text: string, littleEndian: boolean, withBom: boolean): Uint8Array {
  const out: number[] = [];
  if (withBom) {
    if (littleEndian) {
      out.push(0xFF, 0xFE);
    } else {
      out.push(0xFE, 0xFF);
    }
  }
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    const lo = code & 0xFF;
    const hi = (code >> 8) & 0xFF;
    if (littleEndian) {
      out.push(lo, hi);
    } else {
      out.push(hi, lo);
    }
  }
  return new Uint8Array(out);
}

function encodeBase64(bytes: Uint8Array): string {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i] & 0xFF;
    const hasB1 = i + 1 < bytes.length;
    const hasB2 = i + 2 < bytes.length;
    const b1 = hasB1 ? (bytes[i + 1] & 0xFF) : 0;
    const b2 = hasB2 ? (bytes[i + 2] & 0xFF) : 0;
    const triplet = (b0 << 16) | (b1 << 8) | b2;
    out += alphabet.charAt((triplet >> 18) & 0x3F);
    out += alphabet.charAt((triplet >> 12) & 0x3F);
    out += hasB1 ? alphabet.charAt((triplet >> 6) & 0x3F) : '=';
    out += hasB2 ? alphabet.charAt(triplet & 0x3F) : '=';
  }
  return out;
}

function writeU16BE(buf: Uint8Array, offset: number, value: number): void {
  buf[offset] = (value >> 8) & 0xFF;
  buf[offset + 1] = value & 0xFF;
}

function writeU32BE(buf: Uint8Array, offset: number, value: number): void {
  buf[offset] = (value >>> 24) & 0xFF;
  buf[offset + 1] = (value >>> 16) & 0xFF;
  buf[offset + 2] = (value >>> 8) & 0xFF;
  buf[offset + 3] = value & 0xFF;
}

function writeAscii(buf: Uint8Array, offset: number, text: string): void {
  for (let i = 0; i < text.length; i++) {
    buf[offset + i] = text.charCodeAt(i) & 0x7F;
  }
}

function u32Bytes(value: number): Uint8Array {
  const b = new Uint8Array(4);
  writeU32BE(b, 0, value);
  return b;
}

function buildMinimalMobiBytes(options: MinimalMobiOptions): Uint8Array {
  const headerLength = 232;
  const exthOffset = 16 + headerLength; // 248
  const imageRecords: Uint8Array[] = options.imageRecords ?? [];
  const exthEntries: ExthEntry[] = [];
  if (options.exthEntries !== undefined) {
    for (let i = 0; i < options.exthEntries.length; i++) {
      exthEntries.push(options.exthEntries[i]);
    }
  }
  if (options.coverOffset !== undefined && options.coverOffset !== null) {
    exthEntries.push({ type: 201, data: u32Bytes(options.coverOffset) });
  }

  let exthTotalSize = 0;
  if (exthEntries.length > 0) {
    exthTotalSize = 12;
    for (let i = 0; i < exthEntries.length; i++) {
      exthTotalSize += 8 + exthEntries[i].data.length;
    }
  }

  const rec0 = new Uint8Array(exthOffset + exthTotalSize);
  // PalmDOC header (16 bytes)
  writeU16BE(rec0, 0, options.compression);
  writeU32BE(rec0, 4, 0);
  writeU16BE(rec0, 8, options.textRecords.length);
  writeU16BE(rec0, 10, 4096);
  writeU16BE(rec0, 12, options.encryptionType);
  // MOBI header
  writeAscii(rec0, 16, 'MOBI');
  writeU32BE(rec0, 20, headerLength);
  writeU32BE(rec0, 28, 65001); // UTF-8

  const firstImageIndex = imageRecords.length > 0 ? 1 + options.textRecords.length : 0xFFFFFFFF;
  writeU32BE(rec0, 108, firstImageIndex);
  writeU32BE(rec0, 128, exthEntries.length > 0 ? 0x40 : 0);
  writeU16BE(rec0, 242, options.extraDataFlags ?? 0);

  if (exthEntries.length > 0) {
    writeAscii(rec0, exthOffset, 'EXTH');
    writeU32BE(rec0, exthOffset + 4, exthTotalSize);
    writeU32BE(rec0, exthOffset + 8, exthEntries.length);
    let cursor = exthOffset + 12;
    for (let i = 0; i < exthEntries.length; i++) {
      const entry = exthEntries[i];
      writeU32BE(rec0, cursor, entry.type);
      writeU32BE(rec0, cursor + 4, 8 + entry.data.length);
      rec0.set(entry.data, cursor + 8);
      cursor += 8 + entry.data.length;
    }
  }

  const allRecords: Uint8Array[] = [rec0];
  for (let i = 0; i < options.textRecords.length; i++) {
    allRecords.push(options.textRecords[i]);
  }
  for (let i = 0; i < imageRecords.length; i++) {
    allRecords.push(imageRecords[i]);
  }

  const numRecords = allRecords.length;
  const tableEnd = 78 + numRecords * 8;
  let totalBytes = tableEnd;
  for (let i = 0; i < numRecords; i++) {
    totalBytes += allRecords[i].length;
  }

  const file = new Uint8Array(totalBytes);
  writeAscii(file, 0, 'OmniTestBook');
  writeU16BE(file, 76, numRecords);

  let dataOffset = tableEnd;
  for (let i = 0; i < numRecords; i++) {
    writeU32BE(file, 78 + i * 8, dataOffset);
    file.set(allRecords[i], dataOffset);
    dataOffset += allRecords[i].length;
  }
  return file;
}

function captureErrorMessage(fn: () => void): string | null {
  try {
    fn();
    return null;
  } catch (err) {
    return err instanceof Error ? err.message : String(err);
  }
}

export default function reflowableBookUnpackerTest(): void {
  describe('ReflowableBookUnpackerTest', () => {
    it('parseFb2Xml_extractsMetadataCoverImagesSplitsSectionsAndRequiresBody', 0, () => {
      const pngBytes = makeSamplePngBytes();
      const pngBase64 = encodeBase64(pngBytes);
      const fb2Xml =
        '<?xml version="1.0" encoding="UTF-8"?>\n' +
        '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">\n' +
        '  <description>\n' +
        '    <title-info>\n' +
        '      <author><first-name>Cixin</first-name><last-name>Liu</last-name></author>\n' +
        '      <book-title>Three Body</book-title>\n' +
        '      <coverpage><image l:href="#cover.png"/></coverpage>\n' +
        '    </title-info>\n' +
        '  </description>\n' +
        '  <body>\n' +
        '    <section>\n' +
        '      <title><p>Chapter One</p></title>\n' +
        '      <p>Opening scene.</p>\n' +
        '      <image l:href="#cover.png"/>\n' +
        '    </section>\n' +
        '    <section>\n' +
        '      <title><p>Chapter Two</p></title>\n' +
        '      <p>Second scene.</p>\n' +
        '    </section>\n' +
        '  </body>\n' +
        `  <binary id="cover.png" content-type="image/png">${pngBase64}</binary>\n` +
        '</FictionBook>';

      const archive = parseFb2Xml(fb2Xml);
      expect(archive.title).assertEqual('Three Body');
      expect(archive.author).assertEqual('Cixin Liu');
      expect(archive.images.length).assertEqual(1);
      expect(archive.images[0].fileName).assertEqual('img_0001.png');
      expect(archive.images[0].mediaType).assertEqual('image/png');
      expect(archive.images[0].bytes.length >= 12).assertTrue();
      expect(archive.images[0].bytes[0]).assertEqual(0x89);
      expect(archive.images[0].bytes[1]).assertEqual(0x50);
      expect(archive.images[0].bytes[2]).assertEqual(0x4E);
      expect(archive.images[0].bytes[3]).assertEqual(0x47);
      expect(archive.coverImageFileName).assertEqual('img_0001.png');

      expect(archive.chapters.length).assertEqual(2);
      expect(archive.chapters[0].fileName).assertEqual('ch_0001.xhtml');
      expect(archive.chapters[0].title).assertEqual('Chapter One');
      expect(archive.chapters[0].xhtml.includes('../Images/img_0001.png')).assertTrue();
      expect(archive.chapters[1].fileName).assertEqual('ch_0002.xhtml');
      expect(archive.chapters[1].title).assertEqual('Chapter Two');

      const missingBodyErr = captureErrorMessage(() => {
        parseFb2Xml('<FictionBook><description><title-info><book-title>Empty</book-title></title-info></description></FictionBook>');
      });
      expect(missingBodyErr !== null).assertTrue();
      expect((missingBodyErr ?? '').includes('body')).assertTrue();
    });

    it('decodeFb2XmlBytes_handlesUtf8Utf16LeBomAndUtf16BeBom', 0, () => {
      const sampleXml = '<?xml version="1.0" encoding="utf-8"?><FictionBook><book-title>三体</book-title></FictionBook>';

      const utf8Decoded = decodeFb2XmlBytes(encodeUtf8Bytes(sampleXml));
      expect(utf8Decoded.includes('<book-title>三体</book-title>')).assertTrue();

      const utf16LeDecoded = decodeFb2XmlBytes(encodeUtf16Bytes(sampleXml, true, true));
      expect(utf16LeDecoded.includes('<book-title>三体</book-title>')).assertTrue();

      const utf16BeDecoded = decodeFb2XmlBytes(encodeUtf16Bytes(sampleXml, false, true));
      expect(utf16BeDecoded.includes('<book-title>三体</book-title>')).assertTrue();
    });

    it('decodeBase64ToBytes_ignoresWhitespaceAndNewlines', 0, () => {
      const decoded = decodeBase64ToBytes('SGVs bG8s\n  V29y\r\nbGQh');
      const expected = encodeUtf8Bytes('Hello,World!');
      expect(decoded.length).assertEqual(expected.length);
      for (let i = 0; i < expected.length; i++) {
        expect(decoded[i]).assertEqual(expected[i]);
      }

      const padded = decodeBase64ToBytes('  QUI=\n');
      expect(padded.length).assertEqual(2);
      expect(padded[0]).assertEqual(0x41);
      expect(padded[1]).assertEqual(0x42);
    });

    it('decompressPalmDoc_decodesLiteralsLiteralRunSpaceCharAndLz77BackRef', 0, () => {
      // Literals 0x09..0x7F: 'A', 'B', 'C', 'D' (0x41..0x44)
      // Literal-run 1..8: 0x02 followed by raw 0xE4, 0xB8
      // Space + char 0xC0..0xFF: 0xC0 | ('a' - 0x40 = 0x21) = 0xE1 -> [0x20, 0x61] (" a")
      // Back-ref 0x80..0xBF: copy length 3 from distance 8 (points to 'A','B','C')
      // pair = (8 << 3) | (3 - 3) = 64 = 0x0040 -> [0x80, 0x40]
      const compressed = new Uint8Array([
        0x41, 0x42, 0x43, 0x44,
        0x02, 0xE4, 0xB8,
        0xE1,
        0x80, 0x40,
      ]);
      const actual = decompressPalmDoc(compressed);
      const expected = new Uint8Array([
        0x41, 0x42, 0x43, 0x44,
        0xE4, 0xB8,
        0x20, 0x61,
        0x41, 0x42, 0x43,
      ]);
      expect(actual.length).assertEqual(expected.length);
      for (let i = 0; i < expected.length; i++) {
        expect(actual[i]).assertEqual(expected[i]);
      }

      // Dedicated LZ77 repetition check: 'X' + back-ref(distance=1, length=5) -> 'XXXXXX'
      const lzRepeat = new Uint8Array([0x58, 0x80, (1 << 3) | (5 - 3)]);
      const repeated = decompressPalmDoc(lzRepeat);
      expect(repeated.length).assertEqual(6);
      for (let i = 0; i < 6; i++) {
        expect(repeated[i]).assertEqual(0x58);
      }
    });

    it('stripMobiTrailingData_handlesZeroFlagsVarintAndMultibyteOverlap', 0, () => {
      const payload = new Uint8Array([0x41, 0x42, 0x43, 0x44]);

      const unchanged = stripMobiTrailingData(payload, 0);
      expect(unchanged.length).assertEqual(4);
      expect(unchanged[0]).assertEqual(0x41);
      expect(unchanged[3]).assertEqual(0x44);

      // Bit 0 (multibyte overlap): trailing byte 0x02 -> count = (0x02 & 3) + 1 = 3 bytes removed
      const withMultibyte = new Uint8Array([0x41, 0x42, 0x43, 0x44, 0xAA, 0xBB, 0x02]);
      const strippedMb = stripMobiTrailingData(withMultibyte, 0x01);
      expect(strippedMb.length).assertEqual(4);
      expect(strippedMb[3]).assertEqual(0x44);

      // Bit 1 (varint trailing entry): trailing byte 0x84 stops backward varint with length = 4
      const withVarint = new Uint8Array([0x41, 0x42, 0x43, 0x44, 0x11, 0x22, 0x33, 0x84]);
      const strippedVarint = stripMobiTrailingData(withVarint, 0x02);
      expect(strippedVarint.length).assertEqual(4);
      expect(strippedVarint[3]).assertEqual(0x44);

      // Both bit 0 and bit 1 set: varint stripped first (4 bytes), then multibyte (2 bytes)
      const withBoth = new Uint8Array([
        0x41, 0x42, 0x43, 0x44,
        0xAA, 0x01,
        0x11, 0x22, 0x33, 0x84,
      ]);
      const strippedBoth = stripMobiTrailingData(withBoth, 0x03);
      expect(strippedBoth.length).assertEqual(4);
      expect(strippedBoth[0]).assertEqual(0x41);
      expect(strippedBoth[3]).assertEqual(0x44);
    });

    it('parseMobiBytes_parsesUncompressedPalmDocRejectsDrmHuffCdicAndTruncated', 0, () => {
      const pngBytes = makeSamplePngBytes();
      const html =
        '<html><body>' +
        '<h1>First Chapter</h1>' +
        '<p>Hello <img recindex="00001"/></p>' +
        '<mbp:pagebreak/>' +
        '<h1>Second Chapter</h1>' +
        '<p>World</p>' +
        '</body></html>';
      const exth: ExthEntry[] = [
        { type: 100, data: encodeUtf8Bytes('Jane Doe') },
        { type: 503, data: encodeUtf8Bytes('Mobi Sample') },
      ];

      // 1. Uncompressed (compression = 1) with EXTH 100/503/201, image rewrite, and pagebreak split
      const uncompressedMobi = buildMinimalMobiBytes({
        compression: 1,
        encryptionType: 0,
        textRecords: [encodeUtf8Bytes(html)],
        imageRecords: [pngBytes],
        exthEntries: exth,
        coverOffset: 0,
      });
      const archive = parseMobiBytes(uncompressedMobi);
      expect(archive.title).assertEqual('Mobi Sample');
      expect(archive.author).assertEqual('Jane Doe');
      expect(archive.images.length).assertEqual(1);
      expect(archive.images[0].fileName).assertEqual('img_0001.png');
      expect(archive.coverImageFileName).assertEqual('img_0001.png');
      expect(archive.chapters.length).assertEqual(2);
      expect(archive.chapters[0].title).assertEqual('First Chapter');
      expect(archive.chapters[0].xhtml.includes('../Images/img_0001.png')).assertTrue();
      expect(archive.chapters[1].title).assertEqual('Second Chapter');

      // 2. PalmDOC LZ77 compressed (compression = 2) with real LZ77 bytes
      // Encodes: "<p>ABCD a" + back-ref(distance=6, length=4 -> "ABCD") + "</p>"
      const prefix = encodeUtf8Bytes('<p>ABCD');
      const midSpaceChar = new Uint8Array([0xE1]); // " a"
      const lzBackRef = new Uint8Array([0x80, (6 << 3) | (4 - 3)]); // copy 4 bytes from dist 6 -> "ABCD"
      const suffix = encodeUtf8Bytes('</p>');
      const compressedRec = new Uint8Array(prefix.length + midSpaceChar.length + lzBackRef.length + suffix.length);
      compressedRec.set(prefix, 0);
      compressedRec.set(midSpaceChar, prefix.length);
      compressedRec.set(lzBackRef, prefix.length + midSpaceChar.length);
      compressedRec.set(suffix, prefix.length + midSpaceChar.length + lzBackRef.length);

      const palmDocMobi = buildMinimalMobiBytes({
        compression: 2,
        encryptionType: 0,
        textRecords: [compressedRec],
        exthEntries: exth,
      });
      const palmArchive = parseMobiBytes(palmDocMobi);
      expect(palmArchive.chapters.length).assertEqual(1);
      expect(palmArchive.chapters[0].xhtml.includes('ABCD aABCD')).assertTrue();

      // 3. DRM (encryptionType = 2) throws error containing 'DRM'
      const drmMobi = buildMinimalMobiBytes({
        compression: 1,
        encryptionType: 2,
        textRecords: [encodeUtf8Bytes('<p>secret</p>')],
      });
      const drmErr = captureErrorMessage(() => {
        parseMobiBytes(drmMobi);
      });
      expect(drmErr !== null).assertTrue();
      expect((drmErr ?? '').includes('DRM')).assertTrue();

      // 4. HUFF/CDIC (compression = 17480) throws error containing 'HUFF/CDIC'
      const huffMobi = buildMinimalMobiBytes({
        compression: 17480,
        encryptionType: 0,
        textRecords: [encodeUtf8Bytes('<p>huff</p>')],
      });
      const huffErr = captureErrorMessage(() => {
        parseMobiBytes(huffMobi);
      });
      expect(huffErr !== null).assertTrue();
      expect((huffErr ?? '').includes('HUFF/CDIC')).assertTrue();

      // 5. Truncated header throws error cleanly
      const truncErr = captureErrorMessage(() => {
        parseMobiBytes(new Uint8Array([0x00, 0x01, 0x02, 0x03]));
      });
      expect(truncErr !== null).assertTrue();
    });

    it('parseMobiBytes_kf8MultiBodyKindleEmbedAndH1Split_parsesAllChaptersAndImages', 0, () => {
      const kf8Html =
        '<html><head><title>x</title></head><body><h1>版权页</h1><p>版权说明</p></body></html>' +
        '<html><head><title>x</title></head><body><h1>第一章 山野</h1><p><img src="kindle:embed:0001?mime=image/png"/></p><p>正文甲</p></body></html>' +
        '<html><head><title>x</title></head><body><h1>第二章 归途</h1><p>正文乙</p></body></html>';
      const exth: ExthEntry[] = [
        { type: 100, data: encodeUtf8Bytes('KF8 Author') },
        { type: 503, data: encodeUtf8Bytes('KF8 Sample') },
      ];
      const kf8Mobi = buildMinimalMobiBytes({
        compression: 1,
        encryptionType: 0,
        textRecords: [encodeUtf8Bytes(kf8Html)],
        imageRecords: [makeSamplePngBytes()],
        exthEntries: exth,
        coverOffset: 0,
      });
      const archive = parseMobiBytes(kf8Mobi);
      expect(archive.title).assertEqual('KF8 Sample');
      expect(archive.author).assertEqual('KF8 Author');
      expect(archive.chapters.length).assertEqual(3);
      expect(archive.chapters[0].title).assertEqual('版权页');
      expect(archive.chapters[1].title).assertEqual('第一章 山野');
      expect(archive.chapters[2].title).assertEqual('第二章 归途');
      expect(archive.chapters[1].xhtml.includes('../Images/img_0001.png')).assertTrue();
      expect(archive.chapters[2].xhtml.includes('正文乙')).assertTrue();

      // Standalone KF8 skeleton variant: empty <body>\n</body> shells with real content outside
      const skeletonHtml =
        '<?xml version="1.0"?><html><head><title>x</title></head><body>\n</body></html>' +
        '<div><h1>版权页</h1><p>版权说明</p></div>' +
        '<html><head><title>y</title></head><body>\n</body></html>' +
        '<div><h1>第一章 云边</h1><p><img src="kindle:embed:0001?mime=image/png"/></p><p>真实正文甲</p></div>' +
        '<div><h1>第二章 晚风</h1><p>真实正文乙</p></div>';
      const skeletonMobi = buildMinimalMobiBytes({
        compression: 1,
        encryptionType: 0,
        textRecords: [encodeUtf8Bytes(skeletonHtml)],
        imageRecords: [makeSamplePngBytes()],
        exthEntries: exth,
        coverOffset: 0,
      });
      const skArchive = parseMobiBytes(skeletonMobi);
      expect(skArchive.chapters.length).assertEqual(3);
      expect(skArchive.chapters[1].title).assertEqual('第一章 云边');
      expect(skArchive.chapters[1].xhtml.includes('../Images/img_0001.png')).assertTrue();
      expect(skArchive.chapters[1].xhtml.includes('真实正文甲')).assertTrue();
      expect(skArchive.chapters[2].title).assertEqual('第二章 晚风');
      expect(skArchive.chapters[2].xhtml.includes('真实正文乙')).assertTrue();
    });

    it('standardEpubBuilders_chainIntoParseEpubPackage', 0, () => {
      const archive: UnpackedEbookArchive = {
        title: 'Converted Book',
        author: 'Omni Author',
        coverImageFileName: 'img_0001.png',
        chapters: [
          {
            fileName: 'ch_0001.xhtml',
            title: 'Prologue',
            xhtml: '<html><body><h1>Prologue</h1></body></html>',
          },
          {
            fileName: 'ch_0002.xhtml',
            title: 'Epilogue',
            xhtml: '<html><body><h1>Epilogue</h1></body></html>',
          },
        ],
        images: [
          {
            fileName: 'img_0001.png',
            mediaType: 'image/png',
            bytes: makeSamplePngBytes(),
          },
        ],
      };

      const containerXml = buildStandardEpubContainerXml();
      const opfXml = buildStandardEpubContentOpf(archive);
      const ncxXml = buildStandardEpubTocNcx(archive);
      const pkg = parseEpubPackage(containerXml, opfXml, ncxXml);

      expect(pkg.opfPath).assertEqual('OEBPS/content.opf');
      expect(pkg.title).assertEqual('Converted Book');
      expect(pkg.author).assertEqual('Omni Author');
      expect(pkg.spine.length).assertEqual(2);
      expect(pkg.toc.length).assertEqual(2);
      expect(pkg.toc[0].title).assertEqual('Prologue');
      expect(pkg.toc[1].title).assertEqual('Epilogue');
      expect(pkg.coverHref).assertEqual('OEBPS/Images/img_0001.png');
      const coverItem = pkg.manifest.get('cover-image');
      expect(coverItem !== undefined).assertTrue();
      expect(coverItem?.href).assertEqual('OEBPS/Images/img_0001.png');
      expect(coverItem?.mediaType).assertEqual('image/png');
    });

    it('sanitizeHtmlAndFb2Typography_normalizesXhtmlAndPreservesLongChapterTitles', 0, () => {
      // 1. XHTML sanitization
      const dirtyHtml =
        '<p filepos="00123" bgcolor="#fff"><font color="red">A & B &nbsp;C</font><br><img src="../Images/a.jpg" width="0" height="0"></p>' +
        '<p>  &nbsp; </p>' +
        '<hr class="sep">' +
        '<idx:entry>ignored</idx:entry>';
      const sanitized = sanitizeHtmlToXhtmlFragment(dirtyHtml);
      expect(sanitized.includes('A &amp; B &#160;C')).assertTrue();
      expect(sanitized.includes('<br/>')).assertTrue();
      expect(sanitized.includes('<hr class="sep"/>')).assertTrue();
      expect(sanitized.includes('<img src="../Images/a.jpg"/>')).assertTrue();
      expect(sanitized.includes('filepos')).assertFalse();
      expect(sanitized.includes('bgcolor')).assertFalse();
      expect(sanitized.includes('<font')).assertFalse();
      expect(sanitized.includes('<idx:')).assertFalse();

      // 2. FB2 hierarchical titles, empty-line collapse, poem/signature mapping
      const fb2Xml = '<?xml version="1.0" encoding="utf-8"?>' +
        '<FictionBook xmlns:l="http://www.w3.org/1999/xlink">' +
        '<description><title-info><book-title>排版测试集</book-title>' +
        '<author><first-name>测试</first-name><last-name>作者</last-name></author>' +
        '</title-info></description>' +
        '<body><section>' +
        '<title><p>第一章 诗与远方</p></title>' +
        '<epigraph><p>题记内容</p><text-author>——某某</text-author></epigraph>' +
        '<p>第一段正文。</p>' +
        '<empty-line/><empty-line/>' +
        '<subtitle>小节副标题</subtitle>' +
        '<poem><stanza><v>床前明月光</v><v>疑是地上霜</v></stanza></poem>' +
        '<section><title><p>嵌套小节标题</p></title><p>小节正文。</p></section>' +
        '</section></body></FictionBook>';
      const fb2Archive = parseFb2Xml(fb2Xml);
      expect(fb2Archive.chapters.length).assertEqual(1);
      const chXhtml = fb2Archive.chapters[0].xhtml;
      expect(chXhtml.includes('<h1>第一章 诗与远方</h1>')).assertTrue();
      expect(chXhtml.includes('<h2>嵌套小节标题</h2>')).assertTrue();
      expect(chXhtml.includes('<h3>小节副标题</h3>')).assertTrue();
      expect(chXhtml.includes('<hr class="omni-scene-break"/>')).assertTrue();
      expect(chXhtml.includes('<div class="poem">')).assertTrue();
      expect(chXhtml.includes('<p class="verse">床前明月光</p>')).assertTrue();
      expect(chXhtml.includes('<p class="signature" align="right">——某某</p>')).assertTrue();

      // 3. Long MOBI chapter (>24,000 chars) splits safely on </p> and keeps parent heading
      let longBody = '<h1>超长章节标题</h1>';
      for (let idx = 0; idx < 900; idx++) {
        longBody += `<p>这是第${idx}段用于测试超长章节在块级标签边界安全切分的中文测试段落内容。</p>`;
      }
      const exth: ExthEntry[] = [
        { type: 100, data: encodeUtf8Bytes('Tester') },
        { type: 503, data: encodeUtf8Bytes('Long Chapter Book') },
      ];
      const longMobi = buildMinimalMobiBytes({
        compression: 1,
        encryptionType: 0,
        textRecords: [encodeUtf8Bytes(`<html><body>${longBody}</body></html>`)],
        exthEntries: exth,
      });
      const longArchive = parseMobiBytes(longMobi);
      expect(longArchive.chapters.length >= 2).assertTrue();
      expect(longArchive.chapters[0].title).assertEqual('超长章节标题');
      expect(longArchive.chapters[1].title).assertEqual('超长章节标题（续 2）');
    });
  });
}
