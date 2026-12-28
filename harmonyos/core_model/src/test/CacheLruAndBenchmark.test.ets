import { describe, it, expect } from '@ohos/hypium';
import {
  CacheEntry,
  DiskCacheLruManager,
  InMemoryCacheFileSystem,
  computePartialHash,
} from '../../Index';
import { CACHE_LRU_VECTORS_JSON } from './SharedVectorsData.generated';

interface TouchAction {
  key: string;
  timestamp: number;
}

interface LruEvictionCase {
  id: string;
  maxBytes: number;
  maxEntries: number;
  entries: CacheEntry[];
  touches: TouchAction[];
  pinnedKeys: string[];
  expectedEvictedKeys: string[];
  expectedRemainingKeys: string[];
}

interface CacheLruVectorsFile {
  evictionCases: LruEvictionCase[];
}

export default function cacheLruAndBenchmarkTest(): void {
  describe('CacheLruAndBenchmarkTest', () => {
    it('diskCacheLru_matchesAllSharedTestVectors', 0, () => {
      const parsed = JSON.parse(CACHE_LRU_VECTORS_JSON) as CacheLruVectorsFile;
      expect(parsed.evictionCases.length >= 6).assertTrue();

      for (let i = 0; i < parsed.evictionCases.length; i++) {
        const c = parsed.evictionCases[i];
        const fs = new InMemoryCacheFileSystem();
        const mgr = new DiskCacheLruManager(c.maxBytes, c.maxEntries, fs);

        for (let e = 0; e < c.entries.length; e++) {
          mgr.recordEntry(c.entries[e].key, c.entries[e].sizeBytes, c.entries[e].lastAccessedAt);
        }
        for (let t = 0; t < c.touches.length; t++) {
          mgr.touch(c.touches[t].key, c.touches[t].timestamp);
        }
        for (let p = 0; p < c.pinnedKeys.length; p++) {
          mgr.pin(c.pinnedKeys[p]);
        }

        const evicted = mgr.evictIfNeeded();
        expect(JSON.stringify(evicted)).assertEqual(JSON.stringify(c.expectedEvictedKeys));
        const rem = mgr.remainingKeys().slice().sort();
        const expRem = c.expectedRemainingKeys.slice().sort();
        expect(JSON.stringify(rem)).assertEqual(JSON.stringify(expRem));
        expect(JSON.stringify(fs.deletedKeys)).assertEqual(JSON.stringify(c.expectedEvictedKeys));
      }
    });

    it('diskCacheLru_clearAllSkipsPinnedEntries', 0, () => {
      const fs = new InMemoryCacheFileSystem();
      const mgr = new DiskCacheLruManager(10000, 10, fs);
      mgr.recordEntry('reading_book', 500, 100);
      mgr.recordEntry('cached_1', 500, 200);
      mgr.recordEntry('cached_2', 500, 300);
      mgr.pin('reading_book');

      const cleared = mgr.clearAll(true);
      expect(JSON.stringify(cleared)).assertEqual(JSON.stringify(['cached_1', 'cached_2']));
      expect(JSON.stringify(mgr.remainingKeys())).assertEqual(JSON.stringify(['reading_book']));
      expect(mgr.totalBytes()).assertEqual(500);
    });

    it('benchmark_largeBufferPartialHash_isDeterministicAndFast', 0, () => {
      const size = 2 * 1024 * 1024; // 2 MiB buffer
      const buf = new Uint8Array(size);
      for (let i = 0; i < size; i += 4096) {
        buf[i] = (i * 17) & 0xff;
      }
      const start = Date.now();
      const h1 = computePartialHash(buf);
      const h2 = computePartialHash(buf);
      const elapsedMs = Date.now() - start;

      expect(h1.length).assertEqual(64);
      expect(h1).assertEqual(h2);
      expect(elapsedMs < 3000).assertTrue();
    });
  });
}
