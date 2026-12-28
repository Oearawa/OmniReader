import {
  TextMeasurer,
} from 'engine_reader';
import {
  CustomThemeRecord,
  ReaderPageTurnMode,
  ReaderThemeMode,
  evaluateCubicBezier,
  normalizeHex6,
  resolveActiveCustomTheme,
} from 'core_model';

const MAX_MEASURER_CHAR_CACHE = 4096;
const ARKUI_TEXT_MEASURE_SAFETY = 1.03;

export class CanvasTextMeasurer implements TextMeasurer {
  readonly lineHeightPx: number;
  private readonly ctx: CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D;
  private readonly fontSizeVp: number;
  private readonly fontFamilyCss: string;
  private readonly charWidthCache: Map<string, number> = new Map<string, number>();

  constructor(
    ctx: CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D,
    fontSizeVp: number,
    fontFamilyCss: string = 'sans-serif'
  ) {
    this.ctx = ctx;
    this.fontSizeVp = fontSizeVp;
    this.fontFamilyCss = fontFamilyCss;
    this.lineHeightPx = fontSizeVp * 1.25;
  }

  measureCharWidth(ch: string): number {
    const cached = this.charWidthCache.get(ch);
    if (cached !== undefined) {
      return cached;
    }
    this.ctx.font = `${this.fontSizeVp}vp ${this.fontFamilyCss}`;
    const raw = this.ctx.measureText(ch).width;
    const width = raw > 0 ? raw * ARKUI_TEXT_MEASURE_SAFETY : this.fontSizeVp;
    if (this.charWidthCache.size >= MAX_MEASURER_CHAR_CACHE) {
      this.charWidthCache.clear();
    }
    this.charWidthCache.set(ch, width);
    return width;
  }

  measureTextWidth(text: string): number {
    this.ctx.font = `${this.fontSizeVp}vp ${this.fontFamilyCss}`;
    const raw = this.ctx.measureText(text).width;
    return raw > 0 ? raw * ARKUI_TEXT_MEASURE_SAFETY : 0;
  }
}

export interface TxtThemePalette {
  wireValue: ReaderThemeMode;
  label: string;
  bgHex: string;
  textHex: string;
  metaHex: string;
  dividerHex: string;
  backHighlightHex: string;
  backBaseHex: string;
  isDark?: boolean;
}

const PALETTE_LIGHT: TxtThemePalette = {
  wireValue: 'light',
  label: '浅色',
  bgHex: '#FFFFFF',
  textHex: '#1F1F1F',
  metaHex: '#8A8D93',
  dividerHex: '#E5E7EB',
  backHighlightHex: '#F9FAFB',
  backBaseHex: '#E5E7EB',
};

const PALETTE_SEPIA: TxtThemePalette = {
  wireValue: 'sepia',
  label: '护眼',
  bgHex: '#F5EFE4',
  textHex: '#2C261E',
  metaHex: '#8A7F6E',
  dividerHex: '#DCD3C4',
  backHighlightHex: '#FAF6EE',
  backBaseHex: '#EBE2D3',
};

const PALETTE_GREEN: TxtThemePalette = {
  wireValue: 'green',
  label: '浅绿',
  bgHex: '#CBE6CE',
  textHex: '#1E2E22',
  metaHex: '#5E7563',
  dividerHex: '#B4D4B8',
  backHighlightHex: '#D9EEDC',
  backBaseHex: '#BDDABD',
};

const PALETTE_DARK: TxtThemePalette = {
  wireValue: 'dark',
  label: '深色',
  bgHex: '#191A1C',
  textHex: '#A6AAB0',
  metaHex: '#6C6F76',
  dividerHex: '#2B2D30',
  backHighlightHex: '#242629',
  backBaseHex: '#1E2023',
  isDark: true,
};

function blendHex6(baseHex: string, overlayHex: string, t: number): string {
  const b = Number.parseInt(baseHex.slice(1), 16);
  const o = Number.parseInt(overlayHex.slice(1), 16);
  const clampT = Math.max(0, Math.min(1, t));
  const r = Math.max(0, Math.min(255, Math.round(((b >> 16) & 0xff) + (((o >> 16) & 0xff) - ((b >> 16) & 0xff)) * clampT)));
  const g = Math.max(0, Math.min(255, Math.round(((b >> 8) & 0xff) + (((o >> 8) & 0xff) - ((b >> 8) & 0xff)) * clampT)));
  const bl = Math.max(0, Math.min(255, Math.round((b & 0xff) + ((o & 0xff) - (b & 0xff)) * clampT)));
  const toHex = (n: number): string => n.toString(16).padStart(2, '0').toUpperCase();
  return `#${toHex(r)}${toHex(g)}${toHex(bl)}`;
}

export function upsertCustomThemeInList(
  existing: CustomThemeRecord[],
  record: CustomThemeRecord
): CustomThemeRecord[] {
  const next: CustomThemeRecord[] = existing.filter(
    (item: CustomThemeRecord): boolean => item.themeId !== record.themeId
  );
  next.unshift(record);
  return next;
}

export function resolveTxtThemePalette(
  mode: ReaderThemeMode,
  customThemes: CustomThemeRecord[] = []
): TxtThemePalette {
  const matchedCustom = resolveActiveCustomTheme(mode, customThemes);
  if (matchedCustom !== null) {
    const bgHex = normalizeHex6(matchedCustom.backgroundHex, '#F5EFE4');
    const textHex = normalizeHex6(matchedCustom.textHex, '#2C261E');
    const metaHex = normalizeHex6(matchedCustom.secondaryTextHex, '#8A7D6B');
    const dividerHex = blendHex6(bgHex, metaHex, 0.28);
    const backHighlightHex = matchedCustom.isDark
      ? blendHex6(bgHex, '#FFFFFF', 0.08)
      : blendHex6(bgHex, '#FFFFFF', 0.25);
    const backBaseHex = matchedCustom.isDark
      ? blendHex6(bgHex, '#000000', 0.14)
      : blendHex6(bgHex, '#000000', 0.07);
    return {
      wireValue: `custom:${matchedCustom.themeId}`,
      label: matchedCustom.name,
      bgHex,
      textHex,
      metaHex,
      dividerHex,
      backHighlightHex,
      backBaseHex,
      isDark: matchedCustom.isDark,
    };
  }
  if (mode === 'light') {
    return PALETTE_LIGHT;
  }
  if (mode === 'green') {
    return PALETTE_GREEN;
  }
  if (mode === 'dark') {
    return PALETTE_DARK;
  }
  return PALETTE_SEPIA;
}

export function resolveAuthoritativeViewportVp(
  canvasWidth: number,
  canvasHeight: number,
  windowWidthVp: number,
  windowHeightVp: number,
  currentBreakpoint: string
): [number, number] {
  if (canvasWidth > 0 && canvasHeight > 0) {
    return [canvasWidth, canvasHeight];
  }
  if (windowWidthVp > 0 && windowHeightVp > 0) {
    return [windowWidthVp, windowHeightVp];
  }
  return currentBreakpoint === 'lg' ? [900, 600] : [360, 800];
}

export function isPaletteDark(palette: TxtThemePalette): boolean {
  return palette.isDark === true || palette.wireValue === 'dark';
}

