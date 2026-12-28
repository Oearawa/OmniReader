import {
  BackupBookItem,
  BackupBundlePayload,
  BackupFontFileEntry,
  BackupFontMetadata,
  BackupRestoreSummary,
  BookGroupRecord,
  LocalBackupManifest,
  validateBackupEntryPath,
  mergeBookGroups,
} from './BookshelfAndBackupModels';
import { LocalPersistenceStore } from './LocalPersistenceStore';
import {
  BookBookmarkRecord,
  HighlightNoteRecord,
  PersistedBookRecord,
  PersistedProgressRecord,
  ReaderSettings,
  clampReaderSettings,
  sanitizeReaderSettings,
} from './PersistenceModels';
import {
  ReadingSessionRecord,
  mergeBookmarks,
  mergeHighlightNotes,
  mergeReaderSettings,
  mergeReadingSessions,
} from './ReadingStatsAndSyncMerge';
import { ReplaceRuleEngine, ReplaceRuleRecord } from './ReplaceRuleAndSourceCheckModels';
import { CustomThemeRecord, mergeCustomThemes } from './CustomThemeAndHeatmapModels';

export interface DecodedBackupArchive {
  bundle: BackupBundlePayload;
  fontBytesByPath: Map<string, Uint8Array>;
}

function utf8EncodeBytes(text: string): Uint8Array {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i);
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const low = text.charCodeAt(++i);
      const cp = 0x10000 + (((code - 0xd800) << 10) | (low - 0xdc00));
      bytes.push(
        0xf0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3f),
        0x80 | ((cp >> 6) & 0x3f),
        0x80 | (cp & 0x3f),
      );
    } else {
      bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    }
  }
  return new Uint8Array(bytes);
}

function utf8DecodeBytes(bytes: Uint8Array): string {
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i++];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
    } else if ((b0 & 0xe0) === 0xc0 && i < bytes.length) {
      const b1 = bytes[i++];
      out += String.fromCharCode(((b0 & 0x1f) << 6) | (b1 & 0x3f));
    } else if ((b0 & 0xf0) === 0xe0 && i + 1 < bytes.length) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      out += String.fromCharCode(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f));
    } else if ((b0 & 0xf8) === 0xf0 && i + 2 < bytes.length) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      const b3 = bytes[i++];
      const cp = (((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f)) - 0x10000;
      out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
    }
  }
  return out;
}

