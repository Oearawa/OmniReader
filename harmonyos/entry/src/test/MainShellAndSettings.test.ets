import { describe, expect, it } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  Book,
  InMemoryPersistenceStore,
  RawReaderSettingsInput,
  ReplaceRuleEngine,
  SyncRecord,
  TocDisplayEntry,
  buildSyncConflictSummary,
  clampReaderSettings,
  createDefaultBookshelfFilterState,
  createDefaultReaderSettings,
  decodeReaderSettings,
  encodeReaderSettings,
  filterAndSortTocEntries,
  findCurrentTocDisplayIndex,
  isProtectedFromCacheClear,
  mergeReaderSettings,
  previewChapterAtFraction,
} from 'core_model';
import { DEFAULT_TXT_CHAPTER_RULES, TxtChapterRules, splitTxtText } from 'engine_reader';
import { isHeadsetDisconnectAction, shouldPauseOnAudioSessionDeactivated } from '../main/ets/tts/HarmonyTtsAdapters';
import { buildReaderKitSetting } from '../main/ets/reader/ReaderKitConfigMapper';
import { resolveTxtThemePalette } from '../main/ets/reader/TxtPageTurnRenderer';
import { shouldSkipIdleRenderNodeInvalidate } from '../main/ets/reader/HarmonyPagedFsm';
import { shouldTrustChapterTextProp } from '../main/ets/reader/HarmonyScrollListReader';
import { buildBookWithCharsetOverride } from '../main/ets/reader/TxtReaderLocalHelpers';
import {
  VOLUME_KEY_CLICK_DEBOUNCE_MS,
  VolumeKeyDebounceGuard,
  resolveVolumeKeyTurnForward,
  shouldInterceptVolumeKey,
} from '../main/ets/reader/HarmonyVolumeKeyController';
import {
  OMNI_MOTION,
  resolveBookMorphKey,
  resolveDialogEnterScale,
  resolveMotionDurationMs,
  resolveSubPageTransitionMode,
  resolveTabSlideDirection,
  shouldAttachBookMorphKey,
} from '../main/ets/common/OmniDesignTokens';
import { ALL_WEREAD_ICON_NAMES, resolveWeReadIconPath } from '../main/ets/common/WeReadIcons';
import { WEREAD_TOKENS, getWeReadPalette } from '../main/ets/common/WeReadTheme';
import {
  resolveHudSafeAreaVp,
  resolveStatusBarContentColor,
  resolveTopSafeAreaPaddingVp,
  shouldApplyImmersiveSystemBarChange,
  shouldUpdateCachedHudSafeArea,
} from '../main/ets/common/WindowSystemBarHelper';
import { resolveHudViewportWidthVp } from '../main/ets/reader/WeReadReaderHud';
import { NAV_TABS } from '../main/ets/pages/Index';
import { buildPinnedBookCopy, filterAndSortBookshelfItems } from '../main/ets/pages/IndexBookshelfHelpers';
import { formatCacheBytes } from '../main/ets/settings/AppCacheManager';
import {
  ReaderShortcutDispatcher,
  SHORTCUT_KEY_VOLUME_DOWN,
  SHORTCUT_KEY_VOLUME_UP,
  resolveTapActionWithLeftNext,
} from '../main/ets/workspace/ReaderShortcutDispatcher';