export function hexToRgba0(hex: string): string {
  const clean = hex.trim().replace(/^#/, '');
  let rgbHex = clean;
  if (clean.length === 8) {
    rgbHex = clean.substring(2, 8);
  } else if (clean.length === 3) {
    rgbHex = `${clean[0]}${clean[0]}${clean[1]}${clean[1]}${clean[2]}${clean[2]}`;
  }
  if (rgbHex.length !== 6) {
    return 'rgba(247,241,227,0)';
  }
  const r = Number.parseInt(rgbHex.substring(0, 2), 16);
  const g = Number.parseInt(rgbHex.substring(2, 4), 16);
  const b = Number.parseInt(rgbHex.substring(4, 6), 16);
  if (Number.isNaN(r) || Number.isNaN(g) || Number.isNaN(b)) {
    return 'rgba(247,241,227,0)';
  }
  return `rgba(${r},${g},${b},0)`;
}

export function computeFooterTitleMaxWidth(
  usableWidthVp: number,
  columnWidthVp: number,
  rightWidthVp: number,
  columnCount: number,
): number {
  const availableCap = Math.max(1, usableWidthVp - rightWidthVp - 12);
  const ratioCap = columnCount === 2 ? columnWidthVp * 0.85 : usableWidthVp * 0.60;
  return Math.min(availableCap, Math.max(1, ratioCap));
}

export interface MonotonicAnimStepResult {
  rawT: number;
  finished: boolean;
}

export function computeMonotonicAnimStep(
  elapsedMs: number,
  durationMs: number,
  hardTimeoutMs: number = 600
): MonotonicAnimStepResult {
  const safeDur = Math.max(16, durationMs);
  const safeTimeout = Math.max(16, hardTimeoutMs);
  const safeElapsed = Number.isFinite(elapsedMs) ? Math.max(0, elapsedMs) : safeTimeout;
  if (safeElapsed >= safeTimeout) {
    return { rawT: 1, finished: true };
  }
  const rawT = Math.max(0, Math.min(1, safeElapsed / safeDur));
  return { rawT, finished: rawT >= 1 };
}

export function easeSimulationReleaseProgress(rawT: number): number {
  if (!Number.isFinite(rawT) || rawT <= 0) {
    return 0;
  }
  if (rawT >= 1) {
    return 1;
  }
  // Velocity-matched pure deceleration curve (initial slope ~1.0x, zero frame-1 lunge)
  return Math.max(0, Math.min(1, evaluateCubicBezier(0.25, 0.25, 0.30, 1.0, rawT)));
}

export function computeSimulationReleaseDurationMs(
  remainingVisualVp: number,
  totalSpanVp: number,
  isCommit: boolean,
  releaseVelVpPerSec: number = 0
): number {
  const safeTotal = Math.max(1, totalSpanVp);
  const safeRem = Number.isFinite(remainingVisualVp) ? Math.max(0, Math.abs(remainingVisualVp)) : safeTotal;
  const ratio = Math.max(0, Math.min(1, safeRem / safeTotal));
  const velBoost = Number.isFinite(releaseVelVpPerSec)
    ? Math.max(0, Math.min(0.25, Math.abs(releaseVelVpPerSec) / 2800))
    : 0;
  const effectiveRatio = Math.max(0, Math.min(1, ratio * (1 - velBoost)));
  const minDur = isCommit ? 240 : 200;
  const maxDur = isCommit ? 320 : 280;
  return Math.max(minDur, Math.min(maxDur, Math.round(minDur + (maxDur - minDur) * effectiveRatio)));
}

export type SimulationGrabRegion = 'TOP' | 'MIDDLE' | 'BOTTOM';

export interface FoldPt {
  x: number;
  y: number;
}

export interface SimulationFoldGeometry {
  valid: boolean;
  mid: FoldPt;
  normal: FoldPt;
  span: number;
  flat: FoldPt[];
  lifted: FoldPt[];
  flap: FoldPt[];
}

export class SimulationCurlGestureState {
  private static readonly MODE_TRAJECTORY: number = 0;
  private static readonly MODE_DRAGGING: number = 1;
  private static readonly MODE_RELEASED: number = 2;

  private cornerMode: number = SimulationCurlGestureState.MODE_TRAJECTORY;
  private grabY: number = -1;
  private fingerX: number = 0;
  private fingerY: number = 0;
  private lastCornerX: number = 0;
  private lastCornerY: number = 0;
  private lastCornerProgress: number = -1;
  private releaseCornerX: number = 0;
  private releaseCornerY: number = 0;
  private releaseAnchorY: number = -1;
  private releaseProgress: number = 0;
  private releaseAnimT: number = -1;
  private releaseTargetCommit: boolean = true;
  private releaseTiltRatio: number = 0;
  private lastViewW: number = 0;
  private lastViewH: number = 0;
  private dragStartX: number = -1;
  private lastAnchorY: number = -1;
  private lockedAnchorTop: boolean = false;
  private readonly constrainScratch: number[] = [0, 0];
  private grabRegion: SimulationGrabRegion = 'MIDDLE';

  isReleased(): boolean {
    return this.cornerMode === SimulationCurlGestureState.MODE_RELEASED;
  }

  getReleaseCornerX(): number {
    return this.releaseCornerX;
  }

  getReleaseCornerY(): number {
    return this.releaseCornerY;
  }

  getLastCornerX(): number {
    return this.lastCornerX;
  }

  getLastCornerY(): number {
    return this.lastCornerY;
  }

  hasLastCorner(): boolean {
    return this.lastCornerProgress >= 0;
  }

  getReleaseAnimT(): number {
    return this.releaseAnimT;
  }

  isReleaseTargetCommit(): boolean {
    return this.releaseTargetCommit;
  }

  getAnchorCornerX(w: number, mirrored: boolean): number {
    return mirrored ? -1.02 * w : w;
  }

  getAnchorCornerY(h: number): number {
    if (this.grabY >= 0) {
      return Math.max(h * 0.08, Math.min(h * 0.92, this.grabY));
    }
    if (this.grabRegion === 'TOP') {
      return 0;
    }
    if (this.grabRegion === 'MIDDLE') {
      return h * 0.5;
    }
    return h;
  }

  getRemainingCancelDistance(w: number, h: number, mirrored: boolean): number {
    if (this.lastCornerProgress < 0) {
      return 0;
    }
    const ax = this.getAnchorCornerX(w, mirrored);
    const ay = this.getAnchorCornerY(h);
    return Math.hypot(this.lastCornerX - ax, this.lastCornerY - ay);
  }

  setReleaseAnimProgress(t: number): void {
    if (!Number.isFinite(t)) {
      return;
    }
    this.releaseAnimT = Math.max(0, Math.min(1, t));
  }

  beginGesture(startY: number, viewHeight: number): void {
    this.cornerMode = SimulationCurlGestureState.MODE_TRAJECTORY;
    this.lastCornerProgress = -1;
    this.releaseAnimT = -1;
    this.releaseTargetCommit = true;
    this.releaseTiltRatio = 0;
    const safeH = Math.max(1, viewHeight);
    this.lastViewH = safeH;
    this.dragStartX = -1;
    this.lastAnchorY = -1;
    this.releaseAnchorY = -1;
    this.grabY = Math.max(safeH * 0.04, Math.min(safeH * 0.96, startY));
    this.fingerY = this.grabY;
    if (startY < safeH / 3) {
      this.grabRegion = 'TOP';
    } else if (startY > (safeH * 2) / 3) {
      this.grabRegion = 'BOTTOM';
    } else {
      this.grabRegion = 'MIDDLE';
    }
    this.lockedAnchorTop = startY < safeH * 0.5;
  }

  dragTo(x: number, y: number, viewHeight: number, viewWidth: number = 0): void {
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      return;
    }
    const safeH = Math.max(1, viewHeight);
    this.lastViewH = safeH;
    if (viewWidth > 0 && Number.isFinite(viewWidth)) {
      this.lastViewW = viewWidth;
    }
    if (this.cornerMode !== SimulationCurlGestureState.MODE_DRAGGING && this.grabY < 0) {
      this.grabY = Math.max(safeH * 0.04, Math.min(safeH * 0.96, y));
      if (y < safeH / 3) {
        this.grabRegion = 'TOP';
      } else if (y > (safeH * 2) / 3) {
        this.grabRegion = 'BOTTOM';
      } else {
        this.grabRegion = 'MIDDLE';
      }
      this.lockedAnchorTop = y < safeH * 0.5;
    }
    if (this.cornerMode === SimulationCurlGestureState.MODE_DRAGGING) {
      // Direct 1:1 finger tracking (no artificial spine pushback distorting follow-through)
      this.fingerX = x;
      this.fingerY = y;
    } else {
      this.dragStartX = x;
      this.fingerX = x;
      this.fingerY = y;
    }
    this.cornerMode = SimulationCurlGestureState.MODE_DRAGGING;
  }

  release(commitTurn: boolean = true): void {
    if (this.cornerMode !== SimulationCurlGestureState.MODE_DRAGGING) {
      this.reset();
      return;
    }
    if (this.lastCornerProgress < 0) {
      const safeW = Math.max(1, this.lastViewW);
      const safeH = Math.max(1, this.lastViewH);
      const startRef = this.dragStartX >= 0 ? this.dragStartX : this.fingerX;
      const dxSigned = this.fingerX - startRef;
      const rawX = dxSigned <= 0
        ? Math.max(-safeW, Math.min(safeW, safeW - 2 * (-dxSigned)))
        : Math.max(-safeW, Math.min(safeW, -safeW + 2 * dxSigned));
      const fy = this.computeStableDragAnchorY(rawX, safeW, safeH);
      const relAy = this.computeRelativeCornerAy(rawX, this.fingerY, fy, safeW, safeH);
      this.constrainCurlCorner(rawX, relAy, safeW, fy, safeW, safeH, this.constrainScratch);
      this.releaseCornerX = this.constrainScratch[0];
      this.releaseCornerY = this.constrainScratch[1];
      this.releaseAnchorY = fy;
      this.releaseProgress = 0.05;
    } else {
      this.releaseCornerX = this.lastCornerX;
      this.releaseCornerY = this.lastCornerY;
      this.releaseAnchorY = this.lastAnchorY >= 0 ? this.lastAnchorY : this.lastCornerY;
      this.releaseProgress = this.lastCornerProgress;
    }
    this.releaseTiltRatio = this.getDragTiltRatio(this.lastViewH > 0 ? this.lastViewH : 600);
    this.releaseTargetCommit = commitTurn;
    this.releaseAnimT = 0;
    this.cornerMode = SimulationCurlGestureState.MODE_RELEASED;
  }

  getDragTiltRatio(viewHeight: number): number {
    if (this.cornerMode === SimulationCurlGestureState.MODE_TRAJECTORY) {
      return 0;
    }
    if (this.cornerMode === SimulationCurlGestureState.MODE_RELEASED) {
      if (!this.releaseTargetCommit && this.releaseAnimT >= 0) {
        return this.releaseTiltRatio * Math.max(0, 1 - this.releaseAnimT);
      }
      return this.releaseTiltRatio;
    }
    const safeH = Math.max(1, viewHeight);
    const baseGrabY = this.grabY >= 0 ? this.grabY : safeH * 0.5;
    const regionBias = this.grabRegion === 'TOP' ? 0.26 : this.grabRegion === 'BOTTOM' ? -0.26 : 0;
    const fingerDrift = (baseGrabY - this.fingerY) / (safeH * 0.65);
    return Math.max(-1, Math.min(1, regionBias + fingerDrift));
  }

  private computeStableDragAnchorY(_rawAx: number, _safeW: number, safeH: number): number {
    const gY = this.grabY >= 0 ? Math.max(safeH * 0.04, Math.min(safeH * 0.96, this.grabY)) : safeH * 0.5;
    const gNorm = Math.max(0, Math.min(1, gY / safeH));
    if (gNorm < 0.38) {
      return 0;
    }
    if (gNorm > 0.62) {
      return safeH;
    }
    return gY;
  }

  private computeRelativeCornerAy(
    rawAx: number,
    rawFingerY: number,
    fy: number,
    safeW: number,
    safeH: number,
  ): number {
    const gY = this.grabY >= 0 ? Math.max(safeH * 0.04, Math.min(safeH * 0.96, this.grabY)) : safeH * 0.5;
    const gNorm = Math.max(0, Math.min(1, gY / safeH));
    const rawDy = rawFingerY - gY;
    const liftR = Math.max(0, safeW - rawAx);
    const naturalBias = gNorm < 0.38
      ? Math.min(liftR * 0.08, safeH * 0.03)
      : (gNorm > 0.62 ? -Math.min(liftR * 0.08, safeH * 0.03) : 0);
    const maxVertReach = safeH * 0.85;
    let relDy: number;
    if (gNorm < 0.38) {
      relDy = Math.max(0, Math.min(maxVertReach, rawDy));
    } else if (gNorm > 0.62) {
      relDy = Math.min(0, Math.max(-maxVertReach, rawDy));
    } else {
      const kneeT = Math.max(0, Math.min(1, Math.abs(rawDy) / (safeH * 0.09)));
      const knee = kneeT * kneeT * (3 - 2 * kneeT);
      relDy = Math.max(-safeH * 0.45, Math.min(safeH * 0.45, rawDy * (0.12 + 0.60 * knee)));
    }
    return fy + relDy + naturalBias;
  }

  private constrainCurlCorner(
    rawAx: number,
    rawAy: number,
    fx: number,
    fy: number,
    safeW: number,
    safeH: number,
    outPair: number[],
  ): void {
    let ax = Math.max(-safeW, Math.min(safeW, rawAx));
    const gY = this.grabY >= 0 ? Math.max(safeH * 0.04, Math.min(safeH * 0.96, this.grabY)) : safeH * 0.5;
    const gNorm = Math.max(0, Math.min(1, gY / safeH));
    const isTop = gNorm < 0.38;
    const isBot = gNorm > 0.62;
    const isMiddle = !isTop && !isBot;

    const liftFromRight = Math.max(0, fx - ax);
    const liftFromLeft = Math.max(0, ax + safeW);
    const rightT = Math.max(0, Math.min(1, liftFromRight / (safeW * (isMiddle ? 0.30 : 0.18))));
    const rightSmooth = rightT * rightT * (3 - 2 * rightT);
    const rightCap = liftFromRight * (isMiddle ? (0.06 + 1.09 * rightSmooth) : (0.28 + 0.87 * rightSmooth));
    const leftT = Math.max(0, Math.min(1, liftFromLeft / (safeW * 0.45)));
    const leftEase = leftT * leftT * (3 - 2 * leftT);
    const softLeftCap = safeH * 0.85 * leftEase;
    const maxDy = Math.min(safeH * 0.85, Math.min(rightCap, softLeftCap));
    let ay = fy + Math.max(-maxDy, Math.min(maxDy, rawAy - fy));
    if (isTop && ay < fy) {
      ay = fy;
    }
    if (isBot && ay > fy) {
      ay = fy;
    }

    for (let pass = 0; pass < 2; pass++) {
      const dx0 = ax;
      const dy0 = ay - fy;
      const d0 = Math.hypot(dx0, dy0);
      if (d0 > safeW && d0 > 1e-4) {
        const s = safeW / d0;
        ax = dx0 * s;
        ay = fy + dy0 * s;
      }
      const limTop = Math.hypot(safeW, fy);
      const dTop = Math.hypot(ax, ay);
      if (dTop > limTop && dTop > 1e-4) {
        const s = limTop / dTop;
        ax *= s;
        ay *= s;
      }
      const limBot = Math.hypot(safeW, safeH - fy);
      const dyBot = ay - safeH;
      const dBot = Math.hypot(ax, dyBot);
      if (dBot > limBot && dBot > 1e-4) {
        const s = limBot / dBot;
        ax *= s;
        ay = safeH + dyBot * s;
      }
    }

    outPair[0] = Math.max(-safeW, Math.min(safeW, ax));
    outPair[1] = ay;
  }

  resolvePageCurlTouchAndCorner(
    w: number,
    h: number,
    progress: number,
    turningNext: boolean,
    out5: number[],
  ): void {
    const safeW = Math.max(1, w);
    const safeH = Math.max(1, h);
    const p = Math.max(0, Math.min(1, progress));
    const fx = safeW;

    if (this.cornerMode === SimulationCurlGestureState.MODE_TRAJECTORY) {
      const u = turningNext ? p : (1 - p);
      const ax = safeW * (1 - 2.12 * u);
      const arch = Math.sin(Math.PI * u);
      const liftY = Math.min(safeH * 0.24, safeW * 0.45) * arch;
      if (this.grabRegion === 'TOP') {
        out5[0] = ax;
        out5[1] = liftY;
        out5[2] = fx;
        out5[3] = 0;
        out5[4] = 0;
      } else if (this.grabRegion === 'BOTTOM') {
        out5[0] = ax;
        out5[1] = safeH - liftY;
        out5[2] = fx;
        out5[3] = safeH;
        out5[4] = 0;
      } else {
        out5[0] = ax;
        out5[1] = safeH * 0.5;
        out5[2] = fx;
        out5[3] = safeH * 0.5;
        out5[4] = 0;
      }
      return;
    }

    if (this.cornerMode === SimulationCurlGestureState.MODE_DRAGGING) {
      let rawTargetX: number;
      if (turningNext) {
        const startRef = this.dragStartX >= 0 ? this.dragStartX : safeW;
        const deltaX = Math.max(0, startRef - this.fingerX);
        rawTargetX = Math.max(-safeW, Math.min(safeW, safeW - 2 * deltaX));
      } else {
        const startRef = this.dragStartX >= 0 ? this.dragStartX : 0;
        const deltaX = Math.max(0, this.fingerX - startRef);
        rawTargetX = Math.max(-safeW, Math.min(safeW, -safeW + 2 * deltaX));
      }
      const fy = this.computeStableDragAnchorY(rawTargetX, safeW, safeH);
      const relAy = this.computeRelativeCornerAy(rawTargetX, this.fingerY, fy, safeW, safeH);
      this.constrainCurlCorner(rawTargetX, relAy, fx, fy, safeW, safeH, this.constrainScratch);
      const resolvedAx = this.constrainScratch[0];
      const resolvedAy = this.constrainScratch[1];
      this.lastCornerX = resolvedAx;
      this.lastCornerY = resolvedAy;
      this.lastAnchorY = fy;
      this.lastCornerProgress = p;
      out5[0] = resolvedAx;
      out5[1] = resolvedAy;
      out5[2] = fx;
      out5[3] = fy;
      out5[4] = 0;
      return;
    }

    const t = this.releaseAnimT >= 0 ? Math.max(0, Math.min(1, this.releaseAnimT)) : p;
    const startX = Math.max(-safeW, Math.min(safeW, this.releaseCornerX));
    const fy = Math.max(0, Math.min(safeH, this.releaseAnchorY >= 0 ? this.releaseAnchorY : safeH * 0.5));
    const startY = this.releaseCornerY;
    const toFlatRight = (turningNext && !this.releaseTargetCommit) || (!turningNext && this.releaseTargetCommit);
    const targetX = toFlatRight ? safeW : (-safeW * 1.12);
    const targetY = fy;
    const yRaw = Math.max(0, Math.min(1, toFlatRight ? t : t * 1.25));
    const yEase = toFlatRight ? yRaw : (yRaw * yRaw * (3 - 2 * yRaw));
    const ax = startX + (targetX - startX) * t;
    const ay = startY + (targetY - startY) * yEase;
    this.lastCornerX = ax;
    this.lastCornerY = ay;
    this.lastAnchorY = fy;
    this.lastCornerProgress = p;
    out5[0] = ax;
    out5[1] = ay;
    out5[2] = fx;
    out5[3] = fy;
    out5[4] = 0;
  }

  recordRenderedCurlCorner(axVp: number, ayVp: number, progress: number): void {
    if (this.cornerMode === SimulationCurlGestureState.MODE_DRAGGING && Number.isFinite(axVp) && Number.isFinite(ayVp)) {
      this.lastCornerX = axVp;
      this.lastCornerY = ayVp;
      this.lastCornerProgress = Math.max(0, Math.min(1, progress));
    }
  }

  reset(): void {
    this.cornerMode = SimulationCurlGestureState.MODE_TRAJECTORY;
    this.lastCornerProgress = -1;
    this.releaseAnimT = -1;
    this.releaseTargetCommit = true;
    this.releaseTiltRatio = 0;
    this.grabY = -1;
    this.lastAnchorY = -1;
    this.releaseAnchorY = -1;
    this.dragStartX = -1;
    this.lockedAnchorTop = false;
    this.grabRegion = 'MIDDLE';
  }

  computeGrabAndTarget(
    w: number,
    h: number,
    progress: number,
    mirrored: boolean
  ): [FoldPt, FoldPt] {
    const gX = w;
    const startX = mirrored ? -1.02 * w : w;
    const endX = mirrored ? w : -1.02 * w;
    if (this.cornerMode === SimulationCurlGestureState.MODE_TRAJECTORY) {
      const trajGY = h * 0.5;
      const trajX = startX + (endX - startX) * progress;
      return [{ x: gX, y: trajGY }, { x: trajX, y: trajGY }];
    }
    let gY = h;
    if (this.grabY >= 0) {
      gY = Math.max(h * 0.08, Math.min(h * 0.92, this.grabY));
    } else if (this.grabRegion === 'TOP') {
      gY = 0;
    } else if (this.grabRegion === 'MIDDLE') {
      gY = h * 0.5;
    }
    const grab: FoldPt = { x: gX, y: gY };
    const minBoundX = Math.min(startX, endX);
    let tx = startX;
    let ty = gY;
    if (this.cornerMode === SimulationCurlGestureState.MODE_DRAGGING) {
      const ramp = Math.max(0, Math.min(1, (progress * w) / 36));
      const follow = ramp * ramp * (3 - 2 * ramp);
      // Full-width drag mapping: dragging from起手边缘 to对侧 ~15% smoothly sweeps crease near screen edge (zero 47%W dead slab)
      const dragSpan = Math.max(1, w * 0.85);
      let desiredTx: number;
      if (mirrored) {
        const dragRatio = Math.max(0, Math.min(1, this.fingerX / dragSpan));
        desiredTx = startX + ((gX - 0.5) - startX) * dragRatio;
      } else {
        const dragRatio = Math.max(0, Math.min(1, (w - this.fingerX) / dragSpan));
        desiredTx = w + (endX - w) * dragRatio;
      }
      tx = Math.max(minBoundX, Math.min(gX - 0.5, startX + (desiredTx - startX) * follow));
      const rawDy = this.fingerY - gY;
      const dragFrac = Math.max(0, Math.min(1, (mirrored ? tx : w - tx) / Math.max(1, w)));
      let cornerBias = 0;
      if (this.grabRegion === 'BOTTOM') {
        cornerBias = -(gY - h * 0.5) * 0.48 * Math.sin(Math.PI * dragFrac);
      } else if (this.grabRegion === 'TOP') {
        cornerBias = (h * 0.5 - gY) * 0.48 * Math.sin(Math.PI * dragFrac);
      }
      ty = Math.max(0, Math.min(h, gY + (rawDy + cornerBias) * follow));
      const dxSpine = tx;
      const dySpine = ty - gY;
      const distSpine = Math.hypot(dxSpine, dySpine);
      if (distSpine > w && distSpine > 0.001) {
        tx = (dxSpine * w) / distSpine;
        ty = gY + (dySpine * w) / distSpine;
      }
      for (let pass = 0; pass < 2; pass++) {
        for (let i = 0; i < 2; i++) {
          const spineY = i === 0 ? 0 : h;
          const limit = Math.hypot(gX, gY - spineY);
          const dist = Math.hypot(tx, ty - spineY);
          if (dist > limit && dist > 0.001) {
            tx = (tx * limit) / dist;
            ty = spineY + ((ty - spineY) * limit) / dist;
          }
        }
      }
    } else if (this.releaseAnimT >= 0) {
      const t = Math.max(0, Math.min(1, this.releaseAnimT));
      if (this.releaseTargetCommit) {
        tx = this.releaseCornerX + (endX - this.releaseCornerX) * t;
        const targetTy = h * 0.5;
        ty = this.releaseCornerY + (targetTy - this.releaseCornerY) * t;
      } else {
        tx = this.releaseCornerX + (startX - this.releaseCornerX) * t;
        ty = this.releaseCornerY + (gY - this.releaseCornerY) * t;
      }
    } else if (progress >= this.releaseProgress) {
      const rem = Math.max(0.0001, 1 - this.releaseProgress);
      const t = Math.max(0, Math.min(1, (progress - this.releaseProgress) / rem));
      tx = this.releaseCornerX + (endX - this.releaseCornerX) * t;
      if (!mirrored) {
        const relDx = Math.max(1, Math.abs(gX - this.releaseCornerX));
        const relSlope = Math.max(-0.90, Math.min(0.90, (this.releaseCornerY - gY) / relDx));
        const targetTy = Math.max(
          0,
          Math.min(h, this.releaseCornerY + relSlope * Math.abs(endX - this.releaseCornerX) * 0.35)
        );
        ty = this.releaseCornerY + (targetTy - this.releaseCornerY) * t;
      } else {
        const tyT = Math.min(1, t * 1.35);
        ty = this.releaseCornerY + (gY - this.releaseCornerY) * tyT;
      }
    } else {
      const t = Math.max(0, Math.min(1, progress / Math.max(0.0001, this.releaseProgress)));
      tx = startX + (this.releaseCornerX - startX) * t;
      ty = gY + (this.releaseCornerY - gY) * t;
    }
    const absDxFinal = Math.max(1, gX - tx);
    const maxTiltFinal = mirrored ? Math.min(h * 0.45, absDxFinal * 0.72) : Math.min(h * 0.45, absDxFinal * 0.90);
    ty = Math.max(0, Math.min(h, gY + Math.max(-maxTiltFinal, Math.min(maxTiltFinal, ty - gY))));
    this.lastCornerX = tx;
    this.lastCornerY = ty;
    this.lastCornerProgress = progress;
    return [grab, { x: tx, y: ty }];
  }

  private cornerArcY(w: number, h: number, ax: number, endX: number, topCorner: boolean): number {
    const radius = 0.6 * w;
    const centerX = w - radius;
    let offset = 0;
    if (ax >= centerX) {
      offset = Math.sqrt(Math.max(0, radius * radius - (ax - centerX) * (ax - centerX)));
    } else {
      const fall = Math.min(1, (centerX - ax) / Math.max(1, centerX - endX));
      offset = radius * Math.cos((fall * Math.PI) / 2);
    }
    return Math.max(1, Math.min(h - 1, topCorner ? offset : h - offset));
  }
}

