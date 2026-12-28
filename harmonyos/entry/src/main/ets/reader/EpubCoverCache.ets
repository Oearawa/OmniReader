import { zlib } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { decodeFb2XmlBytes, parseEpubPackage, parseFb2Xml, parseMobiBytes } from 'engine_reader';

const MAX_COVER_WIDTH: number = 320;
const MAX_COVER_HEIGHT: number = 440;
let coverSeqCounter: number = 0;

function safeCoverStem(bookId: string): string {
  return bookId.replace(/[^A-Za-z0-9._-]/g, '_');
}

function ensureDir(dirPath: string): void {
  try {
    if (!fileIo.accessSync(dirPath)) {
      fileIo.mkdirSync(dirPath);
    }
  } catch {
    try {
      fileIo.mkdirSync(dirPath);
    } catch {
      // Ignore concurrent mkdir
    }
  }
}

function findCaseInsensitiveFile(rootDir: string, relPath: string): string | null {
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
    // Fallback walk
  }
  const segs = clean.split('/');
  let cur = rootDir;
  for (let i = 0; i < segs.length; i++) {
    const seg = segs[i];
    if (seg.length === 0 || seg === '.' || seg === '..') {
      continue;
    }
    const cand = `${cur}/${seg}`;
    try {
      if (fileIo.accessSync(cand)) {
        cur = cand;
        continue;
      }
    } catch {
      // Directory scan fallback
    }
    try {
      const entries: string[] = fileIo.listFileSync(cur);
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
      cur = `${cur}/${matched}`;
    } catch {
      return null;
    }
  }
  try {
    return fileIo.statSync(cur).isFile() ? cur : null;
  } catch {
    return null;
  }
}

function removeTree(dirPath: string): void {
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
      removeTree(`${dirPath}/${entries[i]}`);
    }
    fileIo.rmdirSync(dirPath);
  } catch {
    // Ignore cleanup errors
  }
}

