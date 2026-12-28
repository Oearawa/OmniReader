import { common } from '@kit.AbilityKit';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { pdfService, pdfViewManager } from '@kit.PDFKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Book, BookFormat, Locator } from 'core_model';
import {
  EpubPackage,
  FileHashScanResult,
  TxtFileScanResult,
  buildEpubCfi,
  hashFileInTaskPool,
  parseEpubPackage,
  safeDecodeEpubUri,
  scanTxtFileInTaskPool,
} from 'engine_reader';
import { extractAndCacheBookCover, extractAndCacheEpubCover } from './EpubCoverCache';

const PDF_MAGIC: number[] = [0x25, 0x50, 0x44, 0x46, 0x2D]; // "%PDF-"
const ZIP_MAGIC: number[] = [0x50, 0x4B, 0x03, 0x04];       // "PK\x03\x04"

let stagingSeqCounter: number = 0;

export interface SingleImportSuccess {
  status: 'SUCCESS';
  book: Book;
}

export interface SingleImportUnsupported {
  status: 'UNSUPPORTED';
  displayName: string;
  reason: string;
}

export interface SingleImportFailed {
  status: 'FAILED';
  displayName: string;
  reason: string;
}

export type SingleImportResult = SingleImportSuccess | SingleImportUnsupported | SingleImportFailed;

export interface BatchImportReport {
  imported: Book[];
  unsupportedNames: string[];
  failedMessages: string[];
}

export interface ImportMetadataDependencies {
  probeEpub: (filePath: string) => Promise<EpubPackage | null>;
  countPdfPages: (filePath: string) => Promise<number>;
  hashFile: (filePath: string) => Promise<FileHashScanResult>;
  scanTxtFile: (filePath: string) => Promise<TxtFileScanResult>;
}

export function buildBatchImportUserMessage(report: BatchImportReport): string {
  const parts: string[] = [];
  if (report.imported.length > 0) {
    parts.push(`已导入 ${report.imported.length} 本书`);
  }
  if (report.unsupportedNames.length > 0) {
    parts.push(`不支持格式（${report.unsupportedNames.join('、')}），仅支持 TXT/EPUB/MOBI/AZW3/FB2/PDF`);
  }
  if (report.failedMessages.length > 0) {
    parts.push(`导入失败 ${report.failedMessages.length} 项：${report.failedMessages[0]}`);
  }
  return parts.length === 0 ? '未导入任何书籍' : parts.join('；');
}

export function hasPdfMagic(headerBytes: Uint8Array): boolean {
  if (headerBytes.length < PDF_MAGIC.length) {
    return false;
  }
  for (let i = 0; i < PDF_MAGIC.length; i++) {
    if (headerBytes[i] !== PDF_MAGIC[i]) {
      return false;
    }
  }
  return true;
}

export function hasZipMagic(headerBytes: Uint8Array): boolean {
  if (headerBytes.length < ZIP_MAGIC.length) {
    return false;
  }
  for (let i = 0; i < ZIP_MAGIC.length; i++) {
    if (headerBytes[i] !== ZIP_MAGIC[i]) {
      return false;
    }
  }
  return true;
}

/**
 * Pure unit-testable format detector combining 8-byte file magic header, extension, and MIME type.
 * Matches Android `LocalTxtImporter.detectBookFormat` semantics.
 */
export function detectBookFormat(
  displayName: string,
  mimeType: string = '',
  headerBytes: Uint8Array = new Uint8Array(0)
): BookFormat | null {
  const lowerName = displayName.trim().toLowerCase();
  const lowerMime = mimeType.trim().toLowerCase();

  if (hasPdfMagic(headerBytes) || lowerName.endsWith('.pdf') || lowerMime === 'application/pdf') {
    return 'PDF';
  }

  if (hasZipMagic(headerBytes) && (lowerName.endsWith('.epub') || lowerMime === 'application/epub+zip')) {
    return 'EPUB';
  }
  if (lowerName.endsWith('.epub') || lowerMime === 'application/epub+zip') {
    return 'EPUB';
  }
  if (
    lowerName.endsWith('.azw3') ||
    lowerName.endsWith('.azw') ||
    lowerMime === 'application/vnd.amazon.ebook' ||
    lowerMime === 'application/x-mobi8-ebook'
  ) {
    return 'AZW3';
  }
  if (
    lowerName.endsWith('.mobi') ||
    lowerName.endsWith('.prc') ||
    lowerMime === 'application/x-mobipocket-ebook'
  ) {
    return 'MOBI';
  }
  if (
    lowerName.endsWith('.fb2') ||
    lowerName.endsWith('.fb2.zip') ||
    lowerMime === 'application/x-fictionbook+xml' ||
    lowerMime === 'application/x-zip-compressed-fb2'
  ) {
    return 'FB2';
  }

  if (lowerName.endsWith('.txt') || lowerMime === 'text/plain') {
    return 'TXT';
  }

  return null;
}

