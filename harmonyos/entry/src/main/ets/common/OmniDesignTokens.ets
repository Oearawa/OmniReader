import { BreakpointType } from './BreakpointSystem';
import { WeReadPalette } from './WeReadTheme';

export interface OmniSpacingTokenSpec {
  space025: number;
  space050: number;
  space100: number;
  space150: number;
  space200: number;
  space250: number;
  space300: number;
  space400: number;
  space600: number;
  space800: number;
  inlineTight: number;
  inlineDefault: number;
  inlineRelaxed: number;
  stackTight: number;
  stackDefault: number;
  stackCard: number;
  stackSection: number;
  insetCompact: number;
  insetDefault: number;
  insetSpacious: number;
}

export const OMNI_SPACING: OmniSpacingTokenSpec = {
  space025: 2,
  space050: 4,
  space100: 8,
  space150: 12,
  space200: 16,
  space250: 20,
  space300: 24,
  space400: 32,
  space600: 48,
  space800: 64,
  inlineTight: 4,
  inlineDefault: 8,
  inlineRelaxed: 12,
  stackTight: 8,
  stackDefault: 12,
  stackCard: 12,
  stackSection: 24,
  insetCompact: 12,
  insetDefault: 16,
  insetSpacious: 20,
};

export function resolvePageMarginVp(breakpoint: BreakpointType): number {
  switch (breakpoint) {
    case 'sm':
      return 16;
    case 'md':
      return 24;
    case 'lg':
      return 32;
  }
}

export interface OmniShapeTokenSpec {
  radiusXs: number;
  radiusCover: number;
  radiusControl: number;
  radiusCard: number;
  radiusSheet: number;
  radiusPill: number;
  hairlineWidth: number;
  borderWidth: number;
}

export const OMNI_SHAPES: OmniShapeTokenSpec = {
  radiusXs: 6,
  radiusCover: 8,
  radiusControl: 12,
  radiusCard: 16,
  radiusSheet: 24,
  radiusPill: 999,
  hairlineWidth: 0.5,
  borderWidth: 0.75,
};

export interface OmniSurfacePalette {
  isDark: boolean;
  paperCanvas: string;
  paperSurface: string;
  paperElevated: string;
  inkPrimary: string;
  inkSecondary: string;
  inkMuted: string;
  inkHairline: string;
  accent: string;
  danger: string;
  glassFill: string;
  glassFillFallback: string;
  glassStrokeTop: string;
  glassStrokeOuter: string;
  glassBlurRadius: number;
}

export const OMNI_LIGHT_SURFACE_PALETTE: OmniSurfacePalette = {
  isDark: false,
  paperCanvas: '#F6F5F1',
  paperSurface: '#FFFFFF',
  paperElevated: '#FCFBFA',
  inkPrimary: '#1A1918',
  inkSecondary: '#63605A',
  inkMuted: '#98938A',
  inkHairline: '#141A1918',
  accent: '#2F80ED',
  danger: '#DC2626',
  glassFill: '#E0FCFBFA',
  glassFillFallback: '#F9FCFBFA',
  glassStrokeTop: '#80FFFFFF',
  glassStrokeOuter: '#161A1918',
  glassBlurRadius: 18,
};

export const OMNI_DARK_SURFACE_PALETTE: OmniSurfacePalette = {
  isDark: true,
  paperCanvas: '#111214',
  paperSurface: '#1B1C20',
  paperElevated: '#23252A',
  inkPrimary: '#EAECEF',
  inkSecondary: '#9296A0',
  inkMuted: '#626670',
  inkHairline: '#1AFFFFFF',
  accent: '#2F80ED',
  danger: '#F87171',
  glassFill: '#DB1E2025',
  glassFillFallback: '#F71E2025',
  glassStrokeTop: '#24FFFFFF',
  glassStrokeOuter: '#14FFFFFF',
  glassBlurRadius: 20,
};

export const APP_THEME_STORAGE_KEY: string = 'omniAppThemeId';