function clipHalfPlanePoly(
  polygon: FoldPt[],
  mid: FoldPt,
  normal: FoldPt,
  positive: boolean
): FoldPt[] {
  const res: FoldPt[] = [];
  const sign = positive ? 1 : -1;
  for (let i = 0; i < polygon.length; i++) {
    const cur = polygon[i];
    const nxt = polygon[(i + 1) % polygon.length];
    const curSide = sign * ((cur.x - mid.x) * normal.x + (cur.y - mid.y) * normal.y);
    const nxtSide = sign * ((nxt.x - mid.x) * normal.x + (nxt.y - mid.y) * normal.y);
    if (curSide >= 0) {
      res.push(cur);
    }
    if ((curSide >= 0) !== (nxtSide >= 0)) {
      const denom = curSide - nxtSide;
      if (Math.abs(denom) > 1e-6) {
        const t = curSide / denom;
        res.push({ x: cur.x + (nxt.x - cur.x) * t, y: cur.y + (nxt.y - cur.y) * t });
      }
    }
  }
  return res;
}

export function computeSimulationFoldGeometry(
  width: number,
  height: number,
  progress: number,
  turningNext: boolean,
  curlState?: SimulationCurlGestureState
): SimulationFoldGeometry {
  const mirrored = !turningNext;
  const state = curlState ?? new SimulationCurlGestureState();
  const gt = state.computeGrabAndTarget(width, height, progress, mirrored);
  const grab = gt[0];
  const target = gt[1];
  const span = Math.hypot(grab.x - target.x, grab.y - target.y);
  if (span < 0.5 || !Number.isFinite(span)) {
    return {
      valid: false,
      mid: { x: 0, y: 0 },
      normal: { x: 1, y: 0 },
      span: 0,
      flat: [],
      lifted: [],
      flap: [],
    };
  }
  const normal: FoldPt = { x: (grab.x - target.x) / span, y: (grab.y - target.y) / span };
  const mid: FoldPt = { x: (grab.x + target.x) / 2, y: (grab.y + target.y) / 2 };
  const sheet: FoldPt[] = [
    { x: 0, y: 0 },
    { x: width, y: 0 },
    { x: width, y: height },
    { x: 0, y: height },
  ];
  const flat = clipHalfPlanePoly(sheet, mid, normal, false);
  const lifted = clipHalfPlanePoly(sheet, mid, normal, true);
  const flap: FoldPt[] = [];
  for (let i = 0; i < lifted.length; i++) {
    const pt = lifted[i];
    const side = (pt.x - mid.x) * normal.x + (pt.y - mid.y) * normal.y;
    flap.push({ x: pt.x - 2 * side * normal.x, y: pt.y - 2 * side * normal.y });
  }
  return {
    valid: true,
    mid,
    normal,
    span,
    flat,
    lifted,
    flap,
  };
}

