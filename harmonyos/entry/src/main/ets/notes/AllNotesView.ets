import {
  AnnotationColor,
  Book,
  DailyReviewCandidate,
  HighlightNoteRecord,
  NoteTagSummary,
  NotesBookWorkspaceGroup,
  NotesKindFilter,
  NotesSortOrder,
  collectAvailableNoteTags,
  filterAndGroupNotesForWorkspace,
  formatBookNotesExportMarkdown,
  highlightStyleLabel,
  normalizeAnnotationColor,
  normalizeHighlightStyle,
  normalizeHighlightTags,
  pickDailyReviewCandidates,
} from 'core_model';
import { NoteQuoteCardSheet } from './NoteQuoteCardSheet';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import { OmniEmptyStateCard, OmniFilterPill } from '../common/OmniPrimitives';
import { OMNI_READABLE_MAX_WIDTH_VP, OmniLayoutSpec, resolveOmniLayoutSpec } from '../common/OmniGridSystem';
import { WeReadLineIcon } from '../common/WeReadIcons';
import { BasicDataSource } from '../common/BasicDataSource';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPillSearchBar,
  WeReadTonalPillButton,
  weReadAccentSoftBg,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { TOP_SAFE_AREA_VP_KEY, resolveTopSafeAreaPaddingVp } from '../common/WindowSystemBarHelper';

interface ColorFilterOption {
  key: string;
  label: string;
  dotColor: string;
}

interface KindFilterOption {
  key: NotesKindFilter;
  label: string;
}

interface FlatNoteEntry {
  note: HighlightNoteRecord;
  bookTitle: string;
  bookAuthor: string;
}

const COLOR_FILTER_OPTIONS: ColorFilterOption[] = [
  { key: 'yellow', label: '鹅黄', dotColor: '#F3B73F' },
  { key: 'blue', label: '海蓝', dotColor: '#4F93E8' },
  { key: 'green', label: '青绿', dotColor: '#4CAF7D' },
  { key: 'pink', label: '樱粉', dotColor: '#E66D8E' },
  { key: 'purple', label: '紫罗兰', dotColor: '#9C7CF4' },
];

