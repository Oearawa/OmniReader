import { connection, socket } from '@kit.NetworkKit';
import { Book, LanTransferRecord, utf8Encode } from 'core_model';
import { SingleImportResult } from '../reader/LocalTxtImporter';
import {
  LAN_MAX_UPLOAD_BYTES,
  LanUploadOutcome,
  ParsedHttpRequestHead,
  buildLanHttpResponse,
  buildLanStatusJson,
  buildLanUploadResultJson,
  indexOfSubarray,
  parseHttpRequestHead,
  parseLanUploadPayload,
  renderLanUploadPageHtml,
  utf8DecodeBytes,
} from './LanTransferHttpCodec';

export interface LanServerState {
  running: boolean;
  host: string;
  port: number;
  serverUrl: string;
  errorMessage: string;
}

export interface LanServerCallbacks {
  importBytes: (displayName: string, mimeType: string, bytes: Uint8Array) => Promise<SingleImportResult>;
  existingBooksProvider: () => Promise<Book[]>;
  onBookImported: (book: Book, isManagedCopy: boolean) => Promise<void>;
  onRecordAdded: (record: LanTransferRecord) => void;
}

function concatUint8Arrays(chunks: Uint8Array[], totalLength: number): Uint8Array {
  const out = new Uint8Array(totalLength);
  let offset = 0;
  for (let i = 0; i < chunks.length; i++) {
    out.set(chunks[i], offset);
    offset += chunks[i].length;
  }
  return out;
}

function isPrivate172(host: string): boolean {
  if (!host.startsWith('172.')) {
    return false;
  }
  const parts = host.split('.');
  if (parts.length < 2) {
    return false;
  }
  const second = Number.parseInt(parts[1], 10);
  return !Number.isNaN(second) && second >= 16 && second <= 31;
}

export function detectHarmonyLanIpv4(): string {
  try {
    const netHandle = connection.getDefaultNetSync();
    const props = connection.getConnectionPropertiesSync(netHandle);
    const addrs = props.linkAddresses;
    let best192 = '';
    let best10 = '';
    let best172 = '';
    let other = '';
    for (let i = 0; i < addrs.length; i++) {
      const ip = (addrs[i].address.address ?? '').trim();
      if (ip.length === 0 || ip.indexOf(':') >= 0 || ip === '127.0.0.1' || ip.startsWith('169.254.')) {
        continue;
      }
      if (ip.startsWith('192.168.') && best192.length === 0) best192 = ip;
      else if (ip.startsWith('10.') && best10.length === 0) best10 = ip;
      else if (isPrivate172(ip) && best172.length === 0) best172 = ip;
      else if (other.length === 0) other = ip;
    }
    if (best192.length > 0) return best192;
    if (best10.length > 0) return best10;
    if (best172.length > 0) return best172;
    if (other.length > 0) return other;
  } catch (_err) {
    // Graceful fallback in emulator / restricted environment
  }
  return '127.0.0.1';
}

class ClientConnectionBuffer {
  chunks: Uint8Array[] = [];
  totalBytes: number = 0;
  head: ParsedHttpRequestHead | null = null;
  headEndOffset: number = -1;
  handled: boolean = false;
  continueSent: boolean = false;
}

export class HarmonyLanTransferServer {
  private readonly callbacks: LanServerCallbacks;
  private server: socket.TCPSocketServer | null = null;
  private startGeneration: number = 0;
  private activeClients: Set<socket.TCPSocketConnection> = new Set<socket.TCPSocketConnection>();
  private records: LanTransferRecord[] = [];
  private state: LanServerState = {
    running: false,
    host: '127.0.0.1',
    port: 0,
    serverUrl: '',
    errorMessage: '',
  };

  constructor(callbacks: LanServerCallbacks) {
    this.callbacks = callbacks;
  }

  getState(): LanServerState {
    return this.state;
  }

  getRecords(): LanTransferRecord[] {
    return this.records.slice();
  }

  async start(preferredStartPort: number = 8088, preferredEndPort: number = 8098): Promise<LanServerState> {
    if (this.state.running && this.server !== null) {
      return this.state;
    }
    const gen = ++this.startGeneration;
    const host = detectHarmonyLanIpv4();
    let boundServer: socket.TCPSocketServer | null = null;
    let boundPort = 0;
    let lastErrMsg = '';

    for (let port = preferredStartPort; port <= preferredEndPort; port++) {
      if (gen !== this.startGeneration) {
        return this.state;
      }
      let candidate: socket.TCPSocketServer | null = null;
      try {
        candidate = socket.constructTCPSocketServerInstance();
        await candidate.listen({ address: '0.0.0.0', port, family: 1 });
        if (gen !== this.startGeneration) {
          try {
            await candidate.close();
          } catch (_e) {
            // ignore
          }
          return this.state;
        }
        boundServer = candidate;
        boundPort = port;
        break;
      } catch (err) {
        if (candidate !== null) {
          try {
            await candidate.close();
          } catch (_e) {
            // ignore
          }
        }
        lastErrMsg = err instanceof Error ? err.message : String(err);
      }
    }

    if (boundServer === null) {
      this.state = {
        running: false,
        host,
        port: 0,
        serverUrl: '',
        errorMessage: lastErrMsg.length > 0
          ? `局域网传书服务启动受限（${lastErrMsg}），请确认网络权限或改用本地导入`
          : '无法绑定局域网端口（8088–8098）',
      };
      return this.state;
    }

    this.server = boundServer;
    this.state = {
      running: true,
      host,
      port: boundPort,
      serverUrl: `http://${host}:${boundPort}`,
      errorMessage: '',
    };

    try {
      boundServer.on('connect', (client: socket.TCPSocketConnection) => {
        this.attachClient(client);
      });
    } catch (_err) {
      // Ignore event hook errors
    }

    return this.state;
  }