export function safeBookFileStem(bookId: string): string {
  return bookId.replace(/[^A-Za-z0-9._-]/g, '_');
}

export function extensionForFormat(format: BookFormat): string {
  if (format === 'PDF') {
    return 'pdf';
  }
  if (format === 'EPUB') {
    return 'epub';
  }
  if (format === 'MOBI') {
    return 'mobi';
  }
  if (format === 'AZW3') {
    return 'azw3';
  }
  if (format === 'FB2') {
    return 'fb2';
  }
  return 'txt';
}

export function extractFileNameFromUri(uri: string): string {
  const decoded = safeDecodeEpubUri(uri);
  const slashIdx = decoded.lastIndexOf('/');
  const base = slashIdx >= 0 ? decoded.slice(slashIdx + 1) : decoded;
  const colonIdx = base.lastIndexOf(':');
  const clean = colonIdx >= 0 ? base.slice(colonIdx + 1) : base;
  return clean.trim().length > 0 ? clean.trim() : `imported_${Date.now()}.txt`;
}

export function stripExtension(name: string): string {
  if (name.toLowerCase().endsWith('.fb2.zip') && name.length > 8) {
    const stem = name.slice(0, name.length - 8);
    if (stem.trim().length > 0) {
      return stem;
    }
  }
  const dotIdx = name.lastIndexOf('.');
  if (dotIdx > 0) {
    const stem = name.slice(0, dotIdx);
    if (stem.trim().length > 0) {
      return stem;
    }
  }
  return name;
}

function findFileCaseInsensitive(rootDir: string, relPath: string): string | null {
  const clean = relPath.replace(/^\/+/, '');
  if (clean.length === 0) {
    return null;
  }
  const direct = `${rootDir}/${clean}`;
  try {
    if (fileIo.accessSync(direct) && fileIo.statSync(direct).isFile()) {
      return direct;
    }
  } catch {
    // Fallback to case-insensitive segment walk
  }
  const segments = clean.split('/');
  let current = rootDir;
  for (let i = 0; i < segments.length; i++) {
    const seg = segments[i];
    if (seg.length === 0 || seg === '.' || seg === '..') {
      continue;
    }
    const candidate = `${current}/${seg}`;
    try {
      if (fileIo.accessSync(candidate)) {
        current = candidate;
        continue;
      }
    } catch {
      // Fall through to directory listing
    }
    try {
      const entries: string[] = fileIo.listFileSync(current);
      const lowerSeg = seg.toLowerCase();
      let matched: string | null = null;
      for (let j = 0; j < entries.length; j++) {
        if (entries[j].toLowerCase() === lowerSeg) {
          matched = entries[j];
          break;
        }
      }
      if (matched === null) {
        return null;
      }
      current = `${current}/${matched}`;
    } catch {
      return null;
    }
  }
  try {
    return fileIo.statSync(current).isFile() ? current : null;
  } catch {
    return null;
  }
}

function removeDirectoryRecursive(dirPath: string): void {
  try {
    if (!fileIo.accessSync(dirPath)) {
      return;
    }
    const stat = fileIo.statSync(dirPath);
    if (!stat.isDirectory()) {
      fileIo.unlinkSync(dirPath);
      return;
    }
    const entries: string[] = fileIo.listFileSync(dirPath);
    for (let i = 0; i < entries.length; i++) {
      removeDirectoryRecursive(`${dirPath}/${entries[i]}`);
    }
    fileIo.rmdirSync(dirPath);
  } catch {
    // Best-effort cleanup
  }
}

function removeFileIfExists(filePath: string): void {
  try {
    if (fileIo.accessSync(filePath)) {
      fileIo.unlinkSync(filePath);
    }
  } catch {
    // Ignore cleanup errors
  }
}

function ensureDirectoryExists(dirPath: string): void {
  try {
    if (!fileIo.accessSync(dirPath)) {
      fileIo.mkdirSync(dirPath);
    }
  } catch {
    fileIo.mkdirSync(dirPath);
  }
}

