import { ReaderTapAction } from 'core_model';
import {
  InlineTextSpan,
  RichBlockKind,
  RichTextAlign,
  TxtReaderEngine,
  TypographyConfig,
  computeTypographySignature,
  createDefaultTypographyConfig,
  parseStructuredBlockLine,
} from 'engine_reader';
import { BasicDataSource } from '../common/BasicDataSource';
import { findExtractedFileCaseInsensitive } from './EpubPurifiedHelper';
import { TxtThemePalette, isPaletteDark } from './TxtPageTurnRenderer';

export interface ScrollChromeLayoutSpec {
  headerHeightVp: number;
  footerHeightVp: number;
  fadeHeightVp: number;
  topSpacerHeightVp: number;
  bottomSpacerHeightVp: number;
  showHeader: boolean;
  showFooter: boolean;
}

export const SCROLL_FADE_HEIGHT_VP: number = 0;

/**
 * Pure full-bleed waterfall chrome spec: in scroll mode there is zero top header, zero bottom footer,
 * zero fade mask, and zero top/bottom safe-area spacer so text flows edge-to-edge vertically.
 */
export function computeScrollChromeLayout(
  _safeTopVp: number,
  _safeBottomVp: number,
  _paddingVerticalVp: number
): ScrollChromeLayoutSpec {
  return {
    headerHeightVp: 0,
    footerHeightVp: 0,
    fadeHeightVp: 0,
    topSpacerHeightVp: 0,
    bottomSpacerHeightVp: 0,
    showHeader: false,
    showFooter: false,
  };
}

export interface StyledTextSegment {
  text: string;
  bold: boolean;
  italic: boolean;
}

export function buildStyledTextSegments(text: string, spans: InlineTextSpan[]): StyledTextSegment[] {
  if (spans.length === 0 || text.length === 0) {
    return [{ text, bold: false, italic: false }];
  }
  const boundaries: number[] = [0, text.length];
  for (let i = 0; i < spans.length; i++) {
    const s = Math.max(0, Math.min(text.length, spans[i].start));
    const e = Math.max(0, Math.min(text.length, spans[i].end));
    if (!boundaries.includes(s)) {
      boundaries.push(s);
    }
    if (!boundaries.includes(e)) {
      boundaries.push(e);
    }
  }
  boundaries.sort((a: number, b: number) => a - b);
  const out: StyledTextSegment[] = [];
  for (let i = 0; i < boundaries.length - 1; i++) {
    const segStart = boundaries[i];
    const segEnd = boundaries[i + 1];
    if (segEnd <= segStart) {
      continue;
    }
    let bold = false;
    let italic = false;
    for (let j = 0; j < spans.length; j++) {
      if (spans[j].start <= segStart && spans[j].end >= segEnd) {
        if (spans[j].bold) {
          bold = true;
        }
        if (spans[j].italic) {
          italic = true;
        }
      }
    }
    out.push({ text: text.slice(segStart, segEnd), bold, italic });
  }
  return out;
}

export interface ScrollParagraphBlock {
  key: string;
  chapterIndex: number;
  chapterTitle: string;
  paragraphIndex: number;
  startCharOffset: number;
  text: string;
  isChapterHeader: boolean;
  blockKind: RichBlockKind;
  align: RichTextAlign;
  inlineSpans: InlineTextSpan[];
  styledSegments: StyledTextSegment[];
  imageRelPath?: string;
  imageAltText?: string;
}

export interface ScrollTypographyMetrics {
  bodyFontSize: number;
  bodyLineHeight: number;
  h1FontSize: number;
  h2FontSize: number;
  h3FontSize: number;
  h1BottomPad: number;
  h2BottomPad: number;
  hrPadY: number;
  captionFontSize: number;
  captionLineHeight: number;
  imageFontSize: number;
  fontFamilyCss: string;
  padH: number;
  paraSpacing: number;
  blockquoteLeftPad: number;
}

export function computeScrollTypographyMetrics(typography: TypographyConfig): ScrollTypographyMetrics {
  const baseFont = typography.fontSizeVp;
  const para = typography.paragraphSpacingVp;
  const captionSize = Math.max(11, Math.round(baseFont * 0.86));
  return {
    bodyFontSize: baseFont,
    bodyLineHeight: Math.round(baseFont * typography.lineSpacingMultiplier),
    h1FontSize: Math.round(baseFont * 1.35),
    h2FontSize: Math.round(baseFont * 1.2),
    h3FontSize: Math.round(baseFont * 1.1),
    h1BottomPad: Math.max(10, para * 1.25),
    h2BottomPad: Math.max(10, para * 1.05),
    hrPadY: Math.max(10, para * 0.8),
    captionFontSize: captionSize,
    captionLineHeight: Math.round(baseFont * 0.86 * 1.45),
    imageFontSize: Math.max(12, Math.round(baseFont * 0.9)),
    fontFamilyCss: typography.fontFamilyCss ?? 'sans-serif',
    padH: typography.paddingHorizontalVp,
    paraSpacing: para,
    blockquoteLeftPad: typography.paddingHorizontalVp + 4,
  };
}

/**
 * Pure style signature combining typography + theme palette for `LazyForEach` `keyGenerator`.
 * Any change to fontSize, lineHeight, fontFamily, margin, indent, paragraphSpacing, or theme
 * produces a new key so ArkUI `LazyForEach` immediately re-renders all visible list items.
 */
export function buildScrollRenderStyleKey(
  typography: TypographyConfig,
  palette: TxtThemePalette
): string {
  const typoSig = computeTypographySignature(typography);
  const palSig = `${palette.wireValue}|${palette.bgHex}|${palette.textHex}|${palette.metaHex}|${isPaletteDark(palette)}`;
  return `${typoSig}::${palSig}`;
}

export function buildScrollItemKey(block: ScrollParagraphBlock, styleKey: string): string {
  return `${block.key}::${styleKey}`;
}

export interface ScrollPrefetchPlan {
  shouldPrefetchNext: boolean;
  nextChapterToPrefetch: number;
  shouldPrefetchPrev: boolean;
  prevChapterToPrefetch: number;
}

export interface ScrollThrottleDecision {
  shouldEmit: boolean;
  chapterChanged: boolean;
}

export interface ScrollTrimDecision {
  trimDirection: 'NONE' | 'HEAD' | 'TAIL';
  chapterIndex: number;
}

export interface ScrollFlushedPosition {
  chapterIndex: number;
  charOffset: number;
}

export class HarmonyScrollListHandle {
  private scrollAction: ((forward: boolean) => void) | null = null;

