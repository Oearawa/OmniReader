import { systemDateTime } from '@kit.BasicServicesKit';
import { DrawContext, FrameNode, NodeController, RenderNode, Size, UIContext } from '@kit.ArkUI';
import { common2D, drawing } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';
import { computeTwoPageSlideRects, shouldSkipIdleRenderNodeInvalidate } from './HarmonyPagedFsm';
import { OmniAuditBridge } from './OmniAuditBridge';
import {
  DualSpineSoftPageMeshResult,
  SPINE_MESH_FULL_COLS,
  SPINE_MESH_ROWS,
  SPINE_MESH_VERTEX_COUNT,
  SimulationCurlGestureState,
  SingleColumnRollGeometry,
  TxtThemePalette,
  computeBezierPageCurlInto,
  computeDualSpineSoftPageMesh,
  computeSingleColumnRollGeometry,
  isPaletteDark,
} from './TxtPageTurnRenderer';
import {
  BOOK_SPINE_GUTTER_WIDTH_VP,
  computeCenterSpinePeakAlpha,
} from './DualColumnSpreadModel';

export type DualColumnCompositeMode = 'IDLE' | 'SLIDE' | 'SIMULATION';

export interface DualColumnCurlFrameState {
  mode: DualColumnCompositeMode;
  fromPm: image.PixelMap | null;
  fromWidthPx: number;
  fromHeightPx: number;
  fromKey: string;
  fromRenderSeq?: number;
  toPm: image.PixelMap | null;
  toWidthPx: number;
  toHeightPx: number;
  toKey: string;
  turningNext: boolean;
  progress: number;
  columnCount: number;
  palette: TxtThemePalette;
  curlState: SimulationCurlGestureState | null;
}


const EASED_GRAD_STOPS: number[] = [0.0, 0.18, 0.42, 0.72, 1.0];
const NEAR_CREASE_STOPS: number[] = [0.0, 0.38, 1.0];
const CYLINDER_SEVEN_STOPS: number[] = [0.0, 0.06, 0.16, 0.30, 0.50, 0.80, 1.0];
const SPINE_GUTTER_STOPS: number[] = [0.0, 0.28, 0.48, 0.70, 1.0];
const CREST_HIGHLIGHT_STOPS: number[] = [0.0, 0.5, 1.0];

function hex6ToArgbInt(hex: string, alphaByte: number): number {
  const clean = hex.trim().replace(/^#/, '');
  let rgbHex = clean;
  if (clean.length === 8) {
    rgbHex = clean.substring(2, 8);
  } else if (clean.length === 3) {
    rgbHex = `${clean[0]}${clean[0]}${clean[1]}${clean[1]}${clean[2]}${clean[2]}`;
  }
  const parsed = rgbHex.length === 6 ? Number.parseInt(rgbHex, 16) : 0xF5EFE4;
  const safeRgb = Number.isNaN(parsed) ? 0xF5EFE4 : (parsed & 0xFFFFFF);
  const safeA = Math.max(0, Math.min(255, Math.round(alphaByte)));
  return (((safeA & 0xFF) << 24) | safeRgb) >>> 0;
}

function argbBytes(alphaByte: number, r: number, g: number, b: number): number {
  const a = Math.max(0, Math.min(255, Math.round(alphaByte)));
  return (((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)) >>> 0;
}

function clampNum(v: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, v));
}

function blendArgbRgb(baseArgb: number, targetArgb: number, t: number): number {
  const ct = clampNum(t, 0, 1);
  const br = (baseArgb >>> 16) & 0xFF;
  const bg = (baseArgb >>> 8) & 0xFF;
  const bb = baseArgb & 0xFF;
  const tr = (targetArgb >>> 16) & 0xFF;
  const tg = (targetArgb >>> 8) & 0xFF;
  const tb = targetArgb & 0xFF;
  const r = Math.max(0, Math.min(255, Math.round(br + (tr - br) * ct)));
  const g = Math.max(0, Math.min(255, Math.round(bg + (tg - bg) * ct)));
  const b = Math.max(0, Math.min(255, Math.round(bb + (tb - bb) * ct)));
  return ((0xFF << 24) | (r << 16) | (g << 8) | b) >>> 0;
}

const PAPER_GRAIN_TILE_SIZE: number = 128;

interface PaperGrainState {
  pm: image.PixelMap | null;
  shader: drawing.ShaderEffect | null;
  scale: number;
}

function buildPaperGrainPixelMap(isDark: boolean): image.PixelMap | null {
  try {
    const size = PAPER_GRAIN_TILE_SIZE;
    const rgba = new Uint8Array(size * size * 4);
    const clumpSize = size >> 1;
    const clumpGrid = new Uint8Array(clumpSize * clumpSize);
    let state = (isDark ? 0x51C39B2D : 0x2F6E4B91) >>> 0;
    const nextUnit = (): number => {
      state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
      return ((state >>> 8) & 0xFFFFFF) / 16777216;
    };
    const writePremul = (idx: number, r: number, g: number, b: number, a: number): void => {
      const off = idx * 4;
      rgba[off] = (r * a + 127) / 255 | 0;
      rgba[off + 1] = (g * a + 127) / 255 | 0;
      rgba[off + 2] = (b * a + 127) / 255 | 0;
      rgba[off + 3] = a;
    };

    for (let i = 0; i < clumpGrid.length; i++) {
      clumpGrid[i] = Math.min(11, Math.max(0, Math.round(nextUnit() * 11)));
    }
    for (let y = 0; y < size; y++) {
      const rowOff = y * size;
      const clumpRow = (y >> 1) * clumpSize;
      for (let x = 0; x < size; x++) {
        const r = nextUnit();
        const clump = clumpGrid[clumpRow + (x >> 1)];
        const idx = rowOff + x;
        if (isDark) {
          if (r < 0.24) {
            const a = Math.min(9, 2 + Math.round(nextUnit() * 5) + (clump >> 3));
            writePremul(idx, 0xD2, 0xCF, 0xC8, a);
          } else {
            const a = Math.min(12, 2 + Math.round(nextUnit() * 8) + (clump >> 2));
            writePremul(idx, 0, 0, 0, a);
          }
        } else {
          if (r < 0.22) {
            const a = Math.min(8, 2 + Math.round(nextUnit() * 4) + (clump >> 3));
            writePremul(idx, 0xFF, 0xFB, 0xF2, a);
          } else {
            const a = Math.min(13, 2 + Math.round(nextUnit() * 8) + (clump >> 2));
            writePremul(idx, 0x43, 0x38, 0x2B, a);
          }
        }
      }
    }
    const fiberCount = isDark ? 52 : 72;
    for (let f = 0; f < fiberCount; f++) {
      const startX = nextUnit() * size;
      const startY = nextUnit() * size;
      const angle = nextUnit() * Math.PI * 2;
      const length = 4 + Math.round(nextUnit() * 9);
      const dirX = Math.cos(angle);
      const dirY = Math.sin(angle);
      const brightFiber = nextUnit() < (isDark ? 0.42 : 0.22);
      const fr = isDark ? (brightFiber ? 0xCF : 0x00) : (brightFiber ? 0xFF : 0x4A);
      const fg = isDark ? (brightFiber ? 0xCB : 0x00) : (brightFiber ? 0xFD : 0x3E);
      const fb = isDark ? (brightFiber ? 0xC2 : 0x00) : (brightFiber ? 0xF6 : 0x30);
      const fAlpha = isDark
        ? (brightFiber ? Math.min(6, 3 + Math.round(nextUnit() * 3)) : Math.min(9, 4 + Math.round(nextUnit() * 5)))
        : (brightFiber ? Math.min(8, 4 + Math.round(nextUnit() * 4)) : Math.min(12, 5 + Math.round(nextUnit() * 7)));
      for (let s = 0; s <= length; s++) {
        const px = ((Math.round(startX + dirX * s) % size) + size) % size;
        const py = ((Math.round(startY + dirY * s) % size) + size) % size;
        const pIdx = py * size + px;
        if (rgba[pIdx * 4 + 3] < fAlpha) {
          writePremul(pIdx, fr, fg, fb, fAlpha);
        }
      }
    }
    const opts: image.InitializationOptions = {
      size: { width: size, height: size },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.PREMUL,
      editable: false,
    };
    return image.createPixelMapSync(rgba.buffer, opts);
  } catch {
    return null;
  }
}

