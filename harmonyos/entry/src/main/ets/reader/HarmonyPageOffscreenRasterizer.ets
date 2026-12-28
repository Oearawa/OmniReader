import { systemDateTime } from '@kit.BasicServicesKit';
import { common2D, drawing, text } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';
import { HighlightNoteRecord } from 'core_model';
import { PageSpreadSnapshot, RenderedPage, RichTextAlign, TypographyConfig, resolvePagedColumnMetrics } from 'engine_reader';
import {
  BOOK_SPINE_GUTTER_WIDTH_VP,
  DualColumnAnnotationContext,
  DualColumnRenderBlock,
  DualColumnTextSpan,
  buildDualColumnBlocks,
  computeCenterSpinePeakAlpha,
} from './DualColumnSpreadModel';
import { EpubIllustrationPixelMapCache } from './EpubIllustrationLightbox';
import {
  FiveSlotSpreadLru,
  computeRasterFooterTitleMaxWidthPx,
  shouldUseTextBlobFastPath,
} from './HarmonyPagedFsm';
import { OmniAuditBridge } from './OmniAuditBridge';
import { TxtThemePalette, isPaletteDark } from './TxtPageTurnRenderer';

export interface RasterizedPageBuffer {
  readonly key: string;
  readonly pixelMap: image.PixelMap;
  readonly widthPx: number;
  readonly heightPx: number;
  readonly renderSeq: number;
}

export interface PageRasterRequest {
  readonly spread: PageSpreadSnapshot;
  readonly widthPx: number;
  readonly heightPx: number;
  readonly widthVp: number;
  readonly heightVp: number;
  readonly typography: TypographyConfig;
  readonly palette: TxtThemePalette;
  readonly themeSignature: string;
  readonly typographySignature: string;
  readonly layoutSignature: string;
  readonly highlightNotes: HighlightNoteRecord[];
  readonly annotationRevision: number;
  readonly searchPulseChapter: number;
  readonly searchPulseStart: number;
  readonly searchPulseEnd: number;
  readonly ttsHighlightChapter: number;
  readonly ttsHighlightStart: number;
  readonly ttsHighlightEnd: number;
  readonly illustrationCache: EpubIllustrationPixelMapCache | null;
  readonly illustrationRevision: number;
}

