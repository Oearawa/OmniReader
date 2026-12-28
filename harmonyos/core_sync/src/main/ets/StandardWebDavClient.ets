import { http } from '@kit.NetworkKit';
import { utf8Encode } from 'core_model';
import {
  WEBDAV_CONTENT_TYPE_JSON,
  WEBDAV_DIRECTORY_SEGMENTS,
  WebDavClient,
  WebDavConfig,
  WebDavHttpRequest,
  WebDavHttpResponse,
  WebDavProbeResult,
  WebDavTransport,
  buildWebDavUrl,
  decodeUtf8BytesSafe,
  encodeBasicAuthHeader,
} from './WebDavSyncContract';

const PROPFIND_XML: string =
  '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>';
const MAX_REDIRECTS: number = 3;

function defaultPortForScheme(scheme: string): number {
  if (scheme === 'https') {
    return 443;
  }
  if (scheme === 'http') {
    return 80;
  }
  return -1;
}

export function isSameWebDavOrigin(urlA: string, urlB: string): boolean {
  const matchA = /^([a-zA-Z][a-zA-Z0-9+.-]*):\/\/([^/?#]+)/.exec(urlA.trim());
  const matchB = /^([a-zA-Z][a-zA-Z0-9+.-]*):\/\/([^/?#]+)/.exec(urlB.trim());
  if (matchA === null || matchB === null) {
    return false;
  }
  const schemeA = matchA[1].toLowerCase();
  const schemeB = matchB[1].toLowerCase();
  const authA = matchA[2].toLowerCase();
  const authB = matchB[2].toLowerCase();
  const colonA = authA.lastIndexOf(':');
  const colonB = authB.lastIndexOf(':');
  const hasPortA = colonA > authA.lastIndexOf(']');
  const hasPortB = colonB > authB.lastIndexOf(']');
  const hostA = hasPortA ? authA.substring(0, colonA) : authA;
  const hostB = hasPortB ? authB.substring(0, colonB) : authB;
  const portA = hasPortA ? parseInt(authA.substring(colonA + 1), 10) : defaultPortForScheme(schemeA);
  const portB = hasPortB ? parseInt(authB.substring(colonB + 1), 10) : defaultPortForScheme(schemeB);
  return schemeA === schemeB && hostA === hostB && portA === portB;
}

export function resolveRedirectLocation(baseUrl: string, location: string): string {
  const loc = location.trim();
  if (/^https?:\/\//i.test(loc)) {
    return loc;
  }
  const originMatch = /^([a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^/?#]+)/.exec(baseUrl.trim());
  if (originMatch === null) {
    return loc;
  }
  const origin = originMatch[1];
  const schemeMatch = /^([a-zA-Z][a-zA-Z0-9+.-]*):/.exec(baseUrl.trim());
  if (loc.startsWith('//') && schemeMatch !== null) {
    return `${schemeMatch[1]}:${loc}`;
  }
  if (loc.startsWith('/')) {
    return `${origin}${loc}`;
  }
  const slashIdx = baseUrl.lastIndexOf('/');
  const schemeEnd = baseUrl.indexOf('://');
  if (slashIdx > schemeEnd + 2) {
    return `${baseUrl.substring(0, slashIdx + 1)}${loc}`;
  }
  return `${origin}/${loc}`;
}

function isRedirectStatus(code: number): boolean {
  return code === 301 || code === 302 || code === 307 || code === 308;
}

function extractHeaderCaseInsensitive(headers: Record<string, string> | undefined, name: string): string {
  if (headers === undefined) {
    return '';
  }
  const lower = name.toLowerCase();
  const keys = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      return headers[keys[i]].trim();
    }
  }
  return '';
}

function cloneHeadersWithoutAuth(headers: Record<string, string>): Record<string, string> {
  const next: Record<string, string> = {};
  const keys = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i];
    if (k.toLowerCase() !== 'authorization') {
      next[k] = headers[k];
    }
  }
  return next;
}

function copyHeaders(headers: Record<string, string>): Record<string, string> {
  const next: Record<string, string> = {};
  const keys = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i];
    next[k] = headers[k];
  }
  return next;
}

