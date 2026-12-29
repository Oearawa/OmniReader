import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  Book,
  Locator,
  ReadingSessionRecord,
  ReadingTimerTracker,
  ReplaceRuleContext,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  TtsSkipRuleConfig,
  epochMsToLocalDateKey,
} from 'core_model';
import { HarmonyPersistenceFacade } from '../persistence';
import {
  CoreSpeechTtsAdapter,
  HarmonyMediaSessionAdapter,
  TtsChapterProvider,
  TtsEngineSnapshot,
  TtsPlaybackEngine,
  TtsSleepTimerController,
  TtsSleepTimerMode,
} from '../tts';
import { IndexUiBridge } from './IndexControllerTypes';
import { cloneReaderSettingsWithTtsRate } from './IndexGlobalOverlays';

/**
 * Domain controller for lazy TTS playback, sleep timer, and reading session timer tracking.
 */
export class IndexTtsAndTimerController {
  private readonly persistence: HarmonyPersistenceFacade;
  private readonly ui: IndexUiBridge;
  private readonly onStatsRefreshRequested: () => void;

  private ttsEngine: TtsPlaybackEngine | null = null;
  private ttsSleepTimerController: TtsSleepTimerController | null = null;
  private ttsInitialized: boolean = false;
  private ttsInitPromise: Promise<TtsPlaybackEngine | null> | null = null;
  private readingFlushTimerId: number = -1;
  private readonly readingTimerTracker: ReadingTimerTracker;

  constructor(
    persistence: HarmonyPersistenceFacade,
    ui: IndexUiBridge,
    onStatsRefreshRequested: () => void,
  ) {
    this.persistence = persistence;
    this.ui = ui;
    this.onStatsRefreshRequested = onStatsRefreshRequested;
    this.readingTimerTracker = new ReadingTimerTracker(
      (): number => Date.now(),
      epochMsToLocalDateKey,
      180000,
      60000,
      5,
      (record: ReadingSessionRecord): void => {
        this.persistence.recordReadingSession(record).catch(() => {});
      },
    );
  }

  getTtsEngine(): TtsPlaybackEngine | null {
    return this.ttsEngine;
  }

  ensureTtsSleepTimerController(): TtsSleepTimerController {
    if (this.ttsSleepTimerController === null) {
      this.ttsSleepTimerController = new TtsSleepTimerController(
        () => Date.now(),
        (msg: string) => {
          this.ttsEngine?.pause();
          this.ui.setSyncBannerMessage(msg);
        },
      );
    }
    return this.ttsSleepTimerController;
  }

  async ensureTtsInitialized(): Promise<TtsPlaybackEngine | null> {
    if (!this.ui.getFeatureModules().ttsEnabled) {
      return null;
    }
    if (this.ttsInitialized && this.ttsEngine !== null) {
      return this.ttsEngine;
    }
    if (this.ttsInitPromise !== null) {
      return this.ttsInitPromise;
    }
    this.ttsInitPromise = (async (): Promise<TtsPlaybackEngine | null> => {
      try {
        const hostContext = this.ui.getHostAbilityContext();
        const engine = new TtsPlaybackEngine(
          new CoreSpeechTtsAdapter(),
          new HarmonyMediaSessionAdapter(hostContext),
        );
        engine.setStateListener((snap: TtsEngineSnapshot) => {
          this.ui.setTtsSnapshot(snap);
        });
        engine.setProgressSyncListener((chapterIndex: number, charOffset: number, anchorText: string) => {
          const sel = this.ui.getSelectedBook();
          const snap = this.ui.getTtsSnapshot();
          if (sel !== null && sel.bookId === snap.bookId) {
            const updatedLocator: Locator = {
              format: sel.format,
              progressRatio: sel.progressRatio,
              chapterIndex,
              chapterTitle: snap.chapterTitle,
              charOffset,
              anchorText,
            };
            this.ui.publishContinuationSnapshot(sel, updatedLocator);
          }
        });
        engine.setSpeed(this.ui.getReaderSettings().ttsSpeechRate);
        engine.setChapterCompletedListener((completedCh: number) => {
          this.ensureTtsSleepTimerController().onChapterCompleted(completedCh);
        });
        this.ttsEngine = engine;
        this.refreshTtsReplacePreprocessor();
        const skipCfg = await this.persistence.loadTtsSkipRuleConfig();
        this.ui.setTtsSkipConfig(skipCfg);
        engine.setSkipRuleConfig(skipCfg);
        const savedVoiceId = await this.persistence.loadTtsVoiceId();
        if (savedVoiceId !== null) {
          await engine.setVoiceId(savedVoiceId);
        }
        this.ttsInitialized = true;
        return engine;
      } catch (err) {
        hilog.warn(0x0000, 'YueDu', 'ensureTtsInitialized failed: %{public}s', `${err}`);
        return null;
      } finally {
        this.ttsInitPromise = null;
      }
    })();
    return this.ttsInitPromise;
  }

