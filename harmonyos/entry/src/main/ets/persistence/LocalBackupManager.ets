import { common } from '@kit.AbilityKit';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import {
  BackupFontMetadata,
  BackupRestoreSummary,
  LocalBackupManifest,
  LocalPersistenceStore,
  PARTIAL_HASH_CHUNK_SIZE,
  buildBackupBundle,
  computePartialHashFromSlices,
  decodeAndValidateBackupEntries,
  encodeBackupEntries,
  packZipEntries,
  restoreBackupIntoStore,
  unpackStoreZipEntries,
  validateBackupEntryPath,
  validateZipArchiveEntriesBeforeExtract,
} from 'core_model';
import { HarmonyCustomFontManager } from '../reader/HarmonyCustomFontManager';

export interface BackupPreviewCounts {
  books: number;
  groups: number;
  annotations: number;
  sessions: number;
  fonts: number;
  highlights?: number;
}

export class LocalBackupManager {
  private readonly context: common.UIAbilityContext;
  private readonly store: LocalPersistenceStore;
  private readonly fontManager: HarmonyCustomFontManager;

  constructor(
    context: common.UIAbilityContext,
    store: LocalPersistenceStore,
    fontManager: HarmonyCustomFontManager,
  ) {
    this.context = context;
    this.store = store;
    this.fontManager = fontManager;
  }

  defaultBackupFileName(nowMs: number = Date.now()): string {
    const d = new Date(nowMs);
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `OmniReader_Backup_${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}_${pad(d.getHours())}${pad(d.getMinutes())}.zip`;
  }

  async collectPreviewCounts(): Promise<BackupPreviewCounts> {
    const books = await this.store.books.getAllBooks();
    const groups = await this.store.bookGroups.listActiveGroups();
    let annCount = 0;
    let highlightCount = 0;
    for (let i = 0; i < books.length; i++) {
      const bms = await this.store.bookmarks.listActiveByBookId(books[i].bookId);
      const hls = await this.store.highlightNotes.listActiveByBookId(books[i].bookId);
      annCount += bms.length + hls.length;
      highlightCount += hls.length;
    }
    const sessions = await this.store.readingStats.listAllSessions();
    const fonts = await this.fontManager.listFonts();
    return {
      books: books.length,
      groups: groups.length,
      annotations: annCount,
      sessions: sessions.length,
      fonts: fonts.length,
      highlights: highlightCount,
    };
  }

  private readExactSlice(fd: number, offset: number, length: number): Uint8Array {
    if (length <= 0) {
      return new Uint8Array(0);
    }
    const buf = new ArrayBuffer(length);
    const readLen = fileIo.readSync(fd, buf, { offset, length });
    if (readLen <= 0) {
      return new Uint8Array(0);
    }
    return readLen < length ? new Uint8Array(buf, 0, readLen) : new Uint8Array(buf);
  }

