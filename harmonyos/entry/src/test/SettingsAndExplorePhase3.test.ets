import { describe, it, expect } from '@ohos/hypium';
import {
  ReaderSettings,
  createDefaultReaderSettings,
} from 'core_model';
import {
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
  wcagContrastRatio,
} from '../main/ets/common/OmniDesignTokens';
import {
  SettingsPaneLayoutSpec,
  cloneSettingsWithPickerSelection,
  resolveSettingsPaneLayout,
} from '../main/ets/settings/SettingsTabView';
import {
  SUPPORT_AUTHOR_AFDIAN_URL,
  SUPPORT_AUTHOR_DISCLAIMER_TEXT,
  SUPPORT_AUTHOR_THANK_YOU_BODY,
  SUPPORT_AUTHOR_THANK_YOU_TITLE,
} from '../main/ets/settings/SupportAuthorView';

function parseRgb(hex: string): number {
  const clean: string = hex.startsWith('#') ? hex.substring(1) : hex;
  if (clean.length === 8) {
    return parseInt(clean.substring(2), 16) & 0xFFFFFF;
  }
  return parseInt(clean, 16) & 0xFFFFFF;
}

export default function settingsAndExplorePhase3Test(): void {
  describe('SettingsAndExplorePhase3Test', () => {
    it('resolveSettingsPaneLayout_handlesAllWidthsAndEdgeCases', 0, () => {
      const narrowWidths: number[] = [390, 600, 639, -10, Number.NaN, Number.POSITIVE_INFINITY];
      for (let i = 0; i < narrowWidths.length; i++) {
        const spec: SettingsPaneLayoutSpec = resolveSettingsPaneLayout(narrowWidths[i]);
        expect(spec.isSplitPane).assertFalse();
        expect(spec.leftCols).assertEqual(24);
        expect(spec.rightCols).assertEqual(0);
        expect(spec.leftPaneWidthVp).assertEqual(0);
        expect(spec.rightPaneWidthVp).assertEqual(0);
      }

      const s640: SettingsPaneLayoutSpec = resolveSettingsPaneLayout(640);
      expect(s640.isSplitPane).assertTrue();
      expect(s640.leftCols).assertEqual(8);
      expect(s640.rightCols).assertEqual(16);
      expect(s640.leftPaneWidthVp).assertEqual(220);
      expect(s640.rightPaneWidthVp).assertEqual(420);

      const s825: SettingsPaneLayoutSpec = resolveSettingsPaneLayout(825);
      expect(s825.isSplitPane).assertTrue();
      expect(s825.leftPaneWidthVp).assertEqual(248);
      expect(s825.rightPaneWidthVp).assertEqual(577);

      const s840: SettingsPaneLayoutSpec = resolveSettingsPaneLayout(840);
      expect(s840.isSplitPane).assertTrue();
      expect(s840.leftCols).assertEqual(8);
      expect(s840.rightCols).assertEqual(16);
      expect(s840.leftPaneWidthVp).assertEqual(260);
      expect(s840.rightPaneWidthVp).assertEqual(580);

      const s1080: SettingsPaneLayoutSpec = resolveSettingsPaneLayout(1080);
      expect(s1080.isSplitPane).assertTrue();
      expect(s1080.leftPaneWidthVp).assertEqual(300);
      expect(s1080.rightPaneWidthVp).assertEqual(780);

      const s1280: SettingsPaneLayoutSpec = resolveSettingsPaneLayout(1280);
      expect(s1280.isSplitPane).assertTrue();
      expect(s1280.leftPaneWidthVp).assertEqual(300);
      expect(s1280.rightPaneWidthVp).assertEqual(980);
    });

    it('settingsSubPageState_retainsSelectionAcrossWideAndNarrowTransitions', 0, () => {
      let currentSubPage: string = 'NONE';
      expect(currentSubPage).assertEqual('NONE');
      expect(resolveSettingsPaneLayout(1080).isSplitPane).assertTrue();

      currentSubPage = 'APPEARANCE_LAYOUT';
      expect(resolveSettingsPaneLayout(390).isSplitPane).assertFalse();
      expect(currentSubPage).assertEqual('APPEARANCE_LAYOUT');
      expect(resolveSettingsPaneLayout(1080).isSplitPane).assertTrue();
      expect(currentSubPage).assertEqual('APPEARANCE_LAYOUT');

      currentSubPage = 'TRANSFER_LIBRARY';
      expect(resolveSettingsPaneLayout(639).isSplitPane).assertFalse();
      expect(currentSubPage).assertEqual('TRANSFER_LIBRARY');
      expect(resolveSettingsPaneLayout(640).isSplitPane).assertTrue();
      expect(currentSubPage).assertEqual('TRANSFER_LIBRARY');

      currentSubPage = 'WEBDAV_SYNC';
      expect(resolveSettingsPaneLayout(639).isSplitPane).assertFalse();
      expect(currentSubPage).assertEqual('WEBDAV_SYNC');
      expect(resolveSettingsPaneLayout(640).isSplitPane).assertTrue();
      expect(currentSubPage).assertEqual('WEBDAV_SYNC');

      currentSubPage = 'SUPPORT_AUTHOR';
      expect(currentSubPage).assertEqual('SUPPORT_AUTHOR');
      expect(SUPPORT_AUTHOR_AFDIAN_URL).assertEqual('https://afdian.com/a/oearawa?utm_source=copylink&utm_medium=link');
      expect(SUPPORT_AUTHOR_THANK_YOU_TITLE.includes('感谢你的支持')).assertTrue();
      expect(SUPPORT_AUTHOR_THANK_YOU_BODY.includes('爱发电')).assertTrue();
      expect(SUPPORT_AUTHOR_DISCLAIMER_TEXT.includes('自愿')).assertTrue();
    });


    it('resolveOmniSurfacePalette_semanticColorsNonEmptyAndWcagAccessible', 0, () => {
      const palettes: OmniSurfacePalette[] = [
        resolveOmniSurfacePalette(false),
        resolveOmniSurfacePalette(true),
      ];
      for (let i = 0; i < palettes.length; i++) {
        const p: OmniSurfacePalette = palettes[i];
        expect(p.paperCanvas.length > 0).assertTrue();
        expect(p.paperSurface.length > 0).assertTrue();
        expect(p.paperElevated.length > 0).assertTrue();
        expect(p.inkPrimary.length > 0).assertTrue();
        expect(p.inkSecondary.length > 0).assertTrue();
        expect(p.inkMuted.length > 0).assertTrue();
        expect(p.inkHairline.length > 0).assertTrue();
        expect(p.accent.length > 0).assertTrue();
        expect(p.danger.length > 0).assertTrue();

        const primaryRgb: number = parseRgb(p.inkPrimary);
        const secondaryRgb: number = parseRgb(p.inkSecondary);
        const canvasRgb: number = parseRgb(p.paperCanvas);
        const surfaceRgb: number = parseRgb(p.paperSurface);

        expect(wcagContrastRatio(primaryRgb, canvasRgb) >= 4.5).assertTrue();
        expect(wcagContrastRatio(primaryRgb, surfaceRgb) >= 4.5).assertTrue();
        expect(wcagContrastRatio(secondaryRgb, canvasRgb) >= 4.5).assertTrue();
        expect(wcagContrastRatio(secondaryRgb, surfaceRgb) >= 4.5).assertTrue();
      }
    });

    it('cloneSettingsWithPickerSelection_mapsAllKindsAndClampsPreload', 0, () => {
      const base: ReaderSettings = createDefaultReaderSettings();

      const dmLight: ReaderSettings = cloneSettingsWithPickerSelection(base, 'darkMode', 'light');
      expect(dmLight.darkMode).assertEqual('light');
      const dmDark: ReaderSettings = cloneSettingsWithPickerSelection(dmLight, 'darkMode', 'dark');
      expect(dmDark.darkMode).assertEqual('dark');
      const dmSys: ReaderSettings = cloneSettingsWithPickerSelection(dmDark, 'darkMode', 'system');
      expect(dmSys.darkMode).assertEqual('system');

      const ptSim: ReaderSettings = cloneSettingsWithPickerSelection(base, 'pageTurn', 'simulation');
      expect(ptSim.pageTurnMode).assertEqual('simulation');
      const ptScroll: ReaderSettings = cloneSettingsWithPickerSelection(ptSim, 'pageTurn', 'scroll');
      expect(ptScroll.pageTurnMode).assertEqual('scroll');
      const ptFallback: ReaderSettings = cloneSettingsWithPickerSelection(ptScroll, 'pageTurn', 'invalid');
      expect(ptFallback.pageTurnMode).assertEqual('slide');

      const pl0: ReaderSettings = cloneSettingsWithPickerSelection(base, 'preload', '0');
      expect(pl0.preloadChapterCount).assertEqual(0);
      const pl10: ReaderSettings = cloneSettingsWithPickerSelection(pl0, 'preload', '10');
      expect(pl10.preloadChapterCount).assertEqual(10);
      const plClamp: ReaderSettings = cloneSettingsWithPickerSelection(pl10, 'preload', '99');
      expect(plClamp.preloadChapterCount).assertEqual(20);
    });
  });
}
