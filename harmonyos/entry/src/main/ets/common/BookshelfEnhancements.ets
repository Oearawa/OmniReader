import { curves } from '@kit.ArkUI';
import {
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  BookshelfFormatFilter,
  BookshelfSortBy,
  BookshelfStatusFilter,
} from 'core_model';
import { BackupPreviewCounts } from '../persistence/LocalBackupManager';
import {
  OMNI_BOOK_MORPH_BOOK_ID_KEY,
  OMNI_BOOK_MORPH_OPENED_ID_KEY,
  OMNI_BOOK_MORPH_ORIGIN_KEY,
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  parseStoredBookMorphOrigin,
  recordBookMorphLaunch,
  resolveBookMorphKey,
  resolveOmniSurfacePalette,
  shouldAttachBookMorphKey,
} from './OmniDesignTokens';
import {
  OmniGroupedCard,
  OmniMorphingPillTabs,
  OmniPressable,
  omniGlassCardFillHex,
  resolveOmniGlassSheetOptions,
} from './OmniPrimitives';
import { WeReadLineIcon } from './WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  SegmentedPillOption,
  WEREAD_TOKENS,
  WeReadPrimaryPillButton,
  WeReadTonalPillButton,
} from './WeReadTheme';

interface FilterChipSpec {
  key: BookshelfStatusFilter;
  label: string;
}

const STATUS_CHIPS: FilterChipSpec[] = [
  { key: 'all', label: '全部' },
  { key: 'reading', label: '在读' },
  { key: 'unread', label: '未读' },
  { key: 'finished', label: '已读完' },
];

interface SortSpec {
  key: BookshelfSortBy;
  label: string;
}

interface FormatSpec {
  key: BookshelfFormatFilter;
  label: string;
}

const FORMAT_ROW_1: FormatSpec[] = [
  { key: 'ALL', label: '全部' },
  { key: 'EPUB', label: 'EPUB' },
  { key: 'MOBI', label: 'MOBI' },
  { key: 'AZW3', label: 'AZW3' },
];

const FORMAT_ROW_2: FormatSpec[] = [
  { key: 'FB2', label: 'FB2' },
  { key: 'TXT', label: 'TXT' },
  { key: 'PDF', label: 'PDF' },
  { key: 'WEB', label: '网文' },
];

const SORT_ROW_1: SortSpec[] = [
  { key: 'recent', label: '最近阅读' },
  { key: 'added', label: '最近导入' },
];

const SORT_ROW_2: SortSpec[] = [
  { key: 'title', label: '按书名' },
  { key: 'progress', label: '阅读进度' },
];

function parseStatusChipKey(key: string): BookshelfStatusFilter {
  if (key === 'reading') {
    return 'reading';
  }
  if (key === 'unread') {
    return 'unread';
  }
  if (key === 'finished') {
    return 'finished';
  }
  return 'all';
}

function accentSoftBg(isDark: boolean): string {
  return isDark ? '#2E2F80ED' : '#1A2F80ED';
}

function computeFilterPillTrackWidthVp(options: SegmentedPillOption[]): number {
  let total: number = 6;
  for (let i = 0; i < options.length; i++) {
    const labelLen: number = options[i].label.length;
    total += Math.max(58, labelLen * 13 + 26);
  }
  return total;
}

function resolveCoverImageSource(coverUri: string): string {
  const trimmed: string = coverUri.trim();
  if (
    trimmed.startsWith('http://') ||
    trimmed.startsWith('https://') ||
    trimmed.startsWith('file://') ||
    trimmed.startsWith('data:')
  ) {
    return trimmed;
  }
  return `file://${trimmed}`;
}