  refreshTtsReplacePreprocessor(): void {
    if (this.ttsEngine === null) {
      return;
    }
    const rulesState = this.ui.getReplaceRulesState();
    const activeRules = rulesState.rules.filter((r: ReplaceRuleRecord) => !r.deleted && r.enabled);
    const rev = rulesState.revision;
    const enabledMap = rulesState.bookEnabledMap;
    this.ttsEngine.setTextPreprocessor((bid: string, bTitle: string, rawText: string): string => {
      const bookOn = enabledMap[bid] !== false;
      if (!bookOn || activeRules.length === 0) {
        return rawText;
      }
      const ctx: ReplaceRuleContext = {
        bookTitle: bTitle,
        bookId: bid,
        sourceId: '',
        target: 'content',
      };
      return ReplaceRuleEngine.applyToText(rawText, activeRules, ctx, rev).text;
    });
  }

  handleRequestStartTts(
    book: Book,
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider,
  ): void {
    if (!this.ui.getFeatureModules().ttsEnabled) {
      return;
    }
    this.ensureTtsInitialized().then((engine: TtsPlaybackEngine | null) => {
      if (engine === null || !this.ui.getFeatureModules().ttsEnabled) {
        return;
      }
      engine.setChapterProvider(provider);
      engine.startChapter(
        book.bookId,
        book.title,
        book.author,
        chapterIndex,
        chapterTitle,
        chapterText,
        charOffset,
      );
    }).catch(() => {});
  }

  openTtsVoiceOverlay(): void {
    if (!this.ui.getFeatureModules().ttsEnabled) {
      return;
    }
    this.ensureTtsInitialized().then(() => {
      this.ui.setActiveOverlay('TTS_VOICE');
    }).catch(() => {});
  }

  onCycleTtsSpeed(nextSpeed: number): void {
    if (this.ttsEngine !== null) {
      this.ttsEngine.setSpeed(nextSpeed);
    }
    this.ui.persistReaderSettingsObject(cloneReaderSettingsWithTtsRate(this.ui.getReaderSettings(), nextSpeed));
  }

  onSelectSleepTimerMode(mode: TtsSleepTimerMode): void {
    this.ensureTtsSleepTimerController().setMode(mode, this.ui.getTtsSnapshot().chapterIndex);
  }

  onCloseTts(): void {
    this.ensureTtsSleepTimerController().clear();
    if (this.ttsEngine !== null) {
      this.ttsEngine.stop();
    }
  }

  onSaveTtsSkipConfig(cfg: TtsSkipRuleConfig): void {
    this.ui.setTtsSkipConfig(cfg);
    if (this.ttsEngine !== null) {
      this.ttsEngine.setSkipRuleConfig(cfg);
    }
    this.persistence.saveTtsSkipRuleConfig(cfg).catch(() => {});
  }

  stopTtsIfDisabled(): void {
    if (this.ttsSleepTimerController !== null) {
      this.ttsSleepTimerController.clear();
    }
    if (this.ttsEngine !== null) {
      this.ttsEngine.stop();
    }
  }

  startReadingTimerForBook(book: Book): void {
    const cfg = this.ui.getCloudSyncState().webDavConfig;
    const devId = cfg !== null && cfg.deviceId.length > 0 ? cfg.deviceId : 'harmony-default';
    this.readingTimerTracker.startSession(
      book.bookId,
      book.partialHash ?? '',
      book.title,
      devId,
    );
    if (this.readingFlushTimerId >= 0) {
      clearInterval(this.readingFlushTimerId);
    }
    this.readingFlushTimerId = setInterval(() => {
      this.readingTimerTracker.flushIfNeeded(false);
    }, 60000);
  }

  stopReadingTimerAndRefresh(): void {
    if (this.readingFlushTimerId >= 0) {
      clearInterval(this.readingFlushTimerId);
      this.readingFlushTimerId = -1;
    }
    this.readingTimerTracker.stopAndFlush();
    if (this.ui.getFeatureModules().statsAndCustomStylingEnabled) {
      this.onStatsRefreshRequested();
    }
  }

  onUserInteraction(): void {
    this.readingTimerTracker.onUserInteraction();
  }

  onForeground(): void {
    this.readingTimerTracker.onForeground();
  }

  onBackground(): void {
    this.readingTimerTracker.onBackground();
    if (this.ttsEngine !== null) {
      const snap = this.ttsEngine.getSnapshot();
      if (snap.status === 'PLAYING' && !(snap.backgroundPlaybackEnabled ?? true)) {
        void this.ttsEngine.pause();
      }
    }
  }

  dispose(): void {
    this.stopReadingTimerAndRefresh();
    if (this.ttsSleepTimerController !== null) {
      this.ttsSleepTimerController.clear();
      this.ttsSleepTimerController = null;
    }
    if (this.ttsEngine !== null) {
      this.ttsEngine.shutdown();
      this.ttsEngine = null;
    }
  }
}
