import {
  DragDirectionLock,
  HighlightNoteRecord,
  ReaderPageTurnMode,
  normalizeAnnotationColor,
} from 'core_model';
import {
  RenderedImageBlock,
  RenderedLine,
  RenderedPage,
  RichBlockKind,
  RichTextAlign,
  TypographyConfig,
} from 'engine_reader';

export interface DualColumnTextSpan {
  key: string;
  text: string;
  bold: boolean;
  italic: boolean;
  highlightBgHex: string;
  highlightUnderlineHex: string;
}

export type DualColumnBlockKind = 'TEXT_RUN' | 'HEADING' | 'BLOCKQUOTE' | 'CAPTION' | 'HR' | 'IMAGE';

export interface DualColumnRenderBlock {
  key: string;
  kind: DualColumnBlockKind;
  plainText: string;
  spans: DualColumnTextSpan[];
  hasRichSpans: boolean;
  align: RichTextAlign;
  fontScale: number;
  isBold: boolean;
  isMetaColor: boolean;
  imageRelPath: string;
  imageAltText: string;
  imageWidthVp: number;
  imageHeightVp: number;
}

export interface DualColumnAnnotationContext {
  highlights: HighlightNoteRecord[];
  searchPulseChapter: number;
  searchPulseStart: number;
  searchPulseEnd: number;
  ttsHighlightChapter: number;
  ttsHighlightStart: number;
  ttsHighlightEnd: number;
  isDark: boolean;
}

export interface DualColumnSlideTransforms {
  currX: number;
  prevX: number;
  nextX: number;
}

export type DualColumnSnapshotSlot = 'prev' | 'curr' | 'next';

interface RawParagraphRun {
  kind: RichBlockKind;
  align: RichTextAlign;
  fontScale: number;
  isBold: boolean;
  isMetaColor: boolean;
  yVp: number;
  lines: RenderedLine[];
  indentPrefix: string;
}

interface IndexedCharHighlight {
  startCharOffset: number;
  endCharOffset: number;
  bgHex: string;
  underlineHex: string;
}

interface BlockTextSegment {
  text: string;
  bold: boolean;
  italic: boolean;
  highlightBgHex: string;
  highlightUnderlineHex: string;
}

function resolveHighlightRgba(rawColor: string, isDark: boolean): [string, string] {
  const norm = normalizeAnnotationColor(rawColor);
  if (norm === 'blue') {
    return [
      isDark ? 'rgba(56, 189, 248, 0.25)' : 'rgba(186, 230, 253, 0.34)',
      'rgba(27, 136, 238, 0.78)',
    ];
  }
  if (norm === 'green') {
    return [
      isDark ? 'rgba(74, 222, 128, 0.25)' : 'rgba(187, 247, 208, 0.34)',
      'rgba(34, 197, 94, 0.78)',
    ];
  }
  if (norm === 'pink') {
    return [
      isDark ? 'rgba(244, 114, 182, 0.25)' : 'rgba(251, 207, 232, 0.34)',
      'rgba(236, 72, 153, 0.78)',
    ];
  }
  if (norm === 'purple') {
    return [
      isDark ? 'rgba(167, 139, 250, 0.25)' : 'rgba(221, 214, 254, 0.36)',
      'rgba(139, 92, 246, 0.78)',
    ];
  }
  return [
    isDark ? 'rgba(234, 179, 8, 0.26)' : 'rgba(254, 240, 138, 0.36)',
    'rgba(234, 179, 8, 0.78)',
  ];
}