  bind(fn: ((forward: boolean) => void) | null): void {
    this.scrollAction = fn;
  }

  scrollViewport(forward: boolean): boolean {
    if (this.scrollAction === null) {
      return false;
    }
    this.scrollAction(forward);
    return true;
  }
}

/**
 * Pure deterministic controller for incremental chapter prefetching (tail <= 8 blocks),
 * intra-chapter `onScrollIndex` progress throttling (>= 250ms), and idle `onScrollStop` trimming (> 5 chapters).
 */
export class ScrollPrefetchAndThrottleController {
  readonly prefetchTailThresholdBlocks: number;
  readonly minIntervalMs: number;
  readonly maxWindowChapters: number;
  readonly maxWindowBlocks: number;

  private lastEmittedChapter: number = -1;
  private lastEmittedOffset: number = -1;
  private lastEmitTimeMs: number = -1;
  private pendingDirty: boolean = false;
  private latestChapter: number = -1;
  private latestOffset: number = 0;

  constructor(
    prefetchTailThresholdBlocks: number = 8,
    minIntervalMs: number = 250,
    maxWindowChapters: number = 5,
    maxWindowBlocks: number = 900,
  ) {
    this.prefetchTailThresholdBlocks = Math.max(2, Math.floor(prefetchTailThresholdBlocks));
    this.minIntervalMs = Math.max(0, Math.floor(minIntervalMs));
    this.maxWindowChapters = Math.max(3, Math.floor(maxWindowChapters));
    this.maxWindowBlocks = Math.max(200, Math.floor(maxWindowBlocks));
  }

  evaluatePrefetch(
    firstIndex: number,
    lastIndex: number,
    totalBlocks: number,
    windowStartCh: number,
    windowEndCh: number,
    totalChapters: number,
  ): ScrollPrefetchPlan {
    if (totalBlocks <= 0 || totalChapters <= 0 || windowEndCh < 0) {
      return {
        shouldPrefetchNext: false,
        nextChapterToPrefetch: -1,
        shouldPrefetchPrev: false,
        prevChapterToPrefetch: -1,
      };
    }
    const safeLast = Math.max(0, lastIndex);
    const remainingTail = (totalBlocks - 1) - safeLast;
    const nextCh = windowEndCh + 1;
    const shouldNext = remainingTail <= this.prefetchTailThresholdBlocks && nextCh < totalChapters;
    const prevCh = windowStartCh - 1;
    const shouldPrev = firstIndex <= this.prefetchTailThresholdBlocks && prevCh >= 0;
    return {
      shouldPrefetchNext: shouldNext,
      nextChapterToPrefetch: shouldNext ? nextCh : -1,
      shouldPrefetchPrev: shouldPrev,
      prevChapterToPrefetch: shouldPrev ? prevCh : -1,
    };
  }

  recordScrollPosition(chapterIndex: number, charOffset: number, nowMs: number): ScrollThrottleDecision {
    const safeCh = Math.max(0, chapterIndex);
    const safeOff = Math.max(0, charOffset);
    this.latestChapter = safeCh;
    this.latestOffset = safeOff;
    const chapterChanged = safeCh !== this.lastEmittedChapter;
    const offsetChanged = safeOff !== this.lastEmittedOffset;
    if (!chapterChanged && !offsetChanged) {
      return { shouldEmit: false, chapterChanged: false };
    }
    if (chapterChanged) {
      this.lastEmittedChapter = safeCh;
      this.lastEmittedOffset = safeOff;
      this.lastEmitTimeMs = nowMs;
      this.pendingDirty = false;
      return { shouldEmit: true, chapterChanged: true };
    }
    if (this.lastEmitTimeMs < 0 || (nowMs - this.lastEmitTimeMs) >= this.minIntervalMs) {
      this.lastEmittedChapter = safeCh;
      this.lastEmittedOffset = safeOff;
      this.lastEmitTimeMs = nowMs;
      this.pendingDirty = false;
      return { shouldEmit: true, chapterChanged: false };
    }
    this.pendingDirty = true;
    return { shouldEmit: false, chapterChanged: false };
  }

  flushPendingPosition(): ScrollFlushedPosition | null {
    if (!this.pendingDirty || this.latestChapter < 0) {
      return null;
    }
    this.pendingDirty = false;
    this.lastEmittedChapter = this.latestChapter;
    this.lastEmittedOffset = this.latestOffset;
    return { chapterIndex: this.latestChapter, charOffset: this.latestOffset };
  }

  markSyncedDirectly(chapterIndex: number, charOffset: number, nowMs: number): void {
    this.lastEmittedChapter = chapterIndex;
    this.lastEmittedOffset = charOffset;
    this.latestChapter = chapterIndex;
    this.latestOffset = charOffset;
    this.lastEmitTimeMs = nowMs;
    this.pendingDirty = false;
  }

  evaluateIdleTrim(
    loadedChapters: number[],
    totalBlocks: number,
    activeChapter: number,
  ): ScrollTrimDecision {
    if (loadedChapters.length <= 3) {
      return { trimDirection: 'NONE', chapterIndex: -1 };
    }
    const overThreshold = loadedChapters.length > this.maxWindowChapters || totalBlocks > this.maxWindowBlocks;
    if (!overThreshold) {
      return { trimDirection: 'NONE', chapterIndex: -1 };
    }
    const firstCh = loadedChapters[0];
    const lastCh = loadedChapters[loadedChapters.length - 1];
    // Never trim chapters within +-2 of the active viewport chapter
    if (firstCh < activeChapter - 2) {
      return { trimDirection: 'HEAD', chapterIndex: firstCh };
    }
    if (lastCh > activeChapter + 2) {
      return { trimDirection: 'TAIL', chapterIndex: lastCh };
    }
    return { trimDirection: 'NONE', chapterIndex: -1 };
  }

  reset(): void {
    this.lastEmittedChapter = -1;
    this.lastEmittedOffset = -1;
    this.lastEmitTimeMs = -1;
    this.pendingDirty = false;
    this.latestChapter = -1;
    this.latestOffset = 0;
  }
}

/**
 * Pure guard suppressing `onScrollIndex` progress back-writes during programmatic `scrollToIndex`
 * (initial mount, TOC jump, or prepending/trimming an earlier chapter on idle).
 */
export class ScrollProgrammaticSyncGuard {
  private awaitingDispatch: boolean = false;
  private suppressUntilMs: number = 0;

  beginProgrammaticScroll(nowMs: number, graceDurationMs: number = 180): void {
    this.awaitingDispatch = true;
    this.suppressUntilMs = Math.max(this.suppressUntilMs, nowMs + Math.max(0, graceDurationMs));
  }