function resolveTintAlphaColors(rgb: number, maxAlphaByte: number): number[] {
  return [
    argbBytes(maxAlphaByte, rgb, rgb, rgb),
    argbBytes(Math.round(maxAlphaByte * 0.56), rgb, rgb, rgb),
    argbBytes(Math.round(maxAlphaByte * 0.25), rgb, rgb, rgb),
    argbBytes(Math.round(maxAlphaByte * 0.06), rgb, rgb, rgb),
    argbBytes(0, rgb, rgb, rgb),
  ];
}

/**
 * Single persistent Rosen GPU `RenderNode` executing ALL paged reader rendering:
 * - `IDLE`: exact 1.0x blit of `fromPm` at `(0, 0)` (zero declarative Stack, zero hide timers)
 * - `SLIDE`: strictly TWO pages (`fromPm`, `toPm`) positioned edge-to-edge by `computeTwoPageSlideRects`
 * - `SIMULATION`: strictly TWO pages (`fromPm`, `toPm`) with unified full-width A/B/C quadratic-Bezier
 *   curl and 100% opaque (`alpha = 255`) blank solid paper back (zero text, zero noise, zero fade-out)
 */
export class DualColumnRenderNode extends RenderNode {
  private frameState: DualColumnCurlFrameState | null = null;
  private onPixelSizeObserved: ((wPx: number, hPx: number) => void) | null = null;
  private lastPixelW: number = 0;
  private lastPixelH: number = 0;
  private readonly exactSampling: drawing.SamplingOptions = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_NEAREST);
  private readonly linearSampling: drawing.SamplingOptions = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);
  private readonly fillBrush: drawing.Brush = new drawing.Brush();
  private readonly shaderBrush: drawing.Brush = new drawing.Brush();
  private readonly edgePen: drawing.Pen = new drawing.Pen();
  private readonly flatPath: drawing.Path = new drawing.Path();
  private readonly flapPath: drawing.Path = new drawing.Path();
  private readonly liftedPath: drawing.Path = new drawing.Path();
  private readonly scratchPath: drawing.Path = new drawing.Path();
  private readonly fullRect: common2D.Rect = { left: 0, top: 0, right: 1, bottom: 1 };
  private readonly baseSrcRect: common2D.Rect = { left: 0, top: 0, right: 1, bottom: 1 };
  private readonly baseDstRect: common2D.Rect = { left: 0, top: 0, right: 1, bottom: 1 };
  private readonly sliceSrcRect: common2D.Rect = { left: 0, top: 0, right: 1, bottom: 1 };
  private readonly sliceDstRect: common2D.Rect = { left: 0, top: 0, right: 1, bottom: 1 };
  private readonly gradStartPt: common2D.Point = { x: 0, y: 0 };
  private readonly gradEndPt: common2D.Point = { x: 0, y: 0 };
  private readonly seam2Colors: number[] = [0, 0];
  private readonly near3Colors: number[] = [0, 0, 0];
  private readonly cyl7Colors: number[] = [0, 0, 0, 0, 0, 0, 0];
  private readonly crestGradColors: number[] = [0, 0, 0];
  private readonly spineGradColors: number[] = [0, 0, 0, 0, 0];
  private readonly shadow5Colors: number[] = [0, 0, 0, 0, 0];
  private readonly reflectMatrix: drawing.Matrix = new drawing.Matrix();
  private readonly reflectValues: number[] = [1, 0, 0, 0, 1, 0, 0, 0, 1];
  private readonly sheetPolyX: number[] = [0, 0, 0, 0];
  private readonly sheetPolyY: number[] = [0, 0, 0, 0];
  private readonly underPolyX: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  private readonly underPolyY: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  private readonly backPolyX: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  private readonly backPolyY: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  private readonly curlTouchScratch: number[] = [0, 0, 0, 0, 0];
  private readonly curlGeomBuf: number[] = new Array<number>(22).fill(0);
  private readonly curlUnderStops: number[] = [0, 0.28, 1];
  private readonly curlBackMatteStops: number[] = [0.0, 0.14, 0.36, 0.68, 1.0];
  private readonly curlBack5Colors: number[] = [0, 0, 0, 0, 0];
  private readonly grainScaleMatrix: drawing.Matrix = new drawing.Matrix();
  private readonly grainScaleValues: number[] = [1, 0, 0, 0, 1, 0, 0, 0, 1];
  private readonly lightPaperGrain: PaperGrainState = { pm: null, shader: null, scale: -1 };
  private readonly darkPaperGrain: PaperGrainState = { pm: null, shader: null, scale: -1 };
  private readonly meshVerts: number[] = new Array<number>(SPINE_MESH_VERTEX_COUNT * 2).fill(0);
  private readonly meshColors: number[] = new Array<number>(SPINE_MESH_VERTEX_COUNT).fill(0xFFFFFFFF);
  private readonly meshOuterX: number[] = new Array<number>(SPINE_MESH_ROWS + 1).fill(0);
  private readonly meshOuterY: number[] = new Array<number>(SPINE_MESH_ROWS + 1).fill(0);
  private lastSubmittedIdleKey: string = '';
  private lastSubmittedIdlePm: image.PixelMap | null = null;
  private lastSubmittedIdleBgHex: string = '';
  private lastSubmittedIdleRenderSeq: number = -1;

  constructor() {
    super();
    this.fillBrush.setAntiAlias(true);
    this.fillBrush.setAlpha(255);
    this.shaderBrush.setAntiAlias(true);
    this.shaderBrush.setAlpha(255);
    this.edgePen.setAntiAlias(true);
  }

  private getPaperGrainShader(isDark: boolean, dprX: number): drawing.ShaderEffect | null {
    const slot = isDark ? this.darkPaperGrain : this.lightPaperGrain;
    const targetScale = Math.max(1, dprX * 0.42);
    if (slot.pm === null) {
      slot.pm = buildPaperGrainPixelMap(isDark);
      slot.shader = null;
      slot.scale = -1;
    }
    if (slot.pm === null) {
      return null;
    }
    if (slot.shader === null || Math.abs(slot.scale - targetScale) > 0.01) {
      this.grainScaleValues[0] = targetScale;
      this.grainScaleValues[4] = targetScale;
      this.grainScaleMatrix.setMatrix(this.grainScaleValues);
      slot.shader = drawing.ShaderEffect.createImageShader(
        slot.pm,
        drawing.TileMode.REPEAT,
        drawing.TileMode.REPEAT,
        this.linearSampling,
        this.grainScaleMatrix,
      );
      slot.scale = targetScale;
    }
    return slot.shader;
  }

  setOnPixelSizeObserved(cb: ((wPx: number, hPx: number) => void) | null): void {
    this.onPixelSizeObserved = cb;
  }

  updateState(next: DualColumnCurlFrameState | null): void {
    const nextSeq = next !== null ? (next.fromRenderSeq ?? 0) : -1;
    if (
      next !== null &&
      next.mode === 'IDLE' &&
      this.frameState !== null &&
      this.frameState.mode === 'IDLE' &&
      shouldSkipIdleRenderNodeInvalidate(
        this.lastSubmittedIdleKey,
        next.fromPm === this.lastSubmittedIdlePm,
        this.lastSubmittedIdleBgHex,
        this.lastSubmittedIdleRenderSeq,
        next.fromKey,
        next.palette.bgHex,
        nextSeq,
      )
    ) {
      this.frameState = next;
      return;
    }
    this.frameState = next;
    if (next !== null && next.mode === 'IDLE') {
      this.lastSubmittedIdleKey = next.fromKey;
      this.lastSubmittedIdlePm = next.fromPm;
      this.lastSubmittedIdleBgHex = next.palette.bgHex;
      this.lastSubmittedIdleRenderSeq = nextSeq;
    } else {
      this.lastSubmittedIdleKey = '';
      this.lastSubmittedIdlePm = null;
      this.lastSubmittedIdleBgHex = '';
      this.lastSubmittedIdleRenderSeq = -1;
    }
    this.invalidate();
  }

  draw(context: DrawContext): void {
    const pxSize = context.sizeInPixel;
    const vpSize = context.size;
    const wPx = pxSize.width > 0 ? pxSize.width : vpSize.width;
    const hPx = pxSize.height > 0 ? pxSize.height : vpSize.height;
    if (wPx <= 0 || hPx <= 0) {
      return;
    }
    const alignedW = Math.max(1, Math.round(wPx));
    const alignedH = Math.max(1, Math.round(hPx));
    if (alignedW !== this.lastPixelW || alignedH !== this.lastPixelH) {
      this.lastPixelW = alignedW;
      this.lastPixelH = alignedH;
      if (this.onPixelSizeObserved !== null) {
        this.onPixelSizeObserved(alignedW, alignedH);
      }
    }

    const state = this.frameState;
    if (state === null) {
      return;
    }
    const wVp = vpSize.width > 0 ? vpSize.width : wPx;
    const dprX = wPx / Math.max(1, wVp);
    this.fullRect.left = 0;
    this.fullRect.top = 0;
    this.fullRect.right = alignedW;
    this.fullRect.bottom = alignedH;
    const fullRect = this.fullRect;
    const fromSampling =
      state.fromWidthPx === alignedW && state.fromHeightPx === alignedH
        ? this.exactSampling
        : this.linearSampling;
    const toSampling =
      state.toWidthPx === alignedW && state.toHeightPx === alignedH
        ? this.exactSampling
        : this.linearSampling;

    const bgSolid = hex6ToArgbInt(state.palette.bgHex, 255);
    const progress = Math.max(0, Math.min(1, state.progress));
    const isReleasedCancelActive =
      state.mode === 'SIMULATION' &&
      state.curlState !== null &&
      state.curlState.isReleased() &&
      !state.curlState.isReleaseTargetCommit() &&
      state.curlState.getReleaseAnimT() < 0.999;

    const telemetryActive = OmniAuditBridge.telemetry.isActive() && state.mode !== 'IDLE';
    const drawStartNs = telemetryActive ? this.readMonotonicNs() : 0;
    try {
      this.drawFrameBody(context, state, alignedW, alignedH, dprX, fullRect, fromSampling, toSampling, bgSolid, progress, isReleasedCancelActive);
    } finally {
      if (telemetryActive) {
        const elapsedMs = (this.readMonotonicNs() - drawStartNs) / 1000000;
        OmniAuditBridge.telemetry.recordRenderDraw(elapsedMs);
      }
    }
  }

  private readMonotonicNs(): number {
    try {
      return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true);
    } catch {
      return Date.now() * 1000000;
    }
  }

  private drawFrameBody(
    context: DrawContext,
    state: DualColumnCurlFrameState,
    alignedW: number,
    alignedH: number,
    dprX: number,
    fullRect: common2D.Rect,
    fromSampling: drawing.SamplingOptions,
    toSampling: drawing.SamplingOptions,
    bgSolid: number,
    progress: number,
    isReleasedCancelActive: boolean,
  ): void {
    const hVp = context.size.height > 0 ? context.size.height : alignedH;
    const canvas = context.canvas;
    if (state.mode === 'IDLE' || (progress <= 0.001 && !isReleasedCancelActive) || state.toPm === null) {
      canvas.drawColor(bgSolid);
      if (state.fromPm !== null) {
        canvas.drawImageRect(state.fromPm, fullRect, fromSampling);
      }
      return;
    }

    // 2. Final frame (progress === 1)
    if (progress >= 0.999) {
      canvas.drawColor(bgSolid);
      canvas.drawImageRect(state.toPm, fullRect, toSampling);
      return;
    }

    // 3. SLIDE mode: strictly TWO pages side-by-side with zero seam gap and zero 3rd page
    if (state.mode === 'SLIDE') {
      const rects = computeTwoPageSlideRects(
        alignedW,
        state.turningNext ? 'NEXT' : 'PREV',
        progress,
      );
      canvas.drawColor(bgSolid);
      if (state.fromPm !== null) {
        this.baseDstRect.left = rects.fromX;
        this.baseDstRect.top = 0;
        this.baseDstRect.right = rects.fromX + alignedW;
        this.baseDstRect.bottom = alignedH;
        canvas.drawImageRect(state.fromPm, this.baseDstRect, fromSampling);
      }
      this.sliceDstRect.left = rects.toX;
      this.sliceDstRect.top = 0;
      this.sliceDstRect.right = rects.toX + alignedW;
      this.sliceDstRect.bottom = alignedH;
      canvas.drawImageRect(state.toPm, this.sliceDstRect, toSampling);

      // Subtle soft seam shadow along the trailing edge of the leading page
      const isDark = isPaletteDark(state.palette);
      const seamX = state.turningNext ? rects.toX : rects.fromX;
      const seamW = Math.max(6, Math.min(alignedW * 0.035, 16 * dprX));
      const maxA = isDark ? 0x52 : 0x26;
      const rgb = isDark ? 0 : 17;
      this.gradStartPt.x = seamX;
      this.gradStartPt.y = 0;
      this.gradEndPt.x = seamX - seamW;
      this.gradEndPt.y = 0;
      this.seam2Colors[0] = argbBytes(maxA, rgb, rgb, rgb);
      this.seam2Colors[1] = 0;
      const seamShader = drawing.ShaderEffect.createLinearGradient(
        this.gradStartPt,
        this.gradEndPt,
        this.seam2Colors,
        drawing.TileMode.CLAMP
      );
      this.shaderBrush.setAlpha(255);
      this.shaderBrush.setShaderEffect(seamShader);
      canvas.attachBrush(this.shaderBrush);
      canvas.drawRect(seamX - seamW, 0, seamX, alignedH);
      canvas.detachBrush();
      this.shaderBrush.setShaderEffect(null);
      return;
    }

    // 4. SIMULATION mode:
    // - columnCount === 2: true center-spine hinged two-phase turn (`spineX = W * 0.5`)
    // - columnCount === 1: bounded-roll single-column curl (maxRollW <= 0.26W, unobstructed PREV, alpha=255)
    const tiltRatio = state.curlState !== null ? state.curlState.getDragTiltRatio(hVp) : 0;
    if (state.columnCount === 2) {
      this.drawDualColumnSpineSimulation(
        canvas,
        alignedW,
        alignedH,
        dprX,
        state.fromPm,
        fromSampling,
        state.toPm,
        toSampling,
        state.turningNext,
        progress,
        tiltRatio,
        state.palette,
        bgSolid,
      );
      return;
    }
    this.drawSingleColumnPageCurlSimulation(
      canvas,
      alignedW,
      alignedH,
      alignedW / Math.max(0.5, dprX),
      hVp,
      dprX,
      state.fromPm,
      fromSampling,
      state.toPm,
      toSampling,
      state.turningNext,
      progress,
      state.curlState,
      state.palette,
      bgSolid,
    );
  }

  private drawSingleColumnPageCurlSimulation(
    canvas: drawing.Canvas,
    alignedW: number,
    alignedH: number,
    wVp: number,
    hVp: number,
    dprX: number,
    fromPm: image.PixelMap | null,
    fromSampling: drawing.SamplingOptions,
    toPm: image.PixelMap,
    toSampling: drawing.SamplingOptions,
    turningNext: boolean,
    progress: number,
    curlState: SimulationCurlGestureState | null,
    palette: TxtThemePalette,
    bgSolid: number,
  ): void {
    this.fullRect.left = 0;
    this.fullRect.top = 0;
    this.fullRect.right = alignedW;
    this.fullRect.bottom = alignedH;
    const fullRect = this.fullRect;
    const frontPm = turningNext ? fromPm : toPm;
    const frontSampling = turningNext ? fromSampling : toSampling;
    const underPm = turningNext ? toPm : fromPm;
    const underSampling = turningNext ? toSampling : fromSampling;

    const safeWVp = Math.max(1, wVp);
    const safeHVp = Math.max(1, hVp);
    const dprY = alignedH / safeHVp;
    if (curlState !== null) {
      curlState.resolvePageCurlTouchAndCorner(safeWVp, safeHVp, progress, turningNext, this.curlTouchScratch);
      this.curlTouchScratch[0] *= dprX;
      this.curlTouchScratch[1] *= dprY;
      this.curlTouchScratch[2] *= dprX;
      this.curlTouchScratch[3] *= dprY;
    } else {
      const u = turningNext ? clampNum(progress, 0, 1) : (1 - clampNum(progress, 0, 1));
      const arch = Math.sin(Math.PI * u);
      const liftY = Math.min(alignedH * 0.24, alignedW * 0.45) * arch;
      this.curlTouchScratch[0] = alignedW * (1 - 2.12 * u);
      this.curlTouchScratch[1] = alignedH - liftY;
      this.curlTouchScratch[2] = alignedW;
      this.curlTouchScratch[3] = alignedH;
      this.curlTouchScratch[4] = 0;
    }

    const ax = this.curlTouchScratch[0];
    const ay = this.curlTouchScratch[1];
    const fx = this.curlTouchScratch[2];
    const fy = this.curlTouchScratch[3];
    const modeCode = this.curlTouchScratch[4];
    const isDark = isPaletteDark(palette);
    const shadowR = isDark ? 0 : 26;
    const shadowG = isDark ? 0 : 21;
    const shadowB = isDark ? 0 : 16;

    if (ax >= alignedW - 0.5 && Math.abs(ay - fy) < 0.5) {
      canvas.drawColor(bgSolid);
      if (frontPm !== null) {
        canvas.drawImageRect(frontPm, fullRect, frontSampling);
      }
      return;
    }
    if (ax <= -alignedW * 1.10 && Math.abs(ay - fy) < 0.5) {
      canvas.drawColor(bgSolid);
      if (underPm !== null) {
        canvas.drawImageRect(underPm, fullRect, underSampling);
      }
      return;
    }

    if (curlState !== null) {
      curlState.recordRenderedCurlCorner(ax / Math.max(0.5, dprX), ay / Math.max(0.5, dprY), progress);
    }
    if (OmniAuditBridge.telemetry.isActive()) {
      let renderMs = Date.now();
      try {
        renderMs = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true) / 1000000;
      } catch {
        // fallback to Date.now()
      }
      OmniAuditBridge.telemetry.recordCurlFrame(
        progress,
        ax / Math.max(1, alignedW),
        ay / Math.max(1, alignedH),
        Math.round(modeCode),
        renderMs,
      );
    }

    // Unified continuous perpendicular-bisector fold geometry:
    // Smoothly handles horizontal, top-corner, bottom-corner, and cross-zone diagonal drags
    // with zero mode locking, zero anchor flipping, and zero steady-state allocations.
    const midX = (ax + fx) * 0.5;
    const midY = (ay + fy) * 0.5;
    const dx = fx - ax;
    const dy = fy - ay;
    const dist = Math.max(1, Math.hypot(dx, dy));
    const nx = dx / dist;
    const ny = dy / dist;

    // If all 4 viewport corners are already on the peeled-open side, draw underPm cleanly
    const allInUnder =
      ((0 - midX) * nx + (0 - midY) * ny >= 0) &&
      ((alignedW - midX) * nx + (0 - midY) * ny >= 0) &&
      ((alignedW - midX) * nx + (alignedH - midY) * ny >= 0) &&
      ((0 - midX) * nx + (alignedH - midY) * ny >= 0);
    if (allInUnder) {
      canvas.drawColor(bgSolid);
      if (underPm !== null) {
        canvas.drawImageRect(underPm, fullRect, underSampling);
      }
      return;
    }

    this.sheetPolyX[0] = 0; this.sheetPolyY[0] = 0;
    this.sheetPolyX[1] = alignedW; this.sheetPolyY[1] = 0;
    this.sheetPolyX[2] = alignedW; this.sheetPolyY[2] = alignedH;
    this.sheetPolyX[3] = 0; this.sheetPolyY[3] = alignedH;

    let underCount = 0;
    for (let i = 0; i < 4; i++) {
      const next = (i + 1) % 4;
      const cx = this.sheetPolyX[i];
      const cy = this.sheetPolyY[i];
      const vx = this.sheetPolyX[next];
      const vy = this.sheetPolyY[next];
      const curSide = (cx - midX) * nx + (cy - midY) * ny;
      const nextSide = (vx - midX) * nx + (vy - midY) * ny;
      if (curSide >= 0 && underCount < 8) {
        this.underPolyX[underCount] = cx;
        this.underPolyY[underCount] = cy;
        underCount += 1;
      }
      if ((curSide >= 0) !== (nextSide >= 0)) {
        const denom = curSide - nextSide;
        if (Math.abs(denom) > 1e-6 && underCount < 8) {
          const t = curSide / denom;
          this.underPolyX[underCount] = cx + (vx - cx) * t;
          this.underPolyY[underCount] = cy + (vy - cy) * t;
          underCount += 1;
        }
      }
    }

    if (underCount < 3) {
      canvas.drawColor(bgSolid);
      const fallbackPm = ax <= 0 ? underPm : frontPm;
      const fallbackSampling = ax <= 0 ? underSampling : frontSampling;
      if (fallbackPm !== null) {
        canvas.drawImageRect(fallbackPm, fullRect, fallbackSampling);
      }
      return;
    }

    // Layer 1: Full front page (unclipped, zero seam artifacts)
    canvas.drawColor(bgSolid);
    if (frontPm !== null) {
      canvas.drawImageRect(frontPm, fullRect, frontSampling);
    }

    // Layer 2: Peeled-open underneath region R_under + airy restrained cast shadow
    this.flatPath.reset();
    this.flatPath.moveTo(this.underPolyX[0], this.underPolyY[0]);
    for (let i = 1; i < underCount; i++) {
      this.flatPath.lineTo(this.underPolyX[i], this.underPolyY[i]);
    }
    this.flatPath.close();

    canvas.save();
    canvas.clipPath(this.flatPath, drawing.ClipOp.INTERSECT, true);
    if (underPm !== null) {
      canvas.drawImageRect(underPm, fullRect, underSampling);
    } else {
      canvas.drawColor(bgSolid);
    }

    const underShadowDist = clampNum(dist * 0.16, 12 * dprX, alignedW * 0.11);
    const underMaxA = isDark ? 92 : 44;
    this.gradStartPt.x = midX;
    this.gradStartPt.y = midY;
    this.gradEndPt.x = midX + nx * underShadowDist;
    this.gradEndPt.y = midY + ny * underShadowDist;
    this.near3Colors[0] = argbBytes(underMaxA, shadowR, shadowG, shadowB);
    this.near3Colors[1] = argbBytes(Math.round(underMaxA * 0.28), shadowR, shadowG, shadowB);
    this.near3Colors[2] = argbBytes(0, shadowR, shadowG, shadowB);
    const underShader = drawing.ShaderEffect.createLinearGradient(
      this.gradStartPt,
      this.gradEndPt,
      this.near3Colors,
      drawing.TileMode.CLAMP,
      this.curlUnderStops,
    );
    this.shaderBrush.setAlpha(255);
    this.shaderBrush.setShaderEffect(underShader);
    canvas.attachBrush(this.shaderBrush);
    canvas.drawPath(this.flatPath);
    canvas.detachBrush();
    this.shaderBrush.setShaderEffect(null);
    canvas.restore();

    // Layer 3: Reflected paper-back leaf R_back = mirror(R_under across fold line)
    for (let i = 0; i < underCount; i++) {
      const vx = this.underPolyX[i];
      const vy = this.underPolyY[i];
      const proj = (vx - midX) * nx + (vy - midY) * ny;
      this.backPolyX[i] = vx - 2 * proj * nx;
      this.backPolyY[i] = vy - 2 * proj * ny;
    }

    this.flapPath.reset();
    this.flapPath.moveTo(this.backPolyX[0], this.backPolyY[0]);
    for (let i = 1; i < underCount; i++) {
      this.flapPath.lineTo(this.backPolyX[i], this.backPolyY[i]);
    }
    this.flapPath.close();

    canvas.save();
    canvas.clipPath(this.flapPath, drawing.ClipOp.INTERSECT, true);
    const matteBackSolid = blendArgbRgb(
      bgSolid,
      hex6ToArgbInt(palette.backBaseHex, 255),
      isDark ? 0.28 : 0.52,
    );
    this.fillBrush.setShaderEffect(null);
    this.fillBrush.setColor(matteBackSolid);
    this.fillBrush.setAlpha(255);
    canvas.attachBrush(this.fillBrush);
    canvas.drawPath(this.flapPath);
    canvas.detachBrush();

    const r00 = 1 - 2 * nx * nx;
    const r01 = -2 * nx * ny;
    const r10 = r01;
    const r11 = 1 - 2 * ny * ny;
    const dotMid = midX * nx + midY * ny;
    const tx = 2 * dotMid * nx;
    const ty = 2 * dotMid * ny;
    this.reflectValues[0] = r00;
    this.reflectValues[1] = r01;
    this.reflectValues[2] = tx;
    this.reflectValues[3] = r10;
    this.reflectValues[4] = r11;
    this.reflectValues[5] = ty;
    this.reflectValues[6] = 0;
    this.reflectValues[7] = 0;
    this.reflectValues[8] = 1;
    this.reflectMatrix.setMatrix(this.reflectValues);

    if (frontPm !== null) {
      canvas.save();
      canvas.concatMatrix(this.reflectMatrix);
      canvas.drawImageRect(frontPm, fullRect, this.linearSampling);
      canvas.restore();

      const veilAlpha = isDark ? 0xEF : 0xF0;
      const veilColor = (((veilAlpha & 0xFF) << 24) | (matteBackSolid & 0xFFFFFF)) >>> 0;
      this.fillBrush.setShaderEffect(null);
      this.fillBrush.setColor(veilColor);
      this.fillBrush.setAlpha(veilAlpha);
      canvas.attachBrush(this.fillBrush);
      canvas.drawPath(this.flapPath);
      canvas.detachBrush();
      this.fillBrush.setAlpha(255);
    }

    // Uncoated paper-fiber tooth & micro-fibers moving in reflected page space
    const grainShader = this.getPaperGrainShader(isDark, dprX);
    if (grainShader !== null) {
      canvas.save();
      canvas.concatMatrix(this.reflectMatrix);
      this.shaderBrush.setAlpha(255);
      this.shaderBrush.setShaderEffect(grainShader);
      canvas.attachBrush(this.shaderBrush);
      canvas.drawRect(fullRect);
      canvas.detachBrush();
      this.shaderBrush.setShaderEffect(null);
      canvas.restore();
    }

    // Broad 5-stop matte diffuse lighting (zero sharp white plastic specular band)
    const backSpan = Math.max(22 * dprX, dist * 0.56);
    const diffR = isDark ? 0x40 : 0xFF;
    const diffG = isDark ? 0x42 : 0xF8;
    const diffB = isDark ? 0x48 : 0xEE;
    const warmShR = isDark ? 0 : 0x24;
    const warmShG = isDark ? 0 : 0x1C;
    const warmShB = isDark ? 0 : 0x14;
    this.gradStartPt.x = midX;
    this.gradStartPt.y = midY;
    this.gradEndPt.x = midX - nx * backSpan;
    this.gradEndPt.y = midY - ny * backSpan;
    this.curlBack5Colors[0] = argbBytes(isDark ? 82 : 41, shadowR, shadowG, shadowB);
    this.curlBack5Colors[1] = argbBytes(isDark ? 36 : 19, shadowR, shadowG, shadowB);
    this.curlBack5Colors[2] = argbBytes(isDark ? 6 : 9, diffR, diffG, diffB);
    this.curlBack5Colors[3] = argbBytes(isDark ? 15 : 9, warmShR, warmShG, warmShB);
    this.curlBack5Colors[4] = argbBytes(isDark ? 46 : 24, shadowR, shadowG, shadowB);
    const backShader = drawing.ShaderEffect.createLinearGradient(
      this.gradStartPt,
      this.gradEndPt,
      this.curlBack5Colors,
      drawing.TileMode.CLAMP,
      this.curlBackMatteStops,
    );
    this.shaderBrush.setAlpha(255);
    this.shaderBrush.setShaderEffect(backShader);
    canvas.attachBrush(this.shaderBrush);
    canvas.drawPath(this.flapPath);
    canvas.detachBrush();
    this.shaderBrush.setShaderEffect(null);
    canvas.restore();
  }

  private drawSingleColumnBoundedRollSimulation(
    canvas: drawing.Canvas,
    alignedW: number,
    alignedH: number,
    dprX: number,
    fromPm: image.PixelMap | null,
    fromSampling: drawing.SamplingOptions,
    toPm: image.PixelMap,
    toSampling: drawing.SamplingOptions,
    turningNext: boolean,
    progress: number,
    tiltRatio: number,
    palette: TxtThemePalette,
    bgSolid: number,
  ): void {
    this.fullRect.left = 0;
    this.fullRect.top = 0;
    this.fullRect.right = alignedW;
    this.fullRect.bottom = alignedH;
    const fullRect = this.fullRect;
    const geom: SingleColumnRollGeometry = computeSingleColumnRollGeometry(
      alignedW,
      alignedH,
      progress,
      turningNext,
      tiltRatio,
    );
    if (!geom.valid) {
      canvas.drawColor(bgSolid);
      const pm = progress >= 0.5 ? toPm : fromPm;
      const samp = progress >= 0.5 ? toSampling : fromSampling;
      if (pm !== null) {
        canvas.drawImageRect(pm, fullRect, samp);
      }
      return;
    }

    const isDark = isPaletteDark(palette);
    const shadowR = isDark ? 0 : 26;
    const shadowG = isDark ? 0 : 22;
    const shadowB = isDark ? 0 : 18;
    const sinP = geom.sinP;
    const fade = clampNum(1 - progress * 0.40, 0.22, 1.0);
    const rollW = Math.max(1, geom.maxRollW);
    const nx = geom.normalX;
    const ny = geom.normalY;

    // 1. Base full-screen layer:
    //    - NEXT: `to` sits underneath `[0, W]`, `from` clipped left of crease
    //    - PREV: `from` sits underneath `[0, W]`, `to` (prev page) clipped left of crease (EXPOSED FROM FRAME 1!)
    canvas.drawColor(bgSolid);
    if (turningNext) {
      canvas.drawImageRect(toPm, fullRect, toSampling);
    } else if (fromPm !== null) {
      canvas.drawImageRect(fromPm, fullRect, fromSampling);
    }

    // Left-of-crease path (`flatPath`)
    this.flatPath.reset();
    this.flatPath.moveTo(0, 0);
    this.flatPath.lineTo(geom.creaseTopX, 0);
    this.flatPath.quadTo(geom.creaseCtrlX, geom.creaseArchY, geom.creaseBotX, alignedH);
    this.flatPath.lineTo(0, alignedH);
    this.flatPath.close();

    // Right-of-crease path (`liftedPath`)
    this.liftedPath.reset();
    this.liftedPath.moveTo(geom.creaseTopX, 0);
    this.liftedPath.lineTo(alignedW, 0);
    this.liftedPath.lineTo(alignedW, alignedH);
    this.liftedPath.lineTo(geom.creaseBotX, alignedH);
    this.liftedPath.quadTo(geom.creaseCtrlX, geom.creaseArchY, geom.creaseTopX, 0);
    this.liftedPath.close();

    // 2. Left-of-crease page (`from` when NEXT; `to` / prev page when PREV)
    const leftPm = turningNext ? fromPm : toPm;
    const leftSampling = turningNext ? fromSampling : toSampling;
    if (leftPm !== null) {
      canvas.save();
      canvas.clipPath(this.flatPath, drawing.ClipOp.INTERSECT, true);
      canvas.drawImageRect(leftPm, fullRect, leftSampling);
      canvas.restore();
    }

    // 3. Fold-normal-aligned crisp-to-soft cast shadow + delicate contact occlusion on revealed page
    const castW = Math.max(10 * dprX, Math.min(Math.max(24 * dprX, alignedW * 0.068), Math.max(16 * dprX, rollW * 0.52)) * (0.45 + 0.55 * sinP));
    const nearW = Math.max(3 * dprX, Math.min(alignedW * 0.016, rollW * 0.12));
    const creaseBaseA = isDark ? 0x52 : 0x30;
    const nearBaseA = isDark ? 0x46 : 0x26;
    const creaseA = Math.round(creaseBaseA * fade * (0.35 + 0.65 * sinP));
    const nearA = Math.round(nearBaseA * fade * (0.35 + 0.65 * sinP));

    if (turningNext) {
      canvas.save();
      canvas.clipPath(this.liftedPath, drawing.ClipOp.INTERSECT, true);
      this.drawEasedFiveStopShadowRgb(
        canvas, this.liftedPath,
        geom.creaseMidX, geom.creaseArchY,
        geom.creaseMidX + nx * castW, geom.creaseArchY + ny * castW,
        creaseA, shadowR, shadowG, shadowB,
      );
      this.drawNearCreaseShadowRgb(
        canvas, this.liftedPath,
        geom.creaseMidX, geom.creaseArchY,
        geom.creaseMidX + nx * nearW, geom.creaseArchY + ny * nearW,
        nearA, shadowR, shadowG, shadowB,
      );
      canvas.restore();
    } else {
      const prevCreaseA = Math.round(creaseA * 0.72);
      const prevNearA = Math.round(nearA * 0.65);
      canvas.save();
      canvas.clipPath(this.flatPath, drawing.ClipOp.INTERSECT, true);
      this.drawEasedFiveStopShadowRgb(
        canvas, this.flatPath,
        geom.creaseMidX, geom.creaseArchY,
        geom.creaseMidX - nx * castW, geom.creaseArchY - ny * castW,
        prevCreaseA, shadowR, shadowG, shadowB,
      );
      this.drawNearCreaseShadowRgb(
        canvas, this.flatPath,
        geom.creaseMidX, geom.creaseArchY,
        geom.creaseMidX - nx * nearW, geom.creaseArchY - ny * nearW,
        prevNearA, shadowR, shadowG, shadowB,
      );
      canvas.restore();
    }

    // 4. Floating outer free-edge subtle drop shadow on flat page
    const edgeW = Math.max(8 * dprX, Math.min(alignedW * 0.042, rollW * 0.26) * (0.45 + 0.55 * sinP));
    const edgeA = Math.round((isDark ? 0x2A : 0x16) * fade * (0.40 + 0.60 * sinP));
    if (edgeW > 0.5 && edgeA > 0) {
      const outerSign = geom.rollDir;
      const shiftX = outerSign * nx * edgeW;
      const shiftY = outerSign * ny * edgeW;
      this.scratchPath.reset();
      this.scratchPath.moveTo(geom.outerTopX, 0);
      this.scratchPath.quadTo(geom.outerCtrlX, geom.outerArchY, geom.outerBotX, alignedH);
      this.scratchPath.lineTo(geom.outerBotX + shiftX, alignedH + shiftY);
      this.scratchPath.quadTo(geom.outerCtrlX + shiftX, geom.outerArchY + shiftY, geom.outerTopX + shiftX, shiftY);
      this.scratchPath.close();
      const clipTarget = turningNext ? this.flatPath : this.liftedPath;
      canvas.save();
      canvas.clipPath(clipTarget, drawing.ClipOp.INTERSECT, true);
      this.drawEasedFiveStopShadowRgb(
        canvas,
        this.scratchPath,
        geom.outerMidX,
        geom.outerArchY,
        geom.outerMidX + shiftX,
        geom.outerArchY + shiftY,
        edgeA,
        shadowR,
        shadowG,
        shadowB,
      );
      canvas.restore();
    }

    // 5. Curled paper back with subtle mirrored ink bleed-through + soft cylindrical lighting (100% opaque, zero saveLayer)
    this.flapPath.reset();
    this.flapPath.moveTo(geom.creaseTopX, 0);
    this.flapPath.quadTo(geom.creaseCtrlX, geom.creaseArchY, geom.creaseBotX, alignedH);
    this.flapPath.lineTo(geom.outerBotX, alignedH);
    this.flapPath.quadTo(geom.outerCtrlX, geom.outerArchY, geom.outerTopX, 0);
    this.flapPath.close();

    canvas.save();
    canvas.clipPath(this.flapPath, drawing.ClipOp.INTERSECT, true);
    // 5a. Opaque paper base guarantees zero transparent edge holes
    this.fillBrush.setShaderEffect(null);
    this.fillBrush.setColor(bgSolid);
    this.fillBrush.setAlpha(255);
    canvas.attachBrush(this.fillBrush);
    canvas.drawPath(this.flapPath);
    canvas.detachBrush();

    // 5b. Mirrored lifted page reflected across the tilted crease axis
    if (leftPm !== null) {
      const dotM = geom.creaseMidX * nx + geom.creaseArchY * ny;
      this.reflectValues[0] = 1 - 2 * nx * nx;
      this.reflectValues[1] = -2 * nx * ny;
      this.reflectValues[2] = 2 * dotM * nx;
      this.reflectValues[3] = -2 * ny * nx;
      this.reflectValues[4] = 1 - 2 * ny * ny;
      this.reflectValues[5] = 2 * dotM * ny;
      this.reflectValues[6] = 0;
      this.reflectValues[7] = 0;
      this.reflectValues[8] = 1;
      this.reflectMatrix.setMatrix(this.reflectValues);
      canvas.save();
      canvas.concatMatrix(this.reflectMatrix);
      canvas.drawImageRect(leftPm, fullRect, this.linearSampling);
      canvas.restore();
    }

    // 5c. Matte uncoated paper-fiber veil so mirrored ink softly bleeds through reverse paper
    const matteBackSolid = blendArgbRgb(
      bgSolid,
      hex6ToArgbInt(palette.backBaseHex, 255),
      isDark ? 0.28 : 0.52,
    );
    const veilAlpha = isDark ? 0xEC : 0xEA;
    const veilColor = (((veilAlpha & 0xFF) << 24) | (matteBackSolid & 0xFFFFFF)) >>> 0;
    this.fillBrush.setShaderEffect(null);
    this.fillBrush.setColor(veilColor);
    this.fillBrush.setAlpha(veilAlpha);
    canvas.attachBrush(this.fillBrush);
    canvas.drawPath(this.flapPath);
    canvas.detachBrush();
    this.fillBrush.setAlpha(255);

    const rollGrainShader = this.getPaperGrainShader(isDark, dprX);
    if (rollGrainShader !== null) {
      canvas.save();
      if (leftPm !== null) {
        canvas.concatMatrix(this.reflectMatrix);
      }
      this.shaderBrush.setAlpha(255);
      this.shaderBrush.setShaderEffect(rollGrainShader);
      canvas.attachBrush(this.shaderBrush);
      canvas.drawRect(fullRect);
      canvas.detachBrush();
      this.shaderBrush.setShaderEffect(null);
      canvas.restore();
    }

    // 5d. Fold-normal-aligned matte diffuse crease-bend shading (no sharp white plastic stripe)
    const flapCreaseA = Math.round((isDark ? 0x30 : 0x1E) * fade * (0.45 + 0.55 * sinP));
    const hlPeak = isDark ? 0.025 : 0.045;
    const hlMaxA = Math.round(hlPeak * fade * (0.40 + 0.60 * sinP) * 255);
    const diffR = isDark ? 0x40 : 0xFF;
    const diffG = isDark ? 0x42 : 0xF8;
    const diffB = isDark ? 0x48 : 0xEE;
    const midShadeA = Math.round(flapCreaseA * 0.14);
    const outerShadeA = Math.round(flapCreaseA * 0.26);
    this.gradStartPt.x = geom.creaseMidX;
    this.gradStartPt.y = geom.creaseArchY;
    this.gradEndPt.x = geom.creaseMidX + geom.rollDir * nx * rollW;
    this.gradEndPt.y = geom.creaseArchY + geom.rollDir * ny * rollW;
    this.cyl7Colors[0] = argbBytes(flapCreaseA, shadowR, shadowG, shadowB);
    this.cyl7Colors[1] = argbBytes(Math.round(flapCreaseA * 0.34), shadowR, shadowG, shadowB);
    this.cyl7Colors[2] = argbBytes(hlMaxA, diffR, diffG, diffB);
    this.cyl7Colors[3] = argbBytes(Math.round(hlMaxA * 0.42), diffR, diffG, diffB);
    this.cyl7Colors[4] = 0;
    this.cyl7Colors[5] = argbBytes(midShadeA, shadowR, shadowG, shadowB);
    this.cyl7Colors[6] = argbBytes(outerShadeA, shadowR, shadowG, shadowB);
    const cylShader = drawing.ShaderEffect.createLinearGradient(
      this.gradStartPt,
      this.gradEndPt,
      this.cyl7Colors,
      drawing.TileMode.CLAMP,
      CYLINDER_SEVEN_STOPS,
    );
    this.shaderBrush.setAlpha(255);
    this.shaderBrush.setShaderEffect(cylShader);
    canvas.attachBrush(this.shaderBrush);
    canvas.drawPath(this.flapPath);
    canvas.detachBrush();
    this.shaderBrush.setShaderEffect(null);
    canvas.restore();

    // Ultra-delicate curved paper outer edge rim
    this.edgePen.setColor(isDark ? argbBytes(0x1A, 255, 255, 255) : argbBytes(0x12, 0, 0, 0));
    this.edgePen.setStrokeWidth(Math.max(0.7, dprX * 0.55));
    this.scratchPath.reset();
    this.scratchPath.moveTo(geom.outerTopX, 0);
    this.scratchPath.quadTo(geom.outerCtrlX, geom.outerArchY, geom.outerBotX, alignedH);
    canvas.attachPen(this.edgePen);
    canvas.drawPath(this.scratchPath);
    canvas.detachPen();
  }

  /**
   * Dual-column center-spine hinged two-phase simulation (`spineX = W * 0.5`):
   * - Stationary base: Left = L1, Right = R2
   * - Phase 1 (p ∈ [0, 0.5]): hinge flips current inner page inward toward spine
   * - Phase 2 (p ∈ (0.5, 1.0]): hinge unfolds destination opposite page outward from spine
   * - Rendered with `SPINE_SLICE_COUNT = 20` vertical strips (zero `saveLayer`, alpha = 255)
   */
  private drawDualColumnSpineSimulation(
    canvas: drawing.Canvas,
    alignedW: number,
    alignedH: number,
    dprX: number,
    fromPm: image.PixelMap | null,
    fromSampling: drawing.SamplingOptions,
    toPm: image.PixelMap,
    toSampling: drawing.SamplingOptions,
    turningNext: boolean,
    progress: number,
    tiltRatio: number,
    palette: TxtThemePalette,
    _bgSolid: number,
  ): void {
    const mesh: DualSpineSoftPageMeshResult = computeDualSpineSoftPageMesh(
      alignedW,
      alignedH,
      progress,
      turningNext,
      tiltRatio,
      this.meshVerts,
      this.meshColors,
      this.meshOuterX,
      this.meshOuterY,
    );
    const spineX = mesh.spineX;
    const sinLift = mesh.sinLift;
    const isDark = isPaletteDark(palette);
    const shadowRgb = isDark ? 0 : 17;

    // 1. Stationary base plate (`left = L1`, `right = R2`), exact resting halves untouched
    const leftBasePm = mesh.leftBaseUseFrom ? fromPm : toPm;
    const leftBaseSamp = mesh.leftBaseUseFrom ? fromSampling : toSampling;
    const rightBasePm = mesh.rightBaseUseFrom ? fromPm : toPm;
    const rightBaseSamp = mesh.rightBaseUseFrom ? fromSampling : toSampling;

    if (leftBasePm !== null) {
      this.baseSrcRect.left = 0;
      this.baseSrcRect.top = 0;
      this.baseSrcRect.right = spineX;
      this.baseSrcRect.bottom = alignedH;
      this.baseDstRect.left = 0;
      this.baseDstRect.top = 0;
      this.baseDstRect.right = spineX;
      this.baseDstRect.bottom = alignedH;
      canvas.drawImageRectWithSrc(leftBasePm, this.baseSrcRect, this.baseDstRect, leftBaseSamp);
    }
    if (rightBasePm !== null) {
      this.baseSrcRect.left = spineX;
      this.baseSrcRect.top = 0;
      this.baseSrcRect.right = alignedW;
      this.baseSrcRect.bottom = alignedH;
      this.baseDstRect.left = spineX;
      this.baseDstRect.top = 0;
      this.baseDstRect.right = alignedW;
      this.baseDstRect.bottom = alignedH;
      canvas.drawImageRectWithSrc(rightBasePm, this.baseSrcRect, this.baseDstRect, rightBaseSamp);
    }

    // 2. Curved contour cast shadow hugging exact projected 3D outer edge (clipped strictly to active half)
    const leafPm = mesh.leafUseFrom ? fromPm : toPm;
    const outX = mesh.outerEdgeX;
    const outY = mesh.outerEdgeY;
    const dirSign = mesh.leafOnRight ? 1 : -1;
    const clipL = mesh.leafOnRight ? spineX : 0;
    const clipR = mesh.leafOnRight ? alignedW : spineX;

    canvas.save();
    this.baseDstRect.left = clipL;
    this.baseDstRect.top = 0;
    this.baseDstRect.right = clipR;
    this.baseDstRect.bottom = alignedH;
    canvas.clipRect(this.baseDstRect, drawing.ClipOp.INTERSECT, false);

    if (sinLift > 0.005) {
      const shadowEnv = sinLift;
      const heightRatio = Math.min(1, mesh.maxLiftZ / Math.max(1, mesh.halfW * 0.42));
      const shadowW = Math.max(10 * dprX, Math.min(mesh.halfW * 0.32, 72 * dprX) * (0.20 + 0.80 * heightRatio));
      const castA = Math.round((isDark ? 0x56 : 0x36) * shadowEnv);
      const nearW = Math.max(4 * dprX, Math.min(mesh.halfW * 0.055, 14 * dprX));
      const nearA = Math.round((isDark ? 0x2C : 0x1B) * shadowEnv);
      if (castA > 0) {
        const midEdgeX = outX[Math.floor(SPINE_MESH_ROWS * 0.5)];
        this.scratchPath.reset();
        this.scratchPath.moveTo(outX[0], Math.max(-4, outY[0]));
        for (let r = 1; r <= SPINE_MESH_ROWS; r++) {
          this.scratchPath.lineTo(outX[r], outY[r]);
        }
        for (let r = SPINE_MESH_ROWS; r >= 0; r--) {
          this.scratchPath.lineTo(outX[r] + dirSign * shadowW, outY[r]);
        }
        this.scratchPath.close();
        this.drawEasedFiveStopShadowRgb(
          canvas,
          this.scratchPath,
          midEdgeX,
          0,
          midEdgeX + dirSign * shadowW,
          0,
          castA,
          shadowRgb,
          shadowRgb,
          shadowRgb,
        );
        if (nearA > 0) {
          this.drawNearCreaseShadowRgb(
            canvas,
            this.scratchPath,
            midEdgeX,
            0,
            midEdgeX + dirSign * nearW,
            0,
            nearA,
            shadowRgb,
            shadowRgb,
            shadowRgb,
          );
        }
      }
    }

    // 3. Single hardware-accelerated 3D soft-paper mesh call (`alpha = 255`, zero slice seams)
    if (leafPm !== null) {
      this.fillBrush.setShaderEffect(null);
      this.fillBrush.setColor(0xFFFFFFFF);
      this.fillBrush.setAlpha(255);
      canvas.attachBrush(this.fillBrush);
      canvas.drawPixelMapMesh(
        leafPm,
        SPINE_MESH_FULL_COLS,
        SPINE_MESH_ROWS,
        this.meshVerts,
        0,
        this.meshColors,
        0,
      );
      canvas.detachBrush();

      // Soft translucent specular crest highlight following lifted paper arch (works on all 4 themes including OLED Dark)
      if (sinLift > 0.02) {
        const midEdgeX = outX[Math.floor(SPINE_MESH_ROWS * 0.5)];
        const crestSpan = Math.max(12 * dprX, Math.abs(midEdgeX - spineX));
        const crestCenterX = spineX + dirSign * crestSpan * 0.42;
        const crestHalfW = Math.max(10 * dprX, crestSpan * 0.34);
        const hlA = Math.round((isDark ? 0.045 : 0.13) * sinLift * 255);
        if (hlA > 0) {
          this.crestGradColors[0] = 0;
          this.crestGradColors[1] = argbBytes(hlA, 255, 255, 255);
          this.crestGradColors[2] = 0;
          const crestShader = drawing.ShaderEffect.createLinearGradient(
            { x: crestCenterX - crestHalfW, y: 0 },
            { x: crestCenterX + crestHalfW, y: 0 },
            this.crestGradColors,
            drawing.TileMode.CLAMP,
            CREST_HIGHLIGHT_STOPS,
          );
          this.scratchPath.reset();
          this.scratchPath.moveTo(spineX, 0);
          for (let r = 0; r <= SPINE_MESH_ROWS; r++) {
            this.scratchPath.lineTo(outX[r], outY[r]);
          }
          this.scratchPath.lineTo(spineX, alignedH);
          this.scratchPath.close();
          this.shaderBrush.setAlpha(255);
          this.shaderBrush.setShaderEffect(crestShader);
          canvas.attachBrush(this.shaderBrush);
          canvas.drawPath(this.scratchPath);
          canvas.detachBrush();
          this.shaderBrush.setShaderEffect(null);
        }

        // Delicate curved paper-thickness outer edge rim
        this.edgePen.setColor(isDark ? argbBytes(0x16, 255, 255, 255) : argbBytes(0x10, 0, 0, 0));
        this.edgePen.setStrokeWidth(Math.max(0.7, dprX * 0.60));
        this.scratchPath.reset();
        this.scratchPath.moveTo(outX[0], outY[0]);
        for (let r = 1; r <= SPINE_MESH_ROWS; r++) {
          this.scratchPath.lineTo(outX[r], outY[r]);
        }
        canvas.attachPen(this.edgePen);
        canvas.drawPath(this.scratchPath);
        canvas.detachPen();
      }
    }

    canvas.restore();

    // 4. Incremental center book-spine gutter deepening only (static spreads already bake 1x basePeak,
    //    so adding only `sinLift`-weighted extra alpha avoids the 1x -> 2x pop-in on frame 1)
    const basePeak = computeCenterSpinePeakAlpha(isDark, palette.wireValue);
    const extraPeak = Math.min(0.14, basePeak * 0.62 * sinLift);
    const pA = Math.round(extraPeak * 255);
    if (pA > 0) {
      const gutterW = Math.max(14, BOOK_SPINE_GUTTER_WIDTH_VP * dprX);
      const halfG = gutterW * 0.5;
      const sA = Math.round(pA * 0.42);
      this.spineGradColors[0] = 0;
      this.spineGradColors[1] = argbBytes(sA, shadowRgb, shadowRgb, shadowRgb);
      this.spineGradColors[2] = argbBytes(pA, shadowRgb, shadowRgb, shadowRgb);
      this.spineGradColors[3] = argbBytes(sA, shadowRgb, shadowRgb, shadowRgb);
      this.spineGradColors[4] = 0;
      const spineShader = drawing.ShaderEffect.createLinearGradient(
        { x: spineX - halfG, y: 0 },
        { x: spineX + halfG, y: 0 },
        this.spineGradColors,
        drawing.TileMode.CLAMP,
        SPINE_GUTTER_STOPS,
      );
      this.shaderBrush.setAlpha(255);
      this.shaderBrush.setShaderEffect(spineShader);
      canvas.attachBrush(this.shaderBrush);
      canvas.drawRect(spineX - halfG, 0, spineX + halfG, alignedH);
      canvas.detachBrush();
      this.shaderBrush.setShaderEffect(null);
    }
  }

  private fillShadow5ColorsRgb(maxAlphaByte: number, r: number, g: number, b: number): void {
    this.shadow5Colors[0] = argbBytes(maxAlphaByte, r, g, b);
    this.shadow5Colors[1] = argbBytes(Math.round(maxAlphaByte * 0.58), r, g, b);
    this.shadow5Colors[2] = argbBytes(Math.round(maxAlphaByte * 0.24), r, g, b);
    this.shadow5Colors[3] = argbBytes(Math.round(maxAlphaByte * 0.06), r, g, b);
    this.shadow5Colors[4] = 0;
  }

  private drawEasedFiveStopShadowRgb(
    canvas: drawing.Canvas,
    path: drawing.Path,
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    maxAlphaByte: number,
    r: number,
    g: number,
    b: number
  ): void {
    if (maxAlphaByte <= 0) {
      return;
    }
    this.gradStartPt.x = x0;
    this.gradStartPt.y = y0;
    this.gradEndPt.x = x1;
    this.gradEndPt.y = y1;
    this.fillShadow5ColorsRgb(maxAlphaByte, r, g, b);
    const shader = drawing.ShaderEffect.createLinearGradient(
      this.gradStartPt,
      this.gradEndPt,
      this.shadow5Colors,
      drawing.TileMode.CLAMP,
      EASED_GRAD_STOPS
    );
    this.shaderBrush.setAlpha(255);
    this.shaderBrush.setShaderEffect(shader);
    canvas.attachBrush(this.shaderBrush);
    canvas.drawPath(path);
    canvas.detachBrush();
    this.shaderBrush.setShaderEffect(null);
  }

  private drawNearCreaseShadowRgb(
    canvas: drawing.Canvas,
    path: drawing.Path,
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    maxAlphaByte: number,
    r: number,
    g: number,
    b: number
  ): void {
    if (maxAlphaByte <= 0) {
      return;
    }
    this.gradStartPt.x = x0;
    this.gradStartPt.y = y0;
    this.gradEndPt.x = x1;
    this.gradEndPt.y = y1;
    this.near3Colors[0] = argbBytes(maxAlphaByte, r, g, b);
    this.near3Colors[1] = argbBytes(Math.round(maxAlphaByte * 0.32), r, g, b);
    this.near3Colors[2] = 0;
    const shader = drawing.ShaderEffect.createLinearGradient(
      this.gradStartPt,
      this.gradEndPt,
      this.near3Colors,
      drawing.TileMode.CLAMP,
      NEAR_CREASE_STOPS
    );
    this.shaderBrush.setAlpha(255);
    this.shaderBrush.setShaderEffect(shader);
    canvas.attachBrush(this.shaderBrush);
    canvas.drawPath(path);
    canvas.detachBrush();
    this.shaderBrush.setShaderEffect(null);
  }
}

