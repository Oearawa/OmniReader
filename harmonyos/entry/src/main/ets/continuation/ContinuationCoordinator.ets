import { AbilityConstant } from '@kit.AbilityKit';
import {
  Book,
  BookFormat,
  BookOriginType,
  Locator,
  decodeLocator,
  encodeLocator,
  utf8Encode,
} from 'core_model';

export const CONTINUATION_SCHEMA_VERSION: number = 1;
export const CONTINUATION_MAX_PAYLOAD_BYTES: number = 32 * 1024;
export const CONTINUATION_WANT_KEY: string = 'omni_continuation_payload';
export const CONTINUATION_ACTIVE_SNAPSHOT_KEY: string = 'omni_active_reading_snapshot';
export const CONTINUATION_PENDING_PAYLOAD_KEY: string = 'omni_pending_continuation_payload';

export interface ActiveReadingSnapshot {
  book: Book;
  locator: Locator;
}

export interface ContinuationPayload {
  schemaVersion: number;
  bookId: string;
  format: BookFormat;
  sourceType: BookOriginType;
  title: string;
  author: string;
  sourceUrl: string | null;
  bookUrl: string | null;
  locatorJson: string;
  timestamp: number;
}

export type ContinuationDecision = 'AGREE' | 'REJECT';

export interface ContinuationPackResult {
  decision: ContinuationDecision;
  payloadJson: string | null;
  byteLength: number;
  trimmed: boolean;
  reason: string;
}

export type ContinuationRestoreStatus =
  | 'RESTORED_LOCAL'
  | 'RESTORED_WEB'
  | 'MISSING_LOCAL_FILE'
  | 'INVALID_PAYLOAD';

export interface ContinuationRestoreResult {
  status: ContinuationRestoreStatus;
  book: Book | null;
  locator: Locator | null;
  message: string;
}

function isValidBookFormat(fmt: string): boolean {
  return fmt === 'TXT' || fmt === 'EPUB' || fmt === 'PDF' || fmt === 'WEB';
}

function isValidSourceType(st: string): boolean {
  return st === 'LOCAL';
}

/**
 * Pure ArkTS cross-device continuation coordinator.
 * Packs active reading state (TXT/EPUB/PDF/WEB) into a versioned <= 32 KiB payload
 * and restores it safely on the target device without crashing on missing local files.
 */
export class ContinuationCoordinator {
  private readonly maxPayloadBytes: number;

  constructor(maxPayloadBytes: number = CONTINUATION_MAX_PAYLOAD_BYTES) {
    this.maxPayloadBytes = maxPayloadBytes;
  }

  packForContinue(
    snapshot: ActiveReadingSnapshot | null,
    nowMs: number = Date.now(),
  ): ContinuationPackResult {
    if (snapshot === null) {
      return {
        decision: 'REJECT',
        payloadJson: null,
        byteLength: 0,
        trimmed: false,
        reason: 'No active reading session',
      };
    }

    const payload: ContinuationPayload = {
      schemaVersion: CONTINUATION_SCHEMA_VERSION,
      bookId: snapshot.book.bookId,
      format: snapshot.book.format,
      sourceType: snapshot.book.sourceType,
      title: snapshot.book.title,
      author: snapshot.book.author,
      sourceUrl: null,
      bookUrl: snapshot.book.bookUrl ?? null,
      locatorJson: encodeLocator(snapshot.locator),
      timestamp: nowMs,
    };

    let json = JSON.stringify(payload);
    let byteLen = utf8Encode(json).length;
    if (byteLen <= this.maxPayloadBytes) {
      return {
        decision: 'AGREE',
        payloadJson: json,
        byteLength: byteLen,
        trimmed: false,
        reason: 'OK',
      };
    }

    // Payload exceeded budget: trim non-critical metadata & anchor snippet length
    const trimmedLocator: Locator = {
      format: snapshot.locator.format,
      progressRatio: snapshot.locator.progressRatio,
      chapterIndex: snapshot.locator.chapterIndex ?? null,
      chapterTitle: snapshot.locator.chapterTitle
        ? snapshot.locator.chapterTitle.substring(0, 64)
        : null,
      charOffset: snapshot.locator.charOffset ?? null,
      anchorText: snapshot.locator.anchorText
        ? snapshot.locator.anchorText.substring(0, 64)
        : null,
      epubCfi: snapshot.locator.epubCfi ?? null,
      pageIndex: snapshot.locator.pageIndex ?? null,
      scrollYRatio: snapshot.locator.scrollYRatio ?? null,
    };
    const trimmedPayload: ContinuationPayload = {
      schemaVersion: CONTINUATION_SCHEMA_VERSION,
      bookId: snapshot.book.bookId,
      format: snapshot.book.format,
      sourceType: snapshot.book.sourceType,
      title: snapshot.book.title.substring(0, 96),
      author: snapshot.book.author.substring(0, 64),
      sourceUrl: null,
      bookUrl: snapshot.book.bookUrl ?? null,
      locatorJson: encodeLocator(trimmedLocator),
      timestamp: nowMs,
    };

    json = JSON.stringify(trimmedPayload);
    byteLen = utf8Encode(json).length;
    if (byteLen <= this.maxPayloadBytes) {
      return {
        decision: 'AGREE',
        payloadJson: json,
        byteLength: byteLen,
        trimmed: true,
        reason: 'Trimmed non-critical fields to fit continuation payload budget',
      };
    }

    return {
      decision: 'REJECT',
      payloadJson: null,
      byteLength: byteLen,
      trimmed: true,
      reason: `Payload size ${byteLen} exceeds maximum ${this.maxPayloadBytes} bytes`,
    };
  }