/**
 * HarmonyOS `@kit.NetworkKit` HTTP transport (async, never blocks UI thread).
 * Manually follows 301/302/307/308 redirects to preserve WebDAV verbs while stripping
 * `Authorization` on cross-origin redirects.
 */
export class HarmonyHttpWebDavTransport implements WebDavTransport {
  private readonly connectTimeoutMs: number;
  private readonly readTimeoutMs: number;

  constructor(connectTimeoutMs: number = 10000, readTimeoutMs: number = 15000) {
    this.connectTimeoutMs = connectTimeoutMs;
    this.readTimeoutMs = readTimeoutMs;
  }

  private async executeSingle(request: WebDavHttpRequest): Promise<WebDavHttpResponse> {
    const httpRequest = http.createHttp();
    try {
      const reqHeaders = copyHeaders(request.headers);
      if (request.method.toUpperCase() === 'MKCOL' && (request.body === undefined || request.body === null)) {
        reqHeaders['Content-Length'] = '0';
      }
      const options: http.HttpRequestOptions = {
        method: request.method as http.RequestMethod,
        header: reqHeaders,
        connectTimeout: this.connectTimeoutMs,
        readTimeout: this.readTimeoutMs,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
      };
      if (request.body !== undefined && request.body !== null) {
        const copy = new Uint8Array(request.body.length);
        copy.set(request.body, 0);
        options.extraData = copy.buffer;
      }

      const response = await httpRequest.request(request.url, options);
      let bodyBytes = new Uint8Array(0);
      if (response.result instanceof ArrayBuffer) {
        bodyBytes = new Uint8Array(response.result);
      } else if (typeof response.result === 'string') {
        bodyBytes = utf8Encode(response.result);
      }
      const respHeaders: Record<string, string> = {};
      if (response.header !== undefined && response.header !== null && typeof response.header === 'object') {
        const rawHeader = response.header as Record<string, Object>;
        const keys = Object.keys(rawHeader);
        for (let i = 0; i < keys.length; i++) {
          const k = keys[i];
          const v = rawHeader[k];
          if (v !== undefined && v !== null) {
            respHeaders[k] = `${v}`;
          }
        }
      }
      return {
        statusCode: response.responseCode,
        body: bodyBytes,
        headers: respHeaders,
      };
    } finally {
      httpRequest.destroy();
    }
  }

  async execute(request: WebDavHttpRequest): Promise<WebDavHttpResponse> {
    let currentUrl = request.url;
    let currentHeaders = copyHeaders(request.headers);
    let redirects = 0;
    while (true) {
      const resp = await this.executeSingle({
        method: request.method,
        url: currentUrl,
        headers: currentHeaders,
        body: request.body,
      });
      if (isRedirectStatus(resp.statusCode) && redirects < MAX_REDIRECTS) {
        const location = extractHeaderCaseInsensitive(resp.headers, 'location');
        if (location.length > 0) {
          const resolved = resolveRedirectLocation(currentUrl, location);
          if (resolved.length > 0 && resolved !== currentUrl) {
            if (!isSameWebDavOrigin(currentUrl, resolved)) {
              currentHeaders = cloneHeadersWithoutAuth(currentHeaders);
            }
            currentUrl = resolved;
            redirects += 1;
            continue;
          }
        }
      }
      return resp;
    }
  }
}

export function parsePropfindHrefs(xml: string): string[] {
  const regex = /<(?:[A-Za-z0-9_-]+:)?href(?:\s+[^>]*)?>([^<]+)<\/(?:[A-Za-z0-9_-]+:)?href>/gi;
  const hrefs: string[] = [];
  let match = regex.exec(xml);
  while (match !== null) {
    const value = match[1].trim();
    if (value.length > 0) {
      hrefs.push(value);
    }
    match = regex.exec(xml);
  }
  return hrefs;
}

function extractTopLevelFolderName(rawHref: string): string | null {
  let pathOnly = rawHref;
  const schemeIdx = pathOnly.indexOf('://');
  if (schemeIdx >= 0) {
    const after = pathOnly.substring(schemeIdx + 3);
    const slashIdx = after.indexOf('/');
    pathOnly = slashIdx >= 0 ? after.substring(slashIdx) : '';
  }
  const trimmed = pathOnly.replace(/^\/+/, '').replace(/\/+$/, '');
  if (trimmed.length === 0 || trimmed.indexOf('/') >= 0) {
    return null;
  }
  let decoded = trimmed;
  try {
    decoded = decodeURIComponent(trimmed.replace(/\+/g, '%2B')).trim();
  } catch {
    decoded = trimmed;
  }
  return decoded.length > 0 ? decoded : null;
}

