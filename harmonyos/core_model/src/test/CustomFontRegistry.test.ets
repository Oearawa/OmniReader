import { describe, it, expect } from '@ohos/hypium';
import {
  CustomFontRegistry,
  InMemoryCustomFontStore,
  createDefaultReaderSettings,
  sanitizeFontFamilyWire,
  sanitizeReaderSettings,
} from '../../Index';

export default function customFontRegistryTest(): void {
  describe('CustomFontRegistryTest', () => {
    it('customFontRegistry_importDeleteAndMissingFallback', 0, async () => {
      const store = new InMemoryCustomFontStore();
      const registry = new CustomFontRegistry(store);
      const fakeBytes = new Uint8Array([0x00, 0x01, 0x00, 0x00, 0x10, 0x20]);

      const badExt = await registry.importFont('notes.txt', fakeBytes);
      expect(badExt === null).assertTrue();

      const tinyFile = await registry.importFont('mini.ttf', new Uint8Array([1, 2]));
      expect(tinyFile === null).assertTrue();

      const ttfRecord = await registry.importFont('LXGWWenKai.ttf', fakeBytes, '', 1000);
      expect(ttfRecord !== null).assertTrue();
      if (ttfRecord === null) {
        return;
      }
      expect(ttfRecord.format).assertEqual('ttf');
      expect(ttfRecord.displayName).assertEqual('LXGWWenKai');

      const otfRecord = await registry.importFont('SourceHanSerif.otf', fakeBytes, '', 2000);
      expect(otfRecord !== null).assertTrue();
      if (otfRecord === null) {
        return;
      }
      expect(otfRecord.format).assertEqual('otf');

      const list = await registry.listFonts();
      expect(list.length).assertEqual(2);
      expect(list[0].fontId).assertEqual(otfRecord.fontId);

      const resolved = await registry.resolveFontForRender(`custom:${ttfRecord.fontId}`);
      expect(resolved !== null).assertTrue();
      expect(resolved?.fontId ?? '').assertEqual(ttfRecord.fontId);

      const missingFallback = await registry.resolveFontForRender('custom:absent_other_device');
      expect(missingFallback === null).assertTrue();

      const builtInFallback = await registry.resolveFontForRender('system');
      expect(builtInFallback === null).assertTrue();

      const deleted = await registry.deleteFont(ttfRecord.fontId);
      expect(deleted).assertTrue();
      expect(store.fontFileExists(ttfRecord.filePath)).assertFalse();

      const afterDelete = await registry.resolveFontForRender(`custom:${ttfRecord.fontId}`);
      expect(afterDelete === null).assertTrue();
    });

    it('readerSettings_acceptsValidCustomFontAndRejectsTraversal', 0, () => {
      const validRaw = createDefaultReaderSettings();
      validRaw.fontFamily = 'custom:LXGWWenKai_3e8';
      const validClamped = sanitizeReaderSettings(validRaw);
      expect(validClamped.fontFamily).assertEqual('custom:LXGWWenKai_3e8');

      const traversalRaw = createDefaultReaderSettings();
      traversalRaw.fontFamily = 'custom:../evil';
      const traversalClamped = sanitizeReaderSettings(traversalRaw);
      expect(traversalClamped.fontFamily).assertEqual('system');

      expect(sanitizeFontFamilyWire('  custom:abc-12_Z ')).assertEqual('custom:abc-12_Z');
      expect(sanitizeFontFamilyWire('custom:bad/slash')).assertEqual('system');
    });
  });
}
