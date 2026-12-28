import { resolveTxtAnchor } from 'core_model';
import {
  BOLD_START,
  CAPTION_MARKER,
  InlineTextSpan,
  ITALIC_START,
  RichBlockKind,
  RichTextAlign,
  parseStructuredBlockLine,
} from '../epub/EpubTextExtractor';

export interface TextMeasurer {
  readonly lineHeightPx: number;
  measureCharWidth(ch: string): number;
  measureTextWidth(text: string): number;
}

export interface TypographyConfig {
  fontSizeVp: number;
  lineSpacingMultiplier: number;
  letterSpacingVp: number;
  paragraphSpacingVp: number;
  firstLineIndentEm: number;
  paddingHorizontalVp: number;
  paddingVerticalVp: number;
  columnGutterVp: number;
  columnCount: number;
  fontFamilyCss?: string;
  safeTopVp?: number;
  safeBottomVp?: number;
}

export interface RenderedLine {
  text: string;
  x: number;
  y: number;
  startCharOffset: number;
  endCharOffset: number;
  isParagraphFirstLine: boolean;
  isParagraphLastLine?: boolean;
  contentWidthPx?: number;
  targetWidthPx?: number;
  extraLetterSpacingVp?: number;
  blockKind?: RichBlockKind;
  align?: RichTextAlign;
  fontScale?: number;
  isBold?: boolean;
  isMetaColor?: boolean;
  inlineSpans?: InlineTextSpan[];
}

export interface RenderedImageBlock {
  relPath: string;
  altText: string;
  x: number;
  y: number;
  width: number;
  height: number;
  startCharOffset: number;
  endCharOffset: number;
}

export interface RenderedPage {
  pageIndex: number;
  chapterIndex: number;
  startCharOffset: number;
  endCharOffset: number;
  anchorText: string;
  lines: RenderedLine[];
  images?: RenderedImageBlock[];
}

export const ANCHOR_SNIPPET_LENGTH: number = 24;

export const LINE_START_FORBIDDEN: Set<string> = new Set<string>([
  '，', '。', '！', '？', '；', '：', '、', '》', '」', '』', '】', '）',
  '〕', '〉', '〗', '〞', '’', '”', '…', '—', '～',
  ',', '.', '!', '?', ';', ':', ')', ']', '}', '%',
]);

export const LINE_END_FORBIDDEN: Set<string> = new Set<string>([
  '《', '「', '『', '【', '（', '〔', '〈', '〖', '〝', '‘', '“',
  '(', '[', '{', '#',
]);

const TXT_SCENE_BREAK_REGEX: RegExp = /^(?:[*＊·•▪◆◇★☆~～\-=—─━_]{3,}|(?:[*＊·•—─\-]\s+){2,}[*＊·•—─\-])$/;
const TXT_CHAPTER_HEADING_REGEX: RegExp = /^(?:第[0-9一二三四五六七八九十百千万零〇两]+[章节回卷部集篇幕](?:[\s：:·.、\-].*)?|Chapter\s+\d+.*|序[章言幕]?|引子|楔子|尾声|后记|番外.*)$/i;

export interface PagedColumnMetrics {
  readonly columnCount: number;
  readonly outerMargin: number;
  readonly spineMargin: number;
  readonly columnGap: number;
  readonly columnWidth: number;
  readonly leftColX: number;
  readonly rightColX: number;
  readonly spineX: number;
}

/**
 * Single authoritative symmetric paged-column geometry solver (1:1 with Android `resolvePagedColumnMetrics`):
 * - `columnCount === 1`: `[outerMargin, W - outerMargin]`, `spineMargin = 0`, `columnGap = 0`.
 * - `columnCount === 2`: strict center-spine symmetry around `spineX = W / 2`:
 *   `spineMargin = max(requestedOuterMargin, minSpineMargin)`, `columnGap = 2 * spineMargin`.
 *   For all schema margins `12..40dp/vp`, `outerMargin === spineMargin` strictly 1:1.
 *   On extremely narrow viewports where `W/2 - outerMargin - spineMargin < minReadableColumnWidth`,
 *   `outerMargin` and `spineMargin` shrink proportionally so columns never collide or turn negative.
 */
