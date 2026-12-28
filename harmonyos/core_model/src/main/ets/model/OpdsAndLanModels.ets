import { BookFormat } from './BookModels';

export interface OpdsCatalogConfig {
  catalogId: string;
  name: string;
  baseUrl: string;
  username?: string | null;
  password?: string | null;
  createdAt: number;
  updatedAt: number;
}

export type OpdsAcquisitionFormat = 'epub' | 'mobi' | 'azw3' | 'fb2' | 'txt' | 'pdf';

export interface OpdsAcquisitionLink {
  href: string;
  mimeType: string;
  format: OpdsAcquisitionFormat;
  title?: string | null;
}

export interface OpdsEntry {
  id: string;
  title: string;
  author: string;
  summary: string;
  coverUrl?: string | null;
  navigationUrl?: string | null;
  language?: string | null;
  isNavigation: boolean;
  acquisitions: OpdsAcquisitionLink[];
}

export interface OpdsFeed {
  title: string;
  feedUrl: string;
  nextPageUrl?: string | null;
  searchTemplateUrl?: string | null;
  entries: OpdsEntry[];
}

export type OpdsLinkKind = 'navigation' | 'acquisition' | 'image' | 'next' | 'search' | 'other';

export interface OpdsLinkClassification {
  kind: OpdsLinkKind;
  format: OpdsAcquisitionFormat | null;
}

export interface SanitizedFilenameResult {
  valid: boolean;
  safeName: string;
  extension: string;
  format: BookFormat | null;
  reason?: string;
}

export type LanTransferStatus = 'IMPORTED' | 'DUPLICATE' | 'FAILED';

export interface LanTransferRecord {
  fileName: string;
  format: string; // 'EPUB' | 'TXT' | 'PDF'
  sizeBytes: number;
  receivedAt: number;
  bookId: string;
  status: LanTransferStatus;
}

export interface OpdsCatalogDao {
  listAll(): Promise<OpdsCatalogConfig[]>;
  getById(catalogId: string): Promise<OpdsCatalogConfig | null>;
  upsert(catalog: OpdsCatalogConfig): Promise<void>;
  deleteById(catalogId: string): Promise<void>;
}

const CONTROL_CHARS_RE: RegExp = /[\u0000-\u001F\u007F]/g;
const FORBIDDEN_FILE_CHARS_RE: RegExp = /[<>:"|?*]/g;
const WHITESPACE_RE: RegExp = /\s+/g;
const URL_SCHEME_RE: RegExp = /^([a-zA-Z][a-zA-Z0-9+.-]*):\/\/([^/?#]*)([^?#]*)/;
const SEARCH_TERMS_RE: RegExp = /\{searchTerms\??\}/g;
const OPTIONAL_QUERY_PARAM_RE: RegExp = /[&?][A-Za-z0-9_.-]+=\{[^}]+\?\}/g;
const OPTIONAL_PLACEHOLDER_RE: RegExp = /\{[^}]+\?\}/g;

export function sanitizeTransferFilename(rawName: string | null | undefined): SanitizedFilenameResult {
  const cleaned = (rawName ?? '').replace(CONTROL_CHARS_RE, '').trim();
  if (cleaned.length === 0) {
    return { valid: false, safeName: '', extension: '', format: null, reason: 'empty' };
  }
  const segments = cleaned.split(/[\\/]+/);
  for (let i = 0; i < segments.length; i++) {
    if (segments[i] === '..') {
      return { valid: false, safeName: '', extension: '', format: null, reason: 'path_traversal' };
    }
  }
  let baseName = '';
  for (let i = segments.length - 1; i >= 0; i--) {
    if (segments[i].trim().length > 0) {
      baseName = segments[i].trim();
      break;
    }
  }
  if (baseName.length === 0 || baseName === '.' || baseName === '..') {
    return { valid: false, safeName: '', extension: '', format: null, reason: 'invalid_filename' };
  }
  const lowerBase = baseName.toLowerCase();
  let ext = '';
  let rawStem = '';
  let format: BookFormat | null = null;
  if (lowerBase.endsWith('.fb2.zip') && baseName.length > 8) {
    ext = 'fb2.zip';
    rawStem = baseName.slice(0, baseName.length - 8);
    format = 'FB2';
  } else {
    const dotIdx = baseName.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx === baseName.length - 1) {
      return { valid: false, safeName: '', extension: '', format: null, reason: 'unsupported_extension' };
    }
    ext = baseName.slice(dotIdx + 1).toLowerCase();
    rawStem = baseName.slice(0, dotIdx);
    if (ext === 'epub') {
      format = 'EPUB';
    } else if (ext === 'mobi' || ext === 'prc') {
      format = 'MOBI';
    } else if (ext === 'azw3' || ext === 'azw') {
      format = 'AZW3';
    } else if (ext === 'fb2') {
      format = 'FB2';
    } else if (ext === 'txt') {
      format = 'TXT';
    } else if (ext === 'pdf') {
      format = 'PDF';
    } else {
      return { valid: false, safeName: '', extension: '', format: null, reason: 'unsupported_extension' };
    }
  }
  const safeStem = rawStem
    .replace(FORBIDDEN_FILE_CHARS_RE, '_')
    .replace(WHITESPACE_RE, ' ')
    .replace(/^\.+/, '')
    .trim()
    .slice(0, 180);
  if (safeStem.length === 0) {
    return { valid: false, safeName: '', extension: '', format: null, reason: 'invalid_filename' };
  }
  return {
    valid: true,
    safeName: `${safeStem}.${ext}`,
    extension: ext,
    format,
  };
}

