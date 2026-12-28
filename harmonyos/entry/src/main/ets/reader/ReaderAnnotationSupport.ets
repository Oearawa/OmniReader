import { pasteboard } from '@kit.BasicServicesKit';
import {
  AnnotationColor,
  BookBookmarkRecord,
  HighlightNoteRecord,
  HighlightStyle,
  normalizeAnnotationColor,
  normalizeHighlightStyle,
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
  {
    wireValue: 'purple',
    label: '紫罗兰',
    swatchHex: '#A78BFA',
    fillLightRgba: 'rgba(221, 214, 254, 0.34)',
    fillDarkRgba: 'rgba(167, 139, 250, 0.26)',
    underlineRgba: 'rgba(139, 92, 246, 0.82)',
  },
];

export interface HighlightStyleOption {
  wireValue: HighlightStyle;
  label: string;
}

export const HIGHLIGHT_STYLE_OPTIONS: HighlightStyleOption[] = [
  { wireValue: 'underline', label: '直线' },
  { wireValue: 'wave', label: '波浪线' },
  { wireValue: 'marker', label: '马克笔' },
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

export function resolveHighlightStyleOption(raw?: string): HighlightStyleOption {
  const norm = normalizeHighlightStyle(raw);
  for (let i = 0; i < HIGHLIGHT_STYLE_OPTIONS.length; i++) {
    if (HIGHLIGHT_STYLE_OPTIONS[i].wireValue === norm) {
      return HIGHLIGHT_STYLE_OPTIONS[i];
    }
  }
  return HIGHLIGHT_STYLE_OPTIONS[2];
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
    const dist = Math.abs(resolveLineVisualCenterYVp(line, typography) - relY);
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
  if (isWhitespaceChar(ch)) return 0.35;
  const code: number = ch.charCodeAt(0);
  if (code < 0x0080) {
    if (ch === 'i' || ch === 'l' || ch === 'I' || ch === '1' || ch === '.' || ch === ',' || ch === ':' || ch === ';' || ch === '!' || ch === '\'' || ch === '|') {
      return 0.32;
    }
    if (ch === 'm' || ch === 'w' || ch === 'M' || ch === 'W') {
      return 0.78;
    }
    return 0.55;
  }
  return 1.0;
}

function resolveLineEffectiveFontVp(line: RenderedLine, typography: TypographyConfig): number {
  const scale: number = line.fontScale !== undefined && line.fontScale > 0 ? line.fontScale : 1;
  return Math.max(12, typography.fontSizeVp * scale);
}

function resolveLineVisualCenterYVp(line: RenderedLine, typography: TypographyConfig): number {
  const effFontVp: number = resolveLineEffectiveFontVp(line, typography);
  return line.y - effFontVp * 0.39;
}

function computeLineCharEdgesVp(
  line: RenderedLine,
  fontVp: number,
  baseLetterSpacingVp: number,
  colWidthVp: number,
): number[] {
  const text: string = line.text;
  const n: number = text.length;
  const edges: number[] = [line.x];
  if (n === 0) {
    return edges;
  }
  const extraLs: number = (line.extraLetterSpacingVp ?? 0) + baseLetterSpacingVp;
  const totalGapW: number = n > 1 ? extraLs * (n - 1) : 0;
  const maxAvailW: number = colWidthVp > 0 ? Math.max(fontVp, colWidthVp - line.x) : 0;
  let rawContentW: number = 0;
  if (line.contentWidthPx !== undefined && line.contentWidthPx > 0) {
    rawContentW = line.contentWidthPx;
  } else if (line.targetWidthPx !== undefined && line.targetWidthPx > 0) {
    rawContentW = Math.max(fontVp, line.targetWidthPx - Math.max(0, totalGapW));
  } else {
    let fallbackW: number = 0;
    for (let i = 0; i < n; i++) {
      fallbackW += charVisualWeight(text.charAt(i)) * fontVp;
    }
    rawContentW = Math.max(fontVp, fallbackW);
  }
  let totalGlyphW: number = rawContentW;
  if (maxAvailW > 0 && totalGlyphW + totalGapW > maxAvailW) {
    totalGlyphW = Math.max(1, maxAvailW - totalGapW);
  }
  let totalWeight: number = 0;
  for (let i = 0; i < n; i++) {
    totalWeight += charVisualWeight(text.charAt(i));
  }
  const safeTotal: number = Math.max(0.1, totalWeight);
  let cursorX: number = line.x;
  for (let i = 0; i < n; i++) {
    const glyphW: number = (charVisualWeight(text.charAt(i)) / safeTotal) * totalGlyphW;
    cursorX += glyphW;
    if (i < n - 1) {
      cursorX += extraLs;
    }
    edges.push(cursorX);
  }
  return edges;
}

export function estimateCharOffsetInLine(
  line: RenderedLine,
  tapRelXVp: number,
  fontVp: number = 18,
  baseLetterSpacingVp: number = 0,
  colWidthVp: number = 0,
): number {
  const text: string = line.text;
  if (text.length === 0) {
    return Math.max(0, line.startCharOffset);
  }
  const edges: number[] = computeLineCharEdgesVp(line, fontVp, baseLetterSpacingVp, colWidthVp);
  const maxLocal: number = Math.max(0, text.length - 1);
  const maxCharOffset: number = Math.max(line.startCharOffset, line.endCharOffset - 1);
  if (tapRelXVp <= edges[0]) {
    return line.startCharOffset;
  }
  for (let i = 0; i < text.length; i++) {
    const midX: number = (edges[i] + edges[i + 1]) * 0.5;
    if (tapRelXVp <= midX) {
      return Math.max(line.startCharOffset, Math.min(maxCharOffset, line.startCharOffset + i));
    }
  }
  return Math.max(line.startCharOffset, Math.min(maxCharOffset, line.startCharOffset + maxLocal));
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
    const dist = Math.abs(resolveLineVisualCenterYVp(line, typography) - relY);
    if (dist < bestDist) {
      bestDist = dist;
      bestLine = line;
    }
  }
  if (bestLine === null || bestDist > typography.fontSizeVp * typography.lineSpacingMultiplier * 3.2) {
    return null;
  }
  const maxIdx: number = Math.max(0, chapterText.length - 1);
  const effFontVp: number = resolveLineEffectiveFontVp(bestLine, typography);
  const tappedIdx: number = Math.max(
    0,
    Math.min(maxIdx, estimateCharOffsetInLine(bestLine, tapXVp - colOriginX, effFontVp, typography.letterSpacingVp, metrics.columnWidth)),
  );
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

export function hitTestCharOffsetOnSpread(
  snapshot: PageSpreadSnapshot | null,
  chapterText: string,
  typography: TypographyConfig,
  canvasWidthVp: number,
  tapXVp: number,
  tapYVp: number,
): number {
  if (snapshot === null || snapshot.pages.length === 0 || chapterText.length === 0 || canvasWidthVp <= 0) {
    return -1;
  }
  const metrics = resolvePagedColumnMetrics(canvasWidthVp, typography.columnCount, typography.paddingHorizontalVp);
  const pageIdx: number = metrics.columnCount === 2 && snapshot.pages.length > 1 && tapXVp >= metrics.spineX ? 1 : 0;
  const page = snapshot.pages[pageIdx];
  if (page === undefined || page.lines.length === 0) {
    return -1;
  }
  const colOriginX: number = pageIdx === 1 ? metrics.rightColX : metrics.leftColX;
  const relY: number = tapYVp - ((typography.safeTopVp ?? 0) + typography.paddingVerticalVp);
  let bestLine: RenderedLine | null = null;
  let bestDist: number = Number.MAX_VALUE;
  for (let i = 0; i < page.lines.length; i++) {
    const line = page.lines[i];
    const dist = Math.abs(resolveLineVisualCenterYVp(line, typography) - relY);
    if (dist < bestDist) {
      bestDist = dist;
      bestLine = line;
    }
  }
  if (bestLine === null) {
    return -1;
  }
  const maxIdx: number = Math.max(0, chapterText.length - 1);
  const effFontVp: number = resolveLineEffectiveFontVp(bestLine, typography);
  return Math.max(
    0,
    Math.min(maxIdx, estimateCharOffsetInLine(bestLine, tapXVp - colOriginX, effFontVp, typography.letterSpacingVp, metrics.columnWidth)),
  );
}

export function buildSelectionTargetFromOffsets(
  snapshot: PageSpreadSnapshot | null,
  chapterText: string,
  anchorOffset: number,
  currentOffset: number,
  anchorXVp: number,
  anchorYVp: number,
): LongPressedParagraphTarget | null {
  if (snapshot === null || chapterText.length === 0) {
    return null;
  }
  const maxIdx: number = Math.max(0, chapterText.length - 1);
  const a: number = Math.max(0, Math.min(maxIdx, anchorOffset));
  const b: number = Math.max(0, Math.min(maxIdx, currentOffset));
  let selStart: number = Math.min(a, b);
  let selEnd: number = Math.min(chapterText.length, Math.max(a, b) + 1);
  while (selStart < selEnd && chapterText.charAt(selStart) === '\n') selStart++;
  while (selEnd > selStart && chapterText.charAt(selEnd - 1) === '\n') selEnd--;
  if (selEnd <= selStart) {
    return null;
  }
  const quote: string = chapterText.slice(selStart, selEnd).trim();
  if (quote.length === 0) {
    return null;
  }
  return {
    chapterIndex: snapshot.chapterIndex,
    chapterTitle: snapshot.chapterTitle,
    startCharOffset: selStart,
    endCharOffset: selEnd,
    quoteText: quote,
    anchorXVp,
    anchorYVp,
  };
}

export function updateSelectionEndpointFromPoint(
  target: LongPressedParagraphTarget,
  isStartHandle: boolean,
  snapshot: PageSpreadSnapshot | null,
  chapterText: string,
  typography: TypographyConfig,
  canvasWidthVp: number,
  tapXVp: number,
  tapYVp: number,
): LongPressedParagraphTarget {
  if (snapshot === null || chapterText.length === 0) {
    return target;
  }
  const hitIdx: number = hitTestCharOffsetOnSpread(snapshot, chapterText, typography, canvasWidthVp, tapXVp, tapYVp);
  if (hitIdx < 0) {
    return target;
  }
  const maxIdx: number = Math.max(0, chapterText.length - 1);
  const anchorIdx: number = isStartHandle
    ? Math.max(0, Math.min(maxIdx, target.endCharOffset - 1))
    : Math.max(0, Math.min(maxIdx, target.startCharOffset));
  return buildSelectionTargetFromOffsets(
    snapshot,
    chapterText,
    anchorIdx,
    hitIdx,
    tapXVp,
    tapYVp,
  ) ?? target;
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
      const effFontVp: number = resolveLineEffectiveFontVp(line, typography);
      const edges: number[] = computeLineCharEdgesVp(line, effFontVp, typography.letterSpacingVp, metrics.columnWidth);
      const left: number = Math.min(colOriginX + metrics.columnWidth, colOriginX + edges[localStart]);
      const right: number = Math.min(colOriginX + metrics.columnWidth, Math.max(left + 6, colOriginX + edges[localEnd]));
      const top: number = originYVp + line.y - effFontVp * 0.96;
      const bottom: number = originYVp + line.y + effFontVp * 0.18;
      rects.push({
        leftVp: left,
        topVp: top,
        rightVp: right,
        bottomVp: bottom,
      });
    }
  }
  return rects;
}

