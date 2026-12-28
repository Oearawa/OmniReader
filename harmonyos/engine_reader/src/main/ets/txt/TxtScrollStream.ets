import { RenderedImageBlock, RenderedLine, RenderedPage } from './TxtPaginator';

export interface ScrollStreamLine {
  yVp: number;
  line: RenderedLine;
  pageIndex: number;
}

export interface ScrollStreamImage {
  yVp: number;
  image: RenderedImageBlock;
  pageIndex: number;
}

export interface ScrollChapterStream {
  chapterIndex: number;
  chapterTitle: string;
  lines: ScrollStreamLine[];
  images: ScrollStreamImage[];
  totalHeightVp: number;
  lineHeightVp: number;
}

export interface VisibleLineRange {
  start: number;
  end: number;
}

export function buildScrollChapterStream(
  chapterIndex: number,
  chapterTitle: string,
  pages: RenderedPage[],
  lineHeightVp: number,
  paragraphSpacingVp: number
): ScrollChapterStream {
  const safeLineH = Math.max(12, lineHeightVp);
  const safeParaGap = Math.max(0, paragraphSpacingVp);
  if (pages.length === 0) {
    return {
      chapterIndex,
      chapterTitle,
      lines: [],
      images: [],
      totalHeightVp: safeLineH * 3,
      lineHeightVp: safeLineH,
    };
  }

  const outLines: ScrollStreamLine[] = [];
  const outImages: ScrollStreamImage[] = [];
  const initialBaseline = safeParaGap * 0.4 + safeLineH;
  let hasEmittedLine = false;
  let lastLineWasParaLast = true;
  let lastPageLastBaseline = 0;

  for (let p = 0; p < pages.length; p++) {
    const page = pages[p];
    const pageLines = page.lines;
    const pageImages = page.images ?? [];
    if (pageLines.length === 0 && pageImages.length === 0) {
      continue;
    }

    const firstLine = pageLines.length > 0 ? pageLines[0] : null;
    let minImgTop = Number.POSITIVE_INFINITY;
    for (let i = 0; i < pageImages.length; i++) {
      if (pageImages[i].y < minImgTop) {
        minImgTop = pageImages[i].y;
      }
    }
    const lineTopY = firstLine !== null ? firstLine.y - safeLineH : Number.POSITIVE_INFINITY;
    const hasTopImageAboveText = minImgTop < lineTopY;
    const pageTopRefY = hasTopImageAboveText
      ? minImgTop
      : (firstLine !== null ? firstLine.y : safeLineH);
    let pageBaseOffset = 0;
    if (!hasEmittedLine) {
      const anchorTop = hasTopImageAboveText ? safeParaGap * 0.4 : initialBaseline;
      pageBaseOffset = anchorTop - pageTopRefY;
    } else {
      const gap = hasTopImageAboveText
        ? safeParaGap * 1.1
        : (firstLine !== null && (!firstLine.isParagraphFirstLine || !lastLineWasParaLast)
          ? safeLineH
          : safeLineH + safeParaGap);
      pageBaseOffset = lastPageLastBaseline + gap - pageTopRefY;
    }

    for (let i = 0; i < pageLines.length; i++) {
      const line = pageLines[i];
      const streamY = line.y + pageBaseOffset;
      outLines.push({ yVp: streamY, line, pageIndex: page.pageIndex });
      hasEmittedLine = true;
      lastLineWasParaLast = line.isParagraphLastLine ?? true;
      lastPageLastBaseline = streamY;
    }

    for (let i = 0; i < pageImages.length; i++) {
      const img = pageImages[i];
      const imgTopY = img.y + pageBaseOffset;
      outImages.push({ yVp: imgTopY, image: img, pageIndex: page.pageIndex });
      const imgBottom = imgTopY + img.height;
      if (!hasEmittedLine || imgBottom > lastPageLastBaseline) {
        lastPageLastBaseline = imgBottom;
        hasEmittedLine = true;
        lastLineWasParaLast = true;
      }
    }
  }

  const totalHeight = Math.max(
    safeLineH * 3,
    (hasEmittedLine ? lastPageLastBaseline : safeLineH) + safeLineH * 0.55 + safeParaGap * 1.4
  );
  return {
    chapterIndex,
    chapterTitle,
    lines: outLines,
    images: outImages,
    totalHeightVp: totalHeight,
    lineHeightVp: safeLineH,
  };
}

export function findVisibleScrollLineRange(
  lines: ScrollStreamLine[],
  viewTopY: number,
  viewBottomY: number,
  lineHeightVp: number
): VisibleLineRange {
  if (lines.length === 0 || viewBottomY <= viewTopY) {
    return { start: 0, end: -1 };
  }
  const safeLineH = Math.max(12, lineHeightVp);
  const topThreshold = viewTopY - safeLineH * 0.45;
  const bottomThreshold = viewBottomY + safeLineH * 1.35;

  let lo = 0;
  let hi = lines.length - 1;
  let firstIdx = lines.length;
  while (lo <= hi) {
    const mid = (lo + hi) >>> 1;
    if (lines[mid].yVp >= topThreshold) {
      firstIdx = mid;
      hi = mid - 1;
    } else {
      lo = mid + 1;
    }
  }
  if (firstIdx >= lines.length) {
    return { start: 0, end: -1 };
  }

  lo = firstIdx;
  hi = lines.length - 1;
  let lastIdx = firstIdx - 1;
  while (lo <= hi) {
    const mid = (lo + hi) >>> 1;
    if (lines[mid].yVp <= bottomThreshold) {
      lastIdx = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (lastIdx < firstIdx) {
    return { start: 0, end: -1 };
  }
  return { start: firstIdx, end: lastIdx };
}

export function findScrollPageIndexAtY(lines: ScrollStreamLine[], targetY: number): number {
  if (lines.length === 0) {
    return 0;
  }
  let lo = 0;
  let hi = lines.length - 1;
  let best = 0;
  while (lo <= hi) {
    const mid = (lo + hi) >>> 1;
    if (lines[mid].yVp <= targetY) {
      best = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return lines[Math.min(best, lines.length - 1)].pageIndex;
}

export function findStreamYForScrollPage(
  lines: ScrollStreamLine[],
  pageIndex: number,
  lineHeightVp: number
): number {
  if (lines.length === 0 || pageIndex <= 0) {
    return 0;
  }
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].pageIndex >= pageIndex) {
      return Math.max(0, lines[i].yVp - lineHeightVp);
    }
  }
  return 0;
}
