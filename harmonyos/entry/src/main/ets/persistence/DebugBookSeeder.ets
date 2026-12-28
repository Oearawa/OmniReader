import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import {
  AppStatePersistenceCoordinator,
  Book,
  computePartialHash,
} from 'core_model';
import {
  buildEpubCfi,
  EpubPackage,
  scanTxtFileInTaskPool,
  TxtFileScanResult,
} from 'engine_reader';
import { extractAndCacheEpubCover } from '../reader/EpubCoverCache';
import { probeHarmonyEpubPackage } from '../reader/LocalTxtImporter';
import { isAppDebugBuild } from '../reader/OmniAuditBridge';

export const DEBUG_BOOKS_SUBDIR = 'debug_books';
export const DEBUG_BOOKS_SEEDED_MARKER = '.seeded';
export const DEBUG_BOOKS_SEEDED_FILES_MARKER = 'seeded_files.json';
export const DEBUG_BOOK_CANDIDATES: string[] = ['dragon_raja.epub', 'omni_debug_log.txt'];

export interface DebugSeedResult {
  status: 'ALREADY_SEEDED' | 'NO_ASSETS' | 'SEEDED';
  seededBooks: Book[];
}

export interface DebugTxtMeta {
  charset: string;
  totalChapters: number;
  firstChapterTitle: string;
}

export interface DebugBookSeedDeps {
  markerExists(markerPath: string): boolean;
  readTextFile(filePath: string): string | null;
  writeMarker(markerPath: string, content: string): void;
  listRawBookFiles(): Promise<string[]>;
  readRawBookBytes(rawPath: string): Promise<Uint8Array | null>;
  ensureDir(dirPath: string): void;
  writeFileBytes(filePath: string, bytes: Uint8Array): void;
  deleteFileIfExists(filePath: string): void;
  computeHash(bytes: Uint8Array): string;
  listExistingBooks(): Promise<Book[]>;
  upsertBook(book: Book, isManagedCopy: boolean): Promise<void>;
  probeEpub(filePath: string): Promise<EpubPackage | null>;
  probeTxt(filePath: string, bytes: Uint8Array): Promise<DebugTxtMeta>;
  extractCover(bookId: string, filePath: string): Promise<string | undefined>;
  nowMs(): number;
}

class ContextDebugBookSeedDeps implements DebugBookSeedDeps {
  private readonly context: common.UIAbilityContext;
  private readonly persistenceCoordinator: AppStatePersistenceCoordinator;

  constructor(context: common.UIAbilityContext, persistenceCoordinator: AppStatePersistenceCoordinator) {
    this.context = context;
    this.persistenceCoordinator = persistenceCoordinator;
  }

  markerExists(p: string): boolean {
    try {
      return fileIo.accessSync(p);
    } catch {
      return false;
    }
  }