function collectChapterHighlights(
  chapterIndex: number,
  annotations: DualColumnAnnotationContext
): IndexedCharHighlight[] {
  const out: IndexedCharHighlight[] = [];
  for (let i = 0; i < annotations.highlights.length; i++) {
    const hl = annotations.highlights[i];
    if (!hl.deleted && hl.chapterIndex === chapterIndex && hl.endCharOffset > hl.startCharOffset) {
      const colors = resolveHighlightRgba(hl.color, annotations.isDark);
      out.push({
        startCharOffset: hl.startCharOffset,
        endCharOffset: hl.endCharOffset,
        bgHex: colors[0],
        underlineHex: colors[1],
      });
    }
  }
  if (
    annotations.ttsHighlightChapter === chapterIndex &&
    annotations.ttsHighlightStart >= 0 &&
    annotations.ttsHighlightEnd > annotations.ttsHighlightStart
  ) {
    out.push({
      startCharOffset: annotations.ttsHighlightStart,
      endCharOffset: annotations.ttsHighlightEnd,
      bgHex: annotations.isDark ? '#2A3B9EFF' : '#1A1B88EE',
      underlineHex: '',
    });
  }
  if (
    annotations.searchPulseChapter === chapterIndex &&
    annotations.searchPulseStart >= 0 &&
    annotations.searchPulseEnd > annotations.searchPulseStart
  ) {
    out.push({
      startCharOffset: annotations.searchPulseStart,
      endCharOffset: annotations.searchPulseEnd,
      bgHex: 'rgba(27, 136, 238, 0.26)',
      underlineHex: '',
    });
  }
  return out;
}

function appendSegmentMerged(target: BlockTextSegment[], next: BlockTextSegment): void {
  if (next.text.length === 0) {
    return;
  }
  if (target.length > 0) {
    const prev = target[target.length - 1];
    if (
      prev.bold === next.bold &&
      prev.italic === next.italic &&
      prev.highlightBgHex === next.highlightBgHex &&
      prev.highlightUnderlineHex === next.highlightUnderlineHex
    ) {
      prev.text += next.text;
      return;
    }
  }
  target.push(next);
}

function appendStyledLineSegments(
  line: RenderedLine,
  defaultBold: boolean,
  chapterHighlights: IndexedCharHighlight[],
  out: BlockTextSegment[]
): void {
  const text = line.text;
  if (text.length === 0) {
    return;
  }
  const inlineSpans = line.inlineSpans ?? [];
  const lineStart = line.startCharOffset;
  const lineEnd = line.startCharOffset + text.length;

  let anyHl = false;
  for (let i = 0; i < chapterHighlights.length; i++) {
    const hl = chapterHighlights[i];
    if (hl.startCharOffset < lineEnd && hl.endCharOffset > lineStart) {
      anyHl = true;
      break;
    }
  }

  if (inlineSpans.length === 0 && !anyHl) {
    appendSegmentMerged(out, {
      text,
      bold: defaultBold || line.isBold === true,
      italic: false,
      highlightBgHex: '',
      highlightUnderlineHex: '',
    });
    return;
  }

  const cuts: number[] = [0, text.length];
  const pushCut = (idx: number): void => {
    const clamped = Math.max(0, Math.min(text.length, idx));
    if (!cuts.includes(clamped)) {
      cuts.push(clamped);
    }
  };
  for (let i = 0; i < inlineSpans.length; i++) {
    pushCut(inlineSpans[i].start);
    pushCut(inlineSpans[i].end);
  }
  if (anyHl) {
    for (let i = 0; i < chapterHighlights.length; i++) {
      const hl = chapterHighlights[i];
      if (hl.startCharOffset < lineEnd && hl.endCharOffset > lineStart) {
        pushCut(hl.startCharOffset - lineStart);
        pushCut(hl.endCharOffset - lineStart);
      }
    }
  }
  cuts.sort((a: number, b: number) => a - b);

  for (let c = 0; c < cuts.length - 1; c++) {
    const sLocal = cuts[c];
    const eLocal = cuts[c + 1];
    if (eLocal <= sLocal) {
      continue;
    }
    let bold = defaultBold || line.isBold === true;
    let italic = false;
    for (let i = 0; i < inlineSpans.length; i++) {
      const sp = inlineSpans[i];
      if (sp.start <= sLocal && sp.end >= eLocal) {
        if (sp.bold) {
          bold = true;
        }
        if (sp.italic) {
          italic = true;
        }
      }
    }
    let bgHex = '';
    let underlineHex = '';
    if (anyHl) {
      const sChar = lineStart + sLocal;
      const eChar = lineStart + eLocal;
      for (let i = 0; i < chapterHighlights.length; i++) {
        const hl = chapterHighlights[i];
        if (hl.startCharOffset <= sChar && hl.endCharOffset >= eChar) {
          bgHex = hl.bgHex;
          underlineHex = hl.underlineHex;
        }
      }
    }
    appendSegmentMerged(out, {
      text: text.slice(sLocal, eLocal),
      bold,
      italic,
      highlightBgHex: bgHex,
      highlightUnderlineHex: underlineHex,
    });
  }
}

