import { zlib } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  BookFormat,
  DiskCacheLruManager,
  createDefaultCachePolicy,
} from 'core_model';
import {
  EpubPackage,
  PageSpreadSnapshot,
  RenderedImageBlock,
  TxtReaderEngine,
  UnpackedEbookArchive,
  buildStandardEpubContainerXml,
  buildStandardEpubContentOpf,
  buildStandardEpubTocNcx,
  decodeFb2XmlBytes,
  parseEpubPackage,
  parseFb2Xml,
  parseMobiBytes,
} from 'engine_reader';
import { EpubIllustrationPixelMapCache } from './EpubIllustrationLightbox';
import {
  HarmonyDirCacheFileSystem,
  computeHarmonyDirectorySize,
  findExtractedFileCaseInsensitive,
} from './EpubPurifiedHelper';

export interface EpubExtractAndParseResult {
  safeKey: string;
  extractedDir: string;
  parsedPkg: EpubPackage | null;
  lruManager: DiskCacheLruManager | null;
}

export function initEpubCacheLruManager(cacheDir: string): DiskCacheLruManager {
  const epubRoot = `${cacheDir}/epub`;
  try {
    if (!fileIo.accessSync(epubRoot)) {
      fileIo.mkdirSync(epubRoot);
    }
  } catch {
    try {
      fileIo.mkdirSync(epubRoot);
    } catch {
      // Ignore if already exists
    }
  }
  const policy = createDefaultCachePolicy();
  const mgr = new DiskCacheLruManager(
    policy.epubExtractMaxBytes,
    policy.epubExtractMaxEntries,
    new HarmonyDirCacheFileSystem(epubRoot),
  );
  try {
    const entries: string[] = fileIo.listFileSync(epubRoot);
    for (let i = 0; i < entries.length; i++) {
      const key = entries[i];
      const dirPath = `${epubRoot}/${key}`;
      const st = fileIo.statSync(dirPath);
      if (st.isDirectory()) {
        mgr.recordEntry(key, computeHarmonyDirectorySize(dirPath), st.mtime * 1000);
      }
    }
  } catch (err) {
    hilog.warn(0x0000, 'YueDu', 'initEpubCacheLru scan failed: %{public}s', `${err}`);
  }
  return mgr;
}

function ensureDirSync(dirPath: string): void {
  try {
    if (!fileIo.accessSync(dirPath)) {
      fileIo.mkdirSync(dirPath);
    }
  } catch {
    try {
      fileIo.mkdirSync(dirPath);
    } catch {
      // Ignore if already exists
    }
  }
}

function writeTextFileSync(filePath: string, content: string): void {
  const f = fileIo.openSync(
    filePath,
    fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC,
  );
  try {
    fileIo.writeSync(f.fd, content);
  } finally {
    fileIo.closeSync(f);
  }
}

function writeBinaryFileSync(filePath: string, bytes: Uint8Array): void {
  const f = fileIo.openSync(
    filePath,
    fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC,
  );
  try {
    const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    fileIo.writeSync(f.fd, buf);
  } finally {
    fileIo.closeSync(f);
  }
}

function readAllBytesSync(filePath: string): Uint8Array {
  const st = fileIo.statSync(filePath);
  const size = Math.max(0, st.size);
  const out = new Uint8Array(size);
  if (size === 0) {
    return out;
  }
  const f = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
  try {
    let offset = 0;
    const chunk = new ArrayBuffer(65536);
    while (offset < size) {
      const readLen = fileIo.readSync(f.fd, chunk);
      if (readLen <= 0) {
        break;
      }
      const slice = new Uint8Array(chunk, 0, Math.min(readLen, size - offset));
      out.set(slice, offset);
      offset += slice.length;
    }
  } finally {
    fileIo.closeSync(f);
  }
  return out;
}

