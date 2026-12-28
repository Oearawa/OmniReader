import { http } from '@kit.NetworkKit';
import {
  Book,
  OpdsAcquisitionFormat,
  OpdsAcquisitionLink,
  OpdsCatalogConfig,
  OpdsEntry,
  OpdsFeed,
  classifyOpdsLink,
  expandOpdsSearchTemplate,
  resolveOpdsUrl,
  sanitizeTransferFilename,
  utf8Encode,
} from 'core_model';
import { SingleImportResult } from '../reader/LocalTxtImporter';

export const OPDS_MAX_DOWNLOAD_BYTES: number = 200 * 1024 * 1024;

export interface OpdsHttpResponse {
  statusCode: number;
  contentType: string;
  bodyText: string;
  bodyBytes: Uint8Array;
}

export interface OpdsHttpTransport {
  getText(url: string, headers: Record<string, string>): Promise<OpdsHttpResponse>;
  downloadBytes(url: string, headers: Record<string, string>): Promise<OpdsHttpResponse>;
}

const B64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export function encodeBase64Utf8(input: string): string {
  const bytes = utf8Encode(input);
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i++];
    const has1 = i < bytes.length;
    const b1 = has1 ? bytes[i++] : 0;
    const has2 = i < bytes.length;
    const b2 = has2 ? bytes[i++] : 0;
    const trip = (b0 << 16) | (b1 << 8) | b2;
    out += B64_CHARS.charAt((trip >> 18) & 63);
    out += B64_CHARS.charAt((trip >> 12) & 63);
    out += has1 ? B64_CHARS.charAt((trip >> 6) & 63) : '=';
    out += has2 ? B64_CHARS.charAt(trip & 63) : '=';
  }
  return out;
}

export class HarmonyOpdsHttpTransport implements OpdsHttpTransport {
  async getText(url: string, headers: Record<string, string>): Promise<OpdsHttpResponse> {
    const client = http.createHttp();
    try {
      const reqHeaders: Record<string, string> = {
        'Accept': 'application/atom+xml, application/xml, text/xml, */*',
        'User-Agent': 'OmniReader-OPDS/1.2',
      };
      const keys = Object.keys(headers);
      for (let i = 0; i < keys.length; i++) {
        reqHeaders[keys[i]] = headers[keys[i]];
      }
      const resp = await client.request(url, {
        method: http.RequestMethod.GET,
        header: reqHeaders,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 30000,
      });
      const text = typeof resp.result === 'string' ? resp.result : '';
      return {
        statusCode: resp.responseCode,
        contentType: '',
        bodyText: text,
        bodyBytes: utf8Encode(text),
      };
    } finally {
      client.destroy();
    }
  }

  async downloadBytes(url: string, headers: Record<string, string>): Promise<OpdsHttpResponse> {
    const client = http.createHttp();
    try {
      const reqHeaders: Record<string, string> = {
        'Accept': '*/*',
        'User-Agent': 'OmniReader-OPDS/1.2',
      };
      const keys = Object.keys(headers);
      for (let i = 0; i < keys.length; i++) {
        reqHeaders[keys[i]] = headers[keys[i]];
      }
      const resp = await client.request(url, {
        method: http.RequestMethod.GET,
        header: reqHeaders,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 15000,
        readTimeout: 60000,
        maxLimit: 100 * 1024 * 1024,
      });
      let bytes = new Uint8Array(0);
      if (resp.result instanceof ArrayBuffer) {
        bytes = new Uint8Array(resp.result);
      } else if (typeof resp.result === 'string') {
        bytes = utf8Encode(resp.result);
      }
      return {
        statusCode: resp.responseCode,
        contentType: '',
        bodyText: '',
        bodyBytes: bytes,
      };
    } finally {
      client.destroy();
    }
  }
}

export interface ParsedOpdsFeedMeta {
  feed: OpdsFeed;
  openSearchDescriptorUrl: string | null;
}