export default function mainShellAndSettingsTest(): void {
  describe('MainShellAndSettingsTest', () => {
    it('bottom_bar_has_strictly_three_tabs_bookshelf_explore_settings', 0, () => {
      expect(NAV_TABS.length).assertEqual(3);
      expect(NAV_TABS[0].label).assertEqual('书架');
      expect(NAV_TABS[1].label).assertEqual('探索');
      expect(NAV_TABS[2].label).assertEqual('设置');
    });

    it('resolveHudSafeAreaVp_keepsCachedVisibleInsetWhenImmersiveHidesSystemBars', 0, () => {
      expect(resolveHudSafeAreaVp(36, 36)).assertEqual(36);
      expect(resolveHudSafeAreaVp(0, 36)).assertEqual(36);
      expect(resolveHudSafeAreaVp(24, 36)).assertEqual(24);
      expect(resolveHudSafeAreaVp(0, 0)).assertEqual(0);
    });

    it('dualColumnHudGuards_deduplicateSystemBarCallsAndAvoidStaleSafeAreaOrSmFlash', 0, () => {
      expect(shouldApplyImmersiveSystemBarChange(null, false)).assertFalse();
      expect(shouldApplyImmersiveSystemBarChange(null, true)).assertTrue();
      expect(shouldApplyImmersiveSystemBarChange(false, false)).assertFalse();
      expect(shouldApplyImmersiveSystemBarChange(true, true)).assertFalse();
      expect(shouldApplyImmersiveSystemBarChange(true, false)).assertTrue();
      expect(shouldApplyImmersiveSystemBarChange(false, true)).assertTrue();

      expect(shouldUpdateCachedHudSafeArea(0, false)).assertTrue();
      expect(shouldUpdateCachedHudSafeArea(0, true)).assertFalse();
      expect(shouldUpdateCachedHudSafeArea(39, true)).assertTrue();
      expect(shouldUpdateCachedHudSafeArea(28, false)).assertTrue();

      expect(resolveHudViewportWidthVp(0, 940)).assertEqual(940);
      expect(resolveHudViewportWidthVp(920, 940)).assertEqual(920);
      expect(resolveHudViewportWidthVp(0, 0)).assertEqual(400);
    });

    it('filterAndSortBookshelfItems_respectsPinAndUnpinAndPreservesGroupName', 0, () => {
      const older: Book = {
        bookId: 'local:older',
        format: 'EPUB',
        title: '旧书',
        author: '作者甲',
        sourceType: 'LOCAL',
        fileSize: 100,
        totalChapters: 5,
        addedAt: 1000,
        lastReadAt: 1000,
        progressRatio: 0.1,
        groupName: '科幻',
        isPinned: false,
      };
      const newer: Book = {
        bookId: 'local:newer',
        format: 'EPUB',
        title: '新书',
        author: '作者乙',
        sourceType: 'LOCAL',
        fileSize: 100,
        totalChapters: 5,
        addedAt: 2000,
        lastReadAt: 2000,
        progressRatio: 0.2,
        isPinned: false,
      };
      const filter = createDefaultBookshelfFilterState();
      const initial = filterAndSortBookshelfItems([older, newer], filter, {}, '');
      expect(initial[0].bookId).assertEqual('local:newer');

      const pinnedOlder = buildPinnedBookCopy(older, true);
      expect(pinnedOlder.isPinned === true).assertTrue();
      expect(pinnedOlder.groupName).assertEqual('科幻');
      const afterPin = filterAndSortBookshelfItems([pinnedOlder, newer], filter, {}, '');
      expect(afterPin[0].bookId).assertEqual('local:older');

      const unpinnedOlder = buildPinnedBookCopy(pinnedOlder, false);
      const afterUnpin = filterAndSortBookshelfItems([unpinnedOlder, newer], filter, {}, '');
      expect(afterUnpin[0].bookId).assertEqual('local:newer');
    });

    it('reader_settings_new_fields_persistence_and_backward_compat', 0, () => {
      const defaults = createDefaultReaderSettings();
      expect(defaults.darkMode).assertEqual('system');
      expect(defaults.keepScreenOn).assertFalse();
      expect(defaults.volumeKeyTurn).assertFalse();
      expect(defaults.leftTapNextPage).assertFalse();
      expect(defaults.dualColumnMode).assertEqual('auto');
      expect(defaults.firstLineIndent).assertTrue();
      expect(defaults.pageTurnMode).assertEqual('slide');

      const encoded = encodeReaderSettings({
        schemaVersion: 1,
        theme: 'sepia',
        fontSizeSp: 20,
        lineHeightMultiplier: 1.7,
        letterSpacingEm: 0.02,
        paragraphSpacingDp: 10,
        pageTurnMode: 'simulation',
        dualColumnMode: 'single',
        ttsSpeechRate: 1.0,
        firstLineIndent: false,
        darkMode: 'dark',
        keepScreenOn: true,
        volumeKeyTurn: true,
        leftTapNextPage: true,
      });
      const decoded = decodeReaderSettings(encoded);
      expect(decoded.pageTurnMode).assertEqual('simulation');
      expect(decoded.dualColumnMode).assertEqual('single');
      expect(decoded.firstLineIndent).assertFalse();
      expect(decoded.darkMode).assertEqual('dark');
      expect(decoded.keepScreenOn).assertTrue();
      expect(decoded.volumeKeyTurn).assertTrue();
      expect(decoded.leftTapNextPage).assertTrue();

      const invalidDark = clampReaderSettings({ darkMode: 'unknown_mode' });
      expect(invalidDark.darkMode).assertEqual('system');

      // Legacy JSON without new fields
      const legacyJson =
        '{"schemaVersion":1,"theme":"sepia","fontSizeSp":18,"lineHeightMultiplier":1.7,' +
        '"letterSpacingEm":0.02,"paragraphSpacingDp":10,"pageTurnMode":"scroll","dualColumnMode":"auto","ttsSpeechRate":1.0}';
      const fromLegacy = decodeReaderSettings(legacyJson);
      expect(fromLegacy.pageTurnMode).assertEqual('scroll');
      expect(fromLegacy.darkMode).assertEqual('system');
      expect(fromLegacy.keepScreenOn).assertFalse();
      expect(fromLegacy.volumeKeyTurn).assertFalse();
      expect(fromLegacy.leftTapNextPage).assertFalse();
      expect(fromLegacy.firstLineIndent).assertTrue();
    });


    it('left_tap_next_page_and_volume_key_turn_mapping', 0, () => {
      expect(resolveTapActionWithLeftNext('PREV_PAGE', false)).assertEqual('PREV_PAGE');
      expect(resolveTapActionWithLeftNext('PREV_PAGE', true)).assertEqual('NEXT_PAGE');
      expect(resolveTapActionWithLeftNext('TOGGLE_HUD', true)).assertEqual('TOGGLE_HUD');
      expect(resolveTapActionWithLeftNext('DISMISS_OVERLAY', true)).assertEqual('DISMISS_OVERLAY');

      const dispatcher = new ReaderShortcutDispatcher();
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_DOWN, false, false)).assertEqual('NONE');
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_DOWN, false, true)).assertEqual('NEXT_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_UP, false, true)).assertEqual('PREV_PAGE');

      expect(formatCacheBytes(0)).assertEqual('0 B');
      expect(formatCacheBytes(1572864)).assertEqual('1.5 MB');
    });


    it('theme_palettes_status_bar_inversion_and_top_safe_area_padding', 0, () => {
      const light = getWeReadPalette(false);
      expect(light.canvas).assertEqual('#F5F6F8');
      expect(light.surface).assertEqual('#FFFFFF');
      expect(light.primaryText).assertEqual('#18191C');
      expect(light.secondaryText).assertEqual('#666B75');
      expect(resolveStatusBarContentColor(false)).assertEqual('#18191C');
      expect(light.canvas !== light.primaryText).assertTrue();

      const dark = getWeReadPalette(true);
      expect(dark.canvas).assertEqual('#0E0F12');
      expect(dark.surface).assertEqual('#1C1D21');
      expect(dark.primaryText).assertEqual('#ECEEF2');
      expect(dark.secondaryText).assertEqual('#8E95A2');
      expect(resolveStatusBarContentColor(true)).assertEqual('#ECEEF2');
      expect(dark.canvas !== dark.primaryText).assertTrue();
      expect(light.canvas !== dark.canvas).assertTrue();

      expect(resolveTopSafeAreaPaddingVp(36, 10)).assertEqual(46);
      expect(resolveTopSafeAreaPaddingVp(-4, 12)).assertEqual(12);
    });


    it('benchmark_upgrade_toc3000_reverse_filter_and_slider_preview', 0, () => {
      const entries: TocDisplayEntry[] = [];
      const titles: string[] = [];
      for (let i = 0; i < 3000; i++) {
        const t = `第${i + 1}章 苍穹之战_${i + 1}`;
        entries.push({
          id: `ch-${i}`,
          title: t,
          isCurrent: i === 2345,
          originalIndex: i,
        });
        titles.push(t);
      }
      const asc = filterAndSortTocEntries(entries, '', false);
      expect(asc.length).assertEqual(3000);
      expect(findCurrentTocDisplayIndex(asc)).assertEqual(2345);

      const desc = filterAndSortTocEntries(entries, '', true);
      expect(desc.length).assertEqual(3000);
      expect(findCurrentTocDisplayIndex(desc)).assertEqual(2999 - 2345);
      expect(desc[0].originalIndex).assertEqual(2999);

      const filtered = filterAndSortTocEntries(entries, '2346', false);
      expect(filtered.length).assertEqual(1);
      expect(filtered[0].originalIndex).assertEqual(2345);

      const preview = previewChapterAtFraction(titles, 0.5, 'fallback');
      expect(preview.percent).assertEqual(50);
      expect(preview.chapterIndex >= 1499 && preview.chapterIndex <= 1500).assertTrue();
    });

    it('benchmark_upgrade_txt_smart_split_numeric_bracketed_and_oversize_subdivision', 0, () => {
      const longDialogue = '第4章 ' + '很长的对话内容不应该被误判为章节标题很长的对话内容不应该被误判为章节标题很长的对话内容';
      const mixedText = [
        '001 初入江湖',
        '少年背剑下山。',
        '【第二章 风云突变】',
        '山雨欲来风满楼。',
        'chapter 3: The Trial',
        'He stepped into the arena.',
        longDialogue,
        '依然属于第三章。',
      ].join('\n');
      const slices = splitTxtText(mixedText);
      expect(slices.length).assertEqual(3);
      expect(slices[0].title).assertEqual('001 初入江湖');
      expect(slices[1].title).assertEqual('【第二章 风云突变】');
      expect(slices[2].title).assertEqual('chapter 3: The Trial');

      let giant = '前言\n';
      for (let i = 0; i < 120; i++) {
        giant += '这是一段非常长的正文内容。\n';
      }
      const customRules: TxtChapterRules = {
        version: DEFAULT_TXT_CHAPTER_RULES.version,
        name: DEFAULT_TXT_CHAPTER_RULES.name,
        maxTitleLength: DEFAULT_TXT_CHAPTER_RULES.maxTitleLength,
        preambleTitle: DEFAULT_TXT_CHAPTER_RULES.preambleTitle,
        singleChunkTitle: DEFAULT_TXT_CHAPTER_RULES.singleChunkTitle,
        fallbackChunkTitleTemplate: DEFAULT_TXT_CHAPTER_RULES.fallbackChunkTitleTemplate,
        fallbackChunkChars: 300,
        fallbackChunkBytes: DEFAULT_TXT_CHAPTER_RULES.fallbackChunkBytes,
        maxChapterChars: 500,
        maxChapterBytes: DEFAULT_TXT_CHAPTER_RULES.maxChapterBytes,
        patterns: DEFAULT_TXT_CHAPTER_RULES.patterns,
      };
      const subdivided = splitTxtText(giant, customRules);
      expect(subdivided.length >= 4).assertTrue();
      expect(subdivided[0].title).assertEqual('前言 (1)');
    });

    it('benchmark_upgrade_conflict_summary_and_cache_whitelist', 0, () => {
      const remoteRec: SyncRecord = {
        schemaVersion: 1,
        bookId: 'b1',
        bookTitle: '诡秘之主',
        bookAuthor: '爱潜水的乌贼',
        format: 'TXT',
        deviceId: 'd-remote',
        deviceName: 'Pixel 9',
        platform: 'ANDROID',
        locator: {
          format: 'TXT',
          chapterIndex: 12,
          chapterTitle: '第13章 终局',
          progressRatio: 0.64,
        },
        updatedAt: 1765000000000,
      };
      const summary = buildSyncConflictSummary('MatePad Pro', '第10章 前夕', 0.42, 1764990000000, remoteRec);
      expect(summary.local.deviceName).assertEqual('MatePad Pro');
      expect(summary.local.progressPercent).assertEqual(42);
      expect(summary.remote.deviceName).assertEqual('Pixel 9');
      expect(summary.remote.chapterLabel).assertEqual('第13章 终局');
      expect(summary.remote.progressPercent).assertEqual(64);

      expect(isProtectedFromCacheClear('books/my_novel.epub')).assertTrue();
      expect(isProtectedFromCacheClear('fonts/custom.ttf')).assertTrue();
      expect(isProtectedFromCacheClear('rdb/omnireader.db')).assertTrue();
      expect(isProtectedFromCacheClear('preferences/webdav')).assertTrue();
      expect(isProtectedFromCacheClear('online_cache/book1/ch_0.txt')).assertFalse();
      expect(isProtectedFromCacheClear('cache/epub/tmp')).assertFalse();
    });


    it('p0_harmonyCustomFontSetting', 0, () => {
      const setting = buildReaderKitSetting(
        18,
        1.7,
        'custom:f1',
        resolveTxtThemePalette('sepia', []),
        'simulation',
        1080,
        2400,
        3,
        '/data/fonts/kai.ttf',
      );
      expect(setting.fontPath).assertEqual('/data/fonts/kai.ttf');
      expect(setting.fontName).assertEqual('kai');
    });

    it('p1b_harmonyAudioKitHeadsetDisconnectAndSessionDeactivated_triggerPause', 0, () => {
      // DeviceChangeType.DISCONNECT = 1; WIRED_HEADSET = 3, BLUETOOTH_A2DP = 8, SPEAKER = 2
      expect(isHeadsetDisconnectAction(1, [3])).assertTrue();
      expect(isHeadsetDisconnectAction(1, [8])).assertTrue();
      expect(isHeadsetDisconnectAction(1, [22])).assertTrue();
      expect(isHeadsetDisconnectAction(0, [3])).assertFalse();
      expect(isHeadsetDisconnectAction(1, [2])).assertFalse();

      // AudioSessionDeactivatedReason: DEACTIVATED_LOWER_PRIORITY = 0, DEACTIVATED_TIMEOUT = 1
      expect(shouldPauseOnAudioSessionDeactivated(0)).assertTrue();
      expect(shouldPauseOnAudioSessionDeactivated(1)).assertTrue();
      expect(shouldPauseOnAudioSessionDeactivated(99)).assertFalse();
    });

    it('uiUnification_designTokensAndVectorIcons_matchCrossPlatformContract', 0, () => {
      expect(WEREAD_TOKENS.radiusCover).assertEqual(8);
      expect(WEREAD_TOKENS.radiusControl).assertEqual(12);
      expect(WEREAD_TOKENS.radiusCard).assertEqual(16);
      expect(WEREAD_TOKENS.radiusSheet).assertEqual(24);
      expect(WEREAD_TOKENS.radiusPill).assertEqual(999);
      expect(WEREAD_TOKENS.hairlineBorderWidth).assertEqual(0.75);
      expect(WEREAD_TOKENS.iconStrokeWidth).assertEqual(1.8);
      expect(WEREAD_TOKENS.sheetHandleWidth).assertEqual(36);
      expect(WEREAD_TOKENS.sheetHandleHeight).assertEqual(4);

      expect(ALL_WEREAD_ICON_NAMES.length).assertEqual(57);
      for (let i = 0; i < ALL_WEREAD_ICON_NAMES.length; i++) {
        const path = resolveWeReadIconPath(ALL_WEREAD_ICON_NAMES[i]).trim();
        expect(path.length > 0).assertTrue();
        expect(path.startsWith('M')).assertTrue();
      }
    });

    it('shouldTrustChapterTextProp_preventsCrossChapterCachePoisoning', 0, () => {
      // Stale prop text from chapter 7 while jumping to chapter 1 must NOT be trusted
      expect(shouldTrustChapterTextProp(1, 1, 'old ch8 text', 7)).assertFalse();
      // Empty text must NOT be trusted
      expect(shouldTrustChapterTextProp(1, 1, '', 1)).assertFalse();
      // Mismatched requested vs prop chapter must NOT be trusted
      expect(shouldTrustChapterTextProp(2, 1, 'ch2 text', 2)).assertFalse();
      // Matching chapter across requested, prop, and engine IS trusted
      expect(shouldTrustChapterTextProp(1, 1, 'real ch2 text', 1)).assertTrue();
      // Null engine (standalone preview/unit test) trusts matching prop
      expect(shouldTrustChapterTextProp(1, 1, 'preview text', null)).assertTrue();
    });

    it('buildBookWithCharsetOverride_updatesCharsetAndPreservesShelfMetadata', 0, () => {
      const original: Book = {
        bookId: 'local:charset_1',
        format: 'TXT',
        title: '编码测试',
        author: '作者',
        sourceType: 'LOCAL',
        localPath: '/data/charset.txt',
        fileSize: 2048,
        partialHash: 'hash_charset_1',
        charset: 'UTF-8',
        totalChapters: 12,
        addedAt: 1000,
        lastReadAt: 2000,
        progressRatio: 0.4,
        groupName: '经典',
        inBookshelf: true,
        isPinned: true,
        chapterRegexOverride: '^第[0-9]+章',
      };
      const updated = buildBookWithCharsetOverride(original, 'GB18030', 15, null);
      expect(updated.charset).assertEqual('GB18030');
      expect(updated.totalChapters).assertEqual(15);
      expect(updated.isPinned === true).assertTrue();
      expect(updated.groupName).assertEqual('经典');
      expect(updated.chapterRegexOverride).assertEqual('^第[0-9]+章');
    });

    it('idleRenderNodeDedup_doesNotSkipInvalidateWhenRenderSeqAdvances', 0, () => {
      expect(shouldSkipIdleRenderNodeInvalidate('k1', true, '#F5EFE4', 1, 'k1', '#F5EFE4', 1)).assertTrue();
      expect(shouldSkipIdleRenderNodeInvalidate('k1', true, '#F5EFE4', 1, 'k1', '#F5EFE4', 2)).assertFalse();
      expect(shouldSkipIdleRenderNodeInvalidate('k1', false, '#F5EFE4', 1, 'k1', '#F5EFE4', 1)).assertFalse();
      expect(shouldSkipIdleRenderNodeInvalidate('', true, '#F5EFE4', 1, '', '#F5EFE4', 1)).assertFalse();
    });

    it('volumeKeyPageTurn_settingsGuardDirectionDebounceAndShortcut', 0, () => {
      // 1. ReaderSettings.volumeKeyInvert default, JSON round-trip, legacy fallback & sync merge
      const defaults = createDefaultReaderSettings();
      expect(defaults.volumeKeyTurn).assertFalse();
      expect(defaults.volumeKeyInvert === true).assertFalse();

      const configuredInput: RawReaderSettingsInput = {
        theme: defaults.theme,
        fontSizeSp: defaults.fontSizeSp,
        lineHeightMultiplier: defaults.lineHeightMultiplier,
        paragraphSpacingDp: defaults.paragraphSpacingDp,
        letterSpacingEm: defaults.letterSpacingEm,
        horizontalMarginDp: defaults.horizontalMarginDp,
        fontFamily: defaults.fontFamily,
        pageTurnMode: defaults.pageTurnMode,
        dualColumnMode: defaults.dualColumnMode,
        keepScreenOn: defaults.keepScreenOn,
        volumeKeyTurn: true,
        volumeKeyInvert: true,
        leftTapNextPage: defaults.leftTapNextPage,
        updatedAt: 200,
      };
      const configured = clampReaderSettings(configuredInput);
      const decoded = decodeReaderSettings(encodeReaderSettings(configured));
      expect(decoded.volumeKeyTurn).assertTrue();
      expect(decoded.volumeKeyInvert === true).assertTrue();

      const legacyDecoded = decodeReaderSettings('{"volumeKeyTurn":true}');
      expect(legacyDecoded.volumeKeyTurn).assertTrue();
      expect(legacyDecoded.volumeKeyInvert === true).assertFalse();

      const localOlderInput: RawReaderSettingsInput = {
        theme: defaults.theme,
        fontSizeSp: defaults.fontSizeSp,
        lineHeightMultiplier: defaults.lineHeightMultiplier,
        paragraphSpacingDp: defaults.paragraphSpacingDp,
        letterSpacingEm: defaults.letterSpacingEm,
        horizontalMarginDp: defaults.horizontalMarginDp,
        fontFamily: defaults.fontFamily,
        pageTurnMode: defaults.pageTurnMode,
        dualColumnMode: defaults.dualColumnMode,
        keepScreenOn: defaults.keepScreenOn,
        volumeKeyTurn: true,
        volumeKeyInvert: false,
        leftTapNextPage: defaults.leftTapNextPage,
        updatedAt: 100,
      };
      const localOlder = clampReaderSettings(localOlderInput);
      const merged = mergeReaderSettings(localOlder, configured);
      expect(merged.volumeKeyInvert === true).assertTrue();

      // 2. Interception guard
      expect(shouldInterceptVolumeKey(true, false, false, true)).assertTrue();
      expect(shouldInterceptVolumeKey(false, false, false, true)).assertFalse();
      expect(shouldInterceptVolumeKey(true, true, false, true)).assertFalse();
      expect(shouldInterceptVolumeKey(true, false, true, true)).assertFalse();
      expect(shouldInterceptVolumeKey(true, false, false, false)).assertFalse();

      // 3. Direction resolution (standard & inverted)
      expect(resolveVolumeKeyTurnForward(true, false)).assertTrue();
      expect(resolveVolumeKeyTurnForward(false, false)).assertFalse();
      expect(resolveVolumeKeyTurnForward(true, true)).assertFalse();
      expect(resolveVolumeKeyTurnForward(false, true)).assertTrue();

      // 4. Debounce guard
      const guard = new VolumeKeyDebounceGuard();
      expect(guard.shouldAccept(1000)).assertTrue();
      expect(guard.shouldAccept(1000 + Math.floor(VOLUME_KEY_CLICK_DEBOUNCE_MS / 2))).assertFalse();
      expect(guard.shouldAccept(1000 + VOLUME_KEY_CLICK_DEBOUNCE_MS)).assertTrue();
      guard.reset();
      expect(guard.shouldAccept(1000)).assertTrue();

      // 5. ReaderShortcutDispatcher standard & inverted volume keys
      const dispatcher = new ReaderShortcutDispatcher();
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_DOWN, false, false, false)).assertEqual('NONE');
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_DOWN, false, true, false)).assertEqual('NEXT_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_UP, false, true, false)).assertEqual('PREV_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_DOWN, false, true, true)).assertEqual('PREV_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_VOLUME_UP, false, true, true)).assertEqual('NEXT_PAGE');
    });

    it('omniMotion_p1TransitionTokensAndReducedMotionFallbacksAreFrozen', 0, () => {
      expect(OMNI_MOTION.tabSwitchMs).assertEqual(180);
      expect(OMNI_MOTION.tabShiftVp).assertEqual(10);
      expect(OMNI_MOTION.pagePushEnterMs).assertEqual(240);
      expect(OMNI_MOTION.pagePushExitMs).assertEqual(180);
      expect(OMNI_MOTION.pageParallaxRatio).assertEqual(0.25);
      expect(OMNI_MOTION.splitDetailShiftVp).assertEqual(6);
      expect(OMNI_MOTION.dialogEnterScale).assertEqual(0.95);
      expect(OMNI_MOTION.bookMorphDampingFraction).assertEqual(0.97);

      expect(resolveMotionDurationMs(OMNI_MOTION.tabSwitchMs, false)).assertEqual(180);
      expect(resolveMotionDurationMs(OMNI_MOTION.tabSwitchMs, true)).assertEqual(0);
      expect(resolveMotionDurationMs(OMNI_MOTION.pagePushEnterMs, true)).assertEqual(0);
      expect(resolveMotionDurationMs(OMNI_MOTION.pagePushExitMs, true)).assertEqual(0);
    });

    it('omniMotion_resolveTabSlideDirection_respectsOrderAndReduceMotion', 0, () => {
      expect(resolveTabSlideDirection(0, 1, false)).assertEqual(1);
      expect(resolveTabSlideDirection(0, 2, false)).assertEqual(1);
      expect(resolveTabSlideDirection(2, 0, false)).assertEqual(-1);
      expect(resolveTabSlideDirection(1, 1, false)).assertEqual(0);
      expect(resolveTabSlideDirection(0, 2, true)).assertEqual(0);
      expect(resolveTabSlideDirection(2, 0, true)).assertEqual(0);
    });

    it('omniMotion_resolveSubPageTransitionModeAndDialogScale_handleSplitAndReduceMotion', 0, () => {
      expect(resolveSubPageTransitionMode(false, false)).assertEqual('STACK_PUSH');
      expect(resolveSubPageTransitionMode(true, false)).assertEqual('SPLIT_FADE');
      expect(resolveSubPageTransitionMode(false, true)).assertEqual('NONE');
      expect(resolveSubPageTransitionMode(true, true)).assertEqual('NONE');

      expect(resolveDialogEnterScale(false)).assertEqual(0.95);
      expect(resolveDialogEnterScale(true)).assertEqual(1.0);
    });

    it('omniMotion_p2BookCoverMorphTokensAndKeyContractAreFrozen', 0, () => {
      expect(OMNI_MOTION.bookMorphDampingFraction).assertEqual(0.97);
      expect(OMNI_MOTION.bookMorphResponse).assertEqual(0.32);
      expect(OMNI_MOTION.bookMorphFadeMs).assertEqual(220);
      expect(resolveBookMorphKey('book_42')).assertEqual('omni_book_cover_book_42');
      expect(resolveMotionDurationMs(OMNI_MOTION.bookMorphFadeMs, false)).assertEqual(220);
      expect(resolveMotionDurationMs(OMNI_MOTION.bookMorphFadeMs, true)).assertEqual(0);
    });

    it('omniMotion_singleTakeScopedMorphOriginAndDelayTokensAreFrozen', 0, () => {
      expect(OMNI_MOTION.bookOpeningOverlayDelayMs).assertEqual(180);
      expect(OMNI_MOTION.shelfBgDepthScale).assertEqual(0.97);
      expect(OMNI_MOTION.navChromeExitShiftVp).assertEqual(24);
      expect(OMNI_MOTION.hudSpringDampingFraction).assertEqual(0.96);
      expect(OMNI_MOTION.hudSpringResponse).assertEqual(0.26);

      // When HERO launches book_1, ONLY HERO attaches the key
      expect(shouldAttachBookMorphKey('book_1', 'book_1', 'HERO', 'HERO', false)).assertTrue();
      expect(shouldAttachBookMorphKey('book_1', 'book_1', 'HERO', 'GRID', false)).assertFalse();
      expect(shouldAttachBookMorphKey('book_1', 'book_1', 'HERO', 'LIST', false)).assertFalse();

      // When LIST launches book_1, ONLY LIST attaches the key
      expect(shouldAttachBookMorphKey('book_1', 'book_1', 'LIST', 'LIST', false)).assertTrue();
      expect(shouldAttachBookMorphKey('book_1', 'book_1', 'LIST', 'GRID', false)).assertFalse();

      // Idle / non-targeted book: only GRID holds default key
      expect(shouldAttachBookMorphKey('book_2', 'book_1', 'HERO', 'GRID', false)).assertTrue();
      expect(shouldAttachBookMorphKey('book_2', 'book_1', 'HERO', 'HERO', false)).assertFalse();

      // reduceMotion or blank bookId disables morph key everywhere
      expect(shouldAttachBookMorphKey('book_1', 'book_1', 'HERO', 'HERO', true)).assertFalse();
      expect(shouldAttachBookMorphKey('   ', 'book_1', 'GRID', 'GRID', false)).assertFalse();
    });
  });
}
