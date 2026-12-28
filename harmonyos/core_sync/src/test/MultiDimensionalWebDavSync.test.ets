import { describe, it, expect } from '@ohos/hypium';
import {
  BookBookmarkRecord,
  HighlightNoteRecord,
  ReaderSettings,
  ReadingSessionRecord,
  createDefaultReaderSettings,
} from 'core_model';
import {
  StandardWebDavClient,
  SyncCoordinator,
  WebDavConfig,
  WebDavHttpRequest,
  WebDavHttpResponse,
  WebDavTransport,
} from '../../Index';

class MockMultiDimTransport implements WebDavTransport {
  readonly collections: Set<string> = new Set<string>();
  readonly files: Map<string, Uint8Array> = new Map<string, Uint8Array>();
  failPathSubstring: string = '';

  async execute(request: WebDavHttpRequest): Promise<WebDavHttpResponse> {
    const url = request.url.replace(/\/+$/, '');
    if (this.failPathSubstring.length > 0 && url.indexOf(this.failPathSubstring) >= 0) {
      return { statusCode: 503, body: new Uint8Array(0) };
    }
    const method = request.method.toUpperCase();
    if (method === 'MKCOL') {
      this.collections.add(url);
      return { statusCode: 201, body: new Uint8Array(0) };
    }
    if (method === 'PUT') {
      this.files.set(url, request.body ?? new Uint8Array(0));
      return { statusCode: 201, body: new Uint8Array(0) };
    }
    if (method === 'GET') {
      const data = this.files.get(url);
      if (data === undefined) {
        return { statusCode: 404, body: new Uint8Array(0) };
      }
      return { statusCode: 200, body: data };
    }
    if (method === 'PROPFIND') {
      return { statusCode: 207, body: new Uint8Array(0) };
    }
    return { statusCode: 400, body: new Uint8Array(0) };
  }
}

function makeConfig(deviceId: string): WebDavConfig {
  return {
    baseUrl: 'https://dav.example.test/dav',
    username: 'alice',
    password: 'secret',
    deviceId,
    deviceName: deviceId,
  };
}

