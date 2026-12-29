import {
  AppStatePersistenceCoordinator,
  Book,
  FeatureModuleConfig,
  HighlightNoteRecord,
  ReaderSettings,
  createDefaultReaderSettings,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import {
  HarmonyAssetCredentialStore,
  WebDavConfig,
} from 'core_sync';
import { BREAKPOINT_STORAGE_KEY, BreakpointType } from '../common/BreakpointSystem';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveMotionDurationMs,
  resolveOmniSurfacePalette,
  resolveSubPageTransitionMode,
} from '../common/OmniDesignTokens';
import {
  OmniGroupedCard,
  OmniMetricCell,
  OmniPressable,
} from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadSheetDragHandle,
  WeReadTonalPillButton,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  WINDOW_WIDTH_VP_KEY,
  resolveTopSafeAreaPaddingVp,
} from '../common/WindowSystemBarHelper';
import { BackupPreviewCounts } from '../persistence/LocalBackupManager';
import {
  DARK_MODE_OPTIONS,
  PAGE_TURN_OPTIONS,
  PRELOAD_COUNT_OPTIONS,
  PickerOptionItem,
  SettingsOverviewStats,
  SettingsPaneLayoutSpec,
  SettingsPickerKind,
  SettingsTabView,
  cloneSettingsWithPickerSelection,
  darkModeDisplayLabel,
  pageTurnModeDisplayLabel,
  preloadChapterCountDisplayLabel,
  resolveSettingsPaneLayout,
} from '../settings/SettingsTabView';
import {
  SettingsCategoryNavPane,
  SettingsSplitCategory,
  SettingsSplitDetailContent,
  SettingsSplitEmbeddedHeader,
  SplitHeaderActionItem,
} from '../settings/SettingsSplitPane';
import { SupportAuthorView } from '../settings/SupportAuthorView';
import { formatReadingDuration } from '../stats/ReadingStatsView';
import { WebDavSyncView } from '../sync/WebDavSyncView';
import { AllNotesModalHost } from './IndexModalOverlays';
import { SettingsSubPage } from './IndexControllerTypes';

@Component
export struct IndexSettingsRouter {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @StorageProp(BREAKPOINT_STORAGE_KEY) currentBreakpoint: BreakpointType = 'sm';
  @StorageProp(WINDOW_WIDTH_VP_KEY) windowWidthVp: number = 0;
  @Prop @Watch('onSettingsSubPageChanged') settingsSubPage: SettingsSubPage = 'NONE';
  @Prop topSafeAreaVp: number = 0;
  @Prop backupPreview: BackupPreviewCounts = { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 };
  @Prop backupBusy: boolean = false;
  @Prop backupStatusMessage: string = '';
  @Prop settingsOverview: SettingsOverviewStats = {
    totalDurationSec: 0,
    monthDurationSec: 0,
    readingBooksCount: 0,
    finishedBooksCount: 0,
    notesCount: 0,
    enabledSourcesCount: 0,
    totalSourcesCount: 0,
  };
  @Prop readerSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop replaceRuleCount: number = 0;
  @Prop webDavConfigured: boolean = false;
  @Prop cacheSizeLabel: string = '0 B';
  @Prop appVersionLabel: string = 'v1.3.0';
  @Prop books: Book[] = [];
  @Prop notesInitialBookId: string = '';

  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  onJumpToNote: (note: HighlightNoteRecord) => void = () => {};
  onExportBookMarkdown: (bookTitle: string, markdown: string) => void = () => {};

  @State private containerWidthVp: number = 0;
  @State private localCategory: SettingsSplitCategory = 'READING_INTERACTION';
  @State private allowInnerTransitions: boolean = false;

  credentialStore: HarmonyAssetCredentialStore = new HarmonyAssetCredentialStore();