const KIND_FILTER_OPTIONS: KindFilterOption[] = [
  { key: 'all', label: '全部' },
  { key: 'thoughts', label: '想法' },
  { key: 'highlights', label: '仅划线' },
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
  if (color === 'purple') {
    return '#9C7CF4';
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

function formatNoteDateShort(epochMs: number): string {
  if (epochMs <= 0) {
    return '';
  }
  const d = new Date(epochMs);
  const yyyy = `${d.getFullYear()}`;
  const mm = `${d.getMonth() + 1}`.padStart(2, '0');
  const dd = `${d.getDate()}`.padStart(2, '0');
  return `${yyyy}-${mm}-${dd}`;
}

function sortOrderLabel(order: NotesSortOrder): string {
  if (order === 'chapter') {
    return '章节顺序';
  }
  if (order === 'book_count') {
    return '笔记最多';
  }
  return '最近更新';
}

@Component
export struct AllNotesView {
  @Prop @Watch('rebuildCachedGroups') notes: HighlightNoteRecord[] = [];
  @Prop @Watch('rebuildCachedGroups') books: Book[] = [];
  @Prop initialBookId: string = '';
  @Prop showTopBackButton: boolean = true;
  @Prop applyTopSafeArea: boolean = true;

  onBack: () => void = () => {};
  onExportMarkdown: () => void = () => {};
  onJumpToNote: (note: HighlightNoteRecord) => void = () => {};
  onUpdateNote: (id: string, noteText: string, color: AnnotationColor) => void = () => {};
  onDeleteNote: (id: string) => void = () => {};
  onCopyText: (label: string, text: string) => void = () => {};
  onExportBookMarkdown: (bookTitle: string, markdown: string) => void = () => {};
  onDeleteAllNotesForBook: (bookId: string, noteIds: string[]) => void = (bookId: string, noteIds: string[]) => {
    for (let i = 0; i < noteIds.length; i++) {
      this.onDeleteNote(noteIds[i]);
    }
  };

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;

  @State @Watch('rebuildCachedGroups') keyword: string = '';
  @State @Watch('rebuildCachedGroups') selectedColor: string = 'all';
  @State @Watch('rebuildCachedGroups') selectedTag: string = '';
  @State @Watch('rebuildCachedGroups') kindFilter: NotesKindFilter = 'all';
  @State @Watch('rebuildCachedGroups') sortOrder: NotesSortOrder = 'recent';
  @State private viewMode: 'by_book' | 'all_items' = 'by_book';
  @State private selectedBookId: string = '';
  @State private containerWidthVp: number = 0;
  @State availableTags: NoteTagSummary[] = [];
  @State dailyReviewList: DailyReviewCandidate[] = [];
  @State reviewIndex: number = 0;
  @State quoteCardTarget: FlatNoteEntry | null = null;
  @State cachedGroups: NotesBookWorkspaceGroup[] = [];
  @State cachedFlatEntries: FlatNoteEntry[] = [];
  @State cachedTotalAllNotes: number = 0;
  @State cachedTotalAllThoughts: number = 0;
  @State cachedAllBooksCount: number = 0;
  @State cachedTotalFilteredCount: number = 0;
  @State editingNote: HighlightNoteRecord | null = null;
  @State editNoteText: string = '';
  @State editNoteColor: AnnotationColor = 'yellow';
  @State pendingDeleteNote: HighlightNoteRecord | null = null;
  @State pendingClearBook: NotesBookWorkspaceGroup | null = null;
  @State private expandedNoteIds: string[] = [];

  private readonly groupsDataSource: BasicDataSource<NotesBookWorkspaceGroup> = new BasicDataSource<NotesBookWorkspaceGroup>();

  aboutToAppear(): void {
    if (this.initialBookId.length > 0) {
      this.selectedBookId = this.initialBookId;
      this.viewMode = 'by_book';
    }
    this.rebuildCachedGroups();
  }

  private layoutSpec(): OmniLayoutSpec {
    return resolveOmniLayoutSpec(this.containerWidthVp > 0 ? this.containerWidthVp : 390);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(resolveOmniSurfacePalette(this.appIsDark, this.appThemeId));
  }

  private openQuoteCardForNote(note: HighlightNoteRecord, fallbackBookTitle: string): void {
    let title = fallbackBookTitle.trim();
    let author = '';
    for (let i = 0; i < this.books.length; i++) {
      if (this.books[i].bookId === note.bookId) {
        if (title.length === 0) {
          title = this.books[i].title;
        }
        author = this.books[i].author;
        break;
      }
    }
    if (title.length === 0) {
      title = this.getActiveDetailGroup()?.bookTitle ?? '未命名书籍';
    }
    this.quoteCardTarget = { note, bookTitle: title, bookAuthor: author };
  }

  private getCurrentReviewCandidate(): DailyReviewCandidate | null {
    const len = this.dailyReviewList.length;
    if (len === 0) { return null; }
    const idx = ((this.reviewIndex % len) + len) % len;
    return this.dailyReviewList[idx];
  }

  private rebuildCachedGroups(): void {
    this.availableTags = collectAvailableNoteTags(this.notes);
    this.dailyReviewList = pickDailyReviewCandidates(this.notes, this.books);
    const allGroups = filterAndGroupNotesForWorkspace(this.notes, this.books, 'all', 'all', 'recent', '', '');
    let totalAll = 0;
    let thoughtsAll = 0;
    for (let i = 0; i < allGroups.length; i++) {
      totalAll += allGroups[i].totalCount;
      thoughtsAll += allGroups[i].thoughtCount;
    }
    this.cachedTotalAllNotes = totalAll;
    this.cachedTotalAllThoughts = thoughtsAll;
    this.cachedAllBooksCount = allGroups.length;

    const groups = filterAndGroupNotesForWorkspace(
      this.notes,
      this.books,
      this.selectedColor,
      this.kindFilter,
      this.sortOrder,
      this.keyword,
      '',
      this.selectedTag,
    );
    this.cachedGroups = groups;
    let filteredTotal = 0;
    const flat: FlatNoteEntry[] = [];
    for (let i = 0; i < groups.length; i++) {
      const g = groups[i];
      filteredTotal += g.totalCount;
      for (let j = 0; j < g.notes.length; j++) {
        flat.push({ note: g.notes[j], bookTitle: g.bookTitle, bookAuthor: g.bookAuthor });
      }
    }
    if (this.sortOrder === 'chapter') {
      flat.sort((a: FlatNoteEntry, b: FlatNoteEntry): number => {
        const cmp = a.bookTitle.localeCompare(b.bookTitle);
        if (cmp !== 0) {
          return cmp;
        }
        if (a.note.chapterIndex !== b.note.chapterIndex) {
          return a.note.chapterIndex - b.note.chapterIndex;
        }
        return a.note.startCharOffset - b.note.startCharOffset;
      });
    } else {
      flat.sort((a: FlatNoteEntry, b: FlatNoteEntry): number => {
        if (a.note.updatedAt !== b.note.updatedAt) {
          return b.note.updatedAt - a.note.updatedAt;
        }
        return a.bookTitle.localeCompare(b.bookTitle);
      });
    }
    this.cachedTotalFilteredCount = filteredTotal;
    this.cachedFlatEntries = flat;
    this.groupsDataSource.reload(groups);

    if (this.selectedBookId.length > 0 && !groups.some((g: NotesBookWorkspaceGroup) => g.bookId === this.selectedBookId)) {
      this.selectedBookId = '';
    }
  }

  private getActiveDetailGroup(): NotesBookWorkspaceGroup | null {
    if (this.cachedGroups.length === 0) {
      return null;
    }
    if (this.selectedBookId.length > 0) {
      const found = this.cachedGroups.find((g: NotesBookWorkspaceGroup) => g.bookId === this.selectedBookId);
      if (found !== undefined) {
        return found;
      }
    }
    return this.layoutSpec().breakpoint === 'lg' ? this.cachedGroups[0] : null;
  }

  private buildBookMarkdown(group: NotesBookWorkspaceGroup): string {
    return formatBookNotesExportMarkdown(group.bookTitle, group.bookAuthor, group.notes);
  }

  private copySingleNote(note: HighlightNoteRecord, bookTitle: string): void {
    const ch = note.chapterTitle.length > 0 ? ` · ${note.chapterTitle}` : '';
    const thought = note.noteText.trim().length > 0 ? `\n想法：${note.noteText.trim()}` : '';
    this.onCopyText('读书笔记', `「${note.quoteText.trim()}」${thought}\n—— 《${bookTitle}》${ch}`);
  }

  private isNoteExpanded(id: string): boolean {
    return this.expandedNoteIds.indexOf(id) >= 0;
  }

  private toggleNoteExpanded(id: string): void {
    const idx = this.expandedNoteIds.indexOf(id);
    if (idx >= 0) {
      this.expandedNoteIds = this.expandedNoteIds.filter((x: string) => x !== id);
    } else {
      this.expandedNoteIds = [...this.expandedNoteIds, id];
    }
  }

  private cycleSortOrder(): void {
    if (this.sortOrder === 'recent') {
      this.sortOrder = 'chapter';
    } else if (this.sortOrder === 'chapter') {
      this.sortOrder = 'book_count';
    } else {
      this.sortOrder = 'recent';
    }
  }

  private buildGroupKey(group: NotesBookWorkspaceGroup): string {
    return `${group.bookId}_${group.totalCount}_${group.thoughtCount}_${group.latestUpdatedAt}`;
  }

  @Builder
  private FilterChip(label: string, dotColor: string, selected: boolean, onTap: () => void) {
    OmniFilterPill({
      label: label,
      selected: selected,
      leadingDotColor: dotColor,
      isDark: this.appIsDark,
      onTap: onTap,
    })
  }

  @Builder
  private ActionPill(label: string, textColor: string, onTap: () => void) {
    Text(label)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(textColor)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(WEREAD_TOKENS.radiusPill)
      .backgroundColor(this.pal().controlBg)
      .border({ width: 0.5, color: weReadSubtleBorder(this.pal()) })
      .onClick(onTap)
  }

  @Builder
  private MiniColorBar(group: NotesBookWorkspaceGroup) {
    if (group.totalCount > 0) {
      Row({ space: 1 }) {
        if (group.yellowCount > 0) {
          Column().height(4).layoutWeight(group.yellowCount).backgroundColor('#F3B73F')
        }
        if (group.blueCount > 0) {
          Column().height(4).layoutWeight(group.blueCount).backgroundColor('#4F93E8')
        }
        if (group.greenCount > 0) {
          Column().height(4).layoutWeight(group.greenCount).backgroundColor('#4CAF7D')
        }
        if (group.pinkCount > 0) {
          Column().height(4).layoutWeight(group.pinkCount).backgroundColor('#E66D8E')
        }
        if ((group.purpleCount ?? 0) > 0) {
          Column().height(4).layoutWeight(group.purpleCount ?? 0).backgroundColor('#9C7CF4')
        }
      }
      .width('100%')
      .height(4)
      .borderRadius(2)
      .clip(true)
      .backgroundColor(this.pal().controlBg)
    }
  }

  @Builder
  private DailyReviewBanner(cand: DailyReviewCandidate) {
    Column() {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('每日回顾')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().accent)
          Text(`${(((this.reviewIndex % this.dailyReviewList.length) + this.dailyReviewList.length) % this.dailyReviewList.length) + 1}/${this.dailyReviewList.length}`)
            .fontSize(11)
            .fontColor(this.pal().secondaryText)
          Blank()
          if (this.dailyReviewList.length > 1) {
            Text('换一条')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().accent)
              .padding({ left: 10, right: 10, top: 3, bottom: 3 })
              .borderRadius(WEREAD_TOKENS.radiusPill)
              .backgroundColor(weReadAccentSoftBg(this.pal()))
              .onClick(() => {
                this.reviewIndex += 1;
              })
          }
        }
        .width('100%')

        Row({ space: 10 }) {
          Column()
            .width(3)
            .height(44)
            .borderRadius(2)
            .backgroundColor(resolveHighlightBarColor(cand.note.color))
          Column({ space: 4 }) {
            Text(cand.note.quoteText)
              .fontSize(13)
              .lineHeight(20)
              .fontColor(this.pal().primaryText)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (cand.note.noteText.trim().length > 0) {
              Text(`想法：${cand.note.noteText.trim()}`)
                .fontSize(12)
                .fontColor(this.pal().secondaryText)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Row({ space: 12 }) {
          Text(`《${cand.bookTitle}》`)
            .fontSize(11)
            .fontColor(this.pal().secondaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('金句卡')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().accent)
            .onClick(() => {
              this.quoteCardTarget = { note: cand.note, bookTitle: cand.bookTitle, bookAuthor: cand.bookAuthor };
            })
          Text('跳转原文')
            .fontSize(12)
            .fontColor(this.pal().accent)
            .onClick(() => this.onJumpToNote(cand.note))
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
      .padding(14)
      .borderRadius(WEREAD_TOKENS.radiusCard)
      .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: this.pal().accent })
      .backgroundColor(this.pal().surface)
      .onClick(() => this.onJumpToNote(cand.note))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 4 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private NoteItemCard(note: HighlightNoteRecord, bookBadgeTitle: string) {
    Column({ space: 8 }) {
      if (bookBadgeTitle.length > 0) {
        Text(`《${bookBadgeTitle}》`)
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal().accent)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      Row({ space: 10 }) {
        Column()
          .width(3)
          .height(52)
          .borderRadius(2)
          .backgroundColor(resolveHighlightBarColor(note.color))

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(note.chapterTitle.length > 0 ? note.chapterTitle : `第 ${note.chapterIndex + 1} 章`)
              .fontSize(11)
              .fontColor(this.pal().secondaryText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (normalizeHighlightStyle(note.style) !== 'marker') {
              Text(highlightStyleLabel(note.style))
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(resolveHighlightBarColor(note.color))
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.pal().controlBg)
            }
            Text(formatNoteTimeLabel(note.updatedAt))
              .fontSize(11)
              .fontColor(this.pal().secondaryText)
          }
          .width('100%')

          Text(note.quoteText)
            .fontSize(13)
            .lineHeight(20)
            .fontColor(this.pal().primaryText)
            .maxLines(this.isNoteExpanded(note.id) ? 200 : 4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (note.quoteText.length > 120) {
            Text(this.isNoteExpanded(note.id) ? '收起' : '展开全文')
              .fontSize(11)
              .fontColor(this.pal().accent)
              .onClick(() => this.toggleNoteExpanded(note.id))
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (note.noteText.trim().length > 0) {
        Column({ space: 2 }) {
          Text('想法')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().accent)
          Text(note.noteText)
            .fontSize(13)
            .lineHeight(19)
            .fontColor(this.pal().primaryText)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(8)
        .backgroundColor(this.pal().controlBg)
      }

      if (normalizeHighlightTags(note.tags).length > 0) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(normalizeHighlightTags(note.tags), (t: string) => {
              Text(`#${t}`)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().accent)
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(WEREAD_TOKENS.radiusPill)
                .backgroundColor(weReadAccentSoftBg(this.pal()))
            }, (t: string) => t)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      Row({ space: 14 }) {
        Text('跳转原文')
          .fontSize(12)
          .fontColor(this.pal().accent)
          .onClick(() => this.onJumpToNote(note))
        Text('金句卡')
          .fontSize(12)
          .fontColor(this.pal().accent)
          .onClick(() => this.openQuoteCardForNote(note, bookBadgeTitle))
        Text('复制')
          .fontSize(12)
          .fontColor(this.pal().secondaryText)
          .onClick(() => this.copySingleNote(note, bookBadgeTitle.length > 0 ? bookBadgeTitle : (this.getActiveDetailGroup()?.bookTitle ?? '')))
        Text('编辑')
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
          .onClick(() => {
            this.pendingDeleteNote = note;
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .padding(14)
    .borderRadius(WEREAD_TOKENS.radiusCard)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
    .backgroundColor(this.pal().surface)
    .onClick(() => this.onJumpToNote(note))
  }

  @Builder
  private BookSummaryCard(group: NotesBookWorkspaceGroup) {
    Column({ space: 8 }) {
      Row({ space: 12 }) {
        Column() {
          Text(group.bookTitle.length > 0 ? group.bookTitle.substring(0, 1) : '书')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().accent)
        }
        .width(40)
        .height(52)
        .borderRadius(6)
        .backgroundColor(weReadAccentSoftBg(this.pal()))
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Column({ space: 3 }) {
          Text(group.bookTitle)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().primaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${group.bookAuthor.length > 0 ? `${group.bookAuthor} · ` : ''}更新于 ${formatNoteDateShort(group.latestUpdatedAt)}`)
            .fontSize(11)
            .fontColor(this.pal().secondaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 8 }) {
            Text(`${group.totalCount} 条划线`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().accent)
            if (group.thoughtCount > 0) {
              Text(`${group.thoughtCount} 条想法`)
                .fontSize(12)
                .fontColor(this.pal().secondaryText)
            }
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        WeReadLineIcon({
          iconName: 'chevronRight',
          iconSize: 16,
          iconColor: this.pal().secondaryText,
        })
      }
      .width('100%')

      this.MiniColorBar(group)

      if (group.notes.length > 0) {
        Text(group.notes[0].noteText.trim().length > 0 ? `想法：${group.notes[0].noteText}` : group.notes[0].quoteText)
          .fontSize(12)
          .fontColor(this.pal().secondaryText)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(6)
          .backgroundColor(this.pal().controlBg)
      }

      Row({ space: 12 }) {
        Text('复制')
          .fontSize(12)
          .fontColor(this.pal().accent)
          .onClick(() => this.onCopyText(`${group.bookTitle} 笔记`, this.buildBookMarkdown(group)))
        Text('导出 MD')
          .fontSize(12)
          .fontColor(this.pal().accent)
          .onClick(() => this.onExportBookMarkdown(group.bookTitle, this.buildBookMarkdown(group)))
        Blank()
        Text('清空本书')
          .fontSize(12)
          .fontColor('#D9534F')
          .onClick(() => {
            this.pendingClearBook = group;
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .borderRadius(WEREAD_TOKENS.radiusCard)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
    .backgroundColor(this.pal().surface)
    .onClick(() => {
      this.selectedBookId = group.bookId;
    })
  }

  @Builder
  private BookDetailPanel(group: NotesBookWorkspaceGroup, showBackToBooks: boolean) {
    List({ space: OMNI_SPACING.stackTight }) {
      ListItem() {
        Column({ space: 10 }) {
          if (showBackToBooks) {
            Row({ space: 4 }) {
              WeReadLineIcon({
                iconName: 'back',
                iconSize: 15,
                iconColor: this.pal().accent,
              })
              Text('返回书籍列表')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().accent)
            }
            .onClick(() => {
              this.selectedBookId = '';
            })
          }

          Text(group.bookTitle)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().primaryText)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Text(
            `${group.bookAuthor.length > 0 ? `${group.bookAuthor} · ` : ''}${group.totalCount} 条笔记${group.thoughtCount > 0 ? `（${group.thoughtCount} 想法）` : ''}`,
          )
            .fontSize(12)
            .fontColor(this.pal().secondaryText)
            .width('100%')

          this.MiniColorBar(group)

          Row({ space: 8 }) {
            this.ActionPill('复制本书', this.pal().accent, () => {
              this.onCopyText(`${group.bookTitle} 笔记`, this.buildBookMarkdown(group));
            })
            this.ActionPill('导出 Markdown', this.pal().accent, () => {
              this.onExportBookMarkdown(group.bookTitle, this.buildBookMarkdown(group));
            })
            Blank()
            this.ActionPill('清空本书', '#D9534F', () => {
              this.pendingClearBook = group;
            })
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(14)
        .borderRadius(WEREAD_TOKENS.radiusCard)
        .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })
        .backgroundColor(this.pal().surface)
      }

      ForEach(group.notes, (note: HighlightNoteRecord) => {
        ListItem() {
          this.NoteItemCard(note, '')
        }
      }, (note: HighlightNoteRecord) => `${note.id}_${note.updatedAt}_${note.color}_${note.noteText.length}`)
    }
    .width('100%')
    .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
    .layoutWeight(1)
    .padding({
      left: OMNI_SPACING.insetDefault,
      right: OMNI_SPACING.insetDefault,
      top: OMNI_SPACING.insetDefault,
      bottom: OMNI_SPACING.insetSpacious,
    })
  }

  build() {
    Stack() {
      Column() {
        // Header + Filters
        Column() {
          Row({ space: 8 }) {
            if (this.showTopBackButton) {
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
            }

            Column({ space: 1 }) {
              Text('笔记')
                .fontSize(this.showTopBackButton ? 18 : 20)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal().primaryText)
              Text(`共 ${this.cachedTotalAllNotes} 条 · ${this.cachedTotalAllThoughts} 条想法 · ${this.cachedAllBooksCount} 本书`)
                .fontSize(11)
                .fontColor(this.pal().secondaryText)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            WeReadTonalPillButton({
              label: '导出全部',
              leadingIcon: 'exportMd',
              active: this.cachedTotalAllNotes > 0,
              isDark: this.appIsDark,
              onTap: () => this.onExportMarkdown(),
            })
          }
          .width('100%')
          .height(54)
          .padding({ left: this.showTopBackButton ? 8 : 16, right: 16 })

          Row({ space: 8 }) {
            Row({ space: 2 }) {
              Text('按书籍')
                .fontSize(12)
                .fontWeight(this.viewMode === 'by_book' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.viewMode === 'by_book' ? this.pal().accent : this.pal().secondaryText)
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .borderRadius(WEREAD_TOKENS.radiusPill)
                .backgroundColor(this.viewMode === 'by_book' ? this.pal().surface : Color.Transparent)
                .onClick(() => {
                  this.viewMode = 'by_book';
                })
              Text('全部条目')
                .fontSize(12)
                .fontWeight(this.viewMode === 'all_items' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.viewMode === 'all_items' ? this.pal().accent : this.pal().secondaryText)
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .borderRadius(WEREAD_TOKENS.radiusPill)
                .backgroundColor(this.viewMode === 'all_items' ? this.pal().surface : Color.Transparent)
                .onClick(() => {
                  this.viewMode = 'all_items';
                  this.selectedBookId = '';
                })
            }
            .padding(2)
            .borderRadius(WEREAD_TOKENS.radiusPill)
            .backgroundColor(this.pal().controlBg)
            .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: weReadSubtleBorder(this.pal()) })

            Blank()

            this.FilterChip(`排序：${sortOrderLabel(this.sortOrder)}`, '', this.sortOrder !== 'recent', () => {
              this.cycleSortOrder();
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 6 })

          Column() {
            WeReadPillSearchBar({
              query: this.keyword,
              placeholder: '搜索书名、作者、章节、原文或想法…',
              isDark: this.appIsDark,
              onQueryChange: (val: string) => {
                this.keyword = val;
              },
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 6 })

          Scroll() {
            Row({ space: 6 }) {
              ForEach(KIND_FILTER_OPTIONS, (kf: KindFilterOption) => {
                this.FilterChip(
                  kf.key === 'all' ? `全部 (${this.cachedTotalFilteredCount})` : kf.label,
                  '',
                  this.kindFilter === kf.key,
                  () => {
                    this.kindFilter = kf.key;
                  },
                )
              }, (kf: KindFilterOption) => kf.key)

              Column()
                .width(1)
                .height(16)
                .backgroundColor(this.pal().hairline)
                .margin({ left: 2, right: 2 })

              ForEach(COLOR_FILTER_OPTIONS, (opt: ColorFilterOption) => {
                this.FilterChip(
                  opt.label,
                  opt.dotColor,
                  this.selectedColor === opt.key,
                  () => {
                    this.selectedColor = this.selectedColor === opt.key ? 'all' : opt.key;
                  },
                )
              }, (opt: ColorFilterOption) => opt.key)
            }
            .padding({ left: 16, right: 16, bottom: 10 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          if (this.availableTags.length > 0) {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.availableTags, (item: NoteTagSummary) => {
                  this.FilterChip(
                    `#${item.tag} (${item.count})`,
                    '',
                    this.selectedTag === item.tag,
                    () => {
                      this.selectedTag = this.selectedTag === item.tag ? '' : item.tag;
                    },
                  )
                }, (item: NoteTagSummary) => `${item.tag}_${item.count}`)
              }
              .padding({ left: 16, right: 16, bottom: 10 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }

          Divider().color(this.pal().hairline).strokeWidth(0.5)
        }
        .width('100%')
        .padding({ top: this.applyTopSafeArea ? resolveTopSafeAreaPaddingVp(this.topSafeAreaVp) : 0 })
        .backgroundColor(this.pal().canvas)

        if (this.dailyReviewList.length > 0 && this.keyword.trim().length === 0 && this.selectedColor === 'all' && this.selectedTag.length === 0 && this.kindFilter === 'all' && this.getActiveDetailGroup() === null && this.getCurrentReviewCandidate() !== null) {
          this.DailyReviewBanner(this.getCurrentReviewCandidate()!)
        }

        if (this.cachedGroups.length === 0) {
          Column() {
            OmniEmptyStateCard({
              title: this.keyword.trim().length > 0 || this.selectedColor !== 'all' || this.selectedTag.length > 0 || this.kindFilter !== 'all'
                ? '没有匹配的划线或想法'
                : '暂无笔记',
              subtitle: this.keyword.trim().length > 0 || this.selectedColor !== 'all' || this.selectedTag.length > 0 || this.kindFilter !== 'all'
                ? '试试清除关键词或切换筛选条件'
                : '在阅读器中选中文本即可添加划线与想法',
              iconName: 'highlightNote',
              actionLabel: this.keyword.trim().length > 0 || this.selectedColor !== 'all' || this.selectedTag.length > 0 || this.kindFilter !== 'all'
                ? '清除筛选'
                : '',
              isDark: this.appIsDark,
              onAction: () => {
                this.keyword = '';
                this.selectedColor = 'all';
                this.selectedTag = '';
                this.kindFilter = 'all';
              },
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: 380 })
          .padding(24)
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.viewMode === 'all_items') {
          Column() {
            List({ space: OMNI_SPACING.stackTight }) {
              ForEach(this.cachedFlatEntries, (entry: FlatNoteEntry) => {
                ListItem() {
                  this.NoteItemCard(entry.note, entry.bookTitle)
                }
              }, (entry: FlatNoteEntry) => `${entry.note.id}_${entry.note.updatedAt}_${entry.note.color}_${entry.note.noteText.length}`)
            }
            .width('100%')
            .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
            .layoutWeight(1)
            .padding({
              left: OMNI_SPACING.insetDefault,
              right: OMNI_SPACING.insetDefault,
              top: OMNI_SPACING.insetDefault,
              bottom: OMNI_SPACING.insetSpacious,
            })
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
        } else if (this.layoutSpec().breakpoint === 'lg') {
          Row() {
            List({ space: OMNI_SPACING.space050 }) {
              ForEach(this.cachedGroups, (grp: NotesBookWorkspaceGroup) => {
                ListItem() {
                  Row({ space: OMNI_SPACING.inlineDefault }) {
                    Column({ space: 2 }) {
                      Text(grp.bookTitle)
                        .fontSize(14)
                        .fontWeight(this.getActiveDetailGroup()?.bookId === grp.bookId ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(this.getActiveDetailGroup()?.bookId === grp.bookId ? this.pal().accent : this.pal().primaryText)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(`${grp.totalCount} 条${grp.thoughtCount > 0 ? ` · ${grp.thoughtCount} 想法` : ''}`)
                        .fontSize(11)
                        .fontColor(this.pal().secondaryText)
                        .maxLines(1)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .padding({ left: OMNI_SPACING.insetCompact, right: OMNI_SPACING.insetCompact, top: OMNI_SPACING.stackTight, bottom: OMNI_SPACING.stackTight })
                  .borderRadius(OMNI_SHAPES.radiusControl)
                  .backgroundColor(this.getActiveDetailGroup()?.bookId === grp.bookId ? weReadAccentSoftBg(this.pal()) : Color.Transparent)
                  .onClick(() => {
                    this.selectedBookId = grp.bookId;
                  })
                }
              }, (grp: NotesBookWorkspaceGroup) => `${this.buildGroupKey(grp)}_${this.getActiveDetailGroup()?.bookId === grp.bookId}`)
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
              if (this.getActiveDetailGroup() !== null) {
                this.BookDetailPanel(this.getActiveDetailGroup()!, false)
              }
            }
            .layoutWeight(this.layoutSpec().listDetailRightCols)
            .height('100%')
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
        } else if (this.getActiveDetailGroup() !== null) {
          Column() {
            this.BookDetailPanel(this.getActiveDetailGroup()!, true)
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
        } else {
          Column() {
            List({ space: OMNI_SPACING.stackTight }) {
              LazyForEach(this.groupsDataSource, (group: NotesBookWorkspaceGroup) => {
                ListItem() {
                  this.BookSummaryCard(group)
                }
              }, (group: NotesBookWorkspaceGroup) => this.buildGroupKey(group))
            }
            .cachedCount(8)
            .width('100%')
            .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
            .layoutWeight(1)
            .padding({
              left: OMNI_SPACING.insetDefault,
              right: OMNI_SPACING.insetDefault,
              top: OMNI_SPACING.insetDefault,
              bottom: OMNI_SPACING.insetSpacious,
            })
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

      // Edit Note Dialog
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
              ForEach(['yellow', 'blue', 'green', 'pink', 'purple'], (c: string) => {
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
              .height(104)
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
          .constraintSize({ maxWidth: 420 })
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

      // Single Note Delete Confirm Dialog
      if (this.pendingDeleteNote !== null) {
        Column() {
          Column({ space: 12 }) {
            Text('删除此条笔记？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)
            Text(this.pendingDeleteNote.quoteText)
              .fontSize(13)
              .fontColor(this.pal().secondaryText)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Row({ space: 12 }) {
              Button('取消')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
                .backgroundColor(this.pal().controlBg)
                .layoutWeight(1)
                .onClick(() => {
                  this.pendingDeleteNote = null;
                })
              Button('删除')
                .fontSize(13)
                .fontColor(Color.White)
                .backgroundColor('#D9534F')
                .layoutWeight(1)
                .onClick(() => {
                  const target = this.pendingDeleteNote;
                  if (target !== null) {
                    this.onDeleteNote(target.id);
                  }
                  this.pendingDeleteNote = null;
                })
            }
            .width('100%')
          }
          .width('82%')
          .constraintSize({ maxWidth: 380 })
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

      // Clear Book Notes Confirm Dialog
      if (this.pendingClearBook !== null) {
        Column() {
          Column({ space: 12 }) {
            Text(`清空《${this.pendingClearBook.bookTitle}》的全部笔记？`)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)
            Text(`将删除当前筛选下的 ${this.pendingClearBook.totalCount} 条划线与想法（同步后将传播至其他设备）。`)
              .fontSize(13)
              .fontColor(this.pal().secondaryText)
            Row({ space: 12 }) {
              Button('取消')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
                .backgroundColor(this.pal().controlBg)
                .layoutWeight(1)
                .onClick(() => {
                  this.pendingClearBook = null;
                })
              Button('清空')
                .fontSize(13)
                .fontColor(Color.White)
                .backgroundColor('#D9534F')
                .layoutWeight(1)
                .onClick(() => {
                  const target = this.pendingClearBook;
                  if (target !== null) {
                    const ids: string[] = target.notes.map((n: HighlightNoteRecord) => n.id);
                    this.onDeleteAllNotesForBook(target.bookId, ids);
                    if (this.selectedBookId === target.bookId) {
                      this.selectedBookId = '';
                    }
                  }
                  this.pendingClearBook = null;
                })
            }
            .width('100%')
          }
          .width('82%')
          .constraintSize({ maxWidth: 380 })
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

      // Shareable Quote Card Sheet
      if (this.quoteCardTarget !== null) {
        NoteQuoteCardSheet({
          note: this.quoteCardTarget.note,
          bookTitle: this.quoteCardTarget.bookTitle,
          bookAuthor: this.quoteCardTarget.bookAuthor,
          onCopyShareText: (shareText: string) => {
            this.onCopyText('金句卡片文案', shareText);
          },
          onDismiss: () => {
            this.quoteCardTarget = null;
          },
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
