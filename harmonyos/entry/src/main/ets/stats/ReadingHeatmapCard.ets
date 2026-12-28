import {
  DayBookReadingItem,
  ReadingHeatmapCell,
  ReadingHeatmapSummary,
  ReadingSessionRecord,
  buildMonthlyReadingHeatmap,
  buildReadingHeatmap,
  epochMsToLocalDateKey,
  listBooksForDate,
} from 'core_model';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { formatReadingDuration } from './ReadingStatsFormatters';

const HEATMAP_BLUE_SCALE_LIGHT: string[] = ['#EBEDF0', '#C6E2FF', '#79BBFF', '#339AF0', '#1B88EE'];
const HEATMAP_BLUE_SCALE_DARK: string[] = ['#2A2D34', '#1B3A5C', '#235A94', '#2C7CD0', '#3B9EFF'];
const WEEKDAY_HEADERS: string[] = ['一', '二', '三', '四', '五', '六', '日'];

function heatmapScale(isDark: boolean): string[] {
  return isDark ? HEATMAP_BLUE_SCALE_DARK : HEATMAP_BLUE_SCALE_LIGHT;
}

function heatmapColorForLevel(level: number, isDark: boolean): string {
  const scale = heatmapScale(isDark);
  const idx = Math.max(0, Math.min(scale.length - 1, Math.floor(level)));
  return scale[idx];
}

function firstDayWeekdayOffsetMonday(year: number, month1To12: number): number {
  const dow = new Date(Date.UTC(year, month1To12 - 1, 1)).getUTCDay();
  // Sunday=0 -> 6, Monday=1 -> 0 .. Saturday=6 -> 5
  return dow === 0 ? 6 : dow - 1;
}

interface MonthGridCell {
  key: string;
  cell: ReadingHeatmapCell | null;
}

/**
 * WeRead-style reading calendar heatmap card embedded in `ReadingStatsSheet`.
 * Supports rolling 12-week overview and monthly calendar (`<` / `>`) with interactive day tap.
 */
@Component
export struct ReadingHeatmapCard {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @Prop @Watch('recompute') sessions: ReadingSessionRecord[] = [];
  onOpenBook: (bookId: string) => void = () => {};

  private pal(): WeReadPalette {
    return getWeReadPalette(this.appIsDark);
  }

  @State private monthlyMode: boolean = false;
  @State private viewYear: number = 2026;
  @State private viewMonth: number = 1;
  @State private todayDateKey: string = '';
  @State private selectedDateKey: string = '';
  @State private activeSummary: ReadingHeatmapSummary = {
    totalActiveDays: 0,
    longestStreakDays: 0,
    currentStreakDays: 0,
    totalDurationSec: 0,
    cells: [],
  };
  @State private weekColumns: ReadingHeatmapCell[][] = [];
  @State private monthRows: MonthGridCell[][] = [];
  @State private selectedDayDurationSec: number = 0;
  @State private selectedDayBooks: DayBookReadingItem[] = [];

  aboutToAppear(): void {
    const today = epochMsToLocalDateKey(Date.now());
    this.todayDateKey = today;
    const parts = today.split('-');
    if (parts.length === 3) {
      const y = Number.parseInt(parts[0], 10);
      const m = Number.parseInt(parts[1], 10);
      if (!Number.isNaN(y) && !Number.isNaN(m)) {
        this.viewYear = y;
        this.viewMonth = m;
      }
    }
    this.recompute();
  }