function writeUnpackedArchiveToEpubDir(archive: UnpackedEbookArchive, unpackDir: string): void {
  const metaInfDir = `${unpackDir}/META-INF`;
  const oebpsDir = `${unpackDir}/OEBPS`;
  const textDir = `${oebpsDir}/Text`;
  const imagesDir = `${oebpsDir}/Images`;
  ensureDirSync(metaInfDir);
  ensureDirSync(oebpsDir);
  ensureDirSync(textDir);
  if (archive.images.length > 0) {
    ensureDirSync(imagesDir);
  }
  writeTextFileSync(`${metaInfDir}/container.xml`, buildStandardEpubContainerXml());
  writeTextFileSync(`${oebpsDir}/content.opf`, buildStandardEpubContentOpf(archive));
  writeTextFileSync(`${oebpsDir}/toc.ncx`, buildStandardEpubTocNcx(archive));
  for (let i = 0; i < archive.chapters.length; i++) {
    writeTextFileSync(`${textDir}/${archive.chapters[i].fileName}`, archive.chapters[i].xhtml);
  }
  for (let i = 0; i < archive.images.length; i++) {
    writeBinaryFileSync(`${imagesDir}/${archive.images[i].fileName}`, archive.images[i].bytes);
  }
}

function findFirstFb2InDir(dirPath: string): string | null {
  let fallbackPath: string | null = null;
  try {
    const entries: string[] = fileIo.listFileSync(dirPath);
    for (let i = 0; i < entries.length; i++) {
      const full = `${dirPath}/${entries[i]}`;
      const st = fileIo.statSync(full);
      if (st.isDirectory()) {
        const nested = findFirstFb2InDir(full);
        if (nested !== null) {
          return nested;
        }
      } else if (st.isFile()) {
        if (entries[i].toLowerCase().endsWith('.fb2')) {
          return full;
        }
        if (fallbackPath === null) {
          fallbackPath = full;
        }
      }
    }
  } catch {
    // Ignore
  }
  return fallbackPath;
}

export function cacheCoverFromExtractedDir(
  filesDir: string,
  bookId: string,
  extractedDir: string,
  pkg: EpubPackage,
): string | null {
  let coverHref: string | null = null;
  const coverById = pkg.manifest.get('cover-image');
  if (coverById !== undefined) {
    coverHref = coverById.href;
  } else {
    pkg.manifest.forEach((item) => {
      if (coverHref === null && item.properties !== null && item.properties.includes('cover-image')) {
        coverHref = item.href;
      }
    });
    if (coverHref === null) {
      pkg.manifest.forEach((item) => {
        if (coverHref === null && item.mediaType.toLowerCase().startsWith('image/')) {
          coverHref = item.href;
        }
      });
    }
  }
  if (coverHref === null) {
    return null;
  }
  const srcPath = findExtractedFileCaseInsensitive(extractedDir, coverHref);
  if (srcPath === null) {
    return null;
  }
  const dotIdx = srcPath.lastIndexOf('.');
  const ext = dotIdx > 0 ? srcPath.slice(dotIdx + 1).toLowerCase() : 'jpg';
  const coversDir = `${filesDir}/covers`;
  ensureDirSync(coversDir);
  const safeKey = bookId.replace(/[^A-Za-z0-9._-]/g, '_');
  const destPath = `${coversDir}/${safeKey}.${ext.length > 0 ? ext : 'jpg'}`;
  try {
    const bytes = readAllBytesSync(srcPath);
    if (bytes.length === 0) {
      return null;
    }
    writeBinaryFileSync(destPath, bytes);
    return destPath;
  } catch {
    return null;
  }
}

