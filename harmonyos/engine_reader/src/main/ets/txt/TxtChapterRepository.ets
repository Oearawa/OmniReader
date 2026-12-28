import { ChapterIndex, normalizeTxtNewlines } from './TxtChapterIndexer';
import {
  DetectedCharset,
  HarmonyTxtByteDecoder,
  TxtByteDecoder,
} from './TxtCharsetDetector';
import { readTxtSliceInTaskPool } from './TxtTaskPoolWorkers';

export interface ChapterByteSource {
  readSlice(startByteOffset: number, endByteOffset: number): Promise<Uint8Array>;
}

export class MemoryChapterByteSource implements ChapterByteSource {
  private readonly data: Uint8Array;

  constructor(data: Uint8Array) {
    this.data = data;
  }

  async readSlice(startByteOffset: number, endByteOffset: number): Promise<Uint8Array> {
    const safeStart = Math.max(0, Math.min(startByteOffset, this.data.length));
    const safeEnd = Math.max(safeStart, Math.min(endByteOffset, this.data.length));
    return this.data.subarray(safeStart, safeEnd);
  }
}

export class TaskPoolFileChapterByteSource implements ChapterByteSource {
  private readonly filePath: string;

  constructor(filePath: string) {
    this.filePath = filePath;
  }

  async readSlice(startByteOffset: number, endByteOffset: number): Promise<Uint8Array> {
    const length = Math.max(0, endByteOffset - startByteOffset);
    return readTxtSliceInTaskPool(this.filePath, startByteOffset, length);
  }
}

/**
 * On-demand TXT chapter decoder with an LRU cache and asynchronous prefetch
 * of adjacent chapters (N-1 and N+1).
 */
export class TxtChapterRepository {
  readonly detectedCharset: DetectedCharset;
  readonly chapters: ChapterIndex[];
  private readonly byteSource: ChapterByteSource;
  private readonly decoder: TxtByteDecoder;
  private readonly cacheCapacity: number;
  private readonly lruCache: Map<number, string> = new Map<number, string>();
  private closed: boolean = false;

  constructor(
    byteSource: ChapterByteSource,
    detectedCharset: DetectedCharset,
    chapters: ChapterIndex[],
    decoder: TxtByteDecoder = new HarmonyTxtByteDecoder(),
    cacheCapacity: number = 5
  ) {
    this.byteSource = byteSource;
    this.detectedCharset = detectedCharset;
    this.chapters = chapters;
    this.decoder = decoder;
    this.cacheCapacity = Math.max(1, cacheCapacity);
  }

  async loadChapter(chapterIndex: number, prefetchAdjacent: boolean = true): Promise<string> {
    if (chapterIndex < 0 || chapterIndex >= this.chapters.length) {
      throw new Error(`Chapter index ${chapterIndex} out of bounds (0..${this.chapters.length - 1})`);
    }
    const existing = this.getFromCache(chapterIndex);
    const text = existing !== null ? existing : await this.readAndCache(chapterIndex);

    if (prefetchAdjacent && !this.closed) {
      if (chapterIndex - 1 >= 0) {
        this.prefetchChapter(chapterIndex - 1);
      }
      if (chapterIndex + 1 < this.chapters.length) {
        this.prefetchChapter(chapterIndex + 1);
      }
    }
    return text;
  }

  isCached(chapterIndex: number): boolean {
    return this.lruCache.has(chapterIndex);
  }

  close(): void {
    this.closed = true;
    this.lruCache.clear();
  }

  private getFromCache(chapterIndex: number): string | null {
    const value = this.lruCache.get(chapterIndex);
    if (value === undefined) {
      return null;
    }
    // Refresh LRU recency
    this.lruCache.delete(chapterIndex);
    this.lruCache.set(chapterIndex, value);
    return value;
  }

  private putInCache(chapterIndex: number, content: string): void {
    if (this.lruCache.has(chapterIndex)) {
      this.lruCache.delete(chapterIndex);
    }
    this.lruCache.set(chapterIndex, content);
    while (this.lruCache.size > this.cacheCapacity) {
      const oldestKey = this.lruCache.keys().next().value as number;
      this.lruCache.delete(oldestKey);
    }
  }

  private async readAndCache(chapterIndex: number): Promise<string> {
    const cached = this.getFromCache(chapterIndex);
    if (cached !== null) {
      return cached;
    }
    const entry = this.chapters[chapterIndex];
    const bytes = await this.byteSource.readSlice(entry.startByteOffset, entry.endByteOffset);
    const decoded = normalizeTxtNewlines(this.decoder.decode(bytes, this.detectedCharset.encoding));
    if (!this.closed) {
      this.putInCache(chapterIndex, decoded);
    }
    return decoded;
  }

  private prefetchChapter(chapterIndex: number): void {
    if (this.lruCache.has(chapterIndex) || this.closed) {
      return;
    }
    this.readAndCache(chapterIndex).catch(() => {
      // Prefetch errors are non-fatal; foreground load handles retries.
    });
  }
}
