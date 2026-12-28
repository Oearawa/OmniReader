import {
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  ReadingStatsSnapshot,
  STATUS_GROUP_FINISHED,
  STATUS_GROUP_READING,
  STATUS_GROUP_UNREAD,
  createDefaultBookshelfFilterState,
} from 'core_model';
import {
  BookshelfEmptyStateCard,
  BookshelfFilterStrip,
  BookshelfListRow,
  BookshelfMultiSelectBar,
  LocalBackupCard,
  SelectionCircleBadge,
} from '../common/BookshelfEnhancements';
import {
  APP_THEME_STORAGE_KEY,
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
} from '../common/OmniDesignTokens';
import { OmniLayoutSpec, resolveOmniLayoutSpec } from '../common/OmniGridSystem';
import {
  OmniGlassDialogCard,
  OmniPressable,
  OmniSlidingNumber,
  omniGlassCardFillHex,
  resolveOmniGlassSheetOptions,
} from '../common/OmniPrimitives';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import { BasicDataSource } from '../common/BasicDataSource';
import { OmniBookCover } from '../common/OmniBookCover';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPillSearchBar,
} from '../common/WeReadTheme';
import { HarmonyArkDataPersistenceStore } from '../persistence/HarmonyArkDataPersistenceStore';
import { BackupPreviewCounts } from '../persistence/LocalBackupManager';

export interface BookshelfOverflowMenuItemSpec {
  id: string;
  label: string;
  checked: boolean;
}

export function resolveRecentHeroBook(books: Book[]): Book | null {
  if (books.length === 0) {
    return null;
  }
  let best: Book | null = null;
  for (let i = 0; i < books.length; i++) {
    const candidate: Book = books[i];
    const isActive: boolean = candidate.lastReadAt > 0 || candidate.progressRatio > 0;
    if (!isActive) {
      continue;
    }
    if (
      best === null ||
      candidate.lastReadAt > best.lastReadAt ||
      (candidate.lastReadAt === best.lastReadAt && candidate.progressRatio > best.progressRatio)
    ) {
      best = candidate;
    }
  }
  return best !== null ? best : books[0];
}

function clampProgressPercent(ratio: number): number {
  if (!Number.isFinite(ratio) || ratio <= 0) {
    return 0;
  }
  return Math.min(100, Math.round(ratio * 100));
}

function accentSoftBg(isDark: boolean): string {
  return isDark ? '#2E2F80ED' : '#1A2F80ED';
}

export function buildBookshelfOverflowMenuItems(
  _sortMode: 'RECENT' | 'TITLE' = 'RECENT',
): BookshelfOverflowMenuItemSpec[] {
  return [
    { id: 'group_manage', label: '分组管理', checked: false },
    { id: 'batch_manage', label: '批量管理', checked: false },
    { id: 'all_notes', label: '全部笔记', checked: false },
  ];
}

@Component
struct BookshelfGridCard {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @StorageProp(OMNI_BOOK_MORPH_BOOK_ID_KEY) activeMorphBookId: string = '';
  @StorageProp(OMNI_BOOK_MORPH_ORIGIN_KEY) activeMorphOriginRaw: string = '';
  @StorageProp(OMNI_BOOK_MORPH_OPENED_ID_KEY) openedMorphBookId: string = '';
  @Prop book: Book;
  @Prop selectionMode: boolean = false;
  @Prop selected: boolean = false;
  @Prop unreadUpdateCount: number = 0;
  onTapCard: () => void = () => {};
  onOpenActionSheet: () => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private resolveGridMorphKey(): string {
    const allowed: boolean = shouldAttachBookMorphKey(
      this.book.bookId,
      this.activeMorphBookId,
      parseStoredBookMorphOrigin(this.activeMorphOriginRaw),
      'GRID',
      this.reduceMotion,
    );
    return allowed ? resolveBookMorphKey(this.book.bookId) : '';
  }

  private isMorphingToReader(): boolean {
    return !this.reduceMotion &&
      this.openedMorphBookId === this.book.bookId &&
      this.resolveGridMorphKey().length > 0;
  }