  onBackToSettingsRoot: () => void = () => {};
  onSelectSettingsSubPage: (sub: SettingsSubPage) => void = () => {};
  onOpenReplaceRules: () => void = () => {};
  onExportLocalBackup: () => void = () => {};
  onImportLocalBackup: () => void = () => {};
  onWebDavConfigSaved: (cfg: WebDavConfig) => void = () => {};
  onWebDavSyncNow: () => Promise<string> = async () => '';
  onUpdateSettings: (next: ReaderSettings) => void = () => {};
  onOpenReadingStats: () => void = () => {};
  onOpenTtsSettings: () => void = () => {};
  onOpenWebDavSync: () => void = () => {};
  onOpenLanTransfer: () => void = () => {};
  onImportLocalBook: () => void = () => {};
  onOpenLocalBackup: () => void = () => {};
  onOpenAllNotes: () => void = () => {};
  onExportAllNotes: () => void = () => {};
  onClearCache: () => void = () => {};
  onOpenSupportAuthor: () => void = () => {};
  onShowToast: (message: string) => void = () => {};

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  private onSettingsSubPageChanged(): void {
    this.allowInnerTransitions = true;
  }

  private effectiveContainerWidthVp(): number {
    if (this.containerWidthVp > 0) {
      return this.containerWidthVp;
    }
    if (this.windowWidthVp > 0) {
      return this.currentBreakpoint === 'sm'
        ? this.windowWidthVp
        : Math.max(320, this.windowWidthVp - 72);
    }
    return this.currentBreakpoint === 'sm' ? 400 : 720;
  }

  private paneLayout(): SettingsPaneLayoutSpec {
    return resolveSettingsPaneLayout(this.effectiveContainerWidthVp());
  }

