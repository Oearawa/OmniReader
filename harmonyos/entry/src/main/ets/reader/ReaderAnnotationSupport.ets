import { pasteboard } from '@kit.BasicServicesKit';
import {
  AnnotationColor,
  BookBookmarkRecord,
  normalizeAnnotationColor,
} from 'core_model';
import {
  PageSpreadSnapshot,
  RenderedLine,
  TypographyConfig,
  resolvePagedColumnMetrics,
} from 'engine_reader';

export interface AnnotationColorOption {
  wireValue: AnnotationColor;
  label: string;
  swatchHex: string;
  fillLightRgba: string;
  fillDarkRgba: string;
  underlineRgba: string;
}

export const ANNOTATION_COLOR_OPTIONS: AnnotationColorOption[] = [
  {
    wireValue: 'yellow',
    label: '鹅黄',
    swatchHex: '#FACC15',
    fillLightRgba: 'rgba(254, 240, 138, 0.36)',
    fillDarkRgba: 'rgba(234, 179, 8, 0.26)',
    underlineRgba: 'rgba(234, 179, 8, 0.78)',
  },
  {
    wireValue: 'blue',
    label: '海蓝',
    swatchHex: '#38BDF8',
    fillLightRgba: 'rgba(186, 230, 253, 0.34)',
    fillDarkRgba: 'rgba(56, 189, 248, 0.25)',
    underlineRgba: 'rgba(27, 136, 238, 0.78)',
  },
  {
    wireValue: 'green',
    label: '青绿',
    swatchHex: '#4ADE80',
    fillLightRgba: 'rgba(187, 247, 208, 0.34)',
    fillDarkRgba: 'rgba(74, 222, 128, 0.25)',
    underlineRgba: 'rgba(34, 197, 94, 0.78)',
  },
  {
    wireValue: 'pink',
    label: '樱粉',
    swatchHex: '#F472B6',
    fillLightRgba: 'rgba(251, 207, 232, 0.34)',
    fillDarkRgba: 'rgba(244, 114, 182, 0.25)',
    underlineRgba: 'rgba(236, 72, 153, 0.78)',
  },
];

export function resolveAnnotationColorOption(raw: string): AnnotationColorOption {
  const norm = normalizeAnnotationColor(raw);
  for (let i = 0; i < ANNOTATION_COLOR_OPTIONS.length; i++) {
    if (ANNOTATION_COLOR_OPTIONS[i].wireValue === norm) {
      return ANNOTATION_COLOR_OPTIONS[i];
    }
  }
  return ANNOTATION_COLOR_OPTIONS[0];
}

export interface LongPressedParagraphTarget {
  chapterIndex: number;
  chapterTitle: string;
  startCharOffset: number;
  endCharOffset: number;
  quoteText: string;
  anchorXVp: number;
  anchorYVp: number;
}

function isWhitespaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\u3000';
}

