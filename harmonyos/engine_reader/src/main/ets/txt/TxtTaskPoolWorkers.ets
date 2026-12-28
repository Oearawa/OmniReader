import { taskpool } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { PARTIAL_HASH_CHUNK_SIZE, sha256Hex } from 'core_model';
import {
  ChapterIndex,
  DEFAULT_TXT_CHAPTER_RULES,
  STREAM_SCAN_CHUNK_BYTES,
  buildTxtChapterRulesWithCustomPattern,
  indexTxtBytes,
} from './TxtChapterIndexer';
import {
  DetectedCharset,
  HarmonyTxtByteDecoder,
  detectTxtCharsetWithMidSample,
  resolveTxtEncodingByName,
} from './TxtCharsetDetector';

export interface TxtFileScanResult {
  fileSize: number;
  partialHash: string;
  detected: DetectedCharset;
  chapters: ChapterIndex[];
}

/**
 * TaskPool `@Concurrent` worker that reads a local TXT file off the UI thread,
 * computes its deterministic partial SHA-256, detects charset, and builds ChapterIndex[].
 * Only passes Sendable primitive types (`string`) across thread boundaries.
 */
@Concurrent
export function scanTxtFileConcurrent(
  filePath: string,
  overrideCharset: string,
  customChapterRegex: string = '',
): string {
  const stat = fileIo.statSync(filePath);
  const fileSize: number = stat.size;
  const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
  try {
    // 1. Compute deterministic partial SHA-256 (head 64KB + mid 64KB + tail 64KB + uint64_be(size))
    const chunkSize = PARTIAL_HASH_CHUNK_SIZE;
    const headLen = Math.min(chunkSize, fileSize);
    const headBuf = new ArrayBuffer(headLen);
    if (headLen > 0) {
      fileIo.readSync(file.fd, headBuf, { offset: 0, length: headLen });
    }

    const midOffset = Math.floor(Math.max(0, fileSize - chunkSize) / 2);
    const midLen = Math.min(chunkSize, fileSize - midOffset);
    const midBuf = new ArrayBuffer(midLen);
    if (midLen > 0) {
      fileIo.readSync(file.fd, midBuf, { offset: midOffset, length: midLen });
    }

    const tailOffset = Math.max(0, fileSize - chunkSize);
    const tailLen = Math.min(chunkSize, fileSize - tailOffset);
    const tailBuf = new ArrayBuffer(tailLen);
    if (tailLen > 0) {
      fileIo.readSync(file.fd, tailBuf, { offset: tailOffset, length: tailLen });
    }

    const combined = new Uint8Array(headLen + midLen + tailLen + 8);
    combined.set(new Uint8Array(headBuf), 0);
    combined.set(new Uint8Array(midBuf), headLen);
    combined.set(new Uint8Array(tailBuf), headLen + midLen);
    const sizeView = new DataView(combined.buffer);
    sizeView.setUint32(headLen + midLen + tailLen, Math.floor(fileSize / 0x100000000), false);
    sizeView.setUint32(headLen + midLen + tailLen + 4, fileSize >>> 0, false);
    const partialHash = sha256Hex(combined);

    // 2. Detect charset from head 64 KiB + mid fallback sample, honoring manual override
    const autoDetected = detectTxtCharsetWithMidSample(new Uint8Array(headBuf), new Uint8Array(midBuf));
    const manualEncoding = resolveTxtEncodingByName(overrideCharset);
    const detected: DetectedCharset = manualEncoding !== null
      ? { encoding: manualEncoding, bomLength: manualEncoding === autoDetected.encoding ? autoDetected.bomLength : 0 }
      : autoDetected;

    // 3. Stream file in 64 KiB chunks to build byte-offset ChapterIndex[]
    const fullBuf = new Uint8Array(fileSize);
    let cursor = 0;
    const readChunk = new ArrayBuffer(STREAM_SCAN_CHUNK_BYTES);
    while (cursor < fileSize) {
      const toRead = Math.min(STREAM_SCAN_CHUNK_BYTES, fileSize - cursor);
      const readLen = fileIo.readSync(file.fd, readChunk, { offset: cursor, length: toRead });
      if (readLen <= 0) {
        break;
      }
      fullBuf.set(new Uint8Array(readChunk, 0, readLen), cursor);
      cursor += readLen;
    }

    const decoder = new HarmonyTxtByteDecoder();
    const rules = buildTxtChapterRulesWithCustomPattern(customChapterRegex, DEFAULT_TXT_CHAPTER_RULES);
    const chapters = indexTxtBytes(fullBuf, detected, decoder, rules);

    const result: TxtFileScanResult = {
      fileSize: fileSize,
      partialHash: partialHash,
      detected: detected,
      chapters: chapters,
    };
    return JSON.stringify(result);
  } finally {
    fileIo.closeSync(file);
  }
}

