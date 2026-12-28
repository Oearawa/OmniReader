import {
  AnnotationColor,
  BookNotesRank,
  BookReadingRank,
  DailyNoteBar,
  DailyReadingBar,
  NoteColorDistributionItem,
  NotesStatsSnapshot,
  ReadingSessionRecord,
  ReadingStatsSnapshot,
  createEmptyNotesStatsSnapshot,
} from 'core_model';
import { WeReadLineIcon } from '../common/WeReadIcons';
import { OMNI_READABLE_MAX_WIDTH_VP } from '../common/OmniGridSystem';
import {
  APP_THEME_STORAGE_KEY,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import {
  OmniEmptyStateCard,
  OmniGroupedCard,
  OmniMetricCell,
  OmniSectionHeader,
} from '../common/OmniPrimitives';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadSheetDragHandle,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { ReadingHeatmapCard } from './ReadingHeatmapCard';
import { formatReadingDuration } from './ReadingStatsFormatters';

export { formatReadingDuration } from './ReadingStatsFormatters';

@Component
export struct BookshelfReadingStatsStrip {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop todayDurationSec: number = 0;
  @Prop streakDays: number = 0;
  onTapStrip: () => void = () => {};

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  build() {
    Row() {
      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.todayDurationSec > 0 ? this.surfacePal().accent : this.surfacePal().inkSecondary)

        Text(
          `今日已读 ${this.todayDurationSec <= 0 ? 0 : Math.max(1, Math.round(this.todayDurationSec / 60))} 分钟 · 连续 ${this.streakDays} 天`,
        )
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfacePal().inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)

      Row({ space: 2 }) {
        Text('阅读统计')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfacePal().accent)
        WeReadLineIcon({
          iconName: 'chevronRight',
          iconSize: 14,
          iconColor: this.surfacePal().accent,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(this.surfacePal().paperSurface)
    .borderRadius(WEREAD_TOKENS.radiusControl)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: this.surfacePal().inkHairline })
    .onClick(() => {
      this.onTapStrip();
    })
  }
}

function resolveStatsNoteColorHex(color: AnnotationColor | string): string {
  if (color === 'blue') {
    return '#4F93E8';
  }
  if (color === 'green') {
    return '#4CAF7D';
  }
  if (color === 'pink') {
    return '#E66D8E';
  }
  if (color === 'purple') {
    return '#9C7CF4';
  }
  return '#F3B73F';
}

@Component
struct NotesStatsSectionView {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop notesStats: NotesStatsSnapshot = createEmptyNotesStatsSnapshot();
  onOpenNotesManager: () => void = () => {};
  onOpenNotesForBook: (bookId: string) => void = () => {};

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  private getMaxDayCount(): number {
    let maxVal = 1;
    for (let i = 0; i < this.notesStats.last7Days.length; i++) {
      if (this.notesStats.last7Days[i].count > maxVal) {
        maxVal = this.notesStats.last7Days[i].count;
      }
    }
    return maxVal;
  }