function normalizeUrlPathSegments(rawPath: string): string {
  const leadingSlash = rawPath.startsWith('/');
  const trailingSlash = rawPath.endsWith('/') && rawPath.length > 1;
  const parts = rawPath.split('/');
  const stack: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i];
    if (part === '' || part === '.') {
      continue;
    }
    if (part === '..') {
      if (stack.length > 0) {
        stack.pop();
      }
    } else {
      stack.push(part);
    }
  }
  let out = (leadingSlash ? '/' : '') + stack.join('/');
  if (trailingSlash && !out.endsWith('/')) {
    out += '/';
  }
  return out.length > 0 ? out : '/';
}

export function resolveOpdsUrl(baseUrl: string | null | undefined, href: string | null | undefined): string {
  const target = (href ?? '').trim();
  if (target.length === 0) {
    return '';
  }
  const lowerTarget = target.toLowerCase();
  if (lowerTarget.startsWith('http://') || lowerTarget.startsWith('https://')) {
    return target;
  }
  const base = (baseUrl ?? '').trim();
  const m = URL_SCHEME_RE.exec(base);
  if (m === null) {
    return target;
  }
  const scheme = m[1].toLowerCase();
  const authority = m[2];
  const basePath = m[3].length > 0 ? m[3] : '/';
  if (target.startsWith('//')) {
    return `${scheme}:${target}`;
  }
  const qIdx = target.indexOf('?');
  const hIdx = target.indexOf('#');
  let splitIdx = -1;
  if (qIdx >= 0 && hIdx >= 0) {
    splitIdx = Math.min(qIdx, hIdx);
  } else if (qIdx >= 0) {
    splitIdx = qIdx;
  } else {
    splitIdx = hIdx;
  }
  const pathPart = splitIdx >= 0 ? target.slice(0, splitIdx) : target;
  const suffix = splitIdx >= 0 ? target.slice(splitIdx) : '';
  if (pathPart.length === 0) {
    return `${scheme}://${authority}${basePath}${suffix}`;
  }
  if (pathPart.startsWith('/')) {
    return `${scheme}://${authority}${normalizeUrlPathSegments(pathPart)}${suffix}`;
  }
  let baseDir = '/';
  if (basePath.endsWith('/')) {
    baseDir = basePath;
  } else {
    const slash = basePath.lastIndexOf('/');
    baseDir = slash >= 0 ? basePath.slice(0, slash + 1) : '/';
  }
  return `${scheme}://${authority}${normalizeUrlPathSegments(baseDir + pathPart)}${suffix}`;
}