  build() {
    Column() {
      OmniPressable({
        onTap: () => {
          if (!this.selectionMode) {
            recordBookMorphLaunch(this.book.bookId, 'GRID');
          }
          this.onTapCard();
        },
      }) {
        Column({ space: 6 }) {
          Stack() {
            Stack({ alignContent: Alignment.TopEnd }) {
              OmniBookCover({
                bookId: this.book.bookId,
                title: this.book.title,
                author: this.book.author,
                format: this.book.format,
                coverUri: this.book.coverUri ?? '',
              })

                Row()
                  .width(2.5)
                  .height('100%')
                  .position({ x: 0, y: 0 })
                  .linearGradient({
                    angle: 90,
                    colors: [['#33000000', 0.0], ['#00000000', 1.0]],
                  })
                  .hitTestBehavior(HitTestMode.None)

                if (this.book.isPinned === true && !this.selectionMode) {
                  Row({ space: 2 }) {
                    WeReadLineIcon({
                      iconName: 'pin',
                      iconSize: 8,
                      iconColor: '#FFFFFF',
                      strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                    })
                    Text('置顶')
                      .fontSize(8.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Color.White)
                      .maxLines(1)
                  }
                  .backgroundColor('#B31A1918')
                  .borderRadius(OMNI_SHAPES.radiusPill)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .position({ x: 5, y: 5 })
                }

                if (this.selectionMode) {
                  Column() {
                    SelectionCircleBadge({ selected: this.selected })
                  }
                  .margin(6)
                }

                if (clampProgressPercent(this.book.progressRatio) > 0) {
                  Row() {
                    Row()
                      .width(`${clampProgressPercent(this.book.progressRatio)}%`)
                      .height(2.5)
                      .backgroundColor(this.surfPal().accent)
                  }
                  .width('100%')
                  .height(2.5)
                  .backgroundColor('#4D1A1918')
                  .position({ x: 0, bottom: 0 })
                  .hitTestBehavior(HitTestMode.None)
                }
            }
            .width('100%')
            .height('100%')
            .borderRadius(OMNI_SHAPES.radiusCover)
            .clip(true)
            .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfPal().inkHairline })
          }
          .id(`omni_morph_cover_${this.book.bookId}`)
          .opacity(this.isMorphingToReader() ? 0 : 1)
          .width('100%')
          .aspectRatio(0.75)

          Text(this.book.title)
            .fontSize(13)
            .lineHeight(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.surfPal().inkPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minHeight: 34 })
            .width('100%')

          Text(
            clampProgressPercent(this.book.progressRatio) > 0
              ? `读至 ${clampProgressPercent(this.book.progressRatio)}%`
              : (this.book.author.length > 0 ? this.book.author : '未读')
          )
            .fontSize(11)
            .lineHeight(15)
            .fontColor(this.surfPal().inkSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minHeight: 15 })
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
      }
    }
    .width('100%')
    .gesture(
      LongPressGesture({ repeat: false })
        .onAction(() => {
          if (!this.selectionMode) {
            this.onOpenActionSheet();
          }
        })
    )
  }
}

@Component
export struct BookshelfTabView {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @StorageProp(OMNI_BOOK_MORPH_BOOK_ID_KEY) activeMorphBookId: string = '';
  @Prop topSafeAreaVp: number = 0;
  @Prop @Watch('onBooksChanged') filteredBooks: Book[] = [];
  @Prop bookGroups: BookGroupRecord[] = [];
  @Prop bookshelfFilterState: BookshelfFilterState = createDefaultBookshelfFilterState();
  @Prop readingStatsSnapshot: ReadingStatsSnapshot;
  @Prop columnsTemplate: string = '1fr 1fr 1fr';
  @Prop @Watch('onUnreadUpdatesChanged') unreadUpdatesMap: Record<string, number> = {};
  @Prop @Watch('onRefreshingPropChanged') isRefreshingUpdates: boolean = false;
  @Prop transferAndOpdsEnabled: boolean = true;
  @Prop statsAndCustomStylingEnabled: boolean = true;
  @State private showAddBookMenu: boolean = false;
  @State localRefreshing: boolean = false;
  @State private refreshCardOpacity: number = 1.0;
  @State private refreshCardScale: number = 1.0;
  @State private containerWidthVp: number = 0;
  @Prop @Watch('rebuildOverflowMenuItems') sortMode: 'RECENT' | 'TITLE' = 'RECENT';
  @State cachedOverflowMenuItems: BookshelfOverflowMenuItemSpec[] = [];
  private readonly booksDataSource: BasicDataSource<Book> = new BasicDataSource<Book>();
  private refreshFallbackTimerId: number = -1;
  private refreshPulseTimerId: number = -1;
  @Link @Watch('onSelectionChanged') selectionMode: boolean;
  @Link @Watch('onSelectionChanged') selectedBookIds: string[];
  @Link showSearchBar: boolean;
  @Link bookshelfSearchQuery: string;
  @Link showBookshelfMoreMenu: boolean;

  getBookDurationSec: (bookId: string) => number = () => 0;
  onBookshelfWidthChanged: (widthVp: number) => void = () => {};
  onUpdateFilterState: (next: BookshelfFilterState) => void = () => {};
  onOpenGroupManager: () => void = () => {};
  onOpenReadingStats: () => void = () => {};
  onOpenBook: (book: Book) => void = () => {};
  onOpenActionSheet: (book: Book) => void = () => {};
  onImportLocalTxt: () => void = () => {};
  onChangeSortMode: (mode: 'RECENT' | 'TITLE') => void = () => {};
  onOpenBackupDialog: () => void = () => {};
  onOpenLanTransfer: () => void = () => {};
  onOpenOpdsCatalog: () => void = () => {};
  onOpenReplaceRules: () => void = () => {};
  onCheckOnlineUpdates: () => void = () => {};
  onOpenTrialHistory: () => void = () => {};
  onOpenAllNotes: () => void = () => {};
  onExportAllNotes: () => void = () => {};
  onOpenAssignGroupDialog: () => void = () => {};
  onOpenBatchDeleteConfirm: () => void = () => {};