  readTextFile(filePath: string): string | null {
    try {
      if (!fileIo.accessSync(filePath)) {
        return null;
      }
      const stat = fileIo.statSync(filePath);
      if (stat.size <= 0 || stat.size > 1024 * 1024) {
        return null;
      }
      const f = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const buf = new ArrayBuffer(stat.size);
        const read = fileIo.readSync(f.fd, buf);
        const dec = new util.TextDecoder('utf-8');
        return dec.decodeToString(new Uint8Array(buf, 0, read));
      } finally {
        fileIo.closeSync(f);
      }
    } catch {
      return null;
    }
  }

  writeMarker(p: string, content: string): void {
    const f = fileIo.openSync(p, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(f.fd, content);
    } finally {
      fileIo.closeSync(f);
    }
  }

  async listRawBookFiles(): Promise<string[]> {
    try {
      const files = await this.context.resourceManager.getRawFileList(DEBUG_BOOKS_SUBDIR);
      if (files && files.length > 0) {
        return files;
      }
    } catch {
      // Fallback to known candidates when rawfile directory is absent or getRawFileList is unsupported
    }
    return DEBUG_BOOK_CANDIDATES.slice();
  }

  async readRawBookBytes(rawPath: string): Promise<Uint8Array | null> {
    try {
      const bytes: Uint8Array = await this.context.resourceManager.getRawFileContent(rawPath);
      return bytes;
    } catch {
      return null;
    }
  }

  ensureDir(dirPath: string): void {
    try {
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath, true);
      }
    } catch {
      try {
        fileIo.mkdirSync(dirPath, true);
      } catch {
        // ignore if exists
      }
    }
  }

  writeFileBytes(filePath: string, bytes: Uint8Array): void {
    const f = fileIo.openSync(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(f.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
    } finally {
      fileIo.closeSync(f);
    }
  }

  deleteFileIfExists(filePath: string): void {
    try {
      if (fileIo.accessSync(filePath)) {
        fileIo.unlinkSync(filePath);
      }
    } catch {
      // ignore
    }
  }

  computeHash(bytes: Uint8Array): string {
    return computePartialHash(bytes);
  }

  async listExistingBooks(): Promise<Book[]> {
    const hydrated = await this.persistenceCoordinator.hydrateColdStart();
    return hydrated.books;
  }

  async upsertBook(book: Book, isManagedCopy: boolean): Promise<void> {
    await this.persistenceCoordinator.upsertBook(book, isManagedCopy);
  }

  async probeEpub(filePath: string): Promise<EpubPackage | null> {
    return probeHarmonyEpubPackage(filePath, this.context.cacheDir);
  }

  async probeTxt(filePath: string, _bytes: Uint8Array): Promise<DebugTxtMeta> {
    try {
      const scan: TxtFileScanResult = await scanTxtFileInTaskPool(filePath);
      const firstTitle = scan.chapters.length > 0 ? scan.chapters[0].title : '第 1 章';
      return {
        charset: scan.detected.encoding || 'UTF-8',
        totalChapters: Math.max(1, scan.chapters.length),
        firstChapterTitle: firstTitle,
      };
    } catch {
      return {
        charset: 'UTF-8',
        totalChapters: 1,
        firstChapterTitle: '第 1 章',
      };
    }
  }

  async extractCover(bookId: string, filePath: string): Promise<string | undefined> {
    const coverPath = await extractAndCacheEpubCover(this.context.filesDir, this.context.cacheDir, bookId, filePath);
    return coverPath !== null ? coverPath : undefined;
  }

  nowMs(): number {
    return Date.now();
  }
}

function parseSeededFilesSet(
  targetDir: string,
  deps: DebugBookSeedDeps,
): Set<string> {
  const perFileMarker = `${targetDir}/${DEBUG_BOOKS_SEEDED_FILES_MARKER}`;
  const raw = deps.readTextFile(perFileMarker);
  if (raw !== null && raw.trim().length > 0) {
    try {
      const parsed = JSON.parse(raw) as string[];
      if (Array.isArray(parsed)) {
        const res = new Set<string>();
        for (let i = 0; i < parsed.length; i++) {
          if (typeof parsed[i] === 'string' && parsed[i].length > 0) {
            res.add(parsed[i]);
          }
        }
        return res;
      }
    } catch {
      // fall through
    }
  }
  const legacyMarker = `${targetDir}/${DEBUG_BOOKS_SEEDED_MARKER}`;
  if (deps.markerExists(legacyMarker)) {
    return new Set<string>(['dragon_raja.epub']);
  }
  return new Set<string>();
}

function stripExt(fileName: string): string {
  const dot = fileName.lastIndexOf('.');
  return dot > 0 ? fileName.substring(0, dot) : fileName;
}