@Component
export struct BookshelfFilterStrip {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @Prop filterState: BookshelfFilterState;
  @Prop groups: BookGroupRecord[] = [];
  @Prop horizontalPaddingVp: number = 16;
  onUpdateFilter: (next: BookshelfFilterState) => void = () => {};
  onOpenGroupManager: () => void = () => {};
  @State private showSortFormatMenu: boolean = false;

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  private buildPillOptions(): SegmentedPillOption[] {
    const opts: SegmentedPillOption[] = [];
    for (let i = 0; i < STATUS_CHIPS.length; i++) {
      opts.push({
        key: `status:${STATUS_CHIPS[i].key}`,
        label: STATUS_CHIPS[i].label,
      });
    }
    for (let i = 0; i < this.groups.length; i++) {
      opts.push({
        key: `group:${this.groups[i].groupId}`,
        label: this.groups[i].name,
      });
    }
    return opts;
  }

  private selectedPillKey(): string {
    if (this.filterState.groupId !== null) {
      return `group:${this.filterState.groupId}`;
    }
    return `status:${this.filterState.statusFilter}`;
  }

  private updateWith(partial: Partial<BookshelfFilterState>): void {
    this.onUpdateFilter({
      statusFilter: partial.statusFilter ?? this.filterState.statusFilter,
      formatFilter: partial.formatFilter ?? this.filterState.formatFilter,
      groupId: partial.groupId !== undefined ? partial.groupId : this.filterState.groupId,
      sortBy: partial.sortBy ?? this.filterState.sortBy,
      viewMode: partial.viewMode ?? this.filterState.viewMode,
    });
  }

  private handleSelectPill(key: string): void {
    if (key.startsWith('status:')) {
      this.updateWith({
        statusFilter: parseStatusChipKey(key.substring(7)),
        groupId: null,
      });
      return;
    }
    if (key.startsWith('group:')) {
      const gid: string = key.substring(6);
      if (this.filterState.groupId === gid) {
        this.updateWith({ groupId: null });
      } else {
        this.updateWith({ statusFilter: 'all', groupId: gid });
      }
    }
  }

  private canResetFilter(): boolean {
    return this.filterState.viewMode !== 'grid' ||
      this.filterState.sortBy !== 'recent' ||
      this.filterState.formatFilter !== 'ALL';
  }

  private hasActiveFilterOrSort(): boolean {
    return this.filterState.formatFilter !== 'ALL' || this.filterState.sortBy !== 'recent';
  }

  @Builder
  private SortCardItem(opt: SortSpec) {
    Row() {
      Text(opt.label)
        .fontSize(13)
        .fontWeight(this.filterState.sortBy === opt.key ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.filterState.sortBy === opt.key ? this.surfPal().accent : this.surfPal().inkPrimary)
        .maxLines(1)
      Blank()
      if (this.filterState.sortBy === opt.key) {
        WeReadLineIcon({
          iconName: 'check',
          iconSize: 14,
          iconColor: this.surfPal().accent,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
    }
    .layoutWeight(1)
    .height(42)
    .padding({ left: 14, right: 14 })
    .backgroundColor(this.filterState.sortBy === opt.key ? accentSoftBg(this.appIsDark) : omniGlassCardFillHex(this.appIsDark))
    .borderRadius(12)
    .border({
      width: this.filterState.sortBy === opt.key ? 1.2 : OMNI_SHAPES.hairlineWidth,
      color: this.filterState.sortBy === opt.key ? this.surfPal().accent : this.surfPal().inkHairline,
    })
    .onClick(() => {
      this.updateWith({ sortBy: opt.key });
    })
  }

  @Builder
  private FormatPillItem(opt: FormatSpec) {
    Row() {
      Text(opt.label)
        .fontSize(12)
        .fontWeight(this.filterState.formatFilter === opt.key ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.filterState.formatFilter === opt.key ? this.surfPal().accent : this.surfPal().inkPrimary)
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(36)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.filterState.formatFilter === opt.key ? accentSoftBg(this.appIsDark) : omniGlassCardFillHex(this.appIsDark))
    .borderRadius(10)
    .border({
      width: this.filterState.formatFilter === opt.key ? 1.2 : OMNI_SHAPES.hairlineWidth,
      color: this.filterState.formatFilter === opt.key ? this.surfPal().accent : this.surfPal().inkHairline,
    })
    .onClick(() => {
      this.updateWith({ formatFilter: opt.key });
    })
  }

  @Builder
  SortFormatSheetBuilder() {
    Column({ space: 18 }) {
      Row() {
        Text('筛选与排序')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.surfPal().inkPrimary)
        Blank()
        Text('重置')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.canResetFilter() ? this.surfPal().accent : this.surfPal().inkMuted)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.canResetFilter()) {
              this.updateWith({ viewMode: 'grid', sortBy: 'recent', formatFilter: 'ALL' });
            }
          })
      }
      .width('100%')