function hexToCommon2DColor(hex: string, alphaOverride?: number): common2D.Color {
  const clean = hex.trim().replace(/^#/, '');
  let a = 255;
  let rgbHex = clean;
  if (clean.length === 8) {
    const parsedA = Number.parseInt(clean.substring(0, 2), 16);
    a = Number.isNaN(parsedA) ? 255 : parsedA;
    rgbHex = clean.substring(2, 8);
  } else if (clean.length === 3) {
    rgbHex = `${clean[0]}${clean[0]}${clean[1]}${clean[1]}${clean[2]}${clean[2]}`;
  }
  const parsed = rgbHex.length === 6 ? Number.parseInt(rgbHex, 16) : 0x1F1F1F;
  const safeRgb = Number.isNaN(parsed) ? 0x1F1F1F : (parsed & 0xFFFFFF);
  const safeA = alphaOverride !== undefined
    ? Math.max(0, Math.min(255, Math.round(alphaOverride)))
    : Math.max(0, Math.min(255, Math.round(a)));
  return {
    alpha: safeA,
    red: (safeRgb >> 16) & 0xFF,
    green: (safeRgb >> 8) & 0xFF,
    blue: safeRgb & 0xFF,
  };
}

function common2DToArgbInt(c: common2D.Color): number {
  return (
    ((Math.max(0, Math.min(255, Math.round(c.alpha))) & 0xFF) << 24) |
    ((Math.max(0, Math.min(255, Math.round(c.red))) & 0xFF) << 16) |
    ((Math.max(0, Math.min(255, Math.round(c.green))) & 0xFF) << 8) |
    (Math.max(0, Math.min(255, Math.round(c.blue))) & 0xFF)
  ) >>> 0;
}

function argbBytes(alphaByte: number, r: number, g: number, b: number): number {
  const a = Math.max(0, Math.min(255, Math.round(alphaByte)));
  return (((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)) >>> 0;
}

function resolveTextAlignEnum(align: RichTextAlign, isBodyRun: boolean): text.TextAlign {
  if (align === 'CENTER') {
    return text.TextAlign.CENTER;
  }
  if (align === 'RIGHT') {
    return text.TextAlign.RIGHT;
  }
  return isBodyRun ? text.TextAlign.JUSTIFY : text.TextAlign.LEFT;
}

function resolveFontFamilies(fontFamilyCss: string | undefined): string[] {
  if (fontFamilyCss === undefined || fontFamilyCss.trim().length === 0) {
    return [];
  }
  const primary = fontFamilyCss.split(',')[0].trim().replace(/^['"]|['"]$/g, '');
  if (primary.length === 0 || primary === 'sans-serif') {
    return [];
  }
  return [primary];
}

function buildHighlightSignature(notes: HighlightNoteRecord[], chapterIndex: number): string {
  let sig = '';
  for (let i = 0; i < notes.length; i++) {
    const n = notes[i];
    if (!n.deleted && n.chapterIndex === chapterIndex) {
      sig += `${n.startCharOffset}-${n.endCharOffset}:${n.color};`;
    }
  }
  return sig;
}

export function buildDeterministicPageKey(req: PageRasterRequest): string {
  const sp = req.spread;
  const col = req.typography.columnCount === 2 ? 2 : 1;
  const hlSig = buildHighlightSignature(req.highlightNotes, sp.chapterIndex);
  const slotPart = sp.slotKey !== undefined ? sp.slotKey : `${sp.chapterIndex}:${sp.startPageIndex}`;
  return `${sp.chapterIndex}:${sp.startPageIndex}:${slotPart}|c${col}|m${req.typography.paddingHorizontalVp}:${req.typography.columnGutterVp}|${req.widthPx}x${req.heightPx}|${req.themeSignature}|${req.typographySignature}|${req.layoutSignature}|a${req.annotationRevision}:${hlSig}|s${req.searchPulseChapter}:${req.searchPulseStart}:${req.searchPulseEnd}|t${req.ttsHighlightChapter}:${req.ttsHighlightStart}:${req.ttsHighlightEnd}|i${req.illustrationRevision}`;
}

const SPINE_GRAD_POSITIONS: number[] = [0.0, 0.28, 0.48, 0.70, 1.0];
const MAX_RASTER_SLOTS: number = 5;
const MAX_RECYCLED_BUFFERS: number = 3;

export interface RasterizerStats {
  readonly cacheHits: number;
  readonly cacheMisses: number;
  readonly dmaAllocCount: number;
  readonly heapAllocCount: number;
  readonly reuseCount: number;
  readonly evictionCount: number;
  readonly generation: number;
  readonly cacheSize: number;
  readonly recycledSize: number;
}

interface CachedFontEntry {
  readonly font: drawing.Font;
  readonly metrics: drawing.FontMetrics;
  readonly charAdvanceCache: Map<number, number>;
  readonly cjkAdvancePx: number;
}

/**
 * Pure-data, synchronous, deterministic HarmonyOS page rasterizer backed by `@kit.ArkGraphics2D`:
 * - **5-slot LRU `PixelMap` cache** (`prev2 / prev / curr / next / next2`) with DMA-backed buffer recycling
 * - **`drawing.TextBlob` fast path** for pure body lines (bypasses `text.ParagraphBuilder` / HarfBuzz relayout)
 * - Automatic fallback to `text.ParagraphBuilder` for rich spans, headings, quotes, captions, highlights & ellipsis
 */
export class HarmonyPageOffscreenRasterizer {
  private prevBuf: RasterizedPageBuffer | null = null;
  private currBuf: RasterizedPageBuffer | null = null;
  private nextBuf: RasterizedPageBuffer | null = null;
  private readonly lruOrder: FiveSlotSpreadLru = new FiveSlotSpreadLru(MAX_RASTER_SLOTS);
  private readonly cacheByKey: Map<string, RasterizedPageBuffer> = new Map<string, RasterizedPageBuffer>();
  private readonly recycledBuffers: RasterizedPageBuffer[] = [];
  private readonly fontCache: Map<string, CachedFontEntry> = new Map<string, CachedFontEntry>();
  private statCacheHits: number = 0;
  private statCacheMisses: number = 0;
  private statDmaAllocCount: number = 0;
  private statHeapAllocCount: number = 0;
  private statReuseCount: number = 0;
  private statEvictionCount: number = 0;
  private generation: number = 0;
  private renderSeqCounter: number = 0;
  private avoidReusePixelMap: image.PixelMap | null = null;

  private readonly fillBrush: drawing.Brush = new drawing.Brush();
  private readonly textBrush: drawing.Brush = new drawing.Brush();
  private readonly linearSampling: drawing.SamplingOptions = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);

  constructor() {
    this.fillBrush.setAntiAlias(true);
    this.fillBrush.setAlpha(255);
    this.textBrush.setAntiAlias(true);
    this.textBrush.setAlpha(255);
  }

  getCached(key: string): RasterizedPageBuffer | null {
    if (key.length === 0) {
      return null;
    }
    const found = this.cacheByKey.get(key);
    if (found !== undefined) {
      this.lruOrder.touch(key);
      return found;
    }
    return null;
  }

  hasCached(key: string): boolean {
    return key.length > 0 && this.cacheByKey.has(key);
  }

  getCacheSize(): number {
    return this.cacheByKey.size;
  }

  getStats(): RasterizerStats {
    return {
      cacheHits: this.statCacheHits,
      cacheMisses: this.statCacheMisses,
      dmaAllocCount: this.statDmaAllocCount,
      heapAllocCount: this.statHeapAllocCount,
      reuseCount: this.statReuseCount,
      evictionCount: this.statEvictionCount,
      generation: this.generation,
      cacheSize: this.cacheByKey.size,
      recycledSize: this.recycledBuffers.length,
    };
  }

  resetStats(): void {
    this.statCacheHits = 0;
    this.statCacheMisses = 0;
    this.statDmaAllocCount = 0;
    this.statHeapAllocCount = 0;
    this.statReuseCount = 0;
    this.statEvictionCount = 0;
  }

  /**
   * Returns the exact `1.0x` PixelMap for `req` into the requested slot (`prev | curr | next`).
   * Hits across any of the 5 LRU slots (`prev2/prev/curr/next/next2`) return in O(1) with zero text layout.
   */
  getOrRender(slot: 'prev' | 'curr' | 'next', req: PageRasterRequest): RasterizedPageBuffer | null {
    if (req.widthPx <= 0 || req.heightPx <= 0 || req.widthVp <= 0 || req.heightVp <= 0) {
      return null;
    }
    const key = buildDeterministicPageKey(req);
    const existingHit = this.getCached(key);
    if (existingHit !== null) {
      this.statCacheHits++;
      this.assignSlot(slot, existingHit);
      return existingHit;
    }
    this.statCacheMisses++;
    const telOn = OmniAuditBridge.telemetry.isActive();
    let tStartNs = 0;
    if (telOn) {
      try {
        tStartNs = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true);
      } catch {
        tStartNs = Date.now() * 1000000;
      }
    }
    const rendered = this.renderSpreadSync(key, req);
    if (telOn) {
      let tEndNs = 0;
      try {
        tEndNs = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true);
      } catch {
        tEndNs = Date.now() * 1000000;
      }
      OmniAuditBridge.telemetry.recordRasterCost((tEndNs - tStartNs) / 1000000);
    }
    if (rendered === null) {
      return null;
    }
    this.insertIntoLru(rendered);
    this.assignSlot(slot, rendered);
    return rendered;
  }

  /**
   * Prewarms a lookahead spread (`next2` / `prev2`) into the 5-slot LRU without altering active
   * `prev / curr / next` slot references, preventing cold DMA PixelMap allocation on rapid 2nd turns.
   */
  prewarmSpread(req: PageRasterRequest): RasterizedPageBuffer | null {
    if (req.widthPx <= 0 || req.heightPx <= 0 || req.widthVp <= 0 || req.heightVp <= 0) {
      return null;
    }
    const key = buildDeterministicPageKey(req);
    const existing = this.cacheByKey.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const rendered = this.renderSpreadSync(key, req);
    if (rendered === null) {
      return null;
    }
    this.insertIntoLru(rendered);
    return rendered;
  }

  /**
   * Rotates active slot references after a committed page turn while retaining up to 5 LRU spreads
   * (`prev2 / prev / curr / next / next2`) so rapid reversals hit cache in O(1).
   */
  rotateForStep(forward: boolean): void {
    const oldCurr = this.currBuf;
    const oldNext = this.nextBuf;
    const oldPrev = this.prevBuf;
    if (forward) {
      this.prevBuf = oldCurr;
      this.currBuf = oldNext;
      this.nextBuf = null;
    } else {
      this.nextBuf = oldCurr;
      this.currBuf = oldPrev;
      this.prevBuf = null;
    }
  }

  releaseAll(): void {
    this.generation++;
    this.avoidReusePixelMap = null;
    const seen: RasterizedPageBuffer[] = [];
    this.cacheByKey.forEach((buf: RasterizedPageBuffer): void => {
      this.collectUnique(buf, seen);
    });
    this.cacheByKey.clear();
    this.lruOrder.clear();
    this.collectUnique(this.prevBuf, seen);
    this.collectUnique(this.currBuf, seen);
    this.collectUnique(this.nextBuf, seen);
    this.prevBuf = null;
    this.currBuf = null;
    this.nextBuf = null;
    for (let i = 0; i < this.recycledBuffers.length; i++) {
      this.collectUnique(this.recycledBuffers[i], seen);
    }
    this.recycledBuffers.length = 0;
    for (let i = 0; i < seen.length; i++) {
      this.safeReleasePixelMap(seen[i].pixelMap);
    }
  }

  /**
   * Clears cached page content (e.g. theme/typography/annotation change at the same viewport size)
   * while retaining up to `MAX_RECYCLED_BUFFERS` allocated PixelMaps for ping-pong reuse.
   * Marks `activeDisplayPm` so the immediate next render NEVER overwrites the live DMA buffer
   * currently being scanned out by the Rosen GPU compositor.
   */
  invalidateContentKeepBuffers(activeDisplayPm: image.PixelMap | null = null): void {
    this.generation++;
    this.avoidReusePixelMap = activeDisplayPm;
    const seen: RasterizedPageBuffer[] = [];
    this.cacheByKey.forEach((buf: RasterizedPageBuffer): void => {
      this.collectUnique(buf, seen);
    });
    this.cacheByKey.clear();
    this.lruOrder.clear();
    this.collectUnique(this.prevBuf, seen);
    this.collectUnique(this.currBuf, seen);
    this.collectUnique(this.nextBuf, seen);
    this.prevBuf = null;
    this.currBuf = null;
    this.nextBuf = null;
    for (let i = 0; i < seen.length; i++) {
      const candidate = seen[i];
      let alreadyRecycled = false;
      for (let j = 0; j < this.recycledBuffers.length; j++) {
        if (this.recycledBuffers[j] === candidate) {
          alreadyRecycled = true;
          break;
        }
      }
      if (alreadyRecycled) {
        continue;
      }
      if (this.recycledBuffers.length < MAX_RECYCLED_BUFFERS) {
        this.recycledBuffers.push(candidate);
      } else {
        this.safeReleasePixelMap(candidate.pixelMap);
      }
    }
  }

  private getPinnedKeys(): string[] {
    const pinned: string[] = [];
    if (this.currBuf !== null) {
      pinned.push(this.currBuf.key);
    }
    if (this.prevBuf !== null) {
      pinned.push(this.prevBuf.key);
    }
    if (this.nextBuf !== null) {
      pinned.push(this.nextBuf.key);
    }
    return pinned;
  }

  private insertIntoLru(buf: RasterizedPageBuffer): void {
    this.cacheByKey.set(buf.key, buf);
    const evictedKeys = this.lruOrder.put(buf.key, this.getPinnedKeys());
    for (let i = 0; i < evictedKeys.length; i++) {
      const k = evictedKeys[i];
      const evictedBuf = this.cacheByKey.get(k);
      if (evictedBuf !== undefined) {
        this.statEvictionCount++;
        this.cacheByKey.delete(k);
        this.releaseIfUnretained(evictedBuf);
      }
    }
  }

  private getOrCreateFont(fontSizePx: number): CachedFontEntry {
    const key = `${Math.round(fontSizePx * 10)}`;
    const cached = this.fontCache.get(key);
    if (cached !== undefined) {
      return cached;
    }
    const safeFontSizePx = Math.max(1, fontSizePx);
    const font = new drawing.Font();
    font.setSize(safeFontSizePx);
    let cjkAdv = safeFontSizePx;
    try {
      const measured = font.measureSingleCharacter('中');
      if (measured > 0) {
        cjkAdv = measured;
      }
    } catch {
      cjkAdv = safeFontSizePx;
    }
    const entry: CachedFontEntry = {
      font,
      metrics: font.getMetrics(),
      charAdvanceCache: new Map<number, number>(),
      cjkAdvancePx: cjkAdv,
    };
    if (this.fontCache.size > 16) {
      this.fontCache.clear();
    }
    this.fontCache.set(key, entry);
    return entry;
  }

  private hasChapterHighlights(req: PageRasterRequest): boolean {
    const ch = req.spread.chapterIndex;
    if (req.searchPulseChapter === ch && req.searchPulseEnd > req.searchPulseStart) {
      return true;
    }
    if (req.ttsHighlightChapter === ch && req.ttsHighlightEnd > req.ttsHighlightStart) {
      return true;
    }
    for (let i = 0; i < req.highlightNotes.length; i++) {
      const n = req.highlightNotes[i];
      if (!n.deleted && n.chapterIndex === ch && n.endCharOffset > n.startCharOffset) {
        return true;
      }
    }
    return false;
  }

  private tryDrawColumnViaTextBlob(
    canvas: drawing.Canvas,
    fontCollection: text.FontCollection,
    page: RenderedPage,
    colLeftPx: number,
    colTopPx: number,
    colWidthPx: number,
    colHeightPx: number,
    dpr: number,
    dprY: number,
    typo: TypographyConfig,
    textColor: common2D.Color,
    metaColor: common2D.Color,
    fontFamilies: string[],
    hasCustomFont: boolean,
    hasHighlights: boolean,
  ): boolean {
    const hasImages = page.images !== undefined && page.images.length > 0;
    if (hasCustomFont || hasHighlights || hasImages) {
      return false;
    }
    // Check eligibility: allow plain BODY/PARAGRAPH lines via TextBlob and plain H1/H2/H3/HR lines inline,
    // while cleanly falling back to `drawColumnBlocks` for quotes, captions, or inline rich spans.
    for (let i = 0; i < page.lines.length; i++) {
      const ln = page.lines[i];
      const hasInline = ln.inlineSpans !== undefined && ln.inlineSpans.length > 0;
      if (hasInline || ln.isMetaColor === true) {
        return false;
      }
      const kind = (ln.blockKind ?? 'BODY').trim().toUpperCase();
      if (kind === 'HR') {
        continue;
      }
      if (kind === 'H1' || kind === 'H2' || kind === 'H3') {
        continue;
      }
      if (!shouldUseTextBlobFastPath({
        blockKind: kind,
        hasInlineSpans: hasInline,
        isBold: ln.isBold === true,
        isMetaColor: false,
        hasCustomFont,
        hasHighlights,
        hasEllipsis: false,
        hasImages,
        fontScale: ln.fontScale ?? 1,
        align: ln.align ?? 'JUSTIFY',
      })) {
        return false;
      }
    }
    try {
      const fontSizePx = Math.max(1, typo.fontSizeVp * dpr);
      const cached = this.getOrCreateFont(fontSizePx);
      const font = cached.font;
      const advCache = cached.charAdvanceCache;
      const descent = cached.metrics.descent;
      const baseLineStepPx = Math.max(1, typo.fontSizeVp * 1.25 * typo.lineSpacingMultiplier) * dprY;
      this.textBrush.setShaderEffect(null);
      this.textBrush.setColor(common2DToArgbInt(textColor));
      this.textBrush.setAlpha(255);
      canvas.save();
      canvas.clipRect(
        {
          left: colLeftPx,
          top: colTopPx,
          right: colLeftPx + colWidthPx,
          bottom: colTopPx + colHeightPx,
        },
        drawing.ClipOp.INTERSECT,
        false,
      );
      canvas.attachBrush(this.textBrush);
      const baseLsPx = typo.letterSpacingVp * dpr;
      for (let i = 0; i < page.lines.length; i++) {
        const ln = page.lines[i];
        const kind = (ln.blockKind ?? 'BODY').trim().toUpperCase();
        if (kind === 'HR') {
          canvas.detachBrush();
          const ruleW = colWidthPx * 0.44;
          const ruleLeft = colLeftPx + (colWidthPx - ruleW) * 0.5;
          const ruleH = Math.max(1, dpr);
          const ruleY = colTopPx + ln.y * dprY - ruleH * 0.5;
          this.fillBrush.setShaderEffect(null);
          this.fillBrush.setColor(common2DToArgbInt({
            alpha: Math.round(metaColor.alpha * 0.45),
            red: metaColor.red,
            green: metaColor.green,
            blue: metaColor.blue,
          }));
          canvas.attachBrush(this.fillBrush);
          canvas.drawRect(ruleLeft, ruleY, ruleLeft + ruleW, ruleY + ruleH);
          canvas.detachBrush();
          canvas.attachBrush(this.textBrush);
          continue;
        }
        if (ln.text.length === 0) {
          continue;
        }
        if (kind === 'H1' || kind === 'H2' || kind === 'H3') {
          canvas.detachBrush();
          const hScale = ln.fontScale ?? (kind === 'H1' ? 1.35 : (kind === 'H2' ? 1.2 : 1.1));
          const hFontPx = Math.max(1, typo.fontSizeVp * hScale * dpr);
          const hStyle: text.TextStyle = {
            color: textColor,
            fontSize: hFontPx,
            fontWeight: ln.isBold === false ? text.FontWeight.W400 : text.FontWeight.W700,
            fontStyle: text.FontStyle.NORMAL,
            fontFamilies,
            letterSpacing: baseLsPx,
          };
          const hpStyle: text.ParagraphStyle = {
            textStyle: hStyle,
            align: text.TextAlign.LEFT,
            maxLines: 1,
          };
          const hb = new text.ParagraphBuilder(hpStyle, fontCollection);
          hb.addText(ln.text);
          const hp = hb.build();
          const availW = Math.max(1, colWidthPx - ln.x * dpr);
          hp.layoutSync(availW);
          const hpH = hp.getHeight();
          const hTopY = colTopPx + ln.y * dprY - Math.min(hpH, baseLineStepPx * hScale) * 0.88;
          hp.paint(canvas, colLeftPx + ln.x * dpr, hTopY);
          canvas.attachBrush(this.textBrush);
          continue;
        }
        const xPx = colLeftPx + ln.x * dpr;
        const baselineY = colTopPx + ln.y * dprY - descent * 0.35;
        const extraLsPx = (ln.extraLetterSpacingVp ?? 0) * dpr + baseLsPx;
        if (Math.abs(extraLsPx) > 0.15 && ln.text.length > 1) {
          const points: common2D.Point[] = [];
          let cx = xPx;
          const cjkAdv = cached.cjkAdvancePx;
          for (let c = 0; c < ln.text.length; c++) {
            points.push({ x: cx, y: baselineY });
            const code = ln.text.charCodeAt(c);
            let adv: number | undefined;
            if (code >= 0x4E00 && code <= 0x9FFF) {
              adv = cjkAdv;
            } else {
              adv = advCache.get(code);
              if (adv === undefined) {
                const ch = ln.text.charAt(c);
                adv = font.measureSingleCharacter(ch);
                if (advCache.size < 2048) {
                  advCache.set(code, adv);
                }
              }
            }
            cx += (adv > 0 ? adv : fontSizePx) + extraLsPx;
          }
          const blob = drawing.TextBlob.makeFromPosText(ln.text, points.length, points, font);
          canvas.drawTextBlob(blob, 0, 0);
        } else {
          const blob = drawing.TextBlob.makeFromString(ln.text, font, drawing.TextEncoding.TEXT_ENCODING_UTF8);
          canvas.drawTextBlob(blob, xPx, baselineY);
        }
      }
      canvas.detachBrush();
      canvas.restore();
      return true;
    } catch {
      try {
        canvas.detachBrush();
        canvas.restore();
      } catch {
        // Ignore cleanup failure
      }
      return false;
    }
  }

  private acquireReusablePixelMap(wPx: number, hPx: number): image.PixelMap | null {
    const avoidPm = this.avoidReusePixelMap;
    this.avoidReusePixelMap = null;
    for (let i = this.recycledBuffers.length - 1; i >= 0; i--) {
      const item = this.recycledBuffers[i];
      if (item.widthPx === wPx && item.heightPx === hPx) {
        if (avoidPm !== null && item.pixelMap === avoidPm) {
          continue;
        }
        this.recycledBuffers.splice(i, 1);
        this.statReuseCount++;
        return item.pixelMap;
      }
      this.recycledBuffers.splice(i, 1);
      this.safeReleasePixelMap(item.pixelMap);
    }
    const opts: image.InitializationOptions = {
      size: { width: wPx, height: hPx },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true,
    };
    try {
      const dmaPm = image.createPixelMapUsingAllocatorSync(opts, image.AllocatorType.DMA);
      if (dmaPm !== undefined) {
        this.statDmaAllocCount++;
        return dmaPm;
      }
    } catch {
      // Fallback to default heap PixelMap if DMA allocator is unavailable on current device/SDK
    }
    try {
      const created = image.createPixelMapSync(opts);
      if (created !== undefined) {
        this.statHeapAllocCount++;
        return created;
      }
      return null;
    } catch {
      return null;
    }
  }

  private assignSlot(slot: 'prev' | 'curr' | 'next', buf: RasterizedPageBuffer): void {
    if (slot === 'prev') {
      this.prevBuf = buf;
    } else if (slot === 'curr') {
      this.currBuf = buf;
    } else {
      this.nextBuf = buf;
    }
    this.lruOrder.touch(buf.key);
  }

  private releaseIfUnretained(candidate: RasterizedPageBuffer | null): void {
    if (candidate === null) {
      return;
    }
    if (
      candidate === this.prevBuf ||
      candidate === this.currBuf ||
      candidate === this.nextBuf ||
      this.cacheByKey.has(candidate.key)
    ) {
      return;
    }
    // Reuse up to MAX_RECYCLED_BUFFERS matching-size PixelMap buffers in-place (avoids 18.9MB alloc/page-fault)
    if (this.recycledBuffers.length < MAX_RECYCLED_BUFFERS) {
      this.recycledBuffers.push(candidate);
      return;
    }
    this.safeReleasePixelMap(candidate.pixelMap);
  }

  private collectUnique(buf: RasterizedPageBuffer | null, out: RasterizedPageBuffer[]): void {
    if (buf === null) {
      return;
    }
    for (let i = 0; i < out.length; i++) {
      if (out[i] === buf) {
        return;
      }
    }
    out.push(buf);
  }

  private safeReleasePixelMap(pm: image.PixelMap): void {
    try {
      pm.release();
    } catch {
      // Ignore already-released PixelMap
    }
  }

  private renderSpreadSync(key: string, req: PageRasterRequest): RasterizedPageBuffer | null {
    const wPx = Math.max(1, Math.round(req.widthPx));
    const hPx = Math.max(1, Math.round(req.heightPx));
    const dprX = wPx / Math.max(1, req.widthVp);
    const dprY = hPx / Math.max(1, req.heightVp);
    const dpr = dprX;

    let pm: image.PixelMap | null = this.acquireReusablePixelMap(wPx, hPx);
    if (pm === null) {
      return null;
    }

    try {
      const canvas = new drawing.Canvas(pm);
      const fontCollection = text.FontCollection.getGlobalInstance();
      const typo = req.typography;
      const palette = req.palette;
      const isDark = isPaletteDark(palette);
      const colCount = typo.columnCount === 2 ? 2 : 1;

      // 1. Solid opaque page background
      const bgColor = hexToCommon2DColor(palette.bgHex, 255);
      canvas.drawColor(common2DToArgbInt(bgColor));

      const safeTopPx = (typo.safeTopVp ?? 0) * dprY;
      const safeBottomPx = (typo.safeBottomVp ?? 0) * dprY;
      const metrics = resolvePagedColumnMetrics(req.widthVp, colCount, typo.paddingHorizontalVp);
      const padHPx = metrics.outerMargin * dprX;
      const padVPx = typo.paddingVerticalVp * dprY;
      const gutterPx = metrics.columnGap * dprX;
      const usableWPx = Math.max(1, wPx - padHPx * 2);
      const colWidthPx = metrics.columnWidth * dprX;
      const leftColPx = metrics.leftColX * dprX;
      const rightColPx = metrics.rightColX * dprX;
      const bodyTopPx = safeTopPx + padVPx;
      const bodyBottomPx = Math.max(bodyTopPx + 1, hPx - safeBottomPx - padVPx);
      const bodyHeightPx = bodyBottomPx - bodyTopPx;

      const metaColor = hexToCommon2DColor(palette.metaHex, 255);
      const textColor = hexToCommon2DColor(palette.textHex, 255);
      const fontFamilies = resolveFontFamilies(typo.fontFamilyCss);
      const metaFontPx = Math.max(8, 11.5 * dpr);

      // 2. Header: chapter title
      this.drawSingleLineMeta(
        canvas,
        fontCollection,
        req.spread.chapterTitle,
        metaFontPx,
        metaColor,
        fontFamilies,
        padHPx,
        safeTopPx,
        usableWPx,
        padVPx,
        text.TextAlign.LEFT,
      );

      // 3. Body columns (1-col full-width OR 2-col side-by-side)
      const annCtx: DualColumnAnnotationContext = {
        highlights: req.highlightNotes,
        searchPulseChapter: req.searchPulseChapter,
        searchPulseStart: req.searchPulseStart,
        searchPulseEnd: req.searchPulseEnd,
        ttsHighlightChapter: req.ttsHighlightChapter,
        ttsHighlightStart: req.ttsHighlightStart,
        ttsHighlightEnd: req.ttsHighlightEnd,
        isDark,
      };
      const maxCols = Math.min(colCount, req.spread.pages.length);
      const hasCustomFont = fontFamilies.length > 0;
      const hasHighlights = this.hasChapterHighlights(req);
      for (let colIdx = 0; colIdx < maxCols; colIdx++) {
        const page: RenderedPage = req.spread.pages[colIdx];
        const colLeftPx = colIdx === 1 ? rightColPx : leftColPx;
        // Fast path: draw plain body lines directly via `drawing.TextBlob` (bypasses ParagraphBuilder relayout)
        if (this.tryDrawColumnViaTextBlob(
          canvas,
          fontCollection,
          page,
          colLeftPx,
          bodyTopPx,
          colWidthPx,
          bodyHeightPx,
          dpr,
          dprY,
          typo,
          textColor,
          metaColor,
          fontFamilies,
          hasCustomFont,
          hasHighlights,
        )) {
          continue;
        }
        const blocks = buildDualColumnBlocks(page, typo, annCtx);
        this.drawColumnBlocks(
          canvas,
          fontCollection,
          blocks,
          colLeftPx,
          bodyTopPx,
          colWidthPx,
          bodyHeightPx,
          dpr,
          dprY,
          typo,
          textColor,
          metaColor,
          fontFamilies,
          isDark,
          req.illustrationCache,
        );
      }

      // 4. Footer: book title (left) + spread progress (right)
      const footerTopPx = hPx - safeBottomPx - padVPx;
      const footerRightText = `${req.spread.spreadNumber} / ${req.spread.totalSpreads}   ${req.spread.progressPercent}%`;
      const rightParagraph = this.buildSingleLineParagraph(
        fontCollection,
        footerRightText,
        metaFontPx,
        metaColor,
        fontFamilies,
        usableWPx,
        text.TextAlign.RIGHT,
      );
      rightParagraph.layoutSync(usableWPx);
      const rightH = rightParagraph.getHeight();
      const rightY = footerTopPx + Math.max(0, (padVPx - rightH) * 0.5);
      rightParagraph.paint(canvas, padHPx, rightY);

      const footerTitleRaw =
        req.spread.bookTitle !== undefined && req.spread.bookTitle.length > 0
          ? req.spread.bookTitle
          : req.spread.chapterTitle;
      const rightMeasuredW = Math.max(0, rightParagraph.getLongestLine());
      const baseLeftMaxW = computeRasterFooterTitleMaxWidthPx(usableWPx, rightMeasuredW, 16 * dpr, colCount);
      const leftMaxW = colCount === 2 ? Math.min(baseLeftMaxW, colWidthPx) : baseLeftMaxW;
      this.drawSingleLineMeta(
        canvas,
        fontCollection,
        footerTitleRaw,
        metaFontPx,
        metaColor,
        fontFamilies,
        padHPx,
        footerTopPx,
        leftMaxW,
        padVPx,
        text.TextAlign.LEFT,
      );

      // 5. Center-spine soft crease shadow strictly for dual-column (`columnCount === 2`)
      if (colCount === 2) {
        const spineWPx = Math.max(12, BOOK_SPINE_GUTTER_WIDTH_VP * dpr);
        const spineLeftPx = (wPx - spineWPx) * 0.5;
        const peak = computeCenterSpinePeakAlpha(isDark, palette.wireValue);
        const rgb = isDark ? 0 : 17;
        const shader = drawing.ShaderEffect.createLinearGradient(
          { x: spineLeftPx, y: 0 },
          { x: spineLeftPx + spineWPx, y: 0 },
          [
            argbBytes(0, rgb, rgb, rgb),
            argbBytes(Math.round(peak * 0.42 * 255), rgb, rgb, rgb),
            argbBytes(Math.round(peak * 255), rgb, rgb, rgb),
            argbBytes(Math.round(peak * 0.32 * 255), rgb, rgb, rgb),
            argbBytes(0, rgb, rgb, rgb),
          ],
          drawing.TileMode.CLAMP,
          SPINE_GRAD_POSITIONS,
        );
        this.fillBrush.setAlpha(255);
        this.fillBrush.setShaderEffect(shader);
        canvas.attachBrush(this.fillBrush);
        canvas.drawRect(spineLeftPx, 0, spineLeftPx + spineWPx, hPx);
        canvas.detachBrush();
        this.fillBrush.setShaderEffect(null);
      }
    } catch {
      this.safeReleasePixelMap(pm);
      return null;
    }

    this.renderSeqCounter += 1;
    return {
      key,
      pixelMap: pm,
      widthPx: wPx,
      heightPx: hPx,
      renderSeq: this.renderSeqCounter,
    };
  }

  private buildSingleLineParagraph(
    fontCollection: text.FontCollection,
    content: string,
    fontSizePx: number,
    color: common2D.Color,
    fontFamilies: string[],
    maxWidthPx: number,
    align: text.TextAlign,
  ): text.Paragraph {
    const baseStyle: text.TextStyle = {
      color,
      fontSize: fontSizePx,
      fontWeight: text.FontWeight.W400,
      fontStyle: text.FontStyle.NORMAL,
      fontFamilies,
      ellipsis: '...',
      ellipsisMode: text.EllipsisMode.END,
    };
    const pStyle: text.ParagraphStyle = {
      textStyle: baseStyle,
      align,
      maxLines: 1,
      wordBreak: text.WordBreak.BREAK_ALL,
    };
    const builder = new text.ParagraphBuilder(pStyle, fontCollection);
    builder.addText(content);
    const paragraph = builder.build();
    paragraph.layoutSync(Math.max(1, maxWidthPx));
    return paragraph;
  }

  private drawSingleLineMeta(
    canvas: drawing.Canvas,
    fontCollection: text.FontCollection,
    content: string,
    fontSizePx: number,
    color: common2D.Color,
    fontFamilies: string[],
    xPx: number,
    boxTopPx: number,
    boxWidthPx: number,
    boxHeightPx: number,
    align: text.TextAlign,
  ): void {
    if (content.length === 0 || boxWidthPx <= 1) {
      return;
    }
    const paragraph = this.buildSingleLineParagraph(
      fontCollection,
      content,
      fontSizePx,
      color,
      fontFamilies,
      boxWidthPx,
      align,
    );
    const pH = paragraph.getHeight();
    const yPx = boxTopPx + Math.max(0, (boxHeightPx - pH) * 0.5);
    canvas.save();
    canvas.clipRect(
      {
        left: xPx,
        top: boxTopPx,
        right: xPx + boxWidthPx,
        bottom: boxTopPx + boxHeightPx,
      },
      drawing.ClipOp.INTERSECT,
      false,
    );
    paragraph.paint(canvas, xPx, yPx);
    canvas.restore();
  }

  private drawColumnBlocks(
    canvas: drawing.Canvas,
    fontCollection: text.FontCollection,
    blocks: DualColumnRenderBlock[],
    colLeftPx: number,
    colTopPx: number,
    colWidthPx: number,
    colHeightPx: number,
    dpr: number,
    dprY: number,
    typo: TypographyConfig,
    textColor: common2D.Color,
    metaColor: common2D.Color,
    fontFamilies: string[],
    isDark: boolean,
    illustrationCache: EpubIllustrationPixelMapCache | null,
  ): void {
    canvas.save();
    canvas.clipRect(
      {
        left: colLeftPx,
        top: colTopPx,
        right: colLeftPx + colWidthPx,
        bottom: colTopPx + colHeightPx,
      },
      drawing.ClipOp.INTERSECT,
      false,
    );

    const baseLineStepVp = Math.max(1, typo.fontSizeVp * 1.25 * typo.lineSpacingMultiplier);
    const baseLineStepPx = baseLineStepVp * dprY;
    const paraSpacingPx = typo.paragraphSpacingVp * dprY;
    let cursorY = colTopPx;

    for (let i = 0; i < blocks.length; i++) {
      const block = blocks[i];
      if (cursorY > colTopPx + colHeightPx + baseLineStepPx) {
        break;
      }
      if (block.kind === 'HR') {
        const ruleW = colWidthPx * 0.44;
        const ruleLeft = colLeftPx + (colWidthPx - ruleW) * 0.5;
        const ruleH = Math.max(1, dpr);
        const ruleY = cursorY + (baseLineStepPx - ruleH) * 0.5;
        this.fillBrush.setShaderEffect(null);
        this.fillBrush.setColor(common2DToArgbInt({
          alpha: Math.round(metaColor.alpha * 0.45),
          red: metaColor.red,
          green: metaColor.green,
          blue: metaColor.blue,
        }));
        canvas.attachBrush(this.fillBrush);
        canvas.drawRect(ruleLeft, ruleY, ruleLeft + ruleW, ruleY + ruleH);
        canvas.detachBrush();
        cursorY += baseLineStepPx;
        continue;
      }

      if (block.kind === 'IMAGE') {
        const topMargin = Math.max(2, typo.paragraphSpacingVp * 0.35) * dprY;
        const bottomMargin = Math.max(4, typo.paragraphSpacingVp * 0.7) * dprY;
        const imgW = Math.max(1, Math.min(colWidthPx, block.imageWidthVp * dpr));
        const imgH = Math.max(1, block.imageHeightVp * dprY);
        const imgLeft = colLeftPx + (colWidthPx - imgW) * 0.5;
        const imgTop = cursorY + topMargin;
        const dstRect: common2D.Rect = {
          left: imgLeft,
          top: imgTop,
          right: imgLeft + imgW,
          bottom: imgTop + imgH,
        };
        const cachedPm =
          illustrationCache !== null && block.imageRelPath.length > 0
            ? illustrationCache.getCachedPixelMap(block.imageRelPath, block.imageWidthVp, block.imageHeightVp)
            : null;
        if (cachedPm !== null) {
          let srcW = 1;
          let srcH = 1;
          try {
            const info = cachedPm.getImageInfoSync();
            srcW = Math.max(1, info.size.width);
            srcH = Math.max(1, info.size.height);
          } catch {
            srcW = imgW;
            srcH = imgH;
          }
          const roundRect = new drawing.RoundRect(dstRect, 6 * dpr, 6 * dpr);
          canvas.save();
          canvas.clipRoundRect(roundRect, drawing.ClipOp.INTERSECT, true);
          canvas.drawImageRectWithSrc(
            cachedPm,
            { left: 0, top: 0, right: srcW, bottom: srcH },
            dstRect,
            this.linearSampling,
          );
          if (isDark) {
            this.fillBrush.setShaderEffect(null);
            this.fillBrush.setColor(argbBytes(32, 0, 0, 0));
            canvas.attachBrush(this.fillBrush);
            canvas.drawRect(dstRect);
            canvas.detachBrush();
          }
          canvas.restore();
        } else {
          const roundRect = new drawing.RoundRect(dstRect, 6 * dpr, 6 * dpr);
          this.fillBrush.setShaderEffect(null);
          this.fillBrush.setColor(isDark ? argbBytes(20, 255, 255, 255) : argbBytes(13, 0, 0, 0));
          canvas.attachBrush(this.fillBrush);
          canvas.drawRoundRect(roundRect);
          canvas.detachBrush();
          const failed = illustrationCache !== null && block.imageRelPath.length > 0
            ? illustrationCache.isDecodeFailed(block.imageRelPath, block.imageWidthVp, block.imageHeightVp)
            : false;
          const label = block.imageAltText.length > 0 ? block.imageAltText : (failed ? '插图暂不支持显示' : '插图加载中…');
          this.drawSingleLineMeta(
            canvas,
            fontCollection,
            label,
            12 * dpr,
            metaColor,
            fontFamilies,
            imgLeft + 8 * dpr,
            imgTop,
            Math.max(1, imgW - 16 * dpr),
            imgH,
            text.TextAlign.CENTER,
          );
        }
        cursorY = imgTop + imgH + bottomMargin;
        continue;
      }

      const isHeading = block.kind === 'HEADING';
      const isQuote = block.kind === 'BLOCKQUOTE';
      const isCaption = block.kind === 'CAPTION';
      const topMargin = isHeading
        ? Math.max(2, typo.paragraphSpacingVp * 0.4) * dprY
        : (isQuote ? 4 * dprY : 0);
      const bottomMargin = isHeading
        ? Math.max(4, typo.paragraphSpacingVp * 0.8) * dprY
        : (isQuote || isCaption ? Math.max(4, typo.paragraphSpacingVp * 0.6) * dprY : 0);
      const quoteIndentPx = isQuote ? 10 * dpr : 0;
      const drawX = colLeftPx + quoteIndentPx;
      const drawW = Math.max(1, colWidthPx - quoteIndentPx);

      const fontSizeVp = isHeading
        ? typo.fontSizeVp * block.fontScale
        : (isCaption ? typo.fontSizeVp * 0.86 : typo.fontSizeVp);
      const lineHeightVp = isHeading
        ? baseLineStepVp * block.fontScale
        : (isCaption ? baseLineStepVp * 0.88 : baseLineStepVp);
      const fontSizePx = Math.max(1, fontSizeVp * dpr);
      const heightScale = Math.max(1.0, lineHeightVp / Math.max(1, fontSizeVp));
      const letterSpacingPx = typo.letterSpacingVp * dpr;
      const blockColor = isQuote || isCaption ? metaColor : textColor;

      const baseStyle: text.TextStyle = {
        color: blockColor,
        fontSize: fontSizePx,
        fontWeight: block.isBold ? text.FontWeight.W700 : text.FontWeight.W400,
        fontStyle: text.FontStyle.NORMAL,
        fontFamilies,
        letterSpacing: letterSpacingPx,
        heightScale,
        heightOnly: true,
        halfLeading: true,
      };
      const pStyle: text.ParagraphStyle = {
        textStyle: baseStyle,
        align: resolveTextAlignEnum(block.align, block.kind === 'TEXT_RUN'),
        wordBreak: text.WordBreak.BREAK_WORD,
      };
      const builder = new text.ParagraphBuilder(pStyle, fontCollection);
      if (!block.hasRichSpans || block.spans.length === 0) {
        builder.addText(block.plainText);
      } else {
        for (let s = 0; s < block.spans.length; s++) {
          const sp: DualColumnTextSpan = block.spans[s];
          const spanStyle: text.TextStyle = {
            color: blockColor,
            fontSize: fontSizePx,
            fontWeight: sp.bold ? text.FontWeight.W700 : text.FontWeight.W400,
            fontStyle: sp.italic ? text.FontStyle.ITALIC : text.FontStyle.NORMAL,
            fontFamilies,
            letterSpacing: letterSpacingPx,
            heightScale,
            heightOnly: true,
            halfLeading: true,
          };
          if (sp.highlightBgHex.length > 0) {
            spanStyle.backgroundRect = {
              color: hexToCommon2DColor(sp.highlightBgHex),
              leftTopRadius: 2 * dpr,
              rightTopRadius: 2 * dpr,
              rightBottomRadius: 2 * dpr,
              leftBottomRadius: 2 * dpr,
            };
          }
          if (sp.highlightUnderlineHex.length > 0) {
            spanStyle.decoration = {
              textDecoration: text.TextDecorationType.UNDERLINE,
              color: hexToCommon2DColor(sp.highlightUnderlineHex),
              decorationStyle: text.TextDecorationStyle.SOLID,
              decorationThicknessScale: 1.5,
            };
          }
          builder.pushStyle(spanStyle);
          builder.addText(sp.text);
          builder.popStyle();
        }
      }
      const paragraph = builder.build();
      paragraph.layoutSync(drawW);
      const pH = paragraph.getHeight();
      const drawY = cursorY + topMargin;

      if (isQuote && pH > 0) {
        const barW = Math.max(1.5, 2.5 * dpr);
        this.fillBrush.setShaderEffect(null);
        this.fillBrush.setColor(common2DToArgbInt(metaColor));
        canvas.attachBrush(this.fillBrush);
        canvas.drawRect(colLeftPx, drawY + 2 * dprY, colLeftPx + barW, drawY + pH - 2 * dprY);
        canvas.detachBrush();
      }

      paragraph.paint(canvas, drawX, drawY);
      cursorY = drawY + pH + bottomMargin + (paraSpacingPx < 0 ? 0 : 0);
    }

    canvas.restore();
  }
}