  build() {
    Column({ space: 10 }) {
      OmniSectionHeader({
        title: '笔记统计',
        trailingText: '管理笔记 ›',
        hasTrailingAction: true,
        isDark: this.appIsDark,
        onTrailingTap: () => this.onOpenNotesManager(),
      })

      OmniGroupedCard({ isDark: this.appIsDark }) {
        Column({ space: 10 }) {
          Row({ space: 10 }) {
            Column() {
              OmniMetricCell({
                label: '累计笔记',
                value: `${this.notesStats.totalNotesCount} 条`,
                highlight: this.notesStats.totalNotesCount > 0,
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)

            Column() {
              OmniMetricCell({
                label: '想法批注',
                value: `${this.notesStats.thoughtsCount} 条`,
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 10 }) {
            Column() {
              OmniMetricCell({
                label: '涉及书籍',
                value: `${this.notesStats.annotatedBooksCount} 本`,
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)

            Column() {
              OmniMetricCell({
                label: '近 7 日新增',
                value: `${this.notesStats.weekNotesCount} 条`,
                highlight: this.notesStats.weekNotesCount > 0,
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
      }

      if (this.notesStats.totalNotesCount > 0 && this.notesStats.colorDistribution.length > 0) {
        OmniGroupedCard({ isDark: this.appIsDark }) {
          Column({ space: 10 }) {
            Text('划线颜色分布')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
              .width('100%')

            Row({ space: 1 }) {
              ForEach(this.notesStats.colorDistribution, (item: NoteColorDistributionItem) => {
                if (item.count > 0) {
                  Column()
                    .height(8)
                    .layoutWeight(item.count)
                    .backgroundColor(resolveStatsNoteColorHex(item.color))
                }
              }, (item: NoteColorDistributionItem) => `${item.color}_${item.count}`)
            }
            .width('100%')
            .height(8)
            .borderRadius(4)
            .clip(true)
            .backgroundColor(this.surfacePal().inkHairline)

            Row() {
              ForEach(this.notesStats.colorDistribution, (item: NoteColorDistributionItem) => {
                Row({ space: 4 }) {
                  Column()
                    .width(7)
                    .height(7)
                    .borderRadius(3.5)
                    .backgroundColor(resolveStatsNoteColorHex(item.color))
                  Text(`${item.label} ${item.count}`)
                    .fontSize(11)
                    .fontColor(this.surfacePal().inkSecondary)
                }
              }, (item: NoteColorDistributionItem) => `leg_${item.color}_${item.count}_${this.appIsDark}_${this.appThemeId}`)
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .width('100%')
        }
      }

      if (this.notesStats.last7Days.length > 0) {
        OmniGroupedCard({ isDark: this.appIsDark }) {
          Column({ space: 8 }) {
            Row() {
              Text('近 7 日笔记活跃')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.surfacePal().inkPrimary)
              Blank()
              Text(`今日 ${this.notesStats.todayNotesCount} 条`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().accent)
            }
            .width('100%')

            Row({ space: 6 }) {
              ForEach(this.notesStats.last7Days, (bar: DailyNoteBar, idx: number) => {
                Column({ space: 4 }) {
                  Column() {
                    Blank()
                    Row()
                      .width(12)
                      .height(bar.count <= 0 ? 4 : Math.max(8, Math.round((bar.count / this.getMaxDayCount()) * 44)))
                      .borderRadius(6)
                      .backgroundColor(
                        idx === this.notesStats.last7Days.length - 1 && bar.count > 0
                          ? this.surfacePal().accent
                          : (bar.count > 0 ? weReadAccentSoftBg(this.pal()) : this.surfacePal().inkHairline),
                      )
                  }
                  .width('100%')
                  .height(48)
                  .alignItems(HorizontalAlign.Center)
                  .justifyContent(FlexAlign.End)

                  Text(idx === this.notesStats.last7Days.length - 1 ? '今日' : bar.label)
                    .fontSize(10)
                    .fontColor(this.surfacePal().inkSecondary)
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Center)
              }, (bar: DailyNoteBar) => `${bar.dateKey}_${bar.count}_${this.appIsDark}_${this.appThemeId}`)
            }
            .width('100%')
          }
          .width('100%')
        }
      }

      if (this.notesStats.topBooks.length > 0) {
        OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
          Column() {
            ForEach(this.notesStats.topBooks.slice(0, 5), (rank: BookNotesRank, idx: number) => {
              if (idx > 0) {
                Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(this.surfacePal().inkHairline)
              }
              Row({ space: 10 }) {
                Text(`${idx + 1}`)
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(idx < 3 ? this.surfacePal().accent : this.surfacePal().inkSecondary)
                  .width(20)
                Column({ space: 2 }) {
                  Text(rank.bookTitle)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.surfacePal().inkPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (rank.thoughtCount > 0) {
                    Text(`${rank.thoughtCount} 条想法`)
                      .fontSize(11)
                      .fontColor(this.surfacePal().inkSecondary)
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Text(`${rank.totalCount} 条`)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.surfacePal().accent)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .onClick(() => this.onOpenNotesForBook(rank.bookId))
            }, (rank: BookNotesRank) => `${rank.bookId}_${rank.totalCount}_${this.appIsDark}_${this.appThemeId}`)
          }
          .width('100%')
        }
      }
    }
    .width('100%')
  }
}

@Component
struct ReadingStatsBodyView {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop snapshot: ReadingStatsSnapshot;
  @Prop sessions: ReadingSessionRecord[] = [];
  @Prop notesStats: NotesStatsSnapshot = createEmptyNotesStatsSnapshot();
  @Prop bookProgressJson: string = '{}';
  onOpenBook: (bookId: string) => void = () => {};
  onOpenNotesManager: () => void = () => {};
  onOpenNotesForBook: (bookId: string) => void = () => {};

  @State selectedDayIndex: number = 6;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  aboutToAppear(): void {
    if (this.snapshot.last7Days.length > 0) {
      this.selectedDayIndex = this.snapshot.last7Days.length - 1;
    }
  }

  private getMaxDaySeconds(): number {
    let maxVal = 60;
    for (let i = 0; i < this.snapshot.last7Days.length; i++) {
      if (this.snapshot.last7Days[i].durationSec > maxVal) {
        maxVal = this.snapshot.last7Days[i].durationSec;
      }
    }
    return maxVal;
  }

  private getSelectedBar(): DailyReadingBar | null {
    if (this.snapshot.last7Days.length === 0) {
      return null;
    }
    const idx = Math.max(0, Math.min(this.selectedDayIndex, this.snapshot.last7Days.length - 1));
    return this.snapshot.last7Days[idx];
  }

  private lookupProgressPct(rank: BookReadingRank): number {
    try {
      const map = JSON.parse(this.bookProgressJson) as Record<string, number>;
      const raw = map[rank.bookKey] ?? map[rank.bookId] ?? 0;
      return Math.max(0, Math.min(100, Math.round(raw * 100)));
    } catch {
      return 0;
    }
  }

  build() {
    Column({ space: 14 }) {
      OmniGroupedCard({ isDark: this.appIsDark }) {
        Column({ space: 10 }) {
          Row({ space: 10 }) {
            Column() {
              OmniMetricCell({
                label: '今日阅读',
                value: formatReadingDuration(this.snapshot.todayDurationSec),
                highlight: this.snapshot.todayDurationSec > 0,
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)

            Column() {
              OmniMetricCell({
                label: '本周阅读',
                value: formatReadingDuration(this.snapshot.weekDurationSec),
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 10 }) {
            Column() {
              OmniMetricCell({
                label: '累计阅读',
                value: formatReadingDuration(this.snapshot.totalDurationSec),
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)

            Column() {
              OmniMetricCell({
                label: '连续天数',
                value: `${this.snapshot.streakDays} 天`,
                highlight: this.snapshot.streakDays > 0,
                isDark: this.appIsDark,
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
      }

      // 7-day rounded bar chart card
      OmniGroupedCard({ isDark: this.appIsDark }) {
        Column({ space: 10 }) {
          Row() {
            Text('近 7 日分布')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
            Blank()
            if (this.getSelectedBar() !== null) {
              Text(`${this.getSelectedBar()!.dateKey} · ${formatReadingDuration(this.getSelectedBar()!.durationSec)}`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().accent)
            }
          }
          .width('100%')

          Row({ space: 6 }) {
            ForEach(this.snapshot.last7Days, (bar: DailyReadingBar, idx: number) => {
              Column({ space: 6 }) {
                Column() {
                  Blank()
                  Row()
                    .width(14)
                    .height(
                      bar.durationSec <= 0
                        ? 6
                        : Math.max(10, Math.round((bar.durationSec / this.getMaxDaySeconds()) * 88)),
                    )
                    .borderRadius(7)
                    .backgroundColor(
                      idx === this.selectedDayIndex
                        ? this.surfacePal().accent
                        : (bar.durationSec > 0 ? weReadAccentSoftBg(this.pal()) : this.surfacePal().inkHairline),
                    )
                }
                .width('100%')
                .height(94)
                .alignItems(HorizontalAlign.Center)
                .justifyContent(FlexAlign.End)

                Text(idx === this.snapshot.last7Days.length - 1 ? '今日' : bar.label)
                  .fontSize(10)
                  .fontWeight(idx === this.selectedDayIndex ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(idx === this.selectedDayIndex ? this.surfacePal().accent : this.surfacePal().inkSecondary)
                  .maxLines(1)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                this.selectedDayIndex = idx;
              })
            }, (bar: DailyReadingBar, idx: number) => `${bar.dateKey}_${bar.durationSec}_${idx === this.selectedDayIndex}_${this.appIsDark}_${this.appThemeId}`)
          }
          .width('100%')
          .padding({ top: 4 })
        }
        .width('100%')
      }

      // Reading calendar heatmap card (12-week overview & monthly switcher)
      ReadingHeatmapCard({
        sessions: this.sessions,
        onOpenBook: (bookId: string) => {
          this.onOpenBook(bookId);
        },
      })

      // Book reading duration leaderboard
      Column({ space: 8 }) {
        OmniSectionHeader({
          title: '书籍阅读排行',
          isDark: this.appIsDark,
        })

        if (this.snapshot.bookRankings.length === 0) {
          OmniEmptyStateCard({
            title: '暂无阅读记录',
            subtitle: '开始阅读书籍后，这里会自动统计每本书的累计时长与进度',
            isDark: this.appIsDark,
          })
        } else {
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
            Column() {
              ForEach(this.snapshot.bookRankings.slice(0, 8), (rank: BookReadingRank, idx: number) => {
                if (idx > 0) {
                  Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(this.surfacePal().inkHairline)
                }
                Row({ space: 10 }) {
                  Text(`${idx + 1}`)
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(idx < 3 ? this.surfacePal().accent : this.surfacePal().inkSecondary)
                    .width(20)

                  Column({ space: 2 }) {
                    Text(rank.bookTitle)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.surfacePal().inkPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`进度 ${this.lookupProgressPct(rank)}%`)
                      .fontSize(11)
                      .fontColor(this.surfacePal().inkSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text(formatReadingDuration(rank.totalDurationSec))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.surfacePal().inkPrimary)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                .onClick(() => {
                  this.onOpenBook(rank.bookId);
                })
              }, (rank: BookReadingRank) => `${rank.bookKey}_${rank.totalDurationSec}_${this.appIsDark}_${this.appThemeId}`)
            }
            .width('100%')
          }
        }
      }
      .width('100%')

      NotesStatsSectionView({
        notesStats: this.notesStats,
        onOpenNotesManager: () => this.onOpenNotesManager(),
        onOpenNotesForBook: (bookId: string) => this.onOpenNotesForBook(bookId),
      })
    }
    .width('100%')
  }
}

@Component
export struct ReadingStatsSheet {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;

  @Prop snapshot: ReadingStatsSnapshot;
  @Prop sessions: ReadingSessionRecord[] = [];
  @Prop notesStats: NotesStatsSnapshot = createEmptyNotesStatsSnapshot();
  @Prop bookProgressJson: string = '{}';
  onOpenBook: (bookId: string) => void = () => {};
  onOpenNotesManager: () => void = () => {};
  onOpenNotesForBook: (bookId: string) => void = () => {};
  onExportAllNotes: () => void = () => {};
  onDismiss: () => void = () => {};

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  build() {
    Column() {
      Blank()
        .width('100%')
        .layoutWeight(1)
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        WeReadSheetDragHandle({ isDark: this.appIsDark })

        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text('阅读时长统计')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('闲置或切后台自动暂停计时')
              .fontSize(12)
              .fontColor(this.surfacePal().inkSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('关闭')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.surfacePal().accent)
            .padding({ left: 8, right: 4, top: 4, bottom: 4 })
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4, bottom: 12 })

        Divider()
          .strokeWidth(WEREAD_TOKENS.hairlineBorderWidth)
          .color(this.surfacePal().inkHairline)

        Scroll() {
          Column() {
            ReadingStatsBodyView({
              snapshot: this.snapshot,
              sessions: this.sessions,
              notesStats: this.notesStats,
              bookProgressJson: this.bookProgressJson,
              onOpenBook: (bookId: string) => this.onOpenBook(bookId),
              onOpenNotesManager: () => {
                this.onDismiss();
                this.onOpenNotesManager();
              },
              onOpenNotesForBook: (bookId: string) => {
                this.onDismiss();
                this.onOpenNotesForBook(bookId);
              },
            })
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 14, bottom: this.bottomSafeAreaVp + 24 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
      }
      .width('100%')
      .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP, maxHeight: '86%' })
      .margin({ top: this.topSafeAreaVp + 12 })
      .backgroundColor(this.surfacePal().paperCanvas)
      .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet, bottomLeft: 0, bottomRight: 0 })
      .clip(true)
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.onDismiss();
    })
  }
}

@Component
export struct ReadingStatsTabView {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;

  @Prop topSafeAreaVp: number = 0;
  @Prop snapshot: ReadingStatsSnapshot;
  @Prop sessions: ReadingSessionRecord[] = [];
  @Prop notesStats: NotesStatsSnapshot = createEmptyNotesStatsSnapshot();
  @Prop bookProgressJson: string = '{}';
  onOpenBook: (bookId: string) => void = () => {};
  onOpenNotesManager: () => void = () => {};
  onOpenNotesForBook: (bookId: string) => void = () => {};
  onExportAllNotes: () => void = () => {};

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  build() {
    Column() {
      Scroll() {
        Column() {
          Column({ space: 14 }) {
            Column({ space: 2 }) {
              Text('统计')
                .fontSize(26)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.surfacePal().inkPrimary)
              Text('闲置或切后台自动暂停计时')
                .fontSize(12)
                .fontColor(this.surfacePal().inkSecondary)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ top: 4 })

            ReadingStatsBodyView({
              snapshot: this.snapshot,
              sessions: this.sessions,
              notesStats: this.notesStats,
              bookProgressJson: this.bookProgressJson,
              onOpenBook: (bookId: string) => this.onOpenBook(bookId),
              onOpenNotesManager: () => this.onOpenNotesManager(),
              onOpenNotesForBook: (bookId: string) => this.onOpenNotesForBook(bookId),
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
          .padding({
            left: 16,
            right: 16,
            top: Math.max(12, this.topSafeAreaVp + 8),
            bottom: this.bottomSafeAreaVp + 24,
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.surfacePal().paperCanvas)
  }
}