export function computeSelectionActionBarTopVp(
  selectionRects: SelectionRectVp[],
  barHeightVp: number,
  viewportHeightVp: number,
  topSafeInsetVp: number,
  bottomSafeInsetVp: number,
  gapVp: number = 12,
  handleClearanceVp: number = 34,
): number {
  const safeBarH: number = Math.max(60, barHeightVp);
  const safeTop: number = topSafeInsetVp + gapVp;
  const safeBottom: number = viewportHeightVp > 0
    ? Math.max(safeTop + safeBarH, viewportHeightVp - bottomSafeInsetVp - gapVp)
    : safeTop + safeBarH + 400;

  if (selectionRects.length === 0) {
    return Math.min(safeTop + gapVp * 4, Math.max(safeTop, safeBottom - safeBarH));
  }

  let minTop: number = selectionRects[0].topVp;
  let maxBottom: number = selectionRects[0].bottomVp;
  for (let i = 1; i < selectionRects.length; i++) {
    if (selectionRects[i].topVp < minTop) {
      minTop = selectionRects[i].topVp;
    }
    if (selectionRects[i].bottomVp > maxBottom) {
      maxBottom = selectionRects[i].bottomVp;
    }
  }

  // 1. Prefer strictly above the selected sentence
  const aboveTop: number = minTop - gapVp - safeBarH;
  if (aboveTop >= safeTop) {
    return aboveTop;
  }

  // 2. Next prefer strictly below the teardrop drag handles
  const belowHandlesTop: number = maxBottom + handleClearanceVp + gapVp;
  if (belowHandlesTop + safeBarH <= safeBottom) {
    return belowHandlesTop;
  }

  // 3. Next prefer strictly below the selected text (even if handles are tight)
  const belowTextTop: number = maxBottom + gapVp;
  if (belowTextTop + safeBarH <= safeBottom) {
    return belowTextTop;
  }

  // 4. Fallback when selection spans almost the whole screen: dock to side with less overlap
  const topDock: number = safeTop;
  const bottomDock: number = Math.max(safeTop, safeBottom - safeBarH);
  const topOverlap: number = Math.max(0, Math.min(topDock + safeBarH, maxBottom) - Math.max(topDock, minTop));
  const bottomOverlap: number = Math.max(0, Math.min(bottomDock + safeBarH, maxBottom) - Math.max(bottomDock, minTop));
  return topOverlap <= bottomOverlap ? topDock : bottomDock;
}