export interface SinglePageCurlGeometry {
  valid: boolean;
  showUnderFull: boolean;
  ax: number;
  ay: number;
  bx: number;
  by: number;
  cx: number;
  cy: number;
  dx: number;
  dy: number;
  ex: number;
  ey: number;
  fx: number;
  fy: number;
  hx: number;
  hy: number;
  ix: number;
  iy: number;
  jx: number;
  jy: number;
  kx: number;
  ky: number;
}

function calcCurlHalfPoints(
  px: number,
  py: number,
  fx: number,
  fy: number,
  h: number,
): number[] {
  const gx = (px + fx) * 0.5;
  const gy = (py + fy) * 0.5;
  const dxG = Math.abs(fx - gx) < 0.5 ? 0.5 : (fx - gx);
  const dyG = Math.abs(fy - gy) < 0.5 ? (fy > h * 0.5 ? 0.5 : -0.5) : (fy - gy);
  const ex = gx - ((fy - gy) * (fy - gy)) / dxG;
  const ey = fy;
  const hx = fx;
  const hy = gy - ((fx - gx) * (fx - gx)) / dyG;
  const cx = ex - (fx - ex) * 0.5;
  const cy = fy;
  const jx = fx;
  const jy = hy - (fy - hy) * 0.5;
  return [ex, ey, hx, hy, cx, cy, jx, jy];
}