export interface OmniAppThemeSpec {
  id: string;
  label: string;
  tagline: string;
  light: OmniSurfacePalette;
  dark: OmniSurfacePalette;
}

export const OMNI_APP_THEMES: OmniAppThemeSpec[] = [
  {
    id: 'paper',
    label: '素纸',
    tagline: '经典纸墨',
    light: OMNI_LIGHT_SURFACE_PALETTE,
    dark: OMNI_DARK_SURFACE_PALETTE,
  },
  {
    id: 'ivory',
    label: '暖釉',
    tagline: '羊皮琥珀',
    light: {
      isDark: false,
      paperCanvas: '#F5F0E6',
      paperSurface: '#FCF9F2',
      paperElevated: '#FAF5EA',
      inkPrimary: '#2B231A',
      inkSecondary: '#706353',
      inkMuted: '#A09281',
      inkHairline: '#162B231A',
      accent: '#B4652A',
      danger: '#C93B2B',
      glassFill: '#E6FCF9F2',
      glassFillFallback: '#FAFCF9F2',
      glassStrokeTop: '#8CFFFFFF',
      glassStrokeOuter: '#182B231A',
      glassBlurRadius: 18,
    },
    dark: {
      isDark: true,
      paperCanvas: '#161310',
      paperSurface: '#211C18',
      paperElevated: '#2A241E',
      inkPrimary: '#EDE5DA',
      inkSecondary: '#A49686',
      inkMuted: '#716558',
      inkHairline: '#1CFFE8CC',
      accent: '#D48A4E',
      danger: '#F87171',
      glassFill: '#E0241F1A',
      glassFillFallback: '#F8241F1A',
      glassStrokeTop: '#28FFE8CC',
      glassStrokeOuter: '#16FFE8CC',
      glassBlurRadius: 20,
    },
  },
  {
    id: 'sage',
    label: '松烟青',
    tagline: '宋瓷竹青',
    light: {
      isDark: false,
      paperCanvas: '#EFF4F0',
      paperSurface: '#F9FBF9',
      paperElevated: '#F3F8F4',
      inkPrimary: '#1B2721',
      inkSecondary: '#5A6D63',
      inkMuted: '#8CA095',
      inkHairline: '#141B2721',
      accent: '#2F7A5E',
      danger: '#D14343',
      glassFill: '#E6F9FBF9',
      glassFillFallback: '#FAF9FBF9',
      glassStrokeTop: '#8CFFFFFF',
      glassStrokeOuter: '#161B2721',
      glassBlurRadius: 18,
    },
    dark: {
      isDark: true,
      paperCanvas: '#101614',
      paperSurface: '#19221F',
      paperElevated: '#222D29',
      inkPrimary: '#E4EFE9',
      inkSecondary: '#8EA59A',
      inkMuted: '#5D7268',
      inkHairline: '#1AD8F5E6',
      accent: '#4BA882',
      danger: '#F87171',
      glassFill: '#E01A2420',
      glassFillFallback: '#F81A2420',
      glassStrokeTop: '#26D8F5E6',
      glassStrokeOuter: '#14D8F5E6',
      glassBlurRadius: 20,
    },
  },
  {
    id: 'mist',
    label: '雾岚蓝',
    tagline: '北欧冷调',
    light: {
      isDark: false,
      paperCanvas: '#F0F4F8',
      paperSurface: '#FAFBFD',
      paperElevated: '#F4F7FB',
      inkPrimary: '#16202E',
      inkSecondary: '#58677B',
      inkMuted: '#8A98AC',
      inkHairline: '#1416202E',
      accent: '#3B6FD4',
      danger: '#DC2626',
      glassFill: '#E6FAFBFD',
      glassFillFallback: '#FAFAFBFD',
      glassStrokeTop: '#8CFFFFFF',
      glassStrokeOuter: '#1616202E',
      glassBlurRadius: 18,
    },
    dark: {
      isDark: true,
      paperCanvas: '#0E131A',
      paperSurface: '#171F2A',
      paperElevated: '#202A38',
      inkPrimary: '#E6EDF7',
      inkSecondary: '#8C9BB2',
      inkMuted: '#5D6C82',
      inkHairline: '#1AD6E6FF',
      accent: '#6094F4',
      danger: '#F87171',
      glassFill: '#E018212D',
      glassFillFallback: '#F818212D',
      glassStrokeTop: '#26D6E6FF',
      glassStrokeOuter: '#14D6E6FF',
      glassBlurRadius: 20,
    },
  },
  {
    id: 'sakura',
    label: '樱雾粉',
    tagline: '低饱和暮樱',
    light: {
      isDark: false,
      paperCanvas: '#F8F2F3',
      paperSurface: '#FFFBFD',
      paperElevated: '#FCF6F7',
      inkPrimary: '#2A1D21',
      inkSecondary: '#755E65',
      inkMuted: '#A58E95',
      inkHairline: '#142A1D21',
      accent: '#C25673',
      danger: '#DC2626',
      glassFill: '#E6FFFBFD',
      glassFillFallback: '#FAFFFBFD',
      glassStrokeTop: '#8CFFFFFF',
      glassStrokeOuter: '#162A1D21',
      glassBlurRadius: 18,
    },
    dark: {
      isDark: true,
      paperCanvas: '#181214',
      paperSurface: '#241B1E',
      paperElevated: '#2E2327',
      inkPrimary: '#F3E7EA',
      inkSecondary: '#A89198',
      inkMuted: '#756168',
      inkHairline: '#1AFFDCE6',
      accent: '#E07A96',
      danger: '#F87171',
      glassFill: '#E0261D20',
      glassFillFallback: '#F8261D20',
      glassStrokeTop: '#26FFDCE6',
      glassStrokeOuter: '#14FFDCE6',
      glassBlurRadius: 20,
    },
  },
  {
    id: 'obsidian',
    label: '极简墨',
    tagline: '无彩黑白',
    light: {
      isDark: false,
      paperCanvas: '#F4F4F5',
      paperSurface: '#FFFFFF',
      paperElevated: '#FAFAFA',
      inkPrimary: '#111113',
      inkSecondary: '#5A5A60',
      inkMuted: '#8E8E96',
      inkHairline: '#14111113',
      accent: '#18181B',
      danger: '#DC2626',
      glassFill: '#E6FFFFFF',
      glassFillFallback: '#FAFFFFFF',
      glassStrokeTop: '#8CFFFFFF',
      glassStrokeOuter: '#18111113',
      glassBlurRadius: 18,
    },
    dark: {
      isDark: true,
      paperCanvas: '#09090B',
      paperSurface: '#161619',
      paperElevated: '#202024',
      inkPrimary: '#F4F4F5',
      inkSecondary: '#9B9BA3',
      inkMuted: '#686870',
      inkHairline: '#1CFFFFFF',
      accent: '#E4E4E7',
      danger: '#F87171',
      glassFill: '#E018181B',
      glassFillFallback: '#F818181B',
      glassStrokeTop: '#28FFFFFF',
      glassStrokeOuter: '#16FFFFFF',
      glassBlurRadius: 20,
    },
  },
];