  markProgrammaticScrollDispatched(nowMs: number, settleMs: number = 96): void {
    this.awaitingDispatch = false;
    this.suppressUntilMs = Math.max(this.suppressUntilMs, nowMs + Math.max(0, settleMs));
  }

  shouldSuppressCallback(nowMs: number): boolean {
    if (this.awaitingDispatch && nowMs >= this.suppressUntilMs) {
      // Safety valve: never stay stuck if timer was cleared or skipped
      this.awaitingDispatch = false;
    }
    return this.awaitingDispatch || nowMs < this.suppressUntilMs;
  }

  reset(): void {
    this.awaitingDispatch = false;
    this.suppressUntilMs = 0;
  }
}

/**
 * Prevents infinite microtask loops in `HarmonyScrollListReader` by tracking
 * loaded, in-flight, and permanently empty/failed chapters within the host lifecycle.
 */
export class ScrollChapterLoadCoordinator {
  private readonly maxEntries: number;
  private readonly loadedTexts: Map<number, string> = new Map<number, string>();
  private readonly inFlight: Set<number> = new Set<number>();
  private readonly terminalEmptyOrFailed: Set<number> = new Set<number>();

  constructor(maxEntries: number = 16) {
    this.maxEntries = Math.max(4, maxEntries);
  }

  getText(ch: number): string | null {
    const found = this.loadedTexts.get(ch);
    return found !== undefined ? found : null;
  }

  shouldFetch(ch: number): boolean {
    return !this.loadedTexts.has(ch) && !this.inFlight.has(ch) && !this.terminalEmptyOrFailed.has(ch);
  }

  markInFlight(ch: number): void {
    this.inFlight.add(ch);
  }

  markLoaded(ch: number, text: string): void {
    this.inFlight.delete(ch);
    if (text.length === 0) {
      this.terminalEmptyOrFailed.add(ch);
      return;
    }
    this.terminalEmptyOrFailed.delete(ch);
    if (this.loadedTexts.has(ch)) {
      this.loadedTexts.delete(ch);
    } else if (this.loadedTexts.size >= this.maxEntries) {
      const oldest = this.loadedTexts.keys().next();
      if (!oldest.done && oldest.value !== undefined) {
        this.loadedTexts.delete(oldest.value);
      }
    }
    this.loadedTexts.set(ch, text);
  }

  markEmptyOrFailed(ch: number): void {
    this.inFlight.delete(ch);
    this.terminalEmptyOrFailed.add(ch);
  }

  reset(): void {
    this.loadedTexts.clear();
    this.inFlight.clear();
    this.terminalEmptyOrFailed.clear();
  }
}

export function normalizeScrollTitleForDedup(raw: string): string {
  return raw.replace(/[\s\u3000]+/g, '').trim();
}

export function buildChapterScrollBlocks(
  chapterIndex: number,
  chapterTitle: string,
  chapterText: string,
  firstLineIndentEm: number
): ScrollParagraphBlock[] {
  const out: ScrollParagraphBlock[] = [];
  const normalizedTitle = normalizeScrollTitleForDedup(chapterTitle);
  let checkedFirstTextDedup = false;
  out.push({
    key: `ch${chapterIndex}_hdr`,
    chapterIndex,
    chapterTitle,
    paragraphIndex: -1,
    startCharOffset: 0,
    text: chapterTitle,
    isChapterHeader: true,
    blockKind: 'H1',
    align: 'CENTER',
    inlineSpans: [],
    styledSegments: [],
  });
  const lines = chapterText.split(/\r?\n/);
  const indentPrefix = firstLineIndentEm > 0 ? '\u3000\u3000' : '';
  let charCursor = 0;
  let paraIdx = 0;
  for (let i = 0; i < lines.length; i++) {
    const rawLine = lines[i];
    const trimmed = rawLine.trim();
    if (trimmed.length > 0) {
      const parsed = parseStructuredBlockLine(trimmed);
      if (parsed.kind === 'HR') {
        out.push({
          key: `ch${chapterIndex}_hr${paraIdx}_${charCursor}`,
          chapterIndex,
          chapterTitle,
          paragraphIndex: paraIdx,
          startCharOffset: charCursor,
          text: '',
          isChapterHeader: false,
          blockKind: 'HR',
          align: 'CENTER',
          inlineSpans: [],
          styledSegments: [],
        });
        paraIdx += 1;
      } else if (parsed.kind === 'IMAGE') {
        checkedFirstTextDedup = true;
        const altLabel = parsed.plainText.length > 0 ? `[插图：${parsed.plainText}]` : '[插图 · 点击查看大图]';
        out.push({
          key: `ch${chapterIndex}_img${paraIdx}_${charCursor}`,
          chapterIndex,
          chapterTitle,
          paragraphIndex: paraIdx,
          startCharOffset: charCursor,
          text: altLabel,
          isChapterHeader: false,
          blockKind: 'IMAGE',
          align: 'CENTER',
          inlineSpans: [],
          styledSegments: [],
          imageRelPath: parsed.image !== null ? parsed.image.relPath : '',
          imageAltText: parsed.image !== null ? parsed.image.altText : parsed.plainText,
        });
        paraIdx += 1;
      } else if (parsed.plainText.length > 0) {
        if (!checkedFirstTextDedup) {
          checkedFirstTextDedup = true;
          if (normalizedTitle.length > 0) {
            if (normalizeScrollTitleForDedup(parsed.plainText) === normalizedTitle) {
              charCursor += rawLine.length + 1;
              continue;
            }
            let nextNonEmptyIdx = i + 1;
            while (nextNonEmptyIdx < lines.length && lines[nextNonEmptyIdx].trim().length === 0) {
              nextNonEmptyIdx += 1;
            }
            if (nextNonEmptyIdx < lines.length) {
              const parsedNext = parseStructuredBlockLine(lines[nextNonEmptyIdx].trim());
              if (
                parsedNext.kind !== 'HR' &&
                parsedNext.kind !== 'IMAGE' &&
                parsedNext.plainText.length > 0 &&
                normalizeScrollTitleForDedup(`${parsed.plainText}${parsedNext.plainText}`) === normalizedTitle
              ) {
                for (let k = i; k <= nextNonEmptyIdx; k++) {
                  charCursor += lines[k].length + 1;
                }
                i = nextNonEmptyIdx;
                continue;
              }
            }
          }
        }
        const applyIndent = parsed.kind === 'BODY' && parsed.align === 'LEFT' && indentPrefix.length > 0;
        const shiftedSpans: InlineTextSpan[] = [];
        const shift = applyIndent ? indentPrefix.length : 0;
        for (let si = 0; si < parsed.inlineSpans.length; si++) {
          const sp = parsed.inlineSpans[si];
          shiftedSpans.push({
            start: sp.start + shift,
            end: sp.end + shift,
            bold: sp.bold,
            italic: sp.italic,
          });
        }
        const finalText = applyIndent ? `${indentPrefix}${parsed.plainText}` : parsed.plainText;
        const styledSegments = shiftedSpans.length > 0
          ? buildStyledTextSegments(finalText, shiftedSpans)
          : [];
        out.push({
          key: `ch${chapterIndex}_p${paraIdx}_${charCursor}`,
          chapterIndex,
          chapterTitle,
          paragraphIndex: paraIdx,
          startCharOffset: charCursor,
          text: finalText,
          isChapterHeader: false,
          blockKind: parsed.kind,
          align: parsed.align,
          inlineSpans: shiftedSpans,
          styledSegments,
        });
        paraIdx += 1;
      }
    }
    charCursor += rawLine.length + 1;
  }
  return out;
}

