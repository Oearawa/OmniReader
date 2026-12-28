import {
  AppStatePersistenceCoordinator,
  Book,
  CustomThemeRecord,
  FeatureModuleConfig,
  Locator,
  ReaderPageTurnMode,
  ReaderSettings,
  ReplaceRuleRecord,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import { HarmonyArkDataPersistenceStore } from '../persistence';
import { applyKeepScreenOn } from '../common/WindowSystemBarHelper';
import {
  EpubReaderView,
  PdfReaderView,
  TxtReaderView,
  resolveTxtThemePalette,
} from '../reader';
import { TtsChapterProvider } from '../tts';

@Component
export struct ReaderSessionHost {
  @Prop book: Book;
  @Prop fallbackSampleText: string = '';
  @Prop webDavConfig: WebDavConfig | null = null;
  @Prop readerSettings: ReaderSettings;
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  @Prop replaceRules: ReplaceRuleRecord[] = [];
  @Prop replaceRulesRevision: number = 0;
  @Prop bookReplaceEnabled: boolean = true;
  @Prop customThemes: CustomThemeRecord[] = [];

  onCloseBook: () => void = () => {};
  onOpenReplaceRules: () => void = () => {};
  onUpsertCustomTheme: (record: CustomThemeRecord) => void = () => {};
  onDeleteCustomTheme: (themeId: string) => void = () => {};
  onRefreshOnlineUpdates: () => void = () => {};
  onBookMetadataUpdated: (updated: Book) => void = () => {};
  onPromoteToBookshelf: (book: Book) => void = () => {};
  onLocatorUpdated: (loc: Locator) => void = () => {};
  onReaderSettingsChanged: (updated: ReaderSettings) => void = () => {};
  onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => void = () => {};
  onRequestStartTts: (
    book: Book,
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider,
  ) => void = () => {};

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  aboutToAppear(): void {
    applyKeepScreenOn(this.readerSettings.keepScreenOn ?? false);
  }

  aboutToDisappear(): void {
    applyKeepScreenOn(false);
  }

  private buildSettingsWithPageTurn(mode: ReaderPageTurnMode): ReaderSettings {
    return {
      schemaVersion: this.readerSettings.schemaVersion,
      theme: this.readerSettings.theme,
      fontSizeSp: this.readerSettings.fontSizeSp,
      lineHeightMultiplier: this.readerSettings.lineHeightMultiplier,
      letterSpacingEm: this.readerSettings.letterSpacingEm,
      paragraphSpacingDp: this.readerSettings.paragraphSpacingDp,
      horizontalMarginDp: this.readerSettings.horizontalMarginDp,
      paragraphSpacingEm: this.readerSettings.paragraphSpacingEm,
      firstLineIndent: this.readerSettings.firstLineIndent,
      fontFamily: this.readerSettings.fontFamily,
      typographyMode: this.readerSettings.typographyMode,
      darkMode: this.readerSettings.darkMode,
      keepScreenOn: this.readerSettings.keepScreenOn,
      volumeKeyTurn: this.readerSettings.volumeKeyTurn,
      volumeKeyInvert: this.readerSettings.volumeKeyInvert,
      leftTapNextPage: this.readerSettings.leftTapNextPage,
      preloadChapterCount: this.readerSettings.preloadChapterCount,
      pageTurnMode: mode,
      dualColumnMode: this.readerSettings.dualColumnMode,
      ttsSpeechRate: this.readerSettings.ttsSpeechRate,
      chineseConversionMode: this.readerSettings.chineseConversionMode,
      tapZonePreset: this.readerSettings.tapZonePreset,
      nineGridTapActions: this.readerSettings.nineGridTapActions,
      autoTurnIntervalSec: this.readerSettings.autoTurnIntervalSec,
      featureModules: this.readerSettings.featureModules,
      updatedAt: Date.now(),
    };
  }

  private handleStartTts(
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    charOffset: number,
    provider: TtsChapterProvider,
  ): void {
    if (!this.featureModules().ttsEnabled) {
      return;
    }
    this.onRequestStartTts(
      this.book,
      chapterIndex,
      chapterTitle,
      chapterText,
      charOffset,
      provider,
    );
  }

  build() {
    Column() {
      if (this.book.format === 'TXT' || this.book.format === 'WEB') {
        TxtReaderView({
          book: this.book,
          fallbackSampleText: this.fallbackSampleText,
          webDavConfig: this.webDavConfig,
          persistenceCoordinator: this.persistenceCoordinator,
          initialPageTurnMode: this.readerSettings.pageTurnMode,
          initialReaderSettings: this.readerSettings,
          replaceRules: this.replaceRules,
          replaceRulesRevision: this.replaceRulesRevision,
          bookReplaceEnabled: this.bookReplaceEnabled,
          customThemes: this.customThemes,
          onUpsertCustomTheme: (rec: CustomThemeRecord) => {
            this.onUpsertCustomTheme(rec);
          },
          onDeleteCustomTheme: (tid: string) => {
            this.onDeleteCustomTheme(tid);
          },
          onOpenReplaceRulesClick: () => {
            this.onOpenReplaceRules();
          },
          onPromoteToBookshelf: () => {
            this.onPromoteToBookshelf(this.book);
          },
          onBack: () => {
            this.onCloseBook();
            this.onRefreshOnlineUpdates();
          },
          onBookMetadataUpdated: (updated: Book) => {
            this.onBookMetadataUpdated(updated);
          },
          onLocatorUpdated: (loc: Locator) => {
            this.onLocatorUpdated(loc);
          },
          onReaderSettingsChanged: (updated: ReaderSettings) => {
            this.onReaderSettingsChanged(updated);
          },
          onPageTurnModeChanged: (mode: ReaderPageTurnMode) => {
            this.onReaderSettingsChanged(this.buildSettingsWithPageTurn(mode));
          },
          onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => {
            this.onRegisterOverlayDismiss(dismissFn);
          },
          onStartTts: (
            chapterIndex: number,
            chapterTitle: string,
            chapterText: string,
            charOffset: number,
            provider: TtsChapterProvider,
          ) => {
            this.handleStartTts(chapterIndex, chapterTitle, chapterText, charOffset, provider);
          },
        })
      } else if (this.book.format === 'PDF') {
        PdfReaderView({
          book: this.book,
          webDavConfig: this.webDavConfig,
          persistenceCoordinator: this.persistenceCoordinator,
          initialReaderSettings: this.readerSettings,
          onBack: () => {
            this.onCloseBook();
          },
          onLocatorUpdated: (loc: Locator) => {
            this.onLocatorUpdated(loc);
          },
          onReaderSettingsChanged: (updated: ReaderSettings) => {
            this.onReaderSettingsChanged(updated);
          },
          onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => {
            this.onRegisterOverlayDismiss(dismissFn);
          },
        })
      } else {
        EpubReaderView({
          book: this.book,
          webDavConfig: this.webDavConfig,
          persistenceCoordinator: this.persistenceCoordinator,
          initialReaderSettings: this.readerSettings,
          replaceRules: this.replaceRules,
          replaceRulesRevision: this.replaceRulesRevision,
          bookReplaceEnabled: this.bookReplaceEnabled,
          customThemes: this.customThemes,
          onUpsertCustomTheme: (rec: CustomThemeRecord) => {
            this.onUpsertCustomTheme(rec);
          },
          onDeleteCustomTheme: (tid: string) => {
            this.onDeleteCustomTheme(tid);
          },
          onOpenReplaceRulesClick: () => {
            this.onOpenReplaceRules();
          },
          onBack: () => {
            this.onCloseBook();
          },
          onBookMetadataUpdated: (updated: Book) => {
            this.onBookMetadataUpdated(updated);
          },
          onLocatorUpdated: (loc: Locator) => {
            this.onLocatorUpdated(loc);
          },
          onReaderSettingsChanged: (updated: ReaderSettings) => {
            this.onReaderSettingsChanged(updated);
          },
          onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => {
            this.onRegisterOverlayDismiss(dismissFn);
          },
          onStartTts: (
            chapterIndex: number,
            chapterTitle: string,
            chapterText: string,
            charOffset: number,
            provider: TtsChapterProvider,
          ) => {
            this.handleStartTts(chapterIndex, chapterTitle, chapterText, charOffset, provider);
          },
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(resolveTxtThemePalette(this.readerSettings.theme, this.customThemes).bgHex)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
