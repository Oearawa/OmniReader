export interface EpubFootnoteEntry {
  id: string;
  label: string;
  content: string;
  chapterIndex: number;
}

export interface EpubInternalLink {
  rawHref: string;
  label: string;
  anchorId: string | null;
}

export interface EpubInternalLinkTarget {
  rawHref: string;
  targetHref: string;
  anchorId: string | null;
  resolvedChapterIndex: number;
}

const CIRCLED_NUMS: string = '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳';

function isExternalHref(href: string): boolean {
  const lower = href.toLowerCase();
  return lower.startsWith('http://') ||
    lower.startsWith('https://') ||
    lower.startsWith('mailto:') ||
    lower.startsWith('tel:') ||
    lower.startsWith('javascript:');
}

function normalizeHrefFileName(path: string): string {
  const qIdx = path.indexOf('?');
  const noQuery = (qIdx >= 0 ? path.substring(0, qIdx) : path).replace(/\\/g, '/');
  const slash = noQuery.lastIndexOf('/');
  return slash >= 0 ? noQuery.substring(slash + 1) : noQuery;
}

function extractTrailingDigits(raw: string): string {
  let i = raw.length - 1;
  while (i >= 0 && raw.charCodeAt(i) >= 48 && raw.charCodeAt(i) <= 57) {
    i -= 1;
  }
  return i < raw.length - 1 ? raw.substring(i + 1) : '';
}

function buildFootnoteLabel(id: string, fallbackIndex: number): string {
  const digits = extractTrailingDigits(id);
  return digits.length > 0 ? `注 ${digits}` : `注 ${fallbackIndex}`;
}

function stripHtmlToPlainText(raw: string): string {
  return raw
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, '\'')
    .replace(/&apos;/g, '\'')
    .replace(/\s+/g, ' ')
    .trim();
}

function extractAttrValue(attrs: string, pattern: RegExp): string {
  const m = pattern.exec(attrs);
  return m !== null && m[1] !== undefined ? m[1] : '';
}

export function extractFootnotesFromHtml(html: string, chapterIndex: number = 0): EpubFootnoteEntry[] {
  if (!html || html.trim().length === 0) {
    return [];
  }
  const seenIds = new Set<string>();
  const results: EpubFootnoteEntry[] = [];
  const idPattern = /\bid\s*=\s*["']([^"']+)["']/i;
  const classPattern = /\bclass\s*=\s*["']([^"']+)["']/i;
  const epubTypePattern = /\b(?:epub:)?type\s*=\s*["']([^"']+)["']/i;

  const addEntry = (id: string, rawInner: string): void => {
    const cleanId = id.trim();
    const key = cleanId.toLowerCase();
    if (cleanId.length === 0 || seenIds.has(key)) {
      return;
    }
    const plain = stripHtmlToPlainText(rawInner);
    if (plain.length === 0) {
      return;
    }
    seenIds.add(key);
    results.push({
      id: cleanId,
      label: buildFootnoteLabel(cleanId, results.length + 1),
      content: plain,
      chapterIndex,
    });
  };

  const asideRe = /<aside\b([^>]*)>([\s\S]*?)<\/aside>/gi;
  let match: RegExpExecArray | null = asideRe.exec(html);
  while (match !== null) {
    const attrs = match[1] ?? '';
    const body = match[2] ?? '';
    const epubType = extractAttrValue(attrs, epubTypePattern).toLowerCase();
    const cls = extractAttrValue(attrs, classPattern).toLowerCase();
    const id = extractAttrValue(attrs, idPattern);
    const lowerId = id.toLowerCase();
    const isNote = epubType.includes('footnote') ||
      epubType.includes('endnote') ||
      epubType.includes('note') ||
      cls.includes('footnote') ||
      cls.includes('endnote') ||
      lowerId.startsWith('fn') ||
      lowerId.startsWith('note');
    if (isNote && id.trim().length > 0) {
      addEntry(id, body);
    }
    match = asideRe.exec(html);
  }

  const blockRe = /<(div|li|p)\b([^>]*)>([\s\S]*?)<\/\1>/gi;
  let blockMatch: RegExpExecArray | null = blockRe.exec(html);
  while (blockMatch !== null) {
    const attrs = blockMatch[2] ?? '';
    const body = blockMatch[3] ?? '';
    const cls = extractAttrValue(attrs, classPattern).toLowerCase();
    const id = extractAttrValue(attrs, idPattern);
    const lowerId = id.toLowerCase();
    const isNote = cls.includes('footnote') ||
      cls.includes('endnote') ||
      lowerId.startsWith('fn') ||
      lowerId.startsWith('footnote') ||
      lowerId.startsWith('endnote') ||
      lowerId.startsWith('note-') ||
      lowerId.startsWith('note_');
    if (isNote && id.trim().length > 0) {
      addEntry(id, body);
    }
    blockMatch = blockRe.exec(html);
  }

  return results;
}

