import {
  BookBookmarkRecord,
  BookGroupRecord,
  BookGroupsSyncPayload,
  HighlightNoteRecord,
  Locator,
  RawReaderSettingsInput,
  ReaderSettings,
  ReadingSessionRecord,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  ReplaceRulesSyncPayload,
  SyncConflictResolution,
  SyncRecord,
  clampReaderSettings,
  decodeSyncRecord,
  encodeSyncRecord,
  mergeBookGroups,
  mergeBookmarks,
  mergeHighlightNotes,
  mergeReaderSettings,
  mergeReadingSessions,
  normalizeAnnotationColor,
  resolveSyncConflict,
  utf8Encode,
} from 'core_model';
import {
  WEBDAV_ANNOTATIONS_DIRECTORY_SEGMENTS,
  WEBDAV_BOOKSHELF_DIRECTORY_SEGMENTS,
  WEBDAV_BOOK_GROUPS_RELATIVE_PATH,
  WEBDAV_DIRECTORY_SEGMENTS,
  WEBDAV_REPLACE_RULES_RELATIVE_PATH,
  WEBDAV_RULES_DIRECTORY_SEGMENTS,
  WEBDAV_SETTINGS_DIRECTORY_SEGMENTS,
  WEBDAV_SETTINGS_RELATIVE_PATH,
  WEBDAV_STATS_DIRECTORY_SEGMENTS,
  WEBDAV_STATS_RELATIVE_PATH,
  WebDavClient,
  buildWebDavAnnotationsPath,
  buildWebDavProgressPath,
  decodeUtf8BytesSafe,
} from './WebDavSyncContract';

export interface BookAnnotationsSyncPayload {
  bookId: string;
  bookFingerprint?: string | null;
  updatedAt?: number;
  bookmarks?: BookBookmarkRecord[];
  highlights?: HighlightNoteRecord[];
}

export interface ReadingStatsSyncPayload {
  schemaVersion: number;
  updatedAt: number;
  sessions?: ReadingSessionRecord[];
}

export interface AnnotationsSyncResult {
  mergedBookmarks: BookBookmarkRecord[];
  mergedHighlights: HighlightNoteRecord[];
  pushedToRemote: boolean;
  error?: string;
}

export interface SettingsSyncResult {
  mergedSettings: ReaderSettings;
  updatedLocal: boolean;
  pushedToRemote: boolean;
  error?: string;
}

export interface StatsSyncResult {
  mergedSessions: ReadingSessionRecord[];
  addedDurationSec: number;
  pushedToRemote: boolean;
  error?: string;
}

export interface FullSyncSummary {
  progressSyncedCount: number;
  annotationsTotalCount: number;
  settingsUpdated: boolean;
  statsAddedMinutes: number;
  errors: string[];
}

export function formatFullSyncSummaryText(summary: FullSyncSummary): string {
  const parts: string[] = [];
  if (summary.progressSyncedCount > 0) {
    parts.push(`进度 ${summary.progressSyncedCount} 本`);
  }
  if (summary.annotationsTotalCount > 0) {
    parts.push(`标注 ${summary.annotationsTotalCount} 条`);
  }
  if (summary.settingsUpdated) {
    parts.push('偏好已更新');
  }
  if (summary.statsAddedMinutes > 0) {
    parts.push(`时长 +${summary.statsAddedMinutes} 分钟`);
  }
  const base = parts.length === 0 ? '云端已最新' : parts.join(' · ');
  if (summary.errors.length === 0) {
    return base;
  }
  return `${base}（部分失败: ${summary.errors[0]}）`;
}

export function secondsToRoundedMinutes(sec: number): number {
  if (sec <= 0) {
    return 0;
  }
  return Math.max(1, Math.round(sec / 60));
}

function bookmarksListsEqual(a: BookBookmarkRecord[], b: BookBookmarkRecord[]): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    const x = a[i];
    const y = b[i];
    if (
      x.id !== y.id ||
      x.updatedAt !== y.updatedAt ||
      x.deleted !== y.deleted ||
      x.excerpt !== y.excerpt ||
      x.chapterIndex !== y.chapterIndex ||
      x.charOffset !== y.charOffset
    ) {
      return false;
    }
  }
  return true;
}

