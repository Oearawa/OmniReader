import { describe, it, expect } from '@ohos/hypium';
import { CustomThemeRecord } from 'core_model';
import {
  OmniGlassStyle,
  resolveReaderGlassStyle,
  wcagContrastRatio,
} from '../main/ets/common/OmniDesignTokens';
import { OmniLayoutSpec, resolveOmniLayoutSpec } from '../main/ets/common/OmniGridSystem';
import { resolveReaderThemeBgHex } from '../main/ets/reader/WeReadReaderHud';

function parseRgbHex(argbHex: string): number {
  const clean: string = argbHex.startsWith('#') ? argbHex.substring(1) : argbHex;
  if (clean.length === 8) {
    return parseInt(clean.substring(2), 16) & 0xFFFFFF;
  }
  return parseInt(clean, 16) & 0xFFFFFF;
}

function makeCustomTheme(
  themeId: string,
  name: string,
  backgroundHex: string,
  isDark: boolean,
  deleted: boolean = false,
): CustomThemeRecord {
  return {
    themeId: themeId,
    name: name,
    backgroundHex: backgroundHex,
    textHex: isDark ? '#EAECEF' : '#1A1918',
    secondaryTextHex: isDark ? '#9296A0' : '#63605A',
    accentHex: '#2F80ED',
    isDark: isDark,
    createdAt: 1700000000000,
    updatedAt: 1700000000000,
    deleted: deleted,
  };
}

function assertContrastAtLeast45(bgHex: string, isDark: boolean): void {
  const style: OmniGlassStyle = resolveReaderGlassStyle(bgHex, isDark);
  const fillRgb: number = parseRgbHex(style.fillHex);
  const primaryRgb: number = parseRgbHex(style.inkPrimaryHex);
  const secondaryRgb: number = parseRgbHex(style.inkSecondaryHex);
  expect(wcagContrastRatio(primaryRgb, fillRgb) >= 4.5).assertTrue();
  expect(wcagContrastRatio(secondaryRgb, fillRgb) >= 4.5).assertTrue();
}

export default function readerHudPhase1Test(): void {
  describe('ReaderHudPhase1Test', () => {
    it('resolveReaderThemeBgHex_mapsBuiltinCustomAndFallbackWires', 0, () => {
      const customThemes: CustomThemeRecord[] = [
        makeCustomTheme('parchment', '旧羊皮', '#EFE3C8', false, false),
        makeCustomTheme('midnight', '午夜蓝', '#0F172A', true, false),
        makeCustomTheme('removed', '已删除', '#123456', true, true),
      ];

      expect(resolveReaderThemeBgHex('light', customThemes)).assertEqual('#FFFFFF');
      expect(resolveReaderThemeBgHex('sepia', customThemes)).assertEqual('#F5EFE4');
      expect(resolveReaderThemeBgHex('green', customThemes)).assertEqual('#DCEAD6');
      expect(resolveReaderThemeBgHex('dark', customThemes)).assertEqual('#111214');
      expect(resolveReaderThemeBgHex('custom:parchment', customThemes)).assertEqual('#EFE3C8');
      expect(resolveReaderThemeBgHex('custom:midnight', customThemes)).assertEqual('#0F172A');
      expect(resolveReaderThemeBgHex('custom:removed', customThemes)).assertEqual('#F5EFE4');
      expect(resolveReaderThemeBgHex('custom:missing', customThemes)).assertEqual('#F5EFE4');
      expect(resolveReaderThemeBgHex('unknown', customThemes)).assertEqual('#F5EFE4');
    });

    it('resolveReaderGlassStyle_meetsWcagContrastForAllReaderThemes', 0, () => {
      const customThemes: CustomThemeRecord[] = [
        makeCustomTheme('warm_sand', '暖沙', '#F2E5CF', false, false),
        makeCustomTheme('slate_night', '石板夜', '#18202B', true, false),
      ];

      assertContrastAtLeast45(resolveReaderThemeBgHex('light', customThemes), false);
      assertContrastAtLeast45(resolveReaderThemeBgHex('sepia', customThemes), false);
      assertContrastAtLeast45(resolveReaderThemeBgHex('green', customThemes), false);
      assertContrastAtLeast45(resolveReaderThemeBgHex('dark', customThemes), true);
      assertContrastAtLeast45(resolveReaderThemeBgHex('custom:warm_sand', customThemes), false);
      assertContrastAtLeast45(resolveReaderThemeBgHex('custom:slate_night', customThemes), true);
      assertContrastAtLeast45(resolveReaderThemeBgHex('unknown', customThemes), false);
    });

    it('resolveOmniLayoutSpec_separatesCompactAndSupportingPaneWidths', 0, () => {
      const s390: OmniLayoutSpec = resolveOmniLayoutSpec(390);
      expect(s390.breakpoint).assertEqual('sm');
      expect(s390.sidePaneWidthVp).assertEqual(0);
      expect(s390.hudBarMaxWidthVp).assertEqual(358);

      const s600: OmniLayoutSpec = resolveOmniLayoutSpec(600);
      expect(s600.breakpoint).assertEqual('md');
      expect(s600.sidePaneWidthVp).assertEqual(360);
      expect(s600.hudBarMaxWidthVp).assertEqual(560);

      const s840: OmniLayoutSpec = resolveOmniLayoutSpec(840);
      expect(s840.breakpoint).assertEqual('lg');
      expect(s840.sidePaneWidthVp).assertEqual(400);
      expect(s840.hudBarMaxWidthVp).assertEqual(560);

      const s1080: OmniLayoutSpec = resolveOmniLayoutSpec(1080);
      expect(s1080.breakpoint).assertEqual('lg');
      expect(s1080.sidePaneWidthVp).assertEqual(400);
      expect(s1080.hudBarMaxWidthVp).assertEqual(560);
    });
  });
}