export function shouldTrustChapterTextProp(
  requestedChapter: number,
  propChapter: number,
  propText: string,
  engineChapter: number | null,
): boolean {
  if (requestedChapter !== propChapter || propText.length === 0) {
    return false;
  }
  return engineChapter === null || engineChapter === requestedChapter;
}

export function findNearestBlockIndexForCharOffset(
  blocks: ScrollParagraphBlock[],
  chapterIndex: number,
  charOffset: number
): number {
  let bestIdx = 0;
  for (let i = 0; i < blocks.length; i++) {
    const b = blocks[i];
    if (b.chapterIndex < chapterIndex) {
      bestIdx = i;
      continue;
    }
    if (b.chapterIndex > chapterIndex) {
      break;
    }
    if (b.startCharOffset <= charOffset) {
      bestIdx = i;
    } else {
      break;
    }
  }
  return bestIdx;
}

@Component
export struct HarmonyScrollListReader {
  engine: TxtReaderEngine | null = null;
  @Prop bookTitle: string = '';
  @Prop @Watch('onChaptersOrLayoutChanged') chapterIndex: number = 0;
  @Prop @Watch('onChaptersOrLayoutChanged') chapterTitle: string = '';
  @Prop @Watch('onChaptersOrLayoutChanged') chapterText: string = '';
  @Prop @Watch('onChaptersOrLayoutChanged') progressLabel: string = '';
  @Prop @Watch('onChaptersOrLayoutChanged') typography: TypographyConfig = createDefaultTypographyConfig(1);
  @Prop @Watch('onChaptersOrLayoutChanged') palette: TxtThemePalette = {
    wireValue: 'sepia',
    label: '护眼',
    bgHex: '#F7F1E3',
    textHex: '#2C261E',
    metaHex: '#8A7D6B',
    dividerHex: '#E0D6C3',
    backHighlightHex: '#F9F5EB',
    backBaseHex: '#EDE4D1',
    isDark: false,
  };
  @Prop initialCharOffset: number = 0;
  @Prop @Watch('onScrollJumpRevisionChanged') scrollJumpRevision: number = 0;
  @Prop extractedDir: string = '';
  hasOverlayOpen: () => boolean = () => false;
  onTapAction: (action: ReaderTapAction) => void = () => {};
  onScrollSyncCharOffset: (chapterIndex: number, charOffset: number) => void = () => {};
  onAreaMeasured: (widthVp: number, heightVp: number) => void = () => {};
  onOpenLightbox: (relPath: string, altText: string) => void = () => {};
  scrollHandle: HarmonyScrollListHandle | null = null;

  private readonly dataSource: BasicDataSource<ScrollParagraphBlock> = new BasicDataSource<ScrollParagraphBlock>();
  private readonly listScroller: Scroller = new Scroller();
  private readonly syncGuard: ScrollProgrammaticSyncGuard = new ScrollProgrammaticSyncGuard();
  private readonly chapterLoadCoord: ScrollChapterLoadCoordinator = new ScrollChapterLoadCoordinator(16);
  private readonly prefetchThrottleCoord: ScrollPrefetchAndThrottleController = new ScrollPrefetchAndThrottleController(8, 250, 5, 900);
  private readonly chapterBlocksCache: Map<number, ScrollParagraphBlock[]> = new Map<number, ScrollParagraphBlock[]>();
  private readonly chapterBlockCounts: Map<number, number> = new Map<number, number>();
  private loadedChapterOrder: number[] = [];
  private cachedIndentEm: number = -1;
  private windowStartCh: number = -1;
  private windowEndCh: number = -1;
  private activeVisibleChapter: number = -1;
  private lastReportedOffset: number = -1;
  private lastVisibleFirstIndex: number = 0;
  private lastVisibleLastIndex: number = 0;
  private lastStyleKey: string = '';
  private resizeDebounceTimerId: number = -1;
  private scrollToTimerId: number = -1;
  private hostWidthVp: number = 0;
  private hostHeightVp: number = 0;
  private lastAnchorChapterProp: number = -1;
  private disposed: boolean = false;
  @State private renderStyleKey: string = '';
  @State private metrics: ScrollTypographyMetrics = computeScrollTypographyMetrics(createDefaultTypographyConfig(1));

  aboutToAppear(): void {
    this.disposed = false;
    this.lastAnchorChapterProp = this.chapterIndex;
    this.lastReportedOffset = Math.max(0, this.initialCharOffset);
    this.renderStyleKey = buildScrollRenderStyleKey(this.typography, this.palette);
    this.lastStyleKey = this.renderStyleKey;
    this.metrics = computeScrollTypographyMetrics(this.typography);
    this.cachedIndentEm = this.typography.firstLineIndentEm;
    this.prefetchThrottleCoord.markSyncedDirectly(this.chapterIndex, this.lastReportedOffset, Date.now());
    this.rebuildWindow(this.chapterIndex, this.initialCharOffset, true);
    this.scrollHandle?.bind((forward: boolean) => {
      if (this.disposed) {
        return;
      }
      const viewportH = this.hostHeightVp > 0 ? this.hostHeightVp : 640;
      const deltaVp = Math.max(200, Math.round(viewportH * 0.85));
      try {
        this.listScroller.scrollBy(0, forward ? deltaVp : -deltaVp);
      } catch {
        // Ignore scroller errors before first attach
      }
    });
  }