export function parsePropfindCollections(xml: string): string[] {
  const blockRegex = /<(?:[A-Za-z0-9_-]+:)?response(?:\s+[^>]*)?>([\s\S]*?)<\/(?:[A-Za-z0-9_-]+:)?response>/gi;
  const resourceTypeRegex = /<(?:[A-Za-z0-9_-]+:)?resourcetype(?:\s+[^>]*)?(?:\/?>)/i;
  const collectionRegex = /<(?:[A-Za-z0-9_-]+:)?collection(?:\s+[^>]*)?(?:\/>|>)/i;
  const hrefRegex = /<(?:[A-Za-z0-9_-]+:)?href(?:\s+[^>]*)?>([^<]+)<\/(?:[A-Za-z0-9_-]+:)?href>/i;
  const out: string[] = [];
  let foundBlock = false;
  let blockMatch = blockRegex.exec(xml);
  while (blockMatch !== null) {
    foundBlock = true;
    const content = blockMatch[1];
    const hasResourceType = resourceTypeRegex.test(content);
    if (!hasResourceType || collectionRegex.test(content)) {
      const hm = hrefRegex.exec(content);
      if (hm !== null) {
        const folder = extractTopLevelFolderName(hm[1].trim());
        if (folder !== null && out.indexOf(folder) < 0) {
          out.push(folder);
        }
      }
    }
    blockMatch = blockRegex.exec(xml);
  }
  if (!foundBlock) {
    const hrefs = parsePropfindHrefs(xml);
    for (let i = 0; i < hrefs.length; i++) {
      const folder = extractTopLevelFolderName(hrefs[i]);
      if (folder !== null && out.indexOf(folder) < 0) {
        out.push(folder);
      }
    }
  }
  return out;
}

/**
 * Standard WebDAV client supporting PROPFIND (Depth 0/1 + multi-namespace XML),
 * strict RFC 4918 MKCOL (trailing-slash retry + XML PROPFIND collection verification +
 * NAS root shared-folder discovery), GET (404 -> null), PUT (UTF-8 JSON), and probeConnection.
 */
export class StandardWebDavClient implements WebDavClient {
  private readonly config: WebDavConfig;
  private readonly transport: WebDavTransport;
  private lastError: string | null = null;

  constructor(
    config: WebDavConfig,
    transport: WebDavTransport = new HarmonyHttpWebDavTransport()
  ) {
    this.config = config;
    this.transport = transport;
  }

  lastErrorMessage(): string | null {
    return this.lastError;
  }

  private baseHeaders(): Record<string, string> {
    const headers: Record<string, string> = {};
    headers['Authorization'] = encodeBasicAuthHeader(this.config.username, this.config.password);
    headers['User-Agent'] = 'OmniReader/1.1 (HarmonyOS)';
    return headers;
  }

  async propfind(remotePath: string, depth: number = 1): Promise<string[]> {
    const headers = this.baseHeaders();
    headers['Depth'] = `${depth}`;
    headers['Content-Type'] = 'application/xml; charset=utf-8';
    const resp = await this.transport.execute({
      method: 'PROPFIND',
      url: buildWebDavUrl(this.config.baseUrl, remotePath),
      headers: headers,
      body: utf8Encode(PROPFIND_XML),
    });
    if (resp.statusCode === 404) {
      return [];
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new Error(`PROPFIND failed with HTTP ${resp.statusCode}`);
    }
    return parsePropfindHrefs(decodeUtf8BytesSafe(resp.body));
  }

