export interface PageTurnModePhysicsProfile {
  modeWire: string;
  followGain: number;
  rubberBandDamping: number;
  commitDistanceRatio: number;
  commitVelocityThreshold: number;
  minVelocityCommitDistanceRatio: number;
  minCommitDurationMs: number;
  maxCommitDurationMs: number;
  minCancelDurationMs: number;
  maxCancelDurationMs: number;
  bezierX1: number;
  bezierY1: number;
  bezierX2: number;
  bezierY2: number;
}

export const SLIDE_PHYSICS_PROFILE: PageTurnModePhysicsProfile = {
  modeWire: 'slide',
  followGain: 1.0,
  rubberBandDamping: 0.28,
  commitDistanceRatio: 0.20,
  commitVelocityThreshold: 380,
  minVelocityCommitDistanceRatio: 0.04,
  minCommitDurationMs: 280,
  maxCommitDurationMs: 360,
  minCancelDurationMs: 180,
  maxCancelDurationMs: 260,
  bezierX1: 0.28,
  bezierY1: 0.12,
  bezierX2: 0.22,
  bezierY2: 1.0,
};

export const SIMULATION_PHYSICS_PROFILE: PageTurnModePhysicsProfile = {
  modeWire: 'simulation',
  followGain: 1.0,
  rubberBandDamping: 0.28,
  commitDistanceRatio: 0.22,
  commitVelocityThreshold: 400,
  minVelocityCommitDistanceRatio: 0.04,
  minCommitDurationMs: 310,
  maxCommitDurationMs: 340,
  minCancelDurationMs: 240,
  maxCancelDurationMs: 300,
  bezierX1: 0.28,
  bezierY1: 0.42,
  bezierX2: 0.40,
  bezierY2: 1.0,
};

export const WIDE_SCREEN_MAX_COMMIT_DISTANCE_VP: number = 160;
export const MAX_EFFECTIVE_DRAG_SPAN_VP: number = 720;
export const MAX_DUAL_COLUMN_DRAG_SPAN_VP: number = 420;
export const SIMULATION_COMMIT_PROGRESS_THRESHOLD: number = 0.22;
export const DUAL_COLUMN_SIMULATION_COMMIT_PROGRESS_THRESHOLD: number = 0.15;
export const DUAL_COLUMN_SIMULATION_COMMIT_VEL_VP: number = 320;
export const SIMULATION_REVERSE_CANCEL_VEL_VP: number = -350;

export function computeEffectiveDragSpan(
  viewportWidthVp: number,
  scale: number = 1,
  columnCount: number = 1,
): number {
  const w = Number.isFinite(viewportWidthVp) && viewportWidthVp > 1 ? viewportWidthVp : 1;
  const s = Number.isFinite(scale) && scale > 0 ? scale : 1;
  if (columnCount >= 2) {
    return Math.min(w * 0.48, MAX_DUAL_COLUMN_DRAG_SPAN_VP * s);
  }
  return Math.min(w * 0.85, MAX_EFFECTIVE_DRAG_SPAN_VP * s);
}

export function computeRelativeDragProgress(
  downX: number,
  touchX: number,
  effectiveSpan: number,
  forward: boolean,
): number {
  if (!Number.isFinite(downX) || !Number.isFinite(touchX)) {
    return 0;
  }
  const span = Number.isFinite(effectiveSpan) && effectiveSpan > 1 ? effectiveSpan : 1;
  const delta = forward ? (downX - touchX) : (touchX - downX);
  return Math.max(0, Math.min(1, delta / span));
}

export function shouldCommitSimulationProgress(
  progress: number,
  signedVelocityVpPerSec: number,
  columnCount: number = 1,
): boolean {
  const p = Number.isFinite(progress) ? Math.max(0, Math.min(1, progress)) : 0;
  const v = Number.isFinite(signedVelocityVpPerSec) ? signedVelocityVpPerSec : 0;
  if (p <= 0) {
    return false;
  }
  const distThreshold = columnCount >= 2
    ? DUAL_COLUMN_SIMULATION_COMMIT_PROGRESS_THRESHOLD
    : SIMULATION_COMMIT_PROGRESS_THRESHOLD;
  if (p >= distThreshold && v > SIMULATION_REVERSE_CANCEL_VEL_VP) {
    return true;
  }
  const velThreshold = columnCount >= 2
    ? DUAL_COLUMN_SIMULATION_COMMIT_VEL_VP
    : SIMULATION_PHYSICS_PROFILE.commitVelocityThreshold;
  return v >= velThreshold && p >= SIMULATION_PHYSICS_PROFILE.minVelocityCommitDistanceRatio;
}