function highlightsListsEqual(a: HighlightNoteRecord[], b: HighlightNoteRecord[]): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    const x = a[i];
    const y = b[i];
    if (
      x.id !== y.id ||
      x.updatedAt !== y.updatedAt ||
      x.deleted !== y.deleted ||
      x.noteText !== y.noteText ||
      normalizeAnnotationColor(x.color) !== normalizeAnnotationColor(y.color) ||
      x.quoteText !== y.quoteText
    ) {
      return false;
    }
  }
  return true;
}

function sessionsListsEqual(a: ReadingSessionRecord[], b: ReadingSessionRecord[]): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    const x = a[i];
    const y = b[i];
    if (
      x.sessionId !== y.sessionId ||
      x.durationSec !== y.durationSec ||
      x.endedAt !== y.endedAt
    ) {
      return false;
    }
  }
  return true;
}

export type SyncOutcomeType =
  | 'PUSHED_LOCAL'
  | 'APPLIED_REMOTE_SILENT'
  | 'PROMPT_REMOTE_JUMP'
  | 'KEPT_LOCAL_TIE'
  | 'NO_OP'
  | 'ERROR';

export interface SyncOutcome {
  type: SyncOutcomeType;
  localRecord?: SyncRecord | null;
  remoteRecord?: SyncRecord | null;
  deviceName?: string;
  chapterTitle?: string | null;
  chapterIndex?: number | null;
  locator?: Locator | null;
  errorMessage?: string;
}

/**
 * Coordinates cross-device WebDAV progress synchronization using `core_model`'s
 * deterministic `resolveSyncConflict`. Never silently overwrites local progress
 * when another device has a newer timestamp.
 */
export class SyncCoordinator {
  private readonly client: WebDavClient | null;

  constructor(client: WebDavClient | null = null) {
    this.client = client;
  }

  evaluateConflict(
    local: SyncRecord | null,
    remote: SyncRecord | null
  ): SyncConflictResolution {
    return resolveSyncConflict(local, remote);
  }

  async syncBook(
    localRecord: SyncRecord | null,
    bookIdOverride?: string
  ): Promise<SyncOutcome> {
    if (this.client === null) {
      return { type: 'ERROR', errorMessage: 'WebDAV 客户端未配置' };
    }
    const bookId = bookIdOverride ?? (localRecord !== null ? localRecord.bookId : '');
    if (bookId.length === 0) {
      return { type: 'ERROR', errorMessage: '无效的 bookId' };
    }

    try {
      const remotePath = buildWebDavProgressPath(bookId);
      const remoteBytes = await this.client.get(remotePath);
      const remoteRecord: SyncRecord | null =
        remoteBytes !== null ? decodeSyncRecord(decodeUtf8BytesSafe(remoteBytes)) : null;

      const decision = resolveSyncConflict(localRecord, remoteRecord);
      switch (decision.action) {
        case 'PUSH_LOCAL': {
          if (localRecord === null) {
            return { type: 'ERROR', errorMessage: '本地记录为空' };
          }
          await this.pushRecord(this.client, remotePath, localRecord);
          return { type: 'PUSHED_LOCAL', localRecord: localRecord };
        }
        case 'APPLY_REMOTE_SILENT': {
          return {
            type: 'APPLIED_REMOTE_SILENT',
            remoteRecord: remoteRecord,
            locator: remoteRecord !== null ? remoteRecord.locator : null,
          };
        }
        case 'PROMPT_REMOTE_JUMP': {
          if (remoteRecord === null) {
            return { type: 'NO_OP' };
          }
          return {
            type: 'PROMPT_REMOTE_JUMP',
            remoteRecord: remoteRecord,
            deviceName: remoteRecord.deviceName,
            chapterTitle: remoteRecord.locator.chapterTitle ?? null,
            chapterIndex: remoteRecord.locator.chapterIndex ?? null,
            locator: remoteRecord.locator,
          };
        }
        case 'KEEP_LOCAL_TIE': {
          return {
            type: 'KEPT_LOCAL_TIE',
            localRecord: localRecord,
            remoteRecord: remoteRecord,
          };
        }
        case 'NO_OP':
          return { type: 'NO_OP' };
      }
    } catch (err) {
      const msg = err instanceof Error && err.message.length > 0 ? err.message : 'WebDAV 同步失败';
      return { type: 'ERROR', errorMessage: msg };
    }
  }