export function resolvePagedColumnMetrics(
  viewportWidth: number,
  columnCount: number,
  requestedHorizontalMargin: number,
  minSpineMargin: number = 8,
  minReadableColumnWidth: number = 120,
): PagedColumnMetrics {
  const safeW = Number.isFinite(viewportWidth) && viewportWidth > 0 ? viewportWidth : 1;
  const cols = columnCount === 2 ? 2 : 1;
  const reqOuter =
    Number.isFinite(requestedHorizontalMargin) && requestedHorizontalMargin > 0
      ? requestedHorizontalMargin
      : 0;
  const safeMinSpine = Number.isFinite(minSpineMargin) && minSpineMargin > 0 ? minSpineMargin : 0;
  const safeMinCol =
    Number.isFinite(minReadableColumnWidth) && minReadableColumnWidth > 0
      ? minReadableColumnWidth
      : 1;
  const spineX = safeW * 0.5;

  if (cols === 1) {
    const targetColW = Math.min(safeMinCol, Math.max(1, safeW - 1));
    const maxOuter = Math.max(0, (safeW - targetColW) * 0.5);
    const outer = Math.min(reqOuter, maxOuter);
    const colW = Math.max(1, safeW - outer * 2);
    return {
      columnCount: 1,
      outerMargin: outer,
      spineMargin: 0,
      columnGap: 0,
      columnWidth: colW,
      leftColX: outer,
      rightColX: outer,
      spineX,
    };
  }

  const desiredOuter = reqOuter;
  const desiredSpine = Math.max(reqOuter, safeMinSpine);
  const targetColW = Math.min(safeMinCol, Math.max(1, spineX - 1));
  const maxMarginSum = Math.max(0, spineX - targetColW);
  const desiredSum = desiredOuter + desiredSpine;
  let outer = desiredOuter;
  let spine = desiredSpine;
  if (desiredSum > maxMarginSum && desiredSum > 0) {
    const scale = maxMarginSum / desiredSum;
    outer = desiredOuter * scale;
    spine = desiredSpine * scale;
  }
  const gap = spine * 2;
  const colW = Math.max(1, (safeW - outer * 2 - gap) * 0.5);
  return {
    columnCount: 2,
    outerMargin: outer,
    spineMargin: spine,
    columnGap: gap,
    columnWidth: colW,
    leftColX: outer,
    rightColX: spineX + spine,
    spineX,
  };
}

export function resolveSymmetricDualColumnGutter(
  requestedHorizontalMargin: number,
  minSpineMargin: number = 8,
): number {
  const reqOuter =
    Number.isFinite(requestedHorizontalMargin) && requestedHorizontalMargin > 0
      ? requestedHorizontalMargin
      : 0;
  const safeMinSpine = Number.isFinite(minSpineMargin) && minSpineMargin > 0 ? minSpineMargin : 0;
  return Math.max(reqOuter, safeMinSpine) * 2;
}

export function createDefaultTypographyConfig(columnCount: number = 1): TypographyConfig {
  const padH = 24;
  return {
    fontSizeVp: 18,
    lineSpacingMultiplier: 1.45,
    letterSpacingVp: 0,
    paragraphSpacingVp: 14,
    firstLineIndentEm: 2,
    paddingHorizontalVp: padH,
    paddingVerticalVp: 28,
    columnGutterVp: resolveSymmetricDualColumnGutter(padH),
    columnCount: columnCount === 2 ? 2 : 1,
    fontFamilyCss: 'sans-serif',
    safeTopVp: 0,
    safeBottomVp: 0,
  };
}

