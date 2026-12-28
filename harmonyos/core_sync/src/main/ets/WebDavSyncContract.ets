import { utf8Encode } from 'core_model';

export interface WebDavConfig {
  baseUrl: string;
  username: string;
  password: string;
  deviceId: string;
  deviceName: string;
  syncProgress?: boolean;
  syncAnnotations?: boolean;
  syncSettings?: boolean;
  syncStats?: boolean;
}

export interface WebDavHttpRequest {
  method: string;
  url: string;
  headers: Record<string, string>;
  body?: Uint8Array | null;
}

export interface WebDavHttpResponse {
  statusCode: number;
  body: Uint8Array;
  headers?: Record<string, string>;
}

export interface WebDavProbeResult {
  connected: boolean;
  needsSubpath: boolean;
  writable: boolean;
  folders: string[];
  message: string;
}

export interface WebDavTransport {
  execute(request: WebDavHttpRequest): Promise<WebDavHttpResponse>;
}

export interface WebDavClient {
  propfind(remotePath: string, depth?: number): Promise<string[]>;
  get(remotePath: string): Promise<Uint8Array | null>;
  put(remotePath: string, payload: Uint8Array): Promise<boolean>;
  mkcol(remotePath: string): Promise<boolean>;
  ensureDirectories(segments?: string[]): Promise<boolean>;
  testConnection(): Promise<boolean>;
  probeConnection?(): Promise<WebDavProbeResult>;
  lastErrorMessage?(): string | null;
}

export const WEBDAV_DIRECTORY_SEGMENTS: string[] = ['omni-reader', 'v1', 'progress'];
export const WEBDAV_ANNOTATIONS_DIRECTORY_SEGMENTS: string[] = ['omni-reader', 'v1', 'annotations'];
export const WEBDAV_SETTINGS_DIRECTORY_SEGMENTS: string[] = ['omni-reader', 'v1', 'settings'];
export const WEBDAV_STATS_DIRECTORY_SEGMENTS: string[] = ['omni-reader', 'v1', 'stats'];
export const WEBDAV_BOOKSHELF_DIRECTORY_SEGMENTS: string[] = ['omni-reader', 'v1', 'bookshelf'];
export const WEBDAV_RULES_DIRECTORY_SEGMENTS: string[] = ['omni-reader', 'v1', 'rules'];
export const WEBDAV_PROGRESS_PREFIX: string = 'omni-reader/v1/progress';
export const WEBDAV_ANNOTATIONS_PREFIX: string = 'omni-reader/v1/annotations';
export const WEBDAV_SETTINGS_RELATIVE_PATH: string = 'omni-reader/v1/settings/reader_settings.json';
export const WEBDAV_STATS_RELATIVE_PATH: string = 'omni-reader/v1/stats/reading_sessions.json';
export const WEBDAV_BOOK_GROUPS_RELATIVE_PATH: string = 'omni-reader/v1/bookshelf/book_groups.json';
export const WEBDAV_REPLACE_RULES_RELATIVE_PATH: string = 'omni-reader/v1/rules/replace_rules.json';
export const WEBDAV_FILE_EXTENSION: string = '.json';
export const WEBDAV_CONTENT_TYPE_JSON: string = 'application/json; charset=utf-8';

const BASE64_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export function encodeBase64(bytes: Uint8Array): string {
  let result = '';
  const len = bytes.length;
  for (let i = 0; i < len; i += 3) {
    const b0 = bytes[i];
    const hasB1 = i + 1 < len;
    const hasB2 = i + 2 < len;
    const b1 = hasB1 ? bytes[i + 1] : 0;
    const b2 = hasB2 ? bytes[i + 2] : 0;

    const triplet = (b0 << 16) | (b1 << 8) | b2;
    result += BASE64_ALPHABET.charAt((triplet >> 18) & 0x3f);
    result += BASE64_ALPHABET.charAt((triplet >> 12) & 0x3f);
    result += hasB1 ? BASE64_ALPHABET.charAt((triplet >> 6) & 0x3f) : '=';
    result += hasB2 ? BASE64_ALPHABET.charAt(triplet & 0x3f) : '=';
  }
  return result;
}

export function decodeUtf8BytesSafe(bytes: Uint8Array): string {
  let out = '';
  let i = 0;
  const len = bytes.length;
  while (i < len) {
    const b0 = bytes[i];
    if (b0 <= 0x7f) {
      out += String.fromCharCode(b0);
      i += 1;
    } else if (b0 >= 0xc2 && b0 <= 0xdf && i + 1 < len) {
      out += String.fromCharCode(((b0 & 0x1f) << 6) | (bytes[i + 1] & 0x3f));
      i += 2;
    } else if (b0 >= 0xe0 && b0 <= 0xef && i + 2 < len) {
      out += String.fromCharCode(
        ((b0 & 0x0f) << 12) | ((bytes[i + 1] & 0x3f) << 6) | (bytes[i + 2] & 0x3f)
      );
      i += 3;
    } else if (b0 >= 0xf0 && b0 <= 0xf4 && i + 3 < len) {
      const cp =
        ((b0 & 0x07) << 18) |
        ((bytes[i + 1] & 0x3f) << 12) |
        ((bytes[i + 2] & 0x3f) << 6) |
        (bytes[i + 3] & 0x3f);
      const off = cp - 0x10000;
      out += String.fromCharCode(0xd800 + (off >> 10), 0xdc00 + (off & 0x3ff));
      i += 4;
    } else {
      out += '\uFFFD';
      i += 1;
    }
  }
  return out;
}

export function encodeBasicAuthHeader(username: string, password: string): string {
  const raw = utf8Encode(`${username}:${password}`);
  return `Basic ${encodeBase64(raw)}`;
}

export function sanitizeBookIdForWebDav(bookId: string): string {
  return bookId.replace(/[^A-Za-z0-9._-]/g, '_');
}

export function buildWebDavProgressPath(bookId: string): string {
  return `${WEBDAV_PROGRESS_PREFIX}/${sanitizeBookIdForWebDav(bookId)}${WEBDAV_FILE_EXTENSION}`;
}

export function buildWebDavAnnotationsPath(bookKey: string): string {
  return `${WEBDAV_ANNOTATIONS_PREFIX}/${sanitizeBookIdForWebDav(bookKey)}${WEBDAV_FILE_EXTENSION}`;
}

export function buildWebDavUrl(baseUrl: string, relativePath: string): string {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const cleanRel = relativePath.replace(/^\/+/, '');
  return cleanRel.length === 0 ? cleanBase : `${cleanBase}/${cleanRel}`;
}
