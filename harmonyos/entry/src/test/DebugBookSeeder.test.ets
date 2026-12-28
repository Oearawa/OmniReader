import { describe, it, expect } from '@ohos/hypium';
import { Book } from 'core_model';
import { EpubPackage } from 'engine_reader';
import {
  DEBUG_BOOKS_SEEDED_FILES_MARKER,
  DEBUG_BOOKS_SEEDED_MARKER,
  DEBUG_BOOKS_SUBDIR,
  DebugBookSeedDeps,
  DebugTxtMeta,
  seedDebugBookIfNeeded,
} from '../main/ets/persistence/DebugBookSeeder';

class FakeDebugSeedDeps implements DebugBookSeedDeps {
  readonly books: Book[] = [];
  readonly files: Map<string, string> = new Map<string, string>();
  private readonly rawAssets: Map<string, Uint8Array>;

  constructor(rawAssets: Map<string, Uint8Array>) {
    this.rawAssets = rawAssets;
  }

  markerExists(p: string): boolean {
    return this.files.has(p);
  }

  readTextFile(filePath: string): string | null {
    const val = this.files.get(filePath);
    return val !== undefined ? val : null;
  }

  writeMarker(p: string, content: string): void {
    this.files.set(p, content);
  }

  async listRawBookFiles(): Promise<string[]> {
    return Array.from(this.rawAssets.keys());
  }

  async readRawBookBytes(rawPath: string): Promise<Uint8Array | null> {
    const prefix = `${DEBUG_BOOKS_SUBDIR}/`;
    const key = rawPath.startsWith(prefix) ? rawPath.substring(prefix.length) : rawPath;
    const bytes = this.rawAssets.get(key);
    return bytes !== undefined ? bytes : null;
  }

  ensureDir(_dirPath: string): void {}

  writeFileBytes(_filePath: string, _bytes: Uint8Array): void {}

  deleteFileIfExists(_filePath: string): void {}

  computeHash(bytes: Uint8Array): string {
    let sum = 0;
    for (let i = 0; i < bytes.length; i++) {
      sum = (sum * 31 + bytes[i]) % 1000000;
    }
    return `hash_${bytes.length}_${sum}`;
  }

  async listExistingBooks(): Promise<Book[]> {
    return this.books;
  }

  async upsertBook(b: Book, _isManagedCopy: boolean): Promise<void> {
    this.books.push(b);
  }

  async probeEpub(_filePath: string): Promise<EpubPackage | null> {
    return null;
  }

  async probeTxt(_filePath: string, _bytes: Uint8Array): Promise<DebugTxtMeta> {
    return {
      charset: 'UTF-8',
      totalChapters: 8,
      firstChapterTitle: '第1章 启动',
    };
  }

  async extractCover(_bookId: string, _filePath: string): Promise<string | undefined> {
    return '/files/covers/dragon.jpg';
  }

  nowMs(): number {
    return 2000;
  }
}

export default function debugBookSeederTest(): void {
  describe('DebugBookSeederTest', () => {
    it('missingRawFile_skipsSilently', 0, async () => {
      const deps = new FakeDebugSeedDeps(new Map<string, Uint8Array>());
      const res = await seedDebugBookIfNeeded('/files', deps);
      expect(res.status).assertEqual('NO_ASSETS');
      expect(deps.books.length).assertEqual(0);
      expect(deps.files.size).assertEqual(0);
    });

    it('seedsEpubAndTxt_andDeletedBookDoesNotReseed', 0, async () => {
      const assets = new Map<string, Uint8Array>();
      assets.set('dragon_raja.epub', new Uint8Array([80, 75, 3, 4]));
      assets.set('omni_debug_log.txt', new Uint8Array([65, 66, 67, 68]));
      const deps = new FakeDebugSeedDeps(assets);

      const first = await seedDebugBookIfNeeded('/files', deps);
      expect(first.status).assertEqual('SEEDED');
      expect(deps.books.length).assertEqual(2);
      expect(deps.books.some((b) => b.format === 'EPUB')).assertTrue();
      expect(deps.books.some((b) => b.format === 'TXT' && b.title === 'omni_debug_log')).assertTrue();

      const second = await seedDebugBookIfNeeded('/files', deps);
      expect(second.status).assertEqual('ALREADY_SEEDED');
      expect(deps.books.length).assertEqual(2);

      // User deletes TXT book -> third launch does NOT resurrect it
      deps.books.splice(deps.books.findIndex((b) => b.format === 'TXT'), 1);
      const third = await seedDebugBookIfNeeded('/files', deps);
      expect(third.status).assertEqual('ALREADY_SEEDED');
      expect(deps.books.length).assertEqual(1);
    });

    it('upgradeFromLegacyMarker_seedsOnlyNewTxtFile', 0, async () => {
      const assets = new Map<string, Uint8Array>();
      assets.set('dragon_raja.epub', new Uint8Array([80, 75, 3, 4]));
      assets.set('omni_debug_log.txt', new Uint8Array([65, 66, 67, 68]));
      const deps = new FakeDebugSeedDeps(assets);
      deps.files.set(`/files/${DEBUG_BOOKS_SUBDIR}/${DEBUG_BOOKS_SEEDED_MARKER}`, 'seeded=1000\n');

      const upgraded = await seedDebugBookIfNeeded('/files', deps);
      expect(upgraded.status).assertEqual('SEEDED');
      expect(upgraded.seededBooks.length).assertEqual(1);
      expect(upgraded.seededBooks[0].format).assertEqual('TXT');
      expect(deps.files.has(`/files/${DEBUG_BOOKS_SUBDIR}/${DEBUG_BOOKS_SEEDED_FILES_MARKER}`)).assertTrue();
    });
  });
}