  async pushLocalNow(localRecord: SyncRecord): Promise<SyncOutcome> {
    if (this.client === null) {
      return { type: 'ERROR', errorMessage: 'WebDAV 客户端未配置' };
    }
    try {
      const remotePath = buildWebDavProgressPath(localRecord.bookId);
      await this.pushRecord(this.client, remotePath, localRecord);
      return { type: 'PUSHED_LOCAL', localRecord: localRecord };
    } catch (err) {
      const msg = err instanceof Error && err.message.length > 0 ? err.message : '上传阅读进度失败';
      return { type: 'ERROR', errorMessage: msg };
    }
  }

  private appendClientError(base: string, activeClient: WebDavClient): string {
    const detail = activeClient.lastErrorMessage !== undefined ? activeClient.lastErrorMessage() : null;
    return detail !== null && detail.length > 0 ? `${base} [${detail}]` : base;
  }

  private async pushRecord(
    activeClient: WebDavClient,
    remotePath: string,
    record: SyncRecord
  ): Promise<void> {
    const dirOk = await activeClient.ensureDirectories(WEBDAV_DIRECTORY_SEGMENTS);
    if (!dirOk) {
      throw new Error(this.appendClientError('无法创建远端 WebDAV 目录：omni-reader/v1/progress', activeClient));
    }
    const payload = utf8Encode(encodeSyncRecord(record));
    const putOk = await activeClient.put(remotePath, payload);
    if (!putOk) {
      throw new Error(this.appendClientError(`PUT 上传失败：${remotePath}`, activeClient));
    }
  }

  async syncBookAnnotations(
    bookId: string,
    bookFingerprint: string,
    localBookmarks: BookBookmarkRecord[],
    localHighlights: HighlightNoteRecord[],
    nowMs: number = Date.now(),
  ): Promise<AnnotationsSyncResult> {
    if (this.client === null) {
      return {
        mergedBookmarks: localBookmarks,
        mergedHighlights: localHighlights,
        pushedToRemote: false,
        error: 'WebDAV 客户端未配置',
      };
    }
    const syncKey = bookFingerprint.length > 0 ? bookFingerprint : bookId;
    if (syncKey.length === 0) {
      return {
        mergedBookmarks: localBookmarks,
        mergedHighlights: localHighlights,
        pushedToRemote: false,
        error: '无效的书签同步标识',
      };
    }
    try {
      const remotePath = buildWebDavAnnotationsPath(syncKey);
      const remoteBytes = await this.client.get(remotePath);
      let remotePayload: BookAnnotationsSyncPayload | null = null;
      if (remoteBytes !== null) {
        remotePayload = JSON.parse(decodeUtf8BytesSafe(remoteBytes)) as BookAnnotationsSyncPayload;
      }
      const remoteBookmarks = remotePayload !== null && Array.isArray(remotePayload.bookmarks)
        ? remotePayload.bookmarks
        : [];
      const remoteHighlights = remotePayload !== null && Array.isArray(remotePayload.highlights)
        ? remotePayload.highlights
        : [];

      const mergedBm = mergeBookmarks(localBookmarks, remoteBookmarks);
      const mergedHl = mergeHighlightNotes(localHighlights, remoteHighlights);
      const normRemoteBm = mergeBookmarks([], remoteBookmarks);
      const normRemoteHl = mergeHighlightNotes([], remoteHighlights);

      const shouldPush = remotePayload === null
        ? (mergedBm.length > 0 || mergedHl.length > 0)
        : (!bookmarksListsEqual(mergedBm, normRemoteBm) || !highlightsListsEqual(mergedHl, normRemoteHl));

      if (shouldPush) {
        const dirOk = await this.client.ensureDirectories(WEBDAV_ANNOTATIONS_DIRECTORY_SEGMENTS);
        if (!dirOk) {
          throw new Error(this.appendClientError('无法创建标注同步目录', this.client));
        }
        const outPayload: BookAnnotationsSyncPayload = {
          bookId,
          bookFingerprint: bookFingerprint.length > 0 ? bookFingerprint : null,
          updatedAt: nowMs,
          bookmarks: mergedBm,
          highlights: mergedHl,
        };
        const putOk = await this.client.put(remotePath, utf8Encode(JSON.stringify(outPayload)));
        if (!putOk) {
          throw new Error(this.appendClientError(`标注上传失败: ${remotePath}`, this.client));
        }
      }
      return {
        mergedBookmarks: mergedBm,
        mergedHighlights: mergedHl,
        pushedToRemote: shouldPush,
      };
    } catch (err) {
      const detail = err instanceof Error ? err.message : String(err);
      return {
        mergedBookmarks: localBookmarks,
        mergedHighlights: localHighlights,
        pushedToRemote: false,
        error: `标注同步失败: ${detail}`,
      };
    }
  }