export function resolveAppThemeSpec(themeId?: string): OmniAppThemeSpec {
  const id: string = themeId ?? 'paper';
  for (let i = 0; i < OMNI_APP_THEMES.length; i++) {
    if (OMNI_APP_THEMES[i].id === id) {
      return OMNI_APP_THEMES[i];
    }
  }
  return OMNI_APP_THEMES[0];
}

export function resolveOmniSurfacePalette(isDark: boolean, themeId?: string): OmniSurfacePalette {
  const activeId: string = themeId !== undefined
    ? themeId
    : (AppStorage.get<string>(APP_THEME_STORAGE_KEY) ?? 'paper');
  const spec: OmniAppThemeSpec = resolveAppThemeSpec(activeId);
  return isDark ? spec.dark : spec.light;
}

export function omniToWeReadPalette(p: OmniSurfacePalette): WeReadPalette {
  return {
    isDark: p.isDark,
    canvas: p.paperCanvas,
    surface: p.paperSurface,
    primaryText: p.inkPrimary,
    secondaryText: p.inkSecondary,
    hairline: p.inkHairline,
    accent: p.accent,
    controlBg: p.isDark ? p.paperElevated : p.paperCanvas,
    thumbBg: p.isDark ? '#3A3D43' : '#FFFFFF',
    danger: p.danger,
  };
}

