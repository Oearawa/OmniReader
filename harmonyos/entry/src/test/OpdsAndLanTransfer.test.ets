import { describe, it, expect } from '@ohos/hypium';
import {
  Book,
  OpdsCatalogConfig,
  computePartialHash,
  expandOpdsSearchTemplate,
  isProtectedFromCacheClear,
  utf8Encode,
} from 'core_model';
import { SingleImportResult } from '../main/ets/reader/LocalTxtImporter';
import {
  buildLanStatusJson,
  parseHttpRequestHead,
  parseLanUploadPayload,
  parseMultipartFileUpload,
  renderLanUploadPageHtml,
} from '../main/ets/transfer/LanTransferHttpCodec';
import {
  OpdsCatalogService,
  OpdsHttpResponse,
  OpdsHttpTransport,
  encodeBase64Utf8,
  parseOpdsFeed,
} from '../main/ets/transfer/OpdsCatalogService';

const SAMPLE_FEED_XML: string =
  '<?xml version="1.0" encoding="UTF-8"?>' +
  '<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dc="http://purl.org/dc/terms/">' +
  '<title>家庭 Calibre 书库</title>' +
  '<link rel="search" type="application/opensearchdescription+xml" href="/opds/search.xml" />' +
  '<link rel="next" type="application/atom+xml" href="books?page=2" />' +
  '<entry>' +
  '<id>nav-1</id><title>最新上架</title><summary><![CDATA[精品书单]]></summary>' +
  '<link rel="subsection" type="application/atom+xml" href="/opds/recent" />' +
  '</entry>' +
  '<entry>' +
  '<id>book-1</id><title>三体 &amp; 黑暗森林</title><author><name>刘慈欣</name></author>' +
  '<summary>地球往事</summary>' +
  '<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="/covers/1.jpg" />' +
  '<link rel="http://opds-spec.org/acquisition/open-access" type="text/plain" href="/dl/santi.txt" title="TXT" />' +
  '</entry>' +
  '</feed>';

const SAMPLE_OPENSEARCH_XML: string =
  '<?xml version="1.0" encoding="UTF-8"?>' +
  '<OpenSearchDescription><Url type="application/atom+xml" template="/opds/search?q={searchTerms}&amp;p={startPage?}" /></OpenSearchDescription>';

class MockOpdsTransport implements OpdsHttpTransport {
  seenAuthHeaders: string[] = [];
  private readonly bookBytes: Uint8Array;

  constructor(bookBytes: Uint8Array) {
    this.bookBytes = bookBytes;
  }

  async getText(url: string, headers: Record<string, string>): Promise<OpdsHttpResponse> {
    this.seenAuthHeaders.push(headers['Authorization'] ?? '');
    if (url === 'http://198.51.100.10:8083/opds/index.xml') {
      return { statusCode: 200, contentType: 'application/atom+xml', bodyText: SAMPLE_FEED_XML, bodyBytes: new Uint8Array(0) };
    }
    if (url === 'http://198.51.100.10:8083/opds/search.xml') {
      return { statusCode: 200, contentType: 'application/opensearchdescription+xml', bodyText: SAMPLE_OPENSEARCH_XML, bodyBytes: new Uint8Array(0) };
    }
    if (url === 'http://198.51.100.10:8083/opds/search?q=%E4%B8%89%E4%BD%93') {
      return { statusCode: 200, contentType: 'application/atom+xml', bodyText: SAMPLE_FEED_XML, bodyBytes: new Uint8Array(0) };
    }
    return { statusCode: 404, contentType: '', bodyText: '', bodyBytes: new Uint8Array(0) };
  }

  async downloadBytes(url: string, headers: Record<string, string>): Promise<OpdsHttpResponse> {
    this.seenAuthHeaders.push(headers['Authorization'] ?? '');
    if (url === 'http://198.51.100.10:8083/dl/santi.txt') {
      return { statusCode: 200, contentType: 'text/plain', bodyText: '', bodyBytes: this.bookBytes };
    }
    return { statusCode: 404, contentType: '', bodyText: '', bodyBytes: new Uint8Array(0) };
  }
}