function moveOrCopyFile(srcPath: string, dstPath: string): void {
  if (srcPath === dstPath) {
    return;
  }
  removeFileIfExists(dstPath);
  try {
    fileIo.renameSync(srcPath, dstPath);
    return;
  } catch {
    // Fallback to stream copy + unlink when cross-filesystem or rename unsupported
  }
  const src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
  const dst = fileIo.openSync(
    dstPath,
    fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
  );
  try {
    const chunkBuf = new ArrayBuffer(65536);
    while (true) {
      const readLen = fileIo.readSync(src.fd, chunkBuf);
      if (readLen <= 0) {
        break;
      }
      fileIo.writeSync(dst.fd, chunkBuf, { length: readLen });
    }
  } finally {
    fileIo.closeSync(src);
    fileIo.closeSync(dst);
  }
  removeFileIfExists(srcPath);
}

/**
 * Extracts `META-INF/container.xml`, `.opf`, and nav/ncx into a transient directory under `cacheDir`,
 * parses via `engine_reader`'s `parseEpubPackage`, and always removes the temp directory in `finally`.
 */
export async function probeHarmonyEpubPackage(epubPath: string, cacheDir: string): Promise<EpubPackage | null> {
  stagingSeqCounter += 1;
  const probeDir = `${cacheDir}/epub_import_probe_${Date.now()}_${stagingSeqCounter}`;
  try {
    ensureDirectoryExists(probeDir);
    await zlib.decompressFile(epubPath, probeDir);
    const containerPath = findFileCaseInsensitive(probeDir, 'META-INF/container.xml');
    hilog.info(0x0000, 'OmniImporter', 'probe containerPath=%{public}s', containerPath ?? 'NULL');
    if (containerPath === null) {
      return null;
    }
    const containerXml = fileIo.readTextSync(containerPath);
    const preliminary = parseEpubPackage(containerXml, '<package></package>', null);
    const opfDiskPath = findFileCaseInsensitive(probeDir, preliminary.opfPath);
    hilog.info(0x0000, 'OmniImporter', 'probe opfPath=%{public}s disk=%{public}s', preliminary.opfPath, opfDiskPath ?? 'NULL');
    if (opfDiskPath === null) {
      return preliminary;
    }
    const opfXml = fileIo.readTextSync(opfDiskPath);
    const withManifest = parseEpubPackage(containerXml, opfXml, null);
    hilog.info(0x0000, 'OmniImporter', 'probe parsed title=%{public}s author=%{public}s', withManifest.title, withManifest.author);
    let tocXml: string | null = null;
    withManifest.manifest.forEach((item) => {
      if (tocXml === null && item.properties !== null && item.properties.includes('nav')) {
        const p = findFileCaseInsensitive(probeDir, item.href);
        if (p !== null) {
          tocXml = fileIo.readTextSync(p);
        }
      }
    });
    if (tocXml === null) {
      withManifest.manifest.forEach((item) => {
        if (
          tocXml === null &&
          (item.mediaType.toLowerCase().includes('dtbncx') || item.href.toLowerCase().endsWith('.ncx'))
        ) {
          const p = findFileCaseInsensitive(probeDir, item.href);
          if (p !== null) {
            tocXml = fileIo.readTextSync(p);
          }
        }
      });
    }
    return parseEpubPackage(containerXml, opfXml, tocXml);
  } catch (err) {
    const msg = err instanceof Error ? err.message : JSON.stringify(err);
    hilog.error(0x0000, 'OmniImporter', 'probeHarmonyEpubPackage failed for %{public}s: %{public}s', epubPath, msg);
    return null;
  } finally {
    removeDirectoryRecursive(probeDir);
  }
}

async function countHarmonyPdfPages(filePath: string): Promise<number> {
  const controller = new pdfViewManager.PdfController();
  let loaded = false;
  try {
    const result: pdfService.ParseResult = await controller.loadDocument(filePath, '', 0);
    if (result === pdfService.ParseResult.PARSE_SUCCESS) {
      loaded = true;
      return Math.max(1, controller.getPageCount());
    }
  } catch {
    // Fallback to 1 page if PDFKit probe cannot run in current context
  } finally {
    if (loaded) {
      try {
        controller.releaseDocument();
      } catch {
        // Ignore release error
      }
    }
  }
  return 1;
}

