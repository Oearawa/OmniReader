import {
  AppDarkMode,
  FeatureModuleConfig,
  ReaderPageTurnMode,
  ReaderSettings,
  createDefaultReaderSettings,
  sanitizeFeatureModuleConfig,
} from 'core_model';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import {
  OmniGroupedCard,
  OmniPressable,
} from '../common/OmniPrimitives';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
} from '../common/WeReadTheme';
import {
  TOP_SAFE_AREA_VP_KEY,
  resolveTopSafeAreaPaddingVp,
} from '../common/WindowSystemBarHelper';
import { formatReadingDuration } from '../stats/ReadingStatsView';
import { SettingsSplitCategory } from './SettingsSplitPane';

export interface SettingsPaneLayoutSpec {
  isSplitPane: boolean;
  leftCols: number;
  rightCols: number;
  leftPaneWidthVp: number;
  rightPaneWidthVp: number;
}

export function resolveSettingsPaneLayout(widthVp: number): SettingsPaneLayoutSpec {
  const safeW: number = Number.isFinite(widthVp) && widthVp > 0 ? widthVp : 0;
  if (safeW < 640) {
    return {
      isSplitPane: false,
      leftCols: 24,
      rightCols: 0,
      leftPaneWidthVp: 0,
      rightPaneWidthVp: 0,
    };
  }
  const leftW: number = safeW < 840
    ? Math.max(220, Math.min(248, Math.round((safeW * 8) / 24)))
    : Math.max(260, Math.min(300, Math.round((safeW * 7) / 24)));
  const rightW: number = Math.max(0, Math.round(safeW) - leftW);
  return {
    isSplitPane: true,
    leftCols: 8,
    rightCols: 16,
    leftPaneWidthVp: leftW,
    rightPaneWidthVp: rightW,
  };
}

export interface SettingsOverviewStats {
  totalDurationSec: number;
  monthDurationSec: number;
  readingBooksCount: number;
  finishedBooksCount: number;
  notesCount: number;
  enabledSourcesCount: number;
  totalSourcesCount: number;
}

export interface PickerOptionItem {
  key: string;
  label: string;
}

export type SettingsPickerKind = 'pageTurn' | 'darkMode' | 'preload';

export function pageTurnModeDisplayLabel(mode: string): string {
  if (mode === 'simulation') {
    return '仿真翻页';
  }
  if (mode === 'scroll') {
    return '上下滚动';
  }
  if (mode === 'none') {
    return '无动画';
  }
  return '平移翻页';
}

export function darkModeDisplayLabel(mode?: string): string {
  if (mode === 'light') {
    return '浅色';
  }
  if (mode === 'dark') {
    return '深色';
  }
  return '跟随系统';
}

export function preloadChapterCountDisplayLabel(count?: number): string {
  const n = count !== undefined ? count : 5;
  if (n <= 0) {
    return '关闭';
  }
  return `后 ${n} 章`;
}

export const PAGE_TURN_OPTIONS: PickerOptionItem[] = [
  { key: 'simulation', label: '仿真翻页' },
  { key: 'slide', label: '平移翻页' },
  { key: 'scroll', label: '上下滚动' },
  { key: 'none', label: '无动画' },
];

export const DARK_MODE_OPTIONS: PickerOptionItem[] = [
  { key: 'system', label: '跟随系统' },
  { key: 'light', label: '浅色' },
  { key: 'dark', label: '深色' },
];

export const PRELOAD_COUNT_OPTIONS: PickerOptionItem[] = [
  { key: '0', label: '关闭' },
  { key: '3', label: '后 3 章' },
  { key: '5', label: '后 5 章' },
  { key: '10', label: '后 10 章' },
  { key: '20', label: '后 20 章' },
];

export function cloneSettingsWithPickerSelection(
  s: ReaderSettings,
  kind: SettingsPickerKind,
  key: string,
): ReaderSettings {
  let nextPageTurn: ReaderPageTurnMode = s.pageTurnMode;
  let nextDarkMode: AppDarkMode = s.darkMode ?? 'system';
  let nextPreload: number = s.preloadChapterCount ?? 5;
  if (kind === 'pageTurn') {
    nextPageTurn = key === 'simulation' || key === 'scroll' || key === 'none' ? key : 'slide';
  } else if (kind === 'darkMode') {
    nextDarkMode = key === 'light' || key === 'dark' ? key : 'system';
  } else if (kind === 'preload') {
    const parsed: number = parseInt(key, 10);
    nextPreload = Number.isFinite(parsed) ? Math.max(0, Math.min(20, parsed)) : 5;
  }
  return {
    schemaVersion: s.schemaVersion,
    theme: s.theme,
    fontSizeSp: s.fontSizeSp,
    lineHeightMultiplier: s.lineHeightMultiplier,
    letterSpacingEm: s.letterSpacingEm,
    paragraphSpacingDp: s.paragraphSpacingDp,
    pageTurnMode: nextPageTurn,
    dualColumnMode: s.dualColumnMode,
    ttsSpeechRate: s.ttsSpeechRate,
    horizontalMarginDp: s.horizontalMarginDp,
    paragraphSpacingEm: s.paragraphSpacingEm,
    firstLineIndent: s.firstLineIndent ?? true,
    fontFamily: s.fontFamily,
    typographyMode: 'purified',
    darkMode: nextDarkMode,
    keepScreenOn: s.keepScreenOn ?? false,
    volumeKeyTurn: s.volumeKeyTurn ?? false,
    volumeKeyInvert: s.volumeKeyInvert ?? false,
    leftTapNextPage: s.leftTapNextPage ?? false,
    preloadChapterCount: nextPreload,
    chineseConversionMode: s.chineseConversionMode,
    tapZonePreset: s.tapZonePreset,
    nineGridTapActions: s.nineGridTapActions,
    autoTurnIntervalSec: s.autoTurnIntervalSec,
    featureModules: s.featureModules,
    updatedAt: Date.now(),
  };
}

