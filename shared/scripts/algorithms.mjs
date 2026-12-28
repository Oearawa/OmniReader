import { createHash } from 'node:crypto';

export const PARTIAL_HASH_CHUNK_SIZE = 65536; // 64 KiB

/**
 * Deterministic byte generator shared across Node, Kotlin, ArkTS, and Python tests.
 * Supports:
 *   - { type: "literal_utf8", text: string }
 *   - { type: "lcg_bytes", length: number, seed: number }
 */
export function generateVectorBytes(inputSpec) {
  if (inputSpec.type === 'literal_utf8') {
    return Buffer.from(inputSpec.text, 'utf8');
  }
  if (inputSpec.type === 'lcg_bytes') {
    const { length, seed } = inputSpec;
    const buf = Buffer.allocUnsafe(length);
    for (let i = 0; i < length; i++) {
      buf[i] = (seed + i * 31 + Math.floor(i / 256) * 17) & 0xff;
    }
    return buf;
  }
  throw new Error(`Unsupported inputSpec type: ${inputSpec.type}`);
}

/**
 * OmniReader deterministic file partial hash:
 *   head = slice[0, min(65536, fileSize))
 *   midOffset = floor(max(0, fileSize - 65536) / 2)
 *   mid  = slice[midOffset, midOffset + min(65536, fileSize - midOffset))
 *   tailOffset = max(0, fileSize - 65536)
 *   tail = slice[tailOffset, tailOffset + min(65536, fileSize - tailOffset))
 *   sizeBytes = uint64_be(fileSize)
 *   result = lowercase hex(SHA-256(head || mid || tail || sizeBytes))
 */
export function computePartialHash(buffer) {
  const fileSize = buffer.length;
  const chunkSize = PARTIAL_HASH_CHUNK_SIZE;

  const headLen = Math.min(chunkSize, fileSize);
  const head = buffer.subarray(0, headLen);

  const midOffset = Math.floor(Math.max(0, fileSize - chunkSize) / 2);
  const midLen = Math.min(chunkSize, fileSize - midOffset);
  const mid = buffer.subarray(midOffset, midOffset + midLen);

  const tailOffset = Math.max(0, fileSize - chunkSize);
  const tailLen = Math.min(chunkSize, fileSize - tailOffset);
  const tail = buffer.subarray(tailOffset, tailOffset + tailLen);

  const sizeBuf = Buffer.alloc(8);
  sizeBuf.writeBigUInt64BE(BigInt(fileSize), 0);

  const hash = createHash('sha256');
  hash.update(head);
  hash.update(mid);
  hash.update(tail);
  hash.update(sizeBuf);
  return hash.digest('hex');
}

/**
 * Deterministic TXT anchor fallback search.
 */
export function resolveTxtAnchor(chapterText, expectedCharOffset, anchorText, windowRadius = 2048) {
  const textLen = chapterText.length;
  const clampedOffset = Math.min(Math.max(0, expectedCharOffset), textLen);

  if (!anchorText || anchorText.length === 0) {
    return { resolvedOffset: clampedOffset, matchType: 'clamped_offset' };
  }

  if (chapterText.startsWith(anchorText, clampedOffset)) {
    return { resolvedOffset: clampedOffset, matchType: 'exact' };
  }

  const findNearestInRange = (start, end) => {
    let bestPos = -1;
    let bestDist = Infinity;
    let searchFrom = start;
    while (searchFrom <= end) {
      const idx = chapterText.indexOf(anchorText, searchFrom);
      if (idx === -1 || idx > end) break;
      const dist = Math.abs(idx - clampedOffset);
      if (dist < bestDist || (dist === bestDist && idx < bestPos)) {
        bestDist = dist;
        bestPos = idx;
      }
      searchFrom = idx + 1;
    }
    return bestPos;
  };

  const winStart = Math.max(0, clampedOffset - windowRadius);
  const winEnd = Math.min(textLen, clampedOffset + windowRadius);
  const windowMatch = findNearestInRange(winStart, winEnd);
  if (windowMatch !== -1) {
    return { resolvedOffset: windowMatch, matchType: 'window' };
  }

  const globalMatch = findNearestInRange(0, textLen);
  if (globalMatch !== -1) {
    return { resolvedOffset: globalMatch, matchType: 'global' };
  }

  return { resolvedOffset: clampedOffset, matchType: 'fallback_offset' };
}

/**
 * Structural equality for Locators used during sync conflict detection.
 */
export function areLocatorsEquivalent(a, b) {
  if (!a || !b) return false;
  if (a.format !== b.format) return false;
  switch (a.format) {
    case 'TXT':
      return a.chapterIndex === b.chapterIndex && a.charOffset === b.charOffset;
    case 'WEB':
      return (
        a.chapterIndex === b.chapterIndex &&
        a.chapterTitle === b.chapterTitle &&
        a.charOffset === b.charOffset
      );
    case 'EPUB':
    case 'MOBI':
    case 'AZW3':
    case 'FB2':
      return a.epubCfi === b.epubCfi;
    case 'PDF':
      return (
        a.pageIndex === b.pageIndex &&
        Math.abs((a.scrollYRatio ?? 0) - (b.scrollYRatio ?? 0)) < 1e-4
      );
    default:
      return false;
  }
}

/**
 * Deterministic WebDAV sync conflict resolution.
 * Never silently overwrites local progress when a different device has a newer timestamp.
 */
export function resolveSyncConflict(local, remote) {
  if (!local && !remote) {
    return { action: 'NO_OP', reason: 'both_absent' };
  }
  if (!remote) {
    return { action: 'PUSH_LOCAL', reason: 'remote_missing' };
  }
  if (!local) {
    return { action: 'APPLY_REMOTE_SILENT', reason: 'local_missing' };
  }

  const sameLocator = areLocatorsEquivalent(local.locator, remote.locator);
  const sameDevice = local.deviceId === remote.deviceId;

  if (local.updatedAt > remote.updatedAt) {
    return { action: 'PUSH_LOCAL', reason: 'local_newer' };
  }

  if (remote.updatedAt > local.updatedAt) {
    if (sameDevice) {
      return { action: 'APPLY_REMOTE_SILENT', reason: 'remote_newer_same_device' };
    }
    if (sameLocator) {
      return { action: 'APPLY_REMOTE_SILENT', reason: 'remote_newer_equivalent_locator' };
    }
    return { action: 'PROMPT_REMOTE_JUMP', reason: 'remote_newer_other_device' };
  }

  // Timestamps are equal
  if (sameLocator) {
    return { action: 'NO_OP', reason: 'already_in_sync' };
  }
  return { action: 'KEEP_LOCAL_TIE', reason: 'timestamp_tie_divergent' };
}

/**
 * Canonical TXT newline normalization: \r\n and \r -> \n.
 */
