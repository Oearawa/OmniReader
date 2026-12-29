import { describe, it, expect } from '@ohos/hypium';
import {
  CustomThemeRecord,
  ReplaceRuleContext,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  TtsSkipRuleConfig,
  TtsVoiceOption,
  clampReaderSettings,
} from 'core_model';
import { mapReaderSettingsToEpubRenderConfig } from 'engine_reader';
import { isPaletteDark, resolveTxtThemePalette } from '../main/ets/reader/TxtPageTurnRenderer';
import {
  MediaSessionAdapter,
  MediaSessionCommandCallbacks,
  TtsPlaybackEngine,
  TtsPlaybackStatus,
  TtsSpeechAdapter,
  TtsSpeechCallbacks,
} from '../main/ets/tts/TtsPlaybackEngine';

class MockVoiceSpeechAdapter implements TtsSpeechAdapter {
  private readonly voices: TtsVoiceOption[];
  callbacks: TtsSpeechCallbacks | null = null;
  spokenTexts: string[] = [];
  activeVoiceId: string | null = null;

  constructor(voices: TtsVoiceOption[]) {
    this.voices = voices;
  }

  async init(): Promise<void> {}
  setCallbacks(callbacks: TtsSpeechCallbacks): void {
    this.callbacks = callbacks;
  }

  async speak(text: string, requestId: string, _speed: number, _pitch: number): Promise<void> {
    this.spokenTexts.push(text);
    if (this.callbacks !== null) {
      this.callbacks.onStart(requestId);
    }
  }

  async stop(): Promise<void> {}
  async shutdown(): Promise<void> {}

  async listVoices(): Promise<TtsVoiceOption[]> {
    return this.voices;
  }

  async setVoice(voiceId: string | null): Promise<boolean> {
    if (voiceId === null) {
      this.activeVoiceId = null;
      return true;
    }
    for (let i = 0; i < this.voices.length; i++) {
      if (this.voices[i].voiceId === voiceId) {
        this.activeVoiceId = voiceId;
        return true;
      }
    }
    this.activeVoiceId = null;
    return false;
  }
}

class NoOpMediaAdapter implements MediaSessionAdapter {
  async startSession(_t: string, _c: string, _a: string, _cb: MediaSessionCommandCallbacks): Promise<void> {}
  async updateMetadata(_t: string, _c: string, _a: string): Promise<void> {}
  async updatePlaybackState(_s: TtsPlaybackStatus, _sp: number): Promise<void> {}
  async stopSession(): Promise<void> {}
}