export default function multiDimensionalWebDavSyncTest(): void {
  describe('MultiDimensionalWebDavSyncTest', () => {
    it('syncBookAnnotations_404Init_and_tombstoneConvergence', 0, async () => {
      const transport = new MockMultiDimTransport();
      const harmonyCoord = new SyncCoordinator(new StandardWebDavClient(makeConfig('harmony-1'), transport));
      const androidCoord = new SyncCoordinator(new StandardWebDavClient(makeConfig('android-1'), transport));

      const localBm: BookBookmarkRecord[] = [
        {
          id: 'bm-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 1,
          chapterTitle: 'Ch1',
          charOffset: 20,
          cfi: null,
          excerpt: 'ex1',
          createdAt: 100,
          updatedAt: 100,
          deleted: false,
        },
        {
          id: 'bm-2',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 2,
          chapterTitle: 'Ch2',
          charOffset: 40,
          cfi: null,
          excerpt: 'ex2',
          createdAt: 200,
          updatedAt: 200,
          deleted: false,
        },
      ];
      const localHl: HighlightNoteRecord[] = [
        {
          id: 'hl-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 1,
          chapterTitle: 'Ch1',
          startCharOffset: 5,
          endCharOffset: 15,
          cfiRange: null,
          quoteText: 'quote1',
          noteText: 'harmony note',
          color: 'blue',
          createdAt: 100,
          updatedAt: 300,
          deleted: false,
        },
      ];

      const initRes = await harmonyCoord.syncBookAnnotations('local:fp1', 'fp1', localBm, localHl, 500);
      expect(initRes.error === undefined).assertTrue();
      expect(initRes.pushedToRemote).assertTrue();
      expect(transport.files.has('https://dav.example.test/dav/omni-reader/v1/annotations/fp1.json')).assertTrue();

      const androidRes = await androidCoord.syncBookAnnotations(
        'local:fp1',
        'fp1',
        [
          {
            id: 'bm-2',
            bookId: 'local:fp1',
            bookFingerprint: 'fp1',
            chapterIndex: 2,
            chapterTitle: 'Ch2',
            charOffset: 40,
            cfi: null,
            excerpt: 'ex2',
            createdAt: 200,
            updatedAt: 450,
            deleted: true,
          },
        ],
        [
          {
            id: 'hl-2',
            bookId: 'local:fp1',
            bookFingerprint: 'fp1',
            chapterIndex: 3,
            chapterTitle: 'Ch3',
            startCharOffset: 0,
            endCharOffset: 10,
            cfiRange: null,
            quoteText: 'quote2',
            noteText: 'android note',
            color: 'green',
            createdAt: 400,
            updatedAt: 400,
            deleted: false,
          },
        ],
        600,
      );
      expect(androidRes.error === undefined).assertTrue();
      expect(androidRes.pushedToRemote).assertTrue();

      const converged = await harmonyCoord.syncBookAnnotations('local:fp1', 'fp1', localBm, localHl, 700);
      expect(converged.pushedToRemote).assertFalse();
      expect(converged.mergedBookmarks[1].deleted).assertTrue();
      expect(converged.mergedHighlights.length).assertEqual(2);
    });

    it('syncReaderSettings_preservesLocalDualColumnMode', 0, async () => {
      const transport = new MockMultiDimTransport();
      const harmonyCoord = new SyncCoordinator(new StandardWebDavClient(makeConfig('harmony-1'), transport));
      const androidCoord = new SyncCoordinator(new StandardWebDavClient(makeConfig('android-1'), transport));

      const base = createDefaultReaderSettings();
      const harmonyLocal: ReaderSettings = {
        schemaVersion: 1,
        theme: 'light',
        fontSizeSp: 18,
        lineHeightMultiplier: base.lineHeightMultiplier,
        letterSpacingEm: base.letterSpacingEm,
        paragraphSpacingDp: base.paragraphSpacingDp,
        pageTurnMode: 'slide',
        dualColumnMode: 'double',
        ttsSpeechRate: 1.0,
        updatedAt: 1000,
      };
      const init = await harmonyCoord.syncReaderSettings(harmonyLocal);
      expect(init.pushedToRemote).assertTrue();

      const androidNewer: ReaderSettings = {
        schemaVersion: 1,
        theme: 'sepia',
        fontSizeSp: 22,
        lineHeightMultiplier: 1.9,
        letterSpacingEm: 0.04,
        paragraphSpacingDp: 12,
        pageTurnMode: 'simulation',
        dualColumnMode: 'single',
        ttsSpeechRate: 1.0,
        fontFamily: 'serif',
        typographyMode: 'purified',
        updatedAt: 2500,
      };
      await androidCoord.syncReaderSettings(androidNewer);

      const pull = await harmonyCoord.syncReaderSettings(harmonyLocal);
      expect(pull.updatedLocal).assertTrue();
      expect(pull.mergedSettings.theme).assertEqual('sepia');
      expect(pull.mergedSettings.fontSizeSp).assertEqual(22);
      expect(pull.mergedSettings.dualColumnMode).assertEqual('double');
      expect(pull.mergedSettings.fontFamily).assertEqual('serif');
    });

    it('syncReadingSessions_dedupsAndIsolatesFailures', 0, async () => {
      const transport = new MockMultiDimTransport();
      const harmonyCoord = new SyncCoordinator(new StandardWebDavClient(makeConfig('harmony-1'), transport));
      const androidCoord = new SyncCoordinator(new StandardWebDavClient(makeConfig('android-1'), transport));

      const localSessions: ReadingSessionRecord[] = [
        {
          sessionId: 's-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          bookTitle: '龙族',
          dateKey: '2026-11-27',
          durationSec: 180,
          startedAt: 1000,
          endedAt: 181000,
          deviceId: 'harmony-1',
        },
      ];
      await harmonyCoord.syncReadingSessions(localSessions, 2000);

      await androidCoord.syncReadingSessions(
        [
          {
            sessionId: 's-1',
            bookId: 'local:fp1',
            bookFingerprint: 'fp1',
            bookTitle: '龙族',
            dateKey: '2026-11-27',
            durationSec: 300,
            startedAt: 1000,
            endedAt: 301000,
            deviceId: 'harmony-1',
          },
          {
            sessionId: 's-2',
            bookId: 'local:fp2',
            bookFingerprint: 'fp2',
            bookTitle: '三体',
            dateKey: '2026-11-27',
            durationSec: 600,
            startedAt: 500000,
            endedAt: 1100000,
            deviceId: 'android-1',
          },
        ],
        3000,
      );

      const pull = await harmonyCoord.syncReadingSessions(localSessions, 4000);
      expect(pull.error === undefined).assertTrue();
      expect(pull.addedDurationSec).assertEqual(720);
      expect(pull.mergedSessions.length).assertEqual(2);

      const repeat = await harmonyCoord.syncReadingSessions(pull.mergedSessions, 5000);
      expect(repeat.addedDurationSec).assertEqual(0);
      expect(repeat.pushedToRemote).assertFalse();

      transport.failPathSubstring = '/stats/';
      const failedStats = await harmonyCoord.syncReadingSessions(pull.mergedSessions, 6000);
      expect(failedStats.error !== undefined).assertTrue();
      const okSettings = await harmonyCoord.syncReaderSettings(createDefaultReaderSettings());
      expect(okSettings.error === undefined).assertTrue();
    });
  });
}
