import { http } from '@kit.NetworkKit';
import { utf8Encode } from 'core_model';
import {
  WEBDAV_CONTENT_TYPE_JSON,
  WEBDAV_DIRECTORY_SEGMENTS,
  WebDavClient,
  WebDavConfig,
  WebDavHttpRequest,
  WebDavHttpResponse,
  WebDavTransport,
  buildWebDavUrl,
  decodeUtf8BytesSafe,
  encodeBasicAuthHeader,
} from './WebDavSyncContract';

/**
 * HarmonyOS `@kit.NetworkKit` HTTP transport (async, never blocks UI thread).
 */
export class HarmonyHttpWebDavTransport implements WebDavTransport {
  private readonly connectTimeoutMs: number;
  private readonly readTimeoutMs: number;

  constructor(connectTimeoutMs: number = 10000, readTimeoutMs: number = 15000) {
    this.connectTimeoutMs = connectTimeoutMs;
    this.readTimeoutMs = readTimeoutMs;
  }

  async execute(request: WebDavHttpRequest): Promise<WebDavHttpResponse> {
    const httpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: request.method as http.RequestMethod,
        header: request.headers,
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
      return {
        statusCode: response.responseCode,
        body: bodyBytes,
      };
    } finally {
      httpRequest.destroy();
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

/**
 * Standard WebDAV client supporting PROPFIND (Depth 0/1 + multi-namespace XML),
 * step-by-step MKCOL (201/405), GET (404 -> null), PUT (UTF-8 JSON), and testConnection.
 */
export class StandardWebDavClient implements WebDavClient {
  private readonly config: WebDavConfig;
  private readonly transport: WebDavTransport;

  constructor(
    config: WebDavConfig,
    transport: WebDavTransport = new HarmonyHttpWebDavTransport()
  ) {
    this.config = config;
    this.transport = transport;
  }

  private baseHeaders(): Record<string, string> {
    const headers: Record<string, string> = {};
    headers['Authorization'] = encodeBasicAuthHeader(this.config.username, this.config.password);
    headers['User-Agent'] = 'OmniReader/0.1 (HarmonyOS)';
    return headers;
  }

  async propfind(remotePath: string, depth: number = 1): Promise<string[]> {
    const headers = this.baseHeaders();
    headers['Depth'] = `${depth}`;
    headers['Content-Type'] = 'application/xml; charset=utf-8';
    const body = utf8Encode(
      '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>'
    );

    const resp = await this.transport.execute({
      method: 'PROPFIND',
      url: buildWebDavUrl(this.config.baseUrl, remotePath),
      headers: headers,
      body: body,
    });
    if (resp.statusCode === 404) {
      return [];
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new Error(`PROPFIND failed with HTTP ${resp.statusCode}`);
    }
    return parsePropfindHrefs(decodeUtf8BytesSafe(resp.body));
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
    return resp.statusCode >= 200 && resp.statusCode < 300;
  }

  async mkcol(remotePath: string): Promise<boolean> {
    const resp = await this.transport.execute({
      method: 'MKCOL',
      url: buildWebDavUrl(this.config.baseUrl, remotePath),
      headers: this.baseHeaders(),
    });
    return (
      resp.statusCode === 200 ||
      resp.statusCode === 201 ||
      resp.statusCode === 204 ||
      resp.statusCode === 301 ||
      resp.statusCode === 405
    );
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
    const resp = await this.transport.execute({
      method: 'PROPFIND',
      url: buildWebDavUrl(this.config.baseUrl, ''),
      headers: headers,
    });
    return resp.statusCode >= 200 && resp.statusCode < 300;
  }
}
