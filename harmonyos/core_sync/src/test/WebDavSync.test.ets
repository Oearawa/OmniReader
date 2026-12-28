import { describe, it, expect } from '@ohos/hypium';
import {
  SyncRecord,
  decodeSyncRecord,
  encodeSyncRecord,
  resolveTxtAnchor,
  utf8Encode,
} from 'core_model';
import {
  InMemoryCredentialStore,
  StandardWebDavClient,
  SyncCoordinator,
  WEBDAV_PROGRESS_PREFIX,
  WebDavConfig,
  WebDavHttpRequest,
  WebDavHttpResponse,
  WebDavTransport,
  buildWebDavProgressPath,
  decodeUtf8BytesSafe,
} from '../../Index';

class FakeWebDavTransport implements WebDavTransport {
  readonly collections: Set<string> = new Set<string>();
  readonly files: Map<string, Uint8Array> = new Map<string, Uint8Array>();
  readonly recordedRequests: WebDavHttpRequest[] = [];

  async execute(request: WebDavHttpRequest): Promise<WebDavHttpResponse> {
    this.recordedRequests.push(request);
    const normalizedUrl = request.url.replace(/\/+$/, '');
    const method = request.method.toUpperCase();

    if (method === 'MKCOL') {
      if (this.collections.has(normalizedUrl)) {
        return { statusCode: 405, body: new Uint8Array(0) };
      }
      this.collections.add(normalizedUrl);
      return { statusCode: 201, body: new Uint8Array(0) };
    }
    if (method === 'PUT') {
      this.files.set(normalizedUrl, request.body ?? new Uint8Array(0));
      return { statusCode: 201, body: new Uint8Array(0) };
    }
    if (method === 'GET') {
      const data = this.files.get(normalizedUrl);
      if (data === undefined) {
        return { statusCode: 404, body: new Uint8Array(0) };
      }
      return { statusCode: 200, body: data };
    }
    if (method === 'PROPFIND') {
      let xml = '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:" xmlns:lp1="DAV:">';
      xml += '<D:response><d:href>/dav/</d:href></D:response>';
      this.files.forEach((_val: Uint8Array, key: string) => {
        xml += `<D:response><lp1:href>${key}</lp1:href></D:response>`;
      });
      xml += '</D:multistatus>';
      return { statusCode: 207, body: utf8Encode(xml) };
    }
    return { statusCode: 400, body: new Uint8Array(0) };
  }
}

function createSampleConfig(): WebDavConfig {
  return {
    baseUrl: 'https://dav.example.test/remote.php/dav/files/alice/',
    username: 'alice',
    password: 'app-password-123',
    deviceId: 'harmony-matepad-pro',
    deviceName: 'MatePad Pro 13.2',
  };
}

