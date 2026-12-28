import {
  BookReadingRank,
  DailyReadingBar,
  ReadingSessionRecord,
  ReadingStatsSnapshot,
} from 'core_model';
import { WeReadLineIcon } from '../common/WeReadIcons';
import { OMNI_READABLE_MAX_WIDTH_VP } from '../common/OmniGridSystem';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadSheetDragHandle,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadAccentSoftBg,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { ReadingHeatmapCard } from './ReadingHeatmapCard';
import { formatReadingDuration } from './ReadingStatsFormatters';

export { formatReadingDuration } from './ReadingStatsFormatters';

@Component
export struct BookshelfReadingStatsStrip {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @Prop todayDurationSec: number = 0;

  private pal(): WeReadPalette {
    return getWeReadPalette(this.appIsDark);
  }
  @Prop streakDays: number = 0;
  onTapStrip: () => void = () => {};

  build() {
    Row() {
      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.todayDurationSec > 0 ? this.pal().accent : this.pal().secondaryText)

        Text(
          `今日已读 ${this.todayDurationSec <= 0 ? 0 : Math.max(1, Math.round(this.todayDurationSec / 60))} 分钟 · 连续 ${this.streakDays} 天`,
        )
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().primaryText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)

      Row({ space: 2 }) {
        Text('阅读统计')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().accent)
        WeReadLineIcon({
          iconName: 'chevronRight',
          iconSize: 14,
          iconColor: this.pal().accent,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(this.pal().surface)
    .borderRadius(WEREAD_TOKENS.radiusControl)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
    .onClick(() => {
      this.onTapStrip();
    })
  }
}

@Component
export struct ReadingStatsSheet {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;

  private pal(): WeReadPalette {
    return getWeReadPalette(this.appIsDark);
  }
  @Prop snapshot: ReadingStatsSnapshot;
  @Prop sessions: ReadingSessionRecord[] = [];
  @Prop bookProgressJson: string = '{}';
  onOpenBook: (bookId: string) => void = () => {};
  onExportAllNotes: () => void = () => {};
  onDismiss: () => void = () => {};

  @State selectedDayIndex: number = 6;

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

  @Builder
  KpiCard(title: string, value: string, highlight: boolean) {
    Column({ space: 4 }) {
      Text(title)
        .fontSize(11)
        .fontColor(this.pal().secondaryText)
      Text(value)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(highlight ? this.pal().accent : this.pal().primaryText)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(this.pal().controlBg)
    .borderRadius(WEREAD_TOKENS.radiusControl)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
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
              .fontColor(this.pal().primaryText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('闲置或切后台自动暂停计时')
              .fontSize(12)
              .fontColor(this.pal().secondaryText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('关闭')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().accent)
            .padding({ left: 8, right: 4, top: 4, bottom: 4 })
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4, bottom: 12 })

        Divider()
          .strokeWidth(WEREAD_TOKENS.hairlineBorderWidth)
          .color(weReadSubtleBorder(this.pal()))

        Scroll() {
          Column({ space: 14 }) {
            Row({ space: 10 }) {
              this.KpiCard('今日阅读', formatReadingDuration(this.snapshot.todayDurationSec), this.snapshot.todayDurationSec > 0)
              this.KpiCard('本周阅读', formatReadingDuration(this.snapshot.weekDurationSec), false)
            }
            .width('100%')

            Row({ space: 10 }) {
              this.KpiCard('累计阅读', formatReadingDuration(this.snapshot.totalDurationSec), false)
              this.KpiCard('连续天数', `${this.snapshot.streakDays} 天`, this.snapshot.streakDays > 0)
            }
            .width('100%')

            // 7-day rounded bar chart card
            Column({ space: 10 }) {
              Row() {
                Text('近 7 日分布')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal().primaryText)
                Blank()
                if (this.getSelectedBar() !== null) {
                  Text(`${this.getSelectedBar()!.dateKey} · ${formatReadingDuration(this.getSelectedBar()!.durationSec)}`)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal().accent)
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
                            ? this.pal().accent
                            : (bar.durationSec > 0 ? weReadAccentSoftBg(this.pal()) : this.pal().hairline),
                        )
                    }
                    .width('100%')
                    .height(94)
                    .alignItems(HorizontalAlign.Center)
                    .justifyContent(FlexAlign.End)

                    Text(idx === this.snapshot.last7Days.length - 1 ? '今日' : bar.label)
                      .fontSize(10)
                      .fontWeight(idx === this.selectedDayIndex ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(idx === this.selectedDayIndex ? this.pal().accent : this.pal().secondaryText)
                      .maxLines(1)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Center)
                  .onClick(() => {
                    this.selectedDayIndex = idx;
                  })
                }, (bar: DailyReadingBar) => `${bar.dateKey}_${bar.durationSec}`)
              }
              .width('100%')
              .padding({ top: 4 })
            }
            .width('100%')
            .padding(14)
            .backgroundColor(this.pal().controlBg)
            .borderRadius(WEREAD_TOKENS.radiusCard)
            .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })

            // Reading calendar heatmap card (12-week overview & monthly switcher)
            ReadingHeatmapCard({
              sessions: this.sessions,
              onOpenBook: (bookId: string) => {
                this.onOpenBook(bookId);
              },
            })

            // Book reading duration leaderboard
            Column({ space: 8 }) {
              Text('书籍阅读排行')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal().primaryText)
                .width('100%')

              if (this.snapshot.bookRankings.length === 0) {
                Text('暂无阅读记录')
                  .fontSize(13)
                  .fontColor(this.pal().secondaryText)
                  .padding({ top: 6, bottom: 6 })
              } else {
                Column() {
                  ForEach(this.snapshot.bookRankings.slice(0, 8), (rank: BookReadingRank, idx: number) => {
                    if (idx > 0) {
                      Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))
                    }
                    Row({ space: 10 }) {
                      Text(`${idx + 1}`)
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(idx < 3 ? this.pal().accent : this.pal().secondaryText)
                        .width(20)

                      Column({ space: 2 }) {
                        Text(rank.bookTitle)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal().primaryText)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(`进度 ${this.lookupProgressPct(rank)}%`)
                          .fontSize(11)
                          .fontColor(this.pal().secondaryText)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Text(formatReadingDuration(rank.totalDurationSec))
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal().primaryText)
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                    .onClick(() => {
                      this.onOpenBook(rank.bookId);
                    })
                  }, (rank: BookReadingRank) => `${rank.bookKey}_${rank.totalDurationSec}`)
                }
                .width('100%')
                .backgroundColor(this.pal().surface)
                .borderRadius(WEREAD_TOKENS.radiusCard)
                .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
              }
            }
            .width('100%')

            WeReadTonalPillButton({
              label: '导出全部笔记（Markdown）',
              leadingIcon: 'exportMd',
              active: true,
              fullWidth: true,
              isDark: this.appIsDark,
              onTap: () => {
                this.onExportAllNotes();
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
      .backgroundColor(this.pal().surface)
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