export async function extractAndParseEpubArchive(
  bookId: string,
  localPath: string,
  cacheDir: string,
  onExtractingChanged: (extracting: boolean) => void,
  isSessionValid: () => boolean,
  format: BookFormat = 'EPUB',
  fallbackTitle: string = '',
): Promise<EpubExtractAndParseResult | null> {
  if (localPath.length === 0 || !fileIo.accessSync(localPath)) {
    return {
      safeKey: '',
      extractedDir: '',
      parsedPkg: null,
      lruManager: null,
    };
  }
  const safeKey = bookId.replace(/[^A-Za-z0-9._-]/g, '_');
  const epubRoot = `${cacheDir}/epub`;
  ensureDirSync(epubRoot);
  const unpackDir = `${epubRoot}/${safeKey}`;
  const markerPath = `${unpackDir}/.omni_extracted_ok`;
  const fileStat = fileIo.statSync(localPath);
  const expectedSig = `${fileStat.size}:${fileStat.mtime}:${format}`;

  let needExtract = true;
  try {
    if (
      fileIo.accessSync(unpackDir) &&
      fileIo.accessSync(markerPath) &&
      fileIo.readTextSync(markerPath).trim() === expectedSig &&
      findExtractedFileCaseInsensitive(unpackDir, 'META-INF/container.xml') !== null
    ) {
      needExtract = false;
    }
  } catch (err) {
    hilog.warn(0x0000, 'YueDu', 'EPUB cache marker check failed: %{public}s', `${err}`);
    needExtract = true;
  }

  let lruManager: DiskCacheLruManager | null = null;
  if (needExtract) {
    onExtractingChanged(true);
    const lru = initEpubCacheLruManager(cacheDir);
    lruManager = lru;
    lru.pin(safeKey);
    try {
      if (fileIo.accessSync(unpackDir)) {
        fileIo.rmdirSync(unpackDir);
      }
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'EPUB unpackDir pre-clean failed: %{public}s', `${err}`);
    }
    ensureDirSync(unpackDir);
    if (format === 'MOBI' || format === 'AZW3') {
      const rawBytes = readAllBytesSync(localPath);
      const archive = parseMobiBytes(rawBytes, fallbackTitle);
      writeUnpackedArchiveToEpubDir(archive, unpackDir);
    } else if (format === 'FB2') {
      const rawBytes = readAllBytesSync(localPath);
      const isZip = rawBytes.length >= 4 && rawBytes[0] === 0x50 && rawBytes[1] === 0x4B && rawBytes[2] === 0x03 && rawBytes[3] === 0x04;
      let fb2Bytes: Uint8Array = rawBytes;
      if (isZip) {
        const fb2Tmp = `${unpackDir}/_fb2_zip_tmp`;
        ensureDirSync(fb2Tmp);
        await zlib.decompressFile(localPath, fb2Tmp);
        const extractedFb2Path = findFirstFb2InDir(fb2Tmp);
        if (extractedFb2Path === null) {
          throw new Error('FB2 压缩包内未找到正文文件');
        }
        fb2Bytes = readAllBytesSync(extractedFb2Path);
        try { fileIo.rmdirSync(fb2Tmp); } catch { /* ignore */ }
      }
      const xmlText = decodeFb2XmlBytes(fb2Bytes);
      const archive = parseFb2Xml(xmlText, fallbackTitle);
      writeUnpackedArchiveToEpubDir(archive, unpackDir);
    } else {
      await zlib.decompressFile(localPath, unpackDir);
    }
    try {
      writeTextFileSync(markerPath, expectedSig);
    } catch (err) {
      hilog.warn(0x0000, 'YueDu', 'EPUB marker write failed: %{public}s', `${err}`);
    }
    const dirSize = computeHarmonyDirectorySize(unpackDir);
    lru.recordEntry(safeKey, dirSize, Date.now());
    lru.evictIfNeeded();
  }
  onExtractingChanged(false);
  if (!isSessionValid()) {
    return null;
  }

  let parsedPkg: EpubPackage | null = null;
  const containerPath = findExtractedFileCaseInsensitive(unpackDir, 'META-INF/container.xml');
  if (containerPath !== null) {
    const containerXml = fileIo.readTextSync(containerPath);
    const preliminary = parseEpubPackage(containerXml, '<package></package>', null);
    const opfDiskPath = findExtractedFileCaseInsensitive(unpackDir, preliminary.opfPath);
    if (opfDiskPath !== null) {
      const opfXml = fileIo.readTextSync(opfDiskPath);
      const withManifest = parseEpubPackage(containerXml, opfXml, null);
      let navXml: string | null = null;
      let ncxXml: string | null = null;
      withManifest.manifest.forEach((item) => {
        if (navXml === null && item.properties !== null && item.properties.split(/\s+/).includes('nav')) {
          const p = findExtractedFileCaseInsensitive(unpackDir, item.href);
          if (p !== null) {
            navXml = fileIo.readTextSync(p);
          }
        }
        if (
          ncxXml === null &&
          (item.mediaType.toLowerCase().includes('dtbncx') || item.href.toLowerCase().endsWith('.ncx'))
        ) {
          const p = findExtractedFileCaseInsensitive(unpackDir, item.href);
          if (p !== null) {
            ncxXml = fileIo.readTextSync(p);
          }
        }
      });
      const primaryTocXml = navXml !== null ? navXml : ncxXml;
      const fallbackNcxXml = navXml !== null ? ncxXml : null;
      parsedPkg = parseEpubPackage(containerXml, opfXml, primaryTocXml, fallbackNcxXml);
    }
  }
  return {
    safeKey,
    extractedDir: unpackDir,
    parsedPkg,
    lruManager,
  };
}

