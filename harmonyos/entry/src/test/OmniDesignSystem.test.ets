import { describe, it, expect } from '@ohos/hypium';
import {
  OMNI_DARK_SURFACE_PALETTE,
  OMNI_LIGHT_SURFACE_PALETTE,
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveEffectiveReduceMotion,
  resolveMotionDurationMs,
  resolveOmniSurfacePalette,
  resolvePageMarginVp,
  resolvePressScale,
  resolveReaderGlassStyle,
  wcagContrastRatio,
} from '../main/ets/common/OmniDesignTokens';
import { WEREAD_TOKENS } from '../main/ets/common/WeReadTheme';
import {
  BREAKPOINT_MD_MAX_VP,
  BREAKPOINT_SM_MAX_VP,
  OMNI_GRID_COLUMNS,
  OMNI_READABLE_MAX_WIDTH_VP,
  OmniLayoutSpec,
  resolveOmniBreakpoint,
  resolveOmniLayoutSpec,
} from '../main/ets/common/OmniGridSystem';

function parseRgb(argbHex: string): number {
  const clean: string = argbHex.startsWith('#') ? argbHex.substring(1) : argbHex;
  if (clean.length === 8) {
    return parseInt(clean.substring(2), 16) & 0xFFFFFF;
  }
  return parseInt(clean, 16) & 0xFFFFFF;
}

function assertGlassContrast(style: OmniGlassStyle): void {
  expect(style.fillHex.length).assertEqual(9);
  expect(style.fillFallbackHex.length).assertEqual(9);
  expect(style.fillHex.startsWith('#')).assertTrue();
  expect(style.fillFallbackHex.startsWith('#')).assertTrue();
  expect(style.fillHex).assertEqual(style.fillHex.toUpperCase());
  expect(style.fillFallbackHex).assertEqual(style.fillFallbackHex.toUpperCase());

  const fillRgb: number = parseRgb(style.fillHex);
  const inkRgb: number = parseRgb(style.inkPrimaryHex);
  const secRgb: number = parseRgb(style.inkSecondaryHex);
  const ratio: number = wcagContrastRatio(inkRgb, fillRgb);
  const secRatio: number = wcagContrastRatio(secRgb, fillRgb);
  expect(ratio >= 4.5).assertTrue();
  expect(secRatio >= 4.5).assertTrue();
}

