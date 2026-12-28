import {
  AppDarkMode,
  ChineseConversionMode,
  FeatureModuleConfig,
  ReaderPageTurnMode,
  ReaderSettings,
  clampAutoTurnIntervalSec,
  createDefaultReaderSettings,
  resolveTapZonePresetGrid,
  sanitizeChineseConversionMode,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_APP_THEMES,
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniAppThemeSpec,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveMotionDurationMs,
  resolveOmniSurfacePalette,
  resolveSubPageTransitionMode,
} from '../common/OmniDesignTokens';
import { OMNI_READABLE_MAX_WIDTH_VP } from '../common/OmniGridSystem';
import { OmniGroupedCard, OmniMetricCell } from '../common/OmniPrimitives';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPrimaryPillButton,
  WeReadTonalPillButton,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  LEFT_SAFE_AREA_VP_KEY,
  RIGHT_SAFE_AREA_VP_KEY,
  TOP_SAFE_AREA_VP_KEY,
  resolveTopSafeAreaPaddingVp,
} from '../common/WindowSystemBarHelper';
import { formatReadingDuration } from '../stats/ReadingStatsView';
import {
  DARK_MODE_OPTIONS,
  PAGE_TURN_OPTIONS,
  PRELOAD_COUNT_OPTIONS,
  PickerOptionItem,
  SettingsOverviewStats,
  darkModeDisplayLabel,
  pageTurnModeDisplayLabel,
} from './SettingsTabView';
import { SupportAuthorView } from './SupportAuthorView';

export type SettingsSplitCategory =
  | 'READING_INTERACTION'
  | 'APPEARANCE_LAYOUT'
  | 'FEATURE_MODULES'
  | 'SOURCES_CONTENT'
  | 'TRANSFER_LIBRARY'
  | 'SYNC_BACKUP_NOTES'
  | 'NOTES_MANAGER'
  | 'STATS_STORAGE_ABOUT'
  | 'SUPPORT_AUTHOR';

export interface SplitHeaderActionItem {
  label: string;
  onClick: () => void;
}

const TAP_ZONE_OPTIONS: PickerOptionItem[] = [
  { key: 'default', label: '默认三区' },
  { key: 'left_next', label: '左侧下一页' },
  { key: 'right_hand', label: '右手单手' },
];

const AUTO_TURN_OPTIONS: PickerOptionItem[] = [
  { key: '0', label: '关闭' },
  { key: '5', label: '5 秒' },
  { key: '10', label: '10 秒' },
  { key: '15', label: '15 秒' },
  { key: '25', label: '25 秒' },
];

const SCRIPT_CONVERSION_OPTIONS: PickerOptionItem[] = [
  { key: 'off', label: '关闭' },
  { key: 's2t', label: '简体转繁体' },
  { key: 't2s', label: '繁体转简体' },
];

function cloneReaderSettingsWithPatch(
  s: ReaderSettings,
  pageTurnMode?: ReaderPageTurnMode,
  darkMode?: AppDarkMode,
  keepScreenOn?: boolean,
  volumeKeyTurn?: boolean,
  firstLineIndent?: boolean,
  leftTapNextPage?: boolean,
  dualColumnMode?: 'auto' | 'single' | 'double',
  preloadChapterCount?: number,
  chineseConversionMode?: ChineseConversionMode,
  tapZonePreset?: string,
  nineGridTapActions?: string,
  autoTurnIntervalSec?: number,
  volumeKeyInvert?: boolean,
  featureModules?: FeatureModuleConfig,
  appTheme?: string,
): ReaderSettings {
  return {
    schemaVersion: s.schemaVersion,
    theme: s.theme,
    fontSizeSp: s.fontSizeSp,
    lineHeightMultiplier: s.lineHeightMultiplier,
    letterSpacingEm: s.letterSpacingEm,
    paragraphSpacingDp: s.paragraphSpacingDp,
    pageTurnMode: pageTurnMode ?? s.pageTurnMode,
    dualColumnMode: dualColumnMode ?? s.dualColumnMode,
    ttsSpeechRate: s.ttsSpeechRate,
    horizontalMarginDp: s.horizontalMarginDp,
    paragraphSpacingEm: s.paragraphSpacingEm,
    firstLineIndent: firstLineIndent ?? (s.firstLineIndent ?? true),
    fontFamily: s.fontFamily,
    typographyMode: 'purified',
    darkMode: darkMode ?? (s.darkMode ?? 'system'),
    appTheme: appTheme ?? (s.appTheme ?? 'paper'),
    keepScreenOn: keepScreenOn ?? (s.keepScreenOn ?? false),
    volumeKeyTurn: volumeKeyTurn ?? (s.volumeKeyTurn ?? false),
    volumeKeyInvert: volumeKeyInvert ?? (s.volumeKeyInvert ?? false),
    leftTapNextPage: leftTapNextPage ?? (s.leftTapNextPage ?? false),
    preloadChapterCount: preloadChapterCount ?? (s.preloadChapterCount ?? 5),
    chineseConversionMode: chineseConversionMode ?? s.chineseConversionMode,
    tapZonePreset: tapZonePreset ?? s.tapZonePreset,
    nineGridTapActions: nineGridTapActions ?? s.nineGridTapActions,
    autoTurnIntervalSec: autoTurnIntervalSec ?? s.autoTurnIntervalSec,
    featureModules: featureModules ?? s.featureModules,
    updatedAt: Date.now(),
  };
}