export function buildImportedEpubBook(
  displayName: string,
  localPath: string,
  fileSize: number,
  partialHash: string,
  pkg: EpubPackage | null,
  nowMs: number = Date.now(),
  coverUri: string | null = null
): Book {
  const cleanTitle = stripExtension(displayName);
  const parsedTitle = pkg !== null ? pkg.title.trim() : '';
  const finalTitle = parsedTitle.length > 0 && parsedTitle !== '未命名 EPUB' ? parsedTitle : cleanTitle;
  const parsedAuthor = pkg !== null ? pkg.author.trim() : '';
  const finalAuthor = parsedAuthor.length > 0 ? parsedAuthor : '本地 EPUB';
  const firstSpineId = pkg !== null && pkg.spine.length > 0 ? pkg.spine[0].idref : null;
  const firstTitle = pkg !== null && pkg.toc.length > 0 ? pkg.toc[0].title : '第 1 章';
  const totalChapters = Math.max(1, pkg !== null ? pkg.spine.length : 1);

  const epubLocator: Locator = {
    format: 'EPUB',
    progressRatio: 0,
    chapterIndex: 0,
    chapterTitle: firstTitle,
    epubCfi: buildEpubCfi(0, [4, 2], 0, firstSpineId),
  };

  return {
    bookId: `local:${partialHash}`,
    format: 'EPUB',
    title: finalTitle,
    author: finalAuthor,
    coverUri: coverUri ?? undefined,
    sourceType: 'LOCAL',
    localPath: localPath,
    fileSize: fileSize,
    partialHash: partialHash,
    totalChapters: totalChapters,
    addedAt: nowMs,
    lastReadAt: nowMs,
    progressRatio: 0,
    currentLocator: epubLocator,
  };
}

export function buildImportedPdfBook(
  displayName: string,
  localPath: string,
  fileSize: number,
  partialHash: string,
  totalPages: number,
  nowMs: number = Date.now()
): Book {
  const pdfLocator: Locator = {
    format: 'PDF',
    progressRatio: 0,
    pageIndex: 0,
    scrollYRatio: 0,
  };

  return {
    bookId: `local:${partialHash}`,
    format: 'PDF',
    title: stripExtension(displayName),
    author: '本地 PDF',
    sourceType: 'LOCAL',
    localPath: localPath,
    fileSize: fileSize,
    partialHash: partialHash,
    totalChapters: Math.max(1, totalPages),
    addedAt: nowMs,
    lastReadAt: nowMs,
    progressRatio: 0,
    currentLocator: pdfLocator,
  };
}

export function buildImportedTxtBook(
  displayName: string,
  localPath: string,
  scan: TxtFileScanResult,
  nowMs: number = Date.now()
): Book {
  const firstChapterTitle = scan.chapters.length > 0 ? scan.chapters[0].title : '正文';
  const initialLocator: Locator = {
    format: 'TXT',
    progressRatio: 0,
    chapterIndex: 0,
    chapterTitle: firstChapterTitle,
    charOffset: 0,
  };

  return {
    bookId: `local:${scan.partialHash}`,
    format: 'TXT',
    title: stripExtension(displayName),
    author: '本地导入',
    sourceType: 'LOCAL',
    localPath: localPath,
    fileSize: scan.fileSize,
    partialHash: scan.partialHash,
    charset: scan.detected.encoding,
    totalChapters: Math.max(1, scan.chapters.length),
    addedAt: nowMs,
    lastReadAt: nowMs,
    progressRatio: 0,
    currentLocator: initialLocator,
  };
}

/**
 * Pure/injectable import pipeline for a staged file:
 * 1. Combines 8-byte magic header with displayName/mimeType.
 * 2. When a ZIP header is detected on a non-`.epub` filename (e.g. `.bin` or misnamed `.txt`),
 *    probes for `META-INF/container.xml` so genuine renamed EPUBs are recovered while plain ZIPs are rejected.
 * 3. Extracts OPF title/author/spine/TOC for EPUB, page count for PDF, and charset/chapters for TXT.
 */