export default function webDavSyncTest(): void {
  describe('WebDavSyncTest', () => {
    it('webDavClient_handlesMkcolPropfindGetPutAndBasicAuth', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);

      expect(await client.testConnection()).assertTrue();
      expect(transport.recordedRequests[0].headers['Authorization']).assertEqual(
        'Basic YWxpY2U6YXBwLXBhc3N3b3JkLTEyMw=='
      );

      // Step-by-step MKCOL (201)
      expect(await client.ensureDirectories()).assertTrue();
      const mkcolUrls: string[] = [];
      for (let i = 0; i < transport.recordedRequests.length; i++) {
        if (transport.recordedRequests[i].method === 'MKCOL') {
          mkcolUrls.push(transport.recordedRequests[i].url);
        }
      }
      expect(mkcolUrls.length).assertEqual(3);
      expect(mkcolUrls[0]).assertEqual('https://dav.example.test/remote.php/dav/files/alice/omni-reader');
      expect(mkcolUrls[1]).assertEqual('https://dav.example.test/remote.php/dav/files/alice/omni-reader/v1');
      expect(mkcolUrls[2]).assertEqual('https://dav.example.test/remote.php/dav/files/alice/omni-reader/v1/progress');

      // Second ensureDirectories gets 405 (already exists) and succeeds
      expect(await client.ensureDirectories()).assertTrue();

      const bookId = 'local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845';
      const relPath = buildWebDavProgressPath(bookId);
      expect(relPath).assertEqual(
        'omni-reader/v1/progress/local_1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845.json'
      );

      // 404 returns null
      expect(await client.get(relPath)).assertEqual(null);

      // PUT + GET + PROPFIND multi-namespace XML
      expect(await client.put(relPath, utf8Encode('{"ok":true}'))).assertTrue();
      const fetched = await client.get(relPath);
      expect(fetched !== null).assertTrue();
      expect(decodeUtf8BytesSafe(fetched as Uint8Array)).assertEqual('{"ok":true}');

      const hrefs = await client.propfind(WEBDAV_PROGRESS_PREFIX, 1);
      expect(hrefs.length >= 2).assertTrue();
    });

    it('syncCoordinator_firstSync404PushesLocalRecord', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);
      const coordinator = new SyncCoordinator(client);

      const local: SyncRecord = {
        schemaVersion: 1,
        bookId: 'local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845',
        bookTitle: '斗破苍穹',
        bookAuthor: '天蚕土豆',
        format: 'TXT',
        deviceId: 'harmony-matepad-pro',
        deviceName: 'MatePad Pro 13.2',
        platform: 'HARMONYOS',
        updatedAt: 1730000100000,
        locator: {
          format: 'TXT',
          progressRatio: 0.12,
          chapterIndex: 0,
          chapterTitle: '第一章 陨落的天才',
          charOffset: 42,
          anchorText: '萧炎微微点头',
        },
      };

      const outcome = await coordinator.syncBook(local);
      expect(outcome.type).assertEqual('PUSHED_LOCAL');

      const remoteBytes = await client.get(buildWebDavProgressPath(local.bookId));
      expect(remoteBytes !== null).assertTrue();
      const decoded = decodeSyncRecord(decodeUtf8BytesSafe(remoteBytes as Uint8Array));
      expect(decoded.bookId).assertEqual(local.bookId);
      expect(decoded.deviceId).assertEqual('harmony-matepad-pro');
      expect(decoded.locator.charOffset).assertEqual(42);
    });

    it('syncCoordinator_otherDeviceNewerPromptsWithoutOverwriting_andAnchorFallbackRecoversOffset', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);
      const coordinator = new SyncCoordinator(client);

      const bookId = 'local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845';
      const chapterText =
        '第一章 陨落的天才\n' +
        '【本地修订版多出一段前缀】清晨的微风拂过青石板路，远处的钟声缓缓回荡在山谷之间。\n' +
        '萧炎微微点头，目光扫过桌面上的黑色古戒，心中思绪万千。\n';
      const remoteAnchor = '萧炎微微点头，目光扫过桌面';

      const remoteRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '斗破苍穹',
        bookAuthor: '天蚕土豆',
        format: 'TXT',
        deviceId: 'android-pixel-9',
        deviceName: 'Pixel 9 Pro',
        platform: 'ANDROID',
        updatedAt: 1730000900000,
        locator: {
          format: 'TXT',
          progressRatio: 0.65,
          chapterIndex: 0,
          chapterTitle: '第一章 陨落的天才',
          charOffset: 42,
          anchorText: remoteAnchor,
        },
      };

      await client.ensureDirectories();
      await client.put(buildWebDavProgressPath(bookId), utf8Encode(encodeSyncRecord(remoteRecord)));

      const localRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '斗破苍穹',
        bookAuthor: '天蚕土豆',
        format: 'TXT',
        deviceId: 'harmony-matepad-pro',
        deviceName: 'MatePad Pro 13.2',
        platform: 'HARMONYOS',
        updatedAt: 1730000200000,
        locator: {
          format: 'TXT',
          progressRatio: 0.0,
          chapterIndex: 0,
          chapterTitle: '第一章 陨落的天才',
          charOffset: 0,
          anchorText: '第一章 陨落的天才',
        },
      };

      const outcome = await coordinator.syncBook(localRecord);
      expect(outcome.type).assertEqual('PROMPT_REMOTE_JUMP');
      expect(outcome.deviceName).assertEqual('Pixel 9 Pro');
      expect(outcome.chapterTitle).assertEqual('第一章 陨落的天才');

      // When user clicks Jump, TXT anchor fallback recovers the exact shifted offset
      const resolved = resolveTxtAnchor(
        chapterText,
        outcome.locator?.charOffset ?? 0,
        outcome.locator?.anchorText ?? null
      );
      expect(resolved.matchType).assertEqual('window');
      expect(resolved.resolvedOffset).assertEqual(chapterText.indexOf(remoteAnchor));

      // Verify InMemoryCredentialStore round-trip
      const store = new InMemoryCredentialStore();
      expect(await store.load()).assertEqual(null);
      await store.save(createSampleConfig());
      const loaded = await store.load();
      expect(loaded?.username).assertEqual('alice');
      await store.clear();
      expect(await store.load()).assertEqual(null);
    });

    it('syncCoordinator_pdfConflictPromptsJumpWithExactPageAndScrollY', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);
      const coordinator = new SyncCoordinator(client);

      const bookId = 'local:01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950';
      const remoteRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '深入理解计算机系统',
        bookAuthor: 'Randal E. Bryant',
        format: 'PDF',
        deviceId: 'android-pixel-9',
        deviceName: 'Pixel 9 Pro',
        platform: 'ANDROID',
        updatedAt: 1730000900000,
        locator: {
          format: 'PDF',
          progressRatio: 0.54,
          pageIndex: 108,
          scrollYRatio: 0.42,
        },
      };
      await client.ensureDirectories();
      await client.put(buildWebDavProgressPath(bookId), utf8Encode(encodeSyncRecord(remoteRecord)));

      const localRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '深入理解计算机系统',
        bookAuthor: 'Randal E. Bryant',
        format: 'PDF',
        deviceId: 'harmony-matepad-pro',
        deviceName: 'MatePad Pro 13.2',
        platform: 'HARMONYOS',
        updatedAt: 1730000200000,
        locator: {
          format: 'PDF',
          progressRatio: 0.05,
          pageIndex: 10,
          scrollYRatio: 0.1,
        },
      };

      const outcome = await coordinator.syncBook(localRecord, bookId);
      expect(outcome.type).assertEqual('PROMPT_REMOTE_JUMP');
      expect(outcome.deviceName).assertEqual('Pixel 9 Pro');
      expect(outcome.locator?.pageIndex).assertEqual(108);
      expect(outcome.locator?.scrollYRatio).assertEqual(0.42);
    });

    it('syncCoordinator_epubCfiConflictPromptsJumpWithExactCfi', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);
      const coordinator = new SyncCoordinator(client);

      const bookId = 'local:7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198';
      const remoteCfi = 'epubcfi(/6/4[c2]!/4/2/8/1:14)';
      const remoteRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '三体',
        bookAuthor: '刘慈欣',
        format: 'EPUB',
        deviceId: 'android-pixel-9',
        deviceName: 'Pixel 9 Pro',
        platform: 'ANDROID',
        updatedAt: 1730000900000,
        locator: {
          format: 'EPUB',
          progressRatio: 0.75,
          chapterIndex: 1,
          chapterTitle: '第二章 台球',
          epubCfi: remoteCfi,
        },
      };
      await client.ensureDirectories();
      await client.put(buildWebDavProgressPath(bookId), utf8Encode(encodeSyncRecord(remoteRecord)));

      const localRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '三体',
        bookAuthor: '刘慈欣',
        format: 'EPUB',
        deviceId: 'harmony-matepad-pro',
        deviceName: 'MatePad Pro 13.2',
        platform: 'HARMONYOS',
        updatedAt: 1730000200000,
        locator: {
          format: 'EPUB',
          progressRatio: 0.1,
          chapterIndex: 0,
          chapterTitle: '第一章 科学边界',
          epubCfi: 'epubcfi(/6/2[c1]!/4/2/1:0)',
        },
      };

      const outcome = await coordinator.syncBook(localRecord, bookId);
      expect(outcome.type).assertEqual('PROMPT_REMOTE_JUMP');
      expect(outcome.deviceName).assertEqual('Pixel 9 Pro');
      expect(outcome.locator?.epubCfi).assertEqual(remoteCfi);
    });

    it('syncCoordinator_unreadLocalNullAppliesRemoteSilentlyAndOfflineReturnsError', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);
      const coordinator = new SyncCoordinator(client);
      const bookId = 'local:4a90b6cd4906da462bc724b6bc5a39d9c862403c6c0aff1930dc90f46fe3e44f';
      const remoteCfi = 'epubcfi(/6/14!/4/2,/80/1:0,/84/1:12)';

      await client.ensureDirectories();
      await client.put(
        buildWebDavProgressPath(bookId),
        utf8Encode(
          encodeSyncRecord({
            schemaVersion: 1,
            bookId: bookId,
            bookTitle: '龙族',
            bookAuthor: '江南',
            format: 'EPUB',
            deviceId: 'android-phone',
            deviceName: 'Android Phone',
            platform: 'ANDROID',
            updatedAt: 1730000500000,
            locator: {
              format: 'EPUB',
              progressRatio: 0.04,
              chapterIndex: 6,
              chapterTitle: '序章 白帝城',
              epubCfi: remoteCfi,
            },
          })
        )
      );

      const unreadOutcome = await coordinator.syncBook(null, bookId);
      expect(unreadOutcome.type).assertEqual('APPLIED_REMOTE_SILENT');
      expect(unreadOutcome.locator?.epubCfi).assertEqual(remoteCfi);

      // Offline / transport error must return ERROR gracefully without throwing
      const offlineCoord = new SyncCoordinator(new StandardWebDavClient(createSampleConfig(), new OfflineWebDavTransport()));
      const offlineOutcome = await offlineCoord.syncBook(null, bookId);
      expect(offlineOutcome.type).assertEqual('ERROR');
    });

    it('syncCoordinator_corruptRemoteJsonReturnsErrorWithoutOverwritingCloud', 0, async () => {
      const transport = new FakeWebDavTransport();
      const client = new StandardWebDavClient(createSampleConfig(), transport);
      const coordinator = new SyncCoordinator(client);
      const bookId = 'local:corrupt_guard_hm_001';
      const remotePath = buildWebDavProgressPath(bookId);
      await client.ensureDirectories();
      await client.put(remotePath, utf8Encode('{corrupt json'));

      const localRecord: SyncRecord = {
        schemaVersion: 1,
        bookId: bookId,
        bookTitle: '三体',
        bookAuthor: '刘慈欣',
        format: 'TXT',
        deviceId: 'harmony-test',
        deviceName: 'Harmony Test',
        platform: 'HARMONYOS',
        updatedAt: 1730009999000,
        locator: {
          format: 'TXT',
          progressRatio: 0.3,
          chapterIndex: 1,
          charOffset: 10,
        },
      };
      const outcome = await coordinator.syncBook(localRecord);
      expect(outcome.type).assertEqual('ERROR');
      const afterBytes = await client.get(remotePath);
      expect(afterBytes !== null).assertTrue();
      let afterText = '';
      if (afterBytes !== null) {
        for (let i = 0; i < afterBytes.length; i++) {
          afterText += String.fromCharCode(afterBytes[i]);
        }
      }
      expect(afterText).assertEqual('{corrupt json');
    });
  });
}

class OfflineWebDavTransport implements WebDavTransport {
  async execute(_req: WebDavHttpRequest): Promise<WebDavHttpResponse> {
    throw new Error('ECONNREFUSED');
  }
}
