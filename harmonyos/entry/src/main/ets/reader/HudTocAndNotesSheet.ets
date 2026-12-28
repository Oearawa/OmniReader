import {
  AnnotationColor,
  BookBookmarkRecord,
  HighlightNoteRecord,
  HighlightRecord,
  TocDisplayEntry,
  filterAndSortTocEntries,
  findCurrentTocDisplayIndex,
  normalizeAnnotationColor,
} from 'core_model';
import { BasicDataSource } from '../common/BasicDataSource';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSurface, OmniMorphingPillTabs } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  SegmentedPillOption,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPillSearchBar,
  WeReadSegmentedPillControl,
  WeReadSheetDragHandle,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import {
  ANNOTATION_COLOR_OPTIONS,
  AnnotationColorOption,
  formatAnnotationTime,
  resolveAnnotationColorOption,
} from './ReaderAnnotationSupport';

export interface ReaderHudTocItem {
  id: string;
  title: string;
  isCurrent: boolean;
  isCached?: boolean;
  isVolume?: boolean;
}

@Component
export struct HudTocAndNotesSheet {
  @Prop isHudDark: boolean = false;
  @Prop isSidePane: boolean = false;
  @Prop glassStyle: OmniGlassStyle | null = null;
  @Prop @Watch('onTocItemsChanged') tocItems: ReaderHudTocItem[] = [];
  @Prop @Watch('onBookmarksChanged') bookmarks: BookBookmarkRecord[] = [];
  @Prop @Watch('onHighlightNotesChanged') highlightNotes: HighlightNoteRecord[] = [];
  @Prop highlights: HighlightRecord[] = [];
  @Prop supportsHighlights: boolean = false;

  onSelectTocIndex: (index: number) => void = () => {};
  onSelectBookmark: (record: BookBookmarkRecord) => void = () => {};
  onDeleteBookmark: (record: BookBookmarkRecord) => void = () => {};
  onSelectHighlightNote: (record: HighlightNoteRecord) => void = () => {};
  onEditHighlightNote: (record: HighlightNoteRecord) => void = () => {};
  onDeleteHighlightNote: (record: HighlightNoteRecord) => void = () => {};
  onSelectHighlight: (record: HighlightRecord) => void = () => {};
  onCreateHighlight: () => void = () => {};
  onExportAnnotationsMarkdown: () => void = () => {};

  @State private tocTabIndex: number = 0;
  @State private tocFilterQuery: string = '';
  @State private tocDescending: boolean = false;
  @State private tocDisplayCount: number = 0;

  private readonly tocScroller: Scroller = new Scroller();
  private readonly tocDataSource: BasicDataSource<TocDisplayEntry> = new BasicDataSource<TocDisplayEntry>();
  private readonly bookmarksDataSource: BasicDataSource<BookBookmarkRecord> = new BasicDataSource<BookBookmarkRecord>();
  private readonly highlightNotesDataSource: BasicDataSource<HighlightNoteRecord> = new BasicDataSource<HighlightNoteRecord>();
  private scrollTimerId: number = -1;

  aboutToAppear(): void {
    this.bookmarksDataSource.reload(this.bookmarks);
    this.highlightNotesDataSource.reload(this.highlightNotes);
    this.rebuildTocDataSource(true);
  }