@Component
export struct SettingsTabView {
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
  @Prop appVersionLabel: string = 'v1.3.0';

  onSelectCategory: (cat: SettingsSplitCategory) => void = () => {};
  onOpenReadingStats: () => void = () => {};
  onOpenBookSourceManager: () => void = () => {};
  onOpenAllNotes: () => void = () => {};

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private featureModules(): FeatureModuleConfig {
    return sanitizeFeatureModuleConfig(this.readerSettings.featureModules);
  }

  @Builder
  private GroupHeader(title: string) {
    Text(title)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.surfacePal().inkSecondary)
      .width('100%')
      .padding({ left: OMNI_SPACING.space050, bottom: OMNI_SPACING.space050 })
  }

  @Builder
  private RowDivider() {
    Divider()
      .strokeWidth(OMNI_SHAPES.hairlineWidth)
      .color(this.surfacePal().inkHairline)
      .margin({ left: OMNI_SPACING.insetDefault })
  }

  @Builder
  private MiniStatCard(label: string, value: string, onTap: () => void) {
    Column() {
      OmniPressable({ onTap: onTap }) {
        OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
          Row() {
            Text(label)
              .fontSize(13)
              .fontColor(this.surfacePal().inkSecondary)
            Blank()
            Text(value)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
          }
          .width('100%')
          .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 14, bottom: 14 })
        }
      }
    }
    .layoutWeight(1)
  }

  @Builder
  private CategoryRow(
    icon: WeReadIconName,
    title: string,
    valueText: string,
    onTap: () => void,
  ) {
    Row({ space: OMNI_SPACING.inlineRelaxed }) {
      WeReadLineIcon({
        iconName: icon,
        iconSize: 18,
        iconColor: this.surfacePal().inkSecondary,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Regular)
        .fontColor(this.surfacePal().inkPrimary)
        .maxLines(1)
      Blank()
      if (valueText.length > 0) {
        Text(valueText)
          .fontSize(13)
          .fontColor(this.surfacePal().inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 160 })
      }
      WeReadLineIcon({
        iconName: 'chevronRight',
        iconSize: 16,
        iconColor: this.surfacePal().inkSecondary,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({
      left: OMNI_SPACING.insetDefault,
      right: OMNI_SPACING.insetDefault,
      top: OMNI_SPACING.insetCompact,
      bottom: OMNI_SPACING.insetCompact,
    })
    .alignItems(VerticalAlign.Center)
    .onClick(onTap)
  }

  build() {
    Column() {
      Scroll() {
        Column() {
          Column({ space: OMNI_SPACING.stackCard }) {
            Text('设置')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
              .width('100%')
              .padding({ top: OMNI_SPACING.space050, bottom: OMNI_SPACING.space025 })

            Column() {
              this.GroupHeader('阅读与偏好')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
                Column() {
                  this.CategoryRow(
                    'bookOpen',
                    '阅读与交互',
                    '',
                    () => this.onSelectCategory('READING_INTERACTION'),
                  )
                  this.RowDivider()
                  this.CategoryRow(
                    'moon',
                    '外观与排版',
                    '',
                    () => this.onSelectCategory('APPEARANCE_LAYOUT'),
                  )
                  this.RowDivider()
                  this.CategoryRow(
                    'sliders',
                    '功能模块',
                    '',
                    () => this.onSelectCategory('FEATURE_MODULES'),
                  )
                }
              }
            }
            .width('100%')

            Column() {
              this.GroupHeader('内容与数据')
              OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
                Column() {
                  this.CategoryRow(
                    'wifiTransfer',
                    '传书与书库',
                    this.featureModules().transferAndOpdsEnabled ? 'Wi-Fi 传书' : '本地导入',
                    () => this.onSelectCategory('TRANSFER_LIBRARY'),
                  )
                  this.RowDivider()
                  this.CategoryRow(
                    'sync',
                    '同步与备份',
                    !this.featureModules().syncAndBackupEnabled ? '已关闭' : (this.webDavConfigured ? '已配置' : ''),
                    () => this.onSelectCategory('SYNC_BACKUP_NOTES'),
                  )
                  this.RowDivider()
                  this.CategoryRow(
                    'highlightNote',
                    '笔记',
                    this.overview.notesCount > 0 ? `${this.overview.notesCount} 条` : '',
                    () => this.onSelectCategory('NOTES_MANAGER'),
                  )
                  this.RowDivider()
                  this.CategoryRow(
                    'info',
                    '存储与关于',
                    '',
                    () => this.onSelectCategory('STATS_STORAGE_ABOUT'),
                  )
                  this.RowDivider()
                  this.CategoryRow(
                    'heart',
                    '支持作者',
                    '',
                    () => this.onSelectCategory('SUPPORT_AUTHOR'),
                  )
                }
              }
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
          .padding({
            left: OMNI_SPACING.insetDefault,
            right: OMNI_SPACING.insetDefault,
            top: OMNI_SPACING.insetCompact,
            bottom: OMNI_SPACING.space300,
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .backgroundColor(this.surfacePal().paperCanvas)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .padding({ top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, 0) })
    .backgroundColor(this.surfacePal().paperCanvas)
  }
}