  private computeFilePartialHash(filePath: string): string {
    try {
      const f = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const stat = fileIo.statSync(f.fd);
        const fileSize = stat.size;
        if (fileSize <= 0) return '';
        const chunkSize = PARTIAL_HASH_CHUNK_SIZE;
        const headLen = Math.min(chunkSize, fileSize);
        const midOffset = Math.floor(Math.max(0, fileSize - chunkSize) / 2);
        const midLen = Math.min(chunkSize, fileSize - midOffset);
        const tailOffset = Math.max(0, fileSize - chunkSize);
        const tailLen = Math.min(chunkSize, fileSize - tailOffset);
        const head = this.readExactSlice(f.fd, 0, headLen);
        const mid = this.readExactSlice(f.fd, midOffset, midLen);
        const tail = this.readExactSlice(f.fd, tailOffset, tailLen);
        return computePartialHashFromSlices(head, mid, tail, fileSize);
      } finally {
        fileIo.closeSync(f);
      }
    } catch (_err) {
      return '';
    }
  }

  private safeFileExists(path: string | null): boolean {
    if (path === null || path.length === 0) return false;
    try {
      return fileIo.accessSync(path);
    } catch (_err) {
      return false;
    }
  }

  async pickAndExportBackup(): Promise<LocalBackupManifest | null> {
    const savePicker = new picker.DocumentViewPicker(this.context);
    const saveOpts = new picker.DocumentSaveOptions();
    saveOpts.newFileNames = [this.defaultBackupFileName()];
    saveOpts.fileSuffixChoices = ['.zip'];
    const uris = await savePicker.save(saveOpts);
    if (uris.length === 0) {
      return null;
    }
    const targetUri = uris[0];

    const books = await this.store.books.getAllBooks();
    const partialHashes: Record<string, string> = {};
    for (let i = 0; i < books.length; i++) {
      const p = books[i].localPath;
      if (p !== null && p.length > 0 && this.safeFileExists(p)) {
        const fp = this.computeFilePartialHash(p);
        if (fp.length > 0) partialHashes[books[i].bookId] = fp;
      }
    }

    const customFonts = await this.fontManager.listFonts();
    const fontMetas: BackupFontMetadata[] = [];
    const fontBytes = new Map<string, Uint8Array>();
    for (let i = 0; i < customFonts.length; i++) {
      const cf = customFonts[i];
      if (!this.safeFileExists(cf.filePath)) continue;
      const ext = cf.format.toLowerCase() === 'otf' ? 'otf' : 'ttf';
      const archivePath = `fonts/${cf.fontId}.${ext}`;
      if (!validateBackupEntryPath(archivePath)) continue;
      try {
        const stat = fileIo.statSync(cf.filePath);
        const buf = new ArrayBuffer(stat.size);
        const f = fileIo.openSync(cf.filePath, fileIo.OpenMode.READ_ONLY);
        try {
          fileIo.readSync(f.fd, buf);
        } finally {
          fileIo.closeSync(f);
        }
        const bytes = new Uint8Array(buf);
        fontBytes.set(archivePath, bytes);
        fontMetas.push({
          fontId: cf.fontId,
          displayName: cf.displayName,
          format: ext,
          fileSizeBytes: bytes.length,
          importedAt: cf.importedAt,
          archivePath,
        });
      } catch (_err) {
        // ignore unreadable font file
      }
    }

    const bundle = await buildBackupBundle(this.store, partialHashes, fontMetas, Date.now(), 'HARMONYOS');
    const entries = encodeBackupEntries(bundle, fontBytes);
    const zipBytes = packZipEntries(entries);

    const outFile = fileIo.openSync(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(outFile.fd, zipBytes.buffer.slice(zipBytes.byteOffset, zipBytes.byteOffset + zipBytes.byteLength));
    } finally {
      fileIo.closeSync(outFile);
    }
    return bundle.manifest;
  }

  private removeTreeSync(targetPath: string): void {
    try {
      const st = fileIo.statSync(targetPath);
      if (st.isDirectory()) {
        const names = fileIo.listFileSync(targetPath);
        for (let i = 0; i < names.length; i++) {
          this.removeTreeSync(`${targetPath}/${names[i]}`);
        }
        fileIo.rmdirSync(targetPath);
      } else {
        fileIo.unlinkSync(targetPath);
      }
    } catch (_e) {
      // Ignore cleanup errors
    }
  }

  private async readZipEntriesWithFallback(sourceUri: string): Promise<Map<string, Uint8Array>> {
    const maxArchiveBytes = 256 * 1024 * 1024;
    const f = fileIo.openSync(sourceUri, fileIo.OpenMode.READ_ONLY);
    let buf: ArrayBuffer;
    try {
      const stat = fileIo.statSync(f.fd);
      if (stat.size <= 0 || stat.size > maxArchiveBytes) {
        throw new Error('备份文件体积异常或超过 256MB 安全上限');
      }
      buf = new ArrayBuffer(stat.size);
      fileIo.readSync(f.fd, buf);
    } finally {
      fileIo.closeSync(f);
    }
    const rawBytes = new Uint8Array(buf);
    // Validate ALL ZIP entries & uncompressed sizes BEFORE extraction touches disk (Zip-Slip & Zip-Bomb guard)
    validateZipArchiveEntriesBeforeExtract(rawBytes);
    try {
      return unpackStoreZipEntries(rawBytes);
    } catch (err) {
      const msg = `${err}`;
      if (!msg.includes('UNSUPPORTED_COMPRESSION_METHOD')) {
        throw new Error(msg);
      }
    }

    // Fallback for DEFLATE-compressed backups (e.g., exported from Android) via @kit.BasicServicesKit zlib
    const tmpBase = `${this.context.cacheDir}/backup_tmp_${Date.now()}`;
    const tmpZip = `${tmpBase}.zip`;
    fileIo.mkdirSync(tmpBase, true);
    try {
      const zf = fileIo.openSync(tmpZip, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(zf.fd, buf);
      } finally {
        fileIo.closeSync(zf);
      }
      await zlib.decompressFile(tmpZip, tmpBase);
      const out = new Map<string, Uint8Array>();
      this.collectDirEntries(tmpBase, '', out);
      return out;
    } finally {
      try { fileIo.unlinkSync(tmpZip); } catch (_e) {}
      this.removeTreeSync(tmpBase);
    }
  }

  private collectDirEntries(baseDir: string, relPrefix: string, out: Map<string, Uint8Array>): void {
    const curDir = relPrefix.length === 0 ? baseDir : `${baseDir}/${relPrefix}`;
    const names = fileIo.listFileSync(curDir);
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      const rel = relPrefix.length === 0 ? name : `${relPrefix}/${name}`;
      const full = `${baseDir}/${rel}`;
      const st = fileIo.statSync(full);
      if (st.isDirectory()) {
        this.collectDirEntries(baseDir, rel, out);
      } else {
        if (!validateBackupEntryPath(rel)) {
          throw new Error(`检测到非法备份条目路径：${rel}`);
        }
        const b = new ArrayBuffer(st.size);
        const f = fileIo.openSync(full, fileIo.OpenMode.READ_ONLY);
        try {
          fileIo.readSync(f.fd, b);
        } finally {
          fileIo.closeSync(f);
        }
        out.set(rel, new Uint8Array(b));
      }
    }
  }

  async pickAndImportBackup(): Promise<BackupRestoreSummary | null> {
    const docPicker = new picker.DocumentViewPicker(this.context);
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 1;
    opts.fileSuffixFilters = ['.zip'];
    const uris = await docPicker.select(opts);
    if (uris.length === 0) {
      return null;
    }
    const entries = await this.readZipEntriesWithFallback(uris[0]);
    const decoded = decodeAndValidateBackupEntries(entries);

    const localBooks = await this.store.books.getAllBooks();
    const localHashes: Record<string, string> = {};
    for (let i = 0; i < localBooks.length; i++) {
      const p = localBooks[i].localPath;
      if (p !== null && p.length > 0 && this.safeFileExists(p)) {
        const fp = this.computeFilePartialHash(p);
        if (fp.length > 0) localHashes[localBooks[i].bookId] = fp;
      }
    }

    return restoreBackupIntoStore(
      this.store,
      decoded,
      localHashes,
      (p: string | null) => this.safeFileExists(p),
      async (meta: BackupFontMetadata, bytes: Uint8Array): Promise<boolean> => {
        const name = meta.displayName.length > 0 ? meta.displayName : meta.fontId;
        const rec = await this.fontManager.restoreFontBytes(meta.fontId, name, meta.format, meta.importedAt, bytes);
        return rec !== null;
      },
    );
  }
}