export function cloneTypographyConfig(
  base: TypographyConfig,
  fontSizeVp?: number,
  lineSpacingMultiplier?: number,
  columnCount?: number,
  paragraphSpacingVp?: number,
  paddingHorizontalVp?: number,
  fontFamilyCss?: string,
): TypographyConfig {
  const nextPadH = paddingHorizontalVp !== undefined ? paddingHorizontalVp : base.paddingHorizontalVp;
  return {
    fontSizeVp: fontSizeVp !== undefined ? fontSizeVp : base.fontSizeVp,
    lineSpacingMultiplier:
      lineSpacingMultiplier !== undefined ? lineSpacingMultiplier : base.lineSpacingMultiplier,
    letterSpacingVp: base.letterSpacingVp,
    paragraphSpacingVp: paragraphSpacingVp !== undefined ? paragraphSpacingVp : base.paragraphSpacingVp,
    firstLineIndentEm: base.firstLineIndentEm,
    paddingHorizontalVp: nextPadH,
    paddingVerticalVp: base.paddingVerticalVp,
    columnGutterVp: resolveSymmetricDualColumnGutter(nextPadH),
    columnCount: columnCount !== undefined ? (columnCount === 2 ? 2 : 1) : base.columnCount,
    fontFamilyCss: fontFamilyCss !== undefined ? fontFamilyCss : (base.fontFamilyCss ?? 'sans-serif'),
    safeTopVp: base.safeTopVp ?? 0,
    safeBottomVp: base.safeBottomVp ?? 0,
  };
}

export function computeTypographySignature(config: TypographyConfig): string {
  return `${config.fontSizeVp}_${config.lineSpacingMultiplier}_${config.letterSpacingVp}_${config.paragraphSpacingVp}_${config.firstLineIndentEm}_${config.paddingHorizontalVp}_${config.paddingVerticalVp}_${config.columnGutterVp}_${config.columnCount}_${config.fontFamilyCss ?? 'sans-serif'}_${config.safeTopVp ?? 0}_${config.safeBottomVp ?? 0}`;
}

export function computeColumnWidth(viewportWidth: number, config: TypographyConfig): number {
  return resolvePagedColumnMetrics(
    viewportWidth,
    config.columnCount,
    config.paddingHorizontalVp,
  ).columnWidth;
}

export function computeContentHeight(viewportHeight: number, config: TypographyConfig): number {
  const safeTop = config.safeTopVp ?? 0;
  const safeBottom = config.safeBottomVp ?? 0;
  return Math.max(1, viewportHeight - safeTop - safeBottom - config.paddingVerticalVp * 2);
}

function extractAnchor(chapterText: string, startOffset: number, endOffset: number): string {
  const safeStart = Math.max(0, Math.min(startOffset, chapterText.length));
  const safeEnd = Math.min(
    chapterText.length,
    Math.max(safeStart, Math.min(endOffset, safeStart + ANCHOR_SNIPPET_LENGTH))
  );
  return chapterText.slice(safeStart, safeEnd).replace(/\n/g, '');
}

function isAsciiDigit(code: number): boolean {
  return code >= 48 && code <= 57;
}

function isAsciiWordChar(text: string, index: number, paraEnd: number): boolean {
  const code = text.charCodeAt(index);
  if ((code >= 65 && code <= 90) || (code >= 97 && code <= 122) || isAsciiDigit(code) || code === 39 || code === 45) {
    return true;
  }
  if ((code === 46 || code === 44) && index > 0 && index + 1 < paraEnd) {
    return isAsciiDigit(text.charCodeAt(index - 1)) && isAsciiDigit(text.charCodeAt(index + 1));
  }
  return false;
}

function measureSliceWithSpacing(slice: string, measurer: TextMeasurer, letterSpacing: number): number {
  if (slice.length === 0) return 0;
  let w = measurer.measureTextWidth(slice);
  if (letterSpacing !== 0 && slice.length > 1) {
    w += letterSpacing * (slice.length - 1);
  }
  return w;
}

function peekNextLineStartsWith(chapterText: string, startCursor: number, prefix: string): boolean {
  let pos = startCursor;
  const len = chapterText.length;
  while (pos < len) {
    const nl = chapterText.indexOf('\n', pos);
    const end = nl === -1 ? len : nl;
    let s = pos;
    while (s < end && (chapterText.charAt(s) === ' ' || chapterText.charAt(s) === '\t' || chapterText.charAt(s) === '\u3000')) {
      s += 1;
    }
    if (s < end) {
      return chapterText.startsWith(prefix, s);
    }
    if (nl === -1) return false;
    pos = nl + 1;
  }
  return false;
}