export function computeCommitDistanceThresholdVp(modeWire: string, viewportWidthVp: number): number {
  const p = resolvePageTurnModeProfile(modeWire);
  const w = Number.isFinite(viewportWidthVp) && viewportWidthVp > 1 ? viewportWidthVp : 1;
  return Math.min(w * p.commitDistanceRatio, WIDE_SCREEN_MAX_COMMIT_DISTANCE_VP);
}

export function resolvePageTurnModeProfile(modeWire: string): PageTurnModePhysicsProfile {
  const norm = modeWire.trim().toLowerCase();
  if (norm === 'simulation') {
    return SIMULATION_PHYSICS_PROFILE;
  }
  return SLIDE_PHYSICS_PROFILE;
}

export function evaluateCubicBezier(x1: number, y1: number, x2: number, y2: number, tRaw: number): number {
  if (!Number.isFinite(tRaw) || tRaw <= 0) {
    return 0;
  }
  if (tRaw >= 1) {
    return 1;
  }
  let lo = 0;
  let hi = 1;
  let u = tRaw;
  for (let i = 0; i < 14; i++) {
    u = 0.5 * (lo + hi);
    const inv = 1 - u;
    const x = 3 * inv * inv * u * x1 + 3 * inv * u * u * x2 + u * u * u;
    if (x < tRaw) {
      lo = u;
    } else {
      hi = u;
    }
  }
  u = 0.5 * (lo + hi);
  const inv = 1 - u;
  const y = 3 * inv * inv * u * y1 + 3 * inv * u * u * y2 + u * u * u;
  return Math.max(0, Math.min(1, y));
}

export function easeForPageTurnMode(modeWire: string, t: number): number {
  const p = resolvePageTurnModeProfile(modeWire);
  return evaluateCubicBezier(p.bezierX1, p.bezierY1, p.bezierX2, p.bezierY2, t);
}

export function computeModeCommitDurationMs(
  modeWire: string,
  remainingPx: number,
  viewportWidthPx: number,
  releaseVelocityDpPerSec: number = 0
): number {
  const p = resolvePageTurnModeProfile(modeWire);
  const w = Number.isFinite(viewportWidthPx) && viewportWidthPx > 1 ? viewportWidthPx : 1;
  const rem = Number.isFinite(remainingPx) ? Math.abs(remainingPx) : w;
  const ratio = Math.max(0, Math.min(1, rem / w));
  const velBoost = Number.isFinite(releaseVelocityDpPerSec)
    ? Math.max(0, Math.min(0.28, Math.abs(releaseVelocityDpPerSec) / 2400))
    : 0;
  const effectiveRatio = Math.max(0, Math.min(1, ratio * (1 - velBoost)));
  const raw = Math.round(p.minCommitDurationMs + (p.maxCommitDurationMs - p.minCommitDurationMs) * effectiveRatio);
  return Math.max(p.minCommitDurationMs, Math.min(p.maxCommitDurationMs, raw));
}

export function computeModeCancelDurationMs(
  modeWire: string,
  remainingPx: number,
  viewportWidthPx: number
): number {
  const p = resolvePageTurnModeProfile(modeWire);
  const w = Number.isFinite(viewportWidthPx) && viewportWidthPx > 1 ? viewportWidthPx : 1;
  const rem = Number.isFinite(remainingPx) ? Math.abs(remainingPx) : w;
  const ratio = Math.max(0, Math.min(1, rem / w));
  const raw = Math.round(p.minCancelDurationMs + (p.maxCancelDurationMs - p.minCancelDurationMs) * ratio);
  return Math.max(p.minCancelDurationMs, Math.min(p.maxCancelDurationMs, raw));
}

export function shouldCommitModeTurn(
  modeWire: string,
  dxVp: number,
  velocityXPerSec: number,
  viewportWidthVp: number,
  forward: boolean
): boolean {
  const p = resolvePageTurnModeProfile(modeWire);
  const w = Number.isFinite(viewportWidthVp) && viewportWidthVp > 1 ? viewportWidthVp : 1;
  const signedDx = forward ? -dxVp : dxVp;
  const signedVel = forward ? -velocityXPerSec : velocityXPerSec;
  if (signedDx <= 0) {
    return false;
  }
  return signedDx >= computeCommitDistanceThresholdVp(modeWire, w) ||
    (signedVel >= p.commitVelocityThreshold && signedDx >= w * p.minVelocityCommitDistanceRatio);
}

export function applySimulationSpineTension(rawX: number, viewWidth: number): number {
  if (!Number.isFinite(rawX) || !Number.isFinite(viewWidth) || viewWidth <= 1) {
    return rawX;
  }
  const threshold = viewWidth * 0.15;
  if (rawX >= 0 && rawX <= threshold) {
    return rawX + (threshold - rawX) * 0.18;
  }
  return rawX;
}