  private resolveScrollImageUri(relPath: string | undefined): string {
    const raw = (relPath ?? '').trim();
    if (raw.length === 0) {
      return '';
    }
    const lower = raw.toLowerCase();
    if (lower.startsWith('data:image/') || lower.startsWith('file://')) {
      return raw;
    }
    if (this.extractedDir.length === 0) {
      return '';
    }
    const diskPath = findExtractedFileCaseInsensitive(this.extractedDir, raw);
    return diskPath !== null ? `file://${diskPath}` : '';
  }

  aboutToDisappear(): void {
    this.scrollHandle?.bind(null);
    const flushed = this.prefetchThrottleCoord.flushPendingPosition();
    if (flushed !== null) {
      this.onScrollSyncCharOffset(flushed.chapterIndex, flushed.charOffset);
    } else if (this.activeVisibleChapter >= 0 && this.lastReportedOffset >= 0) {
      this.onScrollSyncCharOffset(this.activeVisibleChapter, this.lastReportedOffset);
    }
    this.disposed = true;
    this.syncGuard.reset();
    this.chapterLoadCoord.reset();
    this.prefetchThrottleCoord.reset();
    this.chapterBlocksCache.clear();
    this.chapterBlockCounts.clear();
    this.loadedChapterOrder = [];
    if (this.resizeDebounceTimerId >= 0) {
      clearTimeout(this.resizeDebounceTimerId);
      this.resizeDebounceTimerId = -1;
    }
    if (this.scrollToTimerId >= 0) {
      clearTimeout(this.scrollToTimerId);
      this.scrollToTimerId = -1;
    }
  }

  private onScrollJumpRevisionChanged(): void {
    this.lastAnchorChapterProp = this.chapterIndex;
    this.lastReportedOffset = Math.max(0, this.initialCharOffset);
    this.renderStyleKey = buildScrollRenderStyleKey(this.typography, this.palette);
    this.lastStyleKey = this.renderStyleKey;
    this.metrics = computeScrollTypographyMetrics(this.typography);
    this.prefetchThrottleCoord.markSyncedDirectly(this.chapterIndex, this.lastReportedOffset, Date.now());
    this.rebuildWindow(this.chapterIndex, Math.max(0, this.initialCharOffset), true);
  }

  private onChaptersOrLayoutChanged(): void {
    const nextStyleKey = buildScrollRenderStyleKey(this.typography, this.palette);
    const styleChanged = nextStyleKey !== this.lastStyleKey;
    if (styleChanged) {
      this.lastStyleKey = nextStyleKey;
      this.renderStyleKey = nextStyleKey;
      this.metrics = computeScrollTypographyMetrics(this.typography);
      if (this.cachedIndentEm !== this.typography.firstLineIndentEm) {
        this.cachedIndentEm = this.typography.firstLineIndentEm;
        this.chapterBlocksCache.clear();
      }
    }

    const withinLoadedWindow =
      this.chapterIndex >= this.windowStartCh &&
      this.chapterIndex <= this.windowEndCh;
    if (!styleChanged && withinLoadedWindow) {
      this.lastAnchorChapterProp = this.chapterIndex;
      return;
    }

    const jumpedToOtherChapter = this.chapterIndex !== this.lastAnchorChapterProp;
    this.lastAnchorChapterProp = this.chapterIndex;
    const targetCh = styleChanged && this.activeVisibleChapter >= 0 && !jumpedToOtherChapter
      ? this.activeVisibleChapter
      : this.chapterIndex;
    const targetOffset = jumpedToOtherChapter
      ? 0
      : (this.lastReportedOffset >= 0 ? this.lastReportedOffset : this.initialCharOffset);
    this.prefetchThrottleCoord.markSyncedDirectly(targetCh, targetOffset, Date.now());
    this.rebuildWindow(targetCh, targetOffset, true);
  }

  private scheduleProgrammaticScrollToIndex(listIdx: number): void {
    if (this.scrollToTimerId >= 0) {
      clearTimeout(this.scrollToTimerId);
      this.scrollToTimerId = -1;
    }
    this.syncGuard.beginProgrammaticScroll(Date.now(), 220);
    this.scrollToTimerId = setTimeout(() => {
      this.scrollToTimerId = -1;
      if (this.disposed) {
        return;
      }
      this.listScroller.scrollToIndex(listIdx, false, ScrollAlign.START);
      this.syncGuard.markProgrammaticScrollDispatched(Date.now(), 96);
    }, 24);
  }

  private resolveChapterTitle(ch: number): string {
    const chapters = this.engine !== null ? this.engine.getState().chapters : [];
    if (ch >= 0 && ch < chapters.length && chapters[ch] !== undefined) {
      return chapters[ch].title;
    }
    return this.chapterTitle;
  }

  private resolveChapterTextSync(ch: number): string | null {
    let chText: string | null = this.chapterLoadCoord.getText(ch);
    if (chText === null) {
      if (this.engine !== null) {
        const cached = this.engine.getCachedChapterText(ch);
        if (cached !== null && cached.length > 0) {
          chText = cached;
          this.chapterLoadCoord.markLoaded(ch, chText);
        }
      }
      if (chText === null) {
        const engineChapter = this.engine !== null ? this.engine.getState().currentChapterIndex : null;
        if (shouldTrustChapterTextProp(ch, this.chapterIndex, this.chapterText, engineChapter)) {
          chText = this.chapterText;
          this.chapterLoadCoord.markLoaded(ch, chText);
        }
      }
    }
    return chText;
  }

  private getOrBuildChapterBlocks(ch: number, chText: string): ScrollParagraphBlock[] {
    if (this.cachedIndentEm !== this.typography.firstLineIndentEm) {
      this.cachedIndentEm = this.typography.firstLineIndentEm;
      this.chapterBlocksCache.clear();
    }
    const cached = this.chapterBlocksCache.get(ch);
    if (cached !== undefined) {
      return cached;
    }
    const built = buildChapterScrollBlocks(
      ch,
      this.resolveChapterTitle(ch),
      chText,
      this.typography.firstLineIndentEm,
    );
    if (this.chapterBlocksCache.size >= 16) {
      const oldest = this.chapterBlocksCache.keys().next();
      if (!oldest.done && oldest.value !== undefined) {
        this.chapterBlocksCache.delete(oldest.value);
      }
    }
    this.chapterBlocksCache.set(ch, built);
    return built;
  }

  private appendLoadedChapterToTail(ch: number, chText: string): boolean {
    if (ch !== this.windowEndCh + 1) {
      return false;
    }
    const nextBlocks = this.getOrBuildChapterBlocks(ch, chText);
    if (nextBlocks.length === 0) {
      return false;
    }
    this.windowEndCh = ch;
    this.loadedChapterOrder.push(ch);
    this.chapterBlockCounts.set(ch, nextBlocks.length);
    this.dataSource.appendItems(nextBlocks);
    return true;
  }