export function extractInternalLinksFromHtml(html: string): EpubInternalLink[] {
  if (!html || html.trim().length === 0) {
    return [];
  }
  const out: EpubInternalLink[] = [];
  const anchorRe = /<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
  let match: RegExpExecArray | null = anchorRe.exec(html);
  while (match !== null) {
    const rawHref = (match[1] ?? '').trim();
    if (rawHref.length > 0 && !isExternalHref(rawHref)) {
      const label = stripHtmlToPlainText(match[2] ?? '');
      const hashIdx = rawHref.indexOf('#');
      const anchorId = hashIdx >= 0 && hashIdx + 1 < rawHref.length
        ? rawHref.substring(hashIdx + 1).trim() || null
        : null;
      out.push({ rawHref, label, anchorId });
    }
    match = anchorRe.exec(html);
  }
  return out;
}

export function resolveInternalLinkTarget(
  rawHref: string,
  currentChapterIndex: number,
  chapterHrefs: string[],
): EpubInternalLinkTarget | null {
  const trimmed = rawHref.trim();
  if (trimmed.length === 0 || isExternalHref(trimmed)) {
    return null;
  }
  const hashIdx = trimmed.indexOf('#');
  const pathPart = hashIdx >= 0 ? trimmed.substring(0, hashIdx).trim() : trimmed;
  const anchorId = hashIdx >= 0 && hashIdx + 1 < trimmed.length
    ? trimmed.substring(hashIdx + 1).trim() || null
    : null;
  if (pathPart.length === 0) {
    const safeIdx = Math.max(0, currentChapterIndex);
    return {
      rawHref: trimmed,
      targetHref: safeIdx < chapterHrefs.length ? chapterHrefs[safeIdx] : '',
      anchorId,
      resolvedChapterIndex: safeIdx,
    };
  }
  const normalizedTarget = normalizeHrefFileName(pathPart).toLowerCase();
  const pathLower = pathPart.toLowerCase();
  for (let i = 0; i < chapterHrefs.length; i++) {
    const clean = chapterHrefs[i].split('#')[0].trim();
    if (
      clean.toLowerCase() === pathLower ||
      normalizeHrefFileName(clean).toLowerCase() === normalizedTarget
    ) {
      return {
        rawHref: trimmed,
        targetHref: chapterHrefs[i],
        anchorId,
        resolvedChapterIndex: i,
      };
    }
  }
  return null;
}

export function findFootnoteReferenceInText(
  selectedText: string,
  footnotes: EpubFootnoteEntry[],
): EpubFootnoteEntry | null {
  const trimmed = selectedText.trim();
  if (trimmed.length === 0 || footnotes.length === 0) {
    return null;
  }
  const lower = trimmed.toLowerCase();

  for (let i = 0; i < footnotes.length; i++) {
    if (footnotes[i].id.toLowerCase() === lower || footnotes[i].label.toLowerCase() === lower) {
      return footnotes[i];
    }
  }

  for (let i = 0; i < trimmed.length; i++) {
    const circledIdx = CIRCLED_NUMS.indexOf(trimmed.charAt(i));
    if (circledIdx >= 0) {
      const numStr = `${circledIdx + 1}`;
      for (let j = 0; j < footnotes.length; j++) {
        if (extractTrailingDigits(footnotes[j].id) === numStr) {
          return footnotes[j];
        }
      }
      if (circledIdx < footnotes.length) {
        return footnotes[circledIdx];
      }
    }
  }

  const markerMatch = /(?:[\[\(（【]\s*(?:注\s*)?([0-9a-zA-Z]+)\s*[\]\)）】]|注\s*([0-9]+))/.exec(trimmed);
  if (markerMatch !== null) {
    const token = ((markerMatch[1] ?? '') || (markerMatch[2] ?? '')).toLowerCase();
    if (token.length > 0) {
      for (let i = 0; i < footnotes.length; i++) {
        const fid = footnotes[i].id.toLowerCase();
        if (
          fid === token ||
          fid === `fn${token}` ||
          fid === `fn-${token}` ||
          fid === `fn_${token}` ||
          fid === `note${token}` ||
          fid === `note-${token}` ||
          extractTrailingDigits(footnotes[i].id) === token
        ) {
          return footnotes[i];
        }
      }
      const num = parseInt(token, 10);
      if (Number.isFinite(num) && num >= 1 && num <= footnotes.length) {
        return footnotes[num - 1];
      }
    }
  }

  if (/^[0-9]{1,3}$/.test(lower)) {
    for (let i = 0; i < footnotes.length; i++) {
      if (extractTrailingDigits(footnotes[i].id) === lower) {
        return footnotes[i];
      }
    }
    const num = parseInt(lower, 10);
    if (Number.isFinite(num) && num >= 1 && num <= footnotes.length) {
      return footnotes[num - 1];
    }
  }

  return null;
}