function crc32(data: Uint8Array): number {
  let crc = 0xffffffff;
  for (let i = 0; i < data.length; i++) {
    crc ^= data[i];
    for (let j = 0; j < 8; j++) {
      const mask = -(crc & 1);
      crc = (crc >>> 1) ^ (0xedb88320 & mask);
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function writeU16LE(buf: Uint8Array, offset: number, val: number): void {
  buf[offset] = val & 0xff;
  buf[offset + 1] = (val >>> 8) & 0xff;
}

function writeU32LE(buf: Uint8Array, offset: number, val: number): void {
  buf[offset] = val & 0xff;
  buf[offset + 1] = (val >>> 8) & 0xff;
  buf[offset + 2] = (val >>> 16) & 0xff;
  buf[offset + 3] = (val >>> 24) & 0xff;
}

function readU16LE(buf: Uint8Array, offset: number): number {
  return buf[offset] | (buf[offset + 1] << 8);
}

function readU32LE(buf: Uint8Array, offset: number): number {
  return (buf[offset] | (buf[offset + 1] << 8) | (buf[offset + 2] << 16) | (buf[offset + 3] << 24)) >>> 0;
}

interface ZipCdRecord {
  nameBytes: Uint8Array;
  crc: number;
  size: number;
  localOffset: number;
}

/**
 * Pure ArkTS STORE-mode PKZIP packer (compatible with standard ZIP / Android ZipInputStream).
 */
export function packZipEntries(entries: Map<string, Uint8Array>): Uint8Array {
  const localParts: Uint8Array[] = [];
  const cdRecords: ZipCdRecord[] = [];
  let offset = 0;

  entries.forEach((data: Uint8Array, name: string) => {
    if (!validateBackupEntryPath(name)) {
      return;
    }
    const nameBytes = utf8EncodeBytes(name);
    const crc = crc32(data);
    const header = new Uint8Array(30 + nameBytes.length);
    writeU32LE(header, 0, 0x04034b50);
    writeU16LE(header, 4, 20);
    writeU16LE(header, 6, 0x0800); // UTF-8
    writeU16LE(header, 8, 0); // STORE
    writeU16LE(header, 10, 0);
    writeU16LE(header, 12, 0);
    writeU32LE(header, 14, crc);
    writeU32LE(header, 18, data.length);
    writeU32LE(header, 22, data.length);
    writeU16LE(header, 26, nameBytes.length);
    writeU16LE(header, 28, 0);
    header.set(nameBytes, 30);

    cdRecords.push({ nameBytes, crc, size: data.length, localOffset: offset });
    localParts.push(header);
    localParts.push(data);
    offset += header.length + data.length;
  });

  const cdStart = offset;
  let cdSize = 0;
  const cdParts: Uint8Array[] = [];
  for (let i = 0; i < cdRecords.length; i++) {
    const rec = cdRecords[i];
    const cd = new Uint8Array(46 + rec.nameBytes.length);
    writeU32LE(cd, 0, 0x02014b50);
    writeU16LE(cd, 4, 20);
    writeU16LE(cd, 6, 20);
    writeU16LE(cd, 8, 0x0800);
    writeU16LE(cd, 10, 0);
    writeU16LE(cd, 12, 0);
    writeU16LE(cd, 14, 0);
    writeU32LE(cd, 16, rec.crc);
    writeU32LE(cd, 20, rec.size);
    writeU32LE(cd, 24, rec.size);
    writeU16LE(cd, 28, rec.nameBytes.length);
    writeU16LE(cd, 30, 0);
    writeU16LE(cd, 32, 0);
    writeU16LE(cd, 34, 0);
    writeU16LE(cd, 36, 0);
    writeU32LE(cd, 38, 0);
    writeU32LE(cd, 42, rec.localOffset);
    cd.set(rec.nameBytes, 46);
    cdParts.push(cd);
    cdSize += cd.length;
  }

  const eocd = new Uint8Array(22);
  writeU32LE(eocd, 0, 0x06054b50);
  writeU16LE(eocd, 4, 0);
  writeU16LE(eocd, 6, 0);
  writeU16LE(eocd, 8, cdRecords.length);
  writeU16LE(eocd, 10, cdRecords.length);
  writeU32LE(eocd, 12, cdSize);
  writeU32LE(eocd, 16, cdStart);
  writeU16LE(eocd, 20, 0);

  const totalLen = cdStart + cdSize + eocd.length;
  const out = new Uint8Array(totalLen);
  let cursor = 0;
  for (let i = 0; i < localParts.length; i++) {
    out.set(localParts[i], cursor);
    cursor += localParts[i].length;
  }
  for (let i = 0; i < cdParts.length; i++) {
    out.set(cdParts[i], cursor);
    cursor += cdParts[i].length;
  }
  out.set(eocd, cursor);
  return out;
}

/**
 * Validates all entry paths, entry count, and uncompressed sizes inside a PKZIP archive
 * (both Central Directory and Local File Headers, STORE or DEFLATE) BEFORE extracting to disk.
 * Prevents Zip-Slip path traversal and Zip-Bomb decompression OOM/disk exhaustion.
 */
export function validateZipArchiveEntriesBeforeExtract(
  zipBytes: Uint8Array,
  maxEntries: number = 128,
  maxEntryBytes: number = 32 * 1024 * 1024,
  maxTotalBytes: number = 256 * 1024 * 1024,
): void {
  if (zipBytes.length < 22) {
    throw new Error('CORRUPT_ZIP_ARCHIVE');
  }
  // Locate End of Central Directory (EOCD) signature 0x06054b50 from the tail
  const minEocdPos = Math.max(0, zipBytes.length - 65557);
  let eocdPos = -1;
  for (let i = zipBytes.length - 22; i >= minEocdPos; i--) {
    if (readU32LE(zipBytes, i) === 0x06054b50) {
      eocdPos = i;
      break;
    }
  }
  if (eocdPos < 0) {
    throw new Error('CORRUPT_ZIP_EOCD');
  }
  const entryCount = readU16LE(zipBytes, eocdPos + 10);
  const cdSize = readU32LE(zipBytes, eocdPos + 12);
  const cdOffset = readU32LE(zipBytes, eocdPos + 16);
  if (entryCount > maxEntries) {
    throw new Error(`备份条目数量超过上限（${entryCount} > ${maxEntries}）`);
  }
  if (cdOffset + cdSize > eocdPos) {
    throw new Error('CORRUPT_ZIP_CD_BOUNDS');
  }
  let cursor = cdOffset;
  let totalUncompressed = 0;
  let parsedCount = 0;
  while (cursor + 46 <= cdOffset + cdSize && parsedCount < entryCount) {
    if (readU32LE(zipBytes, cursor) !== 0x02014b50) {
      throw new Error('CORRUPT_ZIP_CD_SIGNATURE');
    }
    const uncompSize = readU32LE(zipBytes, cursor + 24);
    const nameLen = readU16LE(zipBytes, cursor + 28);
    const extraLen = readU16LE(zipBytes, cursor + 30);
    const commentLen = readU16LE(zipBytes, cursor + 32);
    const localHeaderOff = readU32LE(zipBytes, cursor + 42);
    const nameStart = cursor + 46;
    const nextCursor = nameStart + nameLen + extraLen + commentLen;
    if (nextCursor > cdOffset + cdSize) {
      throw new Error('CORRUPT_ZIP_CD_ENTRY');
    }
    const name = utf8DecodeBytes(zipBytes.subarray(nameStart, nameStart + nameLen));
    const isDir = name.endsWith('/');
    if (!isDir) {
      if (!validateBackupEntryPath(name)) {
        throw new Error(`非法备份条目路径：${name}`);
      }
      if (uncompSize > maxEntryBytes) {
        throw new Error(`备份单文件体积超限：${name}`);
      }
      totalUncompressed += uncompSize;
      if (totalUncompressed > maxTotalBytes) {
        throw new Error('备份总解压体积超过安全上限');
      }
    } else if (name.includes('..') || name.startsWith('/') || name.includes('\\')) {
      throw new Error(`非法备份目录路径：${name}`);
    }
    // Also cross-check local file header filename to prevent CD/LFH mismatch spoofing
    if (localHeaderOff + 30 <= zipBytes.length && readU32LE(zipBytes, localHeaderOff) === 0x04034b50) {
      const lfhNameLen = readU16LE(zipBytes, localHeaderOff + 26);
      if (localHeaderOff + 30 + lfhNameLen <= zipBytes.length) {
        const lfhName = utf8DecodeBytes(zipBytes.subarray(localHeaderOff + 30, localHeaderOff + 30 + lfhNameLen));
        if (lfhName !== name) {
          throw new Error(`备份 ZIP 条目名称不一致：${lfhName}`);
        }
      }
    }
    cursor = nextCursor;
    parsedCount += 1;
  }
}

/**
 * Pure ArkTS STORE-mode PKZIP reader with strict Zip-Slip path validation.
 */
export function unpackStoreZipEntries(zipBytes: Uint8Array): Map<string, Uint8Array> {
  const out = new Map<string, Uint8Array>();
  let pos = 0;
  while (pos + 30 <= zipBytes.length) {
    const sig = readU32LE(zipBytes, pos);
    if (sig !== 0x04034b50) {
      break;
    }
    const method = readU16LE(zipBytes, pos + 8);
    if (method !== 0) {
      throw new Error(`UNSUPPORTED_COMPRESSION_METHOD:${method}`);
    }
    const compSize = readU32LE(zipBytes, pos + 18);
    const nameLen = readU16LE(zipBytes, pos + 26);
    const extraLen = readU16LE(zipBytes, pos + 28);
    const nameStart = pos + 30;
    const dataStart = nameStart + nameLen + extraLen;
    const dataEnd = dataStart + compSize;
    if (dataEnd > zipBytes.length) {
      throw new Error('CORRUPT_ZIP_ENTRY');
    }
    const name = utf8DecodeBytes(zipBytes.subarray(nameStart, nameStart + nameLen));
    if (!validateBackupEntryPath(name)) {
      throw new Error(`非法备份条目路径：${name}`);
    }
    out.set(name, zipBytes.slice(dataStart, dataEnd));
    pos = dataEnd;
  }
  return out;
}

export async function buildBackupBundle(
  store: LocalPersistenceStore,
  partialHashesByBookId: Record<string, string> = {},
  customFonts: BackupFontMetadata[] = [],
  nowMs: number = Date.now(),
  platform: string = 'HARMONYOS',
): Promise<BackupBundlePayload> {
  const books = await store.books.getAllBooks();
  const memberships = await store.bookGroups.listAllBookGroupMemberships();
  const groups = await store.bookGroups.listAllGroups();
  const allBookmarks: BookBookmarkRecord[] = [];
  const allHighlights: HighlightNoteRecord[] = [];
  for (let i = 0; i < books.length; i++) {
    const b = books[i];
    const bms = await store.bookmarks.listAllByBookId(b.bookId);
    const hls = await store.highlightNotes.listAllByBookId(b.bookId);
    for (let j = 0; j < bms.length; j++) allBookmarks.push(bms[j]);
    for (let j = 0; j < hls.length; j++) allHighlights.push(hls[j]);
  }
  const sessions = await store.readingStats.listAllSessions();
  const progressRecords = await store.progress.getAllProgress();
  const settings = sanitizeReaderSettings(await store.settings.loadSettings());
  const replaceRules = await store.replaceRules.listAll();
  const customThemes = await store.customThemes.listAll();

  const backupBooks: BackupBookItem[] = [];
  for (let i = 0; i < books.length; i++) {
    const b = books[i];
    backupBooks.push({
      bookId: b.bookId,
      sourceType: b.sourceType,
      format: b.format,
      title: b.title,
      author: b.author,
      localPath: b.localPath,
      isManagedCopy: b.isManagedCopy,
      sourceUrl: b.sourceUrl,
      bookUrl: b.bookUrl,
      coverPath: b.coverPath,
      totalChapters: b.totalChapters,
      addedAt: b.addedAt,
      lastOpenedAt: b.lastOpenedAt,
      progressRatio: b.progressRatio,
      partialHash: partialHashesByBookId[b.bookId] ?? '',
      groupIds: memberships[b.bookId] ?? [],
      inBookshelf: b.inBookshelf !== false,
      isPinned: b.isPinned === true,
      chapterRegexOverride: b.chapterRegexOverride ?? null,
    });
  }
  const fontFiles: BackupFontFileEntry[] = [];
  for (let i = 0; i < customFonts.length; i++) {
    const f = customFonts[i];
    fontFiles.push({
      fontId: f.fontId,
      archivePath: f.archivePath,
      format: f.format,
    });
  }
  const manifest: LocalBackupManifest = {
    schemaVersion: 1,
    appFormat: 'omni-reader-backup/v1',
    exportedAt: nowMs,
    platform,
    counts: {
      books: backupBooks.length,
      groups: groups.filter((g: BookGroupRecord) => !g.deleted).length,
      bookmarks: allBookmarks.filter((bm: BookBookmarkRecord) => !bm.deleted).length,
      highlights: allHighlights.filter((hl: HighlightNoteRecord) => !hl.deleted).length,
      sessions: sessions.length,
      fonts: customFonts.length,
    },
    fontFiles,
  };
  return {
    manifest,
    books: backupBooks,
    groups,
    bookmarks: allBookmarks,
    highlights: allHighlights,
    sessions,
    readerSettings: settings,
    customFonts,
    replaceRules,
    customThemes,
    progress: progressRecords,
  };
}

export function encodeBackupEntries(
  bundle: BackupBundlePayload,
  fontBytesByPath: Map<string, Uint8Array> = new Map<string, Uint8Array>(),
): Map<string, Uint8Array> {
  const out = new Map<string, Uint8Array>();
  out.set('manifest.json', utf8EncodeBytes(JSON.stringify(bundle.manifest)));
  out.set('books.json', utf8EncodeBytes(JSON.stringify(bundle.books)));
  out.set('groups.json', utf8EncodeBytes(JSON.stringify(bundle.groups)));
  out.set('bookmarks.json', utf8EncodeBytes(JSON.stringify(bundle.bookmarks)));
  out.set('highlight_notes.json', utf8EncodeBytes(JSON.stringify(bundle.highlights)));
  out.set('reading_sessions.json', utf8EncodeBytes(JSON.stringify(bundle.sessions)));
  if (bundle.readerSettings !== null) {
    out.set('reader_settings.json', utf8EncodeBytes(JSON.stringify(bundle.readerSettings)));
  }
  out.set('custom_fonts.json', utf8EncodeBytes(JSON.stringify(bundle.customFonts)));
  if (bundle.replaceRules !== undefined && bundle.replaceRules.length > 0) {
    out.set('replace_rules.json', utf8EncodeBytes(JSON.stringify(bundle.replaceRules)));
  }
  if (bundle.customThemes !== undefined && bundle.customThemes.length > 0) {
    out.set('custom_themes.json', utf8EncodeBytes(JSON.stringify(bundle.customThemes)));
  }
  if (bundle.progress !== undefined && bundle.progress.length > 0) {
    out.set('progress.json', utf8EncodeBytes(JSON.stringify(bundle.progress)));
  }
  fontBytesByPath.forEach((bytes: Uint8Array, path: string) => {
    if (validateBackupEntryPath(path)) {
      out.set(path, bytes);
    }
  });
  return out;
}

export function decodeAndValidateBackupEntries(entries: Map<string, Uint8Array>): DecodedBackupArchive {
  entries.forEach((_val: Uint8Array, path: string) => {
    if (!validateBackupEntryPath(path)) {
      throw new Error(`非法备份条目路径：${path}`);
    }
  });
  const manifestBytes = entries.get('manifest.json');
  if (manifestBytes === undefined) {
    throw new Error('备份文件缺少 manifest.json');
  }
  const manifest = JSON.parse(utf8DecodeBytes(manifestBytes)) as LocalBackupManifest;
  if (manifest.appFormat !== 'omni-reader-backup/v1' || manifest.schemaVersion !== 1) {
    throw new Error(`不支持的备份格式：${manifest.appFormat}`);
  }
  const booksBytes = entries.get('books.json');
  const books = booksBytes !== undefined ? (JSON.parse(utf8DecodeBytes(booksBytes)) as BackupBookItem[]) : [];
  const groupsBytes = entries.get('groups.json');
  const groups = groupsBytes !== undefined ? (JSON.parse(utf8DecodeBytes(groupsBytes)) as BookGroupRecord[]) : [];
  const bmBytes = entries.get('bookmarks.json');
  const bookmarks = bmBytes !== undefined ? (JSON.parse(utf8DecodeBytes(bmBytes)) as BookBookmarkRecord[]) : [];
  const hlBytes = entries.get('highlight_notes.json');
  const highlights = hlBytes !== undefined ? (JSON.parse(utf8DecodeBytes(hlBytes)) as HighlightNoteRecord[]) : [];
  const sessBytes = entries.get('reading_sessions.json');
  const sessions = sessBytes !== undefined ? (JSON.parse(utf8DecodeBytes(sessBytes)) as ReadingSessionRecord[]) : [];
  const settingsBytes = entries.get('reader_settings.json');
  const settings = settingsBytes !== undefined
    ? sanitizeReaderSettings(JSON.parse(utf8DecodeBytes(settingsBytes)) as ReaderSettings)
    : null;
  const fontsBytes = entries.get('custom_fonts.json');
  const customFonts = fontsBytes !== undefined ? (JSON.parse(utf8DecodeBytes(fontsBytes)) as BackupFontMetadata[]) : [];
  const rulesBytes = entries.get('replace_rules.json');
  const replaceRules = rulesBytes !== undefined ? (JSON.parse(utf8DecodeBytes(rulesBytes)) as ReplaceRuleRecord[]) : [];
  const themesBytes = entries.get('custom_themes.json');
  const customThemes = themesBytes !== undefined ? (JSON.parse(utf8DecodeBytes(themesBytes)) as CustomThemeRecord[]) : [];
  const progressBytes = entries.get('progress.json');
  const progress = progressBytes !== undefined
    ? (JSON.parse(utf8DecodeBytes(progressBytes)) as PersistedProgressRecord[])
    : [];

  const fontBytesByPath = new Map<string, Uint8Array>();
  entries.forEach((bytes: Uint8Array, path: string) => {
    if (path.startsWith('fonts/')) {
      fontBytesByPath.set(path, bytes);
    }
  });

  return {
    bundle: {
      manifest,
      books,
      groups,
      bookmarks,
      highlights,
      sessions,
      readerSettings: settings,
      customFonts,
      replaceRules,
      customThemes,
      progress,
    },
    fontBytesByPath,
  };
}

export async function restoreBackupIntoStore(
  store: LocalPersistenceStore,
  decoded: DecodedBackupArchive,
  localPartialHashesByBookId: Record<string, string> = {},
  isLocalFileValid: (localPath: string | null) => boolean = (p: string | null) => p !== null && p.length > 0,
  onRestoreFont: (meta: BackupFontMetadata, bytes: Uint8Array) => Promise<boolean> = async () => false,
): Promise<BackupRestoreSummary> {
  const bundle = decoded.bundle;
  const localGroups = await store.bookGroups.listAllGroups();
  const mergedGroups = mergeBookGroups(localGroups, bundle.groups);
  for (let i = 0; i < mergedGroups.length; i++) {
    await store.bookGroups.upsertGroup(mergedGroups[i]);
  }

  const localBooks = await store.books.getAllBooks();
  const byHash = new Map<string, PersistedBookRecord>();
  const byId = new Map<string, PersistedBookRecord>();
  for (let i = 0; i < localBooks.length; i++) {
    const lb = localBooks[i];
    byId.set(lb.bookId, lb);
    const fp = localPartialHashesByBookId[lb.bookId];
    if (fp !== undefined && fp.length > 0) {
      byHash.set(fp, lb);
    }
  }

  const backupBookIdToLocalId = new Map<string, string>();
  let matchedBooks = 0;
  let addedBooks = 0;
  for (let i = 0; i < bundle.books.length; i++) {
    const rb = bundle.books[i];
    const matched = (rb.partialHash.length > 0 ? byHash.get(rb.partialHash) : undefined) ?? byId.get(rb.bookId);
    if (matched !== undefined) {
      matchedBooks += 1;
      backupBookIdToLocalId.set(rb.bookId, matched.bookId);
      const useRemoteProgress = rb.lastOpenedAt > matched.lastOpenedAt ||
        (rb.lastOpenedAt === matched.lastOpenedAt && rb.progressRatio > matched.progressRatio);
      const preservedLocalPath = isLocalFileValid(matched.localPath) ? matched.localPath : rb.localPath;
      await store.books.upsertBook({
        bookId: matched.bookId,
        sourceType: matched.sourceType,
        format: matched.format,
        title: matched.title,
        author: matched.author,
        localPath: preservedLocalPath,
        isManagedCopy: matched.isManagedCopy,
        sourceUrl: matched.sourceUrl,
        bookUrl: matched.bookUrl,
        coverPath: matched.coverPath,
        totalChapters: Math.max(matched.totalChapters, rb.totalChapters),
        addedAt: matched.addedAt,
        lastOpenedAt: Math.max(matched.lastOpenedAt, rb.lastOpenedAt),
        progressRatio: useRemoteProgress ? rb.progressRatio : matched.progressRatio,
        inBookshelf: (matched.inBookshelf !== false) || (rb.inBookshelf !== false),
        isPinned: (matched.isPinned === true) || (rb.isPinned === true),
        chapterRegexOverride: rb.chapterRegexOverride ?? matched.chapterRegexOverride ?? null,
      });
      if (rb.groupIds.length > 0) {
        const existingGroups = await store.bookGroups.listBookGroupIds(matched.bookId);
        const mergedGids = Array.from(new Set<string>([...existingGroups, ...rb.groupIds]));
        await store.bookGroups.setBookGroups(matched.bookId, mergedGids);
      }
    } else {
      addedBooks += 1;
      backupBookIdToLocalId.set(rb.bookId, rb.bookId);
      await store.books.upsertBook({
        bookId: rb.bookId,
        sourceType: rb.sourceType,
        format: rb.format,
        title: rb.title,
        author: rb.author,
        localPath: rb.localPath,
        isManagedCopy: rb.isManagedCopy,
        sourceUrl: rb.sourceUrl,
        bookUrl: rb.bookUrl,
        coverPath: rb.coverPath,
        totalChapters: rb.totalChapters,
        addedAt: rb.addedAt,
        lastOpenedAt: rb.lastOpenedAt,
        progressRatio: rb.progressRatio,
        inBookshelf: rb.inBookshelf !== false,
        isPinned: rb.isPinned === true,
        chapterRegexOverride: rb.chapterRegexOverride ?? null,
      });
      if (rb.groupIds.length > 0) {
        await store.bookGroups.setBookGroups(rb.bookId, rb.groupIds);
      }
    }
  }

  // Restore exact reading progress locators (LWW by updatedAt, backward compatible)
  const backupProgress = bundle.progress ?? [];
  if (backupProgress.length > 0) {
    const localProgs = await store.progress.getAllProgress();
    const localProgMap = new Map<string, PersistedProgressRecord>();
    for (let i = 0; i < localProgs.length; i++) {
      localProgMap.set(localProgs[i].bookId, localProgs[i]);
    }
    for (let i = 0; i < backupProgress.length; i++) {
      const rp = backupProgress[i];
      const targetBookId = backupBookIdToLocalId.get(rp.bookId) ?? rp.bookId;
      const existingProg = localProgMap.get(targetBookId);
      if (existingProg === undefined || rp.updatedAt > existingProg.updatedAt) {
        await store.progress.upsertProgress({
          bookId: targetBookId,
          locatorJson: rp.locatorJson,
          updatedAt: rp.updatedAt,
          deviceId: rp.deviceId,
          pendingSync: false,
        });
      }
    }
  }

  let mergedAnnCount = 0;
  const bmByBook = new Map<string, BookBookmarkRecord[]>();
  for (let i = 0; i < bundle.bookmarks.length; i++) {
    const bm = bundle.bookmarks[i];
    const targetId = backupBookIdToLocalId.get(bm.bookId) ?? bm.bookId;
    const arr = bmByBook.get(targetId) ?? [];
    arr.push(bm);
    bmByBook.set(targetId, arr);
  }
  const bmEntries = Array.from(bmByBook.entries());
  for (let i = 0; i < bmEntries.length; i++) {
    const targetBookId = bmEntries[i][0];
    const remoteBms = bmEntries[i][1];
    const localBms = await store.bookmarks.listAllByBookId(targetBookId);
    const merged = mergeBookmarks(localBms, remoteBms);
    for (let j = 0; j < merged.length; j++) {
      const m = merged[j];
      await store.bookmarks.upsert({
        id: m.id,
        bookId: targetBookId,
        bookFingerprint: m.bookFingerprint,
        chapterIndex: m.chapterIndex,
        chapterTitle: m.chapterTitle,
        charOffset: m.charOffset,
        cfi: m.cfi ?? null,
        excerpt: m.excerpt,
        createdAt: m.createdAt,
        updatedAt: m.updatedAt,
        deleted: m.deleted === true,
      });
      if (!m.deleted) mergedAnnCount += 1;
    }
  }

  const hlByBook = new Map<string, HighlightNoteRecord[]>();
  for (let i = 0; i < bundle.highlights.length; i++) {
    const hl = bundle.highlights[i];
    const targetId = backupBookIdToLocalId.get(hl.bookId) ?? hl.bookId;
    const arr = hlByBook.get(targetId) ?? [];
    arr.push(hl);
    hlByBook.set(targetId, arr);
  }
  const hlEntries = Array.from(hlByBook.entries());
  for (let i = 0; i < hlEntries.length; i++) {
    const targetBookId = hlEntries[i][0];
    const remoteHls = hlEntries[i][1];
    const localHls = await store.highlightNotes.listAllByBookId(targetBookId);
    const merged = mergeHighlightNotes(localHls, remoteHls);
    for (let j = 0; j < merged.length; j++) {
      const m = merged[j];
      await store.highlightNotes.upsert({
        id: m.id,
        bookId: targetBookId,
        bookFingerprint: m.bookFingerprint,
        chapterIndex: m.chapterIndex,
        chapterTitle: m.chapterTitle,
        startCharOffset: m.startCharOffset,
        endCharOffset: m.endCharOffset,
        cfiRange: m.cfiRange ?? null,
        quoteText: m.quoteText,
        noteText: m.noteText,
        color: m.color,
        createdAt: m.createdAt,
        updatedAt: m.updatedAt,
        deleted: m.deleted === true,
      });
      if (!m.deleted) mergedAnnCount += 1;
    }
  }

  const localSessions = await store.readingStats.listAllSessions();
  let localSec = 0;
  for (let i = 0; i < localSessions.length; i++) {
    localSec += Math.max(0, localSessions[i].durationSec);
  }
  const mergedSessions = mergeReadingSessions(localSessions, bundle.sessions);
  let mergedSec = 0;
  for (let i = 0; i < mergedSessions.length; i++) {
    await store.readingStats.upsertSession(mergedSessions[i]);
    mergedSec += Math.max(0, mergedSessions[i].durationSec);
  }
  const addedDurationSec = Math.max(0, mergedSec - localSec);

  if (bundle.readerSettings !== null) {
    const localSettings = sanitizeReaderSettings(await store.settings.loadSettings());
    const mergedSettings = mergeReaderSettings(localSettings, bundle.readerSettings);
    await store.settings.saveSettings(mergedSettings);
  }

  let restoredFonts = 0;
  for (let i = 0; i < bundle.customFonts.length; i++) {
    const meta = bundle.customFonts[i];
    const bytes = decoded.fontBytesByPath.get(meta.archivePath);
    if (bytes !== undefined) {
      const ok = await onRestoreFont(meta, bytes);
      if (ok) restoredFonts += 1;
    }
  }

  if (bundle.replaceRules !== undefined && bundle.replaceRules.length > 0) {
    const localRules = await store.replaceRules.listAll();
    const mergedRules = ReplaceRuleEngine.mergeReplaceRules(localRules, bundle.replaceRules);
    await store.replaceRules.upsertAll(mergedRules);
  }

  if (bundle.customThemes !== undefined && bundle.customThemes.length > 0) {
    const localThemes = await store.customThemes.listAll();
    const mergedThemes = mergeCustomThemes(localThemes, bundle.customThemes);
    await store.customThemes.upsertAll(mergedThemes);
  }

  return {
    matchedBooks,
    addedBooks,
    mergedGroups: mergedGroups.filter((g: BookGroupRecord) => !g.deleted).length,
    mergedAnnotations: mergedAnnCount,
    addedDurationSec,
    restoredFonts,
  };
}
