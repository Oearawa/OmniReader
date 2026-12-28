import { describe, expect, it } from '@ohos/hypium';
import {
  FeatureModuleConfig,
  ReaderSettings,
  createDefaultFeatureModuleConfig,
  createDefaultReaderSettings,
  decodeReaderSettings,
  encodeReaderSettings,
  sanitizeFeatureModuleConfig,
} from '../main/ets/model/PersistenceModels';
import { mergeReaderSettings as mergeReaderSettingsFromStats } from '../main/ets/model/ReadingStatsAndSyncMerge';

export default function featureModulesContractTest(): void {
  describe('FeatureModulesContractTest', () => {
    it('default_reader_settings_featureModules_all_true', 0, () => {
      const defaults: ReaderSettings = createDefaultReaderSettings();
      const fm: FeatureModuleConfig = sanitizeFeatureModuleConfig(defaults.featureModules);
      expect(fm.ttsEnabled).assertTrue();
      expect(fm.syncAndBackupEnabled).assertTrue();
      expect(fm.transferAndOpdsEnabled).assertTrue();
      expect(fm.statsAndCustomStylingEnabled).assertTrue();
    });

    it('encode_and_decode_reader_settings_round_trip_partial_false_flags', 0, () => {
      const base: ReaderSettings = createDefaultReaderSettings();
      const customModules: FeatureModuleConfig = {
        ttsEnabled: true,
        syncAndBackupEnabled: false,
        transferAndOpdsEnabled: false,
        statsAndCustomStylingEnabled: true,
      };
      const modified: ReaderSettings = {
        schemaVersion: base.schemaVersion,
        theme: base.theme,
        fontSizeSp: base.fontSizeSp,
        lineHeightMultiplier: base.lineHeightMultiplier,
        letterSpacingEm: base.letterSpacingEm,
        paragraphSpacingDp: base.paragraphSpacingDp,
        pageTurnMode: base.pageTurnMode,
        dualColumnMode: base.dualColumnMode,
        ttsSpeechRate: base.ttsSpeechRate,
        featureModules: customModules,
        updatedAt: 1700000000000,
      };
      const encoded: string = encodeReaderSettings(modified);
      const decoded: ReaderSettings = decodeReaderSettings(encoded);
      const fm: FeatureModuleConfig = sanitizeFeatureModuleConfig(decoded.featureModules);
      expect(fm.ttsEnabled).assertTrue();
      expect(fm.syncAndBackupEnabled).assertFalse();
      expect(fm.transferAndOpdsEnabled).assertFalse();
      expect(fm.statsAndCustomStylingEnabled).assertTrue();
    });

    it('legacy_json_missing_featureModules_defaults_all_true', 0, () => {
      const legacyJson: string = JSON.stringify({
        schemaVersion: 1,
        theme: 'dark',
        fontSizeSp: 20,
        lineHeightMultiplier: 1.8,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 10,
        pageTurnMode: 'slide',
        dualColumnMode: 'auto',
        ttsSpeechRate: 1.25,
        updatedAt: 1690000000000,
      });
      const decoded: ReaderSettings = decodeReaderSettings(legacyJson);
      const fm: FeatureModuleConfig = sanitizeFeatureModuleConfig(decoded.featureModules);
      expect(decoded.theme).assertEqual('dark');
      expect(decoded.fontSizeSp).assertEqual(20);
      expect(fm.ttsEnabled).assertTrue();
      expect(fm.syncAndBackupEnabled).assertTrue();
      expect(fm.transferAndOpdsEnabled).assertTrue();
      expect(fm.statsAndCustomStylingEnabled).assertTrue();
    });

    it('mergeReaderSettings_preserves_featureModules_across_local_and_remote', 0, () => {
      const localBase: ReaderSettings = createDefaultReaderSettings();
      const localModules: FeatureModuleConfig = {
        ttsEnabled: false,
        syncAndBackupEnabled: true,
        transferAndOpdsEnabled: true,
        statsAndCustomStylingEnabled: false,
      };
      const localSettings: ReaderSettings = {
        schemaVersion: localBase.schemaVersion,
        theme: 'sepia',
        fontSizeSp: 18,
        lineHeightMultiplier: 1.7,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 10,
        pageTurnMode: 'slide',
        dualColumnMode: 'auto',
        ttsSpeechRate: 1.0,
        featureModules: localModules,
        updatedAt: 2000,
      };

      const remoteOlder: ReaderSettings = {
        schemaVersion: 1,
        theme: 'light',
        fontSizeSp: 16,
        lineHeightMultiplier: 1.5,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 8,
        pageTurnMode: 'slide',
        dualColumnMode: 'single',
        ttsSpeechRate: 1.0,
        featureModules: createDefaultFeatureModuleConfig(),
        updatedAt: 1000,
      };
      const keptLocal: ReaderSettings = mergeReaderSettingsFromStats(localSettings, remoteOlder);
      expect(sanitizeFeatureModuleConfig(keptLocal.featureModules).ttsEnabled).assertFalse();
      expect(sanitizeFeatureModuleConfig(keptLocal.featureModules).statsAndCustomStylingEnabled).assertFalse();

      const remoteNewerModules: FeatureModuleConfig = {
        ttsEnabled: false,
        syncAndBackupEnabled: true,
        transferAndOpdsEnabled: false,
        statsAndCustomStylingEnabled: true,
      };
      const remoteNewer: ReaderSettings = {
        schemaVersion: 1,
        theme: 'dark',
        fontSizeSp: 22,
        lineHeightMultiplier: 1.9,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 12,
        pageTurnMode: 'simulation',
        dualColumnMode: 'single',
        ttsSpeechRate: 1.5,
        featureModules: remoteNewerModules,
        updatedAt: 3000,
      };
      const mergedRemote: ReaderSettings = mergeReaderSettingsFromStats(localSettings, remoteNewer);
      expect(mergedRemote.theme).assertEqual('dark');
      expect(sanitizeFeatureModuleConfig(mergedRemote.featureModules).ttsEnabled).assertFalse();
      expect(sanitizeFeatureModuleConfig(mergedRemote.featureModules).transferAndOpdsEnabled).assertFalse();
      expect(sanitizeFeatureModuleConfig(mergedRemote.featureModules).statsAndCustomStylingEnabled).assertTrue();
    });
  });
}