  aboutToAppear(): void {
    this.localRefreshing = this.isRefreshingUpdates;
    this.rebuildOverflowMenuItems();
    this.syncBooksDataSource();
  }

  private syncBooksDataSource(): void {
    this.booksDataSource.setDataStable(
      this.filteredBooks,
      (book: Book): string => book.bookId,
      (book: Book): string => this.buildBookLazyKey(book),
    );
  }

  private onBooksChanged(): void {
    this.rebuildOverflowMenuItems();
    this.syncBooksDataSource();
  }

  private onUnreadUpdatesChanged(): void {
    this.syncBooksDataSource();
  }

  private onSelectionChanged(): void {
    this.syncBooksDataSource();
  }

  private buildBookLazyKey(book: Book): string {
    return `${book.bookId}_${book.coverUri ?? ''}_${book.isPinned === true ? 1 : 0}_${Math.round(book.progressRatio * 100)}_${this.getUnreadUpdateCount(book.bookId)}_${this.selectionMode ? 1 : 0}_${this.isBookSelected(book.bookId) ? 1 : 0}`;
  }

  /**
   * Key for ArkUI LazyForEach: includes book metadata fields (`isPinned`, `coverUri`,
   * `progressRatio`, `title`, `author`, unread badge) so pinning or editing immediately
   * updates the card UI, while intentionally excluding `selectionMode`/`isSelected` so
   * multi-select toggling never rebuilds cover nodes.
   */
  private buildBookCardIdentityKey(book: Book): string {
    return `${book.bookId}_${book.isPinned === true ? 1 : 0}_${book.coverUri ?? ''}_${Math.round(book.progressRatio * 100)}_${this.getUnreadUpdateCount(book.bookId)}_${book.title}_${book.author}`;
  }

  private triggerCardsRefreshPulse(): void {
    if (this.refreshPulseTimerId >= 0) {
      clearTimeout(this.refreshPulseTimerId);
      this.refreshPulseTimerId = -1;
    }
    if (this.reduceMotion) {
      this.refreshCardOpacity = 1.0;
      this.refreshCardScale = 1.0;
      return;
    }
    try {
      this.getUIContext().animateTo(
        { duration: 150, curve: Curve.EaseInOut },
        () => {
          this.refreshCardOpacity = 0.52;
          this.refreshCardScale = 0.985;
        },
      );
    } catch {
      this.refreshCardOpacity = 0.52;
      this.refreshCardScale = 0.985;
    }
    this.refreshPulseTimerId = setTimeout(() => {
      this.refreshPulseTimerId = -1;
      try {
        this.getUIContext().animateTo(
          { duration: 220, curve: Curve.EaseInOut },
          () => {
            this.refreshCardOpacity = 1.0;
            this.refreshCardScale = 1.0;
          },
        );
      } catch {
        this.refreshCardOpacity = 1.0;
        this.refreshCardScale = 1.0;
      }
    }, 160);
  }

  aboutToDisappear(): void {
    if (this.refreshFallbackTimerId >= 0) {
      clearTimeout(this.refreshFallbackTimerId);
      this.refreshFallbackTimerId = -1;
    }
    if (this.refreshPulseTimerId >= 0) {
      clearTimeout(this.refreshPulseTimerId);
      this.refreshPulseTimerId = -1;
    }
  }

  private rebuildOverflowMenuItems(): void {
    this.cachedOverflowMenuItems = buildBookshelfOverflowMenuItems(this.sortMode);
  }

  private onRefreshingPropChanged(): void {
    this.localRefreshing = this.isRefreshingUpdates;
  }

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private layoutSpec(): OmniLayoutSpec {
    return resolveOmniLayoutSpec(this.containerWidthVp > 0 ? this.containerWidthVp : 390);
  }

  private isFilteredOrSearching(): boolean {
    return (
      this.bookshelfSearchQuery.trim().length > 0 ||
      this.bookshelfFilterState.groupId !== null ||
      this.bookshelfFilterState.statusFilter !== 'all' ||
      this.bookshelfFilterState.formatFilter !== 'ALL'
    );
  }

  private getUnreadUpdateCount(bookId: string): number {
    return this.unreadUpdatesMap[bookId] ?? 0;
  }

  private isBookSelected(bookId: string): boolean {
    return this.selectedBookIds.indexOf(bookId) >= 0;
  }

  private toggleBookSelected(bookId: string): void {
    const idx = this.selectedBookIds.indexOf(bookId);
    if (idx >= 0) {
      const next = this.selectedBookIds.slice();
      next.splice(idx, 1);
      this.selectedBookIds = next;
    } else {
      const next = this.selectedBookIds.slice();
      next.push(bookId);
      this.selectedBookIds = next;
    }
  }