  async stop(): Promise<LanServerState> {
    this.startGeneration += 1;
    const active = this.server;
    this.server = null;
    this.activeClients.forEach((client: socket.TCPSocketConnection) => {
      try {
        client.off('message');
        client.off('error');
        client.close();
      } catch (_err) {
        // ignore
      }
    });
    this.activeClients.clear();
    if (active !== null) {
      try {
        active.off('connect');
      } catch (_err) {
        // ignore
      }
      try {
        await active.close();
      } catch (_err) {
        // ignore
      }
    }
    this.state = {
      running: false,
      host: this.state.host,
      port: 0,
      serverUrl: '',
      errorMessage: '',
    };
    return this.state;
  }

  private attachClient(client: socket.TCPSocketConnection): void {
    this.activeClients.add(client);
    const stateBuf = new ClientConnectionBuffer();
    const headMarker = utf8Encode('\r\n\r\n');
    let idleTimerId: number = -1;

    const cleanupClient = (): void => {
      if (idleTimerId >= 0) {
        clearTimeout(idleTimerId);
        idleTimerId = -1;
      }
      stateBuf.chunks = [];
      this.activeClients.delete(client);
    };

    const resetIdleTimer = (): void => {
      if (idleTimerId >= 0) {
        clearTimeout(idleTimerId);
      }
      idleTimerId = setTimeout(() => {
        if (!stateBuf.handled) {
          stateBuf.handled = true;
          cleanupClient();
          try {
            client.off('message');
            client.off('error');
            client.close();
          } catch (_e) {
            // ignore
          }
        }
      }, 60000);
    };
    resetIdleTimer();

    client.on('close', () => {
      cleanupClient();
    });

    client.on('message', (info: socket.SocketMessageInfo) => {
      if (stateBuf.handled) {
        return;
      }
      resetIdleTimer();
      const chunk = new Uint8Array(info.message);
      stateBuf.chunks.push(chunk);
      stateBuf.totalBytes += chunk.length;

      if (stateBuf.head === null) {
        const merged = concatUint8Arrays(stateBuf.chunks, stateBuf.totalBytes);
        const markerIdx = indexOfSubarray(merged, headMarker, 0);
        if (markerIdx < 0) {
          if (stateBuf.totalBytes > 65536) {
            stateBuf.handled = true;
            cleanupClient();
            this.sendAndClose(
              client,
              buildLanHttpResponse(400, 'application/json; charset=utf-8', utf8Encode('{"ok":false,"message":"Header too large"}')),
            );
          }
          return;
        }
        const headText = utf8DecodeBytes(merged.slice(0, markerIdx));
        const parsedHead = parseHttpRequestHead(headText);
        if (parsedHead === null) {
          stateBuf.handled = true;
          cleanupClient();
          this.sendAndClose(
            client,
            buildLanHttpResponse(400, 'application/json; charset=utf-8', utf8Encode('{"ok":false,"message":"Invalid HTTP request"}')),
          );
          return;
        }
        stateBuf.head = parsedHead;
        stateBuf.headEndOffset = markerIdx + headMarker.length;

        if (parsedHead.contentLength > LAN_MAX_UPLOAD_BYTES) {
          stateBuf.handled = true;
          cleanupClient();
          this.sendAndClose(
            client,
            buildLanHttpResponse(413, 'application/json; charset=utf-8', utf8Encode('{"ok":false,"message":"文件超过 200MB 体积上限"}')),
          );
          return;
        }
        const expectHdr = (parsedHead.headers['expect'] ?? '').toLowerCase();
        if (!stateBuf.continueSent && expectHdr.indexOf('100-continue') >= 0) {
          stateBuf.continueSent = true;
          try {
            const cBytes = utf8Encode('HTTP/1.1 100 Continue\r\n\r\n');
            client.send({ data: cBytes.buffer.slice(cBytes.byteOffset, cBytes.byteOffset + cBytes.byteLength) });
          } catch (_err) {
            // ignore
          }
        }
      }

      if (stateBuf.head !== null) {
        const receivedBodyBytes = stateBuf.totalBytes - stateBuf.headEndOffset;
        if (receivedBodyBytes >= stateBuf.head.contentLength) {
          stateBuf.handled = true;
          const allBytes = concatUint8Arrays(stateBuf.chunks, stateBuf.totalBytes);
          // Release raw chunks immediately before body slice to reduce peak memory
          stateBuf.chunks = [];
          if (idleTimerId >= 0) {
            clearTimeout(idleTimerId);
            idleTimerId = -1;
          }
          const bodyBytes = stateBuf.head.contentLength > 0
            ? allBytes.slice(stateBuf.headEndOffset, stateBuf.headEndOffset + stateBuf.head.contentLength)
            : new Uint8Array(0);
          this.dispatchRequest(client, stateBuf.head, bodyBytes).catch(() => {
            cleanupClient();
            this.sendAndClose(
              client,
              buildLanHttpResponse(500, 'application/json; charset=utf-8', utf8Encode('{"ok":false,"message":"服务器处理请求失败"}')),
            );
          });
        }
      }
    });

    client.on('error', () => {
      cleanupClient();
      try {
        client.off('message');
        client.close();
      } catch (_err) {
        // ignore
      }
    });
  }

