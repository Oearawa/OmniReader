import { describe, expect, it } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  HighlightNoteRecord,
  InMemoryPersistenceStore,
  PersistedBookRecord,
  ReadingSessionRecord,
  ReadingTimerTracker,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  buildBackupBundle,
  clampReaderSettings,
  createDefaultReaderSettings,
  decodeAndValidateBackupEntries,
  encodeBackupEntries,
  groupAndFilterAllNotes,
  mergeBookGroups,
  mergeReaderSettings,
  restoreBackupIntoStore,
  utf8Encode,
} from 'core_model';
import { StandardWebDavClient, SyncCoordinator } from 'core_sync';

export default function allNotesAndSyncTest(): void {
  describe('AllNotesAndSyncTest', () => {
    it('benchmark_upgrade_reading_timer_180s_idle_and_background_flush_no_wakeup', 0, () => {
      let now = 1000000;
      const flushed: ReadingSessionRecord[] = [];
      const tracker = new ReadingTimerTracker(
        () => now,
        () => '2026-12-10',
        180000,
        60000,
        5,
        (rec: ReadingSessionRecord) => {
          flushed.push(rec);
        },
      );
      tracker.startSession('book-1', 'fp-1', '三体', 'dev-1');
      now += 30000;
      tracker.onBackground();
      expect(tracker.isBackgroundedNow()).assertTrue();

      // Background flush calling onUserInteraction must NOT un-pause backgrounded timer
      now += 120000;
      tracker.onUserInteraction();
      expect(tracker.isBackgroundedNow()).assertTrue();
      expect(flushed[flushed.length - 1].durationSec).assertEqual(30);

      tracker.onForeground();
      expect(tracker.isBackgroundedNow()).assertFalse();
      now += 300000;
      tracker.onUserInteraction();
      const afterIdle = tracker.flushIfNeeded(true);
      expect(afterIdle !== null ? afterIdle.durationSec : -1).assertEqual(210);
    });

    it('p0_mergeReaderSettingsAndBackupBookItem_preserveAllNewFields', 0, async () => {
      const defaults = createDefaultReaderSettings();
      const custom = clampReaderSettings({
        theme: defaults.theme,
        fontSizeSp: defaults.fontSizeSp,
        lineHeightMultiplier: defaults.lineHeightMultiplier,
        letterSpacingEm: defaults.letterSpacingEm,
        paragraphSpacingDp: defaults.paragraphSpacingDp,
        pageTurnMode: defaults.pageTurnMode,
        dualColumnMode: defaults.dualColumnMode,
        ttsSpeechRate: defaults.ttsSpeechRate,
        darkMode: 'dark',
        keepScreenOn: true,
        volumeKeyTurn: true,
        leftTapNextPage: true,
        preloadChapterCount: 20,
        updatedAt: 5000,
      });
      const mergedLocal = mergeReaderSettings(custom, null);
      expect(mergedLocal.darkMode).assertEqual('dark');
      expect(mergedLocal.keepScreenOn).assertTrue();
      expect(mergedLocal.volumeKeyTurn).assertTrue();
      expect(mergedLocal.leftTapNextPage).assertTrue();
      expect(mergedLocal.preloadChapterCount).assertEqual(20);

      const mergedRemote = mergeReaderSettings(defaults, custom);
      expect(mergedRemote.darkMode).assertEqual('dark');
      expect(mergedRemote.keepScreenOn).assertTrue();
      expect(mergedRemote.volumeKeyTurn).assertTrue();
      expect(mergedRemote.leftTapNextPage).assertTrue();
      expect(mergedRemote.preloadChapterCount).assertEqual(20);
    });

    it('p1a_webDavCollectionsMerge_andSilentAutoSyncThrottle', 0, async () => {
      const gLocal: BookGroupRecord[] = [{ groupId: 'g1', name: '玄幻', sortOrder: 0, createdAt: 1000, updatedAt: 1000, deleted: false }];
      const gRemote: BookGroupRecord[] = [{ groupId: 'g1', name: '玄幻精选', sortOrder: 0, createdAt: 1000, updatedAt: 2000, deleted: false }];
      const mergedGroups = mergeBookGroups(gLocal, gRemote);
      expect(mergedGroups.length).assertEqual(1);
      expect(mergedGroups[0].name).assertEqual('玄幻精选');

      const rLocal: ReplaceRuleRecord[] = [{ id: 'r1', name: '规则1', groupName: '', pattern: 'a', replacement: '', isRegex: false, enabled: true, scope: '', excludeScope: '', applyToTitle: false, applyToContent: true, sortOrder: 0, createdAt: 1000, updatedAt: 3000, deleted: false }];
      const rRemote: ReplaceRuleRecord[] = [{ id: 'r1', name: '规则1旧', groupName: '', pattern: 'b', replacement: '', isRegex: false, enabled: true, scope: '', excludeScope: '', applyToTitle: false, applyToContent: true, sortOrder: 0, createdAt: 1000, updatedAt: 1000, deleted: false }];
      const mergedRules = ReplaceRuleEngine.mergeReplaceRules(rLocal, rRemote);
      expect(mergedRules.length).assertEqual(1);
      expect(mergedRules[0].name).assertEqual('规则1');

      const coord = new SyncCoordinator(new StandardWebDavClient({
        baseUrl: 'https://dav.test',
        username: 'u',
        password: 'p',
        deviceId: 'd1',
        deviceName: 'Mate',
      }));
      let calls = 0;
      const r1 = await coord.triggerSilentAutoSyncIfEligible(1000000, 300000, async () => {
        calls += 1;
        return true;
      });
      expect(r1).assertTrue();
      expect(calls).assertEqual(1);
      const r2 = await coord.triggerSilentAutoSyncIfEligible(1100000, 300000, async () => {
        calls += 1;
        return true;
      });
      expect(r2).assertFalse();
      expect(calls).assertEqual(1);
      const r3 = await coord.triggerSilentAutoSyncIfEligible(1305000, 300000, async () => {
        calls += 1;
        return true;
      });
      expect(r3).assertTrue();
      expect(calls).assertEqual(2);
    });

    it('p1b_allNotesGroupFilterEditAndDelete_worksAcrossBooks', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const coordinator = new AppStatePersistenceCoordinator(store);
      const b1: Book = {
        bookId: 'b1',
        format: 'TXT',
        title: '三体',
        author: '刘慈欣',
        sourceType: 'LOCAL',
        totalChapters: 10,
        addedAt: 100,
        lastReadAt: 100,
        progressRatio: 0.2,
      };
      const b2: Book = {
        bookId: 'b2',
        format: 'EPUB',
        title: '明朝那些事儿',
        author: '当年明月',
        sourceType: 'LOCAL',
        totalChapters: 20,
        addedAt: 200,
        lastReadAt: 200,
        progressRatio: 0.5,
      };
      await coordinator.upsertBook(b1, false);
      await coordinator.upsertBook(b2, false);

      const n1: HighlightNoteRecord = {
        id: 'n1',
        bookId: 'b1',
        bookFingerprint: 'fp1',
        chapterIndex: 1,
        chapterTitle: '第一章 科学边界',
        startCharOffset: 10,
        endCharOffset: 30,
        quoteText: '物理学从来就没有存在过',
        noteText: '震撼开篇',
        color: 'yellow',
        createdAt: 1000,
        updatedAt: 1000,
        deleted: false,
      };
      const n2: HighlightNoteRecord = {
        id: 'n2',
        bookId: 'b2',
        bookFingerprint: 'fp2',
        chapterIndex: 3,
        chapterTitle: '第三章 洪武大帝',
        startCharOffset: 40,
        endCharOffset: 80,
        quoteText: '成功只有一个，就是按照自己的方式去度过人生',
        noteText: '经典总结',
        color: 'blue',
        createdAt: 2000,
        updatedAt: 3000,
        deleted: false,
      };
      await coordinator.upsertHighlight(n1);
      await coordinator.upsertHighlight(n2);

      const allActive = await coordinator.loadAllActiveHighlights([b1, b2]);
      expect(allActive.length).assertEqual(2);

      const grouped = groupAndFilterAllNotes(allActive, [b1, b2]);
      expect(grouped.length).assertEqual(2);
      expect(grouped[0].bookId).assertEqual('b2');
      expect(grouped[1].bookId).assertEqual('b1');

      const blueOnly = groupAndFilterAllNotes(allActive, [b1, b2], 'blue', '');
      expect(blueOnly.length).assertEqual(1);
      expect(blueOnly[0].notes[0].id).assertEqual('n2');

      const byTitle = groupAndFilterAllNotes(allActive, [b1, b2], 'all', '三体');
      expect(byTitle.length).assertEqual(1);
      expect(byTitle[0].notes[0].id).assertEqual('n1');

      await coordinator.updateHighlightNoteAndColor('n1', '修改后的想法', 'green', 4000);
      const afterEdit = groupAndFilterAllNotes(
        await coordinator.loadAllActiveHighlights([b1, b2]),
        [b1, b2],
        'green',
        '',
      );
      expect(afterEdit.length).assertEqual(1);
      expect(afterEdit[0].notes[0].noteText).assertEqual('修改后的想法');

      await coordinator.deleteHighlight('n1', 4500);
      const afterDel = groupAndFilterAllNotes(
        await coordinator.loadAllActiveHighlights([b1, b2]),
        [b1, b2],
      );
      expect(afterDel.length).assertEqual(1);
      expect(afterDel[0].bookId).assertEqual('b2');
    });

    it('phase3_legacyBackupAndSettingsMissingNewFields_deserializeAndMigrateWithoutDataLoss', 0, async () => {
      const legacyEntries = new Map<string, Uint8Array>();
      legacyEntries.set(
        'manifest.json',
        utf8Encode('{"schemaVersion":1,"appFormat":"omni-reader-backup/v1","exportedAt":1730000000000,"platform":"HARMONYOS","counts":{"books":1,"groups":0,"bookmarks":0,"highlights":0,"sessions":0,"fonts":0},"fontFiles":[]}'),
      );
      legacyEntries.set(
        'books.json',
        utf8Encode('[{"bookId":"local:legacy_1","sourceType":"LOCAL","format":"TXT","title":"老版本本地书","author":"旧作者","localPath":null,"isManagedCopy":false,"sourceUrl":null,"bookUrl":null,"coverPath":null,"totalChapters":1,"addedAt":1000,"lastOpenedAt":2000,"progressRatio":0.4,"partialHash":"","groupIds":[]}]'),
      );
      legacyEntries.set(
        'reader_settings.json',
        utf8Encode('{"schemaVersion":1,"theme":"sepia","fontSizeSp":18,"lineHeightMultiplier":1.7,"letterSpacingEm":0.02,"paragraphSpacingDp":10,"pageTurnMode":"slide","dualColumnMode":"auto","ttsSpeechRate":1}'),
      );

      const decodedLegacy = decodeAndValidateBackupEntries(legacyEntries);
      expect(decodedLegacy.bundle.books.length).assertEqual(1);
      expect(decodedLegacy.bundle.books[0].inBookshelf !== false).assertTrue();
      expect(decodedLegacy.bundle.books[0].isPinned === true).assertFalse();
      expect(decodedLegacy.bundle.readerSettings !== null).assertTrue();
      expect(decodedLegacy.bundle.readerSettings !== null ? decodedLegacy.bundle.readerSettings.preloadChapterCount : -1).assertEqual(5);

      // Seed upgraded store with pinned book, trial book, and preloadChapterCount=9
      const store = new InMemoryPersistenceStore();
      const coordinator = new AppStatePersistenceCoordinator(store);
      const pinnedRec: PersistedBookRecord = {
        bookId: 'local:upgraded_pinned',
        sourceType: 'LOCAL',
        format: 'TXT',
        title: '新版置顶本地书',
        author: '作者X',
        localPath: '/data/storage/el2/base/files/pinned.txt',
        isManagedCopy: false,
        sourceUrl: null,
        bookUrl: null,
        coverPath: null,
        totalChapters: 20,
        addedAt: 5000,
        lastOpenedAt: 6000,
        progressRatio: 0.75,
        inBookshelf: true,
        isPinned: true,
      };
      const trialRec: PersistedBookRecord = {
        bookId: 'local:upgraded_trial',
        sourceType: 'LOCAL',
        format: 'TXT',
        title: '新版试读书',
        author: '作者Y',
        localPath: '/data/storage/el2/base/files/trial.txt',
        isManagedCopy: false,
        sourceUrl: null,
        bookUrl: null,
        coverPath: null,
        totalChapters: 10,
        addedAt: 5500,
        lastOpenedAt: 5500,
        progressRatio: 0.1,
        inBookshelf: false,
        isPinned: false,
      };
      await store.books.upsertBook(pinnedRec);
      await store.books.upsertBook(trialRec);
      const defaults = createDefaultReaderSettings();
      await store.settings.saveSettings(clampReaderSettings({
        theme: defaults.theme,
        fontSizeSp: defaults.fontSizeSp,
        lineHeightMultiplier: defaults.lineHeightMultiplier,
        letterSpacingEm: defaults.letterSpacingEm,
        paragraphSpacingDp: defaults.paragraphSpacingDp,
        pageTurnMode: defaults.pageTurnMode,
        dualColumnMode: defaults.dualColumnMode,
        ttsSpeechRate: defaults.ttsSpeechRate,
        preloadChapterCount: 9,
        updatedAt: 9000,
      }));

      const summary = await restoreBackupIntoStore(store, decodedLegacy);
      expect(summary.addedBooks).assertEqual(1);

      const importedLegacy = await store.books.getBook('local:legacy_1');
      expect(importedLegacy !== null && importedLegacy.inBookshelf !== false).assertTrue();
      expect(importedLegacy !== null && importedLegacy.isPinned === true).assertFalse();

      const preservedPinned = await store.books.getBook('local:upgraded_pinned');
      expect(preservedPinned !== null && preservedPinned.isPinned === true).assertTrue();
      expect(preservedPinned !== null && preservedPinned.inBookshelf !== false).assertTrue();

      const preservedTrial = await store.books.getBook('local:upgraded_trial');
      expect(preservedTrial !== null && preservedTrial.inBookshelf === false).assertTrue();

      // Re-export and decode round-trip verifies all fields survive migration together
      const bundle = await buildBackupBundle(store, {}, [], 10000, 'HARMONYOS');
      const reDecoded = decodeAndValidateBackupEntries(encodeBackupEntries(bundle));
      expect(reDecoded.bundle.books.length).assertEqual(3);
      const rePinned = reDecoded.bundle.books.find((b) => b.bookId === 'local:upgraded_pinned');
      const reTrial = reDecoded.bundle.books.find((b) => b.bookId === 'local:upgraded_trial');
      expect(rePinned !== undefined && rePinned.isPinned === true).assertTrue();
      expect(reTrial !== undefined && reTrial.inBookshelf === false).assertTrue();
      expect(reDecoded.bundle.readerSettings !== null ? reDecoded.bundle.readerSettings.preloadChapterCount : -1).assertEqual(9);
    });
  });
}