  async syncReaderSettings(localSettings: ReaderSettings): Promise<SettingsSyncResult> {
    const localSafe = mergeReaderSettings(localSettings, null);
    if (this.client === null) {
      return {
        mergedSettings: localSafe,
        updatedLocal: false,
        pushedToRemote: false,
        error: 'WebDAV 客户端未配置',
      };
    }
    try {
      const remoteBytes = await this.client.get(WEBDAV_SETTINGS_RELATIVE_PATH);
      let remoteSettings: ReaderSettings | null = null;
      if (remoteBytes !== null) {
        const raw = JSON.parse(decodeUtf8BytesSafe(remoteBytes)) as RawReaderSettingsInput;
        remoteSettings = clampReaderSettings(raw);
      }
      if (remoteSettings === null) {
        const dirOk = await this.client.ensureDirectories(WEBDAV_SETTINGS_DIRECTORY_SEGMENTS);
        if (!dirOk) {
          throw new Error(this.appendClientError('无法创建偏好设置同步目录', this.client));
        }
        const putOk = await this.client.put(WEBDAV_SETTINGS_RELATIVE_PATH, utf8Encode(JSON.stringify(localSafe)));
        if (!putOk) {
          throw new Error(this.appendClientError('偏好设置上传失败', this.client));
        }
        return {
          mergedSettings: localSafe,
          updatedLocal: false,
          pushedToRemote: true,
        };
      }
      const merged = mergeReaderSettings(localSafe, remoteSettings);
      const localTs = localSafe.updatedAt ?? 0;
      const remoteTs = remoteSettings.updatedAt ?? 0;
      const updatedLocal = remoteTs > localTs;
      const pushedToRemote = localTs > remoteTs;
      if (pushedToRemote) {
        const dirOk = await this.client.ensureDirectories(WEBDAV_SETTINGS_DIRECTORY_SEGMENTS);
        if (!dirOk) {
          throw new Error(this.appendClientError('无法创建偏好设置同步目录', this.client));
        }
        const putOk = await this.client.put(WEBDAV_SETTINGS_RELATIVE_PATH, utf8Encode(JSON.stringify(localSafe)));
        if (!putOk) {
          throw new Error(this.appendClientError('偏好设置上传失败', this.client));
        }
      }
      return {
        mergedSettings: merged,
        updatedLocal,
        pushedToRemote,
      };
    } catch (err) {
      const detail = err instanceof Error && err.message.length > 0 ? err.message : '';
      return {
        mergedSettings: localSafe,
        updatedLocal: false,
        pushedToRemote: false,
        error: detail.length > 0 ? `偏好设置同步失败: ${detail}` : '偏好设置同步失败',
      };
    }
  }