  private fetchChapterAsync(ch: number, appendOnReady: boolean): void {
    if (this.engine === null || !this.chapterLoadCoord.shouldFetch(ch)) {
      return;
    }
    const eng = this.engine;
    this.chapterLoadCoord.markInFlight(ch);
    void eng.loadChapterText(ch).then((loadedText: string | null) => {
      if (this.disposed) {
        return;
      }
      if (loadedText === null || loadedText.length === 0) {
        this.chapterLoadCoord.markEmptyOrFailed(ch);
        return;
      }
      this.chapterLoadCoord.markLoaded(ch, loadedText);
      if (appendOnReady && ch === this.windowEndCh + 1) {
        this.appendLoadedChapterToTail(ch, loadedText);
      } else if (ch === this.activeVisibleChapter && !this.loadedChapterOrder.includes(ch)) {
        const anchorOff = this.lastReportedOffset >= 0 ? this.lastReportedOffset : Math.max(0, this.initialCharOffset);
        this.rebuildWindow(this.activeVisibleChapter, anchorOff, true);
      } else {
        // Pre-warm block array quietly so next scroll crossing is instant
        this.getOrBuildChapterBlocks(ch, loadedText);
      }
    }).catch(() => {
      this.chapterLoadCoord.markEmptyOrFailed(ch);
    });
  }

  private maybePrefetchAdjacent(firstIndex: number, lastIndex: number): void {
    if (this.engine === null) {
      return;
    }
    const totalChapters = this.engine.getState().chapters.length;
    const plan = this.prefetchThrottleCoord.evaluatePrefetch(
      firstIndex,
      lastIndex,
      this.dataSource.totalCount(),
      this.windowStartCh,
      this.windowEndCh,
      totalChapters,
    );
    if (plan.shouldPrefetchNext && plan.nextChapterToPrefetch >= 0) {
      const cached = this.resolveChapterTextSync(plan.nextChapterToPrefetch);
      if (cached !== null && cached.length > 0) {
        this.appendLoadedChapterToTail(plan.nextChapterToPrefetch, cached);
      } else {
        this.fetchChapterAsync(plan.nextChapterToPrefetch, true);
      }
    }
    if (plan.shouldPrefetchPrev && plan.prevChapterToPrefetch >= 0) {
      const cachedPrev = this.resolveChapterTextSync(plan.prevChapterToPrefetch);
      if (cachedPrev !== null && cachedPrev.length > 0) {
        this.getOrBuildChapterBlocks(plan.prevChapterToPrefetch, cachedPrev);
      } else {
        this.fetchChapterAsync(plan.prevChapterToPrefetch, false);
      }
    }
  }

  private applyIdleBoundaryAdjustmentsOnScrollStop(): void {
    if (this.disposed) {
      return;
    }
    // 1. Prepend ready previous chapter only when idle near top
    if (this.lastVisibleFirstIndex <= 4 && this.windowStartCh > 0) {
      const prevCh = this.windowStartCh - 1;
      const prevText = this.resolveChapterTextSync(prevCh);
      if (prevText !== null && prevText.length > 0) {
        const prevBlocks = this.getOrBuildChapterBlocks(prevCh, prevText);
        if (prevBlocks.length > 0) {
          this.windowStartCh = prevCh;
          this.loadedChapterOrder.unshift(prevCh);
          this.chapterBlockCounts.set(prevCh, prevBlocks.length);
          this.syncGuard.beginProgrammaticScroll(Date.now(), 160);
          this.dataSource.prependItems(prevBlocks);
          const adjustedIdx = this.lastVisibleFirstIndex + prevBlocks.length;
          this.lastVisibleFirstIndex = adjustedIdx;
          this.lastVisibleLastIndex += prevBlocks.length;
          this.listScroller.scrollToIndex(adjustedIdx, false, ScrollAlign.START);
          this.syncGuard.markProgrammaticScrollDispatched(Date.now(), 80);
          return;
        }
      }
    }

    // 2. Trim far-away chapters only when idle & exceeding safe window
    const trim = this.prefetchThrottleCoord.evaluateIdleTrim(
      this.loadedChapterOrder,
      this.dataSource.totalCount(),
      this.activeVisibleChapter,
    );
    if (trim.trimDirection === 'HEAD' && trim.chapterIndex >= 0) {
      const cnt = this.chapterBlockCounts.get(trim.chapterIndex) ?? 0;
      if (cnt > 0 && this.lastVisibleFirstIndex >= cnt) {
        this.loadedChapterOrder.shift();
        this.chapterBlockCounts.delete(trim.chapterIndex);
        this.windowStartCh = this.loadedChapterOrder.length > 0 ? this.loadedChapterOrder[0] : trim.chapterIndex + 1;
        this.syncGuard.beginProgrammaticScroll(Date.now(), 160);
        this.dataSource.trimHead(cnt);
        const adjustedIdx = Math.max(0, this.lastVisibleFirstIndex - cnt);
        this.lastVisibleFirstIndex = adjustedIdx;
        this.lastVisibleLastIndex = Math.max(adjustedIdx, this.lastVisibleLastIndex - cnt);
        this.listScroller.scrollToIndex(adjustedIdx, false, ScrollAlign.START);
        this.syncGuard.markProgrammaticScrollDispatched(Date.now(), 80);
      }
    } else if (trim.trimDirection === 'TAIL' && trim.chapterIndex >= 0) {
      const cnt = this.chapterBlockCounts.get(trim.chapterIndex) ?? 0;
      if (cnt > 0 && this.lastVisibleLastIndex < this.dataSource.totalCount() - cnt) {
        this.loadedChapterOrder.pop();
        this.chapterBlockCounts.delete(trim.chapterIndex);
        this.windowEndCh = this.loadedChapterOrder.length > 0
          ? this.loadedChapterOrder[this.loadedChapterOrder.length - 1]
          : trim.chapterIndex - 1;
        this.dataSource.trimTail(cnt);
      }
    }
  }

