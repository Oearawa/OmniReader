import { http } from '@kit.NetworkKit';
import { BookBookmarkRecord, HighlightNoteRecord } from 'core_model';

export interface LookupDefinition {
  partOfSpeech: string;
  meaning: string;
}

export interface LookupResult {
  rawQuery: string;
  normalizedQuery: string;
  source: 'offline' | 'online';
  summary: string;
  definitions: LookupDefinition[];
  externalUrl: string;
}

export interface LookupHttpTransport {
  fetchDefinition(normalizedQuery: string): Promise<LookupResult | null>;
}

export interface BookNotesExportItem {
  bookId: string;
  bookTitle: string;
  bookAuthor: string;
  bookmarks: BookBookmarkRecord[];
  highlights: HighlightNoteRecord[];
}

export function normalizeLookupQuery(rawText: string): string {
  const collapsed = rawText.replace(/\s+/g, ' ').trim();
  const stripped = collapsed
    .replace(/^[\s\u3000.,;:!?'"“”‘’()（）【】\[\]{}<>《》、。，；：！？…—\-]+/, '')
    .replace(/[\s\u3000.,;:!?'"“”‘’()（）【】\[\]{}<>《》、。，；：！？…—\-]+$/, '')
    .trim();
  return stripped.length > 64 ? stripped.slice(0, 64) : stripped;
}

interface DictApiDefItem {
  definition?: string;
}

interface DictApiMeaningItem {
  partOfSpeech?: string;
  definitions?: DictApiDefItem[];
}

interface DictApiEntry {
  phonetic?: string;
  meanings?: DictApiMeaningItem[];
}

interface WikiMobileUrls {
  page?: string;
}

interface WikiContentUrls {
  mobile?: WikiMobileUrls;
}

interface WikiSummaryPayload {
  type?: string;
  extract?: string;
  description?: string;
  content_urls?: WikiContentUrls;
}

export function parseEnglishDictionaryApiJson(
  jsonBody: string,
  normalizedQuery: string,
  externalUrl: string,
): LookupResult | null {
  if (jsonBody.trim().length === 0) return null;
  try {
    const parsedObj: Object = JSON.parse(jsonBody) as Object;
    if (!Array.isArray(parsedObj)) return null;
    const entries = parsedObj as DictApiEntry[];
    if (entries.length === 0) return null;
    const entry = entries[0];
    const phonetic = typeof entry.phonetic === 'string' ? entry.phonetic.trim() : '';
    const meanings = entry.meanings;
    if (!Array.isArray(meanings)) return null;
    const defs: LookupDefinition[] = [];
    for (let i = 0; i < meanings.length && defs.length < 4; i++) {
      const m = meanings[i];
      const pos = typeof m.partOfSpeech === 'string' ? m.partOfSpeech.trim() : '';
      const defList = m.definitions;
      if (!Array.isArray(defList)) continue;
      for (let j = 0; j < defList.length && defs.length < 4; j++) {
        const d = defList[j];
        const meaningText = typeof d.definition === 'string' ? d.definition.trim() : '';
        if (meaningText.length > 0) {
          const posTag = phonetic.length > 0 && defs.length === 0 ? `${pos} ${phonetic}`.trim() : pos;
          defs.push({
            partOfSpeech: posTag.length > 0 ? posTag : '释义',
            meaning: meaningText,
          });
        }
      }
    }
    if (defs.length === 0) return null;
    const summaryParts: string[] = [];
    for (let i = 0; i < defs.length; i++) {
      summaryParts.push(`${defs[i].partOfSpeech} ${defs[i].meaning}`.trim());
    }
    return {
      rawQuery: normalizedQuery,
      normalizedQuery,
      source: 'online',
      summary: summaryParts.join('；'),
      definitions: defs,
      externalUrl,
    };
  } catch {
    return null;
  }
}

export function parseZhWikipediaSummaryJson(
  jsonBody: string,
  normalizedQuery: string,
  externalUrl: string,
): LookupResult | null {
  if (jsonBody.trim().length === 0) return null;
  try {
    const payload = JSON.parse(jsonBody) as WikiSummaryPayload;
    const typeStr = typeof payload.type === 'string' ? payload.type.toLowerCase() : '';
    if (typeStr.includes('not_found')) return null;
    const extract = typeof payload.extract === 'string' ? payload.extract.trim() : '';
    if (extract.length === 0) return null;
    const desc = typeof payload.description === 'string' ? payload.description.trim() : '';
    const mobilePage = payload.content_urls?.mobile?.page;
    const pageUrl = typeof mobilePage === 'string' && mobilePage.startsWith('http') ? mobilePage : externalUrl;
    const clipped = extract.length > 260 ? `${extract.slice(0, 260)}…` : extract;
    const defs: LookupDefinition[] = [];
    if (desc.length > 0) {
      defs.push({ partOfSpeech: '简介', meaning: desc });
    }
    defs.push({ partOfSpeech: '百科', meaning: clipped });
    return {
      rawQuery: normalizedQuery,
      normalizedQuery,
      source: 'online',
      summary: clipped,
      definitions: defs,
      externalUrl: pageUrl,
    };
  } catch {
    return null;
  }
}

export class ConfigurableOnlineLookupTransport implements LookupHttpTransport {
  private readonly dictEndpointTemplate: string;
  private readonly wikiEndpointTemplate: string;
  private readonly timeoutMs: number;

  constructor(
    dictEndpointTemplate: string = '',
    wikiEndpointTemplate: string = '',
    timeoutMs: number = 4000,
  ) {
    this.dictEndpointTemplate = dictEndpointTemplate;
    this.wikiEndpointTemplate = wikiEndpointTemplate;
    this.timeoutMs = timeoutMs;
  }

  async fetchDefinition(normalizedQuery: string): Promise<LookupResult | null> {
    if (normalizedQuery.trim().length === 0 || normalizedQuery.length > 36) return null;
    const isPureEnglish = /^[A-Za-z'-]+$/.test(normalizedQuery);
    if (isPureEnglish && this.dictEndpointTemplate.trim().length > 0) {
      const targetUrl = this.dictEndpointTemplate.replace('{query}', normalizedQuery.toLowerCase());
      const dictJson = await this.httpGet(targetUrl);
      if (dictJson !== null) {
        const parsed = parseEnglishDictionaryApiJson(dictJson, normalizedQuery, '');
        if (parsed !== null) return parsed;
      }
    }
    if (this.wikiEndpointTemplate.trim().length > 0) {
      const wikiTerm = encodeURIComponent(normalizedQuery.replace(/ /g, '_'));
      const targetUrl = this.wikiEndpointTemplate.replace('{query}', wikiTerm);
      const wikiJson = await this.httpGet(targetUrl);
      if (wikiJson !== null) {
        const parsed = parseZhWikipediaSummaryJson(wikiJson, normalizedQuery, '');
        if (parsed !== null) return parsed;
      }
    }
    return null;
  }

  private async httpGet(url: string): Promise<string | null> {
    const req = http.createHttp();
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: this.timeoutMs,
        readTimeout: this.timeoutMs,
        header: {
          'Accept': 'application/json',
          'User-Agent': 'OmniReader/1.0',
        },
      });
      if (resp.responseCode >= 200 && resp.responseCode < 300 && typeof resp.result === 'string') {
        return resp.result;
      }
      return null;
    } catch {
      return null;
    } finally {
      req.destroy();
    }
  }
}

const OFFLINE_DICT: Record<string, LookupDefinition[]> = {
  'algorithm': [{ partOfSpeech: 'n.', meaning: '算法；计算程序' }],
  'resilient': [{ partOfSpeech: 'adj.', meaning: '有弹性的；能迅速恢复的；适应力强的' }],
  'serendipity': [{ partOfSpeech: 'n.', meaning: '意外发现珍奇事物的本领；机缘凑巧' }],
  'ephemeral': [{ partOfSpeech: 'adj.', meaning: '短暂的；朝生暮死的' }],
  'paradigm': [{ partOfSpeech: 'n.', meaning: '范式；典范；词形变化表' }],
  'latency': [{ partOfSpeech: 'n.', meaning: '延迟；潜伏期' }],
  'concurrency': [{ partOfSpeech: 'n.', meaning: '并发；同时发生' }],
  'typography': [{ partOfSpeech: 'n.', meaning: '版式设计；活版印刷术' }],
  'ubiquitous': [{ partOfSpeech: 'adj.', meaning: '无处不在的；普遍存在的' }],
  'ambivalent': [{ partOfSpeech: 'adj.', meaning: '矛盾心理的；举棋不定的' }],
  'nostalgia': [{ partOfSpeech: 'n.', meaning: '怀旧；乡愁' }],
  'solitude': [{ partOfSpeech: 'n.', meaning: '独处；寂静；偏僻' }],
  'metaphor': [{ partOfSpeech: 'n.', meaning: '隐喻；暗喻' }],
  'allegory': [{ partOfSpeech: 'n.', meaning: '寓言；讽喻' }],
  'eloquent': [{ partOfSpeech: 'adj.', meaning: '雄辩的；有说服力的；传神的' }],
  'melancholy': [{ partOfSpeech: 'n./adj.', meaning: '忧郁；悲哀的' }],
  'labyrinth': [{ partOfSpeech: 'n.', meaning: '迷宫；错综复杂的事物' }],
  'chronicle': [{ partOfSpeech: 'n./v.', meaning: '编年史；记录' }],
  '画蛇添足': [{ partOfSpeech: '成语', meaning: '比喻做了多余的事，非但无益，反而不合适。' }],
  '惊蛰': [{ partOfSpeech: '节气', meaning: '二十四节气之第三节气，春雷始鸣，万物复苏。' }],
  '春雷': [{ partOfSpeech: '名词', meaning: '春天响起的雷声，常象征生机与转折。' }],
  '龙族': [{ partOfSpeech: '专名', meaning: '神话或幻想文学中龙之族群的统称。' }],
  '沧海桑田': [{ partOfSpeech: '成语', meaning: '比喻世事变化很大，大海变成农田，农田变成大海。' }],
  '潜移默化': [{ partOfSpeech: '成语', meaning: '指人的思想或性格不知不觉受到感染、影响而发生变化。' }],
  '不期而遇': [{ partOfSpeech: '成语', meaning: '没有约定而意外地相遇。' }],
  '寥若晨星': [{ partOfSpeech: '成语', meaning: '稀少得好像早晨的星星，形容数量极少。' }],
  '蔚为大观': [{ partOfSpeech: '成语', meaning: '形容事物美好繁多，给人一种盛大的印象。' }],
  '曲径通幽': [{ partOfSpeech: '成语', meaning: '弯曲的小路通向幽深静谧的去处。' }],
  '浮生若梦': [{ partOfSpeech: '成语', meaning: '把人生当作短暂虚幻的梦境。' }],
  '醍醐灌顶': [{ partOfSpeech: '成语', meaning: '比喻听了高明的意见使人受到很大启发，彻底醒悟。' }],
};

function detectScriptCategory(text: string): string {
  const hasCjk = /[\u4E00-\u9FFF]/.test(text);
  const hasAscii = /[A-Za-z]/.test(text);
  if (hasCjk && hasAscii) return '中英混排';
  if (hasCjk && text.length === 4) return '汉语词组/成语';
  if (hasCjk) return '汉语词条';
  if (hasAscii) return '英文词条';
  return '符号/数字';
}

export class ReaderLookupService {
  private readonly onlineTransport: LookupHttpTransport | null;
  private readonly maxCacheEntries: number;
  private readonly lruCache: Map<string, LookupResult> = new Map<string, LookupResult>();

  constructor(onlineTransport: LookupHttpTransport | null = null, maxCacheEntries: number = 100) {
    this.onlineTransport = onlineTransport;
    this.maxCacheEntries = Math.max(1, maxCacheEntries);
  }

  private readCache(key: string): LookupResult | undefined {
    const hit = this.lruCache.get(key);
    if (hit !== undefined) {
      this.lruCache.delete(key);
      this.lruCache.set(key, hit);
    }
    return hit;
  }

  private writeCache(key: string, val: LookupResult): void {
    if (this.lruCache.has(key)) {
      this.lruCache.delete(key);
    } else if (this.lruCache.size >= this.maxCacheEntries) {
      const keys: string[] = Array.from(this.lruCache.keys());
      if (keys.length > 0) {
        this.lruCache.delete(keys[0]);
      }
    }
    this.lruCache.set(key, val);
  }

  async lookup(rawText: string, preferOnline: boolean = false): Promise<LookupResult> {
    const norm = normalizeLookupQuery(rawText);
    const externalUrl = `https://www.bing.com/dict/search?q=${encodeURIComponent(norm)}`;
    if (norm.length === 0) {
      return {
        rawQuery: rawText,
        normalizedQuery: '',
        source: 'offline',
        summary: '未检测到有效词条',
        definitions: [],
        externalUrl,
      };
    }
    const cacheKey = `${preferOnline ? 'on' : 'off'}:${norm.toLowerCase()}`;
    const cached = this.readCache(cacheKey);
    if (cached !== undefined) {
      return {
        rawQuery: rawText,
        normalizedQuery: cached.normalizedQuery,
        source: cached.source,
        summary: cached.summary,
        definitions: cached.definitions,
        externalUrl: cached.externalUrl,
      };
    }
    if (preferOnline && this.onlineTransport !== null) {
      try {
        const online = await this.onlineTransport.fetchDefinition(norm);
        if (online !== null) {
          const resolvedUrl = online.externalUrl.trim().length > 0 ? online.externalUrl : externalUrl;
          const res: LookupResult = {
            rawQuery: rawText,
            normalizedQuery: norm,
            source: online.source,
            summary: online.summary,
            definitions: online.definitions,
            externalUrl: resolvedUrl,
          };
          this.writeCache(cacheKey, res);
          return res;
        }
      } catch {
        // Fallback to offline
      }
    }
    const dictHit = OFFLINE_DICT[norm.toLowerCase()] ?? OFFLINE_DICT[norm];
    if (dictHit !== undefined) {
      const summaryParts: string[] = [];
      for (let i = 0; i < dictHit.length; i++) {
        summaryParts.push(`${dictHit[i].partOfSpeech} ${dictHit[i].meaning}`.trim());
      }
      const res: LookupResult = {
        rawQuery: rawText,
        normalizedQuery: norm,
        source: 'offline',
        summary: summaryParts.join('；'),
        definitions: dictHit,
        externalUrl,
      };
      this.writeCache(`off:${norm.toLowerCase()}`, res);
      return res;
    }
    const langTag = detectScriptCategory(norm);
    const fallbackDef: LookupDefinition = {
      partOfSpeech: langTag,
      meaning: `词条“${norm}”（共 ${norm.length} 字），离线词库暂未收录完整释义，可点击在线检索补充。`,
    };
    return {
      rawQuery: rawText,
      normalizedQuery: norm,
      source: 'offline',
      summary: `${fallbackDef.partOfSpeech} · ${fallbackDef.meaning}`,
      definitions: [fallbackDef],
      externalUrl,
    };
  }
}

export function formatAllBooksAnnotationsMarkdown(
  items: BookNotesExportItem[],
  exportedDateLabel: string,
): string {
  const activeBooks: BookNotesExportItem[] = [];
  let totalBookmarks = 0;
  let totalHighlights = 0;
  for (let i = 0; i < items.length; i++) {
    const item = items[i];
    const bms = item.bookmarks
      .filter((b: BookBookmarkRecord) => !b.deleted)
      .sort((a: BookBookmarkRecord, b: BookBookmarkRecord) =>
        a.chapterIndex !== b.chapterIndex ? a.chapterIndex - b.chapterIndex : (a.charOffset ?? 0) - (b.charOffset ?? 0),
      );
    const hls = item.highlights
      .filter((h: HighlightNoteRecord) => !h.deleted)
      .sort((a: HighlightNoteRecord, b: HighlightNoteRecord) =>
        a.chapterIndex !== b.chapterIndex ? a.chapterIndex - b.chapterIndex : a.startCharOffset - b.startCharOffset,
      );
    if (bms.length === 0 && hls.length === 0) continue;
    totalBookmarks += bms.length;
    totalHighlights += hls.length;
    activeBooks.push({
      bookId: item.bookId,
      bookTitle: item.bookTitle,
      bookAuthor: item.bookAuthor,
      bookmarks: bms,
      highlights: hls,
    });
  }

  const lines: string[] = [
    '# OmniReader 全部笔记归档',
    '',
    `- 导出日期：${exportedDateLabel}`,
    `- 书籍总数：${activeBooks.length}`,
    `- 书签总数：${totalBookmarks}`,
    `- 划线批注总数：${totalHighlights}`,
    '',
  ];

  for (let i = 0; i < activeBooks.length; i++) {
    const book = activeBooks[i];
    lines.push(book.bookAuthor.length > 0 ? `## 《${book.bookTitle}》 · ${book.bookAuthor}` : `## 《${book.bookTitle}》`, '');
    if (book.highlights.length > 0) {
      lines.push('### 划线与批注', '');
      for (let j = 0; j < book.highlights.length; j++) {
        const h = book.highlights[j];
        const ch = h.chapterTitle.length > 0 ? h.chapterTitle : `第 ${h.chapterIndex + 1} 章`;
        const cleanQuote = h.quoteText.replace(/[\r\n]+/g, ' ').trim();
        lines.push(`- **[${ch}]** (${h.color}) > ${cleanQuote}`);
        if (h.noteText.trim().length > 0) {
          const cleanNote = h.noteText.replace(/[\r\n]+/g, ' ').trim();
          lines.push(`  - 想法：${cleanNote}`);
        }
      }
      lines.push('');
    }
    if (book.bookmarks.length > 0) {
      lines.push('### 书签', '');
      for (let j = 0; j < book.bookmarks.length; j++) {
        const b = book.bookmarks[j];
        const ch = b.chapterTitle.length > 0 ? b.chapterTitle : `第 ${b.chapterIndex + 1} 章`;
        const cleanExcerpt = b.excerpt.replace(/[\r\n]+/g, ' ').trim();
        lines.push(`- **[${ch}]** ${cleanExcerpt}`);
      }
      lines.push('');
    }
  }
  return `${lines.join('\n').trimEnd()}\n`;
}