export function expandOpdsSearchTemplate(
  templateUrl: string | null | undefined,
  query: string | null | undefined,
): string {
  const tpl = (templateUrl ?? '').trim();
  if (tpl.length === 0) {
    return '';
  }
  const encoded = encodeURIComponent((query ?? '').trim());
  if (/\{searchTerms\??\}/.test(tpl)) {
    const replaced = tpl.replace(SEARCH_TERMS_RE, encoded);
    const hadQuery = replaced.indexOf('?') >= 0;
    let cleaned = replaced
      .replace(OPTIONAL_QUERY_PARAM_RE, '')
      .replace(OPTIONAL_PLACEHOLDER_RE, '');
    if (hadQuery && cleaned.indexOf('?') < 0 && cleaned.indexOf('&') >= 0) {
      cleaned = cleaned.replace('&', '?');
    }
    return cleaned;
  }
  const sep = tpl.indexOf('?') >= 0 ? '&' : '?';
  return `${tpl}${sep}q=${encoded}`;
}

function detectAcquisitionFormat(typeLower: string, hrefLower: string): OpdsAcquisitionFormat | null {
  if (typeLower.indexOf('application/epub+zip') >= 0 || typeLower.indexOf('application/epub') >= 0) {
    return 'epub';
  }
  if (typeLower.indexOf('application/vnd.amazon.ebook') >= 0 || typeLower.indexOf('application/x-mobi8-ebook') >= 0) {
    return 'azw3';
  }
  if (typeLower.indexOf('application/x-mobipocket-ebook') >= 0) {
    return 'mobi';
  }
  if (typeLower.indexOf('application/x-fictionbook+xml') >= 0 || typeLower.indexOf('application/x-zip-compressed-fb2') >= 0) {
    return 'fb2';
  }
  if (typeLower.indexOf('application/pdf') >= 0) {
    return 'pdf';
  }
  if (typeLower.indexOf('text/plain') >= 0) {
    return 'txt';
  }
  const qIdx = hrefLower.indexOf('?');
  const hIdx = hrefLower.indexOf('#');
  let cut = hrefLower.length;
  if (qIdx >= 0 && qIdx < cut) cut = qIdx;
  if (hIdx >= 0 && hIdx < cut) cut = hIdx;
  const pathOnly = hrefLower.slice(0, cut);
  if (pathOnly.endsWith('.epub')) return 'epub';
  if (pathOnly.endsWith('.azw3') || pathOnly.endsWith('.azw')) return 'azw3';
  if (pathOnly.endsWith('.mobi') || pathOnly.endsWith('.prc')) return 'mobi';
  if (pathOnly.endsWith('.fb2') || pathOnly.endsWith('.fb2.zip')) return 'fb2';
  if (pathOnly.endsWith('.pdf')) return 'pdf';
  if (pathOnly.endsWith('.txt')) return 'txt';
  return null;
}

export function classifyOpdsLink(
  rel: string | null | undefined,
  type: string | null | undefined,
  href: string | null | undefined,
): OpdsLinkClassification {
  const relLower = (rel ?? '').trim().toLowerCase();
  const typeLower = (type ?? '').trim().toLowerCase();
  const hrefLower = (href ?? '').trim().toLowerCase();

  if (relLower === 'next') {
    return { kind: 'next', format: null };
  }
  if (relLower === 'search' || typeLower.indexOf('application/opensearchdescription+xml') >= 0) {
    return { kind: 'search', format: null };
  }
  if (
    relLower === 'http://opds-spec.org/image' ||
    relLower === 'http://opds-spec.org/image/thumbnail' ||
    relLower === 'x-stanza-cover-image' ||
    relLower === 'x-stanza-cover-image-thumbnail' ||
    relLower.indexOf('/image') >= 0 ||
    typeLower.startsWith('image/')
  ) {
    return { kind: 'image', format: null };
  }
  if (relLower.startsWith('http://opds-spec.org/acquisition') || relLower === 'acquisition') {
    return { kind: 'acquisition', format: detectAcquisitionFormat(typeLower, hrefLower) };
  }
  if (
    relLower === 'subsection' ||
    relLower === 'start' ||
    relLower === 'up' ||
    relLower.startsWith('http://opds-spec.org/sort/') ||
    relLower.startsWith('http://opds-spec.org/facet') ||
    typeLower.indexOf('application/atom+xml') >= 0
  ) {
    return { kind: 'navigation', format: null };
  }
  return { kind: 'other', format: null };
}
