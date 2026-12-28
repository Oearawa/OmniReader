import {
  AllNotesBookGroup,
  AnnotationColor,
  Book,
  HighlightNoteRecord,
  groupAndFilterAllNotes,
  normalizeAnnotationColor,
} from 'core_model';
import { OMNI_SHAPES, OMNI_SPACING } from '../common/OmniDesignTokens';
import { OMNI_READABLE_MAX_WIDTH_VP, OmniLayoutSpec, resolveOmniLayoutSpec } from '../common/OmniGridSystem';
import { WeReadLineIcon } from '../common/WeReadIcons';
import { BasicDataSource } from '../common/BasicDataSource';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPillSearchBar,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadAccentSoftBg,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { TOP_SAFE_AREA_VP_KEY, resolveTopSafeAreaPaddingVp } from '../common/WindowSystemBarHelper';

interface ColorFilterOption {
  key: string;
  label: string;
  dotColor: string;
}

const COLOR_FILTER_OPTIONS: ColorFilterOption[] = [
  { key: 'all', label: '全部', dotColor: '' },
  { key: 'yellow', label: '鹅黄', dotColor: '#F3B73F' },
  { key: 'blue', label: '海蓝', dotColor: '#4F93E8' },
  { key: 'green', label: '青绿', dotColor: '#4CAF7D' },
  { key: 'pink', label: '樱粉', dotColor: '#E66D8E' },
];

function resolveHighlightBarColor(color: AnnotationColor): string {
  if (color === 'blue') {
    return '#4F93E8';
  }
  if (color === 'green') {
    return '#4CAF7D';
  }
  if (color === 'pink') {
    return '#E66D8E';
  }
  return '#F3B73F';
}

function formatNoteTimeLabel(epochMs: number): string {
  if (epochMs <= 0) {
    return '';
  }
  const d = new Date(epochMs);
  const mm = `${d.getMonth() + 1}`.padStart(2, '0');
  const dd = `${d.getDate()}`.padStart(2, '0');
  const hh = `${d.getHours()}`.padStart(2, '0');
  const min = `${d.getMinutes()}`.padStart(2, '0');
  return `${mm}-${dd} ${hh}:${min}`;
}

@Component
export struct AllNotesView {
  @Prop @Watch('rebuildCachedGroups') notes: HighlightNoteRecord[] = [];
  @Prop @Watch('rebuildCachedGroups') books: Book[] = [];
  onBack: () => void = () => {};
  onExportMarkdown: () => void = () => {};
  onJumpToNote: (note: HighlightNoteRecord) => void = () => {};
  onUpdateNote: (id: string, noteText: string, color: AnnotationColor) => void = () => {};
  onDeleteNote: (id: string) => void = () => {};

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;

  @State @Watch('rebuildCachedGroups') keyword: string = '';
  @State @Watch('rebuildCachedGroups') selectedColor: string = 'all';
  @State private selectedBookId: string = '';
  @State private containerWidthVp: number = 0;
  @State cachedGroups: AllNotesBookGroup[] = [];
  @State cachedTotalNotesCount: number = 0;
  @State editingNote: HighlightNoteRecord | null = null;
  @State editNoteText: string = '';
  @State editNoteColor: AnnotationColor = 'yellow';
  private readonly groupsDataSource: BasicDataSource<AllNotesBookGroup> = new BasicDataSource<AllNotesBookGroup>();

  aboutToAppear(): void {
    this.rebuildCachedGroups();
  }

  private layoutSpec(): OmniLayoutSpec {
    return resolveOmniLayoutSpec(this.containerWidthVp > 0 ? this.containerWidthVp : 390);
  }

  private syncDisplayedGroups(groups: AllNotesBookGroup[]): void {
    if (this.selectedBookId.length === 0) {
      this.groupsDataSource.reload(groups);
      return;
    }
    const matched: AllNotesBookGroup[] = groups.filter((g: AllNotesBookGroup) => g.bookId === this.selectedBookId);
    if (matched.length === 0) {
      this.selectedBookId = '';
      this.groupsDataSource.reload(groups);
    } else {
      this.groupsDataSource.reload(matched);
    }
  }

  private selectBookFilter(bookId: string): void {
    this.selectedBookId = bookId;
    this.syncDisplayedGroups(this.cachedGroups);
  }