export function normalizeTxtNewlines(rawText) {
  return rawText.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

/**
 * Deterministic TXT chapter splitting following shared/contracts/txt_chapter_rules.json.
 */
export function splitTxtChapters(rawText, rules, fallbackChunkCharsOverride = null) {
  const normalized = normalizeTxtNewlines(rawText);
  const maxTitleLength = rules.maxTitleLength ?? 45;
  const regexes = rules.patterns.map((p) => new RegExp(p));
  const chunkChars = fallbackChunkCharsOverride ?? rules.fallbackChunkChars ?? 4000;
  const maxChapterChars = rules.maxChapterChars ?? 120000;

  if (normalized.length === 0) {
    return [
      {
        index: 0,
        title: rules.singleChunkTitle ?? '正文',
        startOffset: 0,
        endOffset: 0,
        content: '',
      },
    ];
  }

  const headings = [];
  let cursor = 0;
  while (cursor <= normalized.length) {
    const nlIdx = normalized.indexOf('\n', cursor);
    const lineEnd = nlIdx === -1 ? normalized.length : nlIdx;
    const line = normalized.slice(cursor, lineEnd);
    const trimmed = line.trim();
    if (trimmed.length > 0 && trimmed.length <= maxTitleLength) {
      if (regexes.some((re) => re.test(trimmed))) {
        headings.push({ offset: cursor, title: trimmed });
      }
    }
    if (nlIdx === -1) break;
    cursor = nlIdx + 1;
  }

  if (headings.length === 0) {
    if (normalized.length <= chunkChars) {
      return [
        {
          index: 0,
          title: rules.singleChunkTitle ?? '正文',
          startOffset: 0,
          endOffset: normalized.length,
          content: normalized,
        },
      ];
    }
    const chunks = [];
    let start = 0;
    let part = 1;
    while (start < normalized.length) {
      const end = Math.min(normalized.length, start + chunkChars);
      const title = (rules.fallbackChunkTitleTemplate ?? '第 {index} 部分').replace(
        '{index}',
        String(part)
      );
      chunks.push({
        index: chunks.length,
        title,
        startOffset: start,
        endOffset: end,
        content: normalized.slice(start, end),
      });
      start = end;
      part++;
    }
    return chunks;
  }

  const chapters = [];
  if (headings[0].offset > 0 && normalized.slice(0, headings[0].offset).trim().length > 0) {
    chapters.push({
      index: chapters.length,
      title: rules.preambleTitle ?? '序言',
      startOffset: 0,
      endOffset: headings[0].offset,
      content: normalized.slice(0, headings[0].offset),
    });
  }

  const effectiveMaxChapterChars = Math.max(chunkChars, maxChapterChars);
  const subChunkChars = Math.max(256, chunkChars);
  for (let i = 0; i < headings.length; i++) {
    const start = headings[i].offset;
    const end = i + 1 < headings.length ? headings[i + 1].offset : normalized.length;
    if (end - start <= effectiveMaxChapterChars) {
      chapters.push({
        index: chapters.length,
        title: headings[i].title,
        startOffset: start,
        endOffset: end,
        content: normalized.slice(start, end),
      });
    } else {
      let subCursor = start;
      let part = 1;
      while (subCursor < end) {
        let sliceEnd = Math.min(end, subCursor + subChunkChars);
        if (sliceEnd < end) {
          const searchStart = Math.max(subCursor + 1, sliceEnd - 256);
          const nlIdx = normalized.lastIndexOf('\n', sliceEnd - 1);
          if (nlIdx >= searchStart) {
            sliceEnd = nlIdx + 1;
          }
        }
        chapters.push({
          index: chapters.length,
          title: `${headings[i].title} (${part})`,
          startOffset: subCursor,
          endOffset: sliceEnd,
          content: normalized.slice(subCursor, sliceEnd),
        });
        subCursor = sliceEnd;
        part += 1;
      }
    }
  }
  return chapters;
}

/**
 * Deterministic bookId sanitization and progress path construction
 * matching shared/contracts/webdav_layout.json.
 */
export function sanitizeBookIdForWebDav(bookId) {
  return bookId.replace(/[^A-Za-z0-9._-]/g, '_');
}

export function buildWebDavProgressPath(bookId, layout) {
  const prefix = (layout?.progressPathPrefix ?? 'omni-reader/v1/progress').replace(/^\/+|\/+$/g, '');
  const ext = layout?.fileExtension ?? '.json';
  const safeId = sanitizeBookIdForWebDav(bookId);
  return `${prefix}/${safeId}${ext}`;
}

/**
 * Deterministic normalization for web novel identity (title + author) -> `web:<sha256>`.
 */
export function normalizeBookIdentityPart(text) {
  let out = '';
  for (const ch of text ?? '') {
    const code = ch.charCodeAt(0);
    if (code === 0x3000) continue;
    out += code >= 0xff01 && code <= 0xff5e ? String.fromCharCode(code - 0xfee0) : ch;
  }
  return out
    .toLowerCase()
    .replace(/[\s\-_·•—–.,:;!?'"()\[\]{}<>《》「」『』【】（）？！，。、：；“”‘’\/\\|+*=~`@#$%^&]+/g, '');
}

export function computeWebBookId(title, author) {
  const key = `${normalizeBookIdentityPart(title)}|${normalizeBookIdentityPart(author)}`;
  const digest = createHash('sha256').update(Buffer.from(key, 'utf8')).digest('hex');
  return `web:${digest}`;
}

const CN_DIGITS = { 零: 0, 〇: 0, 一: 1, 二: 2, 两: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9 };
const CN_UNITS = { 十: 10, 百: 100, 千: 1000, 万: 10000 };

export function chineseNumeralToInt(raw) {
  if (/^\d+$/.test(raw)) return Number.parseInt(raw, 10);
  let total = 0;
  let section = 0;
  let num = 0;
  for (const ch of raw) {
    if (CN_DIGITS[ch] !== undefined) {
      num = CN_DIGITS[ch];
    } else if (CN_UNITS[ch] !== undefined) {
      const unit = CN_UNITS[ch];
      if (unit === 10000) {
        section = (section + num) * 10000;
        total += section;
        section = 0;
        num = 0;
      } else {
        section += (num === 0 && unit === 10 ? 1 : num) * unit;
        num = 0;
      }
    }
  }
  return total + section + num;
}

export function normalizeChapterTitle(title) {
  let out = '';
  for (const ch of title ?? '') {
    const code = ch.charCodeAt(0);
    if (code === 0x3000) {
      out += ' ';
      continue;
    }
    out += code >= 0xff01 && code <= 0xff5e ? String.fromCharCode(code - 0xfee0) : ch;
  }
  out = out
    .toLowerCase()
    .replace(/^(?:【[^】]*】|\[[^\]]*\]|\([^)]*\)|（[^）]*）)+\s*/g, '')
    .replace(/第([零〇一二两三四五六七八九十百千万]+)([章节回卷集部篇])/g, (_m, numStr, unit) => {
      return `第${chineseNumeralToInt(numStr)}${unit}`;
    })
    .replace(/[\s\-_·•—–.,:;!?'"()\[\]{}<>《》「」『』【】（）？！，。、：；“”‘’]+/g, '');
  return out;
}

function extractChapterNumber(normTitle) {
  const m1 = /第(\d+)[章节回卷集部篇]/.exec(normTitle);
  if (m1) return Number.parseInt(m1[1], 10);
  const m2 = /chapter(\d+)/.exec(normTitle);
  if (m2) return Number.parseInt(m2[1], 10);
  return -1;
}

function bigramDice(a, b) {
  if (a.length === 0 || b.length === 0) return 0;
  if (a === b) return 1;
  if (a.length < 2 || b.length < 2) return a.includes(b) || b.includes(a) ? 0.5 : 0;
  const bigramsA = new Map();
  for (let i = 0; i < a.length - 1; i++) {
    const bg = a.slice(i, i + 2);
    bigramsA.set(bg, (bigramsA.get(bg) ?? 0) + 1);
  }
  let overlap = 0;
  for (let i = 0; i < b.length - 1; i++) {
    const bg = b.slice(i, i + 2);
    const count = bigramsA.get(bg) ?? 0;
    if (count > 0) {
      overlap++;
      bigramsA.set(bg, count - 1);
    }
  }
  return (2 * overlap) / (a.length - 1 + (b.length - 1));
}

export function matchChapterTitle(queryTitle, candidates, fallbackIndex = 0) {
  if (!Array.isArray(candidates) || candidates.length === 0) return 0;
  const clampedFallback = Math.max(0, Math.min(fallbackIndex, candidates.length - 1));
  const normQuery = normalizeChapterTitle(queryTitle);
  const queryNum = extractChapterNumber(normQuery);

  let bestIdx = -1;
  let bestScore = -1;
  for (let i = 0; i < candidates.length; i++) {
    const normCand = normalizeChapterTitle(candidates[i]);
    let score = 0;
    if (normQuery.length > 0 && normQuery === normCand) {
      score = 1.0;
    } else {
      const candNum = extractChapterNumber(normCand);
      if (queryNum >= 0 && candNum === queryNum) {
        score = 0.8 + 0.2 * bigramDice(normQuery, normCand);
      } else {
        score = bigramDice(normQuery, normCand);
      }
    }
    if (
      score > bestScore ||
      (score === bestScore &&
        bestIdx !== -1 &&
        Math.abs(i - clampedFallback) < Math.abs(bestIdx - clampedFallback))
    ) {
      bestScore = score;
      bestIdx = i;
    }
  }
  return bestScore >= 0.35 && bestIdx !== -1 ? bestIdx : clampedFallback;
}

/**
 * Normalizes HTTP / HTML charset labels into canonical cross-platform names.
 */
export function normalizeHttpCharset(raw) {
  if (!raw || typeof raw !== 'string') return null;
  const cleaned = raw.trim().replace(/^["']|["']$/g, '').toLowerCase();
  if (!cleaned) return null;
  if (cleaned === 'utf-8' || cleaned === 'utf8') return 'UTF-8';
  if (cleaned === 'gbk' || cleaned === 'gb2312' || cleaned === 'gb-2312' || cleaned === 'gb18030' || cleaned === 'gb_2312-80') {
    return 'GB18030';
  }
  if (cleaned === 'utf-16le' || cleaned === 'utf16le') return 'UTF-16LE';
  if (cleaned === 'utf-16be' || cleaned === 'utf16be') return 'UTF-16BE';
  return cleaned.toUpperCase();
}

export function detectHttpResponseCharset({ explicitCharset, contentTypeHeader, htmlSample, isValidUtf8 = true }) {
  const fromRule = normalizeHttpCharset(explicitCharset);
  if (fromRule) return fromRule;

  if (contentTypeHeader) {
    const m = /charset\s*=\s*([^\s;]+)/i.exec(contentTypeHeader);
    const fromHeader = m ? normalizeHttpCharset(m[1]) : null;
    if (fromHeader) return fromHeader;
  }

  if (htmlSample) {
    const meta1 = /<meta[^>]+charset\s*=\s*["']?\s*([a-zA-Z0-9_-]+)/i.exec(htmlSample);
    if (meta1) {
      const norm = normalizeHttpCharset(meta1[1]);
      if (norm) return norm;
    }
    const meta2 = /<meta[^>]+content\s*=\s*["'][^"']*charset\s*=\s*([a-zA-Z0-9_-]+)/i.exec(htmlSample);
    if (meta2) {
      const norm = normalizeHttpCharset(meta2[1]);
      if (norm) return norm;
    }
  }

  return isValidUtf8 ? 'UTF-8' : 'GB18030';
}

export function computeCommunityCookieHeader(responseUrl, setCookieHeaders, requestUrl, ruleCookieHeader = '') {
  const respU = new URL(responseUrl);
  const reqU = new URL(requestUrl);
  const jar = new Map();

  for (const header of setCookieHeaders) {
    const parts = header.split(';').map((p) => p.trim()).filter(Boolean);
    if (parts.length === 0) continue;
    const eq = parts[0].indexOf('=');
    if (eq <= 0) continue;
    const name = parts[0].slice(0, eq).trim();
    const value = parts[0].slice(eq + 1).trim();
    let domain = respU.hostname.toLowerCase();
    let hostOnly = true;
    let cookiePath = '/';
    let expired = false;

    for (let i = 1; i < parts.length; i++) {
      const attr = parts[i];
      const aEq = attr.indexOf('=');
      const aKey = (aEq >= 0 ? attr.slice(0, aEq) : attr).trim().toLowerCase();
      const aVal = aEq >= 0 ? attr.slice(aEq + 1).trim() : '';
      if (aKey === 'domain' && aVal) {
        domain = aVal.replace(/^\./, '').toLowerCase();
        hostOnly = false;
      } else if (aKey === 'path' && aVal) {
        cookiePath = aVal;
      } else if (aKey === 'max-age') {
        const secs = Number(aVal);
        if (!Number.isNaN(secs) && secs <= 0) expired = true;
      }
    }

    const key = `${domain}|${cookiePath}|${name}`;
    if (expired) {
      jar.delete(key);
    } else {
      jar.set(key, { name, value, domain, hostOnly, path: cookiePath });
    }
  }

  const reqHost = reqU.hostname.toLowerCase();
  const reqPath = reqU.pathname || '/';
  const outPairs = new Map();

  for (const c of jar.values()) {
    const domainMatch = c.hostOnly
      ? reqHost === c.domain
      : reqHost === c.domain || reqHost.endsWith(`.${c.domain}`);
    const pathMatch = reqPath === c.path || reqPath.startsWith(c.path.endsWith('/') ? c.path : `${c.path}/`) || c.path === '/';
    if (domainMatch && pathMatch) {
      outPairs.set(c.name, c.value);
    }
  }

  if (ruleCookieHeader && ruleCookieHeader.trim().length > 0) {
    for (const part of ruleCookieHeader.split(';')) {
      const eq = part.indexOf('=');
      if (eq > 0) {
        outPairs.set(part.slice(0, eq).trim(), part.slice(eq + 1).trim());
      }
    }
  }

  return Array.from(outPairs.entries()).map(([k, v]) => `${k}=${v}`).join('; ');
}

export function stitchPaginatedContent({ startUrl, nextChapterUrl, maxPages = 10, pages }) {
  const visited = new Set();
  const chunks = [];
  let currentUrl = startUrl;

  while (currentUrl && chunks.length < maxPages) {
    if (visited.has(currentUrl)) break;
    if (nextChapterUrl && currentUrl === nextChapterUrl) break;
    visited.add(currentUrl);
    const page = pages[currentUrl];
    if (!page) break;
    if (page.text) chunks.push(page.text);
    const rawNext = (page.nextUrl ?? '').trim();
    if (!rawNext) break;
    currentUrl = new URL(rawNext, currentUrl).toString();
  }
  return { text: chunks.join('\n'), pageCount: chunks.length };
}

export function evalCommunityJavaHelper(script, input, cookies = {}) {
  const kv = new Map();
  const stmts = script.split(';').map((s) => s.trim()).filter(Boolean);
  let last = input;
  const resolveArg = (raw) => {
    const t = raw.trim();
    if (t === 'result') return input;
    const q = /^(['"])([\s\S]*)\1$/.exec(t);
    return q ? q[2] : t;
  };
  for (const st of stmts) {
    let m;
    if ((m = /^java\.md5Encode\((.+)\)$/.exec(st))) {
      last = createHash('md5').update(Buffer.from(resolveArg(m[1]), 'utf8')).digest('hex');
    } else if ((m = /^java\.md5Encode16\((.+)\)$/.exec(st))) {
      last = createHash('md5').update(Buffer.from(resolveArg(m[1]), 'utf8')).digest('hex').slice(8, 24);
    } else if ((m = /^java\.base64Encode\((.+)\)$/.exec(st))) {
      last = Buffer.from(resolveArg(m[1]), 'utf8').toString('base64');
    } else if ((m = /^java\.base64Decode\((.+)\)$/.exec(st))) {
      last = Buffer.from(resolveArg(m[1]), 'base64').toString('utf8');
    } else if ((m = /^java\.hexEncodeToString\((.+)\)$/.exec(st))) {
      last = Buffer.from(resolveArg(m[1]), 'utf8').toString('hex');
    } else if ((m = /^java\.hexDecodeToString\((.+)\)$/.exec(st))) {
      last = Buffer.from(resolveArg(m[1]), 'hex').toString('utf8');
    } else if ((m = /^java\.encodeURI\((.+)\)$/.exec(st))) {
      last = encodeURIComponent(resolveArg(m[1]));
    } else if ((m = /^java\.decodeURI\((.+)\)$/.exec(st))) {
      last = decodeURIComponent(resolveArg(m[1]));
    } else if ((m = /^java\.put\(([^,]+),(.+)\)$/.exec(st))) {
      const k = resolveArg(m[1]);
      const v = resolveArg(m[2]);
      kv.set(k, v);
      last = v;
    } else if ((m = /^java\.get\((.+)\)$/.exec(st))) {
      last = kv.get(resolveArg(m[1])) ?? '';
    } else if ((m = /^java\.getCookie\(([^,]+),(.+)\)$/.exec(st))) {
      const tag = resolveArg(m[1]);
      const key = resolveArg(m[2]);
      const header = cookies[tag] ?? '';
      let found = '';
      for (const part of header.split(';')) {
        const eq = part.indexOf('=');
        if (eq > 0 && part.slice(0, eq).trim() === key) {
          found = part.slice(eq + 1).trim();
          break;
        }
      }
      last = found;
    }
  }
  return last;
}

/**
 * Deterministic LRU cache eviction planner matching `shared/test-vectors/cache_lru.vectors.json`.
 */
export function planCacheLruEvictions({ maxBytes, maxEntries, entries, touches = [], pinnedKeys = [] }) {
  const pinned = new Set(pinnedKeys);
  const state = entries.map((e) => ({ ...e }));
  for (const t of touches) {
    const target = state.find((e) => e.key === t.key);
    if (target) target.lastAccessedAt = t.timestamp;
  }

  let totalBytes = state.reduce((acc, e) => acc + e.sizeBytes, 0);
  let remainingCount = state.length;
  const candidates = state
    .filter((e) => !pinned.has(e.key))
    .sort((a, b) => (a.lastAccessedAt !== b.lastAccessedAt ? a.lastAccessedAt - b.lastAccessedAt : a.key.localeCompare(b.key)));

  const evictedKeys = [];
  for (const cand of candidates) {
    if (totalBytes <= maxBytes && remainingCount <= maxEntries) break;
    evictedKeys.push(cand.key);
    totalBytes -= cand.sizeBytes;
    remainingCount -= 1;
  }

  const evictedSet = new Set(evictedKeys);
  const remainingKeys = state.filter((e) => !evictedSet.has(e.key)).map((e) => e.key);
  return { evictedKeys, remainingKeys };
}

/**
 * Deterministic final-intent page-turn gesture physics evaluation matching
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
export function evaluatePageTurnGesture(input, config = {}) {
  const touchSlop = config.touchSlop ?? 10;
  const commitDistanceRatio = config.commitDistanceRatio ?? 0.08;
  const commitVelocityThreshold = config.commitVelocityThreshold ?? 320;
  const pullBackCancelDistance = config.pullBackCancelDistance ?? 12;
  const lastMoveUpdateSlop = config.lastMoveUpdateSlop ?? 3;
  const maxRubberBandRatio = config.maxRubberBandRatio ?? 0.16;
  const rubberBandDampingRatio = config.rubberBandDampingRatio ?? 0.42;

  const vw = Math.max(1, input.viewportWidth);
  const absInitX = Math.abs(input.initialDx);
  const absInitY = Math.abs(input.initialDy);

  if (absInitX < touchSlop || absInitX <= absInitY) {
    return {
      lockedDirection: 'NONE',
      outcome: 'IGNORE',
      clampedDragOffset: 0,
      isRubberBand: false,
    };
  }

  const lockedDirection = input.initialDx < 0 ? 'NEXT' : 'PREV';
  const expectedSign = lockedDirection === 'NEXT' ? -1 : 1;
  const targetExists = lockedDirection === 'NEXT' ? Boolean(input.hasNext) : Boolean(input.hasPrev);

  const steps = Array.isArray(input.moveSteps) && input.moveSteps.length > 0
    ? [...input.moveSteps]
    : [input.initialDx];
  if (steps[steps.length - 1] !== input.finalDx) {
    steps.push(input.finalDx);
  }

  let prevRawDx = steps[0];
  let lastMoveSign = expectedSign;
  let peakSameDirDx = Math.abs(lockedDirection === 'NEXT' ? Math.min(0, prevRawDx) : Math.max(0, prevRawDx));

  for (let i = 1; i < steps.length; i++) {
    const curDx = steps[i];
    const delta = curDx - prevRawDx;
    if (Math.abs(delta) >= lastMoveUpdateSlop) {
      lastMoveSign = delta > 0 ? 1 : -1;
      prevRawDx = curDx;
    }
    const curSameDir = lockedDirection === 'NEXT' ? Math.min(0, curDx) : Math.max(0, curDx);
    if (Math.abs(curSameDir) > peakSameDirDx) {
      peakSameDirDx = Math.abs(curSameDir);
    }
  }

  const sameDirDx = lockedDirection === 'NEXT' ? Math.min(0, input.finalDx) : Math.max(0, input.finalDx);
  const absSameDirDx = Math.abs(sameDirDx);
  const sameDirVelocity = lockedDirection === 'NEXT' ? -input.velocityPerSec : input.velocityPerSec;
  const reverseVelocity = -sameDirVelocity;

  if (!targetExists) {
    const maxPull = vw * maxRubberBandRatio;
    const damping = Math.max(1, vw * rubberBandDampingRatio);
    const dampedMag = absSameDirDx === 0 ? 0 : maxPull * (1 - Math.exp(-absSameDirDx / damping));
    const signedDamped = Math.round((lockedDirection === 'NEXT' ? -dampedMag : dampedMag) * 100) / 100;
    return {
      lockedDirection,
      outcome: lockedDirection === 'NEXT' ? 'BOUNDARY_LAST_PAGE' : 'BOUNDARY_FIRST_PAGE',
      clampedDragOffset: signedDamped,
      isRubberBand: true,
    };
  }

  const clampedDragOffset = Math.round(Math.max(-vw, Math.min(vw, sameDirDx)) * 100) / 100;
  const pullBackAmount = Math.max(0, peakSameDirDx - Math.abs(clampedDragOffset));
  const reversedIntent =
    (lastMoveSign !== 0 && lastMoveSign !== expectedSign && pullBackAmount >= pullBackCancelDistance) ||
    reverseVelocity >= commitVelocityThreshold;

  const passedDistance = Math.abs(clampedDragOffset) >= vw * commitDistanceRatio;
  const passedVelocity = Math.abs(clampedDragOffset) > 0 && sameDirVelocity >= commitVelocityThreshold;
  const outcome = !reversedIntent && (passedDistance || passedVelocity)
    ? (lockedDirection === 'NEXT' ? 'COMMIT_NEXT' : 'COMMIT_PREV')
    : 'CANCEL_SNAP_BACK';

  return {
    lockedDirection,
    outcome,
    clampedDragOffset,
    isRubberBand: false,
  };
}

/**
 * Deterministic `abortAnim()` mid-flight interruption settlement matching
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
export function evaluateAbortAnimSettlement(input) {
  if (!input.isAnimating) {
    return {
      settledPage: input.currentPage,
      committedPendingTurn: false,
      resetOffsetToZero: false,
    };
  }
  if (input.pendingDirection === 'NEXT' && input.currentPage + 1 < input.totalPages) {
    return {
      settledPage: input.currentPage + 1,
      committedPendingTurn: true,
      resetOffsetToZero: true,
    };
  }
  if (input.pendingDirection === 'PREV' && input.currentPage > 0) {
    return {
      settledPage: input.currentPage - 1,
      committedPendingTurn: true,
      resetOffsetToZero: true,
    };
  }
  return {
    settledPage: input.currentPage,
    committedPendingTurn: false,
    resetOffsetToZero: true,
  };
}

/**
 * Deterministic overlay & drag tap-zone isolation matching
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
export function evaluateTapWithOverlay(input) {
  if (input.wasDraggingPastSlop) return 'NONE';
  if (input.hasOverlayOpen) return 'DISMISS_OVERLAY';
  if (input.tapXRatio < 0.3) return 'PREV_PAGE';
  if (input.tapXRatio > 0.7) return 'NEXT_PAGE';
  return 'TOGGLE_HUD';
}

/**
 * Deterministic 5-level global back state machine matching `reader_interaction.vectors.json`.
 */
export function resolveGlobalBackAction(state, exitConfirmWindowMs = 2000) {
  if (state.hasActiveDialog) {
    return { action: 'DISMISS_DIALOG', intercepted: true };
  }
  if (state.hasReaderOverlay) {
    return { action: 'DISMISS_READER_OVERLAY', intercepted: true };
  }
  if (state.isReaderOpen) {
    if (state.isFocusMode) {
      return { action: 'EXIT_FOCUS_MODE', intercepted: true };
    }
    return { action: 'CLOSE_READER', intercepted: true };
  }
  if (state.activeTab !== 'BOOKSHELF') {
    return { action: 'SWITCH_TO_BOOKSHELF', intercepted: true };
  }
  if (state.lastBackPressMs > 0 && state.nowMs - state.lastBackPressMs <= exitConfirmWindowMs) {
    return { action: 'EXIT_APP', intercepted: false };
  }
  return { action: 'PROMPT_EXIT', intercepted: true };
}

function clampVal(v, minV, maxV) {
  return Math.max(minV, Math.min(maxV, v));
}

function round2(v) {
  return Math.round(v * 100) / 100;
}

/**
 * Deterministic NaN-safe Bezier curl geometry for SimulationPageDelegate.
 */
export function computeSimulationCurlGeometry({ viewWidth, viewHeight, rawCreaseX, touchY }) {
  const w = Number.isFinite(viewWidth) && viewWidth > 1 ? viewWidth : 1;
  const h = Number.isFinite(viewHeight) && viewHeight > 1 ? viewHeight : 1;
  const creaseX = Number.isFinite(rawCreaseX) && rawCreaseX !== null ? clampVal(rawCreaseX, 0, w) : w;
  const safeTouchY = Number.isFinite(touchY) && touchY !== null ? clampVal(touchY, 0, h) : h * 0.5;
  const normTouchY = (safeTouchY - h * 0.5) / (h * 0.5);

  const flapWidth = clampVal(
    Math.min(w * 0.28, Math.min(creaseX, w - creaseX) * 0.9 + 26),
    0,
    w * 0.35
  );
  const tiltOffset = clampVal(normTouchY * flapWidth * 0.14, -flapWidth * 0.16, flapWidth * 0.16);
  const foldTopX = clampVal(creaseX - flapWidth * 0.14 + tiltOffset, 0, w);
  const foldBottomX = clampVal(creaseX - tiltOffset * 0.5, 0, w);
  const isCurlVisible = flapWidth > 2 && creaseX > 2 && creaseX < w - 2;
  const backLeftTop = clampVal(foldTopX - flapWidth, 0, foldTopX);
  const backLeftBottom = clampVal(foldBottomX - flapWidth * 0.86, 0, foldBottomX);
  const frontCtrlX = clampVal((foldTopX + foldBottomX) * 0.5 + flapWidth * 0.08, 0, w);
  const backCtrlX = clampVal((backLeftTop + backLeftBottom) * 0.5 - flapWidth * 0.06, 0, w);
  const castShadowWidth = clampVal(flapWidth * 0.85, 16, Math.min(96, Math.max(16, w - creaseX)));

  return {
    creaseX: round2(creaseX),
    flapWidth: round2(flapWidth),
    foldTopX: round2(foldTopX),
    foldBottomX: round2(foldBottomX),
    backLeftTop: round2(backLeftTop),
    backLeftBottom: round2(backLeftBottom),
    frontCtrlX: round2(frontCtrlX),
    backCtrlX: round2(backCtrlX),
    castShadowWidth: round2(castShadowWidth),
    isCurlVisible,
  };
}

/**
 * Deterministic vertical scroll offset & cross-slot seam evaluator for ScrollPageDelegate.
 */
export function evaluateScrollStep({ viewportHeight, currentScrollOffsetY, deltaY, hasPrev, hasNext }) {
  const vh = Math.max(1, viewportHeight);
  const rawNext = currentScrollOffsetY + deltaY;
  if (!hasPrev && rawNext > 0) {
    const maxPull = vh * 0.16;
    const damping = Math.max(1, vh * 0.42);
    const damped = maxPull * (1 - Math.exp(-rawNext / damping));
    return {
      slotShift: 'NONE',
      settledOffsetY: round2(damped),
      boundary: 'FIRST_PAGE',
    };
  }
  if (!hasNext && rawNext < 0) {
    const maxPull = vh * 0.16;
    const damping = Math.max(1, vh * 0.42);
    const damped = maxPull * (1 - Math.exp(-Math.abs(rawNext) / damping));
    return {
      slotShift: 'NONE',
      settledOffsetY: round2(-damped),
      boundary: 'LAST_PAGE',
    };
  }
  if (rawNext <= -vh && hasNext) {
    return {
      slotShift: 'NEXT',
      settledOffsetY: round2(rawNext + vh),
      boundary: 'NONE',
    };
  }
  if (rawNext >= vh && hasPrev) {
    return {
      slotShift: 'PREV',
      settledOffsetY: round2(rawNext - vh),
      boundary: 'NONE',
    };
  }
  return {
    slotShift: 'NONE',
    settledOffsetY: round2(clampVal(rawNext, -vh, vh)),
    boundary: 'NONE',
  };
}

/**
 * Deterministic 3-slot offscreen bitmap pool & rotation simulator.
 */
export function simulateThreeSlotCache(initialKeys, operations) {
  let slots = [...initialKeys];
  let bufferAllocations = 3;
  let totalRenders = initialKeys.filter(Boolean).length;

  for (const op of operations) {
    if (op.op === 'DRAG_FRAME') {
      continue;
    }
    if (op.op === 'ROTATE_NEXT') {
      slots = [slots[1], slots[2], op.incomingKey];
      totalRenders += 1;
    } else if (op.op === 'ROTATE_PREV') {
      slots = [op.incomingKey, slots[0], slots[1]];
      totalRenders += 1;
    } else if (op.op === 'INVALIDATE_ALL') {
      slots = [...op.keys];
      totalRenders += slots.filter(Boolean).length;
    }
  }
  return { finalKeys: slots, bufferAllocations, totalRenders };
}

export function resolvePageTurnLayerPlan(modeWireValue, viewportWidth, dragOffsetPx, lockedDirection = 'NONE') {
  const w = Number.isFinite(viewportWidth) && viewportWidth > 1 ? viewportWidth : 1;
  const safeDx = Number.isFinite(dragOffsetPx) ? dragOffsetPx : 0;
  const turningNext = lockedDirection === 'NEXT' || (lockedDirection === 'NONE' && safeDx < 0);
  const clampedDx = turningNext ? clampVal(safeDx, -w, 0) : clampVal(safeDx, 0, w);
  const norm = String(modeWireValue || 'slide').toLowerCase();

  if (norm === 'simulation') {
    const edge = turningNext ? clampVal(w + clampedDx, 0, w) : clampVal(clampedDx, 0, w);
    return {
      modeWireValue: 'simulation',
      bottomSlot: turningNext ? 'NEXT' : 'CURRENT',
      topSlot: turningNext ? 'CURRENT' : 'PREV',
      bottomOffsetX: 0,
      topOffsetX: 0,
      shadowEdgeX: round2(edge),
      shadowToRight: true,
      turningNext,
    };
  }

  // Coplanar zero-gap slide (legacy 'cover' also migrates to 'slide')
  if (turningNext) {
    const seam = clampVal(w + clampedDx, 0, w);
    return {
      modeWireValue: 'slide',
      bottomSlot: 'NEXT',
      topSlot: 'CURRENT',
      bottomOffsetX: round2(seam),
      topOffsetX: round2(clampedDx),
      shadowEdgeX: round2(seam),
      shadowToRight: false,
      turningNext: true,
    };
  }
  const seam = clampVal(clampedDx, 0, w);
  return {
    modeWireValue: 'slide',
    bottomSlot: 'CURRENT',
    topSlot: 'PREV',
    bottomOffsetX: round2(seam),
    topOffsetX: round2(seam - w),
    shadowEdgeX: round2(seam),
    shadowToRight: true,
    turningNext: false,
  };
}

export const SCREEN_LAYOUT_CONSTANTS = {
  initialSideRatio: 1.2,
  sideEnterRatio: 1.25,
  bottomEnterRatio: 1.15,
  ratioEpsilon: 1e-6,
  minDualColumnWidthVp: 600,
  minSquareDualColumnRatio: 0.85,
};

export function windowAspectRatio(widthVp, heightVp) {
  if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) || widthVp <= 0 || heightVp <= 0) {
    return 0;
  }
  return widthVp / heightVp;
}

export function resolveScreenNavigationMode(widthVp, heightVp, currentMode = null) {
  const ratio = windowAspectRatio(widthVp, heightVp);
  if (ratio <= 0) {
    return currentMode ?? 'BOTTOM_IMMERSIVE';
  }
  if (!currentMode) {
    return ratio + SCREEN_LAYOUT_CONSTANTS.ratioEpsilon >= SCREEN_LAYOUT_CONSTANTS.initialSideRatio
      ? 'SIDE'
      : 'BOTTOM_IMMERSIVE';
  }
  if (currentMode === 'BOTTOM_IMMERSIVE') {
    return ratio + SCREEN_LAYOUT_CONSTANTS.ratioEpsilon >= SCREEN_LAYOUT_CONSTANTS.sideEnterRatio
      ? 'SIDE'
      : 'BOTTOM_IMMERSIVE';
  }
  return ratio <= SCREEN_LAYOUT_CONSTANTS.bottomEnterRatio + SCREEN_LAYOUT_CONSTANTS.ratioEpsilon
    ? 'BOTTOM_IMMERSIVE'
    : 'SIDE';
}

export function supportsDualColumnLayout(widthVp, heightVp) {
  const ratio = windowAspectRatio(widthVp, heightVp);
  if (ratio <= 0 || widthVp < SCREEN_LAYOUT_CONSTANTS.minDualColumnWidthVp) {
    return false;
  }
  return resolveScreenNavigationMode(widthVp, heightVp) === 'SIDE';
}

export function resolveEffectiveColumnCount(widthVp, heightVp, dualColumnMode = 'auto') {
  const normalized = String(dualColumnMode || 'auto').trim().toLowerCase();
  if (normalized === 'single') {
    return 1;
  }
  if (normalized === 'double') {
    return 2;
  }
  return supportsDualColumnLayout(widthVp, heightVp) ? 2 : 1;
}

export const ANNOTATION_COLORS = ['yellow', 'blue', 'green', 'pink'];

/**
 * Clips a concise single-line snippet around [matchIndex, matchIndex + matchLength)
 * preserving exact matchStart/matchLength within the normalized snippet.
 */
export function buildSearchSnippet(text, matchIndex, matchLength, contextRadius = 24) {
  const source = String(text || '');
  if (matchIndex < 0 || matchLength <= 0 || matchIndex >= source.length) {
    return { snippet: '', matchStart: 0, matchLength: 0 };
  }
  const safeEnd = Math.min(source.length, matchIndex + matchLength);
  const clipStart = Math.max(0, matchIndex - contextRadius);
  const clipEnd = Math.min(source.length, safeEnd + contextRadius);

  const normalizeSegment = (seg) => seg.replace(/[\r\n\t]+/g, ' ');
  const prefixRaw = normalizeSegment(source.slice(clipStart, matchIndex));
  const matchRaw = normalizeSegment(source.slice(matchIndex, safeEnd));
  const suffixRaw = normalizeSegment(source.slice(safeEnd, clipEnd));

  const leftEllipsis = clipStart > 0 ? '…' : '';
  const rightEllipsis = clipEnd < source.length ? '…' : '';
  const snippet = `${leftEllipsis}${prefixRaw}${matchRaw}${suffixRaw}${rightEllipsis}`;
  const matchStart = leftEllipsis.length + prefixRaw.length;
  return {
    snippet,
    matchStart,
    matchLength: matchRaw.length,
  };
}

/**
 * Case-insensitive CN/EN substring search across chapters with default cap of 500 hits.
 */
export function searchBookChapters(chapters, query, limit = 500) {
  const trimmed = String(query || '').trim();
  const maxHits = Number.isFinite(limit) && limit > 0 ? Math.floor(limit) : 500;
  if (!trimmed || !Array.isArray(chapters) || chapters.length === 0) {
    return [];
  }
  const needleLower = trimmed.toLowerCase();
  const needleLen = trimmed.length;
  const hits = [];

  for (const ch of chapters) {
    if (hits.length >= maxHits) break;
    if (!ch || typeof ch.text !== 'string' || ch.text.length === 0) continue;
    const chapterIndex = Number.isInteger(ch.chapterIndex) ? ch.chapterIndex : 0;
    const chapterTitle = String(ch.chapterTitle || `第 ${chapterIndex + 1} 章`);
    const haystack = ch.text;
    const haystackLower = haystack.toLowerCase();
    const totalLen = Math.max(1, haystack.length);

    let searchFrom = 0;
    while (searchFrom <= haystackLower.length - needleLower.length && hits.length < maxHits) {
      const idx = haystackLower.indexOf(needleLower, searchFrom);
      if (idx < 0) break;
      const snippetInfo = buildSearchSnippet(haystack, idx, needleLen, 24);
      hits.push({
        chapterIndex,
        chapterTitle,
        charOffset: idx,
        snippet: snippetInfo.snippet,
        matchStart: snippetInfo.matchStart,
        matchLength: snippetInfo.matchLength,
        approxChapterRatio: Number((idx / totalLen).toFixed(4)),
      });
      searchFrom = idx + Math.max(1, needleLower.length);
    }
  }
  return hits;
}

/**
 * Formats active (non-deleted) highlights and optional bookmarks as WeRead-style Markdown.
 */
export function formatAnnotationsMarkdown(bookTitle, highlights, bookmarks = []) {
  const safeTitle = String(bookTitle || '未命名书籍').trim() || '未命名书籍';
  const activeHighlights = (Array.isArray(highlights) ? highlights : [])
    .filter((h) => h && !h.deleted && String(h.quoteText || '').trim().length > 0)
    .slice()
    .sort((a, b) => {
      if ((a.chapterIndex ?? 0) !== (b.chapterIndex ?? 0)) {
        return (a.chapterIndex ?? 0) - (b.chapterIndex ?? 0);
      }
      if ((a.startCharOffset ?? 0) !== (b.startCharOffset ?? 0)) {
        return (a.startCharOffset ?? 0) - (b.startCharOffset ?? 0);
      }
      return (a.createdAt ?? 0) - (b.createdAt ?? 0);
    });

  const activeBookmarks = (Array.isArray(bookmarks) ? bookmarks : [])
    .filter((b) => b && !b.deleted)
    .slice()
    .sort((a, b) => (a.chapterIndex ?? 0) - (b.chapterIndex ?? 0) || (a.charOffset ?? 0) - (b.charOffset ?? 0));

  const lines = [`# ${safeTitle}`];
  let lastChapterKey = null;

  for (const h of activeHighlights) {
    const chIdx = h.chapterIndex ?? 0;
    const chTitle = String(h.chapterTitle || `第 ${chIdx + 1} 章`).trim() || `第 ${chIdx + 1} 章`;
    const chKey = `${chIdx}::${chTitle}`;
    if (chKey !== lastChapterKey) {
      lines.push('', `## ${chTitle}`);
      lastChapterKey = chKey;
    }
    const quoteClean = String(h.quoteText || '').trim().replace(/\r?\n/g, '\n> ');
    lines.push('', `> ${quoteClean}`);
    const noteClean = String(h.noteText || '').trim();
    if (noteClean.length > 0) {
      lines.push('', `想法：${noteClean}`);
    }
  }

  if (activeBookmarks.length > 0) {
    lines.push('', '## 书签');
    for (const bm of activeBookmarks) {
      const chIdx = bm.chapterIndex ?? 0;
      const chTitle = String(bm.chapterTitle || `第 ${chIdx + 1} 章`).trim() || `第 ${chIdx + 1} 章`;
      const excerpt = String(bm.excerpt || '').trim().replace(/[\r\n]+/g, ' ');
      lines.push('', `- **${chTitle}**：${excerpt || '（书签位置）'}`);
    }
  }

  return lines.join('\n');
}

function compareBookmarkTie(a, b) {
  if (Boolean(a.deleted) !== Boolean(b.deleted)) {
    return a.deleted ? 1 : -1;
  }
  const exA = String(a.excerpt ?? '');
  const exB = String(b.excerpt ?? '');
  if (exA !== exB) return exA > exB ? 1 : -1;
  const chA = String(a.chapterTitle ?? '');
  const chB = String(b.chapterTitle ?? '');
  if (chA !== chB) return chA > chB ? 1 : -1;
  return 0;
}

export function mergeBookmarks(localList, remoteList) {
  const map = new Map();
  const ingest = (item) => {
    if (!item || !item.id) return;
    const prev = map.get(item.id);
    if (!prev) {
      map.set(item.id, { ...item });
      return;
    }
    const prevUpdated = prev.updatedAt ?? 0;
    const nextUpdated = item.updatedAt ?? 0;
    if (nextUpdated > prevUpdated) {
      map.set(item.id, { ...item });
    } else if (nextUpdated === prevUpdated && compareBookmarkTie(item, prev) > 0) {
      map.set(item.id, { ...item });
    }
  };
  for (const item of Array.isArray(localList) ? localList : []) ingest(item);
  for (const item of Array.isArray(remoteList) ? remoteList : []) ingest(item);

  return Array.from(map.values()).sort((a, b) => {
    if ((a.chapterIndex ?? 0) !== (b.chapterIndex ?? 0)) {
      return (a.chapterIndex ?? 0) - (b.chapterIndex ?? 0);
    }
    if ((a.charOffset ?? 0) !== (b.charOffset ?? 0)) {
      return (a.charOffset ?? 0) - (b.charOffset ?? 0);
    }
    return String(a.id).localeCompare(String(b.id));
  });
}

function compareHighlightNoteTie(a, b) {
  if (Boolean(a.deleted) !== Boolean(b.deleted)) {
    return a.deleted ? 1 : -1;
  }
  const noteA = String(a.noteText ?? '');
  const noteB = String(b.noteText ?? '');
  if (noteA.length !== noteB.length) {
    return noteA.length > noteB.length ? 1 : -1;
  }
  if (noteA !== noteB) return noteA > noteB ? 1 : -1;
  const colorA = String(a.color ?? '');
  const colorB = String(b.color ?? '');
  if (colorA !== colorB) return colorA > colorB ? 1 : -1;
  return 0;
}

export function mergeHighlightNotes(localList, remoteList) {
  const map = new Map();
  const ingest = (item) => {
    if (!item || !item.id) return;
    const prev = map.get(item.id);
    if (!prev) {
      map.set(item.id, { ...item });
      return;
    }
    const prevUpdated = prev.updatedAt ?? 0;
    const nextUpdated = item.updatedAt ?? 0;
    if (nextUpdated > prevUpdated) {
      map.set(item.id, { ...item });
    } else if (nextUpdated === prevUpdated && compareHighlightNoteTie(item, prev) > 0) {
      map.set(item.id, { ...item });
    }
  };
  for (const item of Array.isArray(localList) ? localList : []) ingest(item);
  for (const item of Array.isArray(remoteList) ? remoteList : []) ingest(item);

  return Array.from(map.values()).sort((a, b) => {
    if ((a.chapterIndex ?? 0) !== (b.chapterIndex ?? 0)) {
      return (a.chapterIndex ?? 0) - (b.chapterIndex ?? 0);
    }
    if ((a.startCharOffset ?? 0) !== (b.startCharOffset ?? 0)) {
      return (a.startCharOffset ?? 0) - (b.startCharOffset ?? 0);
    }
    return String(a.id).localeCompare(String(b.id));
  });
}

export function mergeReaderSettings(localSettings, remoteSettings) {
  if (!remoteSettings) return { ...localSettings };
  if (!localSettings) return { ...remoteSettings };
  const localTs = localSettings.updatedAt ?? 0;
  const remoteTs = remoteSettings.updatedAt ?? 0;
  if (remoteTs > localTs) {
    return {
      ...localSettings,
      theme: remoteSettings.theme ?? localSettings.theme,
      fontSizeSp: remoteSettings.fontSizeSp ?? localSettings.fontSizeSp,
      lineHeightMultiplier: remoteSettings.lineHeightMultiplier ?? localSettings.lineHeightMultiplier,
      letterSpacingEm: remoteSettings.letterSpacingEm ?? localSettings.letterSpacingEm,
      paragraphSpacingDp: remoteSettings.paragraphSpacingDp ?? localSettings.paragraphSpacingDp,
      horizontalMarginDp: remoteSettings.horizontalMarginDp ?? localSettings.horizontalMarginDp,
      paragraphSpacingEm: remoteSettings.paragraphSpacingEm ?? localSettings.paragraphSpacingEm,
      firstLineIndent: remoteSettings.firstLineIndent ?? localSettings.firstLineIndent,
      fontFamily: remoteSettings.fontFamily ?? localSettings.fontFamily,
      pageTurnMode: remoteSettings.pageTurnMode ?? localSettings.pageTurnMode,
      typographyMode: remoteSettings.typographyMode ?? localSettings.typographyMode,
      ttsSpeechRate: remoteSettings.ttsSpeechRate ?? localSettings.ttsSpeechRate,
      dualColumnMode: localSettings.dualColumnMode ?? 'auto',
      updatedAt: remoteTs,
    };
  }
  return { ...localSettings };
}

export function mergeReadingSessions(localList, remoteList) {
  const map = new Map();
  const ingest = (item) => {
    if (!item || !item.sessionId) return;
    const prev = map.get(item.sessionId);
    if (!prev) {
      map.set(item.sessionId, { ...item });
      return;
    }
    map.set(item.sessionId, {
      sessionId: prev.sessionId,
      bookId: prev.bookId || item.bookId,
      bookFingerprint: (item.bookFingerprint && item.bookFingerprint.length > 0) ? item.bookFingerprint : prev.bookFingerprint,
      bookTitle: (item.bookTitle && item.bookTitle.length > 0) ? item.bookTitle : prev.bookTitle,
      dateKey: prev.dateKey || item.dateKey,
      durationSec: Math.max(prev.durationSec ?? 0, item.durationSec ?? 0),
      startedAt: Math.min(prev.startedAt ?? 0, item.startedAt ?? 0),
      endedAt: Math.max(prev.endedAt ?? 0, item.endedAt ?? 0),
      deviceId: prev.deviceId || item.deviceId,
    });
  };
  for (const s of Array.isArray(localList) ? localList : []) ingest(s);
  for (const s of Array.isArray(remoteList) ? remoteList : []) ingest(s);

  return Array.from(map.values()).sort((a, b) => {
    if ((a.startedAt ?? 0) !== (b.startedAt ?? 0)) {
      return (a.startedAt ?? 0) - (b.startedAt ?? 0);
    }
    return String(a.sessionId).localeCompare(String(b.sessionId));
  });
}

export function shiftDateKey(dateKey, deltaDays) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateKey || ''));
  if (!m) return dateKey;
  const year = Number.parseInt(m[1], 10);
  const month = Number.parseInt(m[2], 10);
  const day = Number.parseInt(m[3], 10);
  const utc = Date.UTC(year, month - 1, day) + deltaDays * 86400000;
  const d = new Date(utc);
  const yy = String(d.getUTCFullYear()).padStart(4, '0');
  const mm = String(d.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(d.getUTCDate()).padStart(2, '0');
  return `${yy}-${mm}-${dd}`;
}

export function computeReadingStatsSnapshot(sessions, todayDateKey) {
  const list = Array.isArray(sessions) ? sessions : [];
  const dailyMap = new Map();
  const bookMap = new Map();
  let totalDurationSec = 0;

  for (const s of list) {
    if (!s || (s.durationSec ?? 0) <= 0) continue;
    const dur = Math.floor(s.durationSec);
    totalDurationSec += dur;
    if (s.dateKey) {
      dailyMap.set(s.dateKey, (dailyMap.get(s.dateKey) ?? 0) + dur);
    }
    const key = (s.bookFingerprint && s.bookFingerprint.length > 0) ? s.bookFingerprint : s.bookId;
    if (key) {
      const existing = bookMap.get(key);
      if (!existing) {
        bookMap.set(key, {
          bookKey: key,
          bookId: s.bookId,
          bookFingerprint: s.bookFingerprint || '',
          bookTitle: s.bookTitle || '未命名书籍',
          totalDurationSec: dur,
          lastReadAt: s.endedAt ?? 0,
        });
      } else {
        existing.totalDurationSec += dur;
        if ((s.endedAt ?? 0) >= existing.lastReadAt) {
          existing.lastReadAt = s.endedAt ?? 0;
          if (s.bookTitle) existing.bookTitle = s.bookTitle;
          if (s.bookId) existing.bookId = s.bookId;
        }
      }
    }
  }

  const todayDurationSec = dailyMap.get(todayDateKey) ?? 0;
  const last7Days = [];
  let weekDurationSec = 0;
  for (let offset = -6; offset <= 0; offset++) {
    const dk = shiftDateKey(todayDateKey, offset);
    const dur = dailyMap.get(dk) ?? 0;
    weekDurationSec += dur;
    last7Days.push({
      dateKey: dk,
      label: dk.slice(5),
      durationSec: dur,
    });
  }

  let streakDays = 0;
  const yesterdayKey = shiftDateKey(todayDateKey, -1);
  let cursorKey = todayDurationSec > 0
    ? todayDateKey
    : ((dailyMap.get(yesterdayKey) ?? 0) > 0 ? yesterdayKey : null);
  while (cursorKey && (dailyMap.get(cursorKey) ?? 0) > 0 && streakDays < 3650) {
    streakDays += 1;
    cursorKey = shiftDateKey(cursorKey, -1);
  }

  const bookRankings = Array.from(bookMap.values()).sort((a, b) => {
    if (b.totalDurationSec !== a.totalDurationSec) {
      return b.totalDurationSec - a.totalDurationSec;
    }
    return b.lastReadAt - a.lastReadAt;
  });

  return {
    todayDurationSec,
    weekDurationSec,
    totalDurationSec,
    streakDays,
    last7Days,
    bookRankings,
  };
}

/**
 * F023: Deterministic bookshelf filter & sort shared across Android and HarmonyOS.
 * Reading status semantics:
 *   - reading:  progress > 0 && progress < 0.995
 *   - finished: progress >= 0.995
 *   - unread:   progress <= 0
 */
export function filterAndSortBooks(books, filterState, groupMembershipMap = {}) {
  const list = Array.isArray(books) ? books : [];
  const f = filterState || {};
  const statusFilter = f.statusFilter || 'all';
  const formatFilter = f.formatFilter || 'ALL';
  const groupId = f.groupId || null;
  const sortBy = f.sortBy || 'recent';

  const filtered = list.filter((book) => {
    if (!book) return false;
    const progress = Number(book.progress ?? 0);
    if (statusFilter === 'reading' && !(progress > 0 && progress < 0.995)) return false;
    if (statusFilter === 'finished' && !(progress >= 0.995)) return false;
    if (statusFilter === 'unread' && !(progress <= 0)) return false;
    if (formatFilter !== 'ALL' && String(book.format || '').toUpperCase() !== formatFilter) return false;
    if (groupId) {
      const groups = groupMembershipMap[book.bookId] ?? book.groupIds ?? [];
      if (!Array.isArray(groups) || !groups.includes(groupId)) return false;
    }
    return true;
  });

  const sorted = [...filtered];
  sorted.sort((a, b) => {
    if (sortBy === 'added') {
      const diff = (b.addedAt ?? 0) - (a.addedAt ?? 0);
      if (diff !== 0) return diff;
    } else if (sortBy === 'title') {
      const cmp = String(a.title || '').localeCompare(String(b.title || ''), 'zh-CN');
      if (cmp !== 0) return cmp;
    } else if (sortBy === 'progress') {
      const diff = Number(b.progress ?? 0) - Number(a.progress ?? 0);
      if (Math.abs(diff) > 1e-6) return diff > 0 ? 1 : -1;
    } else {
      const diff = (b.lastReadAt ?? 0) - (a.lastReadAt ?? 0);
      if (diff !== 0) return diff;
    }
    return String(a.bookId || '').localeCompare(String(b.bookId || ''));
  });
  return sorted;
}

/**
 * F023: Deterministic LWW + tombstone merge for BookGroupRecord.
 */
export function mergeBookGroups(localGroups, remoteGroups) {
  const byId = new Map();
  const upsert = (item) => {
    if (!item || !item.groupId) return;
    const norm = {
      groupId: String(item.groupId),
      name: String(item.name ?? ''),
      sortOrder: Number(item.sortOrder ?? 0),
      createdAt: Number(item.createdAt ?? 0),
      updatedAt: Number(item.updatedAt ?? 0),
      deleted: item.deleted === true,
    };
    const existing = byId.get(norm.groupId);
    if (!existing) {
      byId.set(norm.groupId, norm);
      return;
    }
    if (norm.updatedAt > existing.updatedAt) {
      byId.set(norm.groupId, norm);
    } else if (norm.updatedAt === existing.updatedAt && norm.deleted && !existing.deleted) {
      byId.set(norm.groupId, norm);
    }
  };
  for (const g of (Array.isArray(localGroups) ? localGroups : [])) upsert(g);
  for (const g of (Array.isArray(remoteGroups) ? remoteGroups : [])) upsert(g);
  return Array.from(byId.values()).sort((a, b) => {
    if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
    return a.groupId.localeCompare(b.groupId);
  });
}

const BACKUP_ALLOWED_ROOT_JSON = new Set([
  'manifest.json',
  'books.json',
  'groups.json',
  'bookmarks.json',
  'highlight_notes.json',
  'reading_sessions.json',
  'reader_settings.json',
  'custom_fonts.json',
  'replace_rules.json',
  'custom_themes.json',
]);

/**
 * F023: Strict Zip-Slip & extension validator for local .zip backup entries.
 */
export function validateBackupEntryPath(entryPath) {
  if (typeof entryPath !== 'string' || entryPath.length === 0 || entryPath.length > 200) {
    return false;
  }
  if (entryPath.startsWith('/') || entryPath.startsWith('\\') || entryPath.includes('\\') || entryPath.includes('..') || entryPath.includes('\0')) {
    return false;
  }
  if (BACKUP_ALLOWED_ROOT_JSON.has(entryPath)) {
    return true;
  }
  return /^fonts\/[a-zA-Z0-9_-]{1,64}\.(ttf|otf)$/i.test(entryPath);
}

/**
 * F023: Deterministic backup restore planner.
 * Matches books by partialHash and preserves existing local fileUri while merging higher/newer progress & groupIds.
 */
export function planBackupRestoreMerge(localState, backupState) {
  const localBooks = Array.isArray(localState?.books) ? localState.books : [];
  const backupBooks = Array.isArray(backupState?.books) ? backupState.books : [];
  const byHash = new Map();
  for (const b of localBooks) {
    if (!b) continue;
    const key = b.partialHash || b.bookId;
    byHash.set(key, { ...b, groupIds: [...(b.groupIds ?? [])] });
  }
  let matchedBooks = 0;
  for (const rb of backupBooks) {
    if (!rb) continue;
    const key = rb.partialHash || rb.bookId;
    const existing = byHash.get(key);
    if (!existing) {
      byHash.set(key, { ...rb, groupIds: [...(rb.groupIds ?? [])] });
      continue;
    }
    matchedBooks += 1;
    const mergedGroups = Array.from(new Set([...(existing.groupIds ?? []), ...(rb.groupIds ?? [])])).sort();
    const useRemoteProgress = (rb.lastReadAt ?? 0) > (existing.lastReadAt ?? 0) || Number(rb.progress ?? 0) > Number(existing.progress ?? 0);
    byHash.set(key, {
      ...existing,
      fileUri: existing.fileUri || rb.fileUri || '',
      progress: useRemoteProgress ? Number(rb.progress ?? existing.progress ?? 0) : Number(existing.progress ?? 0),
      lastReadAt: Math.max(existing.lastReadAt ?? 0, rb.lastReadAt ?? 0),
      groupIds: mergedGroups,
    });
  }

  return {
    matchedBooks,
    books: Array.from(byHash.values()),
    groups: mergeBookGroups(localState?.groups, backupState?.groups),
    bookmarks: mergeBookmarks(localState?.bookmarks, backupState?.bookmarks),
    highlights: mergeHighlightNotes(localState?.highlights, backupState?.highlights),
    sessions: mergeReadingSessions(localState?.sessions, backupState?.sessions),
  };
}

/**
 * F024: Match current chapter index on target source during source switch.
 */
export function matchChapterIndexOnSourceSwitch(currentTitle, currentIndex, targetChapters) {
  if (!Array.isArray(targetChapters) || targetChapters.length === 0) return 0;
  const titles = targetChapters.map((c) => (typeof c === 'string' ? c : (c?.title ?? '')));
  return matchChapterTitle(currentTitle || '', titles, currentIndex ?? 0);
}

/**
 * F024: Deterministic chapter update detection comparing local vs remote chapter lists.
 */
export function detectChapterUpdates(localChapters, remoteChapters) {
  const localList = Array.isArray(localChapters) ? localChapters : [];
  const remoteList = Array.isArray(remoteChapters) ? remoteChapters : [];
  if (remoteList.length === 0) {
    return { newChapterCount: 0, latestChapterTitle: localList[localList.length - 1]?.title ?? '' };
  }
  const lastRemote = remoteList[remoteList.length - 1];
  const latestChapterTitle = lastRemote?.title ?? '';
  if (localList.length === 0) {
    return { newChapterCount: remoteList.length, latestChapterTitle };
  }
  const lastLocal = localList[localList.length - 1];
  const lastLocalNorm = normalizeChapterTitle(lastLocal?.title ?? '');
  const lastRemoteNorm = normalizeChapterTitle(latestChapterTitle);
  if (
    remoteList.length === localList.length &&
    ((lastLocal?.url && lastLocal.url === lastRemote?.url) || (lastLocalNorm && lastLocalNorm === lastRemoteNorm))
  ) {
    return { newChapterCount: 0, latestChapterTitle };
  }
  // Find where local last chapter sits in remote list
  let matchedIdx = -1;
  for (let i = remoteList.length - 1; i >= 0; i--) {
    const rc = remoteList[i];
    if ((lastLocal?.url && rc?.url === lastLocal.url) ||
        (lastLocalNorm && normalizeChapterTitle(rc?.title ?? '') === lastLocalNorm)) {
      matchedIdx = i;
      break;
    }
  }
  if (matchedIdx >= 0) {
    return { newChapterCount: Math.max(0, remoteList.length - 1 - matchedIdx), latestChapterTitle };
  }
  return { newChapterCount: Math.max(0, remoteList.length - localList.length), latestChapterTitle };
}

/**
 * F024: Score a source switch candidate by title/author match, chapter count completeness, and latest chapter presence.
 */
export function scoreSourceSwitchCandidate(targetTitle, targetAuthor, candidate) {
  if (!candidate) return 0;
  let score = 0;
  const normTargetTitle = normalizeBookIdentityPart(targetTitle || '');
  const normCandTitle = normalizeBookIdentityPart(candidate.title || '');
  if (normTargetTitle && normTargetTitle === normCandTitle) score += 50;
  else if (normTargetTitle && normCandTitle.includes(normTargetTitle)) score += 25;

  const normTargetAuthor = normalizeBookIdentityPart(targetAuthor || '');
  const normCandAuthor = normalizeBookIdentityPart(candidate.author || '');
  if (normTargetAuthor && normTargetAuthor === normCandAuthor) score += 25;
  else if (normTargetAuthor && normCandAuthor.includes(normTargetAuthor)) score += 12;

  const chCount = Math.max(0, Number(candidate.chapterCount ?? 0));
  score += Math.min(20, chCount / 100);
  if ((candidate.latestChapterTitle || '').trim().length > 0) score += 5;
  return Math.round(score * 100) / 100;
}

/**
 * F025: Deterministic TTS sleep timer ticker (supports countdown and end_of_chapter).
 */
export function tickSleepTimer(state, nowMs, currentChapterIndex, chapterJustCompleted = false) {
  if (!state || state.mode === 'off') {
    return {
      state: { mode: 'off', remainingSec: 0, targetEndMs: 0, stopAfterChapterIndex: -1 },
      shouldPause: false,
    };
  }
  if (state.mode === 'end_of_chapter') {
    const targetCh = Number(state.stopAfterChapterIndex ?? -1);
    if (chapterJustCompleted && (targetCh < 0 || Number(currentChapterIndex ?? 0) >= targetCh)) {
      return {
        state: { mode: 'off', remainingSec: 0, targetEndMs: 0, stopAfterChapterIndex: -1 },
        shouldPause: true,
      };
    }
    return {
      state: {
        mode: 'end_of_chapter',
        remainingSec: 0,
        targetEndMs: 0,
        stopAfterChapterIndex: targetCh,
      },
      shouldPause: false,
    };
  }
  const remainingMs = Math.max(0, Number(state.targetEndMs ?? 0) - Number(nowMs ?? 0));
  if (remainingMs <= 0) {
    return {
      state: { mode: 'off', remainingSec: 0, targetEndMs: 0, stopAfterChapterIndex: -1 },
      shouldPause: true,
    };
  }
  return {
    state: {
      mode: state.mode,
      remainingSec: Math.ceil(remainingMs / 1000),
      targetEndMs: Number(state.targetEndMs ?? 0),
      stopAfterChapterIndex: -1,
    },
    shouldPause: false,
  };
}

/**
 * F025: Locate TTS sentence range on paginated chapter char-offset ranges.
 */
export function locateSentenceOnPages(pageRanges, sentenceStart, sentenceEnd) {
  if (!Array.isArray(pageRanges) || pageRanges.length === 0) {
    return { pageIndex: 0, highlightStart: 0, highlightEnd: 0 };
  }
  const sStart = Math.max(0, Number(sentenceStart ?? 0));
  const sEnd = Math.max(sStart, Number(sentenceEnd ?? sStart));
  for (let i = 0; i < pageRanges.length; i++) {
    const p = pageRanges[i];
    const pStart = Number(p.startCharOffset ?? 0);
    const pEnd = Number(p.endCharOffset ?? pStart);
    const pIdx = Number(p.pageIndex ?? i);
    if (sStart < pEnd && sEnd > pStart) {
      return {
        pageIndex: pIdx,
        highlightStart: Math.max(pStart, sStart),
        highlightEnd: Math.min(pEnd, sEnd),
      };
    }
  }
  if (sStart >= Number(pageRanges[pageRanges.length - 1].endCharOffset ?? 0)) {
    const last = pageRanges[pageRanges.length - 1];
    const pIdx = Number(last.pageIndex ?? pageRanges.length - 1);
    return { pageIndex: pIdx, highlightStart: Number(last.startCharOffset ?? 0), highlightEnd: Number(last.endCharOffset ?? 0) };
  }
  const first = pageRanges[0];
  return { pageIndex: Number(first.pageIndex ?? 0), highlightStart: Number(first.startCharOffset ?? 0), highlightEnd: Number(first.endCharOffset ?? 0) };
}

/**
 * F025: Normalize selected text for dictionary/encyclopedia lookup.
 */
export function normalizeLookupQuery(rawText) {
  const collapsed = String(rawText ?? '').replace(/\s+/g, ' ').trim();
  const stripped = collapsed
    .replace(/^[\s\u3000.,;:!?'"“”‘’()（）【】\[\]{}<>《》、。，；：！？…—\-]+/, '')
    .replace(/[\s\u3000.,;:!?'"“”‘’()（）【】\[\]{}<>《》、。，；：！？…—\-]+$/, '')
    .trim();
  return stripped.slice(0, 64);
}

/**
 * F025: Format all books' active bookmarks and highlight notes into a single Markdown archive.
 */
export function formatAllBooksAnnotationsMarkdown(items, exportedDateLabel = '2026-11-28') {
  const activeBooks = [];
  let totalBookmarks = 0;
  let totalHighlights = 0;
  for (const item of Array.isArray(items) ? items : []) {
    const bms = (item?.bookmarks ?? [])
      .filter((b) => !b.deleted)
      .sort((a, b) => (a.chapterIndex - b.chapterIndex) || ((a.charOffset ?? 0) - (b.charOffset ?? 0)));
    const hls = (item?.highlights ?? [])
      .filter((h) => !h.deleted)
      .sort((a, b) => (a.chapterIndex - b.chapterIndex) || ((a.startCharOffset ?? 0) - (b.startCharOffset ?? 0)));
    if (bms.length === 0 && hls.length === 0) continue;
    totalBookmarks += bms.length;
    totalHighlights += hls.length;
    activeBooks.push({
      bookTitle: item.bookTitle || '未命名书籍',
      bookAuthor: item.bookAuthor || '',
      bookmarks: bms,
      highlights: hls,
    });
  }

  const lines = [
    '# OmniReader 全部笔记归档',
    '',
    `- 导出日期：${exportedDateLabel}`,
    `- 书籍总数：${activeBooks.length}`,
    `- 书签总数：${totalBookmarks}`,
    `- 划线批注总数：${totalHighlights}`,
    '',
  ];

  for (const book of activeBooks) {
    const heading = book.bookAuthor
      ? `## 《${book.bookTitle}》 · ${book.bookAuthor}`
      : `## 《${book.bookTitle}》`;
    lines.push(heading, '');
    if (book.highlights.length > 0) {
      lines.push('### 划线与批注', '');
      for (const h of book.highlights) {
        const ch = h.chapterTitle || `第 ${(h.chapterIndex ?? 0) + 1} 章`;
        lines.push(`- **[${ch}]** (${h.color || 'yellow'}) > ${h.quoteText || ''}`);
        if (h.noteText && String(h.noteText).trim().length > 0) {
          lines.push(`  - 想法：${String(h.noteText).trim()}`);
        }
      }
      lines.push('');
    }
    if (book.bookmarks.length > 0) {
      lines.push('### 书签', '');
      for (const b of book.bookmarks) {
        const ch = b.chapterTitle || `第 ${(b.chapterIndex ?? 0) + 1} 章`;
        lines.push(`- **[${ch}]** ${b.snippet || ''}`);
      }
      lines.push('');
    }
  }
  return lines.join('\n').trimEnd() + '\n';
}

/**
 * F026: Sanitize uploaded/downloaded book filename, reject path traversal and unsupported extensions.
 */
export function sanitizeTransferFilename(rawName) {
  const cleaned = String(rawName ?? '').replace(/[\u0000-\u001F\u007F]/g, '').trim();
  if (!cleaned) {
    return { valid: false, safeName: '', extension: '', format: null, reason: 'empty' };
  }
  const segments = cleaned.split(/[\\/]+/);
  for (const seg of segments) {
    if (seg === '..') {
      return { valid: false, safeName: '', extension: '', format: null, reason: 'path_traversal' };
    }
  }
  let baseName = '';
  for (let i = segments.length - 1; i >= 0; i--) {
    if (segments[i].trim().length > 0) {
      baseName = segments[i].trim();
      break;
    }
  }
  if (!baseName || baseName === '.' || baseName === '..') {
    return { valid: false, safeName: '', extension: '', format: null, reason: 'invalid_filename' };
  }
  const normalized = typeof baseName.normalize === 'function' ? baseName.normalize('NFC') : baseName;
  const lowerNormalized = normalized.toLowerCase();
  let ext = '';
  let rawStem = '';
  let format = null;
  if (lowerNormalized.endsWith('.fb2.zip') && normalized.length > 8) {
    ext = 'fb2.zip';
    rawStem = normalized.slice(0, normalized.length - 8);
    format = 'FB2';
  } else {
    const dotIdx = normalized.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx === normalized.length - 1) {
      return { valid: false, safeName: '', extension: '', format: null, reason: 'unsupported_extension' };
    }
    ext = normalized.slice(dotIdx + 1).toLowerCase();
    rawStem = normalized.slice(0, dotIdx);
    if (ext === 'epub') format = 'EPUB';
    else if (ext === 'mobi' || ext === 'prc') format = 'MOBI';
    else if (ext === 'azw3' || ext === 'azw') format = 'AZW3';
    else if (ext === 'fb2') format = 'FB2';
    else if (ext === 'txt') format = 'TXT';
    else if (ext === 'pdf') format = 'PDF';
    else {
      return { valid: false, safeName: '', extension: '', format: null, reason: 'unsupported_extension' };
    }
  }
  const safeStem = rawStem
    .replace(/[<>:"|?*]/g, '_')
    .replace(/\s+/g, ' ')
    .replace(/^\.+/, '')
    .trim()
    .slice(0, 180);
  if (!safeStem) {
    return { valid: false, safeName: '', extension: '', format: null, reason: 'invalid_filename' };
  }
  return {
    valid: true,
    safeName: `${safeStem}.${ext}`,
    extension: ext,
    format,
  };
}

function normalizeUrlPathSegments(rawPath) {
  const leadingSlash = rawPath.startsWith('/');
  const trailingSlash = rawPath.endsWith('/') && rawPath.length > 1;
  const parts = rawPath.split('/');
  const stack = [];
  for (const part of parts) {
    if (part === '' || part === '.') continue;
    if (part === '..') {
      if (stack.length > 0) stack.pop();
    } else {
      stack.push(part);
    }
  }
  let out = (leadingSlash ? '/' : '') + stack.join('/');
  if (trailingSlash && !out.endsWith('/')) {
    out += '/';
  }
  return out || '/';
}

/**
 * F026: Resolve OPDS relative/root/protocol-relative href against baseUrl deterministically.
 */
export function resolveOpdsUrl(baseUrl, href) {
  const target = String(href ?? '').trim();
  if (!target) return '';
  if (/^https?:\/\//i.test(target)) return target;
  const base = String(baseUrl ?? '').trim();
  const m = /^([a-zA-Z][a-zA-Z0-9+.-]*):\/\/([^/?#]*)([^?#]*)/.exec(base);
  if (!m) return target;
  const scheme = m[1].toLowerCase();
  const authority = m[2];
  const basePath = m[3] || '/';
  if (target.startsWith('//')) {
    return `${scheme}:${target}`;
  }
  let pathPart = target;
  let suffix = '';
  const qIdx = target.indexOf('?');
  const hIdx = target.indexOf('#');
  const splitIdx =
    qIdx >= 0 && hIdx >= 0 ? Math.min(qIdx, hIdx) : qIdx >= 0 ? qIdx : hIdx;
  if (splitIdx >= 0) {
    pathPart = target.slice(0, splitIdx);
    suffix = target.slice(splitIdx);
  }
  if (!pathPart) {
    return `${scheme}://${authority}${basePath}${suffix}`;
  }
  if (pathPart.startsWith('/')) {
    return `${scheme}://${authority}${normalizeUrlPathSegments(pathPart)}${suffix}`;
  }
  const baseDir = basePath.endsWith('/')
    ? basePath
    : basePath.slice(0, basePath.lastIndexOf('/') + 1) || '/';
  return `${scheme}://${authority}${normalizeUrlPathSegments(baseDir + pathPart)}${suffix}`;
}

/**
 * F026: Expand OpenSearch / OPDS search template URL with UTF-8 URL-encoded query.
 */
export function expandOpdsSearchTemplate(templateUrl, query) {
  const tpl = String(templateUrl ?? '').trim();
  if (!tpl) return '';
  const encoded = encodeURIComponent(String(query ?? '').trim());
  if (/\{searchTerms\??\}/.test(tpl)) {
    return tpl
      .replace(/\{searchTerms\??\}/g, encoded)
      .replace(/[&?][A-Za-z0-9_.-]+=\{[^}]+\?\}/g, '')
      .replace(/\{[^}]+\?\}/g, '');
  }
  return `${tpl}${tpl.includes('?') ? '&' : '?'}q=${encoded}`;
}

/**
 * F026: Classify OPDS 1.2 <link> elements into navigation, acquisition, image, next, search, or other.
 */
export function classifyOpdsLink(rel, type, href) {
  const relLower = String(rel ?? '').trim().toLowerCase();
  const typeLower = String(type ?? '').trim().toLowerCase();
  const hrefLower = String(href ?? '').trim().toLowerCase();

  const detectFormat = () => {
    if (typeLower.includes('application/epub+zip') || typeLower.includes('application/epub')) return 'epub';
    if (typeLower.includes('application/vnd.amazon.ebook') || typeLower.includes('application/x-mobi8-ebook')) return 'azw3';
    if (typeLower.includes('application/x-mobipocket-ebook')) return 'mobi';
    if (typeLower.includes('application/x-fictionbook+xml') || typeLower.includes('application/x-zip-compressed-fb2')) return 'fb2';
    if (typeLower.includes('application/pdf')) return 'pdf';
    if (typeLower.includes('text/plain')) return 'txt';
    const pathOnly = hrefLower.split(/[?#]/)[0];
    if (pathOnly.endsWith('.epub')) return 'epub';
    if (pathOnly.endsWith('.azw3') || pathOnly.endsWith('.azw')) return 'azw3';
    if (pathOnly.endsWith('.mobi') || pathOnly.endsWith('.prc')) return 'mobi';
    if (pathOnly.endsWith('.fb2') || pathOnly.endsWith('.fb2.zip')) return 'fb2';
    if (pathOnly.endsWith('.pdf')) return 'pdf';
    if (pathOnly.endsWith('.txt')) return 'txt';
    return null;
  };

  if (relLower === 'next') {
    return { kind: 'next', format: null };
  }
  if (relLower === 'search' || typeLower.includes('application/opensearchdescription+xml')) {
    return { kind: 'search', format: null };
  }
  if (
    relLower === 'http://opds-spec.org/image' ||
    relLower === 'http://opds-spec.org/image/thumbnail' ||
    relLower === 'x-stanza-cover-image' ||
    relLower === 'x-stanza-cover-image-thumbnail' ||
    relLower.includes('/image') ||
    typeLower.startsWith('image/')
  ) {
    return { kind: 'image', format: null };
  }
  if (relLower.startsWith('http://opds-spec.org/acquisition') || relLower === 'acquisition') {
    return { kind: 'acquisition', format: detectFormat() };
  }
  if (
    relLower === 'subsection' ||
    relLower === 'start' ||
    relLower === 'up' ||
    relLower.startsWith('http://opds-spec.org/sort/') ||
    relLower.startsWith('http://opds-spec.org/facet') ||
    typeLower.includes('application/atom+xml')
  ) {
    return { kind: 'navigation', format: null };
  }
  return { kind: 'other', format: null };
}

function splitScopeTokens(rawScope) {
  return String(rawScope ?? '')
    .split(/[,，;；]+/)
    .map((s) => s.trim().toLowerCase())
    .filter((s) => s.length > 0);
}

function matchesScopeTokens(tokens, context) {
  if (tokens.length === 0) return false;
  const candidates = [
    String(context?.bookTitle ?? '').trim().toLowerCase(),
    String(context?.bookId ?? '').trim().toLowerCase(),
    String(context?.sourceId ?? '').trim().toLowerCase(),
  ].filter((c) => c.length > 0);
  if (candidates.length === 0) return false;
  for (const tok of tokens) {
    for (const cand of candidates) {
      if (cand === tok || cand.includes(tok)) {
        return true;
      }
    }
  }
  return false;
}

/**
 * F027: Apply enabled replace rules while strictly preserving [[OMNI_IMG:...]] anchors
 * and safely skipping malformed regex patterns.
 */
export function applyReplaceRulesToText(text, rules, context = {}) {
  const source = String(text ?? '');
  if (!source || !Array.isArray(rules) || rules.length === 0) {
    return { text: source, appliedCount: 0, invalidRuleIds: [] };
  }
  const target = context?.target === 'title' ? 'title' : 'content';
  const active = rules
    .filter((r) => {
      if (!r || !r.enabled || r.deleted || !r.pattern) return false;
      if (target === 'title' && !r.applyToTitle) return false;
      if (target === 'content' && !r.applyToContent) return false;
      const scopeTokens = splitScopeTokens(r.scope);
      if (scopeTokens.length > 0 && !matchesScopeTokens(scopeTokens, context)) return false;
      const excludeTokens = splitScopeTokens(r.excludeScope);
      if (excludeTokens.length > 0 && matchesScopeTokens(excludeTokens, context)) return false;
      return true;
    })
    .slice()
    .sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0) || String(a.id ?? '').localeCompare(String(b.id ?? '')));

  if (active.length === 0) {
    return { text: source, appliedCount: 0, invalidRuleIds: [] };
  }

  // Isolate [[OMNI_IMG:...]] tokens into protected segments so user regex never corrupts EPUB illustrations
  const segments = [];
  const imgRe = /\[\[OMNI_IMG:[^\]]*\]\]/g;
  let lastIdx = 0;
  let m;
  while ((m = imgRe.exec(source)) !== null) {
    if (m.index > lastIdx) {
      segments.push({ text: source.slice(lastIdx, m.index), protected: false });
    }
    segments.push({ text: m[0], protected: true });
    lastIdx = m.index + m[0].length;
  }
  if (lastIdx < source.length) {
    segments.push({ text: source.slice(lastIdx), protected: false });
  }

  const invalidRuleIds = [];
  let appliedCount = 0;

  for (const rule of active) {
    const replacement = String(rule.replacement ?? '');
    if (rule.isRegex) {
      let re;
      try {
        re = new RegExp(String(rule.pattern), 'gm');
      } catch (_err) {
        invalidRuleIds.push(String(rule.id ?? rule.name ?? 'unknown'));
        continue;
      }
      let changed = false;
      for (const seg of segments) {
        if (seg.protected || seg.text.length === 0) continue;
        const next = seg.text.replace(re, replacement);
        if (next !== seg.text) {
          seg.text = next;
          changed = true;
        }
      }
      if (changed) appliedCount++;
    } else {
      const needle = String(rule.pattern);
      let changed = false;
      for (const seg of segments) {
        if (seg.protected || seg.text.length === 0 || !seg.text.includes(needle)) continue;
        seg.text = seg.text.split(needle).join(replacement);
        changed = true;
      }
      if (changed) appliedCount++;
    }
  }

  return {
    text: segments.map((s) => s.text).join(''),
    appliedCount,
    invalidRuleIds,
  };
}

/**
 * F027: Parse replace rules JSON (array or single object, with alias normalization).
 */
export function parseReplaceRulesJson(rawJson, nowMs = Date.now()) {
  let parsed;
  try {
    parsed = JSON.parse(String(rawJson ?? ''));
  } catch (_err) {
    return { rules: [], rejectedCount: 1 };
  }
  const items = Array.isArray(parsed) ? parsed : (parsed && typeof parsed === 'object' ? [parsed] : []);
  const rules = [];
  let rejectedCount = 0;
  for (let i = 0; i < items.length; i++) {
    const item = items[i];
    if (!item || typeof item !== 'object') {
      rejectedCount++;
      continue;
    }
    const pattern = String(item.pattern ?? '');
    const name = String(item.name ?? '').trim() || pattern.slice(0, 24).trim();
    if (!pattern || !name) {
      rejectedCount++;
      continue;
    }
    const rawId = item.id !== undefined && item.id !== null && String(item.id).trim().length > 0
      ? String(item.id).trim()
      : `rr_${nowMs}_${i}`;
    const enabled = item.enabled !== undefined
      ? Boolean(item.enabled)
      : (item.isEnabled !== undefined ? Boolean(item.isEnabled) : true);
    const applyToTitle = item.applyToTitle !== undefined
      ? Boolean(item.applyToTitle)
      : Boolean(item.scopeTitle ?? false);
    const applyToContent = item.applyToContent !== undefined
      ? Boolean(item.applyToContent)
      : (item.scopeContent !== undefined ? Boolean(item.scopeContent) : true);
    const sortOrder = Number.isFinite(Number(item.sortOrder ?? item.order))
      ? Math.trunc(Number(item.sortOrder ?? item.order))
      : i;
    rules.push({
      id: rawId,
      name,
      groupName: String(item.groupName ?? item.group ?? '').trim(),
      pattern,
      replacement: String(item.replacement ?? ''),
      isRegex: item.isRegex !== undefined ? Boolean(item.isRegex) : true,
      enabled,
      scope: String(item.scope ?? '').trim(),
      excludeScope: String(item.excludeScope ?? '').trim(),
      applyToTitle,
      applyToContent,
      sortOrder,
      createdAt: Number(item.createdAt ?? nowMs),
      updatedAt: Number(item.updatedAt ?? nowMs),
      deleted: Boolean(item.deleted ?? false),
    });
  }
  return { rules, rejectedCount };
}

const VALID_BUILTIN_THEMES = new Set(['light', 'sepia', 'green', 'dark']);
const CUSTOM_THEME_WIRE_RE = /^custom:[a-zA-Z0-9_-]{1,64}$/;
const HEX_COLOR_RE = /^#([0-9A-Fa-f]{6})$/;

export function isValidThemeWire(rawTheme) {
  if (typeof rawTheme !== 'string') return false;
  return VALID_BUILTIN_THEMES.has(rawTheme) || CUSTOM_THEME_WIRE_RE.test(rawTheme);
}

export function sanitizeThemeWire(rawTheme) {
  return isValidThemeWire(rawTheme) ? rawTheme : 'sepia';
}

function parseHexRgb(hex) {
  const m = HEX_COLOR_RE.exec(String(hex ?? '').trim());
  if (!m) return null;
  const val = parseInt(m[1], 16);
  return {
    r: (val >> 16) & 0xff,
    g: (val >> 8) & 0xff,
    b: val & 0xff,
  };
}

function relativeLuminance(rgb) {
  const channel = (c) => {
    const s = c / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * channel(rgb.r) + 0.7152 * channel(rgb.g) + 0.0722 * channel(rgb.b);
}

/**
 * F028: WCAG 2.1 contrast ratio `(L1 + 0.05) / (L2 + 0.05)` rounded to 2 decimal places.
 */
export function computeContrastRatio(fgHex, bgHex) {
  const fg = parseHexRgb(fgHex);
  const bg = parseHexRgb(bgHex);
  if (!fg || !bg) return 1.0;
  const l1 = relativeLuminance(fg);
  const l2 = relativeLuminance(bg);
  const lighter = Math.max(l1, l2);
  const darker = Math.min(l1, l2);
  return Math.round(((lighter + 0.05) / (darker + 0.05)) * 100) / 100;
}

const URL_OR_EMAIL_RE = /(?:https?:\/\/|www\.)\S+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/gi;
const BRACKETED_NOTE_RE = /[（(\[【]\s*(?:PS|P\.S\.|注|作者有话说|作者说|题外话)\s*[:：]?[^）)\]】]*[）)\]】]/gi;
const SYMBOL_ONLY_LINE_RE = /^[\s\-_=*~·•—–+=#@$%^&|\\/.,:;!?<>《》「」『』【】()\[\]{}…]+$/;

/**
 * F028: Filter TTS narration text according to TtsSkipRuleConfig without altering visual reading content.
 */
export function applyTtsSkipRules(text, config = {}) {
  let working = String(text ?? '');
  if (!working) return '';
  const skipNotes = config?.skipBracketedNotes !== false;
  const skipUrls = config?.skipUrlsAndEmails !== false;
  const skipSymbols = config?.skipSymbolOnlyLines !== false;
  const customPatterns = Array.isArray(config?.customSkipPatterns) ? config.customSkipPatterns : [];

  if (skipUrls) {
    working = working.replace(URL_OR_EMAIL_RE, '');
  }
  if (skipNotes) {
    working = working.replace(BRACKETED_NOTE_RE, '');
  }
  for (const rawPat of customPatterns) {
    const pat = String(rawPat ?? '');
    if (!pat) continue;
    try {
      const re = new RegExp(pat, 'gm');
      working = working.replace(re, '');
    } catch (_err) {
      // Safely ignore malformed custom regex
    }
  }

  const lines = working.replace(/\r\n/g, '\n').split('\n');
  const kept = [];
  for (const rawLine of lines) {
    const collapsed = rawLine.replace(/[ \t]{2,}/g, ' ').trim();
    if (!collapsed) continue;
    if (skipSymbols && SYMBOL_ONLY_LINE_RE.test(collapsed)) continue;
    kept.push(collapsed);
  }
  return kept.join('\n');
}

function shiftDateKeyUtc(dateKey, deltaDays) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateKey ?? ''));
  if (!m) return dateKey;
  const dt = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]) + deltaDays));
  const y = String(dt.getUTCFullYear()).padStart(4, '0');
  const mo = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const d = String(dt.getUTCDate()).padStart(2, '0');
  return `${y}-${mo}-${d}`;
}

export function classifyHeatmapLevel(durationSec) {
  const sec = Math.max(0, Math.floor(Number(durationSec ?? 0)));
  if (sec <= 0) return 0;
  const mins = Math.floor(sec / 60);
  if (mins >= 60) return 4;
  if (mins >= 30) return 3;
  if (mins >= 15) return 2;
  return 1;
}

/**
 * F028: Build deterministic continuous reading heatmap grid & streak summary.
 */
export function buildReadingHeatmap(sessions, endDateKey, daysCount = 84) {
  const safeDays = Math.max(1, Math.min(366, Math.floor(Number(daysCount ?? 84))));
  const durationByDate = new Map();
  const booksByDate = new Map();

  for (const s of (Array.isArray(sessions) ? sessions : [])) {
    if (!s || !s.dateKey) continue;
    const sec = Math.max(0, Math.floor(Number(s.durationSec ?? 0)));
    if (sec <= 0) continue;
    const dk = String(s.dateKey);
    durationByDate.set(dk, (durationByDate.get(dk) ?? 0) + sec);
    let bset = booksByDate.get(dk);
    if (!bset) {
      bset = new Set();
      booksByDate.set(dk, bset);
    }
    if (s.bookId) bset.add(String(s.bookId));
  }

  const cells = [];
  let totalActiveDays = 0;
  let totalDurationSec = 0;
  let longestStreakDays = 0;
  let runningStreak = 0;

  for (let i = safeDays - 1; i >= 0; i--) {
    const dk = shiftDateKeyUtc(endDateKey, -i);
    const sec = durationByDate.get(dk) ?? 0;
    const bookCount = booksByDate.get(dk)?.size ?? 0;
    const level = classifyHeatmapLevel(sec);
    cells.push({ dateKey: dk, durationSec: sec, level, bookCount });
    if (sec > 0) {
      totalActiveDays += 1;
      totalDurationSec += sec;
      runningStreak += 1;
      if (runningStreak > longestStreakDays) {
        longestStreakDays = runningStreak;
      }
    } else {
      runningStreak = 0;
    }
  }

  let currentStreakDays = 0;
  for (let i = cells.length - 1; i >= 0; i--) {
    if (cells[i].durationSec > 0) {
      currentStreakDays += 1;
    } else {
      break;
    }
  }

  return {
    totalActiveDays,
    longestStreakDays,
    currentStreakDays,
    totalDurationSec,
    cells,
  };
}