function intersectCurlLines(
  x1: number,
  y1: number,
  x2: number,
  y2: number,
  x3: number,
  y3: number,
  x4: number,
  y4: number,
): FoldPt | null {
  const denom = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4);
  if (Math.abs(denom) < 1e-3) {
    return null;
  }
  const t1 = x1 * y2 - y1 * x2;
  const t2 = x3 * y4 - y3 * x4;
  const ix = (t1 * (x3 - x4) - (x1 - x2) * t2) / denom;
  const iy = (t1 * (y3 - y4) - (y1 - y2) * t2) / denom;
  if (!Number.isFinite(ix) || !Number.isFinite(iy)) {
    return null;
  }
  return { x: ix, y: iy };
}

export function computeBezierPageCurlInto(
  w: number,
  h: number,
  rawAx: number,
  rawAy: number,
  fx: number,
  fy: number,
  enforceLeftSpine: boolean,
  out22: number[],
): boolean {
  out22[20] = 0;
  out22[21] = 0;
  if (w <= 1 || h <= 1 || !Number.isFinite(rawAx) || !Number.isFinite(rawAy)) {
    return false;
  }
  if (rawAx >= w - 1) {
    return false;
  }
  if (rawAx <= -w + 1) {
    out22[21] = 1;
    return false;
  }

  let ax = rawAx;
  const minDy = Math.max(2, h * 0.005);
  let ay = Math.max(1, Math.min(h - 1, rawAy));
  if (Math.abs(fy - ay) < minDy) {
    ay = fy > h * 0.5 ? (h - minDy) : minDy;
  }

  const maxHyBound = h * 14;
  let gx = (ax + fx) * 0.5;
  let gy = (ay + fy) * 0.5;
  let dxG = Math.abs(fx - gx) < 0.5 ? 0.5 : (fx - gx);
  let dyG = Math.abs(fy - gy) < 0.25 ? (fy > h * 0.5 ? 0.25 : -0.25) : (fy - gy);
  let ex = gx - ((fy - gy) * (fy - gy)) / dxG;
  let hy = Math.max(-maxHyBound, Math.min(h + maxHyBound, gy - ((fx - gx) * (fx - gx)) / dyG));
  let cx = ex - (fx - ex) * 0.5;
  let jy = Math.max(-maxHyBound * 1.5, Math.min(h + maxHyBound * 1.5, hy - (fy - hy) * 0.5));

  if (enforceLeftSpine && cx < 0) {
    const w0 = w - cx;
    const w1 = Math.abs(fx - ax);
    const w2 = (w * w1) / Math.max(1, w0);
    ax = Math.max(1, Math.min(w - 1, fx - w2));
    const h1 = Math.abs(fy - ay);
    const h2 = (w2 * h1) / Math.max(1, w1);
    ay = fy > h * 0.5 ? (fy - h2) : (fy + h2);
    ay = Math.max(1, Math.min(h - 1, ay));
    if (Math.abs(fy - ay) < minDy) {
      ay = fy > h * 0.5 ? (h - minDy) : minDy;
    }
    gx = (ax + fx) * 0.5;
    gy = (ay + fy) * 0.5;
    dxG = Math.abs(fx - gx) < 0.5 ? 0.5 : (fx - gx);
    dyG = Math.abs(fy - gy) < 0.25 ? (fy > h * 0.5 ? 0.25 : -0.25) : (fy - gy);
    ex = gx - ((fy - gy) * (fy - gy)) / dxG;
    hy = Math.max(-maxHyBound, Math.min(h + maxHyBound, gy - ((fx - gx) * (fx - gx)) / dyG));
    cx = Math.max(0, ex - (fx - ex) * 0.5);
    jy = Math.max(-maxHyBound * 1.5, Math.min(h + maxHyBound * 1.5, hy - (fy - hy) * 0.5));
  }

  const ey = fy;
  const hx = fx;
  const cy = fy;
  const jx = fx;

  const denomB = (ax - ex) * (cy - jy) - (ay - ey) * (cx - jx);
  if (Math.abs(denomB) < 1e-3) {
    return false;
  }
  const t1B = ax * ey - ay * ex;
  const t2CJ = cx * jy - cy * jx;
  const bx = (t1B * (cx - jx) - (ax - ex) * t2CJ) / denomB;
  const by = (t1B * (cy - jy) - (ay - ey) * t2CJ) / denomB;
  if (!Number.isFinite(bx) || !Number.isFinite(by)) {
    return false;
  }

  const denomK = (ax - hx) * (cy - jy) - (ay - hy) * (cx - jx);
  if (Math.abs(denomK) < 1e-3) {
    return false;
  }
  const t1K = ax * hy - ay * hx;
  const kx = (t1K * (cx - jx) - (ax - hx) * t2CJ) / denomK;
  const ky = (t1K * (cy - jy) - (ay - hy) * t2CJ) / denomK;
  if (!Number.isFinite(kx) || !Number.isFinite(ky)) {
    return false;
  }

  const dx = (cx + 2 * ex + bx) * 0.25;
  const dy = (cy + 2 * ey + by) * 0.25;
  const ix = (jx + 2 * hx + kx) * 0.25;
  const iy = (jy + 2 * hy + ky) * 0.25;

  out22[0] = ax; out22[1] = ay;
  out22[2] = bx; out22[3] = by;
  out22[4] = cx; out22[5] = cy;
  out22[6] = dx; out22[7] = dy;
  out22[8] = ex; out22[9] = ey;
  out22[10] = fx; out22[11] = fy;
  out22[12] = hx; out22[13] = hy;
  out22[14] = ix; out22[15] = iy;
  out22[16] = jx; out22[17] = jy;
  out22[18] = kx; out22[19] = ky;
  out22[20] = 1;
  out22[21] = 0;
  return true;
}