function decodeXmlEntities(input: string): string {
  if (input.indexOf('&') < 0) {
    return input;
  }
  let out = '';
  let i = 0;
  while (i < input.length) {
    if (input.charAt(i) === '&') {
      const semi = input.indexOf(';', i + 1);
      if (semi > i + 1 && semi - i <= 12) {
        const ent = input.slice(i + 1, semi);
        let decoded: string | null = null;
        if (ent === 'amp') decoded = '&';
        else if (ent === 'lt') decoded = '<';
        else if (ent === 'gt') decoded = '>';
        else if (ent === 'quot') decoded = '"';
        else if (ent === 'apos') decoded = "'";
        else if (ent === 'nbsp') decoded = ' ';
        else if (ent.startsWith('#x') || ent.startsWith('#X')) {
          const cp = Number.parseInt(ent.slice(2), 16);
          if (!Number.isNaN(cp) && cp >= 0 && cp <= 0x10FFFF) {
            decoded = String.fromCodePoint(cp);
          }
        } else if (ent.startsWith('#')) {
          const cp = Number.parseInt(ent.slice(1), 10);
          if (!Number.isNaN(cp) && cp >= 0 && cp <= 0x10FFFF) {
            decoded = String.fromCodePoint(cp);
          }
        }
        if (decoded !== null) {
          out += decoded;
          i = semi + 1;
          continue;
        }
      }
    }
    out += input.charAt(i);
    i++;
  }
  return out;
}