  private rebuildWindow(centerCh: number, targetOffset: number, scrollToTarget: boolean): void {
    const chapters = this.engine !== null ? this.engine.getState().chapters : [];
    const maxCh = chapters.length > 0 ? chapters.length - 1 : centerCh;
    const minCh = Math.max(0, centerCh - 1);
    const endCh = Math.min(maxCh, centerCh + 1);
    this.activeVisibleChapter = centerCh;

    const blocks: ScrollParagraphBlock[] = [];
    const loadedOrder: number[] = [];
    this.chapterBlockCounts.clear();

    // Only include already-cached minCh (centerCh - 1) if centerCh - 1 is cached so no async head jump occurs on mount
    let startCh = centerCh;
    if (minCh < centerCh) {
      const prevCached = this.resolveChapterTextSync(minCh);
      if (prevCached !== null && prevCached.length > 0) {
        const prevBlocks = this.getOrBuildChapterBlocks(minCh, prevCached);
        for (let j = 0; j < prevBlocks.length; j++) {
          blocks.push(prevBlocks[j]);
        }
        loadedOrder.push(minCh);
        this.chapterBlockCounts.set(minCh, prevBlocks.length);
        startCh = minCh;
      }
    }

    let finalEndCh = centerCh;
    let centerMissing = false;
    const centerText = this.resolveChapterTextSync(centerCh);
    if (centerText !== null && centerText.length > 0) {
      const centerBlocks = this.getOrBuildChapterBlocks(centerCh, centerText);
      for (let j = 0; j < centerBlocks.length; j++) {
        blocks.push(centerBlocks[j]);
      }
      loadedOrder.push(centerCh);
      this.chapterBlockCounts.set(centerCh, centerBlocks.length);
    } else {
      centerMissing = true;
    }

    if (!centerMissing && endCh > centerCh) {
      const nextText = this.resolveChapterTextSync(endCh);
      if (nextText !== null && nextText.length > 0) {
        const nextBlocks = this.getOrBuildChapterBlocks(endCh, nextText);
        for (let j = 0; j < nextBlocks.length; j++) {
          blocks.push(nextBlocks[j]);
        }
        loadedOrder.push(endCh);
        this.chapterBlockCounts.set(endCh, nextBlocks.length);
        finalEndCh = endCh;
      }
    }

    this.loadedChapterOrder = loadedOrder;
    this.windowStartCh = loadedOrder.length > 0 ? startCh : centerCh;
    this.windowEndCh = loadedOrder.length > 0 ? finalEndCh : centerCh;
    this.dataSource.reload(blocks);

    if (scrollToTarget && blocks.length > 0) {
      const targetIdx = findNearestBlockIndexForCharOffset(blocks, centerCh, targetOffset);
      this.scheduleProgrammaticScrollToIndex(targetIdx);
    }

    if (centerMissing) {
      this.fetchChapterAsync(centerCh, false);
    } else if (endCh > finalEndCh) {
      this.fetchChapterAsync(endCh, true);
    }
  }