function computeSafeJustifySpacing(lineText: string, slack: number, targetWidth: number, emWidth: number): number {
  if (lineText.length <= 1 || slack <= 0.5 || slack > targetWidth * 0.28) {
    return 0;
  }
  let asciiAlphaNumCount = 0;
  for (let i = 0; i < lineText.length; i++) {
    const c = lineText.charCodeAt(i);
    if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57)) {
      asciiAlphaNumCount += 1;
    }
  }
  const asciiRatio = asciiAlphaNumCount / lineText.length;
  const perChar = slack / (lineText.length - 1);
  const cap = asciiRatio >= 0.6 ? emWidth * 0.06 : emWidth * 0.14;
  return Math.min(perChar, cap);
}

function findLineBreak(
  text: string,
  lineStart: number,
  paraEnd: number,
  maxLineWidth: number,
  measurer: TextMeasurer,
  letterSpacing: number
): number {
  let width = 0;
  let idx = lineStart;
  while (idx < paraEnd) {
    const chWidth = measurer.measureCharWidth(text.charAt(idx));
    const spacing = idx > lineStart ? letterSpacing : 0;
    if (width + spacing + chWidth > maxLineWidth && idx > lineStart) {
      break;
    }
    width += spacing + chWidth;
    idx += 1;
  }

  if (idx >= paraEnd) {
    return paraEnd;
  }

  let breakIdx = idx;

  // Word-aware wrap: avoid splitting ASCII words or numbers mid-token at line end.
  if (
    breakIdx > lineStart &&
    breakIdx < paraEnd &&
    isAsciiWordChar(text, breakIdx, paraEnd) &&
    isAsciiWordChar(text, breakIdx - 1, paraEnd)
  ) {
    let wordStart = breakIdx - 1;
    while (wordStart > lineStart && isAsciiWordChar(text, wordStart - 1, paraEnd)) {
      wordStart -= 1;
    }
    if (wordStart > lineStart) {
      const prefixW = measureSliceWithSpacing(text.slice(lineStart, wordStart), measurer, letterSpacing);
      const wordPartW = measureSliceWithSpacing(text.slice(wordStart, breakIdx), measurer, letterSpacing);
      if (prefixW >= maxLineWidth * 0.5 || wordPartW <= maxLineWidth * 0.45) {
        breakIdx = wordStart;
      }
    }
  }

  // Kinsoku rule 1: avoid starting the next line with a line-start forbidden punctuation.
  if (breakIdx < paraEnd && LINE_START_FORBIDDEN.has(text.charAt(breakIdx)) && breakIdx - lineStart >= 2) {
    breakIdx -= 1;
  }

  // Kinsoku rule 2: avoid ending the current line with a line-end forbidden opening mark.
  while (breakIdx > lineStart + 1 && LINE_END_FORBIDDEN.has(text.charAt(breakIdx - 1))) {
    breakIdx -= 1;
  }

  // Never split a UTF-16 surrogate pair across line breaks.
  if (breakIdx > lineStart && breakIdx < paraEnd) {
    const prevCode = text.charCodeAt(breakIdx - 1);
    const nextCode = text.charCodeAt(breakIdx);
    if (prevCode >= 0xd800 && prevCode <= 0xdbff && nextCode >= 0xdc00 && nextCode <= 0xdfff) {
      breakIdx = breakIdx - 1 > lineStart ? breakIdx - 1 : Math.min(paraEnd, breakIdx + 1);
    }
  }

  return Math.max(lineStart + 1, Math.min(breakIdx, paraEnd));
}

/**
 * Pure ArkTS TXT pagination engine aligned with Android `TxtPaginator.kt`.
 */
