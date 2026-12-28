export const CUSTOM_FONT_PREFIX: string = 'custom:';
const CUSTOM_FONT_WIRE_REGEX: RegExp = /^custom:[a-zA-Z0-9_-]{1,64}$/;
const FONT_ID_SANITIZE_REGEX: RegExp = /[^a-zA-Z0-9_-]/g;

export type CustomFontFormat = 'ttf' | 'otf';

export interface CustomFontRecord {
  fontId: string;
  displayName: string;
  fileName: string;
  filePath: string;
  format: CustomFontFormat;
  sizeBytes: number;
  importedAt: number;
}

export function isValidFontFamilyWire(wire: string): boolean {
  return (
    wire === 'system' ||
    wire === 'serif' ||
    wire === 'kai' ||
    wire === 'book' ||
    CUSTOM_FONT_WIRE_REGEX.test(wire)
  );
}

export function extractCustomFontId(wire: string): string | null {
  if (!CUSTOM_FONT_WIRE_REGEX.test(wire)) {
    return null;
  }
  return wire.substring(CUSTOM_FONT_PREFIX.length);
}

export function sanitizeFontFamilyWire(raw: string | undefined): string {
  const trimmed = (raw ?? '').trim();
  return isValidFontFamilyWire(trimmed) ? trimmed : 'system';
}

export function detectFontFormat(fileName: string): CustomFontFormat | null {
  const lower = fileName.trim().toLowerCase();
  if (lower.endsWith('.ttf')) {
    return 'ttf';
  }
  if (lower.endsWith('.otf')) {
    return 'otf';
  }
  return null;
}

export function buildSafeCustomFontId(rawName: string, suffixMs: number): string {
  const dotIdx = rawName.lastIndexOf('.');
  const baseName = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;
  const cleaned = baseName.replace(FONT_ID_SANITIZE_REGEX, '_').replace(/^_+|_+$/g, '');
  const prefix = (cleaned.length > 0 ? cleaned : 'font').substring(0, 40);
  const suffix = (Math.floor(suffixMs) & 0xFFFFFF).toString(16);
  return `${prefix}_${suffix}`.substring(0, 64);
}

export interface CustomFontStore {
  listFonts(): Promise<CustomFontRecord[]>;
  saveFonts(fonts: CustomFontRecord[]): Promise<void>;
  writeFontBytes(fileName: string, bytes: Uint8Array): Promise<string>;
  deleteFontFile(filePath: string): Promise<void>;
  fontFileExists(filePath: string): boolean;
}

export class InMemoryCustomFontStore implements CustomFontStore {
  private manifest: CustomFontRecord[] = [];
  private readonly files: Map<string, Uint8Array> = new Map<string, Uint8Array>();

  async listFonts(): Promise<CustomFontRecord[]> {
    return [...this.manifest];
  }

  async saveFonts(fonts: CustomFontRecord[]): Promise<void> {
    this.manifest = [...fonts];
  }

  async writeFontBytes(fileName: string, bytes: Uint8Array): Promise<string> {
    const path = `/memory/fonts/${fileName}`;
    this.files.set(path, bytes);
    return path;
  }

  async deleteFontFile(filePath: string): Promise<void> {
    this.files.delete(filePath);
  }

  fontFileExists(filePath: string): boolean {
    return this.files.has(filePath);
  }
}

export class CustomFontRegistry {
  private readonly store: CustomFontStore;

  constructor(store: CustomFontStore) {
    this.store = store;
  }

  async listFonts(): Promise<CustomFontRecord[]> {
    const all = await this.store.listFonts();
    all.sort((a: CustomFontRecord, b: CustomFontRecord): number => b.importedAt - a.importedAt);
    return all;
  }

  async findById(fontId: string): Promise<CustomFontRecord | null> {
    const all = await this.store.listFonts();
    for (let i = 0; i < all.length; i++) {
      if (all[i].fontId === fontId) {
        return all[i];
      }
    }
    return null;
  }

  async importFont(
    rawFileName: string,
    bytes: Uint8Array,
    displayNameOverride: string = '',
    nowMs: number = Date.now(),
  ): Promise<CustomFontRecord | null> {
    const format = detectFontFormat(rawFileName);
    if (format === null || bytes.length < 4) {
      return null;
    }
    const fontId = buildSafeCustomFontId(rawFileName, nowMs);
    const fileName = `${fontId}.${format}`;
    const filePath = await this.store.writeFontBytes(fileName, bytes);
    const dotIdx = rawFileName.lastIndexOf('.');
    const derived = (dotIdx > 0 ? rawFileName.substring(0, dotIdx) : rawFileName).trim();
    const displayName = displayNameOverride.trim().length > 0
      ? displayNameOverride.trim()
      : (derived.length > 0 ? derived : fontId);

    const record: CustomFontRecord = {
      fontId,
      displayName,
      fileName,
      filePath,
      format,
      sizeBytes: bytes.length,
      importedAt: nowMs,
    };
    const existing = await this.store.listFonts();
    const next: CustomFontRecord[] = [];
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].fontId !== fontId) {
        next.push(existing[i]);
      }
    }
    next.push(record);
    await this.store.saveFonts(next);
    return record;
  }

  /**
   * Idempotently restores a custom font from backup preserving its original `fontId`
   * so restored `ReaderSettings.fontFamily = "custom:<fontId>"` pointers remain valid.
   */
  async restoreFont(
    fontId: string,
    displayName: string,
    format: string,
    importedAt: number,
    bytes: Uint8Array,
  ): Promise<CustomFontRecord | null> {
    const safeId = fontId.trim();
    const safeFormat = format.trim().toLowerCase();
    if (!/^[a-zA-Z0-9_-]{1,64}$/.test(safeId) || (safeFormat !== 'ttf' && safeFormat !== 'otf') || bytes.length < 4) {
      return null;
    }
    const fileName = `${safeId}.${safeFormat}`;
    const filePath = await this.store.writeFontBytes(fileName, bytes);
    const record: CustomFontRecord = {
      fontId: safeId,
      displayName: displayName.trim().length > 0 ? displayName.trim() : safeId,
      fileName,
      filePath,
      format: safeFormat === 'otf' ? 'otf' : 'ttf',
      sizeBytes: bytes.length,
      importedAt,
    };
    const existing = await this.store.listFonts();
    const next: CustomFontRecord[] = [];
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].fontId !== safeId) {
        next.push(existing[i]);
      }
    }
    next.push(record);
    await this.store.saveFonts(next);
    return record;
  }

  async deleteFont(fontId: string): Promise<boolean> {
    const existing = await this.store.listFonts();
    let target: CustomFontRecord | null = null;
    const remaining: CustomFontRecord[] = [];
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].fontId === fontId) {
        target = existing[i];
      } else {
        remaining.push(existing[i]);
      }
    }
    if (target === null) {
      return false;
    }
    await this.store.deleteFontFile(target.filePath);
    await this.store.saveFonts(remaining);
    return true;
  }

  async resolveFontForRender(fontFamilyWire: string): Promise<CustomFontRecord | null> {
    const fontId = extractCustomFontId(fontFamilyWire);
    if (fontId === null) {
      return null;
    }
    const rec = await this.findById(fontId);
    if (rec === null) {
      return null;
    }
    return this.store.fontFileExists(rec.filePath) ? rec : null;
  }
}