export function buildEpubSpineChapterTitles(parsedPkg: EpubPackage): string[] {
  const titles: string[] = [];
  for (let i = 0; i < parsedPkg.spine.length; i++) {
    let label = `第 ${i + 1} 节`;
    for (let j = 0; j < parsedPkg.toc.length; j++) {
      if (parsedPkg.toc[j].spineIndex === i && parsedPkg.toc[j].title.trim().length > 0) {
        label = parsedPkg.toc[j].title;
        break;
      }
    }
    titles.push(label);
  }
  return titles;
}

export interface IllustrationDecodeResult {
  anyDecoded: boolean;
  aspectChanged: boolean;
}

export async function decodeEpubSlotIllustrations(
  purifiedEngine: TxtReaderEngine,
  illustrationCache: EpubIllustrationPixelMapCache,
): Promise<IllustrationDecodeResult> {
  const slots = purifiedEngine.getFrameSlots();
  const candidates: (PageSpreadSnapshot | null)[] = [slots.current, slots.prev, slots.next];
  const seenPaths = new Set<string>();
  const toDecode: RenderedImageBlock[] = [];
  for (let sIdx = 0; sIdx < candidates.length; sIdx++) {
    const snap = candidates[sIdx];
    if (snap === null) {
      continue;
    }
    for (let pIdx = 0; pIdx < snap.pages.length; pIdx++) {
      const imgs = snap.pages[pIdx].images ?? [];
      for (let iIdx = 0; iIdx < imgs.length; iIdx++) {
        const img = imgs[iIdx];
        if (!seenPaths.has(img.relPath)) {
          seenPaths.add(img.relPath);
          toDecode.push(img);
        }
      }
    }
  }
  if (toDecode.length === 0) {
    return { anyDecoded: false, aspectChanged: false };
  }
  let anyDecoded = false;
  let aspectChanged = false;
  for (let i = 0; i < toDecode.length; i++) {
    const img = toDecode[i];
    const layoutRatio = img.height > 1 ? img.width / img.height : 0;
    if (illustrationCache.getCachedPixelMap(img.relPath, img.width, img.height) !== null) {
      const cachedRaw = illustrationCache.getAspectRatio(img.relPath);
      if (cachedRaw !== null) {
        const cachedRatio = Math.max(0.4, Math.min(3.0, cachedRaw));
        if (layoutRatio <= 0 || Math.abs(layoutRatio - cachedRatio) > 0.04) {
          aspectChanged = true;
        }
      }
      continue;
    }
    if (!illustrationCache.tryMarkInFlight(img.relPath, img.width, img.height)) {
      continue;
    }
    const prevRaw = illustrationCache.getAspectRatio(img.relPath);
    const prevRatio = prevRaw !== null ? Math.max(0.4, Math.min(3.0, prevRaw)) : null;
    const ok = await illustrationCache.decodeAndCache(img.relPath, img.width, img.height);
    if (ok) {
      anyDecoded = true;
      const nextRaw = illustrationCache.getAspectRatio(img.relPath);
      if (nextRaw !== null) {
        const nextRatio = Math.max(0.4, Math.min(3.0, nextRaw));
        if (
          prevRatio === null ||
          Math.abs(prevRatio - nextRatio) > 0.03 ||
          layoutRatio <= 0 ||
          Math.abs(layoutRatio - nextRatio) > 0.04
        ) {
          aspectChanged = true;
        }
      }
    }
  }
  return { anyDecoded, aspectChanged };
}
