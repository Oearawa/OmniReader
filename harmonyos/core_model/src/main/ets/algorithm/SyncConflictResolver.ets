import { Locator, SyncRecord } from '../model/BookModels';

export type SyncConflictAction =
  | 'NO_OP'
  | 'PUSH_LOCAL'
  | 'APPLY_REMOTE_SILENT'
  | 'PROMPT_REMOTE_JUMP'
  | 'KEEP_LOCAL_TIE';

export interface SyncConflictResolution {
  action: SyncConflictAction;
  reason: string;
}

const PDF_SCROLL_EPSILON: number = 1e-4;

export function areLocatorsEquivalent(
  a: Locator | null | undefined,
  b: Locator | null | undefined
): boolean {
  if (!a || !b) {
    return false;
  }
  if (a.format !== b.format) {
    return false;
  }
  switch (a.format) {
    case 'TXT':
      return a.chapterIndex === b.chapterIndex && a.charOffset === b.charOffset;
    case 'WEB':
      return (
        a.chapterIndex === b.chapterIndex &&
        a.chapterTitle === b.chapterTitle &&
        a.charOffset === b.charOffset
      );
    case 'EPUB':
    case 'MOBI':
    case 'AZW3':
    case 'FB2': {
      const cfiA = (a.epubCfi ?? '').trim();
      const cfiB = (b.epubCfi ?? '').trim();
      if (cfiA.length > 0 && cfiB.length > 0) {
        return cfiA === cfiB;
      }
      return a.chapterIndex === b.chapterIndex && a.charOffset === b.charOffset;
    }
    case 'PDF': {
      const scrollA = a.scrollYRatio ?? 0;
      const scrollB = b.scrollYRatio ?? 0;
      return a.pageIndex === b.pageIndex && Math.abs(scrollA - scrollB) < PDF_SCROLL_EPSILON;
    }
    default:
      return false;
  }
}

/**
 * Deterministic WebDAV sync conflict resolution (`omni_reader_sync_conflict_v1`).
 */
export function resolveSyncConflict(
  local: SyncRecord | null | undefined,
  remote: SyncRecord | null | undefined
): SyncConflictResolution {
  if (!local && !remote) {
    return { action: 'NO_OP', reason: 'both_absent' };
  }
  if (!remote) {
    return { action: 'PUSH_LOCAL', reason: 'remote_missing' };
  }
  if (!local) {
    return { action: 'APPLY_REMOTE_SILENT', reason: 'local_missing' };
  }

  const sameLocator = areLocatorsEquivalent(local.locator, remote.locator);
  const sameDevice = local.deviceId === remote.deviceId;

  if (local.updatedAt > remote.updatedAt) {
    return { action: 'PUSH_LOCAL', reason: 'local_newer' };
  }

  if (remote.updatedAt > local.updatedAt) {
    if (sameDevice) {
      return { action: 'APPLY_REMOTE_SILENT', reason: 'remote_newer_same_device' };
    }
    if (sameLocator) {
      return { action: 'APPLY_REMOTE_SILENT', reason: 'remote_newer_equivalent_locator' };
    }
    return { action: 'PROMPT_REMOTE_JUMP', reason: 'remote_newer_other_device' };
  }

  if (sameLocator) {
    return { action: 'NO_OP', reason: 'already_in_sync' };
  }
  return { action: 'KEEP_LOCAL_TIE', reason: 'timestamp_tie_divergent' };
}
