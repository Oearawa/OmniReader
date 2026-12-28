export interface BookSearchHit {
  chapterIndex: number;
  chapterTitle: string;
  charOffset: number;
  snippet: string;
  matchStart: number;
  matchLength: number;
  approxChapterRatio: number;
}

export interface SearchSnippet {
  snippet: string;
  matchStart: number;
  matchLength: number;
}

export interface SearchableChapterText {
  chapterIndex: number;
  chapterTitle: string;
  text: string;
}

function normalizeSnippetSegment(segment: string): string {
  return segment.replace(/[\r\n\t]+/g, ' ');
}

export function buildSearchSnippet(
  text: string,
  matchIndex: number,
  matchLength: number,
  contextRadius: number = 24,
): SearchSnippet {
  if (matchIndex < 0 || matchLength <= 0 || matchIndex >= text.length) {
    return { snippet: '', matchStart: 0, matchLength: 0 };
  }
  const safeEnd = Math.min(text.length, matchIndex + matchLength);
  const clipStart = Math.max(0, matchIndex - contextRadius);
  const clipEnd = Math.min(text.length, safeEnd + contextRadius);

  const prefixRaw = normalizeSnippetSegment(text.slice(clipStart, matchIndex));
  const matchRaw = normalizeSnippetSegment(text.slice(matchIndex, safeEnd));
  const suffixRaw = normalizeSnippetSegment(text.slice(safeEnd, clipEnd));

  const leftEllipsis = clipStart > 0 ? '…' : '';
  const rightEllipsis = clipEnd < text.length ? '…' : '';
  const snippet = `${leftEllipsis}${prefixRaw}${matchRaw}${suffixRaw}${rightEllipsis}`;
  const matchStart = leftEllipsis.length + prefixRaw.length;
  return {
    snippet,
    matchStart,
    matchLength: matchRaw.length,
  };
}

export function searchChaptersText(
  chapters: SearchableChapterText[],
  query: string,
  limit: number = 500,
  isCancelled?: () => boolean,
): BookSearchHit[] {
  const trimmed = query.trim();
  const maxHits = limit > 0 ? Math.floor(limit) : 500;
  if (trimmed.length === 0 || chapters.length === 0) {
    return [];
  }
  const needleLower = trimmed.toLowerCase();
  const needleLen = trimmed.length;
  const hits: BookSearchHit[] = [];

  for (let cIdx = 0; cIdx < chapters.length; cIdx++) {
    if (hits.length >= maxHits || (isCancelled !== undefined && isCancelled())) {
      break;
    }
    const ch = chapters[cIdx];
    const haystack = ch.text;
    if (haystack.length === 0) {
      continue;
    }
    const chapterTitle = ch.chapterTitle.trim().length > 0 ? ch.chapterTitle : `第 ${ch.chapterIndex + 1} 章`;
    const totalLen = Math.max(1, haystack.length);
    const haystackLower = haystack.toLowerCase();

    let searchFrom = 0;
    while (searchFrom <= haystackLower.length - needleLower.length && hits.length < maxHits) {
      if (isCancelled !== undefined && isCancelled()) {
        break;
      }
      const idx = haystackLower.indexOf(needleLower, searchFrom);
      if (idx < 0) {
        break;
      }
      const snip = buildSearchSnippet(haystack, idx, needleLen, 24);
      hits.push({
        chapterIndex: ch.chapterIndex,
        chapterTitle,
        charOffset: idx,
        snippet: snip.snippet,
        matchStart: snip.matchStart,
        matchLength: snip.matchLength,
        approxChapterRatio: Math.max(0, Math.min(1, idx / totalLen)),
      });
      searchFrom = idx + Math.max(1, needleLower.length);
    }
  }
  return hits;
}