/**
 * TaskPool `@Concurrent` worker that reads a single chapter byte slice off the UI thread.
 * Passes only primitives (`string`, `number`) and returns a Sendable `ArrayBuffer`.
 */
@Concurrent
export function readTxtSliceConcurrent(
  filePath: string,
  startByteOffset: number,
  byteLength: number
): ArrayBuffer {
  if (byteLength <= 0) {
    return new ArrayBuffer(0);
  }
  const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
  try {
    const buf = new ArrayBuffer(byteLength);
    let totalRead = 0;
    while (totalRead < byteLength) {
      const n = fileIo.readSync(file.fd, buf, {
        offset: startByteOffset + totalRead,
        length: byteLength - totalRead,
      });
      if (n <= 0) {
        break;
      }
      totalRead += n;
    }
    return totalRead < byteLength ? buf.slice(0, totalRead) : buf;
  } finally {
    fileIo.closeSync(file);
  }
}

export async function scanTxtFileInTaskPool(
  filePath: string,
  overrideCharset: string = '',
  timeoutMs: number = 10000,
  customChapterRegex: string = '',
): Promise<TxtFileScanResult> {
  const safeOverride = overrideCharset.trim();
  const safeCustomRegex = customChapterRegex.trim();
  const task = new taskpool.Task(scanTxtFileConcurrent, filePath, safeOverride, safeCustomRegex);
  let timerId: number = -1;
  try {
    const execPromise = taskpool.execute(task).then((res) => res as string);
    let jsonText: string;
    if (timeoutMs > 0) {
      const timeoutPromise = new Promise<string>((_resolve, reject) => {
        timerId = setTimeout(() => {
          reject(new Error('TXT 文件扫描超时，请重试'));
        }, timeoutMs);
      });
      jsonText = await Promise.race([execPromise, timeoutPromise]);
    } else {
      jsonText = await execPromise;
    }
    return JSON.parse(jsonText) as TxtFileScanResult;
  } finally {
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
  }
}

export async function readTxtSliceInTaskPool(
  filePath: string,
  startByteOffset: number,
  byteLength: number
): Promise<Uint8Array> {
  const task = new taskpool.Task(readTxtSliceConcurrent, filePath, startByteOffset, byteLength);
  const buffer = (await taskpool.execute(task)) as ArrayBuffer;
  return new Uint8Array(buffer);
}

export interface FileHashScanResult {
  fileSize: number;
  partialHash: string;
}

@Concurrent
export function hashFileConcurrent(filePath: string): string {
  const stat = fileIo.statSync(filePath);
  const fileSize: number = stat.size;
  const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
  try {
    const chunkSize = PARTIAL_HASH_CHUNK_SIZE;
    const headLen = Math.min(chunkSize, fileSize);
    const headBuf = new ArrayBuffer(headLen);
    if (headLen > 0) {
      fileIo.readSync(file.fd, headBuf, { offset: 0, length: headLen });
    }
    const midOffset = Math.floor(Math.max(0, fileSize - chunkSize) / 2);
    const midLen = Math.min(chunkSize, fileSize - midOffset);
    const midBuf = new ArrayBuffer(midLen);
    if (midLen > 0) {
      fileIo.readSync(file.fd, midBuf, { offset: midOffset, length: midLen });
    }
    const tailOffset = Math.max(0, fileSize - chunkSize);
    const tailLen = Math.min(chunkSize, fileSize - tailOffset);
    const tailBuf = new ArrayBuffer(tailLen);
    if (tailLen > 0) {
      fileIo.readSync(file.fd, tailBuf, { offset: tailOffset, length: tailLen });
    }

    const combined = new Uint8Array(headLen + midLen + tailLen + 8);
    combined.set(new Uint8Array(headBuf), 0);
    combined.set(new Uint8Array(midBuf), headLen);
    combined.set(new Uint8Array(tailBuf), headLen + midLen);
    const view = new DataView(combined.buffer);
    view.setUint32(headLen + midLen + tailLen, Math.floor(fileSize / 0x100000000), false);
    view.setUint32(headLen + midLen + tailLen + 4, fileSize >>> 0, false);

    const out: FileHashScanResult = {
      fileSize: fileSize,
      partialHash: sha256Hex(combined),
    };
    return JSON.stringify(out);
  } finally {
    fileIo.closeSync(file);
  }
}

export async function hashFileInTaskPool(filePath: string): Promise<FileHashScanResult> {
  const task = new taskpool.Task(hashFileConcurrent, filePath);
  const jsonText = (await taskpool.execute(task)) as string;
  return JSON.parse(jsonText) as FileHashScanResult;
}