  private recompute(): void {
    const today = this.todayDateKey.length > 0 ? this.todayDateKey : epochMsToLocalDateKey(Date.now());
    const summary = this.monthlyMode
      ? buildMonthlyReadingHeatmap(this.sessions, this.viewYear, this.viewMonth)
      : buildReadingHeatmap(this.sessions, today, 84);
    this.activeSummary = summary;

    // Build 12-week columns (7 cells per column)
    const cols: ReadingHeatmapCell[][] = [];
    for (let i = 0; i < summary.cells.length; i += 7) {
      cols.push(summary.cells.slice(i, i + 7));
    }
    this.weekColumns = cols;

    // Build monthly 7-column rows
    const leading = firstDayWeekdayOffsetMonday(this.viewYear, this.viewMonth);
    const flat: MonthGridCell[] = [];
    for (let i = 0; i < leading; i++) {
      flat.push({ key: `blank_${this.viewYear}_${this.viewMonth}_${i}`, cell: null });
    }
    for (let i = 0; i < summary.cells.length; i++) {
      const c = summary.cells[i];
      flat.push({ key: `${c.dateKey}_${c.level}`, cell: c });
    }
    while (flat.length % 7 !== 0) {
      flat.push({ key: `tail_${this.viewYear}_${this.viewMonth}_${flat.length}`, cell: null });
    }
    const rows: MonthGridCell[][] = [];
    for (let i = 0; i < flat.length; i += 7) {
      rows.push(flat.slice(i, i + 7));
    }
    this.monthRows = rows;

    // Preserve selection if present in current cells; else pick latest active day or last day
    let nextSelected = '';
    for (let i = 0; i < summary.cells.length; i++) {
      if (summary.cells[i].dateKey === this.selectedDateKey) {
        nextSelected = this.selectedDateKey;
        break;
      }
    }
    if (nextSelected.length === 0) {
      for (let i = summary.cells.length - 1; i >= 0; i--) {
        if (summary.cells[i].durationSec > 0) {
          nextSelected = summary.cells[i].dateKey;
          break;
        }
      }
    }
    if (nextSelected.length === 0 && summary.cells.length > 0) {
      nextSelected = summary.cells[summary.cells.length - 1].dateKey;
    }
    this.selectDate(nextSelected);
  }

  private selectDate(dateKey: string): void {
    this.selectedDateKey = dateKey;
    let dur = 0;
    for (let i = 0; i < this.activeSummary.cells.length; i++) {
      if (this.activeSummary.cells[i].dateKey === dateKey) {
        dur = this.activeSummary.cells[i].durationSec;
        break;
      }
    }
    this.selectedDayDurationSec = dur;
    this.selectedDayBooks = listBooksForDate(this.sessions, dateKey);
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('阅读日历热力图')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal().primaryText)

        Blank()

        Row({ space: 2 }) {
          Text('近 12 周')
            .fontSize(11)
            .fontWeight(!this.monthlyMode ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(!this.monthlyMode ? '#FFFFFF' : this.pal().secondaryText)
            .backgroundColor(!this.monthlyMode ? this.pal().accent : Color.Transparent)
            .borderRadius(WEREAD_TOKENS.radiusPill)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .onClick(() => {
              if (this.monthlyMode) {
                this.monthlyMode = false;
                this.recompute();
              }
            })

          Text('按月')
            .fontSize(11)
            .fontWeight(this.monthlyMode ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.monthlyMode ? '#FFFFFF' : this.pal().secondaryText)
            .backgroundColor(this.monthlyMode ? this.pal().accent : Color.Transparent)
            .borderRadius(WEREAD_TOKENS.radiusPill)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .onClick(() => {
              if (!this.monthlyMode) {
                this.monthlyMode = true;
                this.recompute();
              }
            })
        }
        .padding(2)
        .backgroundColor(this.pal().surface)
        .borderRadius(WEREAD_TOKENS.radiusPill)
        .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
      }
      .width('100%')

      Row() {
        Text(`活跃 ${this.activeSummary.totalActiveDays} 天 · 最长连续 ${this.activeSummary.longestStreakDays} 天`)
          .fontSize(11)
          .fontColor(this.pal().secondaryText)
        Blank()
        Row({ space: 3 }) {
          Text('少').fontSize(10).fontColor(this.pal().secondaryText)
          ForEach(heatmapScale(this.appIsDark), (hex: string) => {
            Row()
              .width(9)
              .height(9)
              .borderRadius(2)
              .backgroundColor(hex)
          }, (hex: string) => `${hex}_${this.appIsDark}`)
          Text('多').fontSize(10).fontColor(this.pal().secondaryText)
        }
      }
      .width('100%')