export default function omniDesignSystemTest(): void {
  describe('OmniDesignSystemTest', () => {
    it('spacingLadder_andSemanticAliases_matchFrozenContract', 0, () => {
      expect(OMNI_SPACING.space025).assertEqual(2);
      expect(OMNI_SPACING.space050).assertEqual(4);
      expect(OMNI_SPACING.space100).assertEqual(8);
      expect(OMNI_SPACING.space150).assertEqual(12);
      expect(OMNI_SPACING.space200).assertEqual(16);
      expect(OMNI_SPACING.space250).assertEqual(20);
      expect(OMNI_SPACING.space300).assertEqual(24);
      expect(OMNI_SPACING.space400).assertEqual(32);
      expect(OMNI_SPACING.space600).assertEqual(48);
      expect(OMNI_SPACING.space800).assertEqual(64);

      expect(OMNI_SPACING.inlineTight).assertEqual(OMNI_SPACING.space050);
      expect(OMNI_SPACING.inlineDefault).assertEqual(OMNI_SPACING.space100);
      expect(OMNI_SPACING.inlineRelaxed).assertEqual(OMNI_SPACING.space150);
      expect(OMNI_SPACING.stackTight).assertEqual(OMNI_SPACING.space100);
      expect(OMNI_SPACING.stackCard).assertEqual(OMNI_SPACING.space150);
      expect(OMNI_SPACING.stackSection).assertEqual(OMNI_SPACING.space300);
      expect(OMNI_SPACING.insetCompact).assertEqual(OMNI_SPACING.space150);
      expect(OMNI_SPACING.insetDefault).assertEqual(OMNI_SPACING.space200);
      expect(OMNI_SPACING.insetSpacious).assertEqual(OMNI_SPACING.space250);

      expect(resolvePageMarginVp('sm')).assertEqual(16);
      expect(resolvePageMarginVp('md')).assertEqual(24);
      expect(resolvePageMarginVp('lg')).assertEqual(32);

      expect(OMNI_SHAPES.radiusXs).assertEqual(6);
      expect(OMNI_SHAPES.radiusCover).assertEqual(8);
      expect(OMNI_SHAPES.radiusControl).assertEqual(12);
      expect(OMNI_SHAPES.radiusCard).assertEqual(16);
      expect(OMNI_SHAPES.radiusSheet).assertEqual(24);
      expect(OMNI_SHAPES.radiusPill).assertEqual(999);
      expect(OMNI_SHAPES.hairlineWidth).assertEqual(0.5);
      expect(OMNI_SHAPES.borderWidth).assertEqual(0.75);
    });

    it('surfacePalettes_andWeReadAdapter_matchFrozenContract', 0, () => {
      const light: OmniSurfacePalette = resolveOmniSurfacePalette(false);
      expect(light.paperCanvas).assertEqual(OMNI_LIGHT_SURFACE_PALETTE.paperCanvas);
      expect(light.glassBlurRadius).assertEqual(18);
      expect(light.glassFill).assertEqual('#E0FCFBFA');

      const dark: OmniSurfacePalette = resolveOmniSurfacePalette(true);
      expect(dark.paperCanvas).assertEqual(OMNI_DARK_SURFACE_PALETTE.paperCanvas);
      expect(dark.glassBlurRadius).assertEqual(20);
      expect(dark.glassFill).assertEqual('#DB1E2025');

      const wrLight = omniToWeReadPalette(light);
      expect(wrLight.isDark).assertFalse();
      expect(wrLight.canvas).assertEqual('#F6F5F1');
      expect(wrLight.surface).assertEqual('#FFFFFF');
      expect(wrLight.primaryText).assertEqual('#1A1918');
      expect(wrLight.secondaryText).assertEqual('#63605A');
      expect(wrLight.hairline).assertEqual('#141A1918');
      expect(wrLight.controlBg).assertEqual('#F6F5F1');
      expect(wrLight.thumbBg).assertEqual('#FFFFFF');
      expect(wrLight.danger).assertEqual('#DC2626');
      expect(wrLight.accent).assertEqual('#2F80ED');

      const wrDark = omniToWeReadPalette(dark);
      expect(wrDark.isDark).assertTrue();
      expect(wrDark.canvas).assertEqual('#111214');
      expect(wrDark.surface).assertEqual('#1B1C20');
      expect(wrDark.controlBg).assertEqual('#23252A');
      expect(wrDark.thumbBg).assertEqual('#3A3D43');
      expect(wrDark.danger).assertEqual('#F87171');
    });

    it('resolveOmniLayoutSpec_handlesAllBreakpointsAndEdgeWidths', 0, () => {
      expect(OMNI_GRID_COLUMNS).assertEqual(24);
      expect(BREAKPOINT_SM_MAX_VP).assertEqual(600);
      expect(BREAKPOINT_MD_MAX_VP).assertEqual(840);
      expect(resolveOmniBreakpoint(Number.NaN)).assertEqual('sm');
      expect(resolveOmniBreakpoint(Number.POSITIVE_INFINITY)).assertEqual('sm');
      expect(resolveOmniBreakpoint(599)).assertEqual('sm');
      expect(resolveOmniBreakpoint(600)).assertEqual('md');
      expect(resolveOmniBreakpoint(840)).assertEqual('lg');

      const s280: OmniLayoutSpec = resolveOmniLayoutSpec(280);
      expect(s280.breakpoint).assertEqual('sm');
      expect(s280.bookshelfColumns).assertEqual(2);
      expect(s280.bookshelfColSpan).assertEqual(12);
      expect(s280.pageMarginVp).assertEqual(16);
      expect(s280.gutterVp).assertEqual(12);
      expect(s280.hudBarMaxWidthVp).assertEqual(248);
      expect(s280.sidePaneWidthVp).assertEqual(0);
      expect(s280.listDetailLeftCols).assertEqual(0);
      expect(s280.listDetailRightCols).assertEqual(24);

      const s390: OmniLayoutSpec = resolveOmniLayoutSpec(390);
      expect(s390.breakpoint).assertEqual('sm');
      expect(s390.bookshelfColumns).assertEqual(3);
      expect(s390.bookshelfColSpan).assertEqual(8);
      expect(s390.hudBarMaxWidthVp).assertEqual(358);

      const s600: OmniLayoutSpec = resolveOmniLayoutSpec(600);
      expect(s600.breakpoint).assertEqual('md');
      expect(s600.pageMarginVp).assertEqual(24);
      expect(s600.gutterVp).assertEqual(16);
      expect(s600.bookshelfColumns).assertEqual(4);
      expect(s600.bookshelfColSpan).assertEqual(6);
      expect(s600.hudBarMaxWidthVp).assertEqual(560);
      expect(s600.sidePaneWidthVp).assertEqual(360);

      const s720: OmniLayoutSpec = resolveOmniLayoutSpec(720);
      expect(s720.breakpoint).assertEqual('md');
      expect(s720.bookshelfColumns).assertEqual(4);

      const s840: OmniLayoutSpec = resolveOmniLayoutSpec(840);
      expect(s840.breakpoint).assertEqual('lg');
      expect(s840.pageMarginVp).assertEqual(32);
      expect(s840.gutterVp).assertEqual(20);
      expect(s840.bookshelfColumns).assertEqual(6);
      expect(s840.bookshelfColSpan).assertEqual(4);
      expect(s840.hudBarMaxWidthVp).assertEqual(560);
      expect(s840.sidePaneWidthVp).assertEqual(400);
      expect(s840.listDetailLeftCols).assertEqual(9);
      expect(s840.listDetailRightCols).assertEqual(15);

      const s1080: OmniLayoutSpec = resolveOmniLayoutSpec(1080);
      expect(s1080.breakpoint).assertEqual('lg');
      expect(s1080.bookshelfColumns).assertEqual(6);

      const sNeg: OmniLayoutSpec = resolveOmniLayoutSpec(-10);
      expect(sNeg.breakpoint).assertEqual('sm');
      expect(sNeg.bookshelfColumns).assertEqual(3);
      expect(sNeg.hudBarMaxWidthVp).assertEqual(0);

      const sNaN: OmniLayoutSpec = resolveOmniLayoutSpec(Number.NaN);
      expect(sNaN.breakpoint).assertEqual('sm');
      expect(sNaN.bookshelfColumns).assertEqual(3);
      expect(sNaN.hudBarMaxWidthVp).assertEqual(0);

      const sZero: OmniLayoutSpec = resolveOmniLayoutSpec(0);
      expect(sZero.breakpoint).assertEqual('sm');
      expect(sZero.bookshelfColumns).assertEqual(3);
      expect(sZero.hudBarMaxWidthVp).assertEqual(0);

      const sInf: OmniLayoutSpec = resolveOmniLayoutSpec(Number.POSITIVE_INFINITY);
      expect(sInf.breakpoint).assertEqual('sm');
      expect(sInf.bookshelfColumns).assertEqual(3);
      expect(sInf.hudBarMaxWidthVp).assertEqual(0);
    });

    it('resolveReaderGlassStyle_producesValidHexAlphaAndWcagContrast', 0, () => {
      const lightGlass: OmniGlassStyle = resolveReaderGlassStyle('#FFFFFF', false);
      expect(lightGlass.fillHex).assertEqual('#E0FFFFFF');
      expect(lightGlass.fillFallbackHex).assertEqual('#F9FFFFFF');
      expect(lightGlass.strokeTopHex).assertEqual('#80FFFFFF');
      expect(lightGlass.strokeOuterHex).assertEqual('#161A1918');
      expect(lightGlass.blurRadius).assertEqual(18);
      expect(lightGlass.inkPrimaryHex).assertEqual('#1A1918');
      assertGlassContrast(lightGlass);

      const sepiaGlass: OmniGlassStyle = resolveReaderGlassStyle('#F5ECD7', false);
      expect(sepiaGlass.fillHex.startsWith('#E0')).assertTrue();
      expect(sepiaGlass.fillFallbackHex.startsWith('#F9')).assertTrue();
      expect(sepiaGlass.inkPrimaryHex).assertEqual('#1A1918');
      assertGlassContrast(sepiaGlass);

      const greenGlass: OmniGlassStyle = resolveReaderGlassStyle('#DCEAD6', false);
      expect(greenGlass.fillHex.startsWith('#E0')).assertTrue();
      expect(greenGlass.fillFallbackHex.startsWith('#F9')).assertTrue();
      expect(greenGlass.inkPrimaryHex).assertEqual('#1A1918');
      assertGlassContrast(greenGlass);

      const darkGlass: OmniGlassStyle = resolveReaderGlassStyle('#111214', true);
      expect(darkGlass.fillHex.startsWith('#DB')).assertTrue();
      expect(darkGlass.fillFallbackHex.startsWith('#F7')).assertTrue();
      expect(darkGlass.strokeTopHex).assertEqual('#24FFFFFF');
      expect(darkGlass.strokeOuterHex).assertEqual('#14FFFFFF');
      expect(darkGlass.blurRadius).assertEqual(20);
      expect(darkGlass.inkPrimaryHex).assertEqual('#EAECEF');
      assertGlassContrast(darkGlass);

      const customGlass: OmniGlassStyle = resolveReaderGlassStyle('#123456', true);
      expect(customGlass.fillHex.startsWith('#DB')).assertTrue();
      expect(customGlass.inkPrimaryHex).assertEqual('#EAECEF');
      assertGlassContrast(customGlass);

      const shortGlass: OmniGlassStyle = resolveReaderGlassStyle('#ABC', false);
      expect(shortGlass.fillHex).assertEqual(resolveReaderGlassStyle('#AABBCC', false).fillHex);
      assertGlassContrast(shortGlass);

      const argbGlass: OmniGlassStyle = resolveReaderGlassStyle('#80F5ECD7', false);
      expect(argbGlass.fillHex).assertEqual(sepiaGlass.fillHex);
      assertGlassContrast(argbGlass);

      const signedInvalid: OmniGlassStyle = resolveReaderGlassStyle('-12345', false);
      expect(signedInvalid.fillHex).assertEqual(resolveReaderGlassStyle('#F6F5F1', false).fillHex);
      assertGlassContrast(signedInvalid);

      const invalidLight: OmniGlassStyle = resolveReaderGlassStyle('not-a-color', false);
      const expectedLightFallback: OmniGlassStyle = resolveReaderGlassStyle('#F6F5F1', false);
      expect(invalidLight.fillHex).assertEqual(expectedLightFallback.fillHex);
      expect(invalidLight.fillFallbackHex).assertEqual(expectedLightFallback.fillFallbackHex);
      assertGlassContrast(invalidLight);

      const invalidDark: OmniGlassStyle = resolveReaderGlassStyle('not-a-color', true);
      const expectedDarkFallback: OmniGlassStyle = resolveReaderGlassStyle('#1B1C20', true);
      expect(invalidDark.fillHex).assertEqual(expectedDarkFallback.fillHex);
      expect(invalidDark.fillFallbackHex).assertEqual(expectedDarkFallback.fillFallbackHex);
      assertGlassContrast(invalidDark);
    });

    it('motionSpec_andReduceMotionHelpers_matchFrozenContract', 0, () => {
      expect(OMNI_MOTION.pressScale).assertEqual(0.97);
      expect(OMNI_MOTION.pressSpringResponse).assertEqual(0.22);
      expect(OMNI_MOTION.pressSpringDampingFraction).assertEqual(0.92);
      expect(OMNI_MOTION.pillSlideResponse).assertEqual(0.26);
      expect(OMNI_MOTION.pillSlideDampingFraction).assertEqual(0.94);
      expect(OMNI_MOTION.sheetEnterMs).assertEqual(240);
      expect(OMNI_MOTION.sheetExitMs).assertEqual(180);
      expect(OMNI_MOTION.numberRollMs).assertEqual(180);

      expect(resolveMotionDurationMs(240, false)).assertEqual(240);
      expect(resolveMotionDurationMs(240, true)).assertEqual(0);
      expect(resolveMotionDurationMs(-5, false)).assertEqual(0);
      expect(resolveMotionDurationMs(Number.NaN, false)).assertEqual(0);

      expect(resolvePressScale(false, false)).assertEqual(1.0);
      expect(resolvePressScale(true, false)).assertEqual(0.97);
      expect(resolvePressScale(true, true)).assertEqual(1.0);
      expect(resolvePressScale(false, true)).assertEqual(1.0);

      expect(OMNI_REDUCE_MOTION_STORAGE_KEY).assertEqual('omniReduceMotion');
      expect(resolveEffectiveReduceMotion(false, false)).assertEqual(false);
      expect(resolveEffectiveReduceMotion(true, false)).assertEqual(true);
      expect(resolveEffectiveReduceMotion(false, true)).assertEqual(true);
      expect(resolveEffectiveReduceMotion(true, true)).assertEqual(true);

      expect(WEREAD_TOKENS.radiusCover).assertEqual(OMNI_SHAPES.radiusCover);
      expect(WEREAD_TOKENS.radiusControl).assertEqual(OMNI_SHAPES.radiusControl);
      expect(WEREAD_TOKENS.radiusCard).assertEqual(OMNI_SHAPES.radiusCard);
      expect(WEREAD_TOKENS.radiusSheet).assertEqual(OMNI_SHAPES.radiusSheet);
      expect(WEREAD_TOKENS.radiusPill).assertEqual(OMNI_SHAPES.radiusPill);
      expect(WEREAD_TOKENS.hairlineBorderWidth).assertEqual(OMNI_SHAPES.borderWidth);
      expect(OMNI_READABLE_MAX_WIDTH_VP).assertEqual(720);
    });
  });
}