export function hitTestParagraphOnSpread(
  snapshot: PageSpreadSnapshot | null,
  chapterText: string,
  typography: TypographyConfig,
  canvasWidthVp: number,
  tapXVp: number,
  tapYVp: number,
): LongPressedParagraphTarget | null {
  if (snapshot === null || snapshot.pages.length === 0 || chapterText.length === 0 || canvasWidthVp <= 0) {
    return null;
  }
  const metrics = resolvePagedColumnMetrics(canvasWidthVp, typography.columnCount, typography.paddingHorizontalVp);
  let pageIdx = 0;
  if (metrics.columnCount === 2 && snapshot.pages.length > 1) {
    if (tapXVp >= metrics.spineX) {
      pageIdx = 1;
    }
  }
  const page = snapshot.pages[pageIdx];
  if (page === undefined || page.lines.length === 0) {
    return null;
  }
  const relY = tapYVp - ((typography.safeTopVp ?? 0) + typography.paddingVerticalVp);
  let bestLine: RenderedLine | null = null;
  let bestDist = Number.MAX_VALUE;
  for (let i = 0; i < page.lines.length; i++) {
    const line = page.lines[i];
    const dist = Math.abs(line.y - relY);
    if (dist < bestDist) {
      bestDist = dist;
      bestLine = line;
    }
  }
  if (bestLine === null) {
    return null;
  }
  if (bestDist > typography.fontSizeVp * typography.lineSpacingMultiplier * 3.2) {
    return null;
  }
  const maxIdx = Math.max(0, chapterText.length - 1);
  const midOffset = Math.max(0, Math.min(maxIdx, Math.floor((bestLine.startCharOffset + bestLine.endCharOffset) / 2)));
  let paraStart = midOffset;
  while (paraStart > 0 && chapterText.charAt(paraStart - 1) !== '\n') {
    paraStart--;
  }
  let paraEnd = midOffset;
  while (paraEnd < chapterText.length && chapterText.charAt(paraEnd) !== '\n') {
    paraEnd++;
  }
  while (paraStart < paraEnd && isWhitespaceChar(chapterText.charAt(paraStart))) {
    paraStart++;
  }
  while (paraEnd > paraStart && isWhitespaceChar(chapterText.charAt(paraEnd - 1))) {
    paraEnd--;
  }
  if (paraEnd <= paraStart) {
    const fallback = bestLine.text.trim();
    if (fallback.length === 0) {
      return null;
    }
    return {
      chapterIndex: snapshot.chapterIndex,
      chapterTitle: snapshot.chapterTitle,
      startCharOffset: Math.max(0, bestLine.startCharOffset),
      endCharOffset: Math.max(bestLine.startCharOffset + 1, bestLine.endCharOffset),
      quoteText: fallback,
      anchorXVp: tapXVp,
      anchorYVp: tapYVp,
    };
  }
  const quote = chapterText.slice(paraStart, paraEnd).trim();
  if (quote.length === 0) {
    return null;
  }
  return {
    chapterIndex: snapshot.chapterIndex,
    chapterTitle: snapshot.chapterTitle,
    startCharOffset: paraStart,
    endCharOffset: paraEnd,
    quoteText: quote,
    anchorXVp: tapXVp,
    anchorYVp: tapYVp,
  };
}

export interface SelectionRectVp {
  leftVp: number;
  topVp: number;
  rightVp: number;
  bottomVp: number;
}

function isWordAsciiChar(ch: string): boolean {
  if (ch.length === 0) return false;
  const c = ch.charCodeAt(0);
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || ch === '\'' || ch === '-';
}

function isClauseBoundaryChar(ch: string): boolean {
  return (
    ch === '\n' || ch === '\r' || ch === '。' || ch === '！' || ch === '？' || ch === '；' ||
    ch === '，' || ch === '：' || ch === '、' || ch === '“' || ch === '”' || ch === '‘' ||
    ch === '’' || ch === '（' || ch === '）' || ch === '《' || ch === '》' || ch === '【' ||
    ch === '】' || ch === '…' || ch === '—' || ch === '.' || ch === '!' || ch === '?' ||
    ch === ';' || ch === ',' || ch === ':'
  );
}

function isSentenceEndChar(ch: string): boolean {
  return ch === '\n' || ch === '\r' || ch === '。' || ch === '！' || ch === '？' || ch === '!' || ch === '?' || ch === '.';
}

function charVisualWeight(ch: string): number {
  if (isWhitespaceChar(ch)) return 0.36;
  if (ch.charCodeAt(0) < 0x0080) return 0.54;
  return 1.0;
}

export function estimateCharOffsetInLine(line: RenderedLine, tapRelXVp: number): number {
  const text: string = line.text;
  if (text.length === 0) {
    return Math.max(0, line.startCharOffset);
  }
  let totalWeight: number = 0;
  for (let i = 0; i < text.length; i++) {
    totalWeight += charVisualWeight(text.charAt(i));
  }
  const safeTotal: number = Math.max(0.1, totalWeight);
  const rawLineW: number | undefined = line.isParagraphLastLine === true
    ? (line.contentWidthPx ?? line.targetWidthPx)
    : (line.targetWidthPx ?? line.contentWidthPx);
  const effectiveW: number = Math.max(1, rawLineW !== undefined && rawLineW > 0 ? rawLineW : text.length * 16);
  const rel: number = Math.max(0, Math.min(effectiveW, tapRelXVp - line.x));
  const targetWeight: number = (rel / effectiveW) * safeTotal;
  let acc: number = 0;
  for (let i = 0; i < text.length; i++) {
    const w: number = charVisualWeight(text.charAt(i));
    if (acc + w * 0.5 >= targetWeight) {
      return Math.max(line.startCharOffset, Math.min(Math.max(line.startCharOffset, line.endCharOffset - 1), line.startCharOffset + i));
    }
    acc += w;
  }
  return Math.max(line.startCharOffset, line.endCharOffset - 1);
}