  private narrowRootTransition(): TransitionEffect {
    if (!this.allowInnerTransitions || resolveSubPageTransitionMode(false, this.reduceMotion) !== 'STACK_PUSH') {
      return TransitionEffect.IDENTITY;
    }
    const enterMs: number = resolveMotionDurationMs(OMNI_MOTION.pagePushExitMs, this.reduceMotion);
    const exitMs: number = resolveMotionDurationMs(OMNI_MOTION.pagePushEnterMs, this.reduceMotion);
    const parallaxVp: number = Math.round(this.effectiveContainerWidthVp() * OMNI_MOTION.pageParallaxRatio);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: -parallaxVp }))
        .animation({ duration: enterMs, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: -parallaxVp }))
        .animation({ duration: exitMs, curve: Curve.FastOutSlowIn }),
    );
  }

  private narrowSubPageTransition(): TransitionEffect {
    if (!this.allowInnerTransitions || resolveSubPageTransitionMode(false, this.reduceMotion) !== 'STACK_PUSH') {
      return TransitionEffect.IDENTITY;
    }
    const enterMs: number = resolveMotionDurationMs(OMNI_MOTION.pagePushEnterMs, this.reduceMotion);
    const exitMs: number = resolveMotionDurationMs(OMNI_MOTION.pagePushExitMs, this.reduceMotion);
    const slideWidthVp: number = this.effectiveContainerWidthVp();
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: slideWidthVp }))
        .animation({ duration: enterMs, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: slideWidthVp }))
        .animation({ duration: exitMs, curve: Curve.FastOutSlowIn }),
    );
  }

  private splitDetailTransition(): TransitionEffect {
    if (!this.allowInnerTransitions || resolveSubPageTransitionMode(true, this.reduceMotion) !== 'SPLIT_FADE') {
      return TransitionEffect.IDENTITY;
    }
    const durationMs: number = resolveMotionDurationMs(OMNI_MOTION.tabSwitchMs, this.reduceMotion);
    if (durationMs === 0) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: OMNI_MOTION.splitDetailShiftVp }))
        .animation({ duration: durationMs, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY
        .animation({ duration: Math.min(90, durationMs), curve: Curve.FastOutSlowIn }),
    );
  }

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  private subPageToCategory(sub: SettingsSubPage): SettingsSplitCategory | null {
    if (sub === 'READING_INTERACTION') { return 'READING_INTERACTION'; }
    if (sub === 'APPEARANCE_LAYOUT') { return 'APPEARANCE_LAYOUT'; }
    if (sub === 'FEATURE_MODULES') { return 'FEATURE_MODULES'; }
    if (sub === 'TRANSFER_LIBRARY') { return 'TRANSFER_LIBRARY'; }
    if (sub === 'WEBDAV_SYNC') { return 'SYNC_BACKUP_NOTES'; }
    if (sub === 'NOTES_MANAGER') { return 'NOTES_MANAGER'; }
    if (sub === 'STATS_STORAGE_ABOUT') { return 'STATS_STORAGE_ABOUT'; }
    if (sub === 'SUPPORT_AUTHOR') { return 'SUPPORT_AUTHOR'; }
    return null;
  }

  private categoryToSubPage(cat: SettingsSplitCategory): SettingsSubPage {
    if (cat === 'READING_INTERACTION') { return 'READING_INTERACTION'; }
    if (cat === 'APPEARANCE_LAYOUT') { return 'APPEARANCE_LAYOUT'; }
    if (cat === 'FEATURE_MODULES') { return 'FEATURE_MODULES'; }
    if (cat === 'TRANSFER_LIBRARY') { return 'TRANSFER_LIBRARY'; }
    if (cat === 'SYNC_BACKUP_NOTES') { return 'WEBDAV_SYNC'; }
    if (cat === 'NOTES_MANAGER') { return 'NOTES_MANAGER'; }
    if (cat === 'STATS_STORAGE_ABOUT') { return 'STATS_STORAGE_ABOUT'; }
    return 'SUPPORT_AUTHOR';
  }

  private categoryDisplayTitle(cat: SettingsSplitCategory): string {
    if (cat === 'READING_INTERACTION') { return '阅读与交互'; }
    if (cat === 'APPEARANCE_LAYOUT') { return '外观与排版'; }
    if (cat === 'FEATURE_MODULES') { return '功能模块'; }
    if (cat === 'SOURCES_CONTENT') { return '扩展书库'; }
    if (cat === 'TRANSFER_LIBRARY') { return '传书与书库'; }
    if (cat === 'SYNC_BACKUP_NOTES') { return '同步与备份'; }
    if (cat === 'NOTES_MANAGER') { return '笔记'; }
    if (cat === 'STATS_STORAGE_ABOUT') { return '存储与关于'; }
    return '支持作者';
  }

  private activeSplitCategory(): SettingsSplitCategory {
    const mapped: SettingsSplitCategory | null = this.subPageToCategory(this.settingsSubPage);
    if (mapped !== null) {
      if (mapped === 'SOURCES_CONTENT') {
        return 'READING_INTERACTION';
      }
      return mapped;
    }
    if (this.localCategory === 'SOURCES_CONTENT') {
      return 'READING_INTERACTION';
    }
    return this.localCategory;
  }

  private handleSelectCategory(nextCategory: SettingsSplitCategory): void {
    this.allowInnerTransitions = true;
    this.localCategory = nextCategory;
    const fm = this.featureModules();
    if (nextCategory === 'SYNC_BACKUP_NOTES' && fm.syncAndBackupEnabled) {
      this.onOpenWebDavSync();
      return;
    }
    if (nextCategory === 'SUPPORT_AUTHOR') {
      this.onOpenSupportAuthor();
      return;
    }
    this.onSelectSettingsSubPage(this.categoryToSubPage(nextCategory));
  }

  private buildSourcesHeaderActions(): SplitHeaderActionItem[] {
    return [
      { label: `替换净化 (${this.replaceRuleCount})`, onClick: () => this.onOpenReplaceRules() },
    ];
  }

  private buildSyncHeaderActions(): SplitHeaderActionItem[] {
    const fm = this.featureModules();
    const actions: SplitHeaderActionItem[] = [];
    if (fm.transferAndOpdsEnabled) {
      actions.push({ label: 'Wi-Fi 传书', onClick: () => this.onOpenLanTransfer() });
    }
    return actions;
  }

  @Builder
  SubPageHeader(title: string, showBack: boolean) {
    Row() {
      if (showBack) {
        WeReadLineIcon({
          iconName: 'back',
          iconSize: 20,
          iconColor: this.surfacePal().inkPrimary,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .onClick(() => {
            this.onBackToSettingsRoot();
          })
      }
      Text(title)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.surfacePal().inkPrimary)
        .padding({ left: showBack ? 0 : OMNI_SPACING.insetDefault })
      Blank()
      if (!showBack) {
        WeReadTonalPillButton({
          label: '概览',
          isDark: this.appIsDark,
          onTap: () => {
            this.onBackToSettingsRoot();
          },
        })
          .padding({ right: OMNI_SPACING.insetDefault })
      }
    }
    .width('100%')
    .padding({ top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, showBack ? 4 : 10), bottom: 8 })
    .backgroundColor(this.surfacePal().paperCanvas)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private OverviewMetricCell(label: string, value: string) {
    Column() {
      OmniMetricCell({
        label: label,
        value: value,
        isDark: this.appIsDark,
      })
    }
    .layoutWeight(1)
  }

  @Builder
  private StatusRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor(this.surfacePal().inkSecondary)
      Blank()
      Text(value)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.surfacePal().inkPrimary)
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
  }

  @Builder
  private QuickJumpPill(label: string, subtitle: string, onTap: () => void) {
    Column() {
      OmniPressable({ onTap: onTap }) {
        Row({ space: OMNI_SPACING.inlineDefault }) {
          Column({ space: 2 }) {
            Text(label)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.surfacePal().accent)
            Text(subtitle)
              .fontSize(11)
              .fontColor(this.surfacePal().inkSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          WeReadLineIcon({
            iconName: 'chevronRight',
            iconSize: 16,
            iconColor: this.surfacePal().accent,
            strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
          })
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 12, bottom: 12 })
        .backgroundColor(weReadAccentSoftBg(this.pal()))
        .borderRadius(OMNI_SHAPES.radiusControl)
        .border({
          width: OMNI_SHAPES.hairlineWidth,
          color: this.surfacePal().inkHairline,
        })
      }
    }
    .layoutWeight(1)
  }

  @Builder
  private SplitDefaultDetailPanel() {
    Scroll() {
      Column({ space: OMNI_SPACING.stackCard + 4 }) {
        Column({ space: OMNI_SPACING.space050 }) {
          Text('阅读与系统概览')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.surfacePal().inkPrimary)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
          Column({ space: OMNI_SPACING.stackCard }) {
            Text('核心指标')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.surfacePal().inkSecondary)
              .width('100%')

            Row({ space: OMNI_SPACING.stackTight + 2 }) {
              this.OverviewMetricCell('累计阅读', formatReadingDuration(this.settingsOverview.totalDurationSec))
              this.OverviewMetricCell('本月已读', formatReadingDuration(this.settingsOverview.monthDurationSec))
            }
            .width('100%')

            Row({ space: OMNI_SPACING.stackTight + 2 }) {
              this.OverviewMetricCell('在读 / 读完', `${this.settingsOverview.readingBooksCount} / ${this.settingsOverview.finishedBooksCount}`)
              this.OverviewMetricCell('划线笔记', `${this.settingsOverview.notesCount}`)
            }
            .width('100%')
          }
          .width('100%')
        }

        OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
          Column() {
            Text('当前阅读偏好')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.surfacePal().inkSecondary)
              .width('100%')
              .padding({ bottom: 4 })

            Row() {
              Text('外观')
                .fontSize(14)
                .fontColor(this.surfacePal().inkSecondary)
              Blank()
              Text(darkModeDisplayLabel(this.readerSettings.darkMode))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkPrimary)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
            Row() {
              Text('翻页方式')
                .fontSize(14)
                .fontColor(this.surfacePal().inkSecondary)
              Blank()
              Text(pageTurnModeDisplayLabel(this.readerSettings.pageTurnMode))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkPrimary)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
            Row() {
              Text('预加载')
                .fontSize(14)
                .fontColor(this.surfacePal().inkSecondary)
              Blank()
              Text(preloadChapterCountDisplayLabel(this.readerSettings.preloadChapterCount))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkPrimary)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
            this.StatusRow('WebDAV 同步', this.webDavConfigured ? '已配置' : '未配置')
            Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
            this.StatusRow('缓存大小', this.cacheSizeLabel)
          }
          .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({
        left: OMNI_SPACING.space300,
        right: OMNI_SPACING.space300,
        top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, OMNI_SPACING.space300),
        bottom: OMNI_SPACING.space400,
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .backgroundColor(this.surfacePal().paperCanvas)
    .scrollBar(BarState.Off)
  }

  @Builder
  private SettingsRootView() {
    SettingsTabView({
      overview: this.settingsOverview,
      readerSettings: this.readerSettings,
      webDavConfigured: this.webDavConfigured,
      cacheSizeLabel: this.cacheSizeLabel,
      appVersionLabel: this.appVersionLabel,
      onSelectCategory: (cat: SettingsSplitCategory): void => {
        this.handleSelectCategory(cat);
      },
      onOpenReadingStats: (): void => {
        this.onOpenReadingStats();
      },
      onOpenAllNotes: (): void => {
        this.onOpenAllNotes();
      },
    })
  }



  @Builder
  private WebDavSubView(showBack: boolean) {
    Column() {
      this.SubPageHeader('云同步（WebDAV）', showBack)
      Column() {
        WebDavSyncView({
          headerLeftInsetVp: 0,
          showHeader: false,
          credentialStore: this.credentialStore,
          backupPreview: this.backupPreview,
          backupBusy: this.backupBusy,
          backupStatusMessage: this.backupStatusMessage,
          onExportLocalBackup: () => {
            this.onExportLocalBackup();
          },
          onImportLocalBackup: () => {
            this.onImportLocalBackup();
          },
          onConfigSaved: (cfg: WebDavConfig) => {
            this.onWebDavConfigSaved(cfg);
          },
          onSyncNow: async () => {
            return this.onWebDavSyncNow();
          },
        })
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private SupportAuthorSubView(showBack: boolean) {
    Column() {
      this.SubPageHeader('支持作者', showBack)
      Column() {
        SupportAuthorView({
          onShowToast: (msg: string): void => {
            this.onShowToast(msg);
          },
        })
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      Column() {
        if (this.paneLayout().isSplitPane) {
          Row() {
            Column() {
              SettingsCategoryNavPane({
                activeCategory: this.activeSplitCategory(),
                overview: this.settingsOverview,
                readerSettings: this.readerSettings,
                webDavConfigured: this.webDavConfigured,
                cacheSizeLabel: this.cacheSizeLabel,
                appVersionLabel: this.appVersionLabel,
                onSelectCategory: (cat: SettingsSplitCategory): void => {
                  this.handleSelectCategory(cat);
                },
              })
            }
            .width(this.paneLayout().leftPaneWidthVp)
            .height('100%')

            Divider()
              .vertical(true)
              .strokeWidth(OMNI_SHAPES.hairlineWidth)
              .color(this.surfacePal().inkHairline)
              .height('100%')

            Stack() {
              if (this.activeSplitCategory() === 'NOTES_MANAGER') {
                Column() {
                  AllNotesModalHost({
                    books: this.books,
                    initialBookId: this.notesInitialBookId,
                    showTopBackButton: false,
                    applyTopSafeArea: true,
                    persistenceCoordinator: this.persistenceCoordinator,
                    onDismiss: () => {
                      this.onBackToSettingsRoot();
                    },
                    onExportMarkdown: () => {
                      this.onExportAllNotes();
                    },
                    onExportBookMarkdown: (title: string, md: string) => {
                      this.onExportBookMarkdown(title, md);
                    },
                    onJumpToNote: (note: HighlightNoteRecord) => {
                      this.onJumpToNote(note);
                    },
                    onShowToast: (msg: string) => {
                      this.onShowToast(msg);
                    },
                  })
                }
                .width('100%')
                .height('100%')
                .transition(this.splitDetailTransition())
              } else if (this.activeSplitCategory() === 'SYNC_BACKUP_NOTES' && this.featureModules().syncAndBackupEnabled) {
                Column() {
                  SettingsSplitEmbeddedHeader({
                    title: '同步与备份',
                    actions: [],
                  })
                  Column() {
                    WebDavSyncView({
                      headerLeftInsetVp: 0,
                      showHeader: false,
                      credentialStore: this.credentialStore,
                      backupPreview: this.backupPreview,
                      backupBusy: this.backupBusy,
                      backupStatusMessage: this.backupStatusMessage,
                      showTransferAndNotesSection: false,
                      showLanTransferAction: false,
                      showOpdsAction: false,
                      notesCount: this.settingsOverview.notesCount,
                      onExportLocalBackup: () => {
                        this.onExportLocalBackup();
                      },
                      onImportLocalBackup: () => {
                        this.onImportLocalBackup();
                      },
                      onConfigSaved: (cfg: WebDavConfig) => {
                        this.onWebDavConfigSaved(cfg);
                      },
                      onSyncNow: async () => {
                        return this.onWebDavSyncNow();
                      },
                      onOpenLanTransfer: () => {
                        this.onOpenLanTransfer();
                      },
                      onOpenAllNotes: () => {
                        this.onOpenAllNotes();
                      },
                      onExportAllNotes: () => {
                        this.onExportAllNotes();
                      },
                    })
                  }
                  .width('100%')
                  .layoutWeight(1)
                }
                .width('100%')
                .height('100%')
                .transition(this.splitDetailTransition())
              } else {
                Column() {
                  SettingsSplitDetailContent({
                  activeCategory: this.activeSplitCategory(),
                  overview: this.settingsOverview,
                  readerSettings: this.readerSettings,
                  replaceRuleCount: this.replaceRuleCount,
                  cacheSizeLabel: this.cacheSizeLabel,
                  appVersionLabel: this.appVersionLabel,
                  onImportLocalBook: (): void => {
                    this.onImportLocalBook();
                  },
                  onOpenReplaceRules: (): void => {
                    this.onOpenReplaceRules();
                  },
                  onOpenSyncBackup: (): void => {
                    this.handleSelectCategory('SYNC_BACKUP_NOTES');
                  },
                  onUpdateSettings: (next: ReaderSettings): void => {
                    this.onUpdateSettings(next);
                  },
                  onOpenReadingStats: (): void => {
                    this.onOpenReadingStats();
                  },
                  onOpenTtsSettings: (): void => {
                    this.onOpenTtsSettings();
                  },
                  onOpenAllNotes: (): void => {
                    this.onOpenAllNotes();
                  },
                  onExportAllNotes: (): void => {
                    this.onExportAllNotes();
                  },
                  onOpenLanTransfer: (): void => {
                    this.onOpenLanTransfer();
                  },
                  onClearCache: (): void => {
                    this.onClearCache();
                  },
                  onShowToast: (msg: string): void => {
                    this.onShowToast(msg);
                  },
                })
                }
                .width('100%')
                .height('100%')
                .transition(this.splitDetailTransition())
              }
            }
            .layoutWeight(1)
            .height('100%')
            .backgroundColor(this.surfacePal().paperCanvas)
            .clip(true)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.surfacePal().paperCanvas)
        } else {
          Stack() {
            if (this.subPageToCategory(this.settingsSubPage) !== null) {
              Column() {
                this.SubPageHeader(
                  this.categoryDisplayTitle(this.subPageToCategory(this.settingsSubPage) ?? 'READING_INTERACTION'),
                  true,
                )
                Column() {
                  if (this.settingsSubPage === 'NOTES_MANAGER') {
                    AllNotesModalHost({
                      books: this.books,
                      initialBookId: this.notesInitialBookId,
                      showTopBackButton: false,
                      applyTopSafeArea: false,
                      persistenceCoordinator: this.persistenceCoordinator,
                      onDismiss: () => {
                        this.onBackToSettingsRoot();
                      },
                      onExportMarkdown: () => {
                        this.onExportAllNotes();
                      },
                      onExportBookMarkdown: (title: string, md: string) => {
                        this.onExportBookMarkdown(title, md);
                      },
                      onJumpToNote: (note: HighlightNoteRecord) => {
                        this.onJumpToNote(note);
                      },
                      onShowToast: (msg: string) => {
                        this.onShowToast(msg);
                      },
                    })
                  } else if (this.settingsSubPage === 'WEBDAV_SYNC' && this.featureModules().syncAndBackupEnabled) {
                    WebDavSyncView({
                      headerLeftInsetVp: 0,
                      showHeader: false,
                      credentialStore: this.credentialStore,
                      backupPreview: this.backupPreview,
                      backupBusy: this.backupBusy,
                      backupStatusMessage: this.backupStatusMessage,
                      showTransferAndNotesSection: false,
                      showLanTransferAction: false,
                      showOpdsAction: false,
                      notesCount: this.settingsOverview.notesCount,
                      onExportLocalBackup: () => {
                        this.onExportLocalBackup();
                      },
                      onImportLocalBackup: () => {
                        this.onImportLocalBackup();
                      },
                      onConfigSaved: (cfg: WebDavConfig) => {
                        this.onWebDavConfigSaved(cfg);
                      },
                      onSyncNow: async () => {
                        return this.onWebDavSyncNow();
                      },
                      onOpenLanTransfer: () => {
                        this.onOpenLanTransfer();
                      },
                      onOpenAllNotes: () => {
                        this.onOpenAllNotes();
                      },
                      onExportAllNotes: () => {
                        this.onExportAllNotes();
                      },
                    })
                  } else {
                    SettingsSplitDetailContent({
                      activeCategory: this.subPageToCategory(this.settingsSubPage) ?? 'READING_INTERACTION',
                      showHeader: false,
                      overview: this.settingsOverview,
                      readerSettings: this.readerSettings,
                      replaceRuleCount: this.replaceRuleCount,
                      cacheSizeLabel: this.cacheSizeLabel,
                      appVersionLabel: this.appVersionLabel,
                      onImportLocalBook: (): void => {
                        this.onImportLocalBook();
                      },
                      onOpenReplaceRules: (): void => {
                        this.onOpenReplaceRules();
                      },
                      onOpenSyncBackup: (): void => {
                        this.handleSelectCategory('SYNC_BACKUP_NOTES');
                      },
                      onUpdateSettings: (next: ReaderSettings): void => {
                        this.onUpdateSettings(next);
                      },
                      onOpenReadingStats: (): void => {
                        this.onOpenReadingStats();
                      },
                      onOpenTtsSettings: (): void => {
                        this.onOpenTtsSettings();
                      },
                      onOpenAllNotes: (): void => {
                        this.onOpenAllNotes();
                      },
                      onExportAllNotes: (): void => {
                        this.onExportAllNotes();
                      },
                      onOpenLanTransfer: (): void => {
                        this.onOpenLanTransfer();
                      },
                      onClearCache: (): void => {
                        this.onClearCache();
                      },
                      onShowToast: (msg: string): void => {
                        this.onShowToast(msg);
                      },
                    })
                  }
                }
                .width('100%')
                .layoutWeight(1)
              }
              .width('100%')
              .height('100%')
              .zIndex(1)
              .transition(this.narrowSubPageTransition())
            } else {
              Column() {
                this.SettingsRootView()
              }
              .width('100%')
              .height('100%')
              .zIndex(0)
              .transition(this.narrowRootTransition())
            }
          }
          .width('100%')
          .height('100%')
          .clip(true)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.surfacePal().paperCanvas)
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.containerWidthVp) >= 1) {
        this.containerWidthVp = w;
      }
    })
  }
}