  @Builder
  private SheetActionRow(
    iconName: WeReadIconName,
    title: string,
    subtitle: string,
    onTap: () => void,
  ) {
    Row({ space: 12 }) {
      Row() {
        WeReadLineIcon({
          iconName: iconName,
          iconSize: 19,
          iconColor: this.surfPal().accent,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
      .width(38)
      .height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(accentSoftBg(this.appIsDark))
      .borderRadius(10)

      Column({ space: 2 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfPal().inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(subtitle)
          .fontSize(12)
          .fontColor(this.surfPal().inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      WeReadLineIcon({
        iconName: 'chevronRight',
        iconSize: 16,
        iconColor: this.surfPal().inkMuted,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .alignItems(VerticalAlign.Center)
    .onClick(onTap)
  }

  @Builder
  private AddBookSheetBuilder() {
    Column({ space: 14 }) {
      Text('添加书籍')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.surfPal().inkPrimary)
        .width('100%')

      Column() {
        this.SheetActionRow(
          'bookOpen',
          '导入本地书籍',
          '支持 EPUB、TXT、PDF、MOBI、AZW3、FB2',
          () => {
            this.showAddBookMenu = false;
            this.onImportLocalTxt();
          },
        )
        Divider()
          .strokeWidth(OMNI_SHAPES.hairlineWidth)
          .color(this.surfPal().inkHairline)
          .margin({ left: 64 })
        this.SheetActionRow(
          'wifiTransfer',
          'Wi-Fi 传书',
          '同一局域网内通过浏览器无线传书',
          () => {
            this.showAddBookMenu = false;
            this.onOpenLanTransfer();
          },
        )
        Divider()
          .strokeWidth(OMNI_SHAPES.hairlineWidth)
          .color(this.surfPal().inkHairline)
          .margin({ left: 64 })
        this.SheetActionRow(
          'opdsCatalog',
          'OPDS 书库',
          '连接 Calibre 或自建在线书库下载',
          () => {
            this.showAddBookMenu = false;
            this.onOpenOpdsCatalog();
          },
        )
      }
      .width('100%')
      .backgroundColor(omniGlassCardFillHex(this.appIsDark))
      .borderRadius(14)
      .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfPal().inkHairline })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
    .backgroundColor(Color.Transparent)
  }

  @Builder
  private MoreMenuSheetBuilder() {
    Column({ space: 14 }) {
      Text('书架管理')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.surfPal().inkPrimary)
        .width('100%')

      Column() {
        ForEach(
          this.cachedOverflowMenuItems,
          (item: BookshelfOverflowMenuItemSpec, idx: number) => {
            Column() {
              this.SheetActionRow(
                item.id === 'group_manage'
                  ? 'folder'
                  : (item.id === 'batch_manage' ? 'checkBox' : 'highlightNote'),
                item.label,
                item.id === 'group_manage'
                  ? '新建、重命名或整理书架自定义分组'
                  : (item.id === 'batch_manage'
                    ? '多选书籍以批量移入分组或移出书架'
                    : '汇总查看与导出全书架的划线与想法'),
                () => {
                  this.showBookshelfMoreMenu = false;
                  if (item.id === 'group_manage') {
                    this.onOpenGroupManager();
                  } else if (item.id === 'batch_manage') {
                    this.selectionMode = true;
                    this.selectedBookIds = [];
                  } else if (item.id === 'all_notes') {
                    this.onOpenAllNotes();
                  }
                },
              )
              if (idx < this.cachedOverflowMenuItems.length - 1) {
                Divider()
                  .strokeWidth(OMNI_SHAPES.hairlineWidth)
                  .color(this.surfPal().inkHairline)
                  .margin({ left: 64 })
              }
            }
          },
          (item: BookshelfOverflowMenuItemSpec) => item.id,
        )
      }
      .width('100%')
      .backgroundColor(omniGlassCardFillHex(this.appIsDark))
      .borderRadius(14)
      .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfPal().inkHairline })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
    .backgroundColor(Color.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        if (this.selectionMode) {
          Row({ space: OMNI_SPACING.inlineDefault }) {
            Row() {
              Text('已选 ')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.surfPal().inkPrimary)
              OmniSlidingNumber({
                valueText: `${this.selectedBookIds.length}`,
                textColor: this.surfPal().accent,
                fontSizeVp: 20,
                weight: FontWeight.Bold,
              })
              Text(' 本')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.surfPal().inkPrimary)
            }
            .alignItems(VerticalAlign.Center)

            Blank()

            Button(
              this.filteredBooks.length > 0 &&
                this.selectedBookIds.length >= this.filteredBooks.length
                ? '取消全选'
                : '全选',
            )
              .type(ButtonType.Normal)
              .fontSize(14)
              .fontColor(this.surfPal().accent)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                if (this.filteredBooks.length > 0 && this.selectedBookIds.length >= this.filteredBooks.length) {
                  this.selectedBookIds = [];
                } else {
                  this.selectedBookIds = this.filteredBooks.map((b: Book) => b.bookId);
                }
              })

            Button('完成')
              .type(ButtonType.Normal)
              .fontSize(14)
              .fontColor(this.surfPal().inkPrimary)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.selectionMode = false;
                this.selectedBookIds = [];
              })
          }
          .width('100%')
          .padding({
            left: this.layoutSpec().pageMarginVp,
            right: Math.max(OMNI_SPACING.insetCompact, this.layoutSpec().pageMarginVp - OMNI_SPACING.space050),
            top: this.topSafeAreaVp + OMNI_SPACING.space100,
            bottom: OMNI_SPACING.space050,
          })
        } else {
          Row({ space: 6 }) {
            Text('书架')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfPal().inkPrimary)

            Blank()

            Button({ type: ButtonType.Normal }) {
              WeReadLineIcon({
                iconName: this.showSearchBar ? 'close' : 'search',
                iconSize: 20,
                iconColor: this.showSearchBar ? this.surfPal().accent : this.surfPal().inkPrimary,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            }
              .id('bookshelf_search')
              .accessibilityText('搜索书架')
              .accessibilityDescription('搜索书架')
              .width(40)
              .height(40)
              .padding(0)
              .borderRadius(20)
              .backgroundColor(this.showSearchBar ? accentSoftBg(this.appIsDark) : Color.Transparent)
              .onClick(() => {
                this.showSearchBar = !this.showSearchBar;
                if (!this.showSearchBar) {
                  this.bookshelfSearchQuery = '';
                }
              })

            Button({ type: ButtonType.Normal }) {
              WeReadLineIcon({
                iconName: 'plus',
                iconSize: 21,
                iconColor: this.surfPal().inkPrimary,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            }
              .id('bookshelf_import')
              .accessibilityText('添加书籍')
              .accessibilityDescription('添加书籍')
              .width(40)
              .height(40)
              .padding(0)
              .borderRadius(20)
              .backgroundColor(Color.Transparent)
              .bindSheet($$this.showAddBookMenu, this.AddBookSheetBuilder(), resolveOmniGlassSheetOptions(this.appIsDark))
              .onClick(() => {
                if (this.transferAndOpdsEnabled) {
                  this.showBookshelfMoreMenu = false;
                  this.showAddBookMenu = true;
                } else {
                  this.onImportLocalTxt();
                }
              })

            Button({ type: ButtonType.Normal }) {
              WeReadLineIcon({
                iconName: 'more',
                iconSize: 20,
                iconColor: this.surfPal().inkPrimary,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            }
              .id('bookshelf_more')
              .accessibilityText('书架管理')
              .accessibilityDescription('书架管理')
              .width(40)
              .height(40)
              .padding(0)
              .borderRadius(20)
              .backgroundColor(Color.Transparent)
              .bindSheet($$this.showBookshelfMoreMenu, this.MoreMenuSheetBuilder(), resolveOmniGlassSheetOptions(this.appIsDark))
              .onClick(() => {
                this.showAddBookMenu = false;
                this.showBookshelfMoreMenu = true;
              })
          }
          .width('100%')
          .padding({
            left: this.layoutSpec().pageMarginVp,
            right: Math.max(OMNI_SPACING.insetCompact, this.layoutSpec().pageMarginVp - OMNI_SPACING.space050),
            top: this.topSafeAreaVp + OMNI_SPACING.space100,
            bottom: OMNI_SPACING.space050,
          })
        }

        if (this.showSearchBar) {
          Column() {
            WeReadPillSearchBar({
              query: this.bookshelfSearchQuery,
              placeholder: '搜索书名或作者',
              isDark: this.appIsDark,
              onQueryChange: (val: string) => {
                this.bookshelfSearchQuery = val;
              },
            })
          }
          .width('100%')
          .padding({
            left: this.layoutSpec().pageMarginVp,
            right: this.layoutSpec().pageMarginVp,
            bottom: OMNI_SPACING.stackTight,
          })
          .transition(
            this.reduceMotion
              ? TransitionEffect.IDENTITY
              : TransitionEffect.OPACITY
                .combine(TransitionEffect.scale({
                  x: 0.92,
                  y: 0.92,
                  centerX: '100%',
                  centerY: '50%',
                }))
                .animation({ duration: OMNI_MOTION.sheetExitMs, curve: Curve.FastOutSlowIn }),
          )
        }

        if (!this.selectionMode) {
          BookshelfFilterStrip({
            filterState: this.bookshelfFilterState,
            groups: this.bookGroups,
            horizontalPaddingVp: this.layoutSpec().pageMarginVp,
            onUpdateFilter: (next: BookshelfFilterState) => {
              this.onUpdateFilterState(next);
            },
            onOpenGroupManager: () => {
              this.onOpenGroupManager();
            },
          })
        }

        Refresh({ refreshing: $$this.localRefreshing }) {
          if (this.filteredBooks.length === 0) {
            Column() {
              BookshelfEmptyStateCard({
                isFiltered: this.isFilteredOrSearching(),
                onImport: () => {
                  this.onImportLocalTxt();
                },
                onResetFilter: () => {
                  this.bookshelfSearchQuery = '';
                  this.showSearchBar = false;
                  this.onUpdateFilterState({
                    statusFilter: 'all',
                    formatFilter: 'ALL',
                    groupId: null,
                    sortBy: this.bookshelfFilterState.sortBy,
                    viewMode: this.bookshelfFilterState.viewMode,
                  });
                },
              })
            }
            .width('100%')
            .height('100%')
            .padding({
              left: this.layoutSpec().pageMarginVp,
              right: this.layoutSpec().pageMarginVp,
              top: 12,
              bottom: 24,
            })
            .justifyContent(FlexAlign.Start)
          } else if (this.bookshelfFilterState.viewMode === 'list') {
            List({ space: OMNI_SPACING.stackTight }) {
              LazyForEach(this.booksDataSource, (book: Book) => {
                ListItem() {
                  BookshelfListRow({
                    book,
                    durationSec: this.statsAndCustomStylingEnabled ? this.getBookDurationSec(book.bookId) : 0,
                    unreadUpdateCount: 0,
                    selectionMode: this.selectionMode,
                    selected: this.isBookSelected(book.bookId),
                    onTapRow: () => {
                      if (this.selectionMode) {
                        this.toggleBookSelected(book.bookId);
                      } else {
                        this.onOpenBook(book);
                      }
                    },
                    onOpenMenu: () => {
                      if (!this.selectionMode) {
                        this.onOpenActionSheet(book);
                      }
                    },
                  })
                }
              }, (book: Book) => this.buildBookCardIdentityKey(book))
            }
            .cachedCount(6)
            .padding({
              left: this.layoutSpec().pageMarginVp,
              right: this.layoutSpec().pageMarginVp,
              top: OMNI_SPACING.space050,
              bottom: OMNI_SPACING.stackSection,
            })
            .width('100%')
            .height('100%')
            .opacity(this.refreshCardOpacity)
            .scale({ x: this.refreshCardScale, y: this.refreshCardScale })
          } else {
            Grid() {
              LazyForEach(this.booksDataSource, (book: Book) => {
                GridItem() {
                  BookshelfGridCard({
                    book: book,
                    selectionMode: this.selectionMode,
                    selected: this.isBookSelected(book.bookId),
                    unreadUpdateCount: this.getUnreadUpdateCount(book.bookId),
                    onTapCard: () => {
                      if (this.selectionMode) {
                        this.toggleBookSelected(book.bookId);
                      } else {
                        this.onOpenBook(book);
                      }
                    },
                    onOpenActionSheet: () => {
                      this.onOpenActionSheet(book);
                    },
                  })
                }
                .zIndex(this.activeMorphBookId === book.bookId ? 10 : 0)
              }, (book: Book) => this.buildBookCardIdentityKey(book))
            }
            .cachedCount(6)
            .columnsTemplate(this.columnsTemplate)
            .columnsGap(this.layoutSpec().gutterVp)
            .rowsGap(OMNI_SPACING.space200)
            .padding({
              left: this.layoutSpec().pageMarginVp,
              right: this.layoutSpec().pageMarginVp,
              top: OMNI_SPACING.space050,
              bottom: OMNI_SPACING.stackSection,
            })
            .width('100%')
            .height('100%')
            .opacity(this.refreshCardOpacity)
            .scale({ x: this.refreshCardScale, y: this.refreshCardScale })
          }
        }
        .onRefreshing(() => {
          this.triggerCardsRefreshPulse();
          if (this.refreshFallbackTimerId >= 0) {
            clearTimeout(this.refreshFallbackTimerId);
            this.refreshFallbackTimerId = -1;
          }
          this.refreshFallbackTimerId = setTimeout(() => {
            this.refreshFallbackTimerId = -1;
            this.localRefreshing = false;
          }, 260);
          return;
          this.onCheckOnlineUpdates();
          if (this.refreshFallbackTimerId >= 0) {
            clearTimeout(this.refreshFallbackTimerId);
            this.refreshFallbackTimerId = -1;
          }
          this.refreshFallbackTimerId = setTimeout(() => {
            this.refreshFallbackTimerId = -1;
            if (!this.isRefreshingUpdates && this.localRefreshing) {
              this.localRefreshing = false;
            }
          }, 300);
        })
        .layoutWeight(1)
        .width('100%')

        if (this.selectionMode) {
          BookshelfMultiSelectBar({
            selectedCount: this.selectedBookIds.length,
            onMoveToGroup: () => {
              this.onOpenAssignGroupDialog();
            },
            onRemoveSelected: () => {
              this.onOpenBatchDeleteConfirm();
            },
          })
        }
      }
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .height('100%')
      .backgroundColor(this.surfPal().paperCanvas)
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        const w = Number(newValue.width);
        if (!Number.isNaN(w) && w > 0) {
          if (Math.abs(w - this.containerWidthVp) >= 2) {
            this.containerWidthVp = w;
          }
          this.onBookshelfWidthChanged(w);
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct BookshelfGroupAndBackupModals {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop bookGroups: BookGroupRecord[] = [];
  @Prop bookshelfFilterState: BookshelfFilterState = createDefaultBookshelfFilterState();
  @Prop selectedBookIds: string[] = [];
  @Prop backupPreview: BackupPreviewCounts = { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 };
  @Prop backupBusy: boolean = false;
  @Prop backupStatusMessage: string = '';
  @Link showGroupManager: boolean;
  @Link showAssignGroupDialog: boolean;
  @Link showBatchDeleteConfirm: boolean;
  @Link showBackupDialog: boolean;
  @State newGroupNameInput: string = '';
  @State editingGroupId: string = '';
  @State editingGroupNameInput: string = '';
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;

  private pal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  onRefreshGroupsAndBackup: () => Promise<void> = async () => {};
  onResetFilterState: (next: BookshelfFilterState) => Promise<void> = async () => {};
  onAssignBooksDone: () => void = () => {};
  onBatchDeleteBooks: (ids: string[]) => Promise<void> = async () => {};
  onExportBackup: () => void = () => {};
  onImportBackup: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.showGroupManager) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showGroupManager = false;
            })
          OmniGlassDialogCard({ isDark: this.appIsDark, widthPercent: '86%', maxWidthVp: 420, paddingVp: 20 }) {
            Column({ space: 12 }) {
              Text('书架分组管理')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().inkPrimary)
              .width('100%')
            Row({ space: 8 }) {
              TextInput({ placeholder: '新建分组名称', text: this.newGroupNameInput })
                .layoutWeight(1)
                .height(38)
                .onChange((val: string) => {
                  this.newGroupNameInput = val;
                })
              Button('新建')
                .type(ButtonType.Normal)
                .enabled(this.newGroupNameInput.trim().length > 0)
                .fontSize(13)
                .fontColor(Color.White)
                .backgroundColor(this.pal().accent)
                .borderRadius(8)
                .height(36)
                .onClick(async () => {
                  const name = this.newGroupNameInput.trim();
                  if (name.length === 0 || this.persistenceCoordinator === null) return;
                  const now = Date.now();
                  await this.persistenceCoordinator.upsertBookGroup({
                    groupId: `grp_${now}`,
                    name,
                    sortOrder: this.bookGroups.length,
                    createdAt: now,
                    updatedAt: now,
                    deleted: false,
                  });
                  this.newGroupNameInput = '';
                  await this.onRefreshGroupsAndBackup();
                })
            }
            .width('100%')

            ForEach(this.bookGroups, (g: BookGroupRecord) => {
              if (this.editingGroupId === g.groupId) {
                Row({ space: 8 }) {
                  TextInput({ text: this.editingGroupNameInput })
                    .layoutWeight(1)
                    .height(36)
                    .onChange((v: string) => {
                      this.editingGroupNameInput = v;
                    })
                  Button('保存')
                    .type(ButtonType.Normal)
                    .fontSize(12)
                    .fontColor(this.pal().accent)
                    .backgroundColor(Color.Transparent)
                    .onClick(async () => {
                      const nextName = this.editingGroupNameInput.trim();
                      if (nextName.length > 0 && this.persistenceCoordinator !== null) {
                        await this.persistenceCoordinator.upsertBookGroup({
                          groupId: g.groupId,
                          name: nextName,
                          sortOrder: g.sortOrder,
                          createdAt: g.createdAt,
                          updatedAt: Date.now(),
                          deleted: false,
                        });
                        await this.onRefreshGroupsAndBackup();
                      }
                      this.editingGroupId = '';
                    })
                }
                .width('100%')
              } else {
                Row({ space: 8 }) {
                  Text(g.name)
                    .fontSize(14)
                    .fontColor(this.pal().inkPrimary)
                    .layoutWeight(1)
                  Text('重命名')
                    .fontSize(12)
                    .fontColor(this.pal().accent)
                    .onClick(() => {
                      this.editingGroupId = g.groupId;
                      this.editingGroupNameInput = g.name;
                    })
                  Text('删除')
                    .fontSize(12)
                    .fontColor(this.pal().danger)
                    .onClick(async () => {
                      if (this.persistenceCoordinator !== null) {
                        await this.persistenceCoordinator.deleteBookGroup(g.groupId);
                      }
                      if (this.bookshelfFilterState.groupId === g.groupId) {
                        const reset: BookshelfFilterState = {
                          statusFilter: this.bookshelfFilterState.statusFilter,
                          formatFilter: this.bookshelfFilterState.formatFilter,
                          groupId: null,
                          sortBy: this.bookshelfFilterState.sortBy,
                          viewMode: this.bookshelfFilterState.viewMode,
                        };
                        await this.onResetFilterState(reset);
                      }
                      await this.onRefreshGroupsAndBackup();
                    })
                }
                .width('100%')
                .padding({ top: 4, bottom: 4 })
              }
            }, (g: BookGroupRecord) => `${g.groupId}_${g.name}`)

            Button('完成')
              .type(ButtonType.Normal)
              .fontSize(14)
              .fontColor(this.pal().accent)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.showGroupManager = false;
              })
            }
            .width('100%')
          }
        }
        .width('100%')
        .height('100%')
      }

      if (this.showAssignGroupDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showAssignGroupDialog = false;
            })
          OmniGlassDialogCard({ isDark: this.appIsDark, widthPercent: '84%', maxWidthVp: 380, paddingVp: 20 }) {
            Column({ space: 10 }) {
              Text('移入分组')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().inkPrimary)
              .width('100%')
            Text('默认分组')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().inkSecondary)
              .width('100%')
            Row() {
              Text('在读').fontSize(14).fontColor(this.pal().inkPrimary).layoutWeight(1)
              Text('移入').fontSize(13).fontColor(this.pal().accent)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            .onClick(async () => {
              if (this.persistenceCoordinator !== null) {
                await this.persistenceCoordinator.addBooksToGroup(this.selectedBookIds, STATUS_GROUP_READING);
              }
              this.showAssignGroupDialog = false;
              this.onAssignBooksDone();
              await this.onRefreshGroupsAndBackup();
            })
            Row() {
              Text('未读').fontSize(14).fontColor(this.pal().inkPrimary).layoutWeight(1)
              Text('移入').fontSize(13).fontColor(this.pal().accent)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            .onClick(async () => {
              if (this.persistenceCoordinator !== null) {
                await this.persistenceCoordinator.addBooksToGroup(this.selectedBookIds, STATUS_GROUP_UNREAD);
              }
              this.showAssignGroupDialog = false;
              this.onAssignBooksDone();
              await this.onRefreshGroupsAndBackup();
            })
            Row() {
              Text('已读完').fontSize(14).fontColor(this.pal().inkPrimary).layoutWeight(1)
              Text('移入').fontSize(13).fontColor(this.pal().accent)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            .onClick(async () => {
              if (this.persistenceCoordinator !== null) {
                await this.persistenceCoordinator.addBooksToGroup(this.selectedBookIds, STATUS_GROUP_FINISHED);
              }
              this.showAssignGroupDialog = false;
              this.onAssignBooksDone();
              await this.onRefreshGroupsAndBackup();
            })
            if (this.bookGroups.length > 0) {
              Divider()
                .strokeWidth(OMNI_SHAPES.hairlineWidth)
                .color(this.pal().inkHairline)
              Text('自定义分组')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().inkSecondary)
                .width('100%')
            }
            ForEach(this.bookGroups, (g: BookGroupRecord) => {
              Row() {
                Text(g.name).fontSize(14).fontColor(this.pal().inkPrimary).layoutWeight(1)
                Text('移入').fontSize(13).fontColor(this.pal().accent)
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .onClick(async () => {
                if (this.persistenceCoordinator !== null) {
                  await this.persistenceCoordinator.addBooksToGroup(this.selectedBookIds, g.groupId);
                }
                this.showAssignGroupDialog = false;
                this.onAssignBooksDone();
                await this.onRefreshGroupsAndBackup();
              })
            }, (g: BookGroupRecord) => g.groupId)
            Button('取消')
              .type(ButtonType.Normal)
              .fontSize(14)
              .fontColor(this.pal().inkSecondary)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.showAssignGroupDialog = false;
              })
            }
            .width('100%')
          }
        }
        .width('100%')
        .height('100%')
      }

      if (this.showBatchDeleteConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showBatchDeleteConfirm = false;
            })
          OmniGlassDialogCard({ isDark: this.appIsDark, widthPercent: '84%', maxWidthVp: 380, paddingVp: 20 }) {
            Column({ space: 14 }) {
              Text('批量移出书架')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().inkPrimary)
              .width('100%')
            Text(`移出选中的 ${this.selectedBookIds.length} 本书并清除进度与笔记？`)
              .fontSize(13)
              .fontColor(this.pal().inkSecondary)
              .width('100%')
            Row({ space: 12 }) {
              Button('取消')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .fontColor(this.pal().inkSecondary)
                .backgroundColor(this.pal().paperCanvas)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .onClick(() => {
                  this.showBatchDeleteConfirm = false;
                })
              Button('移除')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .fontColor(Color.White)
                .backgroundColor(this.pal().danger)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .onClick(async () => {
                  const idsToDelete = [...this.selectedBookIds];
                  this.showBatchDeleteConfirm = false;
                  await this.onBatchDeleteBooks(idsToDelete);
                })
            }
            .width('100%')
            }
            .width('100%')
          }
        }
        .width('100%')
        .height('100%')
      }

      if (this.showBackupDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showBackupDialog = false;
            })
          OmniGlassDialogCard({ isDark: this.appIsDark, widthPercent: '90%', maxWidthVp: 420, paddingVp: 16 }) {
            Column({ space: 12 }) {
              LocalBackupCard({
              preview: this.backupPreview,
              busy: this.backupBusy,
              statusMessage: this.backupStatusMessage,
              onExportBackup: () => {
                this.onExportBackup();
              },
              onImportBackup: () => {
                this.onImportBackup();
              },
            })
            Button('关闭')
              .type(ButtonType.Normal)
              .fontSize(14)
              .fontColor(this.pal().accent)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.showBackupDialog = false;
              })
            }
            .width('100%')
          }
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topSafeAreaVp, bottom: this.bottomSafeAreaVp })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