export class DualColumnNodeController extends NodeController {
  private rootNode: FrameNode | null = null;
  readonly renderNode: DualColumnRenderNode = new DualColumnRenderNode();
  private onResizedCb: ((widthVp: number, heightVp: number) => void) | null = null;
  private widthVp: number = 0;
  private heightVp: number = 0;

  setOnResized(cb: ((widthVp: number, heightVp: number) => void) | null): void {
    this.onResizedCb = cb;
  }

  setOnPixelSizeObserved(cb: ((wPx: number, hPx: number) => void) | null): void {
    this.renderNode.setOnPixelSizeObserved(cb);
  }

  getSizeVp(): [number, number] {
    return [this.widthVp, this.heightVp];
  }

  makeNode(uiContext: UIContext): FrameNode | null {
    if (this.rootNode === null) {
      this.rootNode = new FrameNode(uiContext);
      const containerRender = this.rootNode.getRenderNode();
      if (containerRender !== null) {
        containerRender.clipToFrame = true;
        containerRender.appendChild(this.renderNode);
      }
    }
    return this.rootNode;
  }

  aboutToResize(size: Size): void {
    const w = Number.isFinite(size.width) && size.width > 0 ? size.width : 0;
    const h = Number.isFinite(size.height) && size.height > 0 ? size.height : 0;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.syncViewportSize(w, h);
    if (this.onResizedCb !== null) {
      this.onResizedCb(w, h);
    }
    this.renderNode.invalidate();
  }

  syncViewportSize(widthVp: number, heightVp: number): void {
    if (widthVp <= 0 || heightVp <= 0) {
      return;
    }
    this.widthVp = widthVp;
    this.heightVp = heightVp;
    this.renderNode.frame = { x: 0, y: 0, width: widthVp, height: heightVp };
  }

  updateFrameState(state: DualColumnCurlFrameState): void {
    this.renderNode.updateState(state);
  }

  clearFrame(): void {
    this.renderNode.updateState(null);
  }

  dispose(): void {
    this.renderNode.setOnPixelSizeObserved(null);
    this.renderNode.updateState(null);
    this.onResizedCb = null;
    this.rootNode = null;
  }
}