  private async dispatchRequest(
    client: socket.TCPSocketConnection,
    head: ParsedHttpRequestHead,
    bodyBytes: Uint8Array,
  ): Promise<void> {
    let respBytes: Uint8Array;
    if (head.method === 'OPTIONS') {
      respBytes = buildLanHttpResponse(204, 'text/plain; charset=utf-8', new Uint8Array(0));
    } else if (head.method === 'GET' && (head.path === '/' || head.path === '/index.html')) {
      const html = renderLanUploadPageHtml(this.state.serverUrl);
      respBytes = buildLanHttpResponse(200, 'text/html; charset=utf-8', utf8Encode(html));
    } else if (head.method === 'GET' && head.path === '/api/status') {
      const json = buildLanStatusJson(this.state.running, this.state.serverUrl, this.records);
      respBytes = buildLanHttpResponse(200, 'application/json; charset=utf-8', utf8Encode(json));
    } else if (head.method === 'POST' && (head.path === '/api/upload' || head.path === '/upload')) {
      const outcome = await this.handleUpload(head, bodyBytes);
      const json = buildLanUploadResultJson(outcome);
      respBytes = buildLanHttpResponse(outcome.statusCode, 'application/json; charset=utf-8', utf8Encode(json));
    } else {
      respBytes = buildLanHttpResponse(404, 'application/json; charset=utf-8', utf8Encode('{"ok":false,"message":"Not Found"}'));
    }
    this.sendAndClose(client, respBytes);
  }

  private async handleUpload(head: ParsedHttpRequestHead, bodyBytes: Uint8Array): Promise<LanUploadOutcome> {
    const parsed = parseLanUploadPayload(head, bodyBytes);
    if (!parsed.ok || parsed.file === null) {
      return { statusCode: parsed.statusCode, record: null, message: parsed.message };
    }
    const file = parsed.file;
    const importRes = await this.callbacks.importBytes(file.safeFileName, '', file.bytes);
    const nowMs = Date.now();
    if (importRes.status !== 'SUCCESS') {
      return {
        statusCode: importRes.status === 'UNSUPPORTED' ? 400 : 500,
        record: null,
        message: importRes.reason,
      };
    }
    const imported = importRes.book;
    const existingList = await this.callbacks.existingBooksProvider();
    for (let i = 0; i < existingList.length; i++) {
      const ex = existingList[i];
      const sameHash = (ex.partialHash ?? '').length > 0 && ex.partialHash === imported.partialHash;
      if (ex.bookId === imported.bookId || sameHash) {
        const rec: LanTransferRecord = {
          fileName: file.safeFileName,
          format: file.format,
          sizeBytes: file.bytes.length,
          receivedAt: nowMs,
          bookId: ex.bookId,
          status: 'DUPLICATE',
        };
        this.records = [rec, ...this.records];
        this.callbacks.onRecordAdded(rec);
        return { statusCode: 200, record: rec, message: `书架已存在相同书籍：${ex.title}` };
      }
    }
    await this.callbacks.onBookImported(imported, true);
    const rec: LanTransferRecord = {
      fileName: file.safeFileName,
      format: file.format,
      sizeBytes: file.bytes.length,
      receivedAt: nowMs,
      bookId: imported.bookId,
      status: 'IMPORTED',
    };
    this.records = [rec, ...this.records];
    this.callbacks.onRecordAdded(rec);
    return { statusCode: 201, record: rec, message: `已接收并入架：${imported.title}` };
  }

  private sendAndClose(client: socket.TCPSocketConnection, respBytes: Uint8Array): void {
    const ab = respBytes.buffer.slice(respBytes.byteOffset, respBytes.byteOffset + respBytes.byteLength);
    client.send({ data: ab })
      .then(() => {
        try {
          client.close();
        } catch (_err) {
          // ignore
        }
      })
      .catch(() => {
        try {
          client.close();
        } catch (_err) {
          // ignore
        }
      });
  }
}