export function shouldAutoTurnNextPageForSelection(
  snapshot: PageSpreadSnapshot | null,
  chapterText: string,
  typography: TypographyConfig,
  canvasWidthVp: number,
  canvasHeightVp: number,
  pointerXVp: number,
  pointerYVp: number,
  edgeZoneVp: number = 44,
): boolean {
  if (snapshot === null || snapshot.pages.length === 0 || chapterText.length === 0 || canvasWidthVp <= 0 || canvasHeightVp <= 0) {
    return false;
  }
  const spreadEnd: number = snapshot.pages[snapshot.pages.length - 1].endCharOffset;
  if (spreadEnd >= chapterText.length) {
    return false;
  }
  const bottomTriggerY: number = canvasHeightVp - (typography.safeBottomVp ?? 0) - typography.paddingVerticalVp - edgeZoneVp;
  if (pointerYVp < bottomTriggerY) {
    return false;
  }
  const metrics = resolvePagedColumnMetrics(canvasWidthVp, typography.columnCount, typography.paddingHorizontalVp);
  if (metrics.columnCount >= 2 && snapshot.pages.length > 1 && pointerXVp < metrics.spineX) {
    return false;
  }
  return true;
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

export interface HighlightContextWindow {
  prefix: string;
  suffix: string;
}

export function extractHighlightContext(
  chapterText: string,
  startCharOffset: number,
  endCharOffset: number,
  windowLen: number = 16,
): HighlightContextWindow {
  if (chapterText.length === 0 || startCharOffset >= endCharOffset) {
    return { prefix: '', suffix: '' };
  }
  const safeStart = Math.max(0, Math.min(chapterText.length, startCharOffset));
  const safeEnd = Math.max(safeStart, Math.min(chapterText.length, endCharOffset));
  const pStart = Math.max(0, safeStart - windowLen);
  const sEnd = Math.min(chapterText.length, safeEnd + windowLen);
  return {
    prefix: chapterText.slice(pStart, safeStart).replace(/\r/g, '').replace(/\n/g, ' '),
    suffix: chapterText.slice(safeEnd, sEnd).replace(/\r/g, '').replace(/\n/g, ' '),
  };
}

export function hitTestHighlightOnSpread(
  snapshot: PageSpreadSnapshot | null,
  highlights: HighlightNoteRecord[],
  typography: TypographyConfig,
  canvasWidthVp: number,
  tapXVp: number,
  tapYVp: number,
): HighlightNoteRecord | null {
  if (snapshot === null || snapshot.pages.length === 0 || highlights.length === 0 || canvasWidthVp <= 0) {
    return null;
  }
  const padVp = 6;
  for (let hi = 0; hi < highlights.length; hi++) {
    const hl = highlights[hi];
    if (hl.deleted || hl.chapterIndex !== snapshot.chapterIndex) {
      continue;
    }
    const rects = computeSelectionRectsOnSpread(snapshot, typography, canvasWidthVp, hl.startCharOffset, hl.endCharOffset);
    for (let ri = 0; ri < rects.length; ri++) {
      const r = rects[ri];
      const extraRight = ri === rects.length - 1 && hl.noteText.trim().length > 0 ? 18 : padVp;
      if (
        tapXVp >= r.leftVp - padVp &&
        tapXVp <= r.rightVp + extraRight &&
        tapYVp >= r.topVp - padVp &&
        tapYVp <= r.bottomVp + padVp
      ) {
        return hl;
      }
    }
  }
  return null;
}

export interface ReanchoredHighlightRange {
  startCharOffset: number;
  endCharOffset: number;
  healed: boolean;
}

function scoreContextMatch(
  chapterText: string,
  candidateStart: number,
  candidateEnd: number,
  contextPrefix: string,
  contextSuffix: string,
  originalStart: number,
): number {
  let score = 0;
  if (contextPrefix.length > 0 && candidateStart > 0) {
    const normPrefix = contextPrefix.replace(/\r/g, '').replace(/\n/g, ' ');
    const lookLen = Math.min(normPrefix.length, candidateStart);
    const actual = chapterText.slice(candidateStart - lookLen, candidateStart).replace(/\r/g, '').replace(/\n/g, ' ');
    let matched = 0;
    let i = actual.length - 1;
    let j = normPrefix.length - 1;
    while (i >= 0 && j >= 0 && actual.charAt(i) === normPrefix.charAt(j)) {
      matched++;
      i--;
      j--;
    }
    score += matched * 3;
  }
  if (contextSuffix.length > 0 && candidateEnd < chapterText.length) {
    const normSuffix = contextSuffix.replace(/\r/g, '').replace(/\n/g, ' ');
    const lookLen = Math.min(normSuffix.length, chapterText.length - candidateEnd);
    const actual = chapterText.slice(candidateEnd, candidateEnd + lookLen).replace(/\r/g, '').replace(/\n/g, ' ');
    let matched = 0;
    const limit = Math.min(actual.length, normSuffix.length);
    while (matched < limit && actual.charAt(matched) === normSuffix.charAt(matched)) {
      matched++;
    }
    score += matched * 3;
  }
  score -= Math.floor(Math.abs(candidateStart - originalStart) / 1000);
  return score;
}

/**
 * Resolves a highlight's [startCharOffset, endCharOffset) against chapterText, self-healing
 * drifted offsets via exact quote search + prefix/suffix context scoring, and falling back to
 * whitespace-normalized matching when purification or encoding shifted spacing.
 */
export function resolveHighlightRangeInChapter(
  chapterText: string,
  note: HighlightNoteRecord,
): ReanchoredHighlightRange | null {
  if (chapterText.length === 0) { return null; }
  const len = chapterText.length;
  const quote = note.quoteText.trim();
  const rawStart = note.startCharOffset;
  const rawEnd = note.endCharOffset;
  const ctxPrefix = note.contextPrefix ?? '';
  const ctxSuffix = note.contextSuffix ?? '';

  // 1. Fast path: exact match at stored offsets
  if (rawStart >= 0 && rawStart < len && rawEnd > rawStart && rawEnd <= len) {
    const slice = chapterText.slice(rawStart, rawEnd);
    if (quote.length === 0 || slice === quote || slice.trim() === quote) {
      return { startCharOffset: rawStart, endCharOffset: rawEnd, healed: false };
    }
  }

  // 2. Exact substring search with contextPrefix/contextSuffix scoring
  if (quote.length > 0) {
    let bestStart = -1;
    let bestScore = -2147483648;
    let searchFrom = 0;
    while (searchFrom <= len - quote.length) {
      const found = chapterText.indexOf(quote, searchFrom);
      if (found < 0) { break; }
      const score = scoreContextMatch(chapterText, found, found + quote.length, ctxPrefix, ctxSuffix, rawStart);
      if (score > bestScore) {
        bestScore = score;
        bestStart = found;
      }
      searchFrom = found + 1;
    }
    if (bestStart >= 0) {
      const healed = bestStart !== rawStart || (bestStart + quote.length) !== rawEnd;
      return { startCharOffset: bestStart, endCharOffset: bestStart + quote.length, healed };
    }

    // 3. Whitespace-normalized fuzzy match with index map back to chapterText
    const normQuote = quote.replace(/\s+/g, ' ').trim();
    if (normQuote.length >= 2) {
      const normParts: string[] = [];
      const indexMap: number[] = [];
      let prevSpace = false;
      for (let i = 0; i < len; i++) {
        const ch = chapterText.charAt(i);
        if (isWhitespaceChar(ch)) {
          if (!prevSpace && normParts.length > 0) {
            normParts.push(' ');
            indexMap.push(i);
            prevSpace = true;
          }
        } else {
          normParts.push(ch);
          indexMap.push(i);
          prevSpace = false;
        }
      }
      const normChapter = normParts.join('');
      let bestOrigStart = -1;
      let bestOrigEnd = -1;
      let bestNormScore = -2147483648;
      let normFrom = 0;
      while (normFrom <= normChapter.length - normQuote.length) {
        const found = normChapter.indexOf(normQuote, normFrom);
        if (found < 0) { break; }
        const origStart = indexMap[found];
        const lastNormIdx = Math.min(indexMap.length - 1, found + normQuote.length - 1);
        const origEnd = Math.min(len, indexMap[lastNormIdx] + 1);
        const score = scoreContextMatch(chapterText, origStart, origEnd, ctxPrefix, ctxSuffix, rawStart);
        if (score > bestNormScore) {
          bestNormScore = score;
          bestOrigStart = origStart;
          bestOrigEnd = origEnd;
        }
        normFrom = found + 1;
      }
      if (bestOrigStart >= 0 && bestOrigEnd > bestOrigStart) {
        return { startCharOffset: bestOrigStart, endCharOffset: bestOrigEnd, healed: true };
      }
    }
  }

  // 4. Clamped fallback
  const clampedStart = Math.max(0, Math.min(Math.max(0, len - 1), rawStart));
  const clampedEnd = Math.max(clampedStart + 1, Math.min(len, rawEnd));
  return clampedEnd > clampedStart
    ? { startCharOffset: clampedStart, endCharOffset: clampedEnd, healed: false }
    : null;
}

/**
 * Returns highlights with drifted offsets for chapterIndex transparently re-anchored against chapterText.
 */
export function reanchorChapterHighlights(
  chapterText: string,
  highlights: HighlightNoteRecord[],
  chapterIndex: number,
): HighlightNoteRecord[] {
  if (chapterText.length === 0 || highlights.length === 0) {
    return highlights;
  }
  let anyChanged = false;
  const out: HighlightNoteRecord[] = [];
  for (let i = 0; i < highlights.length; i++) {
    const hl = highlights[i];
    if (!hl.deleted && hl.chapterIndex === chapterIndex) {
      const resolved = resolveHighlightRangeInChapter(chapterText, hl);
      if (resolved !== null && resolved.healed) {
        anyChanged = true;
        out.push({
          id: hl.id,
          bookId: hl.bookId,
          bookFingerprint: hl.bookFingerprint,
          chapterIndex: hl.chapterIndex,
          chapterTitle: hl.chapterTitle,
          startCharOffset: resolved.startCharOffset,
          endCharOffset: resolved.endCharOffset,
          cfiRange: hl.cfiRange,
          quoteText: hl.quoteText,
          noteText: hl.noteText,
          color: hl.color,
          style: hl.style,
          tags: hl.tags,
          contextPrefix: hl.contextPrefix,
          contextSuffix: hl.contextSuffix,
          createdAt: hl.createdAt,
          updatedAt: hl.updatedAt,
          deleted: hl.deleted,
        });
        continue;
      }
    }
    out.push(hl);
  }
  return anyChanged ? out : highlights;
}

/**
 * Extends target's endCharOffset past the end of snapshot into the following page in the same chapter.
 */
export function extendSelectionToNextPage(
  target: LongPressedParagraphTarget,
  chapterText: string,
  snapshot: PageSpreadSnapshot | null,
): LongPressedParagraphTarget {
  if (chapterText.length === 0) { return target; }
  const pages = snapshot?.pages ?? [];
  const spreadEnd = pages.length > 0 ? pages[pages.length - 1].endCharOffset : target.endCharOffset;
  const baseEnd = Math.max(target.startCharOffset + 1, Math.min(chapterText.length, Math.max(target.endCharOffset, spreadEnd)));
  if (baseEnd >= chapterText.length) { return target; }
  let newEnd = Math.min(chapterText.length, baseEnd + 1);
  const searchLimit = Math.min(chapterText.length, baseEnd + 120);
  let foundSentence = false;
  while (newEnd < searchLimit) {
    if (isSentenceEndChar(chapterText.charAt(newEnd - 1))) {
      foundSentence = true;
      break;
    }
    newEnd++;
  }
  if (!foundSentence) {
    newEnd = Math.min(chapterText.length, baseEnd + 40);
  }
  while (newEnd > target.startCharOffset + 1 && isWhitespaceChar(chapterText.charAt(newEnd - 1))) {
    newEnd--;
  }
  if (newEnd <= target.endCharOffset) { return target; }
  const quote = chapterText.slice(Math.max(0, target.startCharOffset), newEnd).trim();
  if (quote.length === 0) { return target; }
  return {
    chapterIndex: target.chapterIndex,
    chapterTitle: target.chapterTitle,
    startCharOffset: target.startCharOffset,
    endCharOffset: newEnd,
    quoteText: quote,
    anchorXVp: target.anchorXVp,
    anchorYVp: target.anchorYVp,
  };
}

/**
 * Extends target's startCharOffset before the start of snapshot into the preceding page in the same chapter.
 */
export function extendSelectionToPrevPage(
  target: LongPressedParagraphTarget,
  chapterText: string,
  snapshot: PageSpreadSnapshot | null,
): LongPressedParagraphTarget {
  if (chapterText.length === 0) { return target; }
  const pages = snapshot?.pages ?? [];
  const spreadStart = pages.length > 0 ? pages[0].startCharOffset : target.startCharOffset;
  const baseStart = Math.max(0, Math.min(Math.max(0, target.endCharOffset - 1), Math.min(target.startCharOffset, spreadStart)));
  if (baseStart <= 0) { return target; }
  let newStart = Math.max(0, baseStart - 1);
  const searchLimit = Math.max(0, baseStart - 120);
  let foundSentence = false;
  while (newStart > searchLimit) {
    if (isSentenceEndChar(chapterText.charAt(newStart - 1))) {
      foundSentence = true;
      break;
    }
    newStart--;
  }
  if (!foundSentence) {
    newStart = Math.max(0, baseStart - 40);
  }
  while (newStart < target.endCharOffset - 1 && isWhitespaceChar(chapterText.charAt(newStart))) {
    newStart++;
  }
  if (newStart >= target.startCharOffset) { return target; }
  const quote = chapterText.slice(newStart, Math.min(chapterText.length, target.endCharOffset)).trim();
  if (quote.length === 0) { return target; }
  return {
    chapterIndex: target.chapterIndex,
    chapterTitle: target.chapterTitle,
    startCharOffset: newStart,
    endCharOffset: target.endCharOffset,
    quoteText: quote,
    anchorXVp: target.anchorXVp,
    anchorYVp: target.anchorYVp,
  };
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
