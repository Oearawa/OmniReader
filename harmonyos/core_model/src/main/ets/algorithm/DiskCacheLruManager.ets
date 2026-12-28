export interface CachePolicy {
  schemaVersion: number;
  epubExtractMaxBytes: number;
  epubExtractMaxEntries: number;
  chapterCacheMaxBytes: number;
  chapterCacheMaxEntries: number;
}

export function createDefaultCachePolicy(): CachePolicy {
  return {
    schemaVersion: 1,
    epubExtractMaxBytes: 256 * 1024 * 1024,
    epubExtractMaxEntries: 20,
    chapterCacheMaxBytes: 128 * 1024 * 1024,
    chapterCacheMaxEntries: 5000,
  };
}

export interface CacheEntry {
  key: string;
  sizeBytes: number;
  lastAccessedAt: number;
}

export interface CacheFileSystemAdapter {
  deleteEntry(key: string): boolean;
}

export class InMemoryCacheFileSystem implements CacheFileSystemAdapter {
  deletedKeys: string[] = [];

  deleteEntry(key: string): boolean {
    this.deletedKeys.push(key);
    return true;
  }
}

/**
 * Pure ArkTS deterministic LRU cache quota manager aligned with
 * `shared/test-vectors/cache_lru.vectors.json`.
 */
export class DiskCacheLruManager {
  private readonly maxBytes: number;
  private readonly maxEntries: number;
  private readonly fs: CacheFileSystemAdapter;
  private readonly entries: Map<string, CacheEntry> = new Map<string, CacheEntry>();
  private readonly pinnedKeys: Set<string> = new Set<string>();

  constructor(
    maxBytes: number,
    maxEntries: number,
    fs: CacheFileSystemAdapter = new InMemoryCacheFileSystem(),
  ) {
    this.maxBytes = maxBytes;
    this.maxEntries = maxEntries;
    this.fs = fs;
  }

  recordEntry(key: string, sizeBytes: number, lastAccessedAt: number = Date.now()): void {
    this.entries.set(key, {
      key,
      sizeBytes: Math.max(0, sizeBytes),
      lastAccessedAt,
    });
  }

  touch(key: string, timestamp: number = Date.now()): void {
    const existing = this.entries.get(key);
    if (existing !== undefined) {
      this.entries.set(key, {
        key: existing.key,
        sizeBytes: existing.sizeBytes,
        lastAccessedAt: timestamp,
      });
    }
  }

  pin(key: string): void {
    this.pinnedKeys.add(key);
  }

  unpin(key: string): void {
    this.pinnedKeys.delete(key);
  }

  isPinned(key: string): boolean {
    return this.pinnedKeys.has(key);
  }

  totalBytes(): number {
    let sum = 0;
    this.entries.forEach((e: CacheEntry) => {
      sum += e.sizeBytes;
    });
    return sum;
  }

  entryCount(): number {
    return this.entries.size;
  }

  remainingKeys(): string[] {
    const keys: string[] = [];
    this.entries.forEach((_v: CacheEntry, k: string) => {
      keys.push(k);
    });
    return keys;
  }

  evictIfNeeded(): string[] {
    let total = this.totalBytes();
    let count = this.entries.size;
    if (total <= this.maxBytes && count <= this.maxEntries) {
      return [];
    }

    const candidates: CacheEntry[] = [];
    this.entries.forEach((e: CacheEntry) => {
      if (!this.pinnedKeys.has(e.key)) {
        candidates.push(e);
      }
    });
    candidates.sort((a: CacheEntry, b: CacheEntry): number => {
      if (a.lastAccessedAt !== b.lastAccessedAt) {
        return a.lastAccessedAt - b.lastAccessedAt;
      }
      return a.key.localeCompare(b.key);
    });

    const evicted: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      if (total <= this.maxBytes && count <= this.maxEntries) {
        break;
      }
      const cand = candidates[i];
      this.fs.deleteEntry(cand.key);
      this.entries.delete(cand.key);
      evicted.push(cand.key);
      total -= cand.sizeBytes;
      count -= 1;
    }
    return evicted;
  }

  clearAll(skipPinned: boolean = true): string[] {
    const toRemove: string[] = [];
    this.entries.forEach((_e: CacheEntry, k: string) => {
      if (!skipPinned || !this.pinnedKeys.has(k)) {
        toRemove.push(k);
      }
    });
    const evicted: string[] = [];
    for (let i = 0; i < toRemove.length; i++) {
      const k = toRemove[i];
      this.fs.deleteEntry(k);
      this.entries.delete(k);
      evicted.push(k);
    }
    return evicted;
  }
}