export async function seedDebugBookIfNeeded(
  filesDir: string,
  deps: DebugBookSeedDeps,
): Promise<DebugSeedResult> {
  const targetDir = `${filesDir}/${DEBUG_BOOKS_SUBDIR}`;
  const rawFiles = (await deps.listRawBookFiles())
    .filter((name) => {
      const lower = name.toLowerCase();
      return lower.endsWith('.epub') || lower.endsWith('.txt');
    })
    .sort();
  if (rawFiles.length === 0) {
    return { status: 'NO_ASSETS', seededBooks: [] };
  }

  const seededSet = parseSeededFilesSet(targetDir, deps);
  const pendingFiles = rawFiles.filter((name) => !seededSet.has(name));
  if (pendingFiles.length === 0) {
    return { status: 'ALREADY_SEEDED', seededBooks: [] };
  }

  const existing = await deps.listExistingBooks();
  const existingHashes = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    const h = existing[i].partialHash;
    if (h !== undefined && h !== null && h.length > 0) {
      existingHashes.add(h);
    }
  }

  const seeded: Book[] = [];
  const now = deps.nowMs();
  let anyAssetFound = false;

  for (let i = 0; i < pendingFiles.length; i++) {
    const fileName = pendingFiles[i];
    const rawPath = `${DEBUG_BOOKS_SUBDIR}/${fileName}`;
    let rawBytes: Uint8Array | null = null;
    try {
      rawBytes = await deps.readRawBookBytes(rawPath);
    } catch {
      rawBytes = null;
    }
    if (rawBytes === null || rawBytes.byteLength === 0) {
      continue;
    }
    anyAssetFound = true;
    deps.ensureDir(targetDir);

    const partialHash = deps.computeHash(rawBytes);
    seededSet.add(fileName);
    if (existingHashes.has(partialHash)) {
      continue;
    }

    const destPath = `${targetDir}/${fileName}`;
    deps.writeFileBytes(destPath, rawBytes);
    const bookId = `local:${partialHash}`;
    const lower = fileName.toLowerCase();
    let book: Book;
    if (lower.endsWith('.txt')) {
      const txtMeta = await deps.probeTxt(destPath, rawBytes);
      book = {
        bookId,
        format: 'TXT',
        title: stripExt(fileName),
        author: '本地导入',
        sourceType: 'LOCAL',
        localPath: destPath,
        fileSize: rawBytes.byteLength,
        partialHash,
        charset: txtMeta.charset.length > 0 ? txtMeta.charset : 'UTF-8',
        totalChapters: Math.max(1, txtMeta.totalChapters),
        addedAt: now,
        lastReadAt: now,
        progressRatio: 0,
        currentLocator: {
          format: 'TXT',
          progressRatio: 0,
          chapterIndex: 0,
          chapterTitle: txtMeta.firstChapterTitle.length > 0 ? txtMeta.firstChapterTitle : '第 1 章',
          charOffset: 0,
        },
      };
    } else {
      const pkg = await deps.probeEpub(destPath);
      const coverUri = await deps.extractCover(bookId, destPath);
      const firstSpineId = pkg !== null && pkg.spine.length > 0 ? pkg.spine[0].idref : undefined;
      const firstTitle = pkg !== null && pkg.toc.length > 0 ? pkg.toc[0].title : '第 1 章';
      const totalChapters = pkg !== null && pkg.spine.length > 0 ? pkg.spine.length : 1;
      book = {
        bookId,
        format: 'EPUB',
        title: pkg !== null && pkg.title.trim().length > 0 ? pkg.title.trim() : stripExt(fileName),
        author: pkg !== null && pkg.author.trim().length > 0 ? pkg.author.trim() : '本地 EPUB',
        coverUri,
        sourceType: 'LOCAL',
        localPath: destPath,
        fileSize: rawBytes.byteLength,
        partialHash,
        totalChapters,
        addedAt: now,
        lastReadAt: now,
        progressRatio: 0,
        currentLocator: {
          format: 'EPUB',
          progressRatio: 0,
          chapterIndex: 0,
          chapterTitle: firstTitle,
          epubCfi: buildEpubCfi(0, [4, 2], 0, firstSpineId),
        },
      };
    }

    await deps.upsertBook(book, true);
    existingHashes.add(partialHash);
    seeded.push(book);
  }

  if (!anyAssetFound && seededSet.size === 0) {
    return { status: 'NO_ASSETS', seededBooks: [] };
  }
  deps.ensureDir(targetDir);
  const sortedNames = Array.from(seededSet).sort();
  deps.writeMarker(`${targetDir}/${DEBUG_BOOKS_SEEDED_FILES_MARKER}`, JSON.stringify(sortedNames));
  return {
    status: seeded.length > 0 ? 'SEEDED' : 'ALREADY_SEEDED',
    seededBooks: seeded,
  };
}

export async function seedDebugBooksOnLaunch(
  context: common.UIAbilityContext,
  persistenceCoordinator: AppStatePersistenceCoordinator,
): Promise<DebugSeedResult> {
  if (!isAppDebugBuild()) {
    return { status: 'NO_ASSETS', seededBooks: [] };
  }
  const deps = new ContextDebugBookSeedDeps(context, persistenceCoordinator);
  return seedDebugBookIfNeeded(context.filesDir, deps);
}