export function paginateTxtChapter(
  chapterIndex: number,
  chapterText: string,
  viewportWidth: number,
  viewportHeight: number,
  measurer: TextMeasurer,
  config: TypographyConfig = createDefaultTypographyConfig(),
  imageAspectRatioProvider: ((relPath: string) => number | null) | null = null,
): RenderedPage[] {
  const colWidth = computeColumnWidth(viewportWidth, config);
  const colHeight = computeContentHeight(viewportHeight, config);
  const lineStep = Math.max(1, measurer.lineHeightPx * config.lineSpacingMultiplier);
  const emWidth = Math.max(1, measurer.measureCharWidth('汉'));
  const indentPx = emWidth * config.firstLineIndentEm;

  if (chapterText.length === 0) {
    return [
      {
        pageIndex: 0,
        chapterIndex: chapterIndex,
        startCharOffset: 0,
        endCharOffset: 0,
        anchorText: '',
        lines: [],
        images: [],
      },
    ];
  }

  const pages: RenderedPage[] = [];
  let currentLines: RenderedLine[] = [];
  let currentImages: RenderedImageBlock[] = [];
  let currentY = 0;

  const flushPage = (): void => {
    if (currentLines.length === 0 && currentImages.length === 0) {
      return;
    }
    let startOff = chapterText.length;
    if (currentLines.length > 0) {
      startOff = Math.min(startOff, currentLines[0].startCharOffset);
    }
    if (currentImages.length > 0) {
      startOff = Math.min(startOff, currentImages[0].startCharOffset);
    }
    let endOff = 0;
    if (currentLines.length > 0) {
      endOff = Math.max(endOff, currentLines[currentLines.length - 1].endCharOffset);
    }
    if (currentImages.length > 0) {
      endOff = Math.max(endOff, currentImages[currentImages.length - 1].endCharOffset);
    }
    const anchor = currentLines.length > 0
      ? extractAnchor(chapterText, currentLines[0].startCharOffset, endOff)
      : (currentImages[0].altText.length > 0 ? currentImages[0].altText : '[插图]');
    pages.push({
      pageIndex: pages.length,
      chapterIndex: chapterIndex,
      startCharOffset: startOff,
      endCharOffset: endOff,
      anchorText: anchor,
      lines: currentLines,
      images: currentImages,
    });
    currentLines = [];
    currentImages = [];
    currentY = 0;
  };

  let cursor = 0;
  const textLen = chapterText.length;
  while (cursor < textLen) {
    const nlIdx = chapterText.indexOf('\n', cursor);
    const paraEnd = nlIdx === -1 ? textLen : nlIdx;
    const nextCursor = nlIdx === -1 ? textLen : nlIdx + 1;

    let paraStart = cursor;
    while (
      paraStart < paraEnd &&
      (chapterText.charAt(paraStart) === ' ' ||
        chapterText.charAt(paraStart) === '\t' ||
        chapterText.charAt(paraStart) === '\u3000')
    ) {
      paraStart += 1;
    }

    if (paraStart >= paraEnd) {
      cursor = nextCursor;
      continue;
    }

    const paraSlice = chapterText.slice(paraStart, paraEnd);
    const hasRichMarkup =
      paraSlice.startsWith('[[OMNI_') ||
      paraSlice.indexOf(BOLD_START) >= 0 ||
      paraSlice.indexOf(ITALIC_START) >= 0;

    if (hasRichMarkup) {
      const parsed = parseStructuredBlockLine(paraSlice);
      if (parsed.kind === 'IMAGE' && parsed.image !== null) {
        const imgToken = parsed.image;
        const rawRatio = imageAspectRatioProvider !== null ? imageAspectRatioProvider(imgToken.relPath) : null;
        const ratio = Math.max(0.4, Math.min(3.0, rawRatio !== null && rawRatio > 0 ? rawRatio : 1.333));
        const maxImgHeight = Math.max(32, colHeight * 0.7);
        let drawW = colWidth;
        let drawH = drawW / ratio;
        if (drawH > maxImgHeight) {
          drawH = maxImgHeight;
          drawW = Math.min(colWidth, drawH * ratio);
        }
        const drawX = Math.max(0, (colWidth - drawW) / 2);
        const topGap = currentY > 0 ? config.paragraphSpacingVp * 0.4 : 0;
        const hasFollowingCaption = peekNextLineStartsWith(chapterText, nextCursor, CAPTION_MARKER);
        const captionReserve = hasFollowingCaption ? lineStep * 0.86 + config.paragraphSpacingVp * 0.6 : 0;
        if (currentY + topGap + drawH + captionReserve > colHeight && (currentLines.length > 0 || currentImages.length > 0)) {
          flushPage();
        }
        const placedY = currentY > 0 ? currentY + topGap : 0;
        currentImages.push({
          relPath: imgToken.relPath,
          altText: imgToken.altText,
          x: drawX,
          y: placedY,
          width: drawW,
          height: drawH,
          startCharOffset: paraStart,
          endCharOffset: paraEnd,
        });
        currentY = placedY + drawH + (hasFollowingCaption ? config.paragraphSpacingVp * 0.45 : config.paragraphSpacingVp * 1.1);
        cursor = nextCursor;
        continue;
      }
      if (parsed.kind === 'HR') {
        if (currentY + lineStep > colHeight && (currentLines.length > 0 || currentImages.length > 0)) {
          flushPage();
        }
        currentLines.push({
          text: '',
          x: 0,
          y: currentY + lineStep * 0.5,
          startCharOffset: paraStart,
          endCharOffset: paraEnd,
          isParagraphFirstLine: true,
          isParagraphLastLine: true,
          blockKind: 'HR',
          align: 'CENTER',
          fontScale: 1,
          isBold: false,
          isMetaColor: true,
          inlineSpans: [],
        });
        currentY += lineStep + config.paragraphSpacingVp * 0.6;
        cursor = nextCursor;
        continue;
      }

      const plainText = parsed.plainText;
      if (plainText.length === 0) {
        cursor = nextCursor;
        continue;
      }
      const fontScale =
        parsed.kind === 'H1' ? 1.35 : (parsed.kind === 'H2' ? 1.2 : (parsed.kind === 'H3' ? 1.1 : (parsed.kind === 'CAPTION' ? 0.86 : 1.0)));
      const isHeading = parsed.kind === 'H1' || parsed.kind === 'H2' || parsed.kind === 'H3';
      const isBoldBlock = isHeading;
      const isMetaBlock = parsed.kind === 'CAPTION';
      const bqIndent = parsed.kind === 'BLOCKQUOTE' ? emWidth * 1.2 : 0;
      const allowFirstLineIndent = parsed.kind === 'BODY' && parsed.align === 'LEFT' && parsed.noIndent !== true;
      const topBreathing =
        parsed.kind === 'H1' ? config.paragraphSpacingVp * 0.85 : (parsed.kind === 'H2' ? config.paragraphSpacingVp * 0.6 : (parsed.kind === 'H3' ? config.paragraphSpacingVp * 0.4 : 0));
      const bottomBreathing =
        parsed.kind === 'H1' ? config.paragraphSpacingVp * 1.25 : (parsed.kind === 'H2' ? config.paragraphSpacingVp * 1.1 : config.paragraphSpacingVp);
      const effLineH = measurer.lineHeightPx * fontScale;
      const effLineStep = lineStep * fontScale;
      // Orphan heading guard: keep heading together with at least one following body line.
      if (isHeading && currentY > 0 && (currentLines.length > 0 || currentImages.length > 0)) {
        const minKeepWithNext = topBreathing + effLineStep + bottomBreathing + measurer.lineHeightPx;
        if (currentY + minKeepWithNext > colHeight) {
          flushPage();
        }
      }
      if (currentY > 0 && topBreathing > 0) {
        currentY += topBreathing;
      }

      let localStart = 0;
      let firstLineOfPara = true;
      while (localStart < plainText.length) {
        const baseIndent = bqIndent + (allowFirstLineIndent && firstLineOfPara ? indentPx : 0);
        const availWidth = Math.max(emWidth * fontScale, colWidth - baseIndent);
        const measureBudget = Math.max(emWidth, availWidth / fontScale);
        const localEnd = findLineBreak(
          plainText,
          localStart,
          plainText.length,
          measureBudget,
          measurer,
          config.letterSpacingVp
        );
        if (currentY + effLineH > colHeight && (currentLines.length > 0 || currentImages.length > 0)) {
          flushPage();
        }
        const lineText = plainText.slice(localStart, localEnd);
        const isLastOfPara = localEnd >= plainText.length;
        let baseRawW = measurer.measureTextWidth(lineText);
        if (config.letterSpacingVp !== 0 && lineText.length > 1) {
          baseRawW += config.letterSpacingVp * (lineText.length - 1);
        }
        const rawWidth = baseRawW * fontScale;
        let xOffset = baseIndent;
        if (parsed.align === 'CENTER') {
          xOffset = bqIndent + Math.max(0, (colWidth - bqIndent - rawWidth) * 0.5);
        } else if (parsed.align === 'RIGHT') {
          xOffset = bqIndent + Math.max(0, colWidth - bqIndent - rawWidth);
        }
        const canJustify = !isLastOfPara && !isHeading && parsed.align === 'LEFT' && parsed.kind !== 'CAPTION';
        const justifySpacing = canJustify
          ? computeSafeJustifySpacing(lineText, availWidth - rawWidth, availWidth, emWidth * fontScale)
          : 0;
        const lineSpans: InlineTextSpan[] = [];
        for (let si = 0; si < parsed.inlineSpans.length; si++) {
          const sp = parsed.inlineSpans[si];
          const s = Math.max(sp.start, localStart);
          const e = Math.min(sp.end, localEnd);
          if (e > s) {
            lineSpans.push({ start: s - localStart, end: e - localStart, bold: sp.bold, italic: sp.italic });
          }
        }
        currentLines.push({
          text: lineText,
          x: xOffset,
          y: currentY + effLineH,
          startCharOffset: paraStart + localStart,
          endCharOffset: isLastOfPara ? paraEnd : Math.min(paraEnd, paraStart + localEnd),
          isParagraphFirstLine: firstLineOfPara,
          isParagraphLastLine: isLastOfPara,
          contentWidthPx: rawWidth,
          targetWidthPx: availWidth,
          extraLetterSpacingVp: justifySpacing,
          blockKind: parsed.kind,
          align: parsed.align,
          fontScale: fontScale,
          isBold: isBoldBlock,
          isMetaColor: isMetaBlock,
          inlineSpans: lineSpans,
        });
        currentY += effLineStep;
        localStart = localEnd;
        firstLineOfPara = false;
      }
      currentY += bottomBreathing;
      cursor = nextCursor;
      continue;
    }

    const trimmedPlain = paraSlice.trim();
    if (TXT_SCENE_BREAK_REGEX.test(trimmedPlain)) {
      if (currentY + lineStep > colHeight && (currentLines.length > 0 || currentImages.length > 0)) {
        flushPage();
      }
      currentLines.push({
        text: '',
        x: 0,
        y: currentY + lineStep * 0.5,
        startCharOffset: paraStart,
        endCharOffset: paraEnd,
        isParagraphFirstLine: true,
        isParagraphLastLine: true,
        blockKind: 'HR',
        align: 'CENTER',
        fontScale: 1,
        isBold: false,
        isMetaColor: true,
        inlineSpans: [],
      });
      currentY += lineStep + config.paragraphSpacingVp * 0.6;
      cursor = nextCursor;
      continue;
    }

    const isTxtChapterHeading =
      paraStart === 0 &&
      trimmedPlain.length >= 2 &&
      trimmedPlain.length <= 40 &&
      TXT_CHAPTER_HEADING_REGEX.test(trimmedPlain);
    if (isTxtChapterHeading) {
      const hScale = 1.25;
      const hLineH = measurer.lineHeightPx * hScale;
      const hLineStep = lineStep * hScale;
      let hStart = paraStart;
      let hFirst = true;
      while (hStart < paraEnd) {
        const measureBudget = Math.max(emWidth, colWidth / hScale);
        const hEnd = findLineBreak(
          chapterText,
          hStart,
          paraEnd,
          measureBudget,
          measurer,
          config.letterSpacingVp
        );
        if (currentY + hLineH > colHeight && (currentLines.length > 0 || currentImages.length > 0)) {
          flushPage();
        }
        const lineText = chapterText.slice(hStart, hEnd);
        const isLastOfPara = hEnd >= paraEnd;
        let baseRawW = measurer.measureTextWidth(lineText);
        if (config.letterSpacingVp !== 0 && lineText.length > 1) {
          baseRawW += config.letterSpacingVp * (lineText.length - 1);
        }
        const rawWidth = baseRawW * hScale;
        currentLines.push({
          text: lineText,
          x: 0,
          y: currentY + hLineH,
          startCharOffset: hStart,
          endCharOffset: hEnd,
          isParagraphFirstLine: hFirst,
          isParagraphLastLine: isLastOfPara,
          contentWidthPx: rawWidth,
          targetWidthPx: colWidth,
          extraLetterSpacingVp: 0,
          blockKind: 'H1',
          align: 'LEFT',
          fontScale: hScale,
          isBold: true,
          isMetaColor: false,
          inlineSpans: [],
        });
        currentY += hLineStep;
        hStart = hEnd;
        hFirst = false;
      }
      currentY += config.paragraphSpacingVp * 1.15;
      cursor = nextCursor;
      continue;
    }

    let lineStart = paraStart;
    let firstLineOfPara = true;

    while (lineStart < paraEnd) {
      const xOffset = firstLineOfPara ? indentPx : 0;
      const maxLineWidth = Math.max(emWidth, colWidth - xOffset);

      const breakIdx = findLineBreak(
        chapterText,
        lineStart,
        paraEnd,
        maxLineWidth,
        measurer,
        config.letterSpacingVp
      );

      if (currentY + measurer.lineHeightPx > colHeight && (currentLines.length > 0 || currentImages.length > 0)) {
        flushPage();
      }

      const lineText = chapterText.slice(lineStart, breakIdx);
      const isLastOfPara = breakIdx >= paraEnd;
      let rawWidth = measurer.measureTextWidth(lineText);
      if (config.letterSpacingVp !== 0 && lineText.length > 1) {
        rawWidth += config.letterSpacingVp * (lineText.length - 1);
      }
      const justifySpacing = !isLastOfPara
        ? computeSafeJustifySpacing(lineText, maxLineWidth - rawWidth, maxLineWidth, emWidth)
        : 0;

      currentLines.push({
        text: lineText,
        x: xOffset,
        y: currentY + measurer.lineHeightPx,
        startCharOffset: lineStart,
        endCharOffset: breakIdx,
        isParagraphFirstLine: firstLineOfPara,
        isParagraphLastLine: isLastOfPara,
        contentWidthPx: rawWidth,
        targetWidthPx: maxLineWidth,
        extraLetterSpacingVp: justifySpacing,
      });

      currentY += lineStep;
      lineStart = breakIdx;
      firstLineOfPara = false;
    }

    currentY += config.paragraphSpacingVp;
    cursor = nextCursor;
  }

  flushPage();

  if (pages.length === 0) {
    pages.push({
      pageIndex: 0,
      chapterIndex: chapterIndex,
      startCharOffset: 0,
      endCharOffset: chapterText.length,
      anchorText: extractAnchor(chapterText, 0, chapterText.length),
      lines: [],
    });
  }
  return pages;
}

/**
 * Resolves the page index containing `expectedCharOffset` (using `core_model`'s
 * deterministic `resolveTxtAnchor`), aligning to an even spread start in 2-column mode.
 */
export function findPageIndexForOffset(
  pages: RenderedPage[],
  chapterText: string,
  expectedCharOffset: number,
  anchorText: string | null | undefined,
  columnCount: number = 1
): number {
  if (pages.length === 0) {
    return 0;
  }
  const resolved = resolveTxtAnchor(chapterText, expectedCharOffset, anchorText).resolvedOffset;

  let matchedPage = -1;
  for (let i = 0; i < pages.length; i++) {
    const p = pages[i];
    if (resolved >= p.startCharOffset && resolved < p.endCharOffset) {
      matchedPage = i;
      break;
    }
  }
  if (matchedPage === -1) {
    matchedPage = 0;
    for (let i = pages.length - 1; i >= 0; i--) {
      if (pages[i].startCharOffset <= resolved) {
        matchedPage = i;
        break;
      }
    }
  }

  if (columnCount === 2) {
    return Math.floor(matchedPage / 2) * 2;
  }
  return matchedPage;
}