  aboutToDisappear(): void {
    if (this.scrollTimerId >= 0) {
      clearTimeout(this.scrollTimerId);
      this.scrollTimerId = -1;
    }
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  private resolvedGlassStyle(): OmniGlassStyle {
    return this.glassStyle !== null
      ? this.glassStyle
      : resolveReaderGlassStyle(this.isHudDark ? '#1B1C20' : '#F5EFE4', this.isHudDark);
  }

  private buildTocTabOptions(): SegmentedPillOption[] {
    const noteCount = this.highlightNotes.length > 0 ? this.highlightNotes.length : this.highlights.length;
    return [
      { key: '0', label: `目录 (${this.tocItems.length})` },
      { key: '1', label: `书签 (${this.bookmarks.length})` },
      { key: '2', label: `笔记 (${noteCount})` },
    ];
  }

  private onTocItemsChanged(): void {
    this.rebuildTocDataSource(this.tocTabIndex === 0);
  }

  private onBookmarksChanged(): void {
    this.bookmarksDataSource.reload(this.bookmarks);
  }

  private onHighlightNotesChanged(): void {
    this.highlightNotesDataSource.reload(this.highlightNotes);
  }

  private rebuildTocDataSource(autoScroll: boolean): void {
    const raw: TocDisplayEntry[] = [];
    for (let i = 0; i < this.tocItems.length; i++) {
      const item = this.tocItems[i];
      raw.push({
        id: item.id,
        title: item.title,
        isCurrent: item.isCurrent,
        originalIndex: i,
        isCached: item.isCached === true,
        isVolume: item.isVolume === true,
      });
    }
    const display = filterAndSortTocEntries(raw, this.tocFilterQuery, this.tocDescending);
    this.tocDataSource.reload(display);
    this.tocDisplayCount = display.length;
    if (autoScroll && display.length > 0) {
      const curIdx = findCurrentTocDisplayIndex(display);
      if (curIdx >= 0) {
        const targetIdx = Math.max(0, curIdx - 2);
        if (this.scrollTimerId >= 0) {
          clearTimeout(this.scrollTimerId);
        }
        this.scrollTimerId = setTimeout(() => {
          this.scrollTimerId = -1;
          try {
            this.tocScroller.scrollToIndex(targetIdx, false);
          } catch (_err) {
            // Ignore if scroller not attached yet
          }
        }, 30);
      }
    }
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.resolvedGlassStyle(),
      radiusVp: OMNI_SHAPES.radiusSheet,
      enableBlur: true,
      shadowRadius: 14,
    }) {
      Column() {
        if (!this.isSidePane) {
          WeReadSheetDragHandle({ isDark: this.isHudDark })
        }

        Row({ space: OMNI_SPACING.inlineDefault }) {
          Column() {
            OmniMorphingPillTabs({
              options: this.buildTocTabOptions(),
              selectedKey: `${this.tocTabIndex}`,
              isDark: this.isHudDark,
              onSelect: (key: string) => {
                const parsed = parseInt(key, 10);
                this.tocTabIndex = Number.isFinite(parsed) ? parsed : 0;
              },
            })
          }
          .layoutWeight(1)

          if (this.tocTabIndex === 2 && (this.highlightNotes.length > 0 || this.highlights.length > 0)) {
            WeReadTonalPillButton({
              label: '导出',
              leadingIcon: 'exportMd',
              active: true,
              isDark: this.isHudDark,
              buttonId: 'hud_export_markdown',
              onTap: () => {
                this.onExportAnnotationsMarkdown();
              },
            })
          } else if (this.tocTabIndex === 2 && this.supportsHighlights) {
            WeReadTonalPillButton({
              label: '添加划线',
              leadingIcon: 'plus',
              active: true,
              isDark: this.isHudDark,
              onTap: () => {
                this.onCreateHighlight();
              },
            })
          }
        }
        .width('100%')
        .padding({
          left: OMNI_SPACING.insetDefault,
          right: OMNI_SPACING.insetDefault,
          top: this.isSidePane ? OMNI_SPACING.insetDefault : OMNI_SPACING.space050,
          bottom: OMNI_SPACING.space100,
        })

        Divider()
          .strokeWidth(WEREAD_TOKENS.hairlineBorderWidth)
          .color(this.resolvedGlassStyle().strokeOuterHex)

        if (this.tocTabIndex === 0) {
          Column() {
            Row({ space: OMNI_SPACING.inlineDefault }) {
              Column() {
                WeReadPillSearchBar({
                  query: this.tocFilterQuery,
                  placeholder: '筛选章节标题…',
                  isDark: this.isHudDark,
                  onQueryChange: (val: string) => {
                    this.tocFilterQuery = val;
                    this.rebuildTocDataSource(val.trim().length === 0);
                  },
                })
              }
              .layoutWeight(1)

              WeReadTonalPillButton({
                label: this.tocDescending ? '倒序' : '正序',
                leadingIcon: 'sort',
                active: this.tocDescending,
                isDark: this.isHudDark,
                onTap: () => {
                  this.tocDescending = !this.tocDescending;
                  this.rebuildTocDataSource(true);
                },
              })
            }
            .width('100%')
            .padding({
              left: OMNI_SPACING.insetDefault,
              right: OMNI_SPACING.insetDefault,
              top: OMNI_SPACING.space100,
              bottom: OMNI_SPACING.space050,
            })

            if (this.tocDisplayCount === 0) {
              Column() {
                Text(this.tocFilterQuery.trim().length > 0 ? '未找到匹配章节' : '暂无目录')
                  .fontSize(13)
                  .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
              }
              .width('100%')
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
            } else {
              List({ scroller: this.tocScroller }) {
                LazyForEach(this.tocDataSource, (entry: TocDisplayEntry) => {
                  ListItem() {
                    if (entry.isVolume === true) {
                      Row() {
                        Text(entry.title)
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .width('100%')
                      .padding({ left: OMNI_SPACING.insetSpacious, right: OMNI_SPACING.insetSpacious, top: 9, bottom: 9 })
                      .backgroundColor(this.pal().controlBg)
                    } else {
                      Column() {
                        Row() {
                          Text(entry.title)
                            .fontSize(14)
                            .fontWeight(entry.isCurrent ? FontWeight.Bold : FontWeight.Normal)
                            .fontColor(entry.isCurrent ? this.pal().accent : this.resolvedGlassStyle().inkPrimaryHex)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                          if (entry.isCached === true && !entry.isCurrent) {
                            Text('已缓存')
                              .fontSize(11)
                              .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                              .margin({ left: OMNI_SPACING.space100 })
                          }
                          if (entry.isCurrent) {
                            Text('当前')
                              .fontSize(11)
                              .fontColor(this.pal().accent)
                              .margin({ left: OMNI_SPACING.space100 })
                          }
                        }
                        .width('100%')
                        .padding({ left: OMNI_SPACING.insetSpacious, right: OMNI_SPACING.insetSpacious, top: 13, bottom: 13 })

                        Divider()
                          .strokeWidth(OMNI_SHAPES.hairlineWidth)
                          .color(this.resolvedGlassStyle().strokeOuterHex)
                          .margin({ left: OMNI_SPACING.insetSpacious })
                      }
                      .onClick(() => {
                        this.onSelectTocIndex(entry.originalIndex);
                      })
                    }
                  }
                }, (entry: TocDisplayEntry) => `${entry.originalIndex}_${entry.id}_${entry.isCurrent ? 1 : 0}_${entry.isCached === true ? 1 : 0}`)
              }
              .cachedCount(6)
              .width('100%')
              .layoutWeight(1)
            }
          }
          .width('100%')
          .layoutWeight(1)
        } else if (this.tocTabIndex === 1) {
          if (this.bookmarks.length === 0) {
            Column({ space: 6 }) {
              Text('暂无书签')
                .fontSize(14)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
              Text('点击右上角书签图标即可添加当前页书签')
                .fontSize(12)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            List() {
              LazyForEach(this.bookmarksDataSource, (bm: BookBookmarkRecord) => {
                ListItem() {
                  Column() {
                    Row({ space: OMNI_SPACING.inlineDefault }) {
                      Column({ space: OMNI_SPACING.space050 }) {
                        Text(bm.chapterTitle.length > 0 ? bm.chapterTitle : `第 ${bm.chapterIndex + 1} 章`)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                        if (bm.excerpt.length > 0) {
                          Text(bm.excerpt)
                            .fontSize(12)
                            .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                        Text(formatAnnotationTime(bm.updatedAt))
                          .fontSize(11)
                          .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Button({ type: ButtonType.Normal }) {
                        WeReadLineIcon({
                          iconName: 'close',
                          iconSize: 16,
                          iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                          strokeWidthPx: 1.6,
                        })
                      }
                      .accessibilityText('删除书签')
                      .backgroundColor(Color.Transparent)
                      .width(34)
                      .height(34)
                      .padding(0)
                      .onClick(() => {
                        this.onDeleteBookmark(bm);
                      })
                    }
                    .width('100%')
                    .padding({ left: OMNI_SPACING.insetSpacious, right: OMNI_SPACING.insetCompact, top: OMNI_SPACING.space150, bottom: OMNI_SPACING.space150 })

                    Divider()
                      .strokeWidth(OMNI_SHAPES.hairlineWidth)
                      .color(this.resolvedGlassStyle().strokeOuterHex)
                      .margin({ left: OMNI_SPACING.insetSpacious })
                  }
                  .onClick(() => {
                    this.onSelectBookmark(bm);
                  })
                }
              }, (bm: BookBookmarkRecord) => `${bm.id}_${bm.updatedAt}`)
            }
            .cachedCount(6)
            .width('100%')
            .layoutWeight(1)
          }
        } else if (this.highlightNotes.length === 0 && this.highlights.length === 0) {
          Column({ space: 6 }) {
            Text('暂无划线或想法')
              .fontSize(14)
              .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
            Text(this.supportsHighlights ? '长按正文段落或选择文字即可划线记想法' : '长按正文段落即可划线记想法')
              .fontSize(12)
              .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.highlightNotes.length > 0) {
          List() {
            LazyForEach(this.highlightNotesDataSource, (hl: HighlightNoteRecord) => {
              ListItem() {
                Column() {
                  Row({ space: 10 }) {
                    Row()
                      .width(3)
                      .height(44)
                      .borderRadius(1.5)
                      .backgroundColor(resolveAnnotationColorOption(hl.color).swatchHex)

                    Column({ space: 5 }) {
                      Text(hl.quoteText)
                        .fontSize(14)
                        .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                        .maxLines(3)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                      if (hl.noteText.trim().length > 0) {
                        Text(`想法：${hl.noteText}`)
                          .fontSize(13)
                          .fontColor(this.pal().accent)
                          .maxLines(3)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                      Row({ space: OMNI_SPACING.inlineRelaxed }) {
                        Text(
                          hl.chapterTitle.length > 0
                            ? `${hl.chapterTitle} · ${formatAnnotationTime(hl.updatedAt)}`
                            : formatAnnotationTime(hl.updatedAt)
                        )
                          .fontSize(11)
                          .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)

                        Text(hl.noteText.trim().length === 0 ? '写想法' : '编辑')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal().accent)
                          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                          .onClick(() => {
                            this.onEditHighlightNote(hl);
                          })

                        Text('删除')
                          .fontSize(12)
                          .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                          .onClick(() => {
                            this.onDeleteHighlightNote(hl);
                          })
                      }
                      .width('100%')
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                  .padding({ left: 18, right: 14, top: OMNI_SPACING.space150, bottom: OMNI_SPACING.space150 })

                  Divider()
                    .strokeWidth(OMNI_SHAPES.hairlineWidth)
                    .color(this.resolvedGlassStyle().strokeOuterHex)
                    .margin({ left: 18, right: 18 })
                }
                .onClick(() => {
                  this.onSelectHighlightNote(hl);
                })
              }
            }, (hl: HighlightNoteRecord) => `${hl.id}_${hl.updatedAt}_${hl.color}_${hl.noteText.length}`)
          }
          .cachedCount(6)
          .width('100%')
          .layoutWeight(1)
        } else {
          List() {
            ForEach(this.highlights, (hl: HighlightRecord, idx: number) => {
              ListItem() {
                Column({ space: OMNI_SPACING.space050 }) {
                  Text(hl.quote)
                    .fontSize(14)
                    .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  if (hl.locator.chapterTitle !== undefined && hl.locator.chapterTitle !== null && hl.locator.chapterTitle.length > 0) {
                    Text(hl.locator.chapterTitle)
                      .fontSize(11)
                      .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                  }
                  Divider()
                    .strokeWidth(OMNI_SHAPES.hairlineWidth)
                    .color(this.resolvedGlassStyle().strokeOuterHex)
                    .margin({ top: 6 })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: OMNI_SPACING.insetSpacious, right: OMNI_SPACING.insetSpacious, top: OMNI_SPACING.space150, bottom: 6 })
                .onClick(() => {
                  this.onSelectHighlight(hl);
                })
              }
            }, (hl: HighlightRecord, idx: number) => `${idx}_${hl.id}`)
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height(this.isSidePane ? '100%' : 396)
      .onClick(() => {})
    }
  }
}

@Component
export struct WeReadSelectionActionBar {
  @Prop isDark: boolean = false;
  @Prop selectedColorWire: AnnotationColor = 'yellow';
  @Prop showCopy: boolean = true;
  @Prop showLookup: boolean = true;
  @Prop showFootnote: boolean = false;
  @Prop showRangeControls: boolean = false;
  @Prop selectedCharCount: number = 0;
  onPickColor: (color: AnnotationColor) => void = () => {};
  onWriteNote: () => void = () => {};
  onLookup: () => void = () => {};
  onOpenFootnote: () => void = () => {};
  onCopyQuote: () => void = () => {};
  onDismiss: () => void = () => {};
  onExpandStart: () => void = () => {};
  onShrinkStart: () => void = () => {};
  onShrinkEnd: () => void = () => {};
  onExpandEnd: () => void = () => {};
  onSelectSentence: () => void = () => {};
  onSelectParagraph: () => void = () => {};

  build() {
    Column() {
      Row({ space: this.showFootnote ? 9 : 12 }) {
        ForEach(ANNOTATION_COLOR_OPTIONS, (opt: AnnotationColorOption) => {
          Row()
            .width(22)
            .height(22)
            .borderRadius(11)
            .backgroundColor(opt.swatchHex)
            .border({
              width: this.selectedColorWire === opt.wireValue ? 2 : 0.5,
              color: this.selectedColorWire === opt.wireValue
                ? getWeReadPalette(this.isDark).primaryText
                : getWeReadPalette(this.isDark).hairline,
            })
            .onClick(() => {
              this.onPickColor(opt.wireValue);
            })
        }, (opt: AnnotationColorOption) => opt.wireValue)

        Row()
          .width(1)
          .height(16)
          .backgroundColor(getWeReadPalette(this.isDark).hairline)

        Text('写想法')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(getWeReadPalette(this.isDark).accent)
          .onClick(() => {
            this.onWriteNote();
          })

        if (this.showLookup) {
          Text('查词')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .onClick(() => {
              this.onLookup();
            })
        }

        if (this.showFootnote) {
          Text('脚注')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(getWeReadPalette(this.isDark).accent)
            .onClick(() => {
              this.onOpenFootnote();
            })
        }

        if (this.showCopy) {
          Text('复制')
            .fontSize(13)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .onClick(() => {
              this.onCopyQuote();
            })
        }

        Button({ type: ButtonType.Normal }) {
          WeReadLineIcon({
            iconName: 'close',
            iconSize: 15,
            iconColor: getWeReadPalette(this.isDark).secondaryText,
            strokeWidthPx: 1.6,
          })
        }
        .accessibilityText('关闭操作栏')
        .backgroundColor(Color.Transparent)
        .width(24)
        .height(24)
        .padding(0)
        .onClick(() => {
          this.onDismiss();
        })
      }
      .padding({ left: 14, right: 12, top: 9, bottom: 9 })

      if (this.showRangeControls) {
        Divider()
          .color(getWeReadPalette(this.isDark).hairline)
          .strokeWidth(0.5)
        Row({ space: 6 }) {
          Text('←起')
            .fontSize(11)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .onClick(() => { this.onExpandStart(); })
          Text('起→')
            .fontSize(11)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .onClick(() => { this.onShrinkStart(); })
          if (this.selectedCharCount > 0) {
            Text(`${this.selectedCharCount}字`)
              .fontSize(11)
              .fontColor(getWeReadPalette(this.isDark).secondaryText)
          }
          Text('←终')
            .fontSize(11)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .onClick(() => { this.onShrinkEnd(); })
          Text('终→')
            .fontSize(11)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .onClick(() => { this.onExpandEnd(); })
          Text('整句')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(getWeReadPalette(this.isDark).accent)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .borderRadius(6)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .onClick(() => { this.onSelectSentence(); })
          Text('整段')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(getWeReadPalette(this.isDark).accent)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .borderRadius(6)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .onClick(() => { this.onSelectParagraph(); })
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 7 })
      }
    }
    .backgroundColor(getWeReadPalette(this.isDark).surface)
    .borderRadius(this.showRangeControls ? 20 : 24)
    .border({ width: 0.5, color: getWeReadPalette(this.isDark).hairline })
    .shadow({ radius: 14, color: '#33000000', offsetX: 0, offsetY: 4 })
  }
}

@Component
export struct ReaderJumpBackPill {
  @Prop label: string = '';
  @Prop isDark: boolean = false;
  @Prop maxPillWidthVp: number = 200;
  onJumpBack: () => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Row({ space: 5 }) {
      Text(this.label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(getWeReadPalette(this.isDark).primaryText)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
        .onClick(() => {
          this.onJumpBack();
        })

      Row()
        .width(1)
        .height(10)
        .backgroundColor(getWeReadPalette(this.isDark).hairline)

      Button({ type: ButtonType.Normal }) {
        WeReadLineIcon({
          iconName: 'close',
          iconSize: 12,
          iconColor: getWeReadPalette(this.isDark).secondaryText,
          strokeWidthPx: 1.5,
        })
      }
      .accessibilityText('关闭返回胶囊')
      .backgroundColor(Color.Transparent)
      .width(18)
      .height(18)
      .padding(0)
      .flexShrink(0)
      .onClick(() => {
        this.onDismiss();
      })
    }
    .constraintSize({ maxWidth: this.maxPillWidthVp })
    .padding({ left: 10, right: 6, top: 3, bottom: 3 })
    .backgroundColor(getWeReadPalette(this.isDark).surface)
    .borderRadius(999)
    .border({ width: 0.5, color: getWeReadPalette(this.isDark).hairline })
    .shadow({ radius: 10, color: '#29000000', offsetX: 0, offsetY: 2 })
  }
}

@Component
export struct WeReadAnnotationNoteDialog {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop isDark: boolean = false;
  @Prop quoteText: string = '';
  @Prop initialNoteText: string = '';
  @Prop initialColorWire: AnnotationColor = 'yellow';
  onDismiss: () => void = () => {};
  onConfirm: (noteText: string, color: AnnotationColor) => void = () => {};

  @State private draftNote: string = '';
  @State private draftColor: AnnotationColor = 'yellow';

  aboutToAppear(): void {
    this.draftNote = this.initialNoteText;
    this.draftColor = normalizeAnnotationColor(this.initialColorWire);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Text('写想法')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(getWeReadPalette(this.isDark).primaryText)
          .width('100%')

        Text(this.quoteText)
          .fontSize(13)
          .fontColor(getWeReadPalette(this.isDark).secondaryText)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding(10)
          .borderRadius(10)
          .backgroundColor(getWeReadPalette(this.isDark).controlBg)

        Row({ space: 12 }) {
          Text('划线色')
            .fontSize(12)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
          ForEach(ANNOTATION_COLOR_OPTIONS, (opt: AnnotationColorOption) => {
            Row()
              .width(24)
              .height(24)
              .borderRadius(12)
              .backgroundColor(opt.swatchHex)
              .border({
                width: this.draftColor === opt.wireValue ? 2 : 0.5,
                color: this.draftColor === opt.wireValue
                  ? getWeReadPalette(this.isDark).primaryText
                  : getWeReadPalette(this.isDark).hairline,
              })
              .onClick(() => {
                this.draftColor = opt.wireValue;
              })
          }, (opt: AnnotationColorOption) => opt.wireValue)
        }
        .width('100%')

        TextArea({ text: this.draftNote, placeholder: '记录此刻的想法…' })
          .width('100%')
          .height(96)
          .fontSize(14)
          .fontColor(getWeReadPalette(this.isDark).primaryText)
          .placeholderColor(getWeReadPalette(this.isDark).secondaryText)
          .backgroundColor(getWeReadPalette(this.isDark).controlBg)
          .borderRadius(10)
          .onChange((val: string) => {
            this.draftNote = val;
          })

        Row({ space: 10 }) {
          Blank()
          Button('取消')
            .type(ButtonType.Normal)
            .height(36)
            .borderRadius(18)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .fontSize(13)
            .onClick(() => {
              this.onDismiss();
            })
          Button('保存')
            .type(ButtonType.Normal)
            .height(36)
            .borderRadius(18)
            .backgroundColor(getWeReadPalette(this.isDark).accent)
            .fontColor('#FFFFFF')
            .fontSize(13)
            .onClick(() => {
              this.onConfirm(this.draftNote.trim(), this.draftColor);
            })
        }
        .width('100%')
      }
      .width('88%')
      .padding(18)
      .backgroundColor(getWeReadPalette(this.isDark).surface)
      .borderRadius(18)
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topSafeAreaVp, bottom: this.bottomSafeAreaVp })
  }
}

@Component
export struct WeReadMarkdownPreviewDialog {
  @Prop isDark: boolean = false;
  @Prop markdownText: string = '';
  onCopyAgain: () => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row() {
          Text('导出笔记 Markdown')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .layoutWeight(1)
          Text('已复制到剪贴板')
            .fontSize(12)
            .fontColor(getWeReadPalette(this.isDark).accent)
        }
        .width('100%')

        Scroll() {
          Text(this.markdownText)
            .fontSize(12)
            .lineHeight(18)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .width('100%')
        }
        .width('100%')
        .height(220)
        .padding(12)
        .borderRadius(10)
        .backgroundColor(getWeReadPalette(this.isDark).controlBg)

        Row({ space: 10 }) {
          Blank()
          Button('复制全文')
            .type(ButtonType.Normal)
            .height(36)
            .borderRadius(18)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .fontSize(13)
            .onClick(() => {
              this.onCopyAgain();
            })
          Button('关闭')
            .type(ButtonType.Normal)
            .height(36)
            .borderRadius(18)
            .backgroundColor(getWeReadPalette(this.isDark).accent)
            .fontColor('#FFFFFF')
            .fontSize(13)
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
      }
      .width('90%')
      .padding(18)
      .backgroundColor(getWeReadPalette(this.isDark).surface)
      .borderRadius(18)
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct AllBooksNotesExportModal {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop markdown: string = '';
  onCopyAll: () => void = () => {};
  onExportFile: () => void = () => {};
  onDismiss: () => void = () => {};

  private pal(): WeReadPalette {
    return getWeReadPalette(this.appIsDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Text('全部笔记归档（Markdown）')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal().primaryText)
          .width('100%')

        Scroll() {
          Text(this.markdown)
            .fontSize(12)
            .fontColor(this.pal().primaryText)
            .width('100%')
        }
        .width('100%')
        .constraintSize({ minHeight: 120, maxHeight: 280 })
        .padding(12)
        .backgroundColor(this.pal().controlBg)
        .borderRadius(WEREAD_TOKENS.radiusControl)

        Row({ space: 10 }) {
          Button('复制全部')
            .type(ButtonType.Normal)
            .height(38)
            .borderRadius(WEREAD_TOKENS.radiusPill)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().primaryText)
            .backgroundColor(this.pal().controlBg)
            .layoutWeight(1)
            .onClick(() => {
              this.onCopyAll();
            })
          Button('导出 .md 文件')
            .type(ButtonType.Normal)
            .height(38)
            .borderRadius(WEREAD_TOKENS.radiusPill)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(this.pal().accent)
            .layoutWeight(1)
            .onClick(() => {
              this.onExportFile();
            })
        }
        .width('100%')
      }
      .width('90%')
      .padding(18)
      .backgroundColor(this.pal().surface)
      .borderRadius(WEREAD_TOKENS.radiusCard)
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topSafeAreaVp, bottom: this.bottomSafeAreaVp })
  }
}