export interface OmniGlassStyle {
  isDark: boolean;
  fillHex: string;
  fillFallbackHex: string;
  strokeTopHex: string;
  strokeOuterHex: string;
  inkPrimaryHex: string;
  inkSecondaryHex: string;
  blurRadius: number;
}

const HEX_PATTERN: RegExp = /^[0-9a-fA-F]+$/;

function parseRgbHexOrFallback(hex: string, fallbackRgb: number): number {
  const trimmed: string = hex.trim();
  const normalized: string = trimmed.startsWith('#') ? trimmed.substring(1) : trimmed;
  if (!HEX_PATTERN.test(normalized)) {
    return fallbackRgb & 0xFFFFFF;
  }
  if (normalized.length === 3) {
    const r: string = normalized.charAt(0);
    const g: string = normalized.charAt(1);
    const b: string = normalized.charAt(2);
    const expanded: string = `${r}${r}${g}${g}${b}${b}`;
    return parseInt(expanded, 16) & 0xFFFFFF;
  }
  if (normalized.length === 6) {
    return parseInt(normalized, 16) & 0xFFFFFF;
  }
  if (normalized.length === 8) {
    return parseInt(normalized.substring(2), 16) & 0xFFFFFF;
  }
  return fallbackRgb & 0xFFFFFF;
}

function clampByte(v: number): number {
  if (v < 0) {
    return 0;
  }
  if (v > 255) {
    return 255;
  }
  return Math.round(v);
}

function blendRgb(rgbA: number, weightA: number, rgbB: number, weightB: number): number {
  const ar: number = (rgbA >> 16) & 0xFF;
  const ag: number = (rgbA >> 8) & 0xFF;
  const ab: number = rgbA & 0xFF;
  const br: number = (rgbB >> 16) & 0xFF;
  const bg: number = (rgbB >> 8) & 0xFF;
  const bb: number = rgbB & 0xFF;
  const r: number = clampByte(ar * weightA + br * weightB);
  const g: number = clampByte(ag * weightA + bg * weightB);
  const b: number = clampByte(ab * weightA + bb * weightB);
  return (r << 16) | (g << 8) | b;
}

function toHexByte(v: number): string {
  return clampByte(v).toString(16).toUpperCase().padStart(2, '0');
}

function formatArgbHex(alpha: number, rgb: number): string {
  const a: string = toHexByte(alpha);
  const r: string = toHexByte((rgb >> 16) & 0xFF);
  const g: string = toHexByte((rgb >> 8) & 0xFF);
  const b: string = toHexByte(rgb & 0xFF);
  return `#${a}${r}${g}${b}`;
}

function linearizeSrgbChannel(channelByte: number): number {
  const clamped: number = Math.max(0, Math.min(255, channelByte));
  const srgb: number = clamped / 255.0;
  return srgb <= 0.04045 ? srgb / 12.92 : Math.pow((srgb + 0.055) / 1.055, 2.4);
}