export function computeBezierPageCurlGeometry(
  w: number,
  h: number,
  rawAx: number,
  rawAy: number,
  fx: number,
  fy: number,
  enforceLeftSpine: boolean = false,
): SinglePageCurlGeometry {
  const tmp: number[] = new Array<number>(22).fill(0);
  const ok = computeBezierPageCurlInto(w, h, rawAx, rawAy, fx, fy, enforceLeftSpine, tmp);
  return {
    valid: ok,
    showUnderFull: tmp[21] >= 0.5,
    ax: tmp[0], ay: tmp[1],
    bx: tmp[2], by: tmp[3],
    cx: tmp[4], cy: tmp[5],
    dx: tmp[6], dy: tmp[7],
    ex: tmp[8], ey: tmp[9],
    fx, fy,
    hx: tmp[12], hy: tmp[13],
    ix: tmp[14], iy: tmp[15],
    jx: tmp[16], jy: tmp[17],
    kx: tmp[18], ky: tmp[19],
  };
}

export interface SingleColumnRollGeometry {
  readonly creaseX: number;
  readonly creaseTopX: number;
  readonly creaseBotX: number;
  readonly creaseCtrlX: number;
  readonly outerTopX: number;
  readonly outerBotX: number;
  readonly outerCtrlX: number;
  readonly maxRollW: number;
  readonly sinP: number;
  readonly rollDir: number;
  readonly valid: boolean;
  readonly creaseArchY: number;
  readonly outerArchY: number;
  readonly creaseMidX: number;
  readonly outerMidX: number;
  readonly normalX: number;
  readonly normalY: number;
}

