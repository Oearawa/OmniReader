import { describe, expect, it } from '@ohos/hypium';
import {
  InMemoryPersistenceStore,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  buildBackupBundle,
  decodeAndValidateBackupEntries,
  encodeBackupEntries,
  restoreBackupIntoStore,
  validateBackupEntryPath,
} from '../../Index';

export default function replaceRuleAndSourceCheckModelsTest(): void {
  describe('ReplaceRuleAndSourceCheckModelsTest', () => {
    it('applies_ordered_rules_protects_image_anchors_and_skips_bad_regex', 0, () => {
      ReplaceRuleEngine.clearCompiledCache();
      const rules: ReplaceRuleRecord[] = [
        {
          id: 'r-2',
          name: '去水印',
          groupName: '广告',
          pattern: '[水印] ',
          replacement: '',
          isRegex: false,
          enabled: true,
          scope: '龙族',
          excludeScope: '',
          applyToTitle: false,
          applyToContent: true,
          sortOrder: 20,
          createdAt: 1,
          updatedAt: 1,
          deleted: false,
        },
        {
          id: 'r-1',
          name: '去域名广告',
          groupName: '广告',
          pattern: '请记住本站域名[:：]?\\S*',
          replacement: '',
          isRegex: true,
          enabled: true,
          scope: '',
          excludeScope: '',
          applyToTitle: false,
          applyToContent: true,
          sortOrder: 10,
          createdAt: 1,
          updatedAt: 1,
          deleted: false,
        },
        {
          id: 'r-bad-regex',
          name: '畸形正则',
          groupName: '',
          pattern: '[unclosed(',
          replacement: '',
          isRegex: true,
          enabled: true,
          scope: '',
          excludeScope: '',
          applyToTitle: false,
          applyToContent: true,
          sortOrder: 5,
          createdAt: 1,
          updatedAt: 1,
          deleted: false,
        },
      ];
      const text = '正文前\n[[OMNI_IMG:fig_01|alt=插图请记住本站域名:abc.com]]\n请记住本站域名:abc.com\n[水印] 真实内容';
      const res = ReplaceRuleEngine.applyToText(
        text,
        rules,
        { bookTitle: '龙族', bookId: 'local:4a90b6cd', sourceId: '', target: 'content' },
        10,
      );
      expect(res.text).assertEqual('正文前\n[[OMNI_IMG:fig_01|alt=插图请记住本站域名:abc.com]]\n\n真实内容');
      expect(res.invalidRuleIds.length).assertEqual(1);
      expect(res.invalidRuleIds[0]).assertEqual('r-bad-regex');
      expect(ReplaceRuleEngine.compiledCacheSize()).assertEqual(1);
    });

    it('parses_replace_rules_json_report', 0, () => {
      const report = ReplaceRuleEngine.parseReplaceRulesJson(
        '[{"id":101,"name":"去广告","group":"通用","pattern":"AD\\\\d+","replacement":"","isEnabled":true,"isRegex":true,"scope":"","scopeTitle":false,"scopeContent":true,"order":5},{"name":"","pattern":""}]',
        1764000000000,
      );
      expect(report.imported.length).assertEqual(1);
      expect(report.rejectedCount).assertEqual(1);
      expect(report.imported[0].name).assertEqual('去广告');
      expect(report.imported[0].groupName).assertEqual('通用');
    });

    it('persists_replace_rules_and_optional_backup_entry', 0, async () => {
      expect(validateBackupEntryPath('replace_rules.json')).assertTrue();
      const presets = ReplaceRuleEngine.defaultPresetRules(1000);
      expect(presets.length).assertEqual(3);
      expect(presets[0].enabled).assertFalse();

      const srcStore = new InMemoryPersistenceStore();
      const activeRule: ReplaceRuleRecord = {
        id: presets[0].id,
        name: presets[0].name,
        groupName: presets[0].groupName,
        pattern: presets[0].pattern,
        replacement: presets[0].replacement,
        isRegex: presets[0].isRegex,
        enabled: true,
        scope: '',
        excludeScope: '',
        applyToTitle: false,
        applyToContent: true,
        sortOrder: 10,
        createdAt: 1000,
        updatedAt: 2000,
        deleted: false,
      };
      await srcStore.replaceRules.upsert(activeRule);
      await srcStore.replaceRules.setBookReplaceEnabled('book-1', false);
      expect(await srcStore.replaceRules.isBookReplaceEnabled('book-1')).assertFalse();
      expect(await srcStore.replaceRules.isBookReplaceEnabled('book-2')).assertTrue();

      const bundle = await buildBackupBundle(srcStore, {}, [], 5000, 'HARMONYOS');
      const entries = encodeBackupEntries(bundle);
      expect(entries.has('replace_rules.json')).assertTrue();
      const decoded = decodeAndValidateBackupEntries(entries);
      const dstStore = new InMemoryPersistenceStore();
      await restoreBackupIntoStore(dstStore, decoded);
      const restored = await dstStore.replaceRules.listActive();
      expect(restored.length).assertEqual(1);
      expect(restored[0].id).assertEqual(activeRule.id);

      // Backward compatibility when replace_rules.json is absent
      entries.delete('replace_rules.json');
      const legacy = decodeAndValidateBackupEntries(entries);
      expect((legacy.bundle.replaceRules ?? []).length).assertEqual(0);
    });
  });
}