      Column({ space: 10 }) {
        Text('视图方式')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfPal().inkSecondary)
          .width('100%')
        Row({ space: 10 }) {
          Row({ space: 6 }) {
            WeReadLineIcon({
              iconName: 'viewGrid',
              iconSize: 16,
              iconColor: this.filterState.viewMode !== 'list' ? this.surfPal().accent : this.surfPal().inkSecondary,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
            Text('网格视图')
              .fontSize(13)
              .fontWeight(this.filterState.viewMode !== 'list' ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.filterState.viewMode !== 'list' ? this.surfPal().accent : this.surfPal().inkPrimary)
          }
          .layoutWeight(1)
          .height(44)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.filterState.viewMode !== 'list' ? accentSoftBg(this.appIsDark) : omniGlassCardFillHex(this.appIsDark))
          .borderRadius(12)
          .border({
            width: this.filterState.viewMode !== 'list' ? 1.2 : OMNI_SHAPES.hairlineWidth,
            color: this.filterState.viewMode !== 'list' ? this.surfPal().accent : this.surfPal().inkHairline,
          })
          .onClick(() => {
            this.updateWith({ viewMode: 'grid' });
          })

          Row({ space: 6 }) {
            WeReadLineIcon({
              iconName: 'viewList',
              iconSize: 16,
              iconColor: this.filterState.viewMode === 'list' ? this.surfPal().accent : this.surfPal().inkSecondary,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
            Text('列表视图')
              .fontSize(13)
              .fontWeight(this.filterState.viewMode === 'list' ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.filterState.viewMode === 'list' ? this.surfPal().accent : this.surfPal().inkPrimary)
          }
          .layoutWeight(1)
          .height(44)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.filterState.viewMode === 'list' ? accentSoftBg(this.appIsDark) : omniGlassCardFillHex(this.appIsDark))
          .borderRadius(12)
          .border({
            width: this.filterState.viewMode === 'list' ? 1.2 : OMNI_SHAPES.hairlineWidth,
            color: this.filterState.viewMode === 'list' ? this.surfPal().accent : this.surfPal().inkHairline,
          })
          .onClick(() => {
            this.updateWith({ viewMode: 'list' });
          })
        }
        .width('100%')
      }
      .width('100%')

      Column({ space: 10 }) {
        Text('排序方式')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfPal().inkSecondary)
          .width('100%')
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            ForEach(SORT_ROW_1, (opt: SortSpec) => {
              this.SortCardItem(opt)
            }, (opt: SortSpec) => opt.key)
          }
          .width('100%')
          Row({ space: 8 }) {
            ForEach(SORT_ROW_2, (opt: SortSpec) => {
              this.SortCardItem(opt)
            }, (opt: SortSpec) => opt.key)
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')

      Column({ space: 10 }) {
        Text('格式筛选')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfPal().inkSecondary)
          .width('100%')
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            ForEach(FORMAT_ROW_1, (opt: FormatSpec) => {
              this.FormatPillItem(opt)
            }, (opt: FormatSpec) => opt.key)
          }
          .width('100%')
          Row({ space: 8 }) {
            ForEach(FORMAT_ROW_2, (opt: FormatSpec) => {
              this.FormatPillItem(opt)
            }, (opt: FormatSpec) => opt.key)
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')

      WeReadPrimaryPillButton({
        label: '完成',
        isDark: this.appIsDark,
        onTap: () => {
          this.showSortFormatMenu = false;
        },
      })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
    .backgroundColor(Color.Transparent)
  }