  private getChromeLayout(): ScrollChromeLayoutSpec {
    return computeScrollChromeLayout(
      this.typography.safeTopVp ?? 0,
      this.typography.safeBottomVp ?? 0,
      this.typography.paddingVerticalVp
    );
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      List({ scroller: this.listScroller }) {
        LazyForEach(
          this.dataSource,
          (block: ScrollParagraphBlock) => {
            ListItem() {
              if (block.blockKind === 'HR') {
                Row() {
                  Row()
                    .width('44%')
                    .height(1)
                    .backgroundColor(this.palette.dividerHex)
                    .opacity(0.65)
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({
                  top: this.metrics.hrPadY,
                  bottom: this.metrics.hrPadY,
                })
              } else if (block.isChapterHeader || block.blockKind === 'H1' || block.blockKind === 'H2' || block.blockKind === 'H3') {
                Text(block.text)
                  .width('100%')
                  .fontSize(block.blockKind === 'H1' ? this.metrics.h1FontSize : (block.blockKind === 'H2' ? this.metrics.h2FontSize : this.metrics.h3FontSize))
                  .fontWeight(block.blockKind === 'H3' ? FontWeight.Medium : FontWeight.Bold)
                  .fontFamily(this.metrics.fontFamilyCss)
                  .fontColor(this.palette.textHex)
                  .textAlign(block.align === 'CENTER' ? TextAlign.Center : (block.align === 'RIGHT' ? TextAlign.End : TextAlign.Start))
                  .padding({
                    left: this.metrics.padH,
                    right: this.metrics.padH,
                    top: block.blockKind === 'H1' ? 16 : 12,
                    bottom: block.blockKind === 'H1' ? this.metrics.h1BottomPad : this.metrics.h2BottomPad,
                  })
              } else if (block.blockKind === 'BLOCKQUOTE') {
                Row({ space: 10 }) {
                  Column()
                    .width(2.5)
                    .borderRadius(1.5)
                    .backgroundColor(this.palette.metaHex)
                    .opacity(0.55)
                    .alignSelf(ItemAlign.Stretch)
                  if (block.styledSegments.length > 0) {
                    Text() {
                      ForEach(
                        block.styledSegments,
                        (seg: StyledTextSegment) => {
                          Span(seg.text)
                            .fontWeight(seg.bold ? FontWeight.Bold : FontWeight.Normal)
                            .fontStyle(seg.italic ? FontStyle.Italic : FontStyle.Normal)
                        }
                      )
                    }
                    .layoutWeight(1)
                    .fontSize(this.metrics.bodyFontSize)
                    .lineHeight(this.metrics.bodyLineHeight)
                    .fontFamily(this.metrics.fontFamilyCss)
                    .fontColor(this.palette.textHex)
                  } else {
                    Text(block.text)
                      .layoutWeight(1)
                      .fontSize(this.metrics.bodyFontSize)
                      .lineHeight(this.metrics.bodyLineHeight)
                      .fontFamily(this.metrics.fontFamilyCss)
                      .fontColor(this.palette.textHex)
                  }
                }
                .width('100%')
                .padding({
                  left: this.metrics.blockquoteLeftPad,
                  right: this.metrics.padH,
                  top: 2,
                  bottom: this.metrics.paraSpacing,
                })
              } else if (block.blockKind === 'IMAGE') {
                if (this.resolveScrollImageUri(block.imageRelPath).length > 0) {
                  Column({ space: 4 }) {
                    Image(this.resolveScrollImageUri(block.imageRelPath))
                      .width('100%')
                      .constraintSize({ minHeight: 80, maxHeight: 380 })
                      .objectFit(ImageFit.Contain)
                      .borderRadius(8)
                    if ((block.imageAltText ?? '').trim().length > 0) {
                      Text(block.imageAltText ?? '')
                        .fontSize(11)
                        .fontColor(this.palette.metaHex)
                        .textAlign(TextAlign.Center)
                        .maxLines(2)
                    }
                  }
                  .width('100%')
                  .padding({
                    left: this.metrics.padH,
                    right: this.metrics.padH,
                    top: 6,
                    bottom: this.metrics.paraSpacing,
                  })
                  .onClick(() => {
                    const rel = block.imageRelPath ?? '';
                    if (rel.length > 0) {
                      this.onOpenLightbox(rel, block.imageAltText ?? '');
                    }
                  })
                } else {
                  Column({ space: 4 }) {
                    Text(block.text)
                      .fontSize(this.metrics.imageFontSize)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.textHex)
                      .textAlign(TextAlign.Center)
                    Text('轻点查看高清大图')
                      .fontSize(11)
                      .fontColor(this.palette.metaHex)
                      .textAlign(TextAlign.Center)
                  }
                  .width('100%')
                  .padding({
                    left: this.metrics.padH,
                    right: this.metrics.padH,
                    top: 12,
                    bottom: 12,
                  })
                  .margin({ bottom: this.metrics.paraSpacing })
                  .backgroundColor(this.palette.dividerHex)
                  .borderRadius(8)
                  .onClick(() => {
                    const rel = block.imageRelPath ?? '';
                    if (rel.length > 0) {
                      this.onOpenLightbox(rel, block.imageAltText ?? '');
                    }
                  })
                }
              } else if (block.blockKind === 'CAPTION') {
                Text(block.text)
                  .width('100%')
                  .fontSize(this.metrics.captionFontSize)
                  .lineHeight(this.metrics.captionLineHeight)
                  .fontFamily(this.metrics.fontFamilyCss)
                  .fontColor(this.palette.metaHex)
                  .textAlign(TextAlign.Center)
                  .padding({
                    left: this.metrics.padH,
                    right: this.metrics.padH,
                    bottom: this.metrics.paraSpacing,
                  })
              } else if (block.styledSegments.length > 0) {
                Text() {
                  ForEach(
                    block.styledSegments,
                    (seg: StyledTextSegment) => {
                      Span(seg.text)
                        .fontWeight(seg.bold ? FontWeight.Bold : FontWeight.Normal)
                        .fontStyle(seg.italic ? FontStyle.Italic : FontStyle.Normal)
                    }
                  )
                }
                .width('100%')
                .fontSize(this.metrics.bodyFontSize)
                .lineHeight(this.metrics.bodyLineHeight)
                .fontFamily(this.metrics.fontFamilyCss)
                .fontColor(this.palette.textHex)
                .textAlign(block.align === 'CENTER' ? TextAlign.Center : (block.align === 'RIGHT' ? TextAlign.End : TextAlign.Start))
                .padding({
                  left: this.metrics.padH,
                  right: this.metrics.padH,
                  bottom: this.metrics.paraSpacing,
                })
              } else {
                Text(block.text)
                  .width('100%')
                  .fontSize(this.metrics.bodyFontSize)
                  .lineHeight(this.metrics.bodyLineHeight)
                  .fontFamily(this.metrics.fontFamilyCss)
                  .fontColor(this.palette.textHex)
                  .textAlign(block.align === 'CENTER' ? TextAlign.Center : (block.align === 'RIGHT' ? TextAlign.End : TextAlign.Start))
                  .padding({
                    left: this.metrics.padH,
                    right: this.metrics.padH,
                    bottom: this.metrics.paraSpacing,
                  })
              }
            }
          },
          (block: ScrollParagraphBlock) => buildScrollItemKey(block, this.renderStyleKey)
        )
      }
      .width('100%')
      .height('100%')
      .cachedCount(8)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .friction(0.6)
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onScrollIndex((firstIndex: number, lastIndex: number) => {
        this.lastVisibleFirstIndex = firstIndex;
        this.lastVisibleLastIndex = lastIndex;
        this.maybePrefetchAdjacent(firstIndex, lastIndex);

        const nowMs = Date.now();
        if (this.syncGuard.shouldSuppressCallback(nowMs)) {
          return;
        }
        const total = this.dataSource.totalCount();
        if (total <= 0) {
          return;
        }
        const blockIdx = Math.max(0, Math.min(total - 1, firstIndex));
        const block = this.dataSource.getData(blockIdx);
        const tailIdx = Math.max(0, Math.min(total - 1, lastIndex));
        const tailBlock = this.dataSource.getData(tailIdx);
        const totalChapters = this.engine !== null ? this.engine.getState().chapters.length : 0;
        const reachedBookEnd =
          totalChapters > 0 &&
          lastIndex >= total - 1 &&
          tailBlock.chapterIndex >= totalChapters - 1;
        const reportChapter = reachedBookEnd ? tailBlock.chapterIndex : block.chapterIndex;
        const reportOffset = reachedBookEnd
          ? (tailBlock.startCharOffset + Math.max(1, tailBlock.text.length) + 1)
          : block.startCharOffset;
        this.lastReportedOffset = reportOffset;
        this.activeVisibleChapter = reportChapter;
        const decision = this.prefetchThrottleCoord.recordScrollPosition(
          reportChapter,
          reportOffset,
          nowMs,
        );
        if (decision.shouldEmit || reachedBookEnd) {
          this.onScrollSyncCharOffset(reportChapter, reportOffset);
        }
      })
      .onScrollStop(() => {
        const flushed = this.prefetchThrottleCoord.flushPendingPosition();
        if (flushed !== null) {
          this.onScrollSyncCharOffset(flushed.chapterIndex, flushed.charOffset);
        }
        this.applyIdleBoundaryAdjustmentsOnScrollStop();
      })
      .onClick(() => {
        if (this.hasOverlayOpen()) {
          this.onTapAction('DISMISS_OVERLAY');
        } else {
          this.onTapAction('TOGGLE_HUD');
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bgHex)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w = Number(newArea.width);
      const h = Number(newArea.height);
      if (w > 0 && h > 0 && (Math.abs(w - this.hostWidthVp) > 1 || Math.abs(h - this.hostHeightVp) > 1)) {
        const isFirst = this.hostWidthVp <= 0 || this.hostHeightVp <= 0;
        this.hostWidthVp = w;
        this.hostHeightVp = h;
        if (this.resizeDebounceTimerId >= 0) {
          clearTimeout(this.resizeDebounceTimerId);
          this.resizeDebounceTimerId = -1;
        }
        if (isFirst) {
          this.onAreaMeasured(w, h);
        } else {
          this.resizeDebounceTimerId = setTimeout(() => {
            this.resizeDebounceTimerId = -1;
            if (!this.disposed) {
              this.onAreaMeasured(w, h);
            }
          }, 120);
        }
      }
    })
  }
}