function finalizeBlockFromParagraphs(
  key: string,
  kind: DualColumnBlockKind,
  paragraphs: RawParagraphRun[],
  chapterHighlights: IndexedCharHighlight[]
): DualColumnRenderBlock {
  const first = paragraphs[0];
  if (kind === 'HR') {
    return {
      key,
      kind: 'HR',
      plainText: '',
      spans: [],
      hasRichSpans: false,
      align: 'CENTER',
      fontScale: 1,
      isBold: false,
      isMetaColor: true,
      imageRelPath: '',
      imageAltText: '',
      imageWidthVp: 0,
      imageHeightVp: 0,
    };
  }

  let plainText = '';
  const segments: BlockTextSegment[] = [];
  for (let pIdx = 0; pIdx < paragraphs.length; pIdx++) {
    const para = paragraphs[pIdx];
    if (pIdx > 0) {
      plainText += '\n';
      appendSegmentMerged(segments, {
        text: '\n',
        bold: first.isBold,
        italic: false,
        highlightBgHex: '',
        highlightUnderlineHex: '',
      });
    }
    if (para.indentPrefix.length > 0) {
      plainText += para.indentPrefix;
      appendSegmentMerged(segments, {
        text: para.indentPrefix,
        bold: first.isBold,
        italic: false,
        highlightBgHex: '',
        highlightUnderlineHex: '',
      });
    }
    for (let lIdx = 0; lIdx < para.lines.length; lIdx++) {
      const line = para.lines[lIdx];
      plainText += line.text;
      appendStyledLineSegments(line, para.isBold, chapterHighlights, segments);
    }
  }

  let hasRichSpans = false;
  for (let i = 0; i < segments.length; i++) {
    const seg = segments[i];
    const boldDiff = kind !== 'HEADING' && seg.bold;
    if (boldDiff || seg.italic || seg.highlightBgHex.length > 0 || seg.highlightUnderlineHex.length > 0) {
      hasRichSpans = true;
      break;
    }
  }

  const spans: DualColumnTextSpan[] = [];
  if (hasRichSpans) {
    for (let i = 0; i < segments.length; i++) {
      const seg = segments[i];
      spans.push({
        key: `${key}_s${i}`,
        text: seg.text,
        bold: seg.bold,
        italic: seg.italic,
        highlightBgHex: seg.highlightBgHex,
        highlightUnderlineHex: seg.highlightUnderlineHex,
      });
    }
  }

  return {
    key,
    kind,
    plainText,
    spans,
    hasRichSpans,
    align: first.align,
    fontScale: first.fontScale,
    isBold: first.isBold,
    isMetaColor: first.isMetaColor,
    imageRelPath: '',
    imageAltText: '',
    imageWidthVp: 0,
    imageHeightVp: 0,
  };
}