  private rebuildCachedGroups(): void {
    const groups = groupAndFilterAllNotes(this.notes, this.books, this.selectedColor, this.keyword);
    this.cachedGroups = groups;
    this.cachedTotalNotesCount = this.countNotesInGroups(groups);
    this.syncDisplayedGroups(groups);
  }

  private buildGroupKey(group: AllNotesBookGroup): string {
    let sig = `${group.bookId}_${group.notes.length}`;
    for (let i = 0; i < group.notes.length; i++) {
      const n = group.notes[i];
      sig += `|${n.id}:${n.updatedAt}:${n.color}:${n.noteText.length}`;
    }
    return sig;
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.appIsDark);
  }

  private getFilteredGroups(): AllNotesBookGroup[] {
    return groupAndFilterAllNotes(this.notes, this.books, this.selectedColor, this.keyword);
  }

  private countNotesInGroups(groups: AllNotesBookGroup[]): number {
    let total = 0;
    for (let i = 0; i < groups.length; i++) {
      total += groups[i].notes.length;
    }
    return total;
  }

  @Builder
  private NotesBookGroupCard(group: AllNotesBookGroup) {
    Column() {
      Row() {
        Column({ space: OMNI_SPACING.space025 }) {
          Text(group.bookTitle)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().primaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (group.bookAuthor.length > 0) {
            Text(group.bookAuthor)
              .fontSize(12)
              .fontColor(this.pal().secondaryText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(`${group.notes.length} 条`)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().accent)
      }
      .width('100%')
      .margin({ bottom: OMNI_SPACING.stackTight })

      ForEach(group.notes, (note: HighlightNoteRecord, idx: number) => {
        Column() {
          if (idx > 0) {
            Divider().color(this.pal().hairline).strokeWidth(0.5).margin({ top: OMNI_SPACING.stackTight, bottom: OMNI_SPACING.stackTight })
          }
          Row() {
            Column()
              .width(3)
              .height(54)
              .borderRadius(2)
              .backgroundColor(resolveHighlightBarColor(note.color))
              .margin({ right: OMNI_SPACING.inlineRelaxed })

            Column({ space: OMNI_SPACING.space050 }) {
              Row() {
                Text(note.chapterTitle.length > 0 ? note.chapterTitle : `第 ${note.chapterIndex + 1} 章`)
                  .fontSize(11)
                  .fontColor(this.pal().secondaryText)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(formatNoteTimeLabel(note.updatedAt))
                  .fontSize(11)
                  .fontColor(this.pal().secondaryText)
              }
              .width('100%')

              Text(note.quoteText)
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.pal().primaryText)
                .maxLines(4)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (note.noteText.length > 0) {
                Text(`想法：${note.noteText}`)
                  .fontSize(12)
                  .lineHeight(18)
                  .fontColor(this.pal().accent)
                  .width('100%')
                  .padding({ left: OMNI_SPACING.inlineDefault, right: OMNI_SPACING.inlineDefault, top: 6, bottom: 6 })
                  .borderRadius(OMNI_SHAPES.radiusXs)
                  .backgroundColor(this.pal().controlBg)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .onClick(() => this.onJumpToNote(note))

          Row({ space: OMNI_SPACING.insetDefault }) {
            Text('跳转原文')
              .fontSize(12)
              .fontColor(this.pal().accent)
              .onClick(() => this.onJumpToNote(note))
            Text('编辑/换色')
              .fontSize(12)
              .fontColor(this.pal().secondaryText)
              .onClick(() => {
                this.editingNote = note;
                this.editNoteText = note.noteText;
                this.editNoteColor = normalizeAnnotationColor(note.color);
              })
            Text('删除')
              .fontSize(12)
              .fontColor('#D9534F')
              .onClick(() => this.onDeleteNote(note.id))
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
          .margin({ top: 6 })
        }
        .width('100%')
      }, (note: HighlightNoteRecord) => note.id)
    }
    .width('100%')
    .padding(OMNI_SPACING.insetDefault)
    .borderRadius(WEREAD_TOKENS.radiusCard)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
    .backgroundColor(this.pal().surface)
  }

  build() {
    Stack() {
      Column() {
        Column() {
          Row() {
            Button() {
              WeReadLineIcon({
                iconName: 'back',
                iconSize: 20,
                iconColor: this.pal().primaryText,
              })
            }
            .backgroundColor(Color.Transparent)
            .width(40)
            .height(40)
            .onClick(() => this.onBack())

            Text('全部笔记')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)
              .layoutWeight(1)

            WeReadTonalPillButton({
              label: '导出 Markdown',
              leadingIcon: 'exportMd',
              active: true,
              isDark: this.appIsDark,
              onTap: () => this.onExportMarkdown(),
            })
          }
          .width('100%')
          .height(52)
          .padding({ left: 8, right: 12 })

          Column() {
            WeReadPillSearchBar({
              query: this.keyword,
              placeholder: '搜索书名、章节、原文或想法…',
              isDark: this.appIsDark,
              onQueryChange: (val: string) => {
                this.keyword = val;
              },
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })

          Scroll() {
            Row({ space: 8 }) {
              ForEach(COLOR_FILTER_OPTIONS, (opt: ColorFilterOption) => {
                Row({ space: 6 }) {
                  if (opt.dotColor.length > 0) {
                    Column()
                      .width(8)
                      .height(8)
                      .borderRadius(4)
                      .backgroundColor(opt.dotColor)
                  }
                  Text(opt.key === 'all' ? `${opt.label} (${this.cachedTotalNotesCount})` : opt.label)
                    .fontSize(12)
                    .fontWeight(this.selectedColor === opt.key ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.selectedColor === opt.key ? this.pal().accent : this.pal().primaryText)
                }
                .height(32)
                .padding({ left: 12, right: 12 })
                .borderRadius(WEREAD_TOKENS.radiusPill)
                .backgroundColor(this.selectedColor === opt.key ? weReadAccentSoftBg(this.pal()) : this.pal().controlBg)
                .border({
                  width: WEREAD_TOKENS.hairlineBorderWidth,
                  color: this.selectedColor === opt.key ? this.pal().accent : weReadSubtleBorder(this.pal()),
                })
                .onClick(() => {
                  this.selectedColor = opt.key;
                })
              }, (opt: ColorFilterOption) => opt.key)
            }
            .padding({ left: 16, right: 16, bottom: 10 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          Divider().color(this.pal().hairline).strokeWidth(0.5)
        }
        .width('100%')
        .padding({ top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp) })
        .backgroundColor(this.pal().canvas)

        if (this.cachedGroups.length === 0) {
          Column() {
            Text(this.keyword.trim().length > 0 || this.selectedColor !== 'all'
              ? '没有匹配的划线或笔记'
              : '暂无划线或笔记')
              .fontSize(14)
              .fontColor(this.pal().secondaryText)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.layoutSpec().breakpoint === 'lg') {
          Row() {
            List({ space: OMNI_SPACING.space050 }) {
              ListItem() {
                Row({ space: OMNI_SPACING.inlineDefault }) {
                  Column({ space: OMNI_SPACING.space025 }) {
                    Text('全部书籍')
                      .fontSize(14)
                      .fontWeight(this.selectedBookId.length === 0 ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.selectedBookId.length === 0 ? this.pal().accent : this.pal().primaryText)
                      .maxLines(1)
                    Text(`${this.cachedGroups.length} 本含笔记`)
                      .fontSize(11)
                      .fontColor(this.pal().secondaryText)
                      .maxLines(1)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(`${this.cachedTotalNotesCount}`)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.selectedBookId.length === 0 ? this.pal().accent : this.pal().secondaryText)
                }
                .width('100%')
                .padding({ left: OMNI_SPACING.insetCompact, right: OMNI_SPACING.insetCompact, top: OMNI_SPACING.stackTight, bottom: OMNI_SPACING.stackTight })
                .borderRadius(OMNI_SHAPES.radiusControl)
                .backgroundColor(this.selectedBookId.length === 0 ? weReadAccentSoftBg(this.pal()) : Color.Transparent)
                .onClick(() => this.selectBookFilter(''))
              }

              ForEach(this.cachedGroups, (grp: AllNotesBookGroup) => {
                ListItem() {
                  Row({ space: OMNI_SPACING.inlineDefault }) {
                    Column({ space: OMNI_SPACING.space025 }) {
                      Text(grp.bookTitle)
                        .fontSize(14)
                        .fontWeight(this.selectedBookId === grp.bookId ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(this.selectedBookId === grp.bookId ? this.pal().accent : this.pal().primaryText)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (grp.bookAuthor.length > 0) {
                        Text(grp.bookAuthor)
                          .fontSize(11)
                          .fontColor(this.pal().secondaryText)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Text(`${grp.notes.length}`)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.selectedBookId === grp.bookId ? this.pal().accent : this.pal().secondaryText)
                  }
                  .width('100%')
                  .padding({ left: OMNI_SPACING.insetCompact, right: OMNI_SPACING.insetCompact, top: OMNI_SPACING.stackTight, bottom: OMNI_SPACING.stackTight })
                  .borderRadius(OMNI_SHAPES.radiusControl)
                  .backgroundColor(this.selectedBookId === grp.bookId ? weReadAccentSoftBg(this.pal()) : Color.Transparent)
                  .onClick(() => this.selectBookFilter(grp.bookId))
                }
              }, (grp: AllNotesBookGroup) => `${grp.bookId}_${grp.notes.length}_${this.selectedBookId === grp.bookId}`)
            }
            .layoutWeight(this.layoutSpec().listDetailLeftCols)
            .height('100%')
            .padding(OMNI_SPACING.insetCompact)
            .backgroundColor(this.pal().surface)

            Divider()
              .vertical(true)
              .strokeWidth(OMNI_SHAPES.hairlineWidth)
              .color(this.pal().hairline)
              .height('100%')

            Column() {
              List({ space: OMNI_SPACING.stackCard }) {
                LazyForEach(this.groupsDataSource, (group: AllNotesBookGroup) => {
                  ListItem() {
                    this.NotesBookGroupCard(group)
                  }
                }, (group: AllNotesBookGroup) => this.buildGroupKey(group))
              }
              .cachedCount(6)
              .width('100%')
              .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
              .layoutWeight(1)
              .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: OMNI_SPACING.insetDefault, bottom: OMNI_SPACING.insetSpacious })
            }
            .layoutWeight(this.layoutSpec().listDetailRightCols)
            .height('100%')
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
        } else {
          Column() {
            List({ space: OMNI_SPACING.stackCard }) {
              LazyForEach(this.groupsDataSource, (group: AllNotesBookGroup) => {
                ListItem() {
                  this.NotesBookGroupCard(group)
                }
              }, (group: AllNotesBookGroup) => this.buildGroupKey(group))
            }
            .cachedCount(6)
            .width('100%')
            .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
            .layoutWeight(1)
            .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: OMNI_SPACING.insetDefault, bottom: OMNI_SPACING.insetSpacious })
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pal().canvas)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 0 && Math.abs(w - this.containerWidthVp) >= 2) {
          this.containerWidthVp = w;
        }
      })

      if (this.editingNote !== null) {
        Column() {
          Column({ space: 12 }) {
            Text('编辑笔记与划线颜色')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)

            Text(this.editingNote.quoteText)
              .fontSize(12)
              .fontColor(this.pal().secondaryText)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Row({ space: 12 }) {
              ForEach(['yellow', 'blue', 'green', 'pink'], (c: string) => {
                Column()
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .backgroundColor(resolveHighlightBarColor(normalizeAnnotationColor(c)))
                  .border({
                    width: this.editNoteColor === c ? 2.5 : 0,
                    color: this.editNoteColor === c ? this.pal().primaryText : Color.Transparent,
                  })
                  .onClick(() => {
                    this.editNoteColor = normalizeAnnotationColor(c);
                  })
              }, (c: string) => c)
            }

            TextArea({ text: this.editNoteText, placeholder: '输入想法笔记…' })
              .fontSize(13)
              .fontColor(this.pal().primaryText)
              .backgroundColor(this.pal().controlBg)
              .borderRadius(10)
              .height(92)
              .onChange((val: string) => {
                this.editNoteText = val;
              })

            Row({ space: 12 }) {
              Button('取消')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
                .backgroundColor(this.pal().controlBg)
                .layoutWeight(1)
                .onClick(() => {
                  this.editingNote = null;
                })
              Button('保存')
                .fontSize(13)
                .fontColor(Color.White)
                .backgroundColor(this.pal().accent)
                .layoutWeight(1)
                .onClick(() => {
                  const target = this.editingNote;
                  if (target !== null) {
                    this.onUpdateNote(target.id, this.editNoteText.trim(), this.editNoteColor);
                  }
                  this.editingNote = null;
                })
            }
            .width('100%')
          }
          .width('86%')
          .padding(18)
          .borderRadius(16)
          .backgroundColor(this.pal().surface)
        }
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.45)')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
  }
}