  writeToWantParam(
    snapshot: ActiveReadingSnapshot | null,
    wantParam: Record<string, Object>,
    nowMs: number = Date.now(),
  ): AbilityConstant.OnContinueResult {
    const packed = this.packForContinue(snapshot, nowMs);
    if (packed.decision === 'AGREE' && packed.payloadJson !== null) {
      wantParam[CONTINUATION_WANT_KEY] = packed.payloadJson;
      return AbilityConstant.OnContinueResult.AGREE;
    }
    return AbilityConstant.OnContinueResult.REJECT;
  }

  parsePayload(rawJson: string): ContinuationPayload | null {
    if (rawJson.trim().length === 0) {
      return null;
    }
    if (utf8Encode(rawJson).length > this.maxPayloadBytes) {
      return null;
    }
    try {
      const parsed = JSON.parse(rawJson) as ContinuationPayload;
      if (parsed.schemaVersion !== CONTINUATION_SCHEMA_VERSION) {
        return null;
      }
      if (typeof parsed.bookId !== 'string' || parsed.bookId.trim().length === 0) {
        return null;
      }
      if (typeof parsed.format !== 'string' || !isValidBookFormat(parsed.format)) {
        return null;
      }
      if (typeof parsed.sourceType !== 'string' || !isValidSourceType(parsed.sourceType)) {
        return null;
      }
      if (typeof parsed.locatorJson !== 'string' || parsed.locatorJson.trim().length === 0) {
        return null;
      }
      // Verify locator JSON decodes cleanly
      decodeLocator(parsed.locatorJson);
      return parsed;
    } catch {
      return null;
    }
  }

  resolveRestore(rawJson: string, shelfBooks: Book[]): ContinuationRestoreResult {
    const payload = this.parsePayload(rawJson);
    if (payload === null) {
      return {
        status: 'INVALID_PAYLOAD',
        book: null,
        locator: null,
        message: '接续数据无效或版本不兼容，已留在书架页',
      };
    }

    let locator: Locator;
    try {
      locator = decodeLocator(payload.locatorJson);
    } catch {
      return {
        status: 'INVALID_PAYLOAD',
        book: null,
        locator: null,
        message: '接续定位器解析失败',
      };
    }

    let matchedBook: Book | null = null;
    for (let i = 0; i < shelfBooks.length; i++) {
      if (shelfBooks[i].bookId === payload.bookId) {
        matchedBook = shelfBooks[i];
        break;
      }
    }

    if (matchedBook !== null) {
      const restoredLocal: Book = {
        bookId: matchedBook.bookId,
        format: matchedBook.format,
        title: matchedBook.title,
        author: matchedBook.author,
        coverUri: matchedBook.coverUri,
        sourceType: matchedBook.sourceType,
        localPath: matchedBook.localPath,
        fileSize: matchedBook.fileSize,
        partialHash: matchedBook.partialHash,
        charset: matchedBook.charset,
        bookUrl: matchedBook.bookUrl,
        totalChapters: matchedBook.totalChapters,
        addedAt: matchedBook.addedAt,
        lastReadAt: payload.timestamp,
        progressRatio: locator.progressRatio,
        currentLocator: locator,
        groupName: matchedBook.groupName,
      };
      return {
        status: 'RESTORED_LOCAL',
        book: restoredLocal,
        locator,
        message: `已接续本地书籍《${restoredLocal.title}》`,
      };
    }

    return {
      status: 'MISSING_LOCAL_FILE',
      book: null,
      locator,
      message: `当前设备尚未导入本地书籍《${payload.title}》（${payload.format}），请导入同文件后继续阅读`,
    };
  }
}