function groupLinesIntoParagraphRuns(
  lines: RenderedLine[],
  indentEm: number
): RawParagraphRun[] {
  const indentCount = Math.max(0, Math.round(indentEm));
  const fullIndent = indentCount > 0 ? '\u3000'.repeat(indentCount) : '';
  const runs: RawParagraphRun[] = [];
  let cur: RawParagraphRun | null = null;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const kind: RichBlockKind = line.blockKind ?? 'BODY';
    const align: RichTextAlign = line.align ?? 'LEFT';
    const fontScale = line.fontScale ?? 1;
    const isBold = line.isBold === true;
    const isMetaColor = line.isMetaColor === true;
    const prev = i > 0 ? lines[i - 1] : null;
    const prevKind: RichBlockKind = prev !== null ? (prev.blockKind ?? 'BODY') : kind;
    const prevAlign: RichTextAlign = prev !== null ? (prev.align ?? 'LEFT') : align;

    const startsNewPara =
      cur === null ||
      kind === 'HR' ||
      prevKind === 'HR' ||
      kind !== prevKind ||
      align !== prevAlign ||
      line.isParagraphFirstLine ||
      (prev !== null && prev.isParagraphLastLine === true);

    if (startsNewPara) {
      const shouldIndent =
        kind === 'BODY' &&
        align === 'LEFT' &&
        line.isParagraphFirstLine &&
        fullIndent.length > 0;
      cur = {
        kind,
        align,
        fontScale,
        isBold,
        isMetaColor,
        yVp: line.y,
        lines: [line],
        indentPrefix: shouldIndent ? fullIndent : '',
      };
      runs.push(cur);
    } else if (cur !== null) {
      cur.lines.push(line);
    }
  }
  return runs;
}

function isPlainCoalescableParagraph(para: RawParagraphRun): boolean {
  return para.kind === 'BODY' && para.align === 'LEFT' && para.fontScale === 1 && !para.isMetaColor;
}

interface OrderedPageEntry {
  sortY: number;
  para: RawParagraphRun | null;
  image: RenderedImageBlock | null;
}

/**
 * Converts a paginated `RenderedPage` into minimal native ArkUI blocks:
 * consecutive left-aligned `BODY` paragraphs collapse into a single `TEXT_RUN` block so
 * a dense novel spread stays at ~1 `Text` node per column instead of dozens of per-line nodes.
 */
export function buildDualColumnBlocks(
  page: RenderedPage | null,
  typography: TypographyConfig,
  annotations: DualColumnAnnotationContext
): DualColumnRenderBlock[] {
  if (page === null) {
    return [];
  }
  const lines = page.lines;
  const images = page.images ?? [];
  if (lines.length === 0 && images.length === 0) {
    return [];
  }

  const chapterHighlights = collectChapterHighlights(page.chapterIndex, annotations);
  const paraRuns = groupLinesIntoParagraphRuns(lines, typography.firstLineIndentEm);

  const ordered: OrderedPageEntry[] = [];
  for (let i = 0; i < paraRuns.length; i++) {
    ordered.push({ sortY: paraRuns[i].yVp, para: paraRuns[i], image: null });
  }
  for (let i = 0; i < images.length; i++) {
    ordered.push({ sortY: images[i].y, para: null, image: images[i] });
  }
  if (images.length > 0) {
    ordered.sort((a: OrderedPageEntry, b: OrderedPageEntry) => a.sortY - b.sortY);
  }

  const out: DualColumnRenderBlock[] = [];
  let pendingPlain: RawParagraphRun[] = [];
  let blockSeq = 0;

  const flushPlainRun = (): void => {
    if (pendingPlain.length === 0) {
      return;
    }
    const key = `p${page.chapterIndex}_${page.pageIndex}_b${blockSeq}`;
    blockSeq += 1;
    out.push(finalizeBlockFromParagraphs(key, 'TEXT_RUN', pendingPlain, chapterHighlights));
    pendingPlain = [];
  };

  for (let i = 0; i < ordered.length; i++) {
    const entry = ordered[i];
    if (entry.image !== null) {
      flushPlainRun();
      const img = entry.image;
      const key = `p${page.chapterIndex}_${page.pageIndex}_img${blockSeq}`;
      blockSeq += 1;
      out.push({
        key,
        kind: 'IMAGE',
        plainText: img.altText,
        spans: [],
        hasRichSpans: false,
        align: 'CENTER',
        fontScale: 1,
        isBold: false,
        isMetaColor: true,
        imageRelPath: img.relPath,
        imageAltText: img.altText,
        imageWidthVp: img.width,
        imageHeightVp: img.height,
      });
      continue;
    }
    const para = entry.para;
    if (para === null) {
      continue;
    }
    if (isPlainCoalescableParagraph(para)) {
      pendingPlain.push(para);
      continue;
    }
    flushPlainRun();
    const kind: DualColumnBlockKind =
      para.kind === 'HR'
        ? 'HR'
        : para.kind === 'BLOCKQUOTE'
          ? 'BLOCKQUOTE'
          : para.kind === 'CAPTION'
            ? 'CAPTION'
            : (para.kind === 'H1' || para.kind === 'H2' || para.kind === 'H3')
              ? 'HEADING'
              : 'TEXT_RUN';
    const key = `p${page.chapterIndex}_${page.pageIndex}_b${blockSeq}`;
    blockSeq += 1;
    out.push(finalizeBlockFromParagraphs(key, kind, [para], chapterHighlights));
  }
  flushPlainRun();
  return out;
}