/**
 * Pure single-column bounded-cylinder simulation geometry (1:1 with Android `computeSingleColumnRollGeometry`):
 * - Paper back width peaks at `0.26 * W` via `sin(PI * p)` (never expands to a 45-50%W flat slab).
 * - Both crease and outer free edges use smooth corner-responsive quadratic-Bezier curves.
 * - Supplies exact fold-chord unit normal `(normalX, normalY)` so shadows, cylinder lighting,
 *   and subtle mirrored back-of-page bleed-through stay aligned with angled corner drags.
 * - `PREV` exposes target previous page on `[0, creaseX]` strictly unobstructed from frame 1 (`p = 0.01`).
 */
export function computeSingleColumnRollGeometry(
  width: number,
  height: number,
  progress: number,
  turningNext: boolean,
  tiltRatio: number = 0,
): SingleColumnRollGeometry {
  const w = Math.max(1, Number.isFinite(width) ? width : 1);
  const h = Math.max(1, Number.isFinite(height) ? height : 1);
  const p = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
  const sinP = Math.sin(Math.PI * p);
  if (p <= 0.001 || p >= 0.999 || sinP <= 0.001) {
    const edge = turningNext ? w * (1 - p) : w * p;
    return {
      creaseX: edge,
      creaseTopX: edge,
      creaseBotX: edge,
      creaseCtrlX: edge,
      outerTopX: edge,
      outerBotX: edge,
      outerCtrlX: edge,
      maxRollW: 0,
      sinP: 0,
      rollDir: turningNext ? -1 : 1,
      valid: false,
      creaseArchY: h * 0.5,
      outerArchY: h * 0.5,
      creaseMidX: edge,
      outerMidX: edge,
      normalX: 1,
      normalY: 0,
    };
  }
  const tilt = Math.max(-1, Math.min(1, Number.isFinite(tiltRatio) ? tiltRatio : 0));
  const maxRollW = 0.26 * w * sinP;
  const archAmp = Math.min(w * 0.005, h * 0.006) * sinP;
  const maxSkew = Math.min(w * 0.065, h * 0.105);
  const creaseSkew = Math.max(-maxSkew, Math.min(maxSkew, tilt * maxRollW * 0.36));
  const rollWTop = Math.max(0, Math.min(0.28 * w, maxRollW * (1 - 0.08 * tilt)));
  const rollWBot = Math.max(0, Math.min(0.28 * w, maxRollW * (1 + 0.08 * tilt)));
  const outerBow = Math.min(w * 0.004, h * 0.005) * sinP;
  const creaseArchY = h * Math.max(0.42, Math.min(0.58, 0.5 - tilt * 0.08));
  const outerArchY = h * Math.max(0.41, Math.min(0.59, 0.5 - tilt * 0.09));

  let creaseX: number;
  let creaseTopX: number;
  let creaseBotX: number;
  let creaseCtrlX: number;
  let outerTopX: number;
  let outerBotX: number;
  let outerCtrlX: number;
  let rollDir: number;
  if (turningNext) {
    creaseX = w * (1 - p);
    creaseTopX = creaseX + creaseSkew;
    creaseBotX = creaseX - creaseSkew;
    creaseCtrlX = creaseX + archAmp;
    outerTopX = creaseTopX - rollWTop;
    outerBotX = creaseBotX - rollWBot;
    outerCtrlX = 0.5 * (outerTopX + outerBotX) + outerBow;
    rollDir = -1;
  } else {
    creaseX = w * p;
    creaseTopX = creaseX - creaseSkew;
    creaseBotX = creaseX + creaseSkew;
    creaseCtrlX = creaseX - archAmp;
    outerTopX = creaseTopX + rollWTop;
    outerBotX = creaseBotX + rollWBot;
    outerCtrlX = 0.5 * (outerTopX + outerBotX) - outerBow;
    rollDir = 1;
  }
  const chordDx = creaseBotX - creaseTopX;
  const chordLen = Math.max(1, Math.hypot(chordDx, h));
  const normalX = h / chordLen;
  const normalY = -chordDx / chordLen;
  const creaseMidX = 0.25 * creaseTopX + 0.5 * creaseCtrlX + 0.25 * creaseBotX;
  const outerMidX = 0.25 * outerTopX + 0.5 * outerCtrlX + 0.25 * outerBotX;
  return {
    creaseX,
    creaseTopX,
    creaseBotX,
    creaseCtrlX,
    outerTopX,
    outerBotX,
    outerCtrlX,
    maxRollW,
    sinP,
    rollDir,
    valid: true,
    creaseArchY,
    outerArchY,
    creaseMidX,
    outerMidX,
    normalX,
    normalY,
  };
}

export interface DualSpinePhaseGeometry {
  readonly spineX: number;
  readonly halfW: number;
  readonly isPhase1: boolean;
  readonly phaseT: number;
  readonly leafWidthPx: number;
  readonly sinLift: number;
  readonly leafOnRight: boolean;
  readonly leafUseFrom: boolean;
  readonly leftBaseUseFrom: boolean;
  readonly rightBaseUseFrom: boolean;
  readonly srcStartX: number;
  readonly srcEndX: number;
  readonly dstStartX: number;
  readonly dstEndX: number;
}

/**
 * Pure dual-column center-spine hinged two-phase turn geometry (`spineX = W * 0.5`),
 * matched 1:1 with Android `computeDualSpinePhaseGeometry`.
 */
export function computeDualSpinePhaseGeometry(
  width: number,
  progress: number,
  turningNext: boolean,
): DualSpinePhaseGeometry {
  const w = Math.max(1, Number.isFinite(width) ? width : 1);
  const p = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
  const spineX = w * 0.5;
  const halfW = w * 0.5;
  const isPhase1 = p <= 0.5;
  const phaseT = isPhase1 ? (p * 2) : ((p - 0.5) * 2);
  const angle = phaseT * (Math.PI * 0.5);
  const leafWidthPx = isPhase1 ? (halfW * Math.cos(angle)) : (halfW * Math.sin(angle));
  const sinLift = Math.max(0, Math.min(1, Math.sin(Math.PI * p)));
  const leafOnRight = turningNext ? isPhase1 : !isPhase1;
  const srcStartX = leafOnRight ? spineX : 0;
  const srcEndX = leafOnRight ? w : spineX;
  const dstStartX = leafOnRight ? spineX : (spineX - leafWidthPx);
  const dstEndX = leafOnRight ? (spineX + leafWidthPx) : spineX;
  return {
    spineX,
    halfW,
    isPhase1,
    phaseT,
    leafWidthPx,
    sinLift,
    leafOnRight,
    leafUseFrom: isPhase1,
    leftBaseUseFrom: turningNext,
    rightBaseUseFrom: !turningNext,
    srcStartX,
    srcEndX,
    dstStartX,
    dstEndX,
  };
}

export const SPINE_MESH_HALF_COLS: number = 10;
export const SPINE_MESH_FULL_COLS: number = 20;
export const SPINE_MESH_ROWS: number = 6;
export const SPINE_MESH_VERTEX_COUNT: number = (SPINE_MESH_FULL_COLS + 1) * (SPINE_MESH_ROWS + 1);

export interface DualSpineSoftPageMeshResult {
  readonly spineX: number;
  readonly halfW: number;
  readonly isPhase1: boolean;
  readonly leafOnRight: boolean;
  readonly leafUseFrom: boolean;
  readonly leftBaseUseFrom: boolean;
  readonly rightBaseUseFrom: boolean;
  readonly sinLift: number;
  readonly maxLiftZ: number;
  readonly thetaTopRad: number;
  readonly thetaBottomRad: number;
  readonly outerEdgeX: number[];
  readonly outerEdgeY: number[];
}

