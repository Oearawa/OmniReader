import { describe, it, expect } from '@ohos/hypium';
import {
  CustomThemeRecord,
  InMemoryPersistenceStore,
  ReadingSessionRecord,
  TtsSkipRuleConfig,
  applyTtsSkipRules,
  buildBackupBundle,
  buildMonthlyReadingHeatmap,
  buildReadingHeatmap,
  clampReaderSettings,
  computeContrastRatio,
  decodeAndValidateBackupEntries,
  encodeBackupEntries,
  extractCustomThemeId,
  isValidThemeWire,
  listBooksForDate,
  mergeCustomThemes,
  resolveActiveCustomTheme,
  restoreBackupIntoStore,
  validateBackupEntryPath,
} from '../../Index';

export default function customThemeAndHeatmapModelsTest(): void {
  describe('CustomThemeAndHeatmapModelsTest', () => {
    it('computes_wcag_contrast_ratios_matching_shared_vectors', 0, () => {
      const bw = computeContrastRatio('#000000', '#FFFFFF');
      expect(bw >= 20.95 && bw <= 21.05).assertTrue();

      const same = computeContrastRatio('#336699', '#336699');
      expect(same >= 0.99 && same <= 1.01).assertTrue();

      const sepia = computeContrastRatio('#2C261E', '#F5EFE4');
      expect(sepia >= 12.5 && sepia <= 13.5).assertTrue();

      const low = computeContrastRatio('#999999', '#CCCCCC');
      expect(low >= 1.5 && low <= 1.8).assertTrue();
    });

    it('applies_tts_skip_rules_with_malformed_regex_safety', 0, () => {
      const cfg: TtsSkipRuleConfig = {
        skipBracketedNotes: true,
        skipUrlsAndEmails: true,
        skipSymbolOnlyLines: true,
        customSkipPatterns: ['^本章完$', '[invalid('],
      };
      const input =
        '第一章 开始\n======\n正文第一句（PS：作者明天加更）继续阅读。\n详情见 https://example.com/book 或联系 test@example.com 谢谢。\n[注：此处有典故]第二句正文。\n---***---\n本章完';
      const expected = '第一章 开始\n正文第一句继续阅读。\n详情见 或联系 谢谢。\n第二句正文。';
      expect(applyTtsSkipRules(input, cfg)).assertEqual(expected);

      const disabledCfg: TtsSkipRuleConfig = {
        skipBracketedNotes: false,
        skipUrlsAndEmails: false,
        skipSymbolOnlyLines: false,
        customSkipPatterns: [],
      };
      expect(applyTtsSkipRules('正文（PS：保留） https://a.local', disabledCfg))
        .assertEqual('正文（PS：保留） https://a.local');
    });

    it('builds_reading_heatmap_matching_shared_vectors_and_monthly_leap_year', 0, () => {
      const sessions: ReadingSessionRecord[] = [
        { sessionId: 's1', bookId: 'b1', bookFingerprint: 'b1', bookTitle: '书1', dateKey: '2026-11-22', durationSec: 60, startedAt: 1, endedAt: 2, deviceId: 'd' },
        { sessionId: 's2', bookId: 'b1', bookFingerprint: 'b1', bookTitle: '书1', dateKey: '2026-11-23', durationSec: 900, startedAt: 1, endedAt: 2, deviceId: 'd' },
        { sessionId: 's3', bookId: 'b2', bookFingerprint: 'b2', bookTitle: '书2', dateKey: '2026-11-24', durationSec: 1800, startedAt: 1, endedAt: 2, deviceId: 'd' },
        { sessionId: 's4', bookId: 'b1', bookFingerprint: 'b1', bookTitle: '书1', dateKey: '2026-11-26', durationSec: 3600, startedAt: 1, endedAt: 2, deviceId: 'd' },
        { sessionId: 's5', bookId: 'b2', bookFingerprint: 'b2', bookTitle: '书2', dateKey: '2026-11-26', durationSec: 300, startedAt: 1, endedAt: 2, deviceId: 'd' },
        { sessionId: 's6', bookId: 'b1', bookFingerprint: 'b1', bookTitle: '书1', dateKey: '2026-11-27', durationSec: 840, startedAt: 1, endedAt: 2, deviceId: 'd' },
        { sessionId: 's7', bookId: 'b1', bookFingerprint: 'b1', bookTitle: '书1', dateKey: '2026-11-28', durationSec: 2400, startedAt: 1, endedAt: 2, deviceId: 'd' },
      ];
      const summary = buildReadingHeatmap(sessions, '2026-11-28', 7);
      expect(summary.totalActiveDays).assertEqual(6);
      expect(summary.longestStreakDays).assertEqual(3);
      expect(summary.currentStreakDays).assertEqual(3);
      expect(summary.totalDurationSec).assertEqual(9900);
      expect(summary.cells.map((c) => c.level).join(',')).assertEqual('1,2,3,0,4,1,3');
      expect(summary.cells.map((c) => c.bookCount).join(',')).assertEqual('1,1,1,0,2,1,1');

      const leap = buildMonthlyReadingHeatmap([], 2024, 2);
      expect(leap.cells.length).assertEqual(29);
      const nonLeap = buildMonthlyReadingHeatmap([], 2025, 2);
      expect(nonLeap.cells.length).assertEqual(28);

      const dayBooks = listBooksForDate(sessions, '2026-11-26');
      expect(dayBooks.length).assertEqual(2);
      expect(dayBooks[0].bookId).assertEqual('b1');
      expect(dayBooks[0].durationSec).assertEqual(3600);
    });

    it('preserves_custom_theme_wire_and_round_trips_backup_with_legacy_compat', 0, async () => {
      expect(isValidThemeWire('custom:warm_linen_01')).assertTrue();
      expect(isValidThemeWire('custom:bad/theme')).assertFalse();
      expect(extractCustomThemeId('custom:warm_linen_01')).assertEqual('warm_linen_01');
      expect(clampReaderSettings({ theme: 'custom:warm_linen_01' }).theme).assertEqual('custom:warm_linen_01');
      expect(clampReaderSettings({ theme: 'custom:bad/theme' }).theme).assertEqual('sepia');
      expect(validateBackupEntryPath('custom_themes.json')).assertTrue();

      const storeA = new InMemoryPersistenceStore();
      const theme: CustomThemeRecord = {
        themeId: 'warm_linen_01',
        name: '暖亚麻',
        backgroundHex: '#F7F1E3',
        textHex: '#2A241B',
        secondaryTextHex: '#7A6F60',
        accentHex: '#1B88EE',
        isDark: false,
        createdAt: 100,
        updatedAt: 200,
        deleted: false,
      };
      await storeA.customThemes.upsert(theme);
      await storeA.settings.saveSettings(clampReaderSettings({ theme: 'custom:warm_linen_01', updatedAt: 500 }));

      const activeList = await storeA.customThemes.listActive();
      expect(resolveActiveCustomTheme('custom:warm_linen_01', activeList) !== null).assertTrue();
      expect(resolveActiveCustomTheme('custom:missing', activeList) === null).assertTrue();

      const bundle = await buildBackupBundle(storeA);
      const entries = encodeBackupEntries(bundle);
      expect(entries.has('custom_themes.json')).assertTrue();

      const storeB = new InMemoryPersistenceStore();
      const decoded = decodeAndValidateBackupEntries(entries);
      await restoreBackupIntoStore(storeB, decoded);
      const restored = await storeB.customThemes.listActive();
      expect(restored.length).assertEqual(1);
      expect(restored[0].name).assertEqual('暖亚麻');

      // Legacy archive without custom_themes.json
      entries.delete('custom_themes.json');
      const legacyDecoded = decodeAndValidateBackupEntries(entries);
      expect((legacyDecoded.bundle.customThemes ?? []).length).assertEqual(0);

      // LWW merge with tombstone
      const merged = mergeCustomThemes(
        [theme],
        [{
          themeId: 'warm_linen_01',
          name: '暖亚麻',
          backgroundHex: '#F7F1E3',
          textHex: '#2A241B',
          secondaryTextHex: '#7A6F60',
          accentHex: '#1B88EE',
          isDark: false,
          createdAt: 100,
          updatedAt: 200,
          deleted: true,
        }],
      );
      expect(merged.length).assertEqual(1);
      expect(merged[0].deleted).assertTrue();
    });
  });
}