export const SIM_SNAPSHOT_POST_TURN_DELAY_MS: number = 16;
export const SIM_SNAPSHOT_IDLE_DEBOUNCE_MS: number = SIM_SNAPSHOT_POST_TURN_DELAY_MS;
export const BOOK_SPINE_GUTTER_WIDTH_VP: number = 22;

export type DualColumnTurnDispatchAction = 'CURL' | 'SLIDE' | 'INSTANT_CUT' | 'NONE_BOUNDARY';

/**
 * Resting dual-column center-spine gutter crease shadow peak opacity, aligned 1:1 with
 * Android `computeCenterSpinePeakAlpha`.
 */
export function computeCenterSpinePeakAlpha(isDark: boolean, themeWire: string): number {
  const norm = themeWire.trim().toLowerCase();
  if (isDark || norm === 'dark') {
    return 0.260;
  }
  if (norm === 'light' || norm === 'green') {
    return 0.070;
  }
  return 0.078;
}

/**
 * Full 1.0x `ComponentSnapshot` scale so GPU `simulation` curl frames match native
 * `DualColumnSpreadView` physical pixel sharpness with zero downsampling blur.
 */
export function computeDualColumnSnapshotScale(_widthVp: number, _heightVp: number): number {
  return 1.0;
}

/**
 * Pure turn dispatch decision for dual-column flips:
 * In `simulation` mode, having the current snapshot alone is sufficient to play a 100%
 * book-spine curl via transparent underlay reveal — it NEVER degrades into `SLIDE`.
 */
export function resolveDualColumnTurnDispatch(
  mode: ReaderPageTurnMode,
  hasCurrSnapshot: boolean,
  isRubberBand: boolean
): DualColumnTurnDispatchAction {
  if (mode === 'none') {
    return isRubberBand ? 'NONE_BOUNDARY' : 'INSTANT_CUT';
  }
  if (mode === 'simulation') {
    if (isRubberBand) {
      return 'NONE_BOUNDARY';
    }
    return hasCurrSnapshot ? 'CURL' : 'INSTANT_CUT';
  }
  return 'SLIDE';
}

/**
 * Non-starving capture guard: allows single-neighbor `ComponentSnapshot.get()` to complete
 * without being starved by taps or active simulation curls; only pauses during `slide` animations
 * or non-simulation modes.
 */
export function shouldAllowSimulationSnapshotCapture(
  mode: ReaderPageTurnMode,
  isSlideAnimating: boolean
): boolean {
  return mode === 'simulation' && !isSlideAnimating;
}

/**
 * Computes native ArkUI `.translate({ x })` offsets for the official 3-page `Stack`
 * (`next`, `curr`, `prev`) in `slide` and rest states.
 */