      if (!this.monthlyMode) {
        Scroll() {
          Row({ space: 4 }) {
            ForEach(this.weekColumns, (col: ReadingHeatmapCell[], colIdx: number) => {
              Column({ space: 4 }) {
                ForEach(col, (cell: ReadingHeatmapCell) => {
                  Row()
                    .width(16)
                    .height(16)
                    .borderRadius(4)
                    .backgroundColor(heatmapColorForLevel(cell.level, this.appIsDark))
                    .border({
                      width: cell.dateKey === this.selectedDateKey ? 1.5 : 0,
                      color: cell.dateKey === this.selectedDateKey ? this.pal().primaryText : Color.Transparent,
                    })
                    .onClick(() => {
                      this.selectDate(cell.dateKey);
                    })
                }, (cell: ReadingHeatmapCell) => `${cell.dateKey}_${cell.level}_${cell.dateKey === this.selectedDateKey}_${this.appIsDark}`)
              }
            }, (_col: ReadingHeatmapCell[], colIdx: number) => `wk_${colIdx}_${this.selectedDateKey}_${this.appIsDark}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      } else {
        Row() {
          WeReadTonalPillButton({
            label: '上月',
            leadingIcon: 'chevronLeft',
            active: true,
            isDark: this.appIsDark,
            onTap: () => {
              if (this.viewMonth === 1) {
                this.viewYear -= 1;
                this.viewMonth = 12;
              } else {
                this.viewMonth -= 1;
              }
              this.recompute();
            },
          })

          Blank()

          Text(`${this.viewYear}年${this.viewMonth}月`)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().primaryText)

          Blank()

          WeReadTonalPillButton({
            label: '下月',
            trailingIcon: 'chevronRight',
            active: true,
            isDark: this.appIsDark,
            onTap: () => {
              if (this.viewMonth === 12) {
                this.viewYear += 1;
                this.viewMonth = 1;
              } else {
                this.viewMonth += 1;
              }
              this.recompute();
            },
          })
        }
        .width('100%')

        Row() {
          ForEach(WEEKDAY_HEADERS, (wd: string) => {
            Text(wd)
              .fontSize(10)
              .fontColor(this.pal().secondaryText)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
          }, (wd: string) => wd)
        }
        .width('100%')

        Column({ space: 5 }) {
          ForEach(this.monthRows, (rowCells: MonthGridCell[], rIdx: number) => {
            Row({ space: 5 }) {
              ForEach(rowCells, (item: MonthGridCell) => {
                if (item.cell === null) {
                  Row()
                    .layoutWeight(1)
                    .height(28)
                } else {
                  Row() {
                    Text(`${Number.parseInt(item.cell.dateKey.slice(-2), 10)}`)
                      .fontSize(11)
                      .fontWeight(item.cell.dateKey === this.selectedDateKey ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(item.cell.level >= 3 ? '#FFFFFF' : this.pal().primaryText)
                  }
                  .layoutWeight(1)
                  .height(28)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(6)
                  .backgroundColor(heatmapColorForLevel(item.cell.level, this.appIsDark))
                  .border({
                    width: item.cell.dateKey === this.selectedDateKey ? 1.5 : 0,
                    color: item.cell.dateKey === this.selectedDateKey ? this.pal().primaryText : Color.Transparent,
                  })
                  .onClick(() => {
                    if (item.cell !== null) {
                      this.selectDate(item.cell.dateKey);
                    }
                  })
                }
              }, (item: MonthGridCell) => `${item.key}_${item.cell !== null && item.cell.dateKey === this.selectedDateKey}_${this.appIsDark}`)
            }
            .width('100%')
          }, (_row: MonthGridCell[], rIdx: number) => `mr_${this.viewYear}_${this.viewMonth}_${rIdx}_${this.selectedDateKey}_${this.appIsDark}`)
        }
        .width('100%')
      }

      Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

      Row() {
        Text(this.selectedDateKey)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().primaryText)
        Blank()
        Text(formatReadingDuration(this.selectedDayDurationSec))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.selectedDayDurationSec > 0 ? this.pal().accent : this.pal().secondaryText)
      }
      .width('100%')

      if (this.selectedDayBooks.length === 0) {
        Text('当日暂无阅读记录')
          .fontSize(11)
          .fontColor(this.pal().secondaryText)
          .width('100%')
      } else {
        Column({ space: 4 }) {
          ForEach(this.selectedDayBooks.slice(0, 4), (item: DayBookReadingItem) => {
            Row({ space: 8 }) {
              Text(item.bookTitle)
                .fontSize(12)
                .fontColor(this.pal().primaryText)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(formatReadingDuration(item.durationSec))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().accent)
                .maxLines(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(this.pal().surface)
            .borderRadius(WEREAD_TOKENS.radiusCover)
            .onClick(() => {
              this.onOpenBook(item.bookId);
            })
          }, (item: DayBookReadingItem) => `${this.selectedDateKey}_${item.bookId}_${item.durationSec}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.pal().controlBg)
    .borderRadius(WEREAD_TOKENS.radiusCard)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
  }
}