/**
 * Pure 3D soft-paper curved book-spine mesh generator (1:1 with Android `computeDualSpineSoftPageMesh`):
 * - Hinge column (`u = 0`) is strictly locked at `(spineX = W/2, z = 0)`.
 * - Active vertices lift with real 3D height `z(u, v) > 0` and perspective scaling `d / (d - z)`.
 * - Corner drags (`tiltRatio`) introduce physical `+18°..+30°` corner twist lag across `v ∈ [0, 1]`.
 * - Resting halves stay mathematically untouched (`projX >= spineX` on right leaf, `<= spineX` on left leaf).
 * - All vertex colors keep `alpha = 255` opaque (zero fade-out).
 */
export function computeDualSpineSoftPageMesh(
  width: number,
  height: number,
  progress: number,
  turningNext: boolean,
  tiltRatio: number,
  outVerts: number[],
  outColors: number[],
  outOuterX?: number[],
  outOuterY?: number[],
): DualSpineSoftPageMeshResult {
  const w = Math.max(1, Number.isFinite(width) ? width : 1);
  const h = Math.max(1, Number.isFinite(height) ? height : 1);
  const p = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
  const tilt = Math.max(-1, Math.min(1, Number.isFinite(tiltRatio) ? tiltRatio : 0));
  const spineX = w * 0.5;
  const halfW = w * 0.5;
  const halfH = h * 0.5;
  const cameraDist = w * 2.65;
  const isPhase1 = p <= 0.5;
  const shapedP = p - 0.045 * Math.sin(2 * Math.PI * p);
  const clampedShaped = Math.max(0, Math.min(1, shapedP));
  const phaseT = isPhase1 ? (clampedShaped * 2) : ((clampedShaped - 0.5) * 2);
  const baseAngle = isPhase1
    ? (phaseT * Math.PI * 0.5)
    : ((1 - phaseT) * Math.PI * 0.5);
  const envelope = Math.max(0, Math.sin(Math.PI * p));
  const sinLift = envelope;
  const leafOnRight = turningNext ? isPhase1 : !isPhase1;
  const outerXArr = outOuterX !== undefined ? outOuterX : new Array<number>(SPINE_MESH_ROWS + 1);
  const outerYArr = outOuterY !== undefined ? outOuterY : new Array<number>(SPINE_MESH_ROWS + 1);

  let maxLiftZ = 0;
  let thetaTopRad = baseAngle;
  let thetaBottomRad = baseAngle;
  const colsPlus1 = SPINE_MESH_FULL_COLS + 1;

  for (let row = 0; row <= SPINE_MESH_ROWS; row++) {
    const v = row / SPINE_MESH_ROWS;
    const centeredV = v - 0.5;
    const normV = 2 * v - 1;
    const twistRad = -tilt * 0.50 * centeredV * envelope;
    const midArcRad = 0.09 * (1 - normV * normV) * envelope * (1 - Math.abs(tilt) * 0.7);
    const thetaV = Math.max(0, Math.min(Math.PI * 0.495, baseAngle + twistRad + midArcRad));
    if (row === 0) {
      thetaTopRad = thetaV;
    } else if (row === SPINE_MESH_ROWS) {
      thetaBottomRad = thetaV;
    }
    const c = Math.cos(thetaV);
    const s = Math.sin(thetaV);
    const flatY = v * h;

    for (let col = 0; col <= SPINE_MESH_FULL_COLS; col++) {
      const vIdx = row * colsPlus1 + col;
      const xyIdx = vIdx * 2;
      let isActive = false;
      let u = 0;
      if (leafOnRight && col >= SPINE_MESH_HALF_COLS) {
        isActive = true;
        u = (col - SPINE_MESH_HALF_COLS) / SPINE_MESH_HALF_COLS;
      } else if (!leafOnRight && col <= SPINE_MESH_HALF_COLS) {
        isActive = true;
        u = (SPINE_MESH_HALF_COLS - col) / SPINE_MESH_HALF_COLS;
      }

      if (!isActive) {
        outVerts[xyIdx] = spineX;
        outVerts[xyIdx + 1] = flatY;
        outColors[vIdx] = 0xFFFFFFFF;
        continue;
      }

      const r = u * halfW;
      const archWave = Math.sin(u * Math.PI);
      const z = u <= 0 ? 0 : Math.max(0, r * s * 0.25 + halfW * 0.11 * s * archWave);
      if (z > maxLiftZ) {
        maxLiftZ = z;
      }
      const scale = cameraDist / Math.max(cameraDist * 0.35, cameraDist - z);
      const rawOffset = Math.max(0, r * c - s * archWave * halfW * 0.04);
      const signedX = leafOnRight ? (spineX + rawOffset * scale) : (spineX - rawOffset * scale);
      const projX = leafOnRight ? Math.max(spineX, signedX) : Math.min(spineX, signedX);
      const projY = halfH + (flatY - halfH) * scale;

      outVerts[xyIdx] = u <= 0 ? spineX : projX;
      outVerts[xyIdx + 1] = u <= 0 ? flatY : projY;

      const spineDark = 0.14 * s * Math.exp(-u * 5.2);
      const archShade = 0.09 * s * (u * u);
      const lum = Math.max(0.78, Math.min(1, 1 - spineDark - archShade));
      const byteVal = Math.max(0, Math.min(255, Math.round(lum * 255)));
      outColors[vIdx] = ((0xFF << 24) | (byteVal << 16) | (byteVal << 8) | byteVal) >>> 0;

      if (Math.abs(u - 1) < 1e-4) {
        outerXArr[row] = projX;
        outerYArr[row] = projY;
      }
    }
  }

  return {
    spineX,
    halfW,
    isPhase1,
    leafOnRight,
    leafUseFrom: isPhase1,
    leftBaseUseFrom: turningNext,
    rightBaseUseFrom: !turningNext,
    sinLift,
    maxLiftZ,
    thetaTopRad,
    thetaBottomRad,
    outerEdgeX: outerXArr,
    outerEdgeY: outerYArr,
  };
}

export interface CurlBezierSpec {
  p0x: number;
  p0y: number;
  p1x: number;
  p1y: number;
  ctrlX: number;
  ctrlY: number;
  arcBulge: number;
}

/**
 * Quadratic-Bezier crease arc specification matched 1:1 with Android `computeAndroidCurlBezierSpec`.
 */
export function computeSimulationCurlBezierSpec(
  lifted: FoldPt[],
  mid: FoldPt,
  normal: FoldPt,
  width: number,
  progress: number
): CurlBezierSpec | null {
  if (lifted.length < 3) {
    return null;
  }
  let p0x = 0;
  let p0y = 0;
  let p1x = 0;
  let p1y = 0;
  let found = 0;
  for (let i = 0; i < lifted.length; i++) {
    const pt = lifted[i];
    const dist = Math.abs((pt.x - mid.x) * normal.x + (pt.y - mid.y) * normal.y);
    if (dist < 0.75) {
      if (found === 0) {
        p0x = pt.x;
        p0y = pt.y;
        found = 1;
      } else {
        const sep = Math.hypot(pt.x - p0x, pt.y - p0y);
        if (sep > 1) {
          p1x = pt.x;
          p1y = pt.y;
          found = 2;
          break;
        }
      }
    }
  }
  if (found < 2) {
    return null;
  }
  const clampedP = Math.max(0.02, Math.min(0.98, progress));
  const sinArc = Math.sin(Math.PI * clampedP);
  const arcBulge = Math.max(2, Math.min(32, width * 0.036 * sinArc));
  const chordMidX = (p0x + p1x) * 0.5;
  const chordMidY = (p0y + p1y) * 0.5;
  return {
    p0x,
    p0y,
    p1x,
    p1y,
    ctrlX: chordMidX - normal.x * arcBulge,
    ctrlY: chordMidY - normal.y * arcBulge,
    arcBulge,
  };
}