function relativeLuminance(rgb: number): number {
  const r: number = linearizeSrgbChannel((rgb >> 16) & 0xFF);
  const g: number = linearizeSrgbChannel((rgb >> 8) & 0xFF);
  const b: number = linearizeSrgbChannel(rgb & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function wcagContrastRatio(rgbA: number, rgbB: number): number {
  const lumA: number = relativeLuminance(rgbA & 0xFFFFFF);
  const lumB: number = relativeLuminance(rgbB & 0xFFFFFF);
  const lighter: number = Math.max(lumA, lumB);
  const darker: number = Math.min(lumA, lumB);
  return (lighter + 0.05) / (darker + 0.05);
}

export function resolveReaderGlassStyle(bgHex: string, isDark: boolean): OmniGlassStyle {
  const fallbackBg: number = isDark ? 0x1B1C20 : 0xF6F5F1;
  const bgRgb: number = parseRgbHexOrFallback(bgHex, fallbackBg);
  const fillRgb: number = isDark
    ? blendRgb(bgRgb, 0.84, 0x2A2C32, 0.16)
    : blendRgb(bgRgb, 0.88, 0xFFFFFF, 0.12);

  const fillAlpha: number = isDark ? 0xDB : 0xE0;
  const fillFallbackAlpha: number = isDark ? 0xF7 : 0xF9;
  const strokeTopHex: string = isDark ? '#24FFFFFF' : '#80FFFFFF';
  const strokeOuterHex: string = isDark ? '#14FFFFFF' : '#161A1918';
  const blurRadius: number = isDark ? 20 : 18;

  const darkInkRgb: number = 0x1A1918;
  const lightInkRgb: number = 0xEAECEF;
  const darkContrast: number = wcagContrastRatio(darkInkRgb, fillRgb);
  const lightContrast: number = wcagContrastRatio(lightInkRgb, fillRgb);

  let inkPrimaryHex: string;
  let inkSecondaryHex: string;
  if (darkContrast >= lightContrast) {
    inkPrimaryHex = '#1A1918';
    inkSecondaryHex = wcagContrastRatio(0x63605A, fillRgb) >= 4.5 ? '#63605A' : '#45423D';
  } else {
    inkPrimaryHex = '#EAECEF';
    inkSecondaryHex = wcagContrastRatio(0xA4A8B2, fillRgb) >= 4.5 ? '#A4A8B2' : '#C5C8D0';
  }

  return {
    isDark: isDark,
    fillHex: formatArgbHex(fillAlpha, fillRgb),
    fillFallbackHex: formatArgbHex(fillFallbackAlpha, fillRgb),
    strokeTopHex: strokeTopHex,
    strokeOuterHex: strokeOuterHex,
    inkPrimaryHex: inkPrimaryHex,
    inkSecondaryHex: inkSecondaryHex,
    blurRadius: blurRadius,
  };
}

export type SettingsSubPageTransitionMode = 'NONE' | 'SPLIT_FADE' | 'STACK_PUSH';

export type BookMorphOrigin = 'HERO' | 'GRID' | 'LIST' | 'EXPLORE';

export interface OmniMotionSpec {
  pressScale: number;
  pressSpringResponse: number;
  pressSpringDampingFraction: number;
  pillSlideResponse: number;
  pillSlideDampingFraction: number;
  sheetEnterMs: number;
  sheetExitMs: number;
  microMs: number;
  numberRollMs: number;
  tabSwitchMs: number;
  tabShiftVp: number;
  pagePushEnterMs: number;
  pagePushExitMs: number;
  pageParallaxRatio: number;
  splitDetailShiftVp: number;
  dialogEnterScale: number;
  bookMorphDampingFraction: number;
  bookMorphResponse: number;
  bookMorphFadeMs: number;
  bookOpeningOverlayDelayMs: number;
  shelfBgDepthScale: number;
  navChromeExitShiftVp: number;
  hudSpringResponse: number;
  hudSpringDampingFraction: number;
}

export const OMNI_MOTION: OmniMotionSpec = {
  pressScale: 0.97,
  pressSpringResponse: 0.22,
  pressSpringDampingFraction: 0.92,
  pillSlideResponse: 0.26,
  pillSlideDampingFraction: 0.94,
  sheetEnterMs: 240,
  sheetExitMs: 180,
  microMs: 120,
  numberRollMs: 180,
  tabSwitchMs: 180,
  tabShiftVp: 10,
  pagePushEnterMs: 240,
  pagePushExitMs: 180,
  pageParallaxRatio: 0.25,
  splitDetailShiftVp: 6,
  dialogEnterScale: 0.95,
  bookMorphDampingFraction: 0.97,
  bookMorphResponse: 0.32,
  bookMorphFadeMs: 220,
  bookOpeningOverlayDelayMs: 180,
  shelfBgDepthScale: 0.97,
  navChromeExitShiftVp: 24,
  hudSpringResponse: 0.26,
  hudSpringDampingFraction: 0.96,
};

export const OMNI_REDUCE_MOTION_STORAGE_KEY: string = 'omniReduceMotion';
export const OMNI_BOOK_MORPH_BOOK_ID_KEY: string = 'omniBookMorphBookId';
export const OMNI_BOOK_MORPH_ORIGIN_KEY: string = 'omniBookMorphOrigin';
export const OMNI_BOOK_MORPH_OPENED_ID_KEY: string = 'omniBookMorphOpenedId';

export function recordBookMorphLaunch(bookId: string, origin: BookMorphOrigin): void {
  AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_BOOK_ID_KEY, bookId);
  AppStorage.setOrCreate<string>(OMNI_BOOK_MORPH_ORIGIN_KEY, origin);
}

export function parseStoredBookMorphOrigin(raw: string): BookMorphOrigin | null {
  if (raw === 'HERO' || raw === 'GRID' || raw === 'LIST' || raw === 'EXPLORE') {
    return raw;
  }
  return null;
}

export function resolveEffectiveReduceMotion(
  userPreference: boolean,
  systemAnimationsDisabled: boolean,
): boolean {
  return userPreference || systemAnimationsDisabled;
}

export function resolveMotionDurationMs(baseMs: number, reduceMotion: boolean): number {
  if (reduceMotion || !Number.isFinite(baseMs)) {
    return 0;
  }
  return Math.max(0, Math.round(baseMs));
}

export function resolvePressScale(pressed: boolean, reduceMotion: boolean): number {
  if (!pressed || reduceMotion) {
    return 1.0;
  }
  return OMNI_MOTION.pressScale;
}

export function resolveTabSlideDirection(
  fromIndex: number,
  toIndex: number,
  reduceMotion: boolean,
): number {
  if (reduceMotion || fromIndex === toIndex) {
    return 0;
  }
  return toIndex > fromIndex ? 1 : -1;
}

export function resolveSubPageTransitionMode(
  isSplitPane: boolean,
  reduceMotion: boolean,
): SettingsSubPageTransitionMode {
  if (reduceMotion) {
    return 'NONE';
  }
  return isSplitPane ? 'SPLIT_FADE' : 'STACK_PUSH';
}

export function resolveDialogEnterScale(reduceMotion: boolean): number {
  return reduceMotion ? 1.0 : OMNI_MOTION.dialogEnterScale;
}

export function resolveBookMorphKey(bookId: string): string {
  return `omni_book_cover_${bookId}`;
}

/**
 * Scoped morph origin gate ensuring at most ONE bookshelf/explore slot on screen
 * claims `resolveBookMorphKey(bookId)` at a given moment, preventing duplicate key collisions
 * across Hero, Grid, List, and Explore cards.
 */
export function shouldAttachBookMorphKey(
  bookId: string,
  activeBookId: string,
  targetOrigin: BookMorphOrigin | null,
  slotOrigin: BookMorphOrigin,
  reduceMotion: boolean,
): boolean {
  if (reduceMotion || bookId.trim().length === 0) {
    return false;
  }
  if (activeBookId.length > 0 && activeBookId === bookId && targetOrigin !== null) {
    return slotOrigin === targetOrigin;
  }
  return slotOrigin === 'GRID';
}