  build() {
    Row({ space: OMNI_SPACING.inlineTight }) {
      Scroll() {
        Row({ space: OMNI_SPACING.inlineDefault }) {
          Column() {
            OmniMorphingPillTabs({
              options: this.buildPillOptions(),
              selectedKey: this.selectedPillKey(),
              isDark: this.appIsDark,
              onSelect: (key: string) => {
                this.handleSelectPill(key);
              },
            })
          }
          .width(computeFilterPillTrackWidthVp(this.buildPillOptions()))
        }
        .alignItems(VerticalAlign.Center)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .layoutWeight(1)

      Stack({ alignContent: Alignment.TopEnd }) {
        Button({ type: ButtonType.Normal }) {
          WeReadLineIcon({
            iconName: 'sort',
            iconSize: 18,
            iconColor: this.hasActiveFilterOrSort()
              ? this.surfPal().accent
              : this.surfPal().inkSecondary,
            strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
          })
        }
          .accessibilityText('筛选与排序')
          .width(38)
          .height(38)
          .padding(0)
          .borderRadius(19)
          .backgroundColor(Color.Transparent)
          .bindSheet($$this.showSortFormatMenu, this.SortFormatSheetBuilder(), resolveOmniGlassSheetOptions(this.appIsDark))
          .onClick(() => {
            this.showSortFormatMenu = true;
          })

        if (this.hasActiveFilterOrSort()) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(this.surfPal().accent)
            .margin({ top: 7, right: 7 })
            .hitTestBehavior(HitTestMode.None)
        }
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: this.horizontalPaddingVp, right: Math.max(8, this.horizontalPaddingVp - 8), bottom: 8 })
  }
}

@Component
export struct SelectionCircleBadge {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop selected: boolean = false;

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  build() {
    Column() {
      if (this.selected) {
        WeReadLineIcon({
          iconName: 'check',
          iconSize: 12,
          iconColor: '#FFFFFF',
          strokeWidthPx: 2.1,
        })
      }
    }
    .width(22)
    .height(22)
    .borderRadius(11)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.selected ? this.surfPal().accent : '#B3FFFFFF')
    .border({
      width: 1.5,
      color: this.selected ? this.surfPal().accent : '#9CA3AF',
    })
    .scale({
      x: this.selected ? 1.0 : 0.92,
      y: this.selected ? 1.0 : 0.92,
    })
    .animation(
      this.reduceMotion
        ? { duration: 0 }
        : { curve: curves.springMotion(OMNI_MOTION.pressSpringResponse, OMNI_MOTION.pressSpringDampingFraction) },
    )
  }
}

@Component
export struct BookshelfListRow {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @StorageProp(OMNI_BOOK_MORPH_BOOK_ID_KEY) activeMorphBookId: string = '';
  @StorageProp(OMNI_BOOK_MORPH_ORIGIN_KEY) activeMorphOriginRaw: string = '';
  @StorageProp(OMNI_BOOK_MORPH_OPENED_ID_KEY) openedMorphBookId: string = '';
  @Prop book: Book;
  @Prop durationSec: number = 0;
  @Prop unreadUpdateCount: number = 0;
  @Prop selectionMode: boolean = false;
  @Prop selected: boolean = false;
  onTapRow: () => void = () => {};
  onOpenMenu: () => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  private resolveListMorphKey(): string {
    const allowed: boolean = shouldAttachBookMorphKey(
      this.book.bookId,
      this.activeMorphBookId,
      parseStoredBookMorphOrigin(this.activeMorphOriginRaw),
      'LIST',
      this.reduceMotion,
    );
    return allowed ? resolveBookMorphKey(this.book.bookId) : '';
  }

  private isMorphingToReader(): boolean {
    return !this.reduceMotion &&
      this.openedMorphBookId === this.book.bookId &&
      this.resolveListMorphKey().length > 0;
  }

  private formatDurationLabel(): string {
    const mins = Math.floor(this.durationSec / 60);
    if (mins >= 60) {
      return `${Math.floor(mins / 60)}小时${mins % 60}分`;
    }
    return mins > 0 ? `${mins}分钟` : '';
  }