@Component
export struct SettingsCategoryNavPane {
  @Prop activeCategory: SettingsSplitCategory = 'READING_INTERACTION';
  @Prop overview: SettingsOverviewStats = {
    totalDurationSec: 0,
    monthDurationSec: 0,
    readingBooksCount: 0,
    finishedBooksCount: 0,
    notesCount: 0,
    enabledSourcesCount: 0,
    totalSourcesCount: 0,
  };
  @Prop readerSettings: ReaderSettings = createDefaultReaderSettings();
  @Prop webDavConfigured: boolean = false;
  @Prop cacheSizeLabel: string = '0 B';
  @Prop appVersionLabel: string = 'v1.2.0';
  onSelectCategory: (cat: SettingsSplitCategory) => void = () => {};

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(LEFT_SAFE_AREA_VP_KEY) leftSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  @Builder
  private NavItem(
    cat: SettingsSplitCategory,
    icon: WeReadIconName,
    title: string,
  ) {
    Row({ space: OMNI_SPACING.inlineRelaxed }) {
      WeReadLineIcon({
        iconName: icon,
        iconSize: 18,
        iconColor: this.activeCategory === cat ? this.surfacePal().accent : this.surfacePal().inkSecondary,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
      Text(title)
        .fontSize(14)
        .fontWeight(this.activeCategory === cat ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.activeCategory === cat ? this.surfacePal().accent : this.surfacePal().inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({
      left: OMNI_SPACING.insetCompact,
      right: OMNI_SPACING.insetCompact,
      top: 11,
      bottom: 11,
    })
    .borderRadius(OMNI_SHAPES.radiusControl)
    .backgroundColor(this.activeCategory === cat ? weReadAccentSoftBg(this.pal()) : Color.Transparent)
    .border({
      width: OMNI_SHAPES.hairlineWidth,
      color: this.activeCategory === cat ? this.surfacePal().accent : Color.Transparent,
    })
    .id(`settings_nav_${cat}`)
    .onClick(() => {
      this.onSelectCategory(cat);
    })
  }

  build() {
    Scroll() {
      Column({ space: OMNI_SPACING.stackTight }) {
        Text('设置')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.surfacePal().inkPrimary)
          .width('100%')
          .padding({ left: OMNI_SPACING.space100, top: OMNI_SPACING.space050, bottom: OMNI_SPACING.space050 })

        this.NavItem('READING_INTERACTION', 'bookOpen', '阅读与交互')
        this.NavItem('APPEARANCE_LAYOUT', 'moon', '外观与排版')
        this.NavItem('FEATURE_MODULES', 'sliders', '功能模块')
        this.NavItem(
          'TRANSFER_LIBRARY',
          'wifiTransfer',
          '传书与书库',
        )
        this.NavItem(
          'SYNC_BACKUP_NOTES',
          'sync',
          '同步与备份',
        )
        this.NavItem(
          'NOTES_MANAGER',
          'highlightNote',
          '笔记',
        )
        this.NavItem(
          'STATS_STORAGE_ABOUT',
          'info',
          '存储与关于',
        )
        this.NavItem('SUPPORT_AUTHOR', 'heart', '支持作者')
      }
      .width('100%')
      .padding({
        left: Math.max(OMNI_SPACING.insetCompact, this.leftSafeAreaVp + OMNI_SPACING.space100),
        right: OMNI_SPACING.insetCompact,
        top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, OMNI_SPACING.insetDefault),
        bottom: Math.max(OMNI_SPACING.insetDefault, this.bottomSafeAreaVp + OMNI_SPACING.space150),
      })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .backgroundColor(this.surfacePal().paperCanvas)
    .scrollBar(BarState.Off)
  }
}

@Component
export struct SettingsSplitEmbeddedHeader {
  @Prop title: string = '';
  @Prop actions: SplitHeaderActionItem[] = [];
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(RIGHT_SAFE_AREA_VP_KEY) rightSafeAreaVp: number = 0;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  build() {
    Column() {
      Row({ space: OMNI_SPACING.inlineDefault }) {
        Text(this.title)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.surfacePal().inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(0)
        Blank()
        if (this.actions.length > 0) {
          Row({ space: OMNI_SPACING.inlineDefault }) {
            ForEach(this.actions, (act: SplitHeaderActionItem) => {
              Text(act.label)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkSecondary)
                .maxLines(1)
                .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                .borderRadius(OMNI_SHAPES.radiusPill)
                .backgroundColor(this.surfacePal().paperSurface)
                .border({
                  width: OMNI_SHAPES.hairlineWidth,
                  color: this.surfacePal().inkHairline,
                })
                .onClick(() => {
                  act.onClick();
                })
            }, (act: SplitHeaderActionItem) => act.label)
          }
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
      .padding({
        left: OMNI_SPACING.insetDefault,
        right: Math.max(OMNI_SPACING.insetDefault, this.rightSafeAreaVp + OMNI_SPACING.insetDefault),
        top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, OMNI_SPACING.insetDefault),
        bottom: OMNI_SPACING.stackTight,
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.surfacePal().paperCanvas)
  }
}

@Component
export struct SettingsSplitDetailContent {
  @Prop @Watch('onActiveCategoryChanged') activeCategory: SettingsSplitCategory = 'READING_INTERACTION';
  @Prop showHeader: boolean = true;
  @State private hasCategoryChanged: boolean = false;
  @Prop overview: SettingsOverviewStats = {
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
  @Prop cacheSizeLabel: string = '0 B';
  @Prop appVersionLabel: string = 'v1.2.0';

  onUpdateSettings: (next: ReaderSettings) => void = () => {};
  onOpenReadingStats: () => void = () => {};
  onOpenAllNotes: () => void = () => {};
  onExportAllNotes: () => void = () => {};
  onOpenLanTransfer: () => void = () => {};
  onImportLocalBook: () => void = () => {};
  onOpenReplaceRules: () => void = () => {};
  onOpenSyncBackup: () => void = () => {};
  onClearCache: () => void = () => {};
  onShowToast: (message: string) => void = () => {};

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageLink(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotionEnabled: boolean = false;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(RIGHT_SAFE_AREA_VP_KEY) rightSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  private normalizedTapPreset(): string {
    const p: string = (this.readerSettings.tapZonePreset ?? 'default').toLowerCase();
    if (p === 'left_next' || p === 'right_hand') {
      return p;
    }
    return 'default';
  }

  private normalizedPreloadKey(): string {
    const n: number = this.readerSettings.preloadChapterCount ?? 5;
    return `${Math.max(0, Math.min(20, n))}`;
  }

  private normalizedAutoTurnKey(): string {
    return `${clampAutoTurnIntervalSec(this.readerSettings.autoTurnIntervalSec)}`;
  }

  private normalizedScriptKey(): string {
    return sanitizeChineseConversionMode(this.readerSettings.chineseConversionMode);
  }

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  private updateFeatureModules(
    ttsEnabled?: boolean,
    syncAndBackupEnabled?: boolean,
    transferAndOpdsEnabled?: boolean,
    statsAndCustomStylingEnabled?: boolean,
  ): void {
    const cur = this.featureModules();
    const nextFm: FeatureModuleConfig = {
      ttsEnabled: ttsEnabled ?? cur.ttsEnabled,
      syncAndBackupEnabled: syncAndBackupEnabled ?? cur.syncAndBackupEnabled,
      transferAndOpdsEnabled: transferAndOpdsEnabled ?? cur.transferAndOpdsEnabled,
      statsAndCustomStylingEnabled: statsAndCustomStylingEnabled ?? cur.statsAndCustomStylingEnabled,
    };
    this.onUpdateSettings(
      cloneReaderSettingsWithPatch(
        this.readerSettings,
        undefined, undefined, undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined, undefined, undefined, undefined, nextFm,
      ),
    );
  }

  @Builder
  private SegmentedPillsBlock(
    title: string,
    options: PickerOptionItem[],
    selectedKey: string,
    onSelect: (key: string) => void,
  ) {
    Column({ space: OMNI_SPACING.stackTight }) {
      Text(title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.surfacePal().inkPrimary)
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(options, (opt: PickerOptionItem) => {
          Text(opt.label)
            .fontSize(13)
            .fontWeight(opt.key === selectedKey ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(opt.key === selectedKey ? '#FFFFFF' : this.surfacePal().inkPrimary)
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .margin({ right: 8, bottom: 8 })
            .borderRadius(OMNI_SHAPES.radiusPill)
            .backgroundColor(opt.key === selectedKey ? this.surfacePal().accent : this.surfacePal().paperElevated)
            .border({
              width: OMNI_SHAPES.hairlineWidth,
              color: opt.key === selectedKey ? this.surfacePal().accent : this.surfacePal().inkHairline,
            })
            .onClick(() => {
              onSelect(opt.key);
            })
        }, (opt: PickerOptionItem) => `${opt.key}_${opt.key === selectedKey ? '1' : '0'}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding({
      left: OMNI_SPACING.insetDefault,
      right: OMNI_SPACING.insetDefault,
      top: OMNI_SPACING.insetCompact,
      bottom: OMNI_SPACING.space050,
    })
  }

  @Builder
  private SwitchRow(
    icon: WeReadIconName,
    title: string,
    subtitle: string,
    checked: boolean,
    onChange: (val: boolean) => void,
  ) {
    Row({ space: OMNI_SPACING.inlineRelaxed }) {
      WeReadLineIcon({
        iconName: icon,
        iconSize: 18,
        iconColor: this.surfacePal().inkSecondary,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontColor(this.surfacePal().inkPrimary)
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(12)
            .fontColor(this.surfacePal().inkSecondary)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Toggle({ type: ToggleType.Switch, isOn: checked })
        .selectedColor(this.surfacePal().accent)
        .onChange((isOn: boolean) => {
          onChange(isOn);
        })
    }
    .width('100%')
    .padding({
      left: OMNI_SPACING.insetDefault,
      right: OMNI_SPACING.insetDefault,
      top: 10,
      bottom: 10,
    })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private TransferMetricCell(label: string, value: string, highlight: boolean) {
    Column() {
      OmniMetricCell({
        label: label,
        value: value,
        highlight: highlight,
        isDark: this.appIsDark,
      })
    }
    .layoutWeight(1)
  }

  @Builder
  private TransferFormatChip(label: string) {
    Text(label)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.surfacePal().inkSecondary)
      .padding({ left: 9, right: 9, top: 3, bottom: 3 })
      .margin({ right: 6, bottom: 6 })
      .backgroundColor(this.surfacePal().paperCanvas)
      .borderRadius(OMNI_SHAPES.radiusPill)
      .border({
        width: OMNI_SHAPES.hairlineWidth,
        color: this.surfacePal().inkHairline,
      })
  }

  @Builder
  private TransferActionRow(
    icon: WeReadIconName,
    title: string,
    subtitle: string,
    badgeText: string,
    enabled: boolean,
    onTap: () => void,
  ) {
    Row({ space: OMNI_SPACING.inlineRelaxed }) {
      Stack({ alignContent: Alignment.Center }) {
        WeReadLineIcon({
          iconName: icon,
          iconSize: 18,
          iconColor: enabled ? this.surfacePal().accent : this.surfacePal().inkMuted,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(enabled ? weReadAccentSoftBg(this.pal()) : this.surfacePal().paperCanvas)

      Column({ space: 2 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(enabled ? this.surfacePal().inkPrimary : this.surfacePal().inkMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(subtitle)
          .fontSize(12)
          .fontColor(this.surfacePal().inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (badgeText.length > 0) {
        Text(badgeText)
          .fontSize(12)
          .fontColor(this.surfacePal().inkSecondary)
          .maxLines(1)
      }
      WeReadLineIcon({
        iconName: 'chevronRight',
        iconSize: 16,
        iconColor: enabled ? this.surfacePal().inkSecondary : this.surfacePal().inkMuted,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
    }
    .width('100%')
    .padding({
      left: OMNI_SPACING.insetDefault,
      right: OMNI_SPACING.insetDefault,
      top: 13,
      bottom: 13,
    })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (enabled) {
        onTap();
      }
    })
  }

  @Builder
  private TransferGuideBullet(text: string) {
    Row({ space: 8 }) {
      Text('•')
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.surfacePal().accent)
      Text(text)
        .fontSize(12)
        .lineHeight(18)
        .fontColor(this.surfacePal().inkSecondary)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  private SectionTitle(title: string, subtitle: string = '') {
    if (this.showHeader || subtitle.length > 0) {
      Column({ space: OMNI_SPACING.space050 }) {
        if (this.showHeader) {
          Text(title)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.surfacePal().inkPrimary)
        }
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(12)
            .fontColor(this.surfacePal().inkSecondary)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private AppThemeSwatchCard(spec: OmniAppThemeSpec) {
    Column({ space: 8 }) {
      Row() {
        Row()
          .height(8)
          .width('45%')
          .borderRadius(4)
          .backgroundColor(this.appIsDark ? '#38FFFFFF' : '#381A1918')
        Blank()
        Row()
          .width(10)
          .height(10)
          .borderRadius(5)
          .backgroundColor(this.appIsDark ? spec.dark.accent : spec.light.accent)
      }
      .width('100%')
      .height(22)
      .padding({ left: 6, right: 6 })
      .borderRadius(6)
      .backgroundColor(this.appIsDark ? spec.dark.paperSurface : spec.light.paperSurface)
      .border({
        width: OMNI_SHAPES.hairlineWidth,
        color: this.appIsDark ? spec.dark.inkHairline : spec.light.inkHairline,
      })
      .alignItems(VerticalAlign.Center)

      Column({ space: 1 }) {
        Text(spec.label)
          .fontSize(13)
          .fontWeight((this.readerSettings.appTheme ?? 'paper') === spec.id ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(
            (this.readerSettings.appTheme ?? 'paper') === spec.id
              ? (this.appIsDark ? spec.dark.accent : spec.light.accent)
              : (this.appIsDark ? spec.dark.inkPrimary : spec.light.inkPrimary),
          )
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(spec.tagline)
          .fontSize(10)
          .fontColor(this.appIsDark ? spec.dark.inkSecondary : spec.light.inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
    .layoutWeight(1)
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(OMNI_SHAPES.radiusControl)
    .backgroundColor(this.appIsDark ? spec.dark.paperCanvas : spec.light.paperCanvas)
    .border({
      width: (this.readerSettings.appTheme ?? 'paper') === spec.id ? 1.5 : OMNI_SHAPES.hairlineWidth,
      color: (this.readerSettings.appTheme ?? 'paper') === spec.id
        ? (this.appIsDark ? spec.dark.accent : spec.light.accent)
        : (this.appIsDark ? spec.dark.inkHairline : spec.light.inkHairline),
    })
    .onClick(() => {
      this.onUpdateSettings(
        cloneReaderSettingsWithPatch(
          this.readerSettings,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          undefined,
          spec.id,
        ),
      );
    })
  }

  @Builder
  private GroupLabel(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.surfacePal().inkSecondary)
      .width('100%')
      .padding({ left: 4, top: 4 })
  }

  @Builder
  private StatTile(label: string, value: string, onClick: () => void) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(12)
        .fontColor(this.surfacePal().inkSecondary)
      Text(value)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.surfacePal().inkPrimary)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .padding(10)
    .borderRadius(OMNI_SHAPES.radiusControl)
    .backgroundColor(this.surfacePal().paperElevated)
    .onClick(() => {
      onClick();
    })
  }

  private onActiveCategoryChanged(): void {
    this.hasCategoryChanged = true;
  }

  private detailTransition(): TransitionEffect {
    if (!this.hasCategoryChanged || resolveSubPageTransitionMode(true, this.reduceMotionEnabled) !== 'SPLIT_FADE') {
      return TransitionEffect.IDENTITY;
    }
    const durationMs: number = resolveMotionDurationMs(OMNI_MOTION.tabSwitchMs, this.reduceMotionEnabled);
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

  build() {
    Scroll() {
      Column() {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.activeCategory === 'READING_INTERACTION') {
            Column({ space: OMNI_SPACING.stackCard }) {
            this.SectionTitle('阅读与交互', '')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Column() {
                this.SegmentedPillsBlock(
                  '翻页方式',
                  PAGE_TURN_OPTIONS,
                  this.readerSettings.pageTurnMode,
                  (key: string) => {
                    const nextMode: ReaderPageTurnMode =
                      key === 'simulation' || key === 'scroll' || key === 'none' ? key : 'slide';
                    this.onUpdateSettings(cloneReaderSettingsWithPatch(this.readerSettings, nextMode));
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SegmentedPillsBlock(
                  '点击翻页区域',
                  TAP_ZONE_OPTIONS,
                  this.normalizedTapPreset(),
                  (key: string) => {
                    const grid: string = resolveTapZonePresetGrid(key);
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        key === 'left_next',
                        undefined,
                        undefined,
                        undefined,
                        key,
                        grid,
                        undefined,
                      ),
                    );
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SegmentedPillsBlock(
                  '预加载章节数',
                  PRELOAD_COUNT_OPTIONS,
                  this.normalizedPreloadKey(),
                  (key: string) => {
                    const parsed: number = parseInt(key, 10);
                    const safeCount: number = Number.isFinite(parsed) ? Math.max(0, Math.min(20, parsed)) : 5;
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        safeCount,
                      ),
                    );
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SegmentedPillsBlock(
                  '自动翻页间隔',
                  AUTO_TURN_OPTIONS,
                  this.normalizedAutoTurnKey(),
                  (key: string) => {
                    const parsed: number = parseInt(key, 10);
                    const sec: number = Number.isFinite(parsed) ? clampAutoTurnIntervalSec(parsed) : 0;
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        sec,
                      ),
                    );
                  },
                )
              }
              .width('100%')
            }

            this.GroupLabel('实体键与屏幕')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Column() {
                this.SwitchRow(
                  'sun',
                  '阅读时不自动锁屏',
                  '',
                  this.readerSettings.keepScreenOn ?? false,
                  (val: boolean) => {
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(this.readerSettings, undefined, undefined, val),
                    );
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'sliders',
                  '使用音量键翻页',
                  '',
                  this.readerSettings.volumeKeyTurn ?? false,
                  (val: boolean) => {
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(this.readerSettings, undefined, undefined, undefined, val),
                    );
                  },
                )
                if (this.readerSettings.volumeKeyTurn ?? false) {
                  Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                  this.SwitchRow(
                    'sliders',
                    '反转音量键方向',
                    '',
                    this.readerSettings.volumeKeyInvert ?? false,
                    (val: boolean) => {
                      this.onUpdateSettings(
                        cloneReaderSettingsWithPatch(
                          this.readerSettings,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          undefined,
                          val,
                        ),
                      );
                    },
                  )
                }
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'chevronRight',
                  '点击左侧翻到下一页',
                  '',
                  this.readerSettings.leftTapNextPage ?? false,
                  (val: boolean) => {
                    const preset: string = val ? 'left_next' : 'default';
                    const grid: string = resolveTapZonePresetGrid(preset);
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        val,
                        undefined,
                        undefined,
                        undefined,
                        preset,
                        grid,
                      ),
                    );
                  },
                )
              }
              .width('100%')
            }
            }
            .width('100%')
            .transition(this.detailTransition())
          } else if (this.activeCategory === 'APPEARANCE_LAYOUT') {
            Column({ space: OMNI_SPACING.stackCard }) {
            this.SectionTitle('外观与排版', '')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Column() {
                this.SegmentedPillsBlock(
                  '深色模式',
                  DARK_MODE_OPTIONS,
                  this.readerSettings.darkMode ?? 'system',
                  (key: string) => {
                    const nextDark: AppDarkMode = key === 'light' || key === 'dark' ? key : 'system';
                    this.onUpdateSettings(cloneReaderSettingsWithPatch(this.readerSettings, undefined, nextDark));
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                Column({ space: OMNI_SPACING.stackTight }) {
                  Text('全局主题')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.surfacePal().inkPrimary)
                    .width('100%')

                  Column({ space: 8 }) {
                    Row({ space: 8 }) {
                      ForEach(OMNI_APP_THEMES.slice(0, 3), (spec: OmniAppThemeSpec) => {
                        this.AppThemeSwatchCard(spec)
                      }, (spec: OmniAppThemeSpec) => `${spec.id}_${this.appIsDark ? 'd' : 'l'}_${this.readerSettings.appTheme ?? 'paper'}`)
                    }
                    .width('100%')
                    Row({ space: 8 }) {
                      ForEach(OMNI_APP_THEMES.slice(3, 6), (spec: OmniAppThemeSpec) => {
                        this.AppThemeSwatchCard(spec)
                      }, (spec: OmniAppThemeSpec) => `${spec.id}_${this.appIsDark ? 'd' : 'l'}_${this.readerSettings.appTheme ?? 'paper'}`)
                    }
                    .width('100%')
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({
                  left: OMNI_SPACING.insetDefault,
                  right: OMNI_SPACING.insetDefault,
                  top: OMNI_SPACING.insetCompact,
                  bottom: OMNI_SPACING.insetCompact,
                })
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SegmentedPillsBlock(
                  '简繁转换',
                  SCRIPT_CONVERSION_OPTIONS,
                  this.normalizedScriptKey(),
                  (key: string) => {
                    const nextMode: ChineseConversionMode = sanitizeChineseConversionMode(key);
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        nextMode,
                      ),
                    );
                  },
                )
              }
              .width('100%')
            }

            this.GroupLabel('排版与动效')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Column() {
                this.SegmentedPillsBlock(
                  '阅读器分栏',
                  [
                    { key: 'auto', label: '自动' },
                    { key: 'single', label: '单栏' },
                    { key: 'double', label: '双栏' },
                  ],
                  this.readerSettings.dualColumnMode,
                  (key: string) => {
                    const nextMode: 'auto' | 'single' | 'double' =
                      key === 'single' ? 'single' : (key === 'double' ? 'double' : 'auto');
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        nextMode,
                      ),
                    );
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'indent',
                  '正文首行缩进',
                  '',
                  this.readerSettings.firstLineIndent ?? true,
                  (val: boolean) => {
                    this.onUpdateSettings(
                      cloneReaderSettingsWithPatch(
                        this.readerSettings,
                        undefined,
                        undefined,
                        undefined,
                        undefined,
                        val,
                      ),
                    );
                  },
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'sliders',
                  '减弱动态效果',
                  '',
                  this.reduceMotionEnabled,
                  (val: boolean) => {
                    this.reduceMotionEnabled = val;
                  },
                )
              }
              .width('100%')
            }
            }
            .width('100%')
            .transition(this.detailTransition())
          } else if (this.activeCategory === 'FEATURE_MODULES') {
            Column({ space: OMNI_SPACING.stackCard }) {
            this.SectionTitle('功能模块', '')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Column() {
                this.SwitchRow(
                  'headphones',
                  '语音听书',
                  '',
                  this.featureModules().ttsEnabled,
                  (val: boolean) => this.updateFeatureModules(val),
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'sync',
                  '云同步与备份',
                  '',
                  this.featureModules().syncAndBackupEnabled,
                  (val: boolean) => this.updateFeatureModules(undefined, val),
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'wifiTransfer',
                  'Wi-Fi 局域网传书',
                  '',
                  this.featureModules().transferAndOpdsEnabled,
                  (val: boolean) => this.updateFeatureModules(undefined, undefined, val),
                )
                Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                this.SwitchRow(
                  'sliders',
                  '阅读统计与自定义样式',
                  '',
                  this.featureModules().statsAndCustomStylingEnabled,
                  (val: boolean) => this.updateFeatureModules(undefined, undefined, undefined, val),
                )
              }
              .width('100%')
            }
            }
            .width('100%')
            .transition(this.detailTransition())
          } else if (this.activeCategory === 'TRANSFER_LIBRARY') {
            Column({ space: OMNI_SPACING.stackCard }) {
              this.SectionTitle('传书与书库', '')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetSpacious }) {
                Column({ space: OMNI_SPACING.stackDefault }) {
                  Row({ space: OMNI_SPACING.inlineRelaxed }) {
                    Stack({ alignContent: Alignment.Center }) {
                      WeReadLineIcon({
                        iconName: 'bookshelf',
                        iconSize: 22,
                        iconColor: this.surfacePal().accent,
                        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                      })
                    }
                    .width(42)
                    .height(42)
                    .borderRadius(12)
                    .backgroundColor(weReadAccentSoftBg(this.pal()))

                    Column({ space: 2 }) {
                      Text('本地与无线书库')
                        .fontSize(16)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.surfacePal().inkPrimary)
                      Text('统一管理本地书籍导入与局域网 Wi-Fi 传书')
                        .fontSize(12)
                        .fontColor(this.surfacePal().inkSecondary)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: OMNI_SPACING.inlineDefault }) {
                    this.TransferMetricCell('在读书籍', `${this.overview.readingBooksCount} 本`, false)
                    this.TransferMetricCell('已读完', `${this.overview.finishedBooksCount} 本`, false)
                    this.TransferMetricCell(
                      '传书模块',
                      this.featureModules().transferAndOpdsEnabled ? '已开启' : '已关闭',
                      this.featureModules().transferAndOpdsEnabled,
                    )
                  }
                  .width('100%')

                  Flex({ wrap: FlexWrap.Wrap }) {
                    this.TransferFormatChip('TXT')
                    this.TransferFormatChip('EPUB')
                    this.TransferFormatChip('MOBI')
                    this.TransferFormatChip('AZW3')
                    this.TransferFormatChip('FB2')
                    this.TransferFormatChip('PDF')
                  }
                  .width('100%')
                }
                .width('100%')
              }

              this.GroupLabel('导入与传书')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
                Column() {
                  this.TransferActionRow(
                    'plus',
                    '本地文件导入',
                    '从设备存储选择 TXT、EPUB、PDF、MOBI 等书籍',
                    '支持 6 种格式',
                    true,
                    () => this.onImportLocalBook(),
                  )
                  Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                    .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })
                  this.TransferActionRow(
                    'wifiTransfer',
                    'Wi-Fi 局域网传书',
                    '同一局域网内通过电脑或手机浏览器极速传书',
                    this.featureModules().transferAndOpdsEnabled ? '' : '未开启',
                    this.featureModules().transferAndOpdsEnabled,
                    () => this.onOpenLanTransfer(),
                  )
                }
                .width('100%')
              }

              if (!this.featureModules().transferAndOpdsEnabled) {
                OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
                  Row({ space: OMNI_SPACING.inlineRelaxed }) {
                    Column({ space: 2 }) {
                      Text('Wi-Fi 传书模块已关闭')
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.surfacePal().inkPrimary)
                      Text('开启后即可在同一局域网内通过浏览器极速传书')
                        .fontSize(12)
                        .fontColor(this.surfacePal().inkSecondary)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    WeReadTonalPillButton({
                      label: '立即开启',
                      isDark: this.appIsDark,
                      onTap: () => {
                        this.updateFeatureModules(undefined, undefined, true);
                      },
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
              }

              this.GroupLabel('书库整理与迁移')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
                Column() {
                  this.TransferActionRow(
                    'filterPurify',
                    '正文替换净化',
                    '管理错字修正、水印清理与自定义正则过滤规则',
                    this.replaceRuleCount > 0 ? `${this.replaceRuleCount} 条` : '',
                    true,
                    () => this.onOpenReplaceRules(),
                  )
                  Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                    .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })
                  this.TransferActionRow(
                    'backup',
                    '同步与全量备份',
                    '前往配置 WebDAV 云同步或导出书库本地备份包',
                    this.featureModules().syncAndBackupEnabled ? '' : '已关闭',
                    true,
                    () => this.onOpenSyncBackup(),
                  )
                }
                .width('100%')
              }

              this.GroupLabel('使用说明')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
                Column({ space: 8 }) {
                  this.TransferGuideBullet('局域网 Wi-Fi 传书需保证手机与电脑处于同一网络，支持在浏览器中批量拖拽上传。')
                  this.TransferGuideBullet('同一本书通过本地导入或 Wi-Fi 传书添加时，系统会按内容指纹自动匹配云端进度与笔记。')
                }
                .width('100%')
              }
            }
            .width('100%')
            .transition(this.detailTransition())
          } else if (this.activeCategory === 'SYNC_BACKUP_NOTES') {
            Column({ space: OMNI_SPACING.stackCard }) {
              this.SectionTitle('同步与备份', '')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetSpacious }) {
                Column({ space: OMNI_SPACING.stackDefault }) {
                  Stack({ alignContent: Alignment.Center }) {
                    WeReadLineIcon({
                      iconName: 'sync',
                      iconSize: 22,
                      iconColor: this.surfacePal().accent,
                      strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                    })
                  }
                  .width(44)
                  .height(44)
                  .borderRadius(12)
                  .backgroundColor(weReadAccentSoftBg(this.pal()))

                  Column({ space: 4 }) {
                    Text('云同步与备份模块已关闭')
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.surfacePal().inkPrimary)
                    Text('开启后可通过 WebDAV 跨设备同步阅读进度、书签、笔记与排版设置，并支持导出或恢复本地备份包。')
                      .fontSize(13)
                      .lineHeight(19)
                      .fontColor(this.surfacePal().inkSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')

                  WeReadPrimaryPillButton({
                    label: '开启云同步与备份',
                    isDark: this.appIsDark,
                    onTap: () => {
                      this.updateFeatureModules(undefined, true);
                    },
                  })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
              }
            }
            .width('100%')
            .transition(this.detailTransition())
          } else if (this.activeCategory === 'SUPPORT_AUTHOR') {
            Column({ space: OMNI_SPACING.stackCard }) {
            this.SectionTitle('支持作者', '')
            SupportAuthorView({
              embeddedInScroll: true,
              onShowToast: (msg: string): void => this.onShowToast(msg),
            })
            }
            .width('100%')
            .transition(this.detailTransition())
          } else {
            Column({ space: OMNI_SPACING.stackCard }) {
            this.SectionTitle('存储与关于', '')

            this.GroupLabel('应用与存储')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Row({ space: OMNI_SPACING.inlineRelaxed }) {
                WeReadLineIcon({
                  iconName: 'delete',
                  iconSize: 18,
                  iconColor: this.surfacePal().inkSecondary,
                  strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                })
                Text('清理缓存')
                  .fontSize(14)
                  .fontColor(this.surfacePal().inkPrimary)
                Blank()
                Text(this.cacheSizeLabel)
                  .fontSize(13)
                  .fontColor(this.surfacePal().inkSecondary)
                WeReadLineIcon({
                  iconName: 'chevronRight',
                  iconSize: 16,
                  iconColor: this.surfacePal().inkSecondary,
                  strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                })
              }
              .width('100%')
              .padding({
                left: OMNI_SPACING.insetDefault,
                right: OMNI_SPACING.insetDefault,
                top: 14,
                bottom: 14,
              })
              .onClick(() => {
                this.onClearCache();
              })
            }

            this.GroupLabel('关于境阅')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
              Column({ space: 6 }) {
                Row() {
                  Text('境阅 OmniReader')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.surfacePal().inkPrimary)
                  Blank()
                  Text(this.appVersionLabel)
                    .fontSize(12)
                    .fontColor(this.surfacePal().inkSecondary)
                }
                .width('100%')
              }
              .width('100%')
            }
            }
            .width('100%')
            .transition(this.detailTransition())
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
        .padding({
          left: OMNI_SPACING.insetSpacious,
          right: Math.max(OMNI_SPACING.insetSpacious, this.rightSafeAreaVp + OMNI_SPACING.insetDefault),
          top: this.showHeader ? resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, OMNI_SPACING.insetDefault) : OMNI_SPACING.insetDefault,
          bottom: Math.max(OMNI_SPACING.space300, this.bottomSafeAreaVp + OMNI_SPACING.space200),
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .backgroundColor(this.surfacePal().paperCanvas)
    .scrollBar(BarState.Off)
  }
}