export async function resolveAndBuildImportedBook(
  stagedFilePath: string,
  displayName: string,
  mimeType: string,
  headerBytes: Uint8Array,
  booksDir: string,
  deps: ImportMetadataDependencies,
  moveFile: (srcPath: string, dstPath: string) => void = moveOrCopyFile
): Promise<SingleImportResult> {
  let detectedFormat = detectBookFormat(displayName, mimeType, headerBytes);
  let probedEpubPkg: EpubPackage | null = null;
  const zipHeader = hasZipMagic(headerBytes);

  if (zipHeader && detectedFormat !== 'EPUB' && detectedFormat !== 'PDF' && detectedFormat !== 'FB2') {
    probedEpubPkg = await deps.probeEpub(stagedFilePath);
    if (probedEpubPkg !== null) {
      detectedFormat = 'EPUB';
    } else {
      return {
        status: 'UNSUPPORTED',
        displayName: displayName,
        reason: '仅支持 TXT、EPUB、MOBI、AZW3、FB2、PDF 格式（普通 ZIP 压缩包不包含 EPUB 容器）',
      };
    }
  }

  if (detectedFormat === null) {
    return {
      status: 'UNSUPPORTED',
      displayName: displayName,
      reason: '仅支持 TXT、EPUB、MOBI、AZW3、FB2、PDF 格式',
    };
  }

  if (detectedFormat === 'TXT') {
    const scan = await deps.scanTxtFile(stagedFilePath);
    const bookId = `local:${scan.partialHash}`;
    const destPath = `${booksDir}/${safeBookFileStem(bookId)}.txt`;
    moveFile(stagedFilePath, destPath);
    return {
      status: 'SUCCESS',
      book: buildImportedTxtBook(displayName, destPath, scan),
    };
  }

  const hashScan = await deps.hashFile(stagedFilePath);
  const bookId = `local:${hashScan.partialHash}`;
  const ext = extensionForFormat(detectedFormat);
  const destPath = `${booksDir}/${safeBookFileStem(bookId)}.${ext}`;
  moveFile(stagedFilePath, destPath);

  if (detectedFormat === 'EPUB') {
    const pkg = probedEpubPkg !== null ? probedEpubPkg : await deps.probeEpub(destPath);
    const parentEnd = booksDir.lastIndexOf('/');
    const filesDir = parentEnd > 0 ? booksDir.slice(0, parentEnd) : booksDir;
    const coverUri = await extractAndCacheEpubCover(filesDir, `${filesDir}/cache`, bookId, destPath);
    return {
      status: 'SUCCESS',
      book: buildImportedEpubBook(displayName, destPath, hashScan.fileSize, hashScan.partialHash, pkg, Date.now(), coverUri),
    };
  }

  if (detectedFormat === 'MOBI' || detectedFormat === 'AZW3' || detectedFormat === 'FB2') {
    const parentEnd = booksDir.lastIndexOf('/');
    const filesDir = parentEnd > 0 ? booksDir.slice(0, parentEnd) : booksDir;
    const coverUri = await extractAndCacheBookCover(filesDir, `${filesDir}/cache`, bookId, detectedFormat, destPath);
    const nowMs = Date.now();
    const initialLocator: Locator = {
      format: detectedFormat,
      progressRatio: 0,
      chapterIndex: 0,
      chapterTitle: '第 1 章',
      epubCfi: buildEpubCfi(0, [4, 2], 0, null),
    };
    return {
      status: 'SUCCESS',
      book: {
        bookId,
        format: detectedFormat,
        title: stripExtension(displayName),
        author: `本地 ${detectedFormat}`,
        coverUri: coverUri ?? null,
        sourceType: 'LOCAL',
        localPath: destPath,
        fileSize: hashScan.fileSize,
        partialHash: hashScan.partialHash,
        totalChapters: 1,
        addedAt: nowMs,
        lastReadAt: nowMs,
        progressRatio: 0,
        currentLocator: initialLocator,
      },
    };
  }

  const totalPages = await deps.countPdfPages(destPath);
  return {
    status: 'SUCCESS',
    book: buildImportedPdfBook(displayName, destPath, hashScan.fileSize, hashScan.partialHash, totalPages),
  };
}

export interface BookImportProgress {
  isImporting: boolean;
  currentIndex: number;
  totalCount: number;
  fileName: string;
  stage: string;
  fraction: number;
}

export function createIdleBookImportProgress(): BookImportProgress {
  return {
    isImporting: false,
    currentIndex: 0,
    totalCount: 0,
    fileName: '',
    stage: '',
    fraction: 0,
  };
}