  async syncReadingSessions(
    localSessions: ReadingSessionRecord[],
    nowMs: number = Date.now(),
  ): Promise<StatsSyncResult> {
    if (this.client === null) {
      return {
        mergedSessions: localSessions,
        addedDurationSec: 0,
        pushedToRemote: false,
        error: 'WebDAV 客户端未配置',
      };
    }
    try {
      const remoteBytes = await this.client.get(WEBDAV_STATS_RELATIVE_PATH);
      let remotePayload: ReadingStatsSyncPayload | null = null;
      if (remoteBytes !== null) {
        remotePayload = JSON.parse(decodeUtf8BytesSafe(remoteBytes)) as ReadingStatsSyncPayload;
      }
      const remoteSessions = remotePayload !== null && Array.isArray(remotePayload.sessions)
        ? remotePayload.sessions
        : [];
      const merged = mergeReadingSessions(localSessions, remoteSessions);
      const normRemote = mergeReadingSessions([], remoteSessions);

      let localTotalSec = 0;
      for (let i = 0; i < localSessions.length; i++) {
        localTotalSec += Math.max(0, localSessions[i].durationSec);
      }
      let mergedTotalSec = 0;
      for (let i = 0; i < merged.length; i++) {
        mergedTotalSec += Math.max(0, merged[i].durationSec);
      }
      const addedDurationSec = Math.max(0, mergedTotalSec - localTotalSec);

      const shouldPush = remotePayload === null
        ? merged.length > 0
        : !sessionsListsEqual(merged, normRemote);

      if (shouldPush) {
        const dirOk = await this.client.ensureDirectories(WEBDAV_STATS_DIRECTORY_SEGMENTS);
        if (!dirOk) {
          throw new Error(this.appendClientError('无法创建阅读时长同步目录', this.client));
        }
        const outPayload: ReadingStatsSyncPayload = {
          schemaVersion: 1,
          updatedAt: nowMs,
          sessions: merged,
        };
        const putOk = await this.client.put(WEBDAV_STATS_RELATIVE_PATH, utf8Encode(JSON.stringify(outPayload)));
        if (!putOk) {
          throw new Error(this.appendClientError('阅读时长上传失败', this.client));
        }
      }
      return {
        mergedSessions: merged,
        addedDurationSec,
        pushedToRemote: shouldPush,
      };
    } catch (err) {
      const detail = err instanceof Error && err.message.length > 0 ? err.message : '';
      return {
        mergedSessions: localSessions,
        addedDurationSec: 0,
        pushedToRemote: false,
        error: detail.length > 0 ? `阅读时长同步失败: ${detail}` : '阅读时长同步失败',
      };
    }
  }

  private lastSilentSyncSuccessMs: number = 0;
  private silentSyncInFlight: boolean = false;

  async triggerSilentAutoSyncIfEligible(
    nowMs: number = Date.now(),
    minIntervalMs: number = 5 * 60 * 1000,
    onSync: () => Promise<boolean>,
  ): Promise<boolean> {
    if (this.silentSyncInFlight) {
      return false;
    }
    if (this.lastSilentSyncSuccessMs > 0 && (nowMs - this.lastSilentSyncSuccessMs) < minIntervalMs) {
      return false;
    }
    this.silentSyncInFlight = true;
    try {
      const ok = await onSync();
      if (ok) {
        this.lastSilentSyncSuccessMs = nowMs;
      }
      return ok;
    } catch {
      return false;
    } finally {
      this.silentSyncInFlight = false;
    }
  }