function buildMultipart(boundary: string, dispHeader: string, payload: Uint8Array): Uint8Array {
  const head = utf8Encode(`--${boundary}\r\n${dispHeader}\r\nContent-Type: application/octet-stream\r\n\r\n`);
  const tail = utf8Encode(`\r\n--${boundary}--\r\n`);
  const out = new Uint8Array(head.length + payload.length + tail.length);
  out.set(head, 0);
  out.set(payload, head.length);
  out.set(tail, head.length + payload.length);
  return out;
}

export default function opdsAndLanTransferTest(): void {
  describe('OpdsAndLanTransferTest', () => {
    it('parses_opds_feed_auth_opensearch_and_deduplicates_downloads', 0, async () => {
      const txtBytes = utf8Encode('第一章 科学边界\n汪淼看着眼前的倒计时。\n');
      const transport = new MockOpdsTransport(txtBytes);
      const service = new OpdsCatalogService(transport);
      const catalog: OpdsCatalogConfig = {
        catalogId: 'cat-1',
        name: 'Calibre',
        baseUrl: 'http://198.51.100.10:8083/opds/index.xml',
        username: 'reader',
        password: 'secret',
        createdAt: 1,
        updatedAt: 1,
      };

      expect(encodeBase64Utf8('reader:secret')).assertEqual('cmVhZGVyOnNlY3JldA==');

      const res = await service.fetchFeed(catalog);
      expect(res.ok).assertTrue();
      expect(res.feed !== null).assertTrue();
      const feed = res.feed!;
      expect(feed.title).assertEqual('家庭 Calibre 书库');
      expect(feed.nextPageUrl).assertEqual('http://198.51.100.10:8083/opds/books?page=2');
      expect(feed.searchTemplateUrl).assertEqual('http://198.51.100.10:8083/opds/search?q={searchTerms}&p={startPage?}');
      expect(feed.entries.length).assertEqual(2);
      expect(feed.entries[0].isNavigation).assertTrue();
      expect(feed.entries[1].title).assertEqual('三体 & 黑暗森林');
      expect(feed.entries[1].author).assertEqual('刘慈欣');

      const searchRes = await service.searchFeed(catalog, feed.searchTemplateUrl!, '三体');
      expect(searchRes.ok).assertTrue();

      const shelf: Book[] = [];
      const mockImport = async (displayName: string, _mime: string, bytes: Uint8Array): Promise<SingleImportResult> => {
        const hash = computePartialHash(bytes);
        return {
          status: 'SUCCESS',
          book: {
            bookId: `local:${hash}`,
            format: 'TXT',
            title: displayName,
            author: '本地 TXT',
            sourceType: 'LOCAL',
            localPath: `/sandbox/books/local_${hash}.txt`,
            fileSize: bytes.length,
            partialHash: hash,
            totalChapters: 1,
            addedAt: 1000,
            lastReadAt: 1000,
            progressRatio: 0,
          },
        };
      };

      const dl1 = await service.downloadAndImportBook(
        catalog,
        feed.entries[1],
        feed.entries[1].acquisitions[0],
        mockImport,
        async (): Promise<Book[]> => shelf.slice(),
        async (b: Book): Promise<void> => {
          shelf.push(b);
        },
      );
      expect(dl1.ok).assertTrue();
      expect(dl1.alreadyOnBookshelf).assertFalse();
      expect(shelf.length).assertEqual(1);

      const dl2 = await service.downloadAndImportBook(
        catalog,
        feed.entries[1],
        feed.entries[1].acquisitions[0],
        mockImport,
        async (): Promise<Book[]> => shelf.slice(),
        async (b: Book): Promise<void> => {
          shelf.push(b);
        },
      );
      expect(dl2.ok).assertTrue();
      expect(dl2.alreadyOnBookshelf).assertTrue();
      expect(shelf.length).assertEqual(1);

      // Malformed XML must not crash
      const broken = parseOpdsFeed('<feed><title>Broken<entry>', 'http://127.0.0.1/opds');
      expect(broken.entries.length).assertEqual(0);
    });

    it('parses_multipart_utf8_binary_and_rejects_traversal_and_bad_ext', 0, () => {
      const boundary = '----OmniHarmonyBoundary';
      const binary = new Uint8Array([0x50, 0x4B, 0x03, 0x04, 0x00, 0xFF, 0x80, 0x0D, 0x0A, 0x7F]);
      const mp = buildMultipart(boundary, 'Content-Disposition: form-data; name="file"; filename="三体全集.epub"', binary);
      const parsed = parseMultipartFileUpload(mp, boundary);
      expect(parsed.ok).assertTrue();
      expect(parsed.file !== null).assertTrue();
      expect(parsed.file!.safeFileName).assertEqual('三体全集.epub');
      expect(parsed.file!.format).assertEqual('EPUB');
      expect(parsed.file!.bytes.length).assertEqual(binary.length);
      for (let i = 0; i < binary.length; i++) {
        expect(parsed.file!.bytes[i]).assertEqual(binary[i]);
      }

      // RFC 5987 UTF-8 filename*
      const mpStar = buildMultipart(
        boundary,
        "Content-Disposition: form-data; name=\"file\"; filename*=UTF-8''%E9%BE%99%E6%97%8F.pdf",
        utf8Encode('%PDF-1.4\n'),
      );
      const parsedStar = parseMultipartFileUpload(mpStar, boundary);
      expect(parsedStar.ok).assertTrue();
      expect(parsedStar.file!.safeFileName).assertEqual('龙族.pdf');

      // Direct X-File-Name upload & path traversal block
      const okHead = parseHttpRequestHead(
        'POST /api/upload HTTP/1.1\r\nHost: 127.0.0.1:8088\r\nX-File-Name: %E6%B5%8B%E8%AF%95.txt\r\nContent-Length: 5',
      );
      expect(okHead !== null).assertTrue();
      const okDirect = parseLanUploadPayload(okHead!, utf8Encode('hello'));
      expect(okDirect.ok).assertTrue();
      expect(okDirect.file!.safeFileName).assertEqual('测试.txt');

      const evilMp = buildMultipart(boundary, 'Content-Disposition: form-data; name="file"; filename="../../etc/passwd.epub"', binary);
      expect(parseMultipartFileUpload(evilMp, boundary).ok).assertFalse();

      const badExtMp = buildMultipart(boundary, 'Content-Disposition: form-data; name="file"; filename="bad.exe"', binary);
      expect(parseMultipartFileUpload(badExtMp, boundary).ok).assertFalse();

      const statusJson = buildLanStatusJson(true, 'http://198.51.100.5:8088', []);
      expect(statusJson.indexOf('"running":true') >= 0).assertTrue();
      expect(renderLanUploadPageHtml('http://198.51.100.5:8088').indexOf('OmniReader Wi-Fi 传书') >= 0).assertTrue();
    });

    it('auditHardening_opdsSearchTemplate_truncatedMultipart_andCachePathTraversal', 0, () => {
      // 1. Stripping leading optional query param must keep '?' before remaining params
      const expanded = expandOpdsSearchTemplate(
        'https://calibre.test/opds?lang={language?}&q={searchTerms}',
        '三体',
      );
      expect(expanded.indexOf('?q=') >= 0).assertTrue();
      expect(expanded.indexOf('/opds&q=') >= 0).assertFalse();

      // 2. Truncated multipart missing closing boundary must be rejected
      const boundary = 'TruncatedBoundary';
      const truncated = utf8Encode(
        `--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="a.txt"\r\n\r\npartial data`,
      );
      expect(parseMultipartFileUpload(truncated, boundary).ok).assertFalse();

      // 3. Cache clear protection must block '..' traversal
      expect(isProtectedFromCacheClear('cache/../books/secret.epub')).assertTrue();
      expect(isProtectedFromCacheClear('online_cache/ch_1.txt')).assertFalse();
    });
  });
}