export function computeDualColumnSlideTransforms(
  viewportWidthVp: number,
  dragOffsetVp: number,
  lockedDirection: DragDirectionLock,
  isRubberBand: boolean
): DualColumnSlideTransforms {
  const w = Math.max(1, Number.isFinite(viewportWidthVp) ? viewportWidthVp : 1);
  const dx = Number.isFinite(dragOffsetVp) ? dragOffsetVp : 0;
  if (Math.abs(dx) < 0.5 || lockedDirection === 'NONE') {
    return { currX: 0, prevX: -w, nextX: 0 };
  }
  if (isRubberBand) {
    return { currX: dx, prevX: -w, nextX: w };
  }
  if (lockedDirection === 'NEXT' || dx < 0) {
    const clampedDx = Math.max(-w, Math.min(0, dx));
    return { currX: clampedDx, prevX: -w, nextX: w + clampedDx };
  }
  const clampedDx = Math.max(0, Math.min(w, dx));
  return { currX: clampedDx, prevX: -w + clampedDx, nextX: 0 };
}

/**
 * Official `bpta-reader-page-flip` rule: the GPU curl `NodeContainer` overlay is visible
 * ONLY while a `simulation` curl gesture or release animation is actively running.
 */
export function resolveDualColumnOverlayVisibility(
  mode: ReaderPageTurnMode,
  isCurlActive: boolean
): boolean {
  return mode === 'simulation' && isCurlActive;
}

/**
 * Only hide `omni_dual_curr` when the target snapshot is NOT yet available and live native
 * underlay reveal is genuinely required. When both `curr` and target snapshots are ready,
 * `DualColumnRenderNode` paints 100% of `[0, W]` opaquely, keeping `curr` visible underneath
 * to physically prevent any first-frame bleed-through flicker.
 */
export function shouldHideCurrLayerForCurl(
  hasCurrSnapshot: boolean,
  hasTargetSnapshot: boolean
): boolean {
  return hasCurrSnapshot && !hasTargetSnapshot;
}

/**
 * Overlay container visibility contract: `NodeContainer` remains laid out at rest as
 * `Visibility.Hidden` (with `HitTestMode.None`) instead of `Visibility.None` to eliminate
 * cold measure/layout lag on the very first drag frame.
 */
export function resolveCurlNodeContainerVisibility(isCurlOverlayVisible: boolean): 'visible' | 'hidden' {
  return isCurlOverlayVisible ? 'visible' : 'hidden';
}

interface SnapshotSlotEntry<T> {
  key: string;
  payload: T;
}

/**
 * Lifecycle-managed 3-slot (`prev`, `curr`, `next`) `ComponentSnapshot` `PixelMap` cache.
 * Rejects stale async captures via a monotonic generation counter, rotates surviving slots on
 * page turn so only the newly entered neighbor requires capture, and strictly invokes `releaser`
 * (`PixelMap.release()`) on every evicted or replaced handle.
 */
export class DualColumnSnapshotCache<T> {
  private readonly releaser: (item: T) => void;
  private prevEntry: SnapshotSlotEntry<T> | null = null;
  private currEntry: SnapshotSlotEntry<T> | null = null;
  private nextEntry: SnapshotSlotEntry<T> | null = null;
  private generation: number = 0;

  constructor(releaser: (item: T) => void) {
    this.releaser = releaser;
  }

  getGeneration(): number {
    return this.generation;
  }

  get(slot: DualColumnSnapshotSlot, expectedKey: string): T | null {
    const entry = this.readSlot(slot);
    if (entry === null || entry.key !== expectedKey) {
      return null;
    }
    return entry.payload;
  }

  has(slot: DualColumnSnapshotSlot, expectedKey: string): boolean {
    return this.get(slot, expectedKey) !== null;
  }

  putIfCurrent(slot: DualColumnSnapshotSlot, key: string, payload: T, expectedGeneration: number): boolean {
    if (expectedGeneration !== this.generation || key.length === 0) {
      this.safeRelease(payload);
      return false;
    }
    const existing = this.readSlot(slot);
    if (existing !== null && existing.payload !== payload && !this.isRetainedElsewhere(existing.payload, slot)) {
      this.safeRelease(existing.payload);
    }
    this.writeSlot(slot, { key, payload });
    return true;
  }