export function hitTestWordOrPhraseOnSpread(
  snapshot: PageSpreadSnapshot | null,
  chapterText: string,
  typography: TypographyConfig,
  canvasWidthVp: number,
  tapXVp: number,
  tapYVp: number,
): LongPressedParagraphTarget | null {
  if (snapshot === null || snapshot.pages.length === 0 || chapterText.length === 0 || canvasWidthVp <= 0) {
    return null;
  }
  const metrics = resolvePagedColumnMetrics(canvasWidthVp, typography.columnCount, typography.paddingHorizontalVp);
  const pageIdx: number = metrics.columnCount === 2 && snapshot.pages.length > 1 && tapXVp >= metrics.spineX ? 1 : 0;
  const page = snapshot.pages[pageIdx];
  if (page === undefined || page.lines.length === 0) {
    return null;
  }
  const colOriginX: number = pageIdx === 1 ? metrics.rightColX : metrics.leftColX;
  const relY: number = tapYVp - ((typography.safeTopVp ?? 0) + typography.paddingVerticalVp);
  let bestLine: RenderedLine | null = null;
  let bestDist: number = Number.MAX_VALUE;
  for (let i = 0; i < page.lines.length; i++) {
    const line = page.lines[i];
    const dist = Math.abs(line.y - relY);
    if (dist < bestDist) {
      bestDist = dist;
      bestLine = line;
    }
  }
  if (bestLine === null || bestDist > typography.fontSizeVp * typography.lineSpacingMultiplier * 3.2) {
    return null;
  }
  const maxIdx: number = Math.max(0, chapterText.length - 1);
  const tappedIdx: number = Math.max(0, Math.min(maxIdx, estimateCharOffsetInLine(bestLine, tapXVp - colOriginX)));
  const ch: string = chapterText.charAt(tappedIdx);

  let selStart: number = tappedIdx;
  let selEnd: number = Math.min(chapterText.length, tappedIdx + 1);
  if (isWordAsciiChar(ch)) {
    while (selStart > 0 && isWordAsciiChar(chapterText.charAt(selStart - 1))) selStart--;
    while (selEnd < chapterText.length && isWordAsciiChar(chapterText.charAt(selEnd))) selEnd++;
  } else if (!isWhitespaceChar(ch) && !isClauseBoundaryChar(ch)) {
    let clauseStart: number = tappedIdx;
    while (clauseStart > 0 && !isClauseBoundaryChar(chapterText.charAt(clauseStart - 1))) clauseStart--;
    let clauseEnd: number = tappedIdx + 1;
    while (clauseEnd < chapterText.length && !isClauseBoundaryChar(chapterText.charAt(clauseEnd))) clauseEnd++;
    while (clauseStart < clauseEnd && isWhitespaceChar(chapterText.charAt(clauseStart))) clauseStart++;
    while (clauseEnd > clauseStart && isWhitespaceChar(chapterText.charAt(clauseEnd - 1))) clauseEnd--;
    const clauseLen: number = clauseEnd - clauseStart;
    if (clauseLen >= 1 && clauseLen <= 14) {
      selStart = clauseStart;
      selEnd = clauseEnd;
    } else if (clauseLen > 14) {
      selStart = Math.max(clauseStart, tappedIdx - 1);
      selEnd = Math.min(clauseEnd, selStart + 4);
    }
  } else {
    return hitTestParagraphOnSpread(snapshot, chapterText, typography, canvasWidthVp, tapXVp, tapYVp);
  }

  const quote: string = chapterText.slice(selStart, selEnd).trim();
  if (quote.length === 0) {
    return hitTestParagraphOnSpread(snapshot, chapterText, typography, canvasWidthVp, tapXVp, tapYVp);
  }
  return {
    chapterIndex: snapshot.chapterIndex,
    chapterTitle: snapshot.chapterTitle,
    startCharOffset: selStart,
    endCharOffset: selEnd,
    quoteText: quote,
    anchorXVp: tapXVp,
    anchorYVp: tapYVp,
  };
}