  build() {
    Row({ space: 12 }) {
      if (this.selectionMode) {
        SelectionCircleBadge({ selected: this.selected })
      }

      Stack() {
        Stack({ alignContent: Alignment.Center }) {
          if (this.book.coverUri !== null && this.book.coverUri !== undefined && this.book.coverUri.trim().length > 0) {
            Image(resolveCoverImageSource(this.book.coverUri))
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
          } else {
            Text(this.book.title.slice(0, 4))
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#4A4235')
              .maxLines(2)
              .padding(4)
          }

          Row()
            .width(2.5)
            .height('100%')
            .position({ x: 0, y: 0 })
            .linearGradient({
              angle: 90,
              colors: [['#2E000000', 0.0], ['#00000000', 1.0]],
            })
        }
        .width('100%')
        .height('100%')
        .borderRadius(OMNI_SHAPES.radiusCover)
        .clip(true)
        .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfPal().inkHairline })
        .backgroundColor('#F3EFE6')
      }
      .id(`omni_morph_cover_${this.book.bookId}`)
      .opacity(this.isMorphingToReader() ? 0 : 1)
      .width(46)
      .aspectRatio(0.75)

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          if (this.book.isPinned === true) {
            Row({ space: 2 }) {
              WeReadLineIcon({
                iconName: 'pin',
                iconSize: 9,
                iconColor: this.surfPal().accent,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
              Text('置顶')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfPal().accent)
            }
            .backgroundColor(accentSoftBg(this.appIsDark))
            .borderRadius(OMNI_SHAPES.radiusPill)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          }
          Text(this.book.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.surfPal().inkPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(this.book.author.length > 0 ? this.book.author : '未知作者')
            .fontSize(12)
            .fontColor(this.surfPal().inkSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.book.format)
            .fontSize(10)
            .fontColor(this.surfPal().accent)
            .backgroundColor(accentSoftBg(this.appIsDark))
            .borderRadius(OMNI_SHAPES.radiusPill)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          if (this.unreadUpdateCount > 0) {
            Text(`更新 ${this.unreadUpdateCount} 章`)
              .fontSize(10)
              .fontColor(Color.White)
              .backgroundColor(this.surfPal().accent)
              .borderRadius(OMNI_SHAPES.radiusPill)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          }
        }
        .width('100%')

        Row({ space: 8 }) {
          Progress({ value: Math.round(Math.min(1, Math.max(0, this.book.progressRatio)) * 100), total: 100, type: ProgressType.Linear })
            .color(this.surfPal().accent)
            .backgroundColor(this.surfPal().paperCanvas)
            .height(2.5)
            .layoutWeight(1)
          Text(
            this.formatDurationLabel().length > 0
              ? `${Math.round(Math.min(1, Math.max(0, this.book.progressRatio)) * 100)}% · ${this.formatDurationLabel()}`
              : `${Math.round(Math.min(1, Math.max(0, this.book.progressRatio)) * 100)}%`,
          )
            .fontSize(11)
            .fontColor(this.surfPal().inkSecondary)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(this.surfPal().paperSurface)
    .borderRadius(OMNI_SHAPES.radiusControl)
    .border({
      width: OMNI_SHAPES.hairlineWidth,
      color: this.selected ? this.surfPal().accent : this.surfPal().inkHairline,
    })
    .onClick(() => {
      if (!this.selectionMode) {
        recordBookMorphLaunch(this.book.bookId, 'LIST');
      }
      this.onTapRow();
    })
    .gesture(
      LongPressGesture({ repeat: false })
        .onAction(() => {
          if (!this.selectionMode) {
            this.onOpenMenu();
          }
        }),
    )
  }
}

@Component
export struct BookshelfEmptyStateCard {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @Prop isFiltered: boolean = false;
  onImport: () => void = () => {};
  onResetFilter: () => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  build() {
    Column() {
      OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 28 }) {
        Column({ space: 12 }) {
          Row() {
            WeReadLineIcon({
              iconName: 'bookshelf',
              iconSize: 28,
              iconColor: this.surfPal().inkMuted,
              strokeWidthPx: 1.6,
            })
          }
          .width(56)
          .height(56)
          .borderRadius(28)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .backgroundColor(this.surfPal().paperCanvas)

          Text(this.isFiltered ? '当前筛选下暂无书籍' : '书架还没有藏书')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.surfPal().inkPrimary)

          Text(this.isFiltered ? '切换分组或重置筛选' : '支持 TXT / EPUB / MOBI / AZW3 / FB2 / PDF')
            .fontSize(12)
            .fontColor(this.surfPal().inkSecondary)
            .textAlign(TextAlign.Center)

          if (!this.isFiltered) {
            Column() {
              WeReadPrimaryPillButton({
                label: '导入本地书籍',
                leadingIcon: 'plus',
                isDark: this.appIsDark,
                onTap: () => {
                  this.onImport();
                },
              })
            }
            .margin({ top: 4 })
          } else {
            Column() {
              WeReadTonalPillButton({
                label: '重置筛选条件',
                leadingIcon: 'refresh',
                isDark: this.appIsDark,
                onTap: () => {
                  this.onResetFilter();
                },
              })
            }
            .margin({ top: 4 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
  }
}

@Component
export struct BookshelfMultiSelectBar {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @Prop selectedCount: number = 0;
  onMoveToGroup: () => void = () => {};
  onRemoveSelected: () => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  build() {
    Row({ space: 12 }) {
      Column() {
        WeReadTonalPillButton({
          label: '移入分组',
          leadingIcon: 'folder',
          active: this.selectedCount > 0,
          isEnabled: this.selectedCount > 0,
          fullWidth: true,
          isDark: this.appIsDark,
          onTap: () => {
            this.onMoveToGroup();
          },
        })
      }
      .layoutWeight(1)

      Column() {
        WeReadPrimaryPillButton({
          label: `移出书架 (${this.selectedCount})`,
          leadingIcon: 'delete',
          isEnabled: this.selectedCount > 0,
          fillColor: this.surfPal().danger,
          fullWidth: true,
          isDark: this.appIsDark,
          onTap: () => {
            this.onRemoveSelected();
          },
        })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 12 })
    .backgroundColor(this.surfPal().paperSurface)
    .border({ width: { top: OMNI_SHAPES.hairlineWidth }, color: this.surfPal().inkHairline })
  }
}

@Component
export struct LocalBackupCard {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @Prop preview: BackupPreviewCounts;
  @Prop busy: boolean = false;
  @Prop statusMessage: string = '';
  onExportBackup: () => void = () => {};
  onImportBackup: () => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  build() {
    OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 16 }) {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          WeReadLineIcon({
            iconName: 'backup',
            iconSize: 18,
            iconColor: this.surfPal().accent,
            strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
          })
          Text('本地备份与还原')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.surfPal().inkPrimary)
        }
        .width('100%')

        Text(`书籍 ${this.preview.books} · 分组 ${this.preview.groups} · 笔记 ${this.preview.annotations} · 统计 ${this.preview.sessions} · 字体 ${this.preview.fonts}`)
          .fontSize(12)
          .fontColor(this.surfPal().inkSecondary)
          .width('100%')

        if (this.statusMessage.length > 0) {
          Text(this.statusMessage)
            .fontSize(12)
            .fontColor(this.surfPal().accent)
            .width('100%')
        }

        Row({ space: 10 }) {
          Column() {
            WeReadPrimaryPillButton({
              label: '导出完整备份',
              leadingIcon: 'backup',
              isEnabled: !this.busy,
              fullWidth: true,
              isDark: this.appIsDark,
              onTap: () => {
                this.onExportBackup();
              },
            })
          }
          .layoutWeight(1)

          Column() {
            WeReadTonalPillButton({
              label: '从备份恢复',
              leadingIcon: 'refresh',
              isEnabled: !this.busy,
              fullWidth: true,
              isDark: this.appIsDark,
              onTap: () => {
                this.onImportBackup();
              },
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
    }
  }
}