export default function ttsVoiceSkipAndHeatmapTest(): void {
  describe('TtsVoiceSkipAndHeatmapTest', () => {
    it('chains_replace_rules_before_skip_rules_and_preserves_source', 0, async () => {
      const adapter = new MockVoiceSpeechAdapter([]);
      const engine = new TtsPlaybackEngine(adapter, new NoOpMediaAdapter());
      const rules: ReplaceRuleRecord[] = [
        {
          id: 'r1',
          name: '去广告',
          groupName: '',
          pattern: '【广告】',
          replacement: '',
          isRegex: false,
          enabled: true,
          scope: '',
          excludeScope: '',
          applyToTitle: false,
          applyToContent: true,
          sortOrder: 0,
          createdAt: 1,
          updatedAt: 1,
          deleted: false,
        },
      ];
      engine.setTextPreprocessor((bid: string, bTitle: string, raw: string): string => {
        const ctx: ReplaceRuleContext = { bookTitle: bTitle, bookId: bid, sourceId: '', target: 'content' };
        return ReplaceRuleEngine.applyToText(raw, rules, ctx, 1).text;
      });
      const skipCfg: TtsSkipRuleConfig = {
        skipBracketedNotes: true,
        skipUrlsAndEmails: true,
        skipSymbolOnlyLines: true,
        customSkipPatterns: ['^本章完$', '[broken('],
      };
      engine.setSkipRuleConfig(skipCfg);

      const rawChapter = '【广告】第一句（PS：作者说）。\n======\n见 https://example.com\n本章完';
      await engine.startChapter('b1', '书名', '作者', 0, '第一章', rawChapter);

      const firstSpoken = adapter.spokenTexts.length > 0 ? adapter.spokenTexts[0] : '';
      expect(firstSpoken.includes('广告')).assertFalse();
      expect(firstSpoken.includes('作者说')).assertFalse();
      expect(firstSpoken.includes('https://')).assertFalse();
      expect(firstSpoken.includes('======')).assertFalse();
      expect(firstSpoken.includes('第一句')).assertTrue();
    });

    it('lists_voices_switches_and_falls_back_when_missing', 0, async () => {
      const voices: TtsVoiceOption[] = [
        { voiceId: 'zh-CN:0', displayName: '中文标准女声', locale: 'zh-CN', quality: 400, isNetworkRequired: false },
        { voiceId: 'zh-CN:1', displayName: '中文磁性男声', locale: 'zh-CN', quality: 400, isNetworkRequired: false },
      ];
      const adapter = new MockVoiceSpeechAdapter(voices);
      const engine = new TtsPlaybackEngine(adapter, new NoOpMediaAdapter());

      const listed = await engine.listAvailableVoices();
      expect(listed.length).assertEqual(2);

      const ok = await engine.setVoiceId('zh-CN:1');
      expect(ok).assertTrue();
      expect(adapter.activeVoiceId).assertEqual('zh-CN:1');
      expect(engine.getSnapshot().selectedVoiceId).assertEqual('zh-CN:1');

      const missingOk = await engine.setVoiceId('zh-CN:999');
      expect(missingOk).assertFalse();
      expect(adapter.activeVoiceId === null).assertTrue();
      expect(engine.getSnapshot().selectedVoiceId === null).assertTrue();
    });

    it('resolves_custom_theme_for_canvas_and_epub_host_with_sepia_fallback', 0, () => {
      const custom: CustomThemeRecord = {
        themeId: 'midnight_blue',
        name: '午夜蓝',
        backgroundHex: '#101820',
        textHex: '#D6E2EC',
        secondaryTextHex: '#7A8E9E',
        accentHex: '#3B9EFF',
        isDark: true,
        createdAt: 1,
        updatedAt: 2,
        deleted: false,
      };
      const pal = resolveTxtThemePalette('custom:midnight_blue', [custom]);
      expect(pal.bgHex).assertEqual('#101820');
      expect(pal.textHex).assertEqual('#D6E2EC');
      expect(isPaletteDark(pal)).assertTrue();

      // Missing custom theme falls back to sepia
      const fallback = resolveTxtThemePalette('custom:missing_99', [custom]);
      expect(fallback.wireValue).assertEqual('sepia');
      expect(isPaletteDark(fallback)).assertFalse();

      // EPUB config carries customThemeColors and unified native typographyMode
      const settings = clampReaderSettings({ theme: 'custom:midnight_blue', typographyMode: 'publisher' });
      const epubCfg = mapReaderSettingsToEpubRenderConfig(settings, false, 'paginated', 0, 0, [custom]);
      expect(epubCfg.themeWire).assertEqual('custom:midnight_blue');
      expect(epubCfg.typographyMode).assertEqual('purified');
      expect(epubCfg.customThemeColors !== null && epubCfg.customThemeColors !== undefined).assertTrue();
      expect(epubCfg.customThemeColors?.background).assertEqual('#101820');
      expect(epubCfg.customThemeColors?.isDark).assertTrue();
    });

    it('strips_internal_omni_markers_and_reapplies_skip_rules_live', 0, async () => {
      const adapter = new MockVoiceSpeechAdapter([]);
      const engine = new TtsPlaybackEngine(adapter, new NoOpMediaAdapter());
      const chapter = '[[OMNI_RIGHT]]2008年10月20日\n①注：日文中的双关注释。\n正文开始朗读。';
      await engine.startChapter('b2', '测试书', '作者', 0, '译序', chapter);

      const firstSpoken = adapter.spokenTexts.length > 0 ? adapter.spokenTexts[0] : '';
      expect(firstSpoken.includes('[[OMNI_RIGHT]]')).assertFalse();
      expect(firstSpoken.includes('2008年10月20日')).assertTrue();

      engine.setSkipRuleConfig({
        skipBracketedNotes: true,
        skipUrlsAndEmails: true,
        skipSymbolOnlyLines: true,
        customSkipPatterns: ['^[①②③④⑤⑥⑦⑧⑨⑩]\\s*注[:：].*'],
      });
      expect(engine.getSnapshot().totalSentences).assertEqual(2);
    });

    it('aligns_sentence_offsets_to_raw_chapter_and_guards_prev_next_race', 0, async () => {
      const adapter = new MockVoiceSpeechAdapter([]);
      const engine = new TtsPlaybackEngine(adapter, new NoOpMediaAdapter());
      const rawChapter = '[[OMNI_RIGHT]]2008年10月20日\n\n\n第一句测试正文。\n\n第二句高亮对齐验证。\n第三句尾声。';
      await engine.startChapter('b3', '测试书', '作者', 0, '第一章', rawChapter);

      await engine.nextSentence();
      const snap1 = engine.getSnapshot();
      expect(snap1.currentSentenceText).assertEqual('第一句测试正文。');
      expect(rawChapter.substring(snap1.sentenceStartOffset ?? 0, snap1.sentenceEndOffset ?? 0)).assertEqual('第一句测试正文。');

      await engine.nextSentence();
      const snap2 = engine.getSnapshot();
      expect(snap2.currentSentenceText).assertEqual('第二句高亮对齐验证。');
      expect(rawChapter.substring(snap2.sentenceStartOffset ?? 0, snap2.sentenceEndOffset ?? 0)).assertEqual('第二句高亮对齐验证。');

      // Stale completion callback must be ignored
      engine.handleSpeechComplete('omnitts1');
      expect(engine.getSnapshot().currentSentenceText).assertEqual('第二句高亮对齐验证。');

      await engine.previousSentence();
      expect(engine.getSnapshot().currentSentenceText).assertEqual('第一句测试正文。');
    });
  });
}