function parseXmlAttributes(attrText: string): Record<string, string> {
  const out: Record<string, string> = {};
  const attrRe = /([a-zA-Z0-9_:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
  let m: RegExpExecArray | null = attrRe.exec(attrText);
  while (m !== null) {
    const key = m[1].toLowerCase();
    const val = m[2] !== undefined ? m[2] : (m[3] ?? '');
    out[key] = val;
    m = attrRe.exec(attrText);
  }
  return out;
}

function extractTagText(xml: string, localName: string): string {
  const re = new RegExp(
    `<(?:[a-zA-Z0-9_-]+:)?${localName}\\b(?:[^>"']|"[^"]*"|'[^']*')*(?<!/)>([\\s\\S]*?)<\\/(?:[a-zA-Z0-9_-]+:)?${localName}>`,
    'i',
  );
  const m = re.exec(xml);
  if (m === null) {
    return '';
  }
  const unwrapped = m[1].replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1');
  return decodeXmlEntities(unwrapped).trim();
}

function extractAuthorNames(entryBlock: string): string[] {
  const re = /<(?:[a-zA-Z0-9_-]+:)?author\b[^>]*>([\s\S]*?)<\/(?:[a-zA-Z0-9_-]+:)?author>/gi;
  const names: string[] = [];
  let m: RegExpExecArray | null = re.exec(entryBlock);
  while (m !== null) {
    const name = extractTagText(m[1], 'name');
    if (name.length > 0) {
      names.push(name);
    }
    m = re.exec(entryBlock);
  }
  if (names.length === 0) {
    const creator = extractTagText(entryBlock, 'creator');
    if (creator.length > 0) {
      names.push(creator);
    }
  }
  return names;
}

function mimeForFormat(fmt: OpdsAcquisitionFormat): string {
  if (fmt === 'epub') return 'application/epub+zip';
  if (fmt === 'pdf') return 'application/pdf';
  return 'text/plain';
}

export function parseOpdsFeedWithMeta(rawXml: string, feedUrl: string): ParsedOpdsFeedMeta {
  const cleaned = rawXml.replace(/<!--[\s\S]*?-->/g, '');
  const entryRe = /<(?:[a-zA-Z0-9_-]+:)?entry\b[^>]*>([\s\S]*?)<\/(?:[a-zA-Z0-9_-]+:)?entry>/gi;
  const entryBlocks: string[] = [];
  let firstEntryStart = cleaned.length;
  let em: RegExpExecArray | null = entryRe.exec(cleaned);
  while (em !== null) {
    if (entryBlocks.length === 0) {
      firstEntryStart = em.index;
    }
    entryBlocks.push(em[1]);
    em = entryRe.exec(cleaned);
  }

  const feedHeader = cleaned.slice(0, firstEntryStart);
  const feedTitle = extractTagText(feedHeader, 'title') || 'OPDS 书库';
  let nextPageUrl: string | null = null;
  let searchTemplateUrl: string | null = null;
  let openSearchDescriptorUrl: string | null = null;

  const linkRe = /<(?:[a-zA-Z0-9_-]+:)?link\b([^>]*?)\/?>/gi;
  let lm: RegExpExecArray | null = linkRe.exec(feedHeader);
  while (lm !== null) {
    const attrs = parseXmlAttributes(lm[1]);
    const hrefRaw = decodeXmlEntities(attrs['href'] ?? '');
    const rel = attrs['rel'] ?? '';
    const type = attrs['type'] ?? '';
    const resolved = resolveOpdsUrl(feedUrl, hrefRaw);
    if (resolved.length > 0) {
      const cls = classifyOpdsLink(rel, type, resolved);
      if (cls.kind === 'next' && nextPageUrl === null) {
        nextPageUrl = resolved;
      } else if (cls.kind === 'search') {
        if (hrefRaw.indexOf('{searchTerms') >= 0) {
          searchTemplateUrl = resolved;
        } else if (type.toLowerCase().indexOf('opensearchdescription') >= 0) {
          openSearchDescriptorUrl = resolved;
        } else if (searchTemplateUrl === null) {
          searchTemplateUrl = resolved;
        }
      }
    }
    lm = linkRe.exec(feedHeader);
  }

  const entries: OpdsEntry[] = [];
  for (let idx = 0; idx < entryBlocks.length; idx++) {
    const block = entryBlocks[idx];
    const id = extractTagText(block, 'id') || `${feedUrl}#entry-${idx}`;
    const title = extractTagText(block, 'title') || '未命名条目';
    const author = extractAuthorNames(block).join('、');
    const rawSummary = extractTagText(block, 'summary') || extractTagText(block, 'content');
    const summary = rawSummary.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 400);
    const language = extractTagText(block, 'language') || null;

    let coverUrl: string | null = null;
    let thumbnailUrl: string | null = null;
    let navUrl: string | null = null;
    const acquisitions: OpdsAcquisitionLink[] = [];
    const seenAcq = new Set<string>();

    const entryLinkRe = /<(?:[a-zA-Z0-9_-]+:)?link\b([^>]*?)\/?>/gi;
    let elm: RegExpExecArray | null = entryLinkRe.exec(block);
    while (elm !== null) {
      const attrs = parseXmlAttributes(elm[1]);
      const hrefRaw = decodeXmlEntities(attrs['href'] ?? '');
      const rel = attrs['rel'] ?? '';
      const type = attrs['type'] ?? '';
      const linkTitle = decodeXmlEntities(attrs['title'] ?? '').trim();
      const resolved = resolveOpdsUrl(feedUrl, hrefRaw);
      if (resolved.length > 0) {
        const cls = classifyOpdsLink(rel, type, resolved);
        if (cls.kind === 'acquisition' && cls.format !== null) {
          const dedupKey = `${cls.format}::${resolved}`;
          if (!seenAcq.has(dedupKey)) {
            seenAcq.add(dedupKey);
            acquisitions.push({
              href: resolved,
              mimeType: type.length > 0 ? type : mimeForFormat(cls.format),
              format: cls.format,
              title: linkTitle.length > 0 ? linkTitle : null,
            });
          }
        } else if (cls.kind === 'image') {
          if (rel.toLowerCase().indexOf('thumbnail') >= 0) {
            if (thumbnailUrl === null) thumbnailUrl = resolved;
          } else if (coverUrl === null) {
            coverUrl = resolved;
          }
        } else if (cls.kind === 'navigation') {
          if (navUrl === null) navUrl = resolved;
        }
      }
      elm = entryLinkRe.exec(block);
    }

    const isNavigation = acquisitions.length === 0 && navUrl !== null;
    if (isNavigation || acquisitions.length > 0) {
      entries.push({
        id,
        title,
        author,
        summary,
        coverUrl: thumbnailUrl ?? coverUrl,
        navigationUrl: isNavigation ? navUrl : null,
        language,
        isNavigation,
        acquisitions,
      });
    }
  }

  return {
    feed: {
      title: feedTitle,
      feedUrl,
      nextPageUrl,
      searchTemplateUrl,
      entries,
    },
    openSearchDescriptorUrl,
  };
}

export function parseOpdsFeed(rawXml: string, feedUrl: string): OpdsFeed {
  return parseOpdsFeedWithMeta(rawXml, feedUrl).feed;
}

export function parseOpenSearchTemplate(rawXml: string, descriptorUrl: string): string | null {
  const cleaned = rawXml.replace(/<!--[\s\S]*?-->/g, '');
  const urlRe = /<(?:[a-zA-Z0-9_-]+:)?Url\b([^>]*?)\/?>/gi;
  let fallback: string | null = null;
  let m: RegExpExecArray | null = urlRe.exec(cleaned);
  while (m !== null) {
    const attrs = parseXmlAttributes(m[1]);
    const tpl = decodeXmlEntities(attrs['template'] ?? '').trim();
    const type = (attrs['type'] ?? '').toLowerCase();
    if (tpl.length > 0) {
      const resolved = resolveOpdsUrl(descriptorUrl, tpl);
      if (type.indexOf('atom+xml') >= 0) {
        return resolved;
      }
      if (fallback === null) {
        fallback = resolved;
      }
    }
    m = urlRe.exec(cleaned);
  }
  return fallback;
}

export interface OpdsFeedLoadOutcome {
  ok: boolean;
  feed: OpdsFeed | null;
  errorMessage: string;
}

export interface OpdsDownloadImportOutcome {
  ok: boolean;
  book: Book | null;
  alreadyOnBookshelf: boolean;
  errorMessage: string;
}

export class OpdsCatalogService {
  private readonly transport: OpdsHttpTransport;

  constructor(transport?: OpdsHttpTransport) {
    this.transport = transport ?? new HarmonyOpdsHttpTransport();
  }

  buildAuthHeaders(catalog: OpdsCatalogConfig): Record<string, string> {
    const user = (catalog.username ?? '').trim();
    if (user.length === 0) {
      return {};
    }
    const pass = catalog.password ?? '';
    return {
      'Authorization': `Basic ${encodeBase64Utf8(`${user}:${pass}`)}`,
    };
  }

  async fetchFeed(catalog: OpdsCatalogConfig, targetUrl?: string): Promise<OpdsFeedLoadOutcome> {
    const url = (targetUrl ?? catalog.baseUrl).trim();
    const headers = this.buildAuthHeaders(catalog);
    let resp: OpdsHttpResponse;
    try {
      resp = await this.transport.getText(url, headers);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return { ok: false, feed: null, errorMessage: `无法连接 OPDS 书库：${msg}` };
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      const hint = resp.statusCode === 401 || resp.statusCode === 403 ? '（请检查账号密码）' : '';
      return { ok: false, feed: null, errorMessage: `书库返回 HTTP ${resp.statusCode}${hint}` };
    }
    const parsed = parseOpdsFeedWithMeta(resp.bodyText, url);
    let resolvedSearch = parsed.feed.searchTemplateUrl ?? null;
    if (resolvedSearch === null && parsed.openSearchDescriptorUrl !== null) {
      try {
        const descResp = await this.transport.getText(parsed.openSearchDescriptorUrl, headers);
        if (descResp.statusCode >= 200 && descResp.statusCode < 300) {
          resolvedSearch = parseOpenSearchTemplate(descResp.bodyText, parsed.openSearchDescriptorUrl);
        }
      } catch (_err) {
        // Ignore optional OpenSearch descriptor errors
      }
    }
    const finalFeed: OpdsFeed = {
      title: parsed.feed.title,
      feedUrl: parsed.feed.feedUrl,
      nextPageUrl: parsed.feed.nextPageUrl,
      searchTemplateUrl: resolvedSearch,
      entries: parsed.feed.entries,
    };
    return { ok: true, feed: finalFeed, errorMessage: '' };
  }

  async searchFeed(
    catalog: OpdsCatalogConfig,
    searchTemplateUrl: string,
    query: string,
  ): Promise<OpdsFeedLoadOutcome> {
    const url = expandOpdsSearchTemplate(searchTemplateUrl, query);
    if (url.length === 0) {
      return { ok: false, feed: null, errorMessage: '该书库未提供有效搜索模板' };
    }
    return this.fetchFeed(catalog, url);
  }

  async downloadAndImportBook(
    catalog: OpdsCatalogConfig,
    entry: OpdsEntry,
    link: OpdsAcquisitionLink,
    importBytes: (displayName: string, mimeType: string, bytes: Uint8Array) => Promise<SingleImportResult>,
    existingBooksProvider: () => Promise<Book[]>,
    upsertBook: (book: Book, isManagedCopy: boolean) => Promise<void>,
  ): Promise<OpdsDownloadImportOutcome> {
    const headers = this.buildAuthHeaders(catalog);
    let resp: OpdsHttpResponse;
    try {
      resp = await this.transport.downloadBytes(link.href, headers);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return { ok: false, book: null, alreadyOnBookshelf: false, errorMessage: `下载失败：${msg}` };
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300 || resp.bodyBytes.length === 0) {
      return {
        ok: false,
        book: null,
        alreadyOnBookshelf: false,
        errorMessage: `下载失败：HTTP ${resp.statusCode}`,
      };
    }
    if (resp.bodyBytes.length > OPDS_MAX_DOWNLOAD_BYTES) {
      return {
        ok: false,
        book: null,
        alreadyOnBookshelf: false,
        errorMessage: '书籍体积超过 200MB 上限',
      };
    }
    const ext = link.format || 'epub';
    const rawName = `${entry.title.trim().length > 0 ? entry.title.trim() : 'opds_book'}.${ext}`;
    const sanitized = sanitizeTransferFilename(rawName);
    const safeName = sanitized.valid ? sanitized.safeName : `opds_book_${Date.now()}.${ext}`;

    const importRes = await importBytes(safeName, link.mimeType, resp.bodyBytes);
    if (importRes.status !== 'SUCCESS') {
      return {
        ok: false,
        book: null,
        alreadyOnBookshelf: false,
        errorMessage: importRes.reason,
      };
    }
    const imported = importRes.book;
    const existingList = await existingBooksProvider();
    for (let i = 0; i < existingList.length; i++) {
      const ex = existingList[i];
      const sameHash = (ex.partialHash ?? '').length > 0 && ex.partialHash === imported.partialHash;
      if (ex.bookId === imported.bookId || sameHash) {
        return {
          ok: true,
          book: ex,
          alreadyOnBookshelf: true,
          errorMessage: '',
        };
      }
    }
    const finalAuthor = (imported.author.trim().length === 0 || imported.author.startsWith('本地')) && entry.author.trim().length > 0
      ? entry.author.trim()
      : imported.author;
    const finalBook: Book = {
      bookId: imported.bookId,
      format: imported.format,
      title: imported.title.trim().length > 0 ? imported.title : entry.title,
      author: finalAuthor,
      coverUri: imported.coverUri,
      sourceType: imported.sourceType,
      localPath: imported.localPath,
      fileSize: imported.fileSize,
      partialHash: imported.partialHash,
      charset: imported.charset,
      totalChapters: imported.totalChapters,
      addedAt: imported.addedAt,
      lastReadAt: imported.lastReadAt,
      progressRatio: imported.progressRatio,
      currentLocator: imported.currentLocator,
    };
    await upsertBook(finalBook, true);
    return {
      ok: true,
      book: finalBook,
      alreadyOnBookshelf: false,
      errorMessage: '',
    };
  }
}
