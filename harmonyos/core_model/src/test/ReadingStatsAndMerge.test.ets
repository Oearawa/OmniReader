import { describe, it, expect } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  BookBookmarkRecord,
  HighlightNoteRecord,
  InMemoryPersistenceStore,
  ReaderSettings,
  ReadingSessionRecord,
  ReadingTimerTracker,
  computeReadingStatsSnapshot,
  createDefaultReaderSettings,
  mergeBookmarks,
  mergeHighlightNotes,
  mergeReaderSettings,
  mergeReadingSessions,
} from '../../Index';

export default function readingStatsAndMergeTest(): void {
  describe('ReadingStatsAndMergeTest', () => {
    it('mergeBookmarks_and_mergeHighlightNotes_respectTimestampAndTombstone', 0, () => {
      const localBm: BookBookmarkRecord[] = [
        {
          id: 'bm-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 0,
          chapterTitle: '序章',
          charOffset: 120,
          cfi: null,
          excerpt: '本地旧版本书签',
          createdAt: 1000,
          updatedAt: 1000,
          deleted: false,
        },
        {
          id: 'bm-2',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 2,
          chapterTitle: '第二章',
          charOffset: 40,
          cfi: null,
          excerpt: '同时时间戳未删',
          createdAt: 2000,
          updatedAt: 2000,
          deleted: false,
        },
      ];
      const remoteBm: BookBookmarkRecord[] = [
        {
          id: 'bm-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 0,
          chapterTitle: '序章',
          charOffset: 120,
          cfi: null,
          excerpt: '远端更新后的书签',
          createdAt: 1000,
          updatedAt: 1500,
          deleted: false,
        },
        {
          id: 'bm-2',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 2,
          chapterTitle: '第二章',
          charOffset: 40,
          cfi: null,
          excerpt: '同时时间戳已删',
          createdAt: 2000,
          updatedAt: 2000,
          deleted: true,
        },
        {
          id: 'bm-3',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 1,
          chapterTitle: '第一章',
          charOffset: 300,
          cfi: null,
          excerpt: '远端新增书签',
          createdAt: 1800,
          updatedAt: 1800,
          deleted: false,
        },
      ];
      const mergedBm = mergeBookmarks(localBm, remoteBm);
      expect(mergedBm.length).assertEqual(3);
      expect(mergedBm[0].id).assertEqual('bm-1');
      expect(mergedBm[0].excerpt).assertEqual('远端更新后的书签');
      expect(mergedBm[1].id).assertEqual('bm-3');
      expect(mergedBm[2].id).assertEqual('bm-2');
      expect(mergedBm[2].deleted).assertTrue();

      const localHl: HighlightNoteRecord[] = [
        {
          id: 'hl-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 0,
          chapterTitle: '序章',
          startCharOffset: 10,
          endCharOffset: 25,
          cfiRange: null,
          quoteText: '卡塞尔学院的钟声响起',
          noteText: '本地较晚修改的想法',
          color: 'blue',
          createdAt: 1000,
          updatedAt: 3000,
          deleted: false,
        },
      ];
      const remoteHl: HighlightNoteRecord[] = [
        {
          id: 'hl-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          chapterIndex: 0,
          chapterTitle: '序章',
          startCharOffset: 10,
          endCharOffset: 25,
          cfiRange: null,
          quoteText: '卡塞尔学院的钟声响起',
          noteText: '远端较早的想法',
          color: 'yellow',
          createdAt: 1000,
          updatedAt: 2000,
          deleted: false,
        },
      ];
      const mergedHl = mergeHighlightNotes(localHl, remoteHl);
      expect(mergedHl[0].noteText).assertEqual('本地较晚修改的想法');
      expect(mergedHl[0].color).assertEqual('blue');
    });

    it('mergeReaderSettings_preservesLocalDualColumnMode', 0, () => {
      const base = createDefaultReaderSettings();
      const local: ReaderSettings = {
        schemaVersion: 1,
        theme: base.theme,
        fontSizeSp: 18,
        lineHeightMultiplier: 1.7,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 10,
        pageTurnMode: 'slide',
        dualColumnMode: 'single',
        ttsSpeechRate: 1.0,
        updatedAt: 1000,
      };
      const remote: ReaderSettings = {
        schemaVersion: 1,
        theme: 'sepia',
        fontSizeSp: 21,
        lineHeightMultiplier: 1.9,
        letterSpacingEm: 0.05,
        paragraphSpacingDp: 14,
        pageTurnMode: 'simulation',
        dualColumnMode: 'double',
        ttsSpeechRate: 1.2,
        fontFamily: 'serif',
        typographyMode: 'purified',
        updatedAt: 2000,
      };
      const merged = mergeReaderSettings(local, remote);
      expect(merged.theme).assertEqual('sepia');
      expect(merged.fontSizeSp).assertEqual(21);
      expect(merged.pageTurnMode).assertEqual('simulation');
      expect(merged.dualColumnMode).assertEqual('single');
      expect(merged.fontFamily).assertEqual('serif');
      expect(merged.updatedAt).assertEqual(2000);
    });

    it('mergeReadingSessions_and_computeReadingStatsSnapshot', 0, () => {
      const localSessions: ReadingSessionRecord[] = [
        {
          sessionId: 's-1',
          bookId: 'local:fp1',
          bookFingerprint: 'fp1',
          bookTitle: '龙族',
          dateKey: '2026-11-27',
          durationSec: 180,
          startedAt: 1000,
          endedAt: 118000,
          deviceId: 'harmony-1',
        },
      ];
      const remoteSessions: ReadingSessionRecord[] = [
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
          dateKey: '2026-11-26',
          durationSec: 600,
          startedAt: 500,
          endedAt: 600500,
          deviceId: 'android-1',
        },
      ];
      const merged = mergeReadingSessions(localSessions, remoteSessions);
      expect(merged.length).assertEqual(2);
      const snap = computeReadingStatsSnapshot(merged, '2026-11-27');
      expect(snap.todayDurationSec).assertEqual(300);
      expect(snap.weekDurationSec).assertEqual(900);
      expect(snap.totalDurationSec).assertEqual(900);
      expect(snap.streakDays).assertEqual(2);
      expect(snap.bookRankings[0].bookFingerprint).assertEqual('fp2');
    });

    it('readingTimerTracker_idlePause_backgroundPause_and_coordinatorUpsert', 0, async () => {
      let fakeNow = 1000000;
      let fakeDate = '2026-11-27';
      const flushed: ReadingSessionRecord[] = [];
      const tracker = new ReadingTimerTracker(
        (): number => fakeNow,
        (): string => fakeDate,
        180000,
        60000,
        5,
        (rec: ReadingSessionRecord): void => {
          flushed.push(rec);
        },
      );

      tracker.startSession('book-1', 'fp-1', '龙族', 'harmony-test');
      fakeNow += 4000;
      expect(tracker.stopAndFlush() === null).assertTrue();
      expect(flushed.length).assertEqual(0);

      tracker.startSession('book-1', 'fp-1', '龙族', 'harmony-test');
      fakeNow += 30000;
      tracker.onUserInteraction();
      fakeNow += 40000;
      const first = tracker.flushIfNeeded(false);
      expect(first !== null).assertTrue();
      expect(first!.durationSec).assertEqual(70);

      fakeNow += 300000;
      const afterIdle = tracker.flushIfNeeded(false);
      expect(afterIdle !== null).assertTrue();
      expect(afterIdle!.sessionId).assertEqual(first!.sessionId);
      expect(afterIdle!.durationSec).assertEqual(210);

      tracker.onBackground();
      fakeNow += 200000;
      tracker.onForeground();
      fakeNow += 20000;
      const stopped = tracker.stopAndFlush();
      expect(stopped !== null).assertTrue();
      expect(stopped!.durationSec).assertEqual(230);

      const store = new InMemoryPersistenceStore();
      const coordinator = new AppStatePersistenceCoordinator(store);
      await coordinator.recordReadingSession(first!);
      await coordinator.recordReadingSession(stopped!);
      expect((await coordinator.listAllReadingSessions()).length).assertEqual(1);
      expect(await coordinator.getBookTotalReadingSec('book-1', 'fp-1')).assertEqual(230);
    });
  });
}
