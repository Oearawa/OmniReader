export type ScreenNavigationMode = 'BOTTOM_IMMERSIVE' | 'SIDE';

export const INITIAL_SIDE_RATIO: number = 1.20;
export const SIDE_ENTER_RATIO: number = 1.25;
export const BOTTOM_ENTER_RATIO: number = 1.15;
export const RATIO_EPSILON: number = 1e-6;
export const MIN_DUAL_COLUMN_WIDTH_VP: number = 600;
export const MIN_SQUARE_DUAL_COLUMN_RATIO: number = 0.85;
export const FALLBACK_DISPLAY_DENSITY: number = 3.0;

export function normalizeDisplayDensity(density: number): number {
  if (!Number.isFinite(density) || density <= 0) {
    return FALLBACK_DISPLAY_DENSITY;
  }
  return density;
}

export function pxToVp(px: number, density: number): number {
  if (!Number.isFinite(px) || px <= 0) {
    return 0;
  }
  return px / normalizeDisplayDensity(density);
}

export function windowAspectRatio(widthVp: number, heightVp: number): number {
  if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) || widthVp <= 0 || heightVp <= 0) {
    return 0;
  }
  return widthVp / heightVp;
}

export function resolveNavigationMode(
  widthVp: number,
  heightVp: number,
  current?: ScreenNavigationMode
): ScreenNavigationMode {
  const ratio: number = windowAspectRatio(widthVp, heightVp);
  if (ratio <= 0) {
    return current === undefined ? 'BOTTOM_IMMERSIVE' : current;
  }
  if (current === undefined) {
    return ratio + RATIO_EPSILON >= INITIAL_SIDE_RATIO ? 'SIDE' : 'BOTTOM_IMMERSIVE';
  }
  if (current === 'BOTTOM_IMMERSIVE') {
    return ratio + RATIO_EPSILON >= SIDE_ENTER_RATIO ? 'SIDE' : 'BOTTOM_IMMERSIVE';
  }
  return ratio <= BOTTOM_ENTER_RATIO + RATIO_EPSILON ? 'BOTTOM_IMMERSIVE' : 'SIDE';
}

export function supportsDualColumn(widthVp: number, heightVp: number): boolean {
  const ratio: number = windowAspectRatio(widthVp, heightVp);
  if (ratio <= 0 || widthVp < MIN_DUAL_COLUMN_WIDTH_VP) {
    return false;
  }
  return resolveNavigationMode(widthVp, heightVp) === 'SIDE';
}

export function resolveEffectiveColumnCount(
  widthVp: number,
  heightVp: number,
  dualColumnMode: string
): number {
  const normalized: string = dualColumnMode.trim().toLowerCase();
  if (normalized === 'single') {
    return 1;
  }
  if (normalized === 'double') {
    return 2;
  }
  return supportsDualColumn(widthVp, heightVp) ? 2 : 1;
}