export function adjustSelectionRange(
  target: LongPressedParagraphTarget,
  chapterText: string,
  deltaStart: number,
  deltaEnd: number,
): LongPressedParagraphTarget {
  if (chapterText.length === 0) return target;
  let newStart: number = Math.max(0, Math.min(Math.max(0, chapterText.length - 1), target.startCharOffset + deltaStart));
  let newEnd: number = Math.max(newStart + 1, Math.min(chapterText.length, target.endCharOffset + deltaEnd));
  while (newStart < newEnd && chapterText.charAt(newStart) === '\n') newStart++;
  while (newEnd > newStart && chapterText.charAt(newEnd - 1) === '\n') newEnd--;
  if (newEnd <= newStart) return target;
  const quote: string = chapterText.slice(newStart, newEnd).trim();
  if (quote.length === 0) return target;
  return {
    chapterIndex: target.chapterIndex,
    chapterTitle: target.chapterTitle,
    startCharOffset: newStart,
    endCharOffset: newEnd,
    quoteText: quote,
    anchorXVp: target.anchorXVp,
    anchorYVp: target.anchorYVp,
  };
}

export function expandSelectionToSentence(
  target: LongPressedParagraphTarget,
  chapterText: string,
): LongPressedParagraphTarget {
  if (chapterText.length === 0) return target;
  let start: number = Math.max(0, Math.min(Math.max(0, chapterText.length - 1), target.startCharOffset));
  let end: number = Math.max(start + 1, Math.min(chapterText.length, target.endCharOffset));
  while (start > 0 && !isSentenceEndChar(chapterText.charAt(start - 1))) start--;
  while (end < chapterText.length && !isSentenceEndChar(chapterText.charAt(end))) end++;
  if (end < chapterText.length && isSentenceEndChar(chapterText.charAt(end)) && chapterText.charAt(end) !== '\n' && chapterText.charAt(end) !== '\r') {
    end++;
  }
  while (start < end && isWhitespaceChar(chapterText.charAt(start))) start++;
  while (end > start && isWhitespaceChar(chapterText.charAt(end - 1))) end--;
  if (end <= start) return target;
  return {
    chapterIndex: target.chapterIndex,
    chapterTitle: target.chapterTitle,
    startCharOffset: start,
    endCharOffset: end,
    quoteText: chapterText.slice(start, end),
    anchorXVp: target.anchorXVp,
    anchorYVp: target.anchorYVp,
  };
}

export function expandSelectionToParagraph(
  target: LongPressedParagraphTarget,
  chapterText: string,
): LongPressedParagraphTarget {
  if (chapterText.length === 0) return target;
  let start: number = Math.max(0, Math.min(Math.max(0, chapterText.length - 1), target.startCharOffset));
  let end: number = Math.max(start + 1, Math.min(chapterText.length, target.endCharOffset));
  while (start > 0 && chapterText.charAt(start - 1) !== '\n') start--;
  while (end < chapterText.length && chapterText.charAt(end) !== '\n') end++;
  while (start < end && isWhitespaceChar(chapterText.charAt(start))) start++;
  while (end > start && isWhitespaceChar(chapterText.charAt(end - 1))) end--;
  if (end <= start) return target;
  return {
    chapterIndex: target.chapterIndex,
    chapterTitle: target.chapterTitle,
    startCharOffset: start,
    endCharOffset: end,
    quoteText: chapterText.slice(start, end),
    anchorXVp: target.anchorXVp,
    anchorYVp: target.anchorYVp,
  };
}