  async discoverRootFolders(): Promise<string[]> {
    const headers = this.baseHeaders();
    headers['Depth'] = '1';
    headers['Content-Type'] = 'application/xml; charset=utf-8';
    const resp = await this.transport.execute({
      method: 'PROPFIND',
      url: buildWebDavUrl(this.config.baseUrl, ''),
      headers: headers,
      body: utf8Encode(PROPFIND_XML),
    });
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return [];
    }
    return parsePropfindCollections(decodeUtf8BytesSafe(resp.body));
  }

  async get(remotePath: string): Promise<Uint8Array | null> {
    const resp = await this.transport.execute({
      method: 'GET',
      url: buildWebDavUrl(this.config.baseUrl, remotePath),
      headers: this.baseHeaders(),
    });
    if (resp.statusCode === 404) {
      return null;
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new Error(`GET failed with HTTP ${resp.statusCode}`);
    }
    return resp.body;
  }

  async put(remotePath: string, payload: Uint8Array): Promise<boolean> {
    const headers = this.baseHeaders();
    headers['Content-Type'] = WEBDAV_CONTENT_TYPE_JSON;
    const resp = await this.transport.execute({
      method: 'PUT',
      url: buildWebDavUrl(this.config.baseUrl, remotePath),
      headers: headers,
      body: payload,
    });
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      this.lastError = `HTTP ${resp.statusCode}`;
      return false;
    }
    this.lastError = null;
    return true;
  }

  private isMkcolSuccess(code: number): boolean {
    return code === 200 || code === 201 || code === 204;
  }

  private isMkcolCheckExistsCode(code: number): boolean {
    return code === 403 || code === 405 || code === 409 || code === 500;
  }

  private async collectionExists(remotePath: string): Promise<boolean> {
    try {
      const url = `${buildWebDavUrl(this.config.baseUrl, remotePath).replace(/\/+$/, '')}/`;
      const headers = this.baseHeaders();
      headers['Depth'] = '0';
      headers['Content-Type'] = 'application/xml; charset=utf-8';
      const resp = await this.transport.execute({
        method: 'PROPFIND',
        url: url,
        headers: headers,
        body: utf8Encode(PROPFIND_XML),
      });
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return false;
      }
      const xml = decodeUtf8BytesSafe(resp.body).trim();
      if (xml.length === 0) {
        return true;
      }
      const resourceTypeRegex = /<(?:[A-Za-z0-9_-]+:)?resourcetype(?:\s+[^>]*)?(?:\/?>)/i;
      const collectionRegex = /<(?:[A-Za-z0-9_-]+:)?collection(?:\s+[^>]*)?(?:\/>|>)/i;
      return resourceTypeRegex.test(xml) ? collectionRegex.test(xml) : true;
    } catch {
      return false;
    }
  }

  private hasBaseUrlSubpath(): boolean {
    const trimmed = this.config.baseUrl.trim();
    const schemeIdx = trimmed.indexOf('://');
    const afterScheme = schemeIdx >= 0 ? trimmed.substring(schemeIdx + 3) : trimmed;
    const slashIdx = afterScheme.indexOf('/');
    if (slashIdx < 0) {
      return false;
    }
    const pathPart = afterScheme.substring(slashIdx + 1).replace(/\/+$/, '');
    return pathPart.length > 0;
  }

  private async buildMkcolFailureDiagnostic(statusCode: number): Promise<string> {
    if (!this.hasBaseUrlSubpath() && this.isMkcolCheckExistsCode(statusCode)) {
      try {
        const folders = await this.discoverRootFolders();
        if (folders.length > 0) {
          const examples = folders.slice(0, 3).map((f: string): string => `/${f}`).join(' 或 ');
          return `HTTP ${statusCode}（NAS 根目录不可建目录，请在服务器地址后加共享文件夹，如 ${examples}）`;
        }
      } catch {
        // Fallback to generic root guidance
      }
      return `HTTP ${statusCode}（服务器根目录不可建目录，请在地址后加共享文件夹路径，如 /home 或 /books）`;
    }
    if (statusCode === 301 || statusCode === 302 || statusCode === 307 || statusCode === 308) {
      return `HTTP ${statusCode}（重定向未完成，请检查服务器地址是否完整或协议是否正确）`;
    }
    if (statusCode === 401) {
      return 'HTTP 401（账号或应用密码错误）';
    }
    if (statusCode === 403) {
      return 'HTTP 403（账号无该目录写入权限，请检查共享文件夹与 WebDAV 权限）';
    }
    if (statusCode === 405) {
      return 'HTTP 405（目标路径不支持创建目录，请确认填写的是有写入权限的目录）';
    }
    if (statusCode === 409) {
      return 'HTTP 409（父目录不存在，请先在网盘/NAS 中创建基础目录）';
    }
    return `HTTP ${statusCode}`;
  }

  async mkcol(remotePath: string): Promise<boolean> {
    const baseUrlNoSlash = buildWebDavUrl(this.config.baseUrl, remotePath);
    const headers = this.baseHeaders();
    headers['Content-Length'] = '0';
    const resp = await this.transport.execute({
      method: 'MKCOL',
      url: baseUrlNoSlash,
      headers: headers,
    });
    if (this.isMkcolSuccess(resp.statusCode)) {
      this.lastError = null;
      return true;
    }
    const withSlash = `${baseUrlNoSlash.replace(/\/+$/, '')}/`;
    let finalStatus = resp.statusCode;
    if (withSlash !== baseUrlNoSlash) {
      try {
        const retryResp = await this.transport.execute({
          method: 'MKCOL',
          url: withSlash,
          headers: headers,
        });
        finalStatus = retryResp.statusCode;
        if (this.isMkcolSuccess(retryResp.statusCode)) {
          this.lastError = null;
          return true;
        }
      } catch {
        // Keep original status
      }
    }
    if (this.isMkcolCheckExistsCode(finalStatus) && await this.collectionExists(remotePath)) {
      this.lastError = null;
      return true;
    }
    this.lastError = await this.buildMkcolFailureDiagnostic(finalStatus);
    return false;
  }

  async ensureDirectories(segments: string[] = WEBDAV_DIRECTORY_SEGMENTS): Promise<boolean> {
    let current = '';
    for (let i = 0; i < segments.length; i++) {
      current = current.length === 0 ? segments[i] : `${current}/${segments[i]}`;
      const ok = await this.mkcol(current);
      if (!ok) {
        return false;
      }
    }
    return true;
  }

  async testConnection(): Promise<boolean> {
    const headers = this.baseHeaders();
    headers['Depth'] = '0';
    headers['Content-Type'] = 'application/xml; charset=utf-8';
    const resp = await this.transport.execute({
      method: 'PROPFIND',
      url: buildWebDavUrl(this.config.baseUrl, ''),
      headers: headers,
      body: utf8Encode(PROPFIND_XML),
    });
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      if (resp.statusCode === 401) {
        this.lastError = 'HTTP 401（账号或应用密码错误）';
      } else if (resp.statusCode === 403) {
        this.lastError = 'HTTP 403（无访问权限）';
      } else if (resp.statusCode === 404) {
        this.lastError = 'HTTP 404（路径不存在）';
      } else {
        this.lastError = `HTTP ${resp.statusCode}`;
      }
      return false;
    }
    this.lastError = null;
    return true;
  }

  async probeConnection(): Promise<WebDavProbeResult> {
    const ok = await this.testConnection();
    if (!ok) {
      const detail = this.lastError !== null && this.lastError.length > 0 ? ` [${this.lastError}]` : '';
      return {
        connected: false,
        needsSubpath: false,
        writable: false,
        folders: [],
        message: `连接失败，请检查地址与账号${detail}`,
      };
    }
    const hasSubpath = this.hasBaseUrlSubpath();
    const dirOk = await this.ensureDirectories();
    if (dirOk) {
      return {
        connected: true,
        needsSubpath: false,
        writable: true,
        folders: [],
        message: '连接成功，目录可正常读写',
      };
    }
    const errDetail = this.lastError;
    if (!hasSubpath) {
      let folders: string[] = [];
      try {
        folders = await this.discoverRootFolders();
      } catch {
        folders = [];
      }
      return {
        connected: true,
        needsSubpath: true,
        writable: false,
        folders: folders,
        message: folders.length > 0
          ? '已连通，请选择下方共享文件夹作为同步目录'
          : '已连通，但根目录不可写，请在地址后补充共享文件夹路径',
      };
    }
    const suffix = errDetail !== null && errDetail.length > 0 ? ` [${errDetail}]` : '';
    return {
      connected: true,
      needsSubpath: false,
      writable: false,
      folders: [],
      message: `已连通，但无法创建同步目录${suffix}`,
    };
  }
}
