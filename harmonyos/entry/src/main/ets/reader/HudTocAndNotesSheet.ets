import {
  AnnotationColor,
  BookBookmarkRecord,
  HighlightNoteRecord,
  HighlightRecord,
  HighlightStyle,
  TocDisplayEntry,
  filterAndSortTocEntries,
  findCurrentTocDisplayIndex,
  normalizeAnnotationColor,
  normalizeHighlightStyle,
  normalizeHighlightTags,
} from 'core_model';
import { BasicDataSource } from '../common/BasicDataSource';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSurface, OmniMorphingPillTabs } from '../common/OmniPrimitives';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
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
  weReadAccentSoftBg,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import {
  ANNOTATION_COLOR_OPTIONS,
  AnnotationColorOption,
  HIGHLIGHT_STYLE_OPTIONS,
  HighlightStyleOption,
  formatAnnotationTime,
  resolveAnnotationColorOption,
  resolveHighlightStyleOption,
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
  @State private noteTypeFilter: number = 0; // 0=全部 1=想法 2=仅划线
  @State private noteColorFilter: string = ''; // ''=全部色
  @State private filteredNotesCount: number = 0;

  private readonly tocScroller: Scroller = new Scroller();
  private readonly tocDataSource: BasicDataSource<TocDisplayEntry> = new BasicDataSource<TocDisplayEntry>();
  private readonly bookmarksDataSource: BasicDataSource<BookBookmarkRecord> = new BasicDataSource<BookBookmarkRecord>();
  private readonly highlightNotesDataSource: BasicDataSource<HighlightNoteRecord> = new BasicDataSource<HighlightNoteRecord>();
  private scrollTimerId: number = -1;

  aboutToAppear(): void {
    this.bookmarksDataSource.reload(this.bookmarks);
    this.rebuildFilteredHighlightNotes();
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

  private quietControlBg(): string {
    return this.isHudDark ? '#1AFFFFFF' : '#0A000000';
  }

  private subtleDividerColor(): string {
    return this.isHudDark ? '#1FFFFFFF' : '#14000000';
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
    this.rebuildFilteredHighlightNotes();
  }

  private rebuildFilteredHighlightNotes(): void {
    const filtered: HighlightNoteRecord[] = [];
    for (let i = 0; i < this.highlightNotes.length; i++) {
      const item = this.highlightNotes[i];
      const hasNote = item.noteText.trim().length > 0;
      if (this.noteTypeFilter === 1 && !hasNote) { continue; }
      if (this.noteTypeFilter === 2 && hasNote) { continue; }
      if (this.noteColorFilter.length > 0 && item.color !== this.noteColorFilter) { continue; }
      filtered.push(item);
    }
    filtered.sort((a: HighlightNoteRecord, b: HighlightNoteRecord) => {
      if (a.chapterIndex !== b.chapterIndex) { return a.chapterIndex - b.chapterIndex; }
      if (a.startCharOffset !== b.startCharOffset) { return a.startCharOffset - b.startCharOffset; }
      return b.updatedAt - a.updatedAt;
    });
    this.filteredNotesCount = filtered.length;
    this.highlightNotesDataSource.reload(filtered);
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
              glassMode: true,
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
              glassMode: true,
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
              glassMode: true,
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
                  glassMode: true,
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
                glassMode: true,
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
                      .backgroundColor(this.quietControlBg())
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
          // 书内笔记筛选条：类型（全部 / 想法 / 仅划线）+ 5 色圆点
          Row({ space: 6 }) {
            ForEach(['全部', '想法', '仅划线'], (label: string, idx: number) => {
              Text(label)
                .fontSize(11)
                .fontWeight(this.noteTypeFilter === idx ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.noteTypeFilter === idx ? this.pal().accent : this.resolvedGlassStyle().inkSecondaryHex)
                .backgroundColor(this.noteTypeFilter === idx ? weReadAccentSoftBg(this.pal()) : this.quietControlBg())
                .border({
                  width: OMNI_SHAPES.hairlineWidth,
                  color: this.noteTypeFilter === idx ? this.pal().accent : this.subtleDividerColor(),
                })
                .borderRadius(OMNI_SHAPES.radiusPill)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .onClick(() => {
                  this.noteTypeFilter = idx;
                  this.rebuildFilteredHighlightNotes();
                })
            }, (label: string, idx: number) => `nt-${idx}`)
            Blank()
            ForEach(ANNOTATION_COLOR_OPTIONS, (opt: AnnotationColorOption) => {
              Row()
                .width(16)
                .height(16)
                .borderRadius(8)
                .backgroundColor(opt.swatchHex)
                .border({
                  width: this.noteColorFilter === opt.wireValue ? 2 : 0.5,
                  color: this.noteColorFilter === opt.wireValue ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().strokeOuterHex,
                })
                .onClick(() => {
                  this.noteColorFilter = this.noteColorFilter === opt.wireValue ? '' : opt.wireValue;
                  this.rebuildFilteredHighlightNotes();
                })
            }, (opt: AnnotationColorOption) => opt.wireValue)
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 4, bottom: 6 })

          if (this.filteredNotesCount === 0) {
            Column({ space: 4 }) {
              Text('当前筛选条件下暂无笔记')
                .fontSize(13)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            List() {
              LazyForEach(this.highlightNotesDataSource, (hl: HighlightNoteRecord, idx: number) => {
                ListItem() {
                  Column() {
                    if (idx === 0 || this.highlightNotesDataSource.getData(idx - 1).chapterIndex !== hl.chapterIndex) {
                      Text(hl.chapterTitle.length > 0 ? hl.chapterTitle : `第 ${hl.chapterIndex + 1} 章`)
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                        .padding({ left: 18, right: 18, top: 8, bottom: 2 })
                    }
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
                        if (hl.tags !== undefined && hl.tags.length > 0) {
                          Row({ space: 6 }) {
                            ForEach(hl.tags, (tag: string) => {
                              Text(`#${tag}`)
                                .fontSize(10)
                                .fontColor(this.pal().accent)
                                .backgroundColor(weReadAccentSoftBg(this.pal()))
                                .borderRadius(6)
                                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            }, (tag: string) => tag)
                          }
                        }
                        Row({ space: OMNI_SPACING.inlineRelaxed }) {
                          Text(`${resolveHighlightStyleOption(hl.style).label} · ${formatAnnotationTime(hl.updatedAt)}`)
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
                    .padding({ left: 18, right: 14, top: OMNI_SPACING.space100, bottom: OMNI_SPACING.space150 })

                    Divider()
                      .strokeWidth(OMNI_SHAPES.hairlineWidth)
                      .color(this.resolvedGlassStyle().strokeOuterHex)
                      .margin({ left: 18, right: 18 })
                  }
                  .onClick(() => {
                    this.onSelectHighlightNote(hl);
                  })
                }
              }, (hl: HighlightNoteRecord) => `${hl.id}_${hl.updatedAt}_${hl.color}_${hl.style ?? 'marker'}_${hl.noteText.length}`)
            }
            .cachedCount(6)
            .width('100%')
            .layoutWeight(1)
          }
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
  @Prop glassStyle: OmniGlassStyle | null = null;
  @Prop selectedColorWire: AnnotationColor = 'yellow';
  @Prop selectedStyleWire: HighlightStyle = 'marker';
  @Prop showStyleSelector: boolean = true;
  @Prop showCopy: boolean = true;
  @Prop showLookup: boolean = true;
  @Prop showFootnote: boolean = false;
  @Prop showDelete: boolean = false;
  @Prop existingNotePreview: string = '';
  @Prop showRangeControls: boolean = false;
  @Prop showExtendNextPage: boolean = false;
  @Prop selectedCharCount: number = 0;
  onPickColor: (color: AnnotationColor) => void = () => {};
  onPickStyle: (style: HighlightStyle) => void = () => {};
  onWriteNote: () => void = () => {};
  onLookup: () => void = () => {};
  onOpenFootnote: () => void = () => {};
  onCopyQuote: () => void = () => {};
  onDeleteExisting: () => void = () => {};
  onDismiss: () => void = () => {};
  onExpandStart: () => void = () => {};
  onShrinkStart: () => void = () => {};
  onShrinkEnd: () => void = () => {};
  onExpandEnd: () => void = () => {};
  onSelectSentence: () => void = () => {};
  onSelectParagraph: () => void = () => {};
  onExtendNextPage: () => void = () => {};

  @State private rangeExpanded: boolean = false;

  private menuBg(): string {
    return this.isDark ? '#F226272B' : '#F7FFFFFF';
  }

  private menuBorder(): string {
    return this.isDark ? '#24FFFFFF' : '#141A1918';
  }

  private inkPrimary(): string {
    return this.isDark ? '#ECEEF2' : '#1F1E1C';
  }

  private inkSecondary(): string {
    return this.isDark ? '#A9ADB7' : '#6B6862';
  }

  private chipFill(): string {
    return this.isDark ? '#1FFFFFFF' : '#F1F0EC';
  }

  private menuShadow(): ShadowOptions {
    return {
      radius: 14,
      color: this.isDark ? '#59000000' : '#1F000000',
      offsetX: 0,
      offsetY: 4,
    };
  }

  @Builder
  private actionItem(iconName: WeReadIconName, label: string, tintHex: string, onTap: () => void) {
    Column({ space: 4 }) {
      WeReadLineIcon({
        iconName: iconName,
        iconSize: 19,
        iconColor: tintHex,
        strokeWidthPx: 1.65,
      })
      Text(label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(tintHex)
        .maxLines(1)
    }
    .constraintSize({ minWidth: 50 })
    .padding({ left: 6, right: 6, top: 7, bottom: 7 })
    .borderRadius(10)
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  private styleGlyphButton(st: HighlightStyleOption) {
    Column() {
      if (st.wireValue === 'marker') {
        Stack({ alignContent: Alignment.Center }) {
          Text('A')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(normalizeHighlightStyle(this.selectedStyleWire) === 'marker' ? '#1A1918' : this.inkPrimary())
        }
        .width(18)
        .height(18)
        .borderRadius(3)
        .backgroundColor(normalizeHighlightStyle(this.selectedStyleWire) === 'marker'
          ? Color.Transparent
          : (this.isDark ? '#33E7B85D' : '#4DE7B85D'))
      } else {
        Text('A')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.inkPrimary())
        if (st.wireValue === 'underline') {
          Row()
            .width(14)
            .height(1.8)
            .borderRadius(1)
            .backgroundColor(this.inkPrimary())
            .margin({ top: 1 })
        } else {
          Shape() {
            Path({ commands: 'M0 2 C2.5 0 4.5 4 7 2 C9.5 0 11.5 4 14 2' })
              .stroke(this.inkPrimary())
              .strokeWidth(1.4)
              .strokeLineCap(LineCapStyle.Round)
              .fill(Color.Transparent)
          }
          .width(14)
          .height(4)
          .margin({ top: 1 })
        }
      }
    }
    .width(38)
    .height(38)
    .borderRadius(19)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(
      normalizeHighlightStyle(this.selectedStyleWire) === st.wireValue
        ? (st.wireValue === 'marker' ? '#E7B85D' : (this.isDark ? '#3A3C42' : '#EAECEF'))
        : this.menuBg()
    )
    .backdropBlur(20)
    .border({
      width: normalizeHighlightStyle(this.selectedStyleWire) === st.wireValue ? 1 : 0.5,
      color: normalizeHighlightStyle(this.selectedStyleWire) === st.wireValue
        ? (st.wireValue === 'marker' ? '#E7B85D' : getWeReadPalette(this.isDark).accent)
        : (this.isDark ? '#1AFFFFFF' : '#0D000000'),
    })
    .shadow({ radius: this.isDark ? 10 : 6, color: this.isDark ? '#2E000000' : '#0A000000', offsetX: 0, offsetY: 2 })
    .clip(true)
    .onClick(() => {
      this.onPickStyle(st.wireValue);
    })
  }

  @Builder
  private rangeChip(label: string, textColor: string, bgColor: string, onTap: () => void) {
    Text(label)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(textColor)
      .maxLines(1)
      .backgroundColor(bgColor)
      .borderRadius(8)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .onClick(() => {
        onTap();
      })
  }

  build() {
    Column({ space: 10 }) {
      // Tier 1: Primary iconic action bar
      Column() {
        if (this.existingNotePreview.trim().length > 0) {
          Row() {
            Text(`想法：${this.existingNotePreview.trim()}`)
              .fontSize(12)
              .fontColor(getWeReadPalette(this.isDark).accent)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.onWriteNote();
          })
          Divider()
            .color(this.menuBorder())
            .strokeWidth(0.5)
        }

        Row({ space: 2 }) {
          if (this.showCopy) {
            this.actionItem('copy', '复制', this.inkPrimary(), () => { this.onCopyQuote(); })
          }
          this.actionItem(
            'highlightNote',
            this.existingNotePreview.trim().length > 0 ? '编辑' : '写想法',
            this.inkPrimary(),
            () => { this.onWriteNote(); },
          )
          if (this.showLookup) {
            this.actionItem('search', '查词', this.inkPrimary(), () => { this.onLookup(); })
          }
          if (this.showFootnote) {
            this.actionItem('info', '脚注', this.inkPrimary(), () => { this.onOpenFootnote(); })
          }
          if (this.showDelete) {
            this.actionItem('delete', '删除', '#E5484D', () => { this.onDeleteExisting(); })
          }
          if (this.showRangeControls) {
            this.actionItem(
              'sliders',
              '范围',
              this.rangeExpanded ? getWeReadPalette(this.isDark).accent : this.inkPrimary(),
              () => { this.rangeExpanded = !this.rangeExpanded; },
            )
          }
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      }
      .alignItems(HorizontalAlign.Center)
      .borderRadius(18)
      .backgroundColor(this.menuBg())
      .backdropBlur(20)
      .border({ width: 0.5, color: this.isDark ? '#1AFFFFFF' : '#0D000000' })
      .shadow({ radius: this.isDark ? 10 : 6, color: this.isDark ? '#2E000000' : '#0A000000', offsetX: 0, offsetY: 2 })
      .clip(true)

      // Tier 2: Detached style glyph circles + color swatch capsule
      Row({ space: 10 }) {
        if (this.showStyleSelector) {
          Row({ space: 8 }) {
            ForEach(HIGHLIGHT_STYLE_OPTIONS, (st: HighlightStyleOption) => {
              this.styleGlyphButton(st)
            }, (st: HighlightStyleOption) => st.wireValue)
          }
        }

        Row({ space: 10 }) {
          ForEach(ANNOTATION_COLOR_OPTIONS, (opt: AnnotationColorOption) => {
            Stack({ alignContent: Alignment.Center }) {
              if (this.selectedColorWire === opt.wireValue) {
                WeReadLineIcon({
                  iconName: 'check',
                  iconSize: 13,
                  iconColor: opt.wireValue === 'yellow' ? '#1A1918' : '#FFFFFF',
                  strokeWidthPx: 2.2,
                })
              }
            }
            .width(22)
            .height(22)
            .borderRadius(11)
            .backgroundColor(opt.swatchHex)
            .onClick(() => {
              this.onPickColor(opt.wireValue);
            })
          }, (opt: AnnotationColorOption) => opt.wireValue)
        }
        .height(38)
        .padding({ left: 12, right: 12 })
        .borderRadius(19)
        .backgroundColor(this.menuBg())
        .backdropBlur(20)
        .border({ width: 0.5, color: this.isDark ? '#1AFFFFFF' : '#0D000000' })
        .shadow({ radius: this.isDark ? 10 : 6, color: this.isDark ? '#2E000000' : '#0A000000', offsetX: 0, offsetY: 2 })
        .clip(true)
      }
      .alignItems(VerticalAlign.Center)

      // Tier 3: Collapsible single-line range adjustment pill
      if (this.showRangeControls && this.rangeExpanded) {
        Scroll() {
          Row({ space: 6 }) {
            this.rangeChip('←起', this.inkSecondary(), this.chipFill(), () => { this.onExpandStart(); })
            this.rangeChip('起→', this.inkSecondary(), this.chipFill(), () => { this.onShrinkStart(); })
            if (this.selectedCharCount > 0) {
              Text(`${this.selectedCharCount}字`)
                .fontSize(11)
                .fontColor(this.inkSecondary())
                .maxLines(1)
                .padding({ left: 2, right: 2 })
            }
            this.rangeChip('←终', this.inkSecondary(), this.chipFill(), () => { this.onShrinkEnd(); })
            this.rangeChip('终→', this.inkSecondary(), this.chipFill(), () => { this.onExpandEnd(); })
            this.rangeChip('整句', getWeReadPalette(this.isDark).accent, this.chipFill(), () => { this.onSelectSentence(); })
            this.rangeChip('整段', getWeReadPalette(this.isDark).accent, this.chipFill(), () => { this.onSelectParagraph(); })
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .borderRadius(14)
        .backgroundColor(this.menuBg())
        .backdropBlur(20)
        .border({ width: 0.5, color: this.isDark ? '#1AFFFFFF' : '#0D000000' })
        .shadow({ radius: this.isDark ? 10 : 6, color: this.isDark ? '#2E000000' : '#0A000000', offsetX: 0, offsetY: 2 })
        .clip(true)
      }
    }
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {})
  }
}

@Component
export struct ReaderJumpBackPill {
  @Prop label: string = '';
  @Prop isDark: boolean = false;
  @Prop maxPillWidthVp: number = 200;
  @Prop glassStyle: OmniGlassStyle | null = null;
  onJumpBack: () => void = () => {};
  onDismiss: () => void = () => {};

  private effectiveGlass(): OmniGlassStyle {
    return this.glassStyle !== null
      ? this.glassStyle
      : resolveReaderGlassStyle(this.isDark ? '#1B1C20' : '#F5EFE4', this.isDark);
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.effectiveGlass(),
      radiusVp: 999,
      enableBlur: true,
      shadowRadius: 10,
    }) {
      Row({ space: 6 }) {
        Text(this.label)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.effectiveGlass().inkPrimaryHex)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
          .onClick(() => {
            this.onJumpBack();
          })

        Row()
          .width(0.5)
          .height(10)
          .backgroundColor(this.effectiveGlass().strokeOuterHex)

        Button({ type: ButtonType.Normal }) {
          WeReadLineIcon({
            iconName: 'close',
            iconSize: 12,
            iconColor: this.effectiveGlass().inkSecondaryHex,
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
      .padding({ left: 11, right: 7, top: 4, bottom: 4 })
      .alignItems(VerticalAlign.Center)
    }
  }
}

const PRESET_NOTE_TAGS: string[] = ['金句', '观点', '疑问', '人物', '待查'];

@Component
export struct WeReadAnnotationNoteDialog {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop isDark: boolean = false;
  @Prop quoteText: string = '';
  @Prop initialNoteText: string = '';
  @Prop initialColorWire: AnnotationColor = 'yellow';
  @Prop initialStyleWire: HighlightStyle = 'marker';
  @Prop initialTags: string[] = [];
  @Prop showDelete: boolean = false;
  onDismiss: () => void = () => {};
  onConfirm: (noteText: string, color: AnnotationColor) => void = () => {};
  onConfirmFull: ((noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => void) | null = null;
  onDelete: () => void = () => {};

  @State private draftNote: string = '';
  @State private draftColor: AnnotationColor = 'yellow';
  @State private draftStyle: HighlightStyle = 'marker';
  @State private selectedTags: string[] = [];

  aboutToAppear(): void {
    this.draftNote = this.initialNoteText;
    this.draftColor = normalizeAnnotationColor(this.initialColorWire);
    this.draftStyle = normalizeHighlightStyle(this.initialStyleWire);
    this.selectedTags = normalizeHighlightTags(this.initialTags);
  }

  private toggleTag(tag: string): void {
    if (this.selectedTags.includes(tag)) {
      this.selectedTags = this.selectedTags.filter((item: string) => item !== tag);
    } else {
      const next = this.selectedTags.slice();
      next.push(tag);
      this.selectedTags = normalizeHighlightTags(next);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#4D000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(getWeReadPalette(this.isDark).hairline)

        Row() {
          Text(this.initialNoteText.trim().length === 0 ? '写想法' : '编辑想法')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .layoutWeight(1)
          if (this.showDelete) {
            Text('删除')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#E5484D')
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                this.onDelete();
              })
          }
        }
        .width('100%')

        Row({ space: 8 }) {
          Row()
            .width(3)
            .height(38)
            .borderRadius(1.5)
            .backgroundColor(resolveAnnotationColorOption(this.draftColor).swatchHex)
          Text(this.quoteText)
            .fontSize(13)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding(10)
        .borderRadius(10)
        .backgroundColor(getWeReadPalette(this.isDark).controlBg)

        Row({ space: 8 }) {
          ForEach(HIGHLIGHT_STYLE_OPTIONS, (st: HighlightStyleOption) => {
            Text(st.label)
              .fontSize(12)
              .fontWeight(this.draftStyle === st.wireValue ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.draftStyle === st.wireValue
                ? getWeReadPalette(this.isDark).accent
                : getWeReadPalette(this.isDark).secondaryText)
              .backgroundColor(this.draftStyle === st.wireValue
                ? weReadAccentSoftBg(getWeReadPalette(this.isDark))
                : getWeReadPalette(this.isDark).controlBg)
              .borderRadius(8)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .onClick(() => {
                this.draftStyle = st.wireValue;
              })
          }, (st: HighlightStyleOption) => st.wireValue)

          Blank()

          ForEach(ANNOTATION_COLOR_OPTIONS, (opt: AnnotationColorOption) => {
            Row()
              .width(22)
              .height(22)
              .borderRadius(11)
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

        Row({ space: 6 }) {
          Text('标签')
            .fontSize(12)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
          ForEach(PRESET_NOTE_TAGS, (tag: string) => {
            Text(`#${tag}`)
              .fontSize(11)
              .fontWeight(this.selectedTags.includes(tag) ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.selectedTags.includes(tag)
                ? getWeReadPalette(this.isDark).accent
                : getWeReadPalette(this.isDark).secondaryText)
              .backgroundColor(this.selectedTags.includes(tag)
                ? weReadAccentSoftBg(getWeReadPalette(this.isDark))
                : getWeReadPalette(this.isDark).controlBg)
              .borderRadius(10)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .onClick(() => {
                this.toggleTag(tag);
              })
          }, (tag: string) => tag)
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
          Text(`${this.draftNote.trim().length} 字`)
            .fontSize(11)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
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
              const trimmed = this.draftNote.trim();
              if (this.onConfirmFull !== null) {
                this.onConfirmFull(trimmed, this.draftColor, this.draftStyle, this.selectedTags);
              } else {
                this.onConfirm(trimmed, this.draftColor);
              }
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 12, bottom: Math.max(18, this.bottomSafeAreaVp + 12) })
      .backgroundColor(getWeReadPalette(this.isDark).surface)
      .borderRadius({ topLeft: 20, topRight: 20 })
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: -4 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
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
