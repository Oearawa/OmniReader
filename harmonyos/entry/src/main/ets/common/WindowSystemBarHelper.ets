import { window } from '@kit.ArkUI';

export const TOP_SAFE_AREA_VP_KEY: string = 'topSafeAreaVp';
export const BOTTOM_SAFE_AREA_VP_KEY: string = 'bottomSafeAreaVp';
export const HUD_TOP_SAFE_AREA_VP_KEY: string = 'hudTopSafeAreaVp';
export const HUD_BOTTOM_SAFE_AREA_VP_KEY: string = 'hudBottomSafeAreaVp';
export const LEFT_SAFE_AREA_VP_KEY: string = 'leftSafeAreaVp';
export const RIGHT_SAFE_AREA_VP_KEY: string = 'rightSafeAreaVp';
export const WINDOW_WIDTH_VP_KEY: string = 'windowWidthVp';
export const WINDOW_HEIGHT_VP_KEY: string = 'windowHeightVp';
export const APP_BACKGROUND_FLUSH_TS_KEY: string = 'appBackgroundFlushTs';
export const SYSTEM_COLOR_MODE_IS_DARK_KEY: string = 'omniSystemColorModeIsDark';

let activeMainWindow: window.Window | null = null;
let lastImmersiveBarsHidden: boolean | null = null;

export function registerMainWindow(win: window.Window | null): void {
  activeMainWindow = win;
  lastImmersiveBarsHidden = null;
}

export function isImmersiveSystemBarsHidden(): boolean {
  return lastImmersiveBarsHidden === true;
}

/**
 * Pure guard that skips redundant HarmonyOS system-bar IPC calls when visibility has not changed
 * (e.g. toggling the reader HUD in paged/dual-column modes where system bars remain visible).
 */
export function shouldApplyImmersiveSystemBarChange(
  lastHidden: boolean | null,
  nextHidden: boolean,
): boolean {
  if (lastHidden === null) {
    return nextHidden;
  }
  return lastHidden !== nextHidden;
}

/**
 * Determines whether a live safe-area inset should overwrite the cached HUD safe-area key.
 * Preserves the cached visible inset only while immersive scroll mode actively hides system bars.
 */
export function shouldUpdateCachedHudSafeArea(
  liveSafeAreaVp: number,
  immersiveBarsHidden: boolean,
): boolean {
  return liveSafeAreaVp > 0 || !immersiveBarsHidden;
}

export function resolveStatusBarContentColor(isDarkTheme: boolean): string {
  return isDarkTheme ? '#ECEEF2' : '#18191C';
}

export function resolveTopSafeAreaPaddingVp(topSafeAreaVp: number, basePaddingVp: number = 0): number {
  const safeTop = topSafeAreaVp > 0 ? topSafeAreaVp : 0;
  return safeTop + (basePaddingVp > 0 ? basePaddingVp : 0);
}

/**
 * Resolves a stable HUD safe-area inset so opening or closing the reader HUD from immersive
 * scroll mode never flashes or jumps between `0` and the visible status/navigation bar height
 * while HarmonyOS asynchronously re-enables system bars and dispatches `avoidAreaChange`.
 */
export function resolveHudSafeAreaVp(
  liveSafeAreaVp: number,
  cachedVisibleSafeAreaVp: number,
): number {
  if (liveSafeAreaVp > 0) {
    return liveSafeAreaVp;
  }
  return cachedVisibleSafeAreaVp > 0 ? cachedVisibleSafeAreaVp : 0;
}

/**
 * Synchronizes HarmonyOS status bar & navigation bar foreground icon colors with the active theme:
 * dark icons (`#18191C`) for light/sepia themes, light icons (`#ECEEF2`) for dark themes.
 */
export function applySystemBarTheme(isDarkTheme: boolean): void {
  if (activeMainWindow === null) {
    return;
  }
  const contentColor: string = resolveStatusBarContentColor(isDarkTheme);
  const props: window.SystemBarProperties = {
    statusBarColor: '#00000000',
    navigationBarColor: '#00000000',
    statusBarContentColor: contentColor,
    navigationBarContentColor: contentColor,
  };
  try {
    activeMainWindow.setWindowSystemBarProperties(props).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
}

export function restoreAppSystemBarTheme(): void {
  const isDark: boolean = AppStorage.get<boolean>('omniAppIsDark') === true;
  applySystemBarTheme(isDark);
}

export function applyWindowBrightness(brightness: number): void {
  if (activeMainWindow === null) {
    return;
  }
  const value = brightness < 0 ? -1 : Math.max(0.05, Math.min(1.0, brightness));
  try {
    activeMainWindow.setWindowBrightness(value).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
}

export function applyKeepScreenOn(keepOn: boolean): void {
  if (activeMainWindow === null) {
    return;
  }
  try {
    activeMainWindow.setWindowKeepScreenOn(keepOn).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
}

export function applyAuditPreferredOrientation(mode: string): void {
  if (activeMainWindow === null) {
    return;
  }
  const normalized = mode.trim().toLowerCase();
  let target = window.Orientation.UNSPECIFIED;
  if (normalized === 'landscape') {
    target = window.Orientation.LANDSCAPE;
  } else if (normalized === 'portrait') {
    target = window.Orientation.PORTRAIT;
  } else if (normalized === 'auto') {
    target = window.Orientation.UNSPECIFIED;
  }
  try {
    activeMainWindow.setPreferredOrientation(target).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
}

/**
 * Pure helper determining whether system status bar & navigation bar should be hidden
 * for full-bleed immersive waterfall reading in scroll mode.
 */
export function shouldHideScrollSystemBars(pageTurnMode: string, hudVisible: boolean): boolean {
  return pageTurnMode === 'scroll' && !hudVisible;
}

/**
 * Toggles immersive hiding of HarmonyOS status bar & navigation bar/indicator.
 * Used in full-bleed waterfall `scroll` mode when HUD is hidden, and always restored
 * when HUD opens, when switching out of `scroll`, or when leaving the reader.
 */
export function applyImmersiveSystemBars(hidden: boolean): void {
  const shouldApply: boolean = shouldApplyImmersiveSystemBarChange(lastImmersiveBarsHidden, hidden);
  lastImmersiveBarsHidden = hidden;
  if (!shouldApply || activeMainWindow === null) {
    return;
  }
  const enableBars = !hidden;
  try {
    activeMainWindow.setSpecificSystemBarEnabled('status', enableBars, true).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
  try {
    activeMainWindow.setSpecificSystemBarEnabled('navigationIndicator', enableBars, true).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
  try {
    const enabledNames: Array<'status' | 'navigation'> = enableBars ? ['status', 'navigation'] : [];
    activeMainWindow.setWindowSystemBarEnable(enabledNames).catch(() => {});
  } catch {
    // Ignore in previewer or unit-test environments
  }
}