function copyBinaryFile(srcPath: string, dstPath: string): void {
  const src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
  const dst = fileIo.openSync(dstPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
  try {
    const buf = new ArrayBuffer(65536);
    while (true) {
      const readLen = fileIo.readSync(src.fd, buf);
      if (readLen <= 0) {
        break;
      }
      fileIo.writeSync(dst.fd, buf, { length: readLen });
    }
  } finally {
    fileIo.closeSync(src);
    fileIo.closeSync(dst);
  }
}

async function compressCoverThumbnail(rawImagePath: string, dstPath: string): Promise<boolean> {
  let imageSource: image.ImageSource | null = null;
  let pixelMap: image.PixelMap | null = null;
  let imagePacker: image.ImagePacker | null = null;
  try {
    imageSource = image.createImageSource(rawImagePath);
    const info = await imageSource.getImageInfo();
    const srcW = Math.max(1, info.size.width);
    const srcH = Math.max(1, info.size.height);
    const scale = Math.min(MAX_COVER_WIDTH / srcW, MAX_COVER_HEIGHT / srcH, 1.0);
    const dstW = Math.max(1, Math.round(srcW * scale));
    const dstH = Math.max(1, Math.round(srcH * scale));
    pixelMap = await imageSource.createPixelMap({
      desiredSize: { width: dstW, height: dstH },
    });
    imagePacker = image.createImagePacker();
    const packed: ArrayBuffer = await imagePacker.packing(pixelMap, {
      format: 'image/jpeg',
      quality: 86,
    });
    const out = fileIo.openSync(dstPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(out.fd, packed);
    } finally {
      fileIo.closeSync(out);
    }
    return true;
  } catch {
    return false;
  } finally {
    try {
      pixelMap?.release();
    } catch {
      // Ignore
    }
    try {
      imageSource?.release();
    } catch {
      // Ignore
    }
    try {
      imagePacker?.release();
    } catch {
      // Ignore
    }
  }
}

export async function extractAndCacheEpubCover(
  filesDir: string,
  cacheDir: string,
  bookId: string,
  epubPath: string,
): Promise<string | null> {
  const coversDir = `${filesDir}/covers`;
  ensureDir(coversDir);
  const stem = safeCoverStem(bookId);
  const targetPath = `${coversDir}/${stem}.jpg`;
  try {
    if (fileIo.accessSync(targetPath) && fileIo.statSync(targetPath).size > 0) {
      return targetPath;
    }
  } catch {
    // Not cached yet
  }
  if (epubPath.length === 0) {
    return null;
  }

  // Reuse already extracted EPUB folder in cacheDir if available to avoid duplicate unzip work
  const cachedExtractRoot = `${cacheDir}/epub/${stem}`;
  let workDir = cachedExtractRoot;
  let ownsTempDir = false;
  let hasContainer = findCaseInsensitiveFile(workDir, 'META-INF/container.xml') !== null;

  if (!hasContainer) {
    coverSeqCounter += 1;
    workDir = `${cacheDir}/cover_tmp_${Date.now()}_${coverSeqCounter}`;
    ownsTempDir = true;
    try {
      ensureDir(workDir);
      await zlib.decompressFile(epubPath, workDir);
      hasContainer = findCaseInsensitiveFile(workDir, 'META-INF/container.xml') !== null;
    } catch {
      if (ownsTempDir) {
        removeTree(workDir);
      }
      return null;
    }
  }

  try {
    if (!hasContainer) {
      return null;
    }
    const containerFile = findCaseInsensitiveFile(workDir, 'META-INF/container.xml');
    if (containerFile === null) {
      return null;
    }
    const containerXml = fileIo.readTextSync(containerFile);
    const prelim = parseEpubPackage(containerXml, '<package></package>', null);
    const opfFile = findCaseInsensitiveFile(workDir, prelim.opfPath);
    if (opfFile === null) {
      return null;
    }
    const opfXml = fileIo.readTextSync(opfFile);
    const pkg = parseEpubPackage(containerXml, opfXml, null);
    if (pkg.coverHref === null || pkg.coverHref.trim().length === 0) {
      return null;
    }
    const rawImageFile = findCaseInsensitiveFile(workDir, pkg.coverHref);
    if (rawImageFile === null) {
      return null;
    }
    const packedOk = await compressCoverThumbnail(rawImageFile, targetPath);
    if (!packedOk) {
      copyBinaryFile(rawImageFile, targetPath);
    }
    try {
      return fileIo.accessSync(targetPath) && fileIo.statSync(targetPath).size > 0 ? targetPath : null;
    } catch {
      return null;
    }
  } catch {
    return null;
  } finally {
    if (ownsTempDir) {
      removeTree(workDir);
    }
  }
}

function readBinaryFileBytes(filePath: string): Uint8Array | null {
  try {
    const stat = fileIo.statSync(filePath);
    if (stat.size <= 0 || stat.size > 64 * 1024 * 1024) {
      return null;
    }
    const buf = new ArrayBuffer(stat.size);
    const f = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
    try {
      const readLen = fileIo.readSync(f.fd, buf);
      return readLen > 0 ? new Uint8Array(buf, 0, readLen) : null;
    } finally {
      fileIo.closeSync(f);
    }
  } catch {
    return null;
  }
}

async function extractAndCacheReflowableCover(
  filesDir: string,
  cacheDir: string,
  bookId: string,
  bookPath: string,
  isFb2: boolean,
): Promise<string | null> {
  const coversDir = `${filesDir}/covers`;
  ensureDir(coversDir);
  const stem = safeCoverStem(bookId);
  const targetPath = `${coversDir}/${stem}.jpg`;
  try {
    if (fileIo.accessSync(targetPath) && fileIo.statSync(targetPath).size > 0) {
      return targetPath;
    }
  } catch {
    // Not cached yet
  }
  if (bookPath.length === 0) {
    return null;
  }
  const rawBytes = readBinaryFileBytes(bookPath);
  if (rawBytes === null || rawBytes.length === 0) {
    return null;
  }
  coverSeqCounter += 1;
  const tmpRawPath = `${cacheDir}/cover_raw_${Date.now()}_${coverSeqCounter}.bin`;
  try {
    ensureDir(cacheDir);
    const archive = isFb2
      ? parseFb2Xml(decodeFb2XmlBytes(rawBytes), stem)
      : parseMobiBytes(rawBytes, stem);
    let coverBytes: Uint8Array | null = null;
    if (archive.coverImageFileName !== null) {
      for (let i = 0; i < archive.images.length; i++) {
        if (archive.images[i].fileName === archive.coverImageFileName) {
          coverBytes = archive.images[i].bytes;
          break;
        }
      }
    }
    if (coverBytes === null && archive.images.length > 0) {
      coverBytes = archive.images[0].bytes;
    }
    if (coverBytes === null || coverBytes.length === 0) {
      return null;
    }
    const out = fileIo.openSync(
      tmpRawPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC,
    );
    try {
      const copyBuf = coverBytes.buffer.slice(
        coverBytes.byteOffset,
        coverBytes.byteOffset + coverBytes.byteLength,
      );
      fileIo.writeSync(out.fd, copyBuf);
    } finally {
      fileIo.closeSync(out);
    }
    const packedOk = await compressCoverThumbnail(tmpRawPath, targetPath);
    if (!packedOk) {
      copyBinaryFile(tmpRawPath, targetPath);
    }
    return fileIo.accessSync(targetPath) && fileIo.statSync(targetPath).size > 0 ? targetPath : null;
  } catch {
    return null;
  } finally {
    try {
      if (fileIo.accessSync(tmpRawPath)) {
        fileIo.unlinkSync(tmpRawPath);
      }
    } catch {
      // Ignore cleanup errors
    }
  }
}

export async function extractAndCacheBookCover(
  filesDir: string,
  cacheDir: string,
  bookId: string,
  format: string,
  bookPath: string,
): Promise<string | null> {
  if (format === 'EPUB') {
    return extractAndCacheEpubCover(filesDir, cacheDir, bookId, bookPath);
  }
  if (format === 'MOBI' || format === 'AZW3') {
    return extractAndCacheReflowableCover(filesDir, cacheDir, bookId, bookPath, false);
  }
  if (format === 'FB2') {
    return extractAndCacheReflowableCover(filesDir, cacheDir, bookId, bookPath, true);
  }
  return null;
}
