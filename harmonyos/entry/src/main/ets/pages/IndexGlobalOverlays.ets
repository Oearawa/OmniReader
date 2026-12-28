import { common } from '@kit.AbilityKit';
import {
  AppStatePersistenceCoordinator,
  Book,
  CustomThemeRecord,
  FeatureModuleConfig,
  ReaderSettings,
  ReplaceRuleRecord,
  TtsSkipRuleConfig,
  createDefaultReaderSettings,
  createDefaultTtsSkipRuleConfig,
  resolveActiveCustomTheme,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import {
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  resolveMotionDurationMs,
} from '../common/OmniDesignTokens';
import { HarmonyArkDataPersistenceStore } from '../persistence/HarmonyArkDataPersistenceStore';
import { copyTextToPasteboard } from '../reader/ReaderAnnotationSupport';
import { AllBooksNotesExportModal } from '../reader/WeReadReaderHud';
import { ReplaceRulesView } from '../reader/ReplaceRulesView';
import { LanTransferView } from '../transfer/LanTransferView';
import { OpdsCatalogView } from '../transfer/OpdsCatalogView';
import { TtsFloatingBar } from '../tts/TtsFloatingBar';
import { TtsEngineSnapshot, TtsPlaybackEngine } from '../tts/TtsPlaybackEngine';
import { TtsSleepTimerController, TtsSleepTimerMode } from '../tts/TtsSleepTimerController';
import { BookImportProgress, createIdleBookImportProgress } from '../reader';
import {
  BookImportProgressOverlay,
  BookOpeningOverlay,
  BookOpeningUiState,
  IndexActiveOverlay,
  IndexBannerState,
  ReplaceRulesUiState,
  TtsVoiceModalHost,
} from './IndexModalOverlays';

export function cloneReaderSettingsWithTtsRate(
  current: ReaderSettings,
  nextSpeed: number,
): ReaderSettings {
  return {
    schemaVersion: current.schemaVersion,
    theme: current.theme,
    fontSizeSp: current.fontSizeSp,
    lineHeightMultiplier: current.lineHeightMultiplier,
    letterSpacingEm: current.letterSpacingEm,
    paragraphSpacingDp: current.paragraphSpacingDp,
    horizontalMarginDp: current.horizontalMarginDp,
    paragraphSpacingEm: current.paragraphSpacingEm,
    firstLineIndent: current.firstLineIndent,
    fontFamily: current.fontFamily,
    typographyMode: current.typographyMode,
    darkMode: current.darkMode,
    keepScreenOn: current.keepScreenOn,
    volumeKeyTurn: current.volumeKeyTurn,
    volumeKeyInvert: current.volumeKeyInvert,
    leftTapNextPage: current.leftTapNextPage,
    preloadChapterCount: current.preloadChapterCount,
    pageTurnMode: current.pageTurnMode,
    dualColumnMode: current.dualColumnMode,
    ttsSpeechRate: nextSpeed,
    chineseConversionMode: current.chineseConversionMode,
    tapZonePreset: current.tapZonePreset,
    nineGridTapActions: current.nineGridTapActions,
    autoTurnIntervalSec: current.autoTurnIntervalSec,
    featureModules: current.featureModules,
    updatedAt: Date.now(),
  };
}

export function cloneReaderSettingsWithTheme(
  current: ReaderSettings,
  nextTheme: string,
): ReaderSettings {
  return {
    schemaVersion: current.schemaVersion,
    theme: nextTheme,
    fontSizeSp: current.fontSizeSp,
    lineHeightMultiplier: current.lineHeightMultiplier,
    letterSpacingEm: current.letterSpacingEm,
    paragraphSpacingDp: current.paragraphSpacingDp,
    horizontalMarginDp: current.horizontalMarginDp,
    paragraphSpacingEm: current.paragraphSpacingEm,
    firstLineIndent: current.firstLineIndent,
    fontFamily: current.fontFamily,
    typographyMode: current.typographyMode,
    darkMode: current.darkMode,
    keepScreenOn: current.keepScreenOn,
    volumeKeyTurn: current.volumeKeyTurn,
    volumeKeyInvert: current.volumeKeyInvert,
    leftTapNextPage: current.leftTapNextPage,
    preloadChapterCount: current.preloadChapterCount,
    pageTurnMode: current.pageTurnMode,
    dualColumnMode: current.dualColumnMode,
    ttsSpeechRate: current.ttsSpeechRate,
    chineseConversionMode: current.chineseConversionMode,
    tapZonePreset: current.tapZonePreset,
    nineGridTapActions: current.nineGridTapActions,
    autoTurnIntervalSec: current.autoTurnIntervalSec,
    featureModules: current.featureModules,
    updatedAt: Date.now(),
  };
}

@Component
export struct IndexGlobalOverlays {
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop activeOverlay: IndexActiveOverlay = 'NONE';
  @Prop selectedBook: Book | null = null;
  @Prop books: Book[] = [];
  @Prop appIsDark: boolean = false;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop readerSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop customThemes: CustomThemeRecord[] = [];
  @Prop replaceRulesState: ReplaceRulesUiState = {
    rules: [],
    revision: 1,
    bookEnabledMap: {},
  };
  @Prop currentBookReplaceEnabled: boolean = true;
  @Prop bannerState: IndexBannerState = {
    syncBannerMessage: '',
    exitPromptMessage: '',
    continuationBannerMessage: '',
  };
  @Prop exportAllNotesMarkdown: string = '';
  @Prop ttsSnapshot: TtsEngineSnapshot = {
    status: 'IDLE',
    bookId: '',
    bookTitle: '',
    bookAuthor: '',
    chapterIndex: 0,
    chapterTitle: '',
    sentenceIndex: 0,
    totalSentences: 0,
    currentSentenceText: '',
    currentCharOffset: 0,
    speed: 1.0,
    pitch: 1.0,
    errorMessage: '',
  };
  @Prop ttsSkipConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  @Prop @Watch('onOpeningOverlayChanged') openingOverlay: BookOpeningUiState = {
    isOpeningBook: false,
    openingStageMessage: '',
  };
  @Prop importProgress: BookImportProgress = createIdleBookImportProgress();
  @State private showDelayedOpeningOverlay: boolean = false;
  private openingDelayTimerId: number = -1;

  private clearOpeningDelayTimer(): void {
    if (this.openingDelayTimerId >= 0) {
      clearTimeout(this.openingDelayTimerId);
      this.openingDelayTimerId = -1;
    }
  }

  private setDelayedOpeningOverlayVisible(visible: boolean): void {
    if (this.showDelayedOpeningOverlay === visible) {
      return;
    }
    if (this.reduceMotion) {
      this.showDelayedOpeningOverlay = visible;
      return;
    }
    try {
      this.getUIContext().animateTo(
        { duration: 180, curve: Curve.EaseOut },
        () => {
          this.showDelayedOpeningOverlay = visible;
        },
      );
    } catch {
      this.showDelayedOpeningOverlay = visible;
    }
  }

  private onOpeningOverlayChanged(): void {
    this.clearOpeningDelayTimer();
    if (!this.openingOverlay.isOpeningBook) {
      this.setDelayedOpeningOverlayVisible(false);
      return;
    }
    this.setDelayedOpeningOverlayVisible(false);
    this.openingDelayTimerId = setTimeout(() => {
      this.openingDelayTimerId = -1;
      if (this.openingOverlay.isOpeningBook) {
        this.setDelayedOpeningOverlayVisible(true);
      }
    }, OMNI_MOTION.bookOpeningOverlayDelayMs);
  }

  aboutToDisappear(): void {
    this.clearOpeningDelayTimer();
  }

  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  getTtsEngine: () => TtsPlaybackEngine | null = () => null;
  getSleepTimerController: () => TtsSleepTimerController | null = () => null;

  onDismissOverlay: () => void = () => {};
  onOpenOverlay: (overlay: IndexActiveOverlay) => void = () => {};
  onBookImported: (book: Book, isManagedCopy: boolean) => Promise<void> = async () => {};
  onOpenBook: (book: Book) => void = () => {};
  onOpenBookById: (bookId: string) => void = () => {};
  onToggleBookReplaceEnabled: (enabled: boolean) => void = () => {};
  onReplaceRulesChanged: (rules: ReplaceRuleRecord[]) => void = () => {};
  onSetSyncBannerMessage: (msg: string) => void = () => {};
  onClearExportAllNotesMarkdown: () => void = () => {};
  onExportNotesMarkdownToFile: (markdown: string) => void = () => {};
  onCycleTtsSpeed: (nextSpeed: number) => void = () => {};
  onSelectSleepTimerMode: (mode: TtsSleepTimerMode) => void = () => {};
  onCloseTts: () => void = () => {};
  onSaveTtsSkipConfig: (cfg: TtsSkipRuleConfig) => void = () => {};
  onCancelOpeningBook: () => void = () => {};

  private isReaderDark(): boolean {
    if (this.selectedBook === null) {
      return this.appIsDark;
    }
    return this.readerSettings.theme === 'dark' ||
      (resolveActiveCustomTheme(this.readerSettings.theme, this.customThemes)?.isDark === true);
  }

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  private scrimFadeTransition(): TransitionEffect {
    if (this.reduceMotion) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private toastFadeTransition(): TransitionEffect {
    if (this.reduceMotion) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.EaseOut });
  }

  private fadeOverlayTransition(): TransitionEffect {
    const enterMs: number = resolveMotionDurationMs(OMNI_MOTION.sheetEnterMs, this.reduceMotion);
    const exitMs: number = resolveMotionDurationMs(OMNI_MOTION.sheetExitMs, this.reduceMotion);
    if (enterMs === 0 && exitMs === 0) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: enterMs, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.animation({ duration: exitMs, curve: Curve.FastOutSlowIn }),
    );
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.selectedBook === null && this.activeOverlay === 'LAN_TRANSFER' && this.featureModules().transferAndOpdsEnabled) {
        Column() {
          LanTransferView({
          abilityContext: this.getUIContext().getHostContext() as common.UIAbilityContext,
          existingBooksProvider: async (): Promise<Book[]> => this.books.slice(),
          onBookImported: async (book: Book, isManagedCopy: boolean): Promise<void> => {
            await this.onBookImported(book, isManagedCopy);
          },
          onOpenBookById: (bookId: string): void => {
            this.onOpenBookById(bookId);
          },
          onDismiss: (): void => {
            this.onDismissOverlay();
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (this.selectedBook === null && this.activeOverlay === 'OPDS_CATALOG' && this.featureModules().transferAndOpdsEnabled) {
        Column() {
          OpdsCatalogView({
          abilityContext: this.getUIContext().getHostContext() as common.UIAbilityContext,
          catalogDao: this.arkDataStore !== null ? this.arkDataStore.opdsCatalogs : null,
          existingBooksProvider: async (): Promise<Book[]> => this.books.slice(),
          onBookImported: async (book: Book, isManagedCopy: boolean): Promise<void> => {
            await this.onBookImported(book, isManagedCopy);
          },
          onOpenBook: (book: Book): void => {
            this.onOpenBook(book);
          },
          onDismiss: (): void => {
            this.onDismissOverlay();
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (this.activeOverlay === 'REPLACE_RULES') {
        Column() {
          ReplaceRulesView({
          rules: this.replaceRulesState.rules,
          currentBookId: this.selectedBook !== null ? this.selectedBook.bookId : '',
          currentBookTitle: this.selectedBook !== null ? this.selectedBook.title : '',
          bookReplaceEnabled: this.selectedBook !== null ? this.currentBookReplaceEnabled : true,
          onToggleBookReplaceEnabled: (enabled: boolean): void => {
            this.onToggleBookReplaceEnabled(enabled);
          },
          onUpsertRule: async (rule: ReplaceRuleRecord): Promise<void> => {
            if (this.persistenceCoordinator !== null) {
              await this.persistenceCoordinator.upsertReplaceRule(rule);
              this.onReplaceRulesChanged(await this.persistenceCoordinator.listActiveReplaceRules());
            }
          },
          onToggleRuleEnabled: async (id: string, enabled: boolean): Promise<void> => {
            if (this.persistenceCoordinator !== null) {
              await this.persistenceCoordinator.setReplaceRuleEnabled(id, enabled);
              this.onReplaceRulesChanged(await this.persistenceCoordinator.listActiveReplaceRules());
            }
          },
          onDeleteRule: async (id: string): Promise<void> => {
            if (this.persistenceCoordinator !== null) {
              await this.persistenceCoordinator.softDeleteReplaceRule(id);
              this.onReplaceRulesChanged(await this.persistenceCoordinator.listActiveReplaceRules());
            }
          },
          onImportRules: async (imported: ReplaceRuleRecord[]): Promise<void> => {
            if (this.persistenceCoordinator !== null) {
              await this.persistenceCoordinator.upsertReplaceRules(imported);
              this.onReplaceRulesChanged(await this.persistenceCoordinator.listActiveReplaceRules());
            }
          },
          onExportJson: (json: string): void => {
            copyTextToPasteboard(json);
            this.onSetSyncBannerMessage('已复制替换净化规则 JSON 到剪贴板');
          },
          onDismiss: (): void => {
            this.onDismissOverlay();
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (this.bannerState.syncBannerMessage.length > 0) {
        Column() {
          Blank()
          Text(this.bannerState.syncBannerMessage)
            .fontSize(13)
            .fontColor('#FFFFFF')
            .backgroundColor('#CC1F2937')
            .padding({ left: 18, right: 18, top: 10, bottom: 10 })
            .borderRadius(20)
            .margin({ bottom: this.bottomSafeAreaVp + 72 })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
        .transition(this.toastFadeTransition())
      }

      if (this.bannerState.exitPromptMessage.length > 0) {
        Column() {
          Blank()
          Text(this.bannerState.exitPromptMessage)
            .fontSize(13)
            .fontColor('#FFFFFF')
            .backgroundColor('#CC1F2937')
            .padding({ left: 18, right: 18, top: 10, bottom: 10 })
            .borderRadius(20)
            .margin({ bottom: this.bottomSafeAreaVp + 72 })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
        .transition(this.toastFadeTransition())
      }

      if (this.exportAllNotesMarkdown.length > 0 && this.selectedBook === null) {
        Column() {
          AllBooksNotesExportModal({
            markdown: this.exportAllNotesMarkdown,
            onCopyAll: () => {
              copyTextToPasteboard(this.exportAllNotesMarkdown);
              this.onClearExportAllNotesMarkdown();
              this.onSetSyncBannerMessage('已复制全部笔记到剪贴板');
            },
            onExportFile: () => {
              this.onExportNotesMarkdownToFile(this.exportAllNotesMarkdown);
            },
            onDismiss: () => {
              this.onClearExportAllNotesMarkdown();
            },
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      // Persistent Floating Mini TTS Playback Bar (synced with AVSession)
      if (this.featureModules().ttsEnabled) {
        TtsFloatingBar({
          snapshot: this.ttsSnapshot,
          isDark: this.isReaderDark(),
          sleepTimerController: this.getSleepTimerController(),
          onOpenVoiceAndSkipSheet: () => {
            this.onOpenOverlay('TTS_VOICE');
          },
          onTogglePlayPause: () => {
            const engine = this.getTtsEngine();
            if (engine !== null) {
              engine.togglePlayPause();
            }
          },
          onNextChapter: () => {
            const engine = this.getTtsEngine();
            if (engine !== null) {
              engine.nextChapter();
            }
          },
          onCycleSpeed: (nextSpeed: number) => {
            this.onCycleTtsSpeed(nextSpeed);
          },
          onSelectSleepTimerMode: (mode: TtsSleepTimerMode) => {
            this.onSelectSleepTimerMode(mode);
          },
          onToggleFollowReading: () => {
            const engine = this.getTtsEngine();
            if (engine !== null) {
              engine.setFollowReading(!(this.ttsSnapshot.followReading ?? true));
            }
          },
          onClose: () => {
            this.onCloseTts();
          },
        })
      }

      if (this.activeOverlay === 'TTS_VOICE' && this.featureModules().ttsEnabled) {
        Column() {
          TtsVoiceModalHost({
            selectedVoiceId: this.ttsSnapshot.selectedVoiceId ?? '',
            skipConfig: this.ttsSkipConfig,
            isDark: this.isReaderDark(),
            ttsEngine: this.getTtsEngine(),
            arkDataStore: this.arkDataStore,
            onSaveSkipConfig: (cfg: TtsSkipRuleConfig) => {
              this.onSaveTtsSkipConfig(cfg);
            },
            onDismiss: () => {
              this.onDismissOverlay();
            },
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (this.openingOverlay.isOpeningBook && this.showDelayedOpeningOverlay) {
        Column() {
          BookOpeningOverlay({
            stageMessage: this.openingOverlay.openingStageMessage,
            isDark: this.appIsDark,
            onCancel: () => {
              this.clearOpeningDelayTimer();
              this.setDelayedOpeningOverlayVisible(false);
              this.onCancelOpeningBook();
            },
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.fadeOverlayTransition())
      }

      if (this.importProgress.isImporting) {
        Column() {
          BookImportProgressOverlay({
            progress: this.importProgress,
            isDark: this.appIsDark,
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.fadeOverlayTransition())
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
