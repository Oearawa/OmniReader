import { common } from '@kit.AbilityKit';
import { font } from '@kit.ArkUI';
import { fileIo, picker } from '@kit.CoreFileKit';
import {
  CustomFontRecord,
  CustomFontRegistry,
  CustomFontStore,
  extractCustomFontId,
} from 'core_model';

class HarmonyFileCustomFontStore implements CustomFontStore {
  private readonly fontsDir: string;
  private readonly manifestPath: string;

  constructor(filesDir: string) {
    this.fontsDir = `${filesDir}/fonts`;
    this.manifestPath = `${this.fontsDir}/fonts_manifest.json`;
  }

  private ensureDir(): void {
    try {
      fileIo.mkdirSync(this.fontsDir, true);
    } catch {
      // Directory already exists
    }
  }

  async listFonts(): Promise<CustomFontRecord[]> {
    try {
      if (!fileIo.accessSync(this.manifestPath)) {
        return [];
      }
      const raw = fileIo.readTextSync(this.manifestPath);
      const parsed = JSON.parse(raw) as CustomFontRecord[];
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  async saveFonts(fonts: CustomFontRecord[]): Promise<void> {
    this.ensureDir();
    const tmpPath = `${this.manifestPath}.${Date.now()}.tmp`;
    const file = fileIo.openSync(
      tmpPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC,
    );
    try {
      fileIo.writeSync(file.fd, JSON.stringify(fonts));
    } finally {
      fileIo.closeSync(file);
    }
    fileIo.renameSync(tmpPath, this.manifestPath);
  }

  async writeFontBytes(fileName: string, bytes: Uint8Array): Promise<string> {
    this.ensureDir();
    const safeName = fileName.split('/').pop() ?? fileName;
    const outPath = `${this.fontsDir}/${safeName}`;
    const file = fileIo.openSync(
      outPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC,
    );
    try {
      fileIo.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
    } finally {
      fileIo.closeSync(file);
    }
    return outPath;
  }

  async deleteFontFile(filePath: string): Promise<void> {
    try {
      if (filePath.length > 0 && fileIo.accessSync(filePath)) {
        fileIo.unlinkSync(filePath);
      }
    } catch {
      // Ignore cleanup failure
    }
  }

  fontFileExists(filePath: string): boolean {
    if (filePath.length === 0) {
      return false;
    }
    try {
      return fileIo.accessSync(filePath);
    } catch {
      return false;
    }
  }
}

export interface VirtualCustomFontSpec {
  url: string;
  format: string;
}

export class HarmonyCustomFontManager {
  private readonly filesDir: string;
  private readonly registry: CustomFontRegistry;
  private readonly registeredFamilyMap: Map<string, string> = new Map<string, string>();

  constructor(filesDir: string) {
    this.filesDir = filesDir;
    this.registry = new CustomFontRegistry(new HarmonyFileCustomFontStore(filesDir));
  }

  async listFonts(): Promise<CustomFontRecord[]> {
    const fonts = await this.registry.listFonts();
    for (let i = 0; i < fonts.length; i++) {
      this.ensureRegistered(fonts[i]);
    }
    return fonts;
  }

  async importFontBytes(fileName: string, bytes: Uint8Array): Promise<CustomFontRecord | null> {
    const rec = await this.registry.importFont(fileName, bytes);
    if (rec !== null) {
      this.ensureRegistered(rec);
    }
    return rec;
  }

  async restoreFontBytes(
    fontId: string,
    displayName: string,
    format: string,
    importedAt: number,
    bytes: Uint8Array,
  ): Promise<CustomFontRecord | null> {
    const rec = await this.registry.restoreFont(fontId, displayName, format, importedAt, bytes);
    if (rec !== null) {
      this.ensureRegistered(rec);
    }
    return rec;
  }

  async deleteFont(fontId: string): Promise<boolean> {
    this.registeredFamilyMap.delete(fontId);
    return this.registry.deleteFont(fontId);
  }

  async pickAndImportFont(context: common.UIAbilityContext): Promise<CustomFontRecord | null> {
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.ttf', '.otf'];
      const uris: string[] = await documentPicker.select(opts);
      if (uris.length === 0) {
        return null;
      }
      const sourceUri = uris[0];
      const displayFileName = this.extractDisplayFileName(sourceUri);
      const srcFile = fileIo.openSync(sourceUri, fileIo.OpenMode.READ_ONLY);
      let bytes: Uint8Array;
      try {
        const stat = fileIo.statSync(srcFile.fd);
        if (stat.size <= 4) {
          return null;
        }
        const buf = new ArrayBuffer(stat.size);
        fileIo.readSync(srcFile.fd, buf);
        bytes = new Uint8Array(buf);
      } finally {
        fileIo.closeSync(srcFile);
      }
      const rec = await this.registry.importFont(displayFileName, bytes);
      if (rec !== null) {
        this.ensureRegistered(rec);
      }
      return rec;
    } catch {
      return null;
    }
  }

  resolveCanvasFontFamily(fontFamilyWire: string, knownFonts: CustomFontRecord[] = []): string {
    const fontId = extractCustomFontId(fontFamilyWire);
    if (fontId === null) {
      if (fontFamilyWire === 'serif') {
        return 'serif';
      }
      if (fontFamilyWire === 'kai') {
        return 'cursive, serif';
      }
      return 'sans-serif';
    }
    const existing = this.registeredFamilyMap.get(fontId);
    if (existing !== undefined) {
      return existing;
    }
    for (let i = 0; i < knownFonts.length; i++) {
      if (knownFonts[i].fontId === fontId && this.ensureRegistered(knownFonts[i])) {
        return this.registeredFamilyMap.get(fontId) ?? 'sans-serif';
      }
    }
    const ttfPath = `${this.filesDir}/fonts/${fontId}.ttf`;
    const otfPath = `${this.filesDir}/fonts/${fontId}.otf`;
    const diskPath = this.safeExists(ttfPath) ? ttfPath : (this.safeExists(otfPath) ? otfPath : '');
    if (diskPath.length > 0 && this.registerByPath(fontId, diskPath)) {
      return this.registeredFamilyMap.get(fontId) ?? 'sans-serif';
    }
    return 'sans-serif';
  }

  resolveVirtualFontSpec(fontFamilyWire: string, knownFonts: CustomFontRecord[] = []): VirtualCustomFontSpec | null {
    const fontId = extractCustomFontId(fontFamilyWire);
    if (fontId === null) {
      return null;
    }
    let fileName = '';
    for (let i = 0; i < knownFonts.length; i++) {
      const rec = knownFonts[i];
      if (rec.fontId === fontId && this.safeExists(rec.filePath)) {
        fileName = rec.fileName;
        break;
      }
    }
    if (fileName.length === 0) {
      if (this.safeExists(`${this.filesDir}/fonts/${fontId}.ttf`)) {
        fileName = `${fontId}.ttf`;
      } else if (this.safeExists(`${this.filesDir}/fonts/${fontId}.otf`)) {
        fileName = `${fontId}.otf`;
      } else {
        return null;
      }
    }
    const fmt = fileName.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf';
    return {
      url: `https://epub.omnireader.local/__omni_fonts/${fileName}`,
      format: fmt,
    };
  }

  readCustomFontBytes(safeFileName: string): ArrayBuffer | null {
    if (safeFileName.length === 0 || safeFileName.indexOf('..') >= 0) {
      return null;
    }
    const fullPath = `${this.filesDir}/fonts/${safeFileName}`;
    try {
      if (!fileIo.accessSync(fullPath)) {
        return null;
      }
      const stat = fileIo.statSync(fullPath);
      const buf = new ArrayBuffer(stat.size);
      const file = fileIo.openSync(fullPath, fileIo.OpenMode.READ_ONLY);
      try {
        fileIo.readSync(file.fd, buf);
      } finally {
        fileIo.closeSync(file);
      }
      return buf;
    } catch {
      return null;
    }
  }

  private ensureRegistered(record: CustomFontRecord): boolean {
    if (this.registeredFamilyMap.has(record.fontId)) {
      return true;
    }
    if (!this.safeExists(record.filePath)) {
      return false;
    }
    return this.registerByPath(record.fontId, record.filePath);
  }

  private registerByPath(fontId: string, filePath: string): boolean {
    const familyName = `omni_custom_${fontId}`;
    try {
      font.registerFont({
        familyName: familyName,
        familySrc: `file://${filePath}`,
      });
      this.registeredFamilyMap.set(fontId, familyName);
      return true;
    } catch {
      return false;
    }
  }

  private safeExists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch {
      return false;
    }
  }

  private extractDisplayFileName(uri: string): string {
    const cleaned = uri.split('?')[0].split('#')[0];
    const last = cleaned.split('/').pop() ?? 'custom.ttf';
    try {
      return decodeURIComponent(last);
    } catch {
      return last;
    }
  }
}