async function importSingleBookFromUri(
  context: common.UIAbilityContext,
  sourceUri: string,
  onItemProgress?: (fileName: string, stage: string, itemFraction: number) => void,
): Promise<SingleImportResult> {
  const displayName = extractFileNameFromUri(sourceUri);
  const booksDir = `${context.filesDir}/books`;
  ensureDirectoryExists(booksDir);

  stagingSeqCounter += 1;
  const stagingPath = `${booksDir}/.staging_${Date.now()}_${stagingSeqCounter}.tmp`;

  try {
    const headerBuffer = new Uint8Array(8);
    let headerCaptured = 0;
    let totalBytes = -1;
    let copiedBytes = 0;
    let lastProgressEmitMs = 0;
    if (onItemProgress !== undefined) {
      onItemProgress(displayName, '正在读取文件…', 0.04);
    }

    const srcFile = fileIo.openSync(sourceUri, fileIo.OpenMode.READ_ONLY);
    try {
      try {
        const st = fileIo.statSync(srcFile.fd);
        if (st.size > 0) {
          totalBytes = st.size;
        }
      } catch {
        totalBytes = -1;
      }
      const dstFile = fileIo.openSync(
        stagingPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      try {
        const chunkBuf = new ArrayBuffer(65536);
        while (true) {
          const readLen = fileIo.readSync(srcFile.fd, chunkBuf);
          if (readLen <= 0) {
            break;
          }
          if (headerCaptured < headerBuffer.length) {
            const toCopy = Math.min(readLen, headerBuffer.length - headerCaptured);
            const srcSlice = new Uint8Array(chunkBuf, 0, toCopy);
            headerBuffer.set(srcSlice, headerCaptured);
            headerCaptured += toCopy;
          }
          fileIo.writeSync(dstFile.fd, chunkBuf, { length: readLen });
          copiedBytes += readLen;
          if (onItemProgress !== undefined) {
            const now = Date.now();
            if (now - lastProgressEmitMs >= 32) {
              lastProgressEmitMs = now;
              const copyRatio = totalBytes > 0
                ? Math.max(0, Math.min(1, copiedBytes / totalBytes))
                : Math.max(0, Math.min(0.9, 1 - 1 / (1 + copiedBytes / (2 * 1024 * 1024))));
              onItemProgress(displayName, '正在复制文件…', 0.05 + copyRatio * 0.65);
            }
          }
        }
      } finally {
        fileIo.closeSync(dstFile);
      }
    } finally {
      fileIo.closeSync(srcFile);
    }

    if (onItemProgress !== undefined) {
      onItemProgress(displayName, '正在识别格式与解析封面…', 0.80);
    }
    const headerSlice = headerBuffer.slice(0, headerCaptured);
    const deps: ImportMetadataDependencies = {
      probeEpub: async (path: string): Promise<EpubPackage | null> => {
        return probeHarmonyEpubPackage(path, context.cacheDir);
      },
      countPdfPages: async (path: string): Promise<number> => {
        return countHarmonyPdfPages(path);
      },
      hashFile: async (path: string): Promise<FileHashScanResult> => {
        return hashFileInTaskPool(path);
      },
      scanTxtFile: async (path: string): Promise<TxtFileScanResult> => {
        return scanTxtFileInTaskPool(path);
      },
    };

    const result = await resolveAndBuildImportedBook(
      stagingPath,
      displayName,
      '',
      headerSlice,
      booksDir,
      deps
    );
    if (onItemProgress !== undefined) {
      onItemProgress(displayName, result.status === 'SUCCESS' ? '导入完成' : '处理完成', 1.0);
    }
    hilog.info(
      0x0000,
      'OmniImporter',
      'importSingle name=%{public}s headerLen=%{public}d status=%{public}s',
      displayName,
      headerCaptured,
      result.status
    );
    if (result.status !== 'SUCCESS') {
      removeFileIfExists(stagingPath);
    }
    return result;
  } catch (err) {
    removeFileIfExists(stagingPath);
    const message = err instanceof Error ? err.message : String(err);
    return {
      status: 'FAILED',
      displayName: displayName,
      reason: message,
    };
  }
}

/**
 * Opens `@kit.CoreFileKit` `picker.DocumentViewPicker` allowing up to 20 `.txt`/`.pdf`/`.epub`
 * books to be batch-imported into app sandbox storage with 8-byte magic sniffing,
 * off-main-thread TaskPool hashing/indexing, and EPUB OPF metadata extraction.
 */
export async function importLocalBooksWithReport(
  context: common.UIAbilityContext,
  onProgress?: (progress: BookImportProgress) => void,
): Promise<BatchImportReport> {
  const documentPicker = new picker.DocumentViewPicker(context);
  const selectOptions = new picker.DocumentSelectOptions();
  selectOptions.maxSelectNumber = 20;
  selectOptions.fileSuffixFilters = ['.txt', '.pdf', '.epub', '.mobi', '.prc', '.azw', '.azw3', '.fb2', '.fb2.zip'];

  const uris: string[] = await documentPicker.select(selectOptions);
  const imported: Book[] = [];
  const unsupportedNames: string[] = [];
  const failedMessages: string[] = [];
  const total = Math.max(1, uris.length);

  if (uris.length > 0 && onProgress !== undefined) {
    onProgress({
      isImporting: true,
      currentIndex: 1,
      totalCount: uris.length,
      fileName: extractFileNameFromUri(uris[0]),
      stage: '正在准备导入…',
      fraction: 0.02,
    });
  }

  for (let i = 0; i < uris.length; i++) {
    const itemNum = i + 1;
    const res = await importSingleBookFromUri(
      context,
      uris[i],
      onProgress !== undefined
        ? (fileName: string, stage: string, itemFraction: number) => {
            const clamped = Math.max(0, Math.min(1, itemFraction));
            const overall = Math.max(0, Math.min(1, (i + clamped) / total));
            onProgress({
              isImporting: true,
              currentIndex: itemNum,
              totalCount: total,
              fileName: fileName,
              stage: stage,
              fraction: overall,
            });
          }
        : undefined,
    );
    if (res.status === 'SUCCESS') {
      imported.push(res.book);
    } else if (res.status === 'UNSUPPORTED') {
      unsupportedNames.push(res.displayName);
    } else {
      failedMessages.push(`${res.displayName}(${res.reason})`);
    }
  }

  return {
    imported: imported,
    unsupportedNames: unsupportedNames,
    failedMessages: failedMessages,
  };
}

export async function importLocalBooks(
  context: common.UIAbilityContext,
  onProgress?: (progress: BookImportProgress) => void,
): Promise<Book[]> {
  const report = await importLocalBooksWithReport(context, onProgress);
  return report.imported;
}

export async function importLocalTxtBook(context: common.UIAbilityContext): Promise<Book | null> {
  const books = await importLocalBooks(context);
  return books.length > 0 ? books[0] : null;
}

/**
 * Stages raw downloaded/uploaded book bytes into `filesDir/books/` and runs the full
 * format-sniffing, partialHash, EPUB cover extraction, and metadata indexing pipeline.
 */
export async function importBookFromBytes(
  context: common.UIAbilityContext,
  displayName: string,
  mimeType: string,
  bytes: Uint8Array,
): Promise<SingleImportResult> {
  const booksDir = `${context.filesDir}/books`;
  ensureDirectoryExists(booksDir);
  stagingSeqCounter += 1;
  const stagingPath = `${booksDir}/.bytes_staging_${Date.now()}_${stagingSeqCounter}.tmp`;
  try {
    const dstFile = fileIo.openSync(
      stagingPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC,
    );
    try {
      const sliceBuf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      fileIo.writeSync(dstFile.fd, sliceBuf);
    } finally {
      fileIo.closeSync(dstFile);
    }
    const headerLen = Math.min(8, bytes.length);
    const headerSlice = bytes.slice(0, headerLen);
    const deps: ImportMetadataDependencies = {
      probeEpub: async (path: string): Promise<EpubPackage | null> => {
        return probeHarmonyEpubPackage(path, context.cacheDir);
      },
      countPdfPages: async (path: string): Promise<number> => {
        return countHarmonyPdfPages(path);
      },
      hashFile: async (path: string): Promise<FileHashScanResult> => {
        return hashFileInTaskPool(path);
      },
      scanTxtFile: async (path: string): Promise<TxtFileScanResult> => {
        return scanTxtFileInTaskPool(path);
      },
    };
    const result = await resolveAndBuildImportedBook(
      stagingPath,
      displayName,
      mimeType,
      headerSlice,
      booksDir,
      deps,
    );
    if (result.status !== 'SUCCESS') {
      removeFileIfExists(stagingPath);
    }
    return result;
  } catch (err) {
    removeFileIfExists(stagingPath);
    const message = err instanceof Error ? err.message : String(err);
    return {
      status: 'FAILED',
      displayName,
      reason: message,
    };
  }
}
