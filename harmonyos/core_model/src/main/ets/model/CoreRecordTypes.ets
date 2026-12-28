export const CUSTOM_THEME_PREFIX: string = 'custom:';

const VALID_BUILTIN_THEME_WIRES: Set<string> = new Set<string>(['light', 'sepia', 'green', 'dark']);
const CUSTOM_THEME_WIRE_REGEX: RegExp = /^custom:[a-zA-Z0-9_-]{1,64}$/;

export function isValidThemeWire(raw?: string | null): boolean {
  if (raw === undefined || raw === null || raw.length === 0) {
    return false;
  }
  return VALID_BUILTIN_THEME_WIRES.has(raw) || CUSTOM_THEME_WIRE_REGEX.test(raw);
}

export function sanitizeThemeWire(raw?: string | null): string {
  if (raw !== undefined && raw !== null && isValidThemeWire(raw)) {
    return raw;
  }
  return 'sepia';
}

export interface BookGroupRecord {
  groupId: string;
  name: string;
  sortOrder: number;
  createdAt: number;
  updatedAt: number;
  deleted: boolean;
}

export interface ReadingSessionRecord {
  sessionId: string;
  bookId: string;
  bookFingerprint: string;
  bookTitle: string;
  dateKey: string;
  durationSec: number;
  startedAt: number;
  endedAt: number;
  deviceId: string;
}