export function computeSelectionRectsOnSpread(
  snapshot: PageSpreadSnapshot | null,
  typography: TypographyConfig,
  canvasWidthVp: number,
  startCharOffset: number,
  endCharOffset: number,
): SelectionRectVp[] {
  if (snapshot === null || snapshot.pages.length === 0 || endCharOffset <= startCharOffset || canvasWidthVp <= 0) {
    return [];
  }
  const metrics = resolvePagedColumnMetrics(canvasWidthVp, typography.columnCount, typography.paddingHorizontalVp);
  const originYVp: number = (typography.safeTopVp ?? 0) + typography.paddingVerticalVp;
  const fontVp: number = Math.max(12, typography.fontSizeVp);
  const rects: SelectionRectVp[] = [];
  for (let pageIdx = 0; pageIdx < snapshot.pages.length; pageIdx++) {
    const page = snapshot.pages[pageIdx];
    const colOriginX: number = pageIdx === 1 ? metrics.rightColX : metrics.leftColX;
    for (let li = 0; li < page.lines.length; li++) {
      const line = page.lines[li];
      if (line.endCharOffset <= startCharOffset || line.startCharOffset >= endCharOffset) continue;
      const text: string = line.text;
      if (text.length === 0) continue;
      const localStart: number = Math.max(0, Math.min(text.length, startCharOffset - line.startCharOffset));
      const localEnd: number = Math.max(localStart, Math.min(text.length, endCharOffset - line.startCharOffset));
      if (localEnd <= localStart) continue;
      let totalWeight: number = 0;
      let prefixWeight: number = 0;
      let endWeight: number = 0;
      for (let i = 0; i < text.length; i++) {
        const w: number = charVisualWeight(text.charAt(i));
        totalWeight += w;
        if (i < localStart) prefixWeight += w;
        if (i < localEnd) endWeight += w;
      }
      const safeTotal: number = Math.max(0.1, totalWeight);
      const rawLineW: number | undefined = line.isParagraphLastLine === true
        ? (line.contentWidthPx ?? line.targetWidthPx)
        : (line.targetWidthPx ?? line.contentWidthPx);
      const lineW: number = Math.max(1, rawLineW !== undefined && rawLineW > 0 ? rawLineW : text.length * typography.fontSizeVp);
      const left: number = colOriginX + line.x + (prefixWeight / safeTotal) * lineW;
      const right: number = colOriginX + line.x + (endWeight / safeTotal) * lineW;
      const top: number = originYVp + line.y - fontVp * 0.92;
      const bottom: number = originYVp + line.y + fontVp * 0.24;
      rects.push({
        leftVp: left,
        topVp: top,
        rightVp: Math.max(left + 6, right),
        bottomVp: bottom,
      });
    }
  }
  return rects;
}

export function hasBookmarkOnSpread(
  bookmarks: BookBookmarkRecord[],
  chapterIndex: number,
  snapshot: PageSpreadSnapshot | null,
  cfi: string | null = null,
): boolean {
  const pages = snapshot?.pages ?? [];
  const firstPage = pages.length > 0 ? pages[0] : null;
  const lastPage = pages.length > 0 ? pages[pages.length - 1] : null;
  const pageStart = firstPage !== null ? firstPage.startCharOffset : 0;
  const pageEnd = lastPage !== null ? lastPage.endCharOffset : Number.MAX_SAFE_INTEGER;
  for (let i = 0; i < bookmarks.length; i++) {
    const bm = bookmarks[i];
    if (bm.deleted || bm.chapterIndex !== chapterIndex) {
      continue;
    }
    if (cfi !== null && cfi.length > 0 && bm.cfi !== undefined && bm.cfi !== null && bm.cfi.length > 0) {
      if (bm.cfi === cfi) {
        return true;
      }
    } else if (bm.charOffset >= pageStart && bm.charOffset <= pageEnd) {
      return true;
    }
  }
  return false;
}

export function formatAnnotationTime(epochMs: number): string {
  if (epochMs <= 0) {
    return '';
  }
  const d = new Date(epochMs);
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const dd = String(d.getDate()).padStart(2, '0');
  const hh = String(d.getHours()).padStart(2, '0');
  const mi = String(d.getMinutes()).padStart(2, '0');
  return `${mm}-${dd} ${hh}:${mi}`;
}

export function copyTextToPasteboard(text: string): boolean {
  try {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    const sysBoard = pasteboard.getSystemPasteboard();
    sysBoard.setDataSync(data);
    return true;
  } catch {
    return false;
  }
}