  async syncBookGroups(
    localGroups: BookGroupRecord[],
    nowMs: number = Date.now(),
  ): Promise<BookGroupRecord[]> {
    const activeClient = this.client;
    if (activeClient === null) {
      return localGroups;
    }
    try {
      const remoteBytes = await activeClient.get(WEBDAV_BOOK_GROUPS_RELATIVE_PATH);
      let remoteGroups: BookGroupRecord[] = [];
      if (remoteBytes !== null) {
        const parsed = JSON.parse(decodeUtf8BytesSafe(remoteBytes)) as BookGroupsSyncPayload;
        if (!Array.isArray(parsed.groups)) {
          return localGroups;
        }
        remoteGroups = parsed.groups;
      }
      const merged = mergeBookGroups(localGroups, remoteGroups);
      if (merged.length > 0 && (remoteBytes === null || JSON.stringify(merged) !== JSON.stringify(remoteGroups))) {
        const dirOk = await activeClient.ensureDirectories(WEBDAV_BOOKSHELF_DIRECTORY_SEGMENTS);
        if (dirOk) {
          const payload: BookGroupsSyncPayload = { schemaVersion: 1, updatedAt: nowMs, groups: merged };
          await activeClient.put(WEBDAV_BOOK_GROUPS_RELATIVE_PATH, utf8Encode(JSON.stringify(payload)));
        }
      }
      return merged;
    } catch {
      return localGroups;
    }
  }

  async syncReplaceRules(
    localRules: ReplaceRuleRecord[],
    nowMs: number = Date.now(),
  ): Promise<ReplaceRuleRecord[]> {
    const activeClient = this.client;
    if (activeClient === null) {
      return localRules;
    }
    try {
      const remoteBytes = await activeClient.get(WEBDAV_REPLACE_RULES_RELATIVE_PATH);
      let remoteRules: ReplaceRuleRecord[] = [];
      if (remoteBytes !== null) {
        const parsed = JSON.parse(decodeUtf8BytesSafe(remoteBytes)) as ReplaceRulesSyncPayload;
        if (!Array.isArray(parsed.rules)) {
          return localRules;
        }
        remoteRules = parsed.rules;
      }
      const merged = ReplaceRuleEngine.mergeReplaceRules(localRules, remoteRules);
      if (merged.length > 0 && (remoteBytes === null || JSON.stringify(merged) !== JSON.stringify(remoteRules))) {
        const dirOk = await activeClient.ensureDirectories(WEBDAV_RULES_DIRECTORY_SEGMENTS);
        if (dirOk) {
          const payload: ReplaceRulesSyncPayload = { schemaVersion: 1, updatedAt: nowMs, rules: merged };
          await activeClient.put(WEBDAV_REPLACE_RULES_RELATIVE_PATH, utf8Encode(JSON.stringify(payload)));
        }
      }
      return merged;
    } catch {
      return localRules;
    }
  }
}

export class DebouncedSyncUploader {
  private readonly coordinator: SyncCoordinator;
  private readonly debounceMs: number;
  private readonly timers: Map<string, number> = new Map<string, number>();
  private closed: boolean = false;

  constructor(coordinator: SyncCoordinator, debounceMs: number = 1500) {
    this.coordinator = coordinator;
    this.debounceMs = debounceMs;
  }

  scheduleUpload(record: SyncRecord): void {
    if (this.closed) {
      return;
    }
    const key = record.bookId;
    const prev = this.timers.get(key);
    if (prev !== undefined) {
      clearTimeout(prev);
    }
    const timerId = setTimeout(() => {
      this.timers.delete(key);
      if (!this.closed) {
        this.coordinator.pushLocalNow(record);
      }
    }, this.debounceMs);
    this.timers.set(key, timerId);
  }

  flushNow(record: SyncRecord): void {
    if (this.closed) {
      return;
    }
    const key = record.bookId;
    const prev = this.timers.get(key);
    if (prev !== undefined) {
      clearTimeout(prev);
      this.timers.delete(key);
    }
    this.coordinator.pushLocalNow(record);
  }

  close(): void {
    this.closed = true;
    const activeIds = Array.from(this.timers.values());
    for (let i = 0; i < activeIds.length; i++) {
      clearTimeout(activeIds[i]);
    }
    this.timers.clear();
  }
}