  rotateNext(newPrevKey: string | null, newCurrKey: string | null, _newNextKey: string | null): void {
    this.generation += 1;
    const oldPrev = this.prevEntry;
    const oldCurr = this.currEntry;
    const oldNext = this.nextEntry;

    const retainedPrev =
      oldCurr !== null && newPrevKey !== null && oldCurr.key === newPrevKey
        ? oldCurr
        : null;
    const retainedCurr =
      oldNext !== null && newCurrKey !== null && oldNext.key === newCurrKey
        ? oldNext
        : null;

    this.prevEntry = retainedPrev;
    this.currEntry = retainedCurr;
    this.nextEntry = null;

    this.releaseUnretained([oldPrev, oldCurr, oldNext], [retainedPrev, retainedCurr]);
  }

  rotatePrev(_newPrevKey: string | null, newCurrKey: string | null, newNextKey: string | null): void {
    this.generation += 1;
    const oldPrev = this.prevEntry;
    const oldCurr = this.currEntry;
    const oldNext = this.nextEntry;

    const retainedCurr =
      oldPrev !== null && newCurrKey !== null && oldPrev.key === newCurrKey
        ? oldPrev
        : null;
    const retainedNext =
      oldCurr !== null && newNextKey !== null && oldCurr.key === newNextKey
        ? oldCurr
        : null;

    this.prevEntry = null;
    this.currEntry = retainedCurr;
    this.nextEntry = retainedNext;

    this.releaseUnretained([oldPrev, oldCurr, oldNext], [retainedCurr, retainedNext]);
  }

  releaseAll(): void {
    this.generation += 1;
    const oldPrev = this.prevEntry;
    const oldCurr = this.currEntry;
    const oldNext = this.nextEntry;
    this.prevEntry = null;
    this.currEntry = null;
    this.nextEntry = null;
    this.releaseUnretained([oldPrev, oldCurr, oldNext], []);
  }

  private readSlot(slot: DualColumnSnapshotSlot): SnapshotSlotEntry<T> | null {
    if (slot === 'prev') {
      return this.prevEntry;
    }
    if (slot === 'curr') {
      return this.currEntry;
    }
    return this.nextEntry;
  }

  private writeSlot(slot: DualColumnSnapshotSlot, entry: SnapshotSlotEntry<T> | null): void {
    if (slot === 'prev') {
      this.prevEntry = entry;
    } else if (slot === 'curr') {
      this.currEntry = entry;
    } else {
      this.nextEntry = entry;
    }
  }

  private isRetainedElsewhere(payload: T, excludingSlot: DualColumnSnapshotSlot): boolean {
    if (excludingSlot !== 'prev' && this.prevEntry !== null && this.prevEntry.payload === payload) {
      return true;
    }
    if (excludingSlot !== 'curr' && this.currEntry !== null && this.currEntry.payload === payload) {
      return true;
    }
    if (excludingSlot !== 'next' && this.nextEntry !== null && this.nextEntry.payload === payload) {
      return true;
    }
    return false;
  }

  private releaseUnretained(
    candidates: (SnapshotSlotEntry<T> | null)[],
    retained: (SnapshotSlotEntry<T> | null)[]
  ): void {
    const released: T[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const cand = candidates[i];
      if (cand === null) {
        continue;
      }
      let isKept = false;
      for (let j = 0; j < retained.length; j++) {
        const kept = retained[j];
        if (kept !== null && kept.payload === cand.payload) {
          isKept = true;
          break;
        }
      }
      if (!isKept && !released.includes(cand.payload)) {
        released.push(cand.payload);
        this.safeRelease(cand.payload);
      }
    }
  }

  private safeRelease(item: T): void {
    try {
      this.releaser(item);
    } catch {
      // Ignore already-released payload errors
    }
  }
}
