import { HighlightNoteRecord, normalizeHighlightTags } from 'core_model';
import { PdfPageLayoutMode } from 'engine_reader';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import {
  WEREAD_DARK_PALETTE,
  WEREAD_LIGHT_PALETTE,
  WEREAD_TOKENS,
  WeReadCapsuleSlider,
  WeReadPalette,
  WeReadPillSearchBar,
  WeReadSheetDragHandle,
  weReadAccentSoftBg,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { resolveAnnotationColorOption } from './ReaderAnnotationSupport';

export type PdfHudPanel = 'NONE' | 'PROGRESS' | 'LAYOUT' | 'DISPLAY' | 'NOTES';
export type PdfDisplayFilter = 'normal' | 'eye_care' | 'night';

@Component
export struct PdfCapsuleOptionPill {
  @Prop label: string = '';
  @Prop iconName: WeReadIconName | '' = '';
  @Prop selected: boolean = false;
  @Prop isDark: boolean = false;
  onTap: () => void = () => {};

  private pal(): WeReadPalette {
    return this.isDark ? WEREAD_DARK_PALETTE : WEREAD_LIGHT_PALETTE;
  }

  build() {
    Row() {
      if (this.iconName !== '') {
        WeReadLineIcon({
          iconName: this.iconName,
          iconSize: 16,
          iconColor: this.selected ? this.pal().accent : this.pal().primaryText,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      } else {
        Text(this.label)
          .fontSize(13)
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.selected ? this.pal().accent : this.pal().primaryText)
          .maxLines(1)
      }
    }
    .height(36)
    .padding({ left: 14, right: 14 })
    .borderRadius(WEREAD_TOKENS.radiusPill)
    .backgroundColor(this.selected ? weReadAccentSoftBg(this.pal()) : this.pal().controlBg)
    .border({
      width: WEREAD_TOKENS.hairlineBorderWidth,
      color: this.selected ? this.pal().accent : weReadSubtleBorder(this.pal()),
    })
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct PdfReaderHudOverlay {
  @Prop bookTitle: string = '';
  @Prop currentPageIndex: number = 0;
  @Prop totalPages: number = 1;
  @Prop zoomScale: number = 1.0;
  @Prop layoutMode: PdfPageLayoutMode = 'SINGLE';
  @Prop isFitWidthActive: boolean = true;
  @Prop activePanel: PdfHudPanel = 'NONE';
  @Prop displayFilter: PdfDisplayFilter = 'normal';
  @Prop windowBrightness: number = 0.55;
  @Prop scrubPageNumber: number = 1;
  @Prop isScrubbingPage: boolean = false;
  @Prop showSearchBar: boolean = false;
  @Prop searchInput: string = '';
  @Prop searchMatchCount: number = 0;
  @Prop currentMatchDisplayIndex: number = 0;
  @Prop topSafeAreaVp: number = 0;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop pdfNotes: HighlightNoteRecord[] = [];
  @State private notesCurrentPageOnly: boolean = false;

  onBack: () => void = () => {};
  onToggleSearchBar: () => void = () => {};
  onSearchInputChange: (val: string) => void = () => {};
  onSearchSubmit: () => void = () => {};
  onPreviousSearchMatch: () => void = () => {};
  onNextSearchMatch: () => void = () => {};
  onCloseSearchBar: () => void = () => {};
  onDismissHudOrPanel: () => void = () => {};
  onScrubChange: (raw: number) => void = () => {};
  onScrubCommit: (raw: number) => void = () => {};
  onPreviousPage: () => void = () => {};
  onNextPage: () => void = () => {};
  onZoomOut: () => void = () => {};
  onZoomIn: () => void = () => {};
  onResetZoom: () => void = () => {};
  onSetLayoutMode: (mode: PdfPageLayoutMode) => void = () => {};
  onBrightnessChange: (val: number) => void = () => {};
  onSelectDisplayFilter: (filter: PdfDisplayFilter) => void = () => {};
  onTogglePanel: (panel: PdfHudPanel) => void = () => {};
  onAddNoteForCurrentPage: () => void = () => {};
  onJumpToNotePage: (pageIndex: number) => void = () => {};
  onEditPdfNote: (note: HighlightNoteRecord) => void = () => {};
  onDeletePdfNote: (note: HighlightNoteRecord) => void = () => {};

  private activePdfNotes(): HighlightNoteRecord[] {
    const list: HighlightNoteRecord[] = [];
    for (let i = 0; i < this.pdfNotes.length; i++) {
      if (!this.pdfNotes[i].deleted) { list.push(this.pdfNotes[i]); }
    }
    list.sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => a.chapterIndex - b.chapterIndex);
    return list;
  }

  private currentPagePdfNotes(): HighlightNoteRecord[] {
    const all = this.activePdfNotes();
    const out: HighlightNoteRecord[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].chapterIndex === this.currentPageIndex) { out.push(all[i]); }
    }
    return out;
  }

  private visiblePdfNotes(): HighlightNoteRecord[] {
    return this.notesCurrentPageOnly ? this.currentPagePdfNotes() : this.activePdfNotes();
  }

  private pal(): WeReadPalette {
    return this.displayFilter === 'night' ? WEREAD_DARK_PALETTE : WEREAD_LIGHT_PALETTE;
  }

  @Builder
  private buildHudActionItem(icon: WeReadIconName, label: string, selected: boolean, onTap: () => void) {
    Column({ space: 3 }) {
      WeReadLineIcon({
        iconName: icon,
        iconSize: 21,
        iconColor: selected ? this.pal().accent : this.pal().primaryText,
        strokeWidthPx: 1.65,
      })
      Text(label)
        .fontSize(11)
        .fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(selected ? this.pal().accent : this.pal().secondaryText)
        .maxLines(1)
    }
    .padding({ left: 20, right: 20, top: 6, bottom: 6 })
    .borderRadius(10)
    .onClick(() => {
      onTap();
    })
  }

  build() {
    Column() {
      // Top Bar
      Column() {
        Row({ space: 6 }) {
          Row() {
            WeReadLineIcon({
              iconName: 'back',
              iconSize: 21,
              iconColor: this.pal().primaryText,
              strokeWidthPx: 1.75,
            })
          }
          .width(40)
          .height(40)
          .borderRadius(20)
          .justifyContent(FlexAlign.Center)
          .accessibilityText('返回书架')
          .onClick(() => {
            this.onBack();
          })

          Column({ space: 1 }) {
            Text(this.bookTitle)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().primaryText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(
              `第 ${this.currentPageIndex + 1}/${this.totalPages} 页 · ${Math.min(100, Math.max(0, Math.round(((this.currentPageIndex + 1) / Math.max(1, this.totalPages)) * 100)))}%`
            )
              .fontSize(11)
              .fontColor(this.pal().secondaryText)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            WeReadLineIcon({
              iconName: 'search',
              iconSize: 20,
              iconColor: this.showSearchBar ? this.pal().accent : this.pal().primaryText,
              strokeWidthPx: 1.7,
            })
          }
          .width(40)
          .height(40)
          .borderRadius(20)
          .justifyContent(FlexAlign.Center)
          .accessibilityText('搜索 PDF')
          .onClick(() => {
            this.onToggleSearchBar();
          })
        }
        .width('100%')
        .height(54)
        .padding({ left: 10, right: 10 })

        if (this.showSearchBar) {
          Row()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.pal().hairline)
          Row({ space: 8 }) {
            Column() {
              WeReadPillSearchBar({
                query: this.searchInput,
                placeholder: '搜索 PDF 正文关键词',
                isDark: this.pal().isDark,
                onQueryChange: (val: string) => {
                  this.onSearchInputChange(val);
                },
                onSubmit: () => {
                  this.onSearchSubmit();
                },
              })
            }
            .layoutWeight(1)

            if (this.searchMatchCount > 0) {
              Text(`${this.currentMatchDisplayIndex + 1}/${this.searchMatchCount}`)
                .fontSize(12)
                .fontColor(this.pal().secondaryText)
              Row() {
                WeReadLineIcon({
                  iconName: 'chevronUp',
                  iconSize: 15,
                  iconColor: this.pal().primaryText,
                })
              }
              .width(32)
              .height(32)
              .borderRadius(16)
              .backgroundColor(this.pal().controlBg)
              .justifyContent(FlexAlign.Center)
              .onClick(() => {
                this.onPreviousSearchMatch();
              })

              Row() {
                WeReadLineIcon({
                  iconName: 'chevronDown',
                  iconSize: 15,
                  iconColor: this.pal().primaryText,
                })
              }
              .width(32)
              .height(32)
              .borderRadius(16)
              .backgroundColor(this.pal().controlBg)
              .justifyContent(FlexAlign.Center)
              .onClick(() => {
                this.onNextSearchMatch();
              })
            }

            Row() {
              WeReadLineIcon({
                iconName: 'close',
                iconSize: 15,
                iconColor: this.pal().secondaryText,
              })
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.pal().controlBg)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.onCloseSearchBar();
            })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        }

        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor(this.pal().hairline)
      }
      .width('100%')
      .padding({ top: this.topSafeAreaVp })
      .backgroundColor(this.pal().surface)
      .onClick(() => {})

      Blank()
        .layoutWeight(1)
        .width('100%')
        .onClick(() => {
          this.onDismissHudOrPanel();
        })

      // Active Sub-Panel (PROGRESS / LAYOUT / DISPLAY) + Bottom Icon Bar
      Column() {
        if (this.activePanel === 'PROGRESS') {
          Column({ space: 14 }) {
            Row()
              .width('100%')
              .height(WEREAD_TOKENS.hairlineBorderWidth)
              .backgroundColor(weReadSubtleBorder(this.pal()))
            WeReadSheetDragHandle({ isDark: this.pal().isDark })
            Row() {
              Text(
                `页码定位 · 第 ${this.isScrubbingPage ? this.scrubPageNumber : this.currentPageIndex + 1} / ${this.totalPages} 页`
              )
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().primaryText)
              Blank()
              Text(
                `${Math.min(100, Math.max(0, Math.round(((this.isScrubbingPage ? this.scrubPageNumber : this.currentPageIndex + 1) / Math.max(1, this.totalPages)) * 100)))}%`
              )
                .fontSize(12)
                .fontColor(this.pal().secondaryText)
            }
            .width('100%')

            WeReadCapsuleSlider({
              value: this.isScrubbingPage ? this.scrubPageNumber : this.currentPageIndex + 1,
              minValue: 1,
              maxValue: Math.max(1, this.totalPages),
              centerPillText: `${this.isScrubbingPage ? this.scrubPageNumber : this.currentPageIndex + 1}页`,
              isDark: this.pal().isDark,
              onChange: (raw: number) => {
                this.onScrubChange(raw);
              },
              onCommit: (raw: number) => {
                this.onScrubCommit(raw);
              },
            })
            Row() {
              PdfCapsuleOptionPill({
                label: '上一页',
                selected: false,
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onPreviousPage();
                },
              })
              Blank()
              PdfCapsuleOptionPill({
                label: '下一页',
                selected: false,
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onNextPage();
                },
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 18, right: 18, bottom: 16 })
          .backgroundColor(this.pal().surface)
          .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet })
          .onClick(() => {})
        } else if (this.activePanel === 'LAYOUT') {
          Column({ space: 14 }) {
            Row()
              .width('100%')
              .height(WEREAD_TOKENS.hairlineBorderWidth)
              .backgroundColor(weReadSubtleBorder(this.pal()))
            WeReadSheetDragHandle({ isDark: this.pal().isDark })
            Row({ space: 10 }) {
              Text('缩放')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
                .width(42)
              PdfCapsuleOptionPill({
                iconName: 'minus',
                selected: false,
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onZoomOut();
                },
              })
              PdfCapsuleOptionPill({
                label: `${Math.round(this.zoomScale * 100)}%`,
                selected: !this.isFitWidthActive,
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onResetZoom();
                },
              })
              PdfCapsuleOptionPill({
                iconName: 'plus',
                selected: false,
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onZoomIn();
                },
              })
              PdfCapsuleOptionPill({
                label: '适合宽度',
                selected: this.isFitWidthActive,
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onResetZoom();
                },
              })
            }
            .width('100%')

            Row({ space: 10 }) {
              Text('版面')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
                .width(42)
              PdfCapsuleOptionPill({
                label: '单页排版',
                selected: this.layoutMode === 'SINGLE',
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onSetLayoutMode('SINGLE');
                },
              })
              PdfCapsuleOptionPill({
                label: '双页对开',
                selected: this.layoutMode === 'DOUBLE',
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onSetLayoutMode('DOUBLE');
                },
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 4, bottom: 16 })
          .backgroundColor(this.pal().surface)
          .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet })
          .onClick(() => {})
        } else if (this.activePanel === 'DISPLAY') {
          Column({ space: 14 }) {
            Row()
              .width('100%')
              .height(WEREAD_TOKENS.hairlineBorderWidth)
              .backgroundColor(weReadSubtleBorder(this.pal()))
            WeReadSheetDragHandle({ isDark: this.pal().isDark })
            WeReadCapsuleSlider({
              value: this.windowBrightness,
              minValue: 0.1,
              maxValue: 1.0,
              leftIcon: 'sunDim',
              rightIcon: 'sun',
              isDark: this.pal().isDark,
              onChange: (val: number) => {
                this.onBrightnessChange(val);
              },
              onLeftClick: () => {
                this.onBrightnessChange(this.windowBrightness - 0.1);
              },
              onRightClick: () => {
                this.onBrightnessChange(this.windowBrightness + 0.1);
              },
            })
            Row({ space: 10 }) {
              PdfCapsuleOptionPill({
                label: '默认',
                selected: this.displayFilter === 'normal',
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onSelectDisplayFilter('normal');
                },
              })
              PdfCapsuleOptionPill({
                label: '护眼',
                selected: this.displayFilter === 'eye_care',
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onSelectDisplayFilter('eye_care');
                },
              })
              PdfCapsuleOptionPill({
                label: '夜间',
                selected: this.displayFilter === 'night',
                isDark: this.pal().isDark,
                onTap: () => {
                  this.onSelectDisplayFilter('night');
                },
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 4, bottom: 16 })
          .backgroundColor(this.pal().surface)
          .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet })
          .onClick(() => {})
        } else if (this.activePanel === 'NOTES') {
          Column({ space: 10 }) {
            Row()
              .width('100%')
              .height(WEREAD_TOKENS.hairlineBorderWidth)
              .backgroundColor(weReadSubtleBorder(this.pal()))
            WeReadSheetDragHandle({ isDark: this.pal().isDark })
            Row({ space: 8 }) {
              Text(`PDF 批注 (${this.activePdfNotes().length})`)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal().primaryText)
              Blank()
              Text(`+ 批注第 ${this.currentPageIndex + 1} 页`)
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(Color.White)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(WEREAD_TOKENS.radiusPill)
                .backgroundColor(this.pal().accent)
                .onClick(() => { this.onAddNoteForCurrentPage(); })
            }
            .width('100%')

            Row({ space: 8 }) {
              PdfCapsuleOptionPill({
                label: `全部 (${this.activePdfNotes().length})`,
                selected: !this.notesCurrentPageOnly,
                isDark: this.pal().isDark,
                onTap: () => { this.notesCurrentPageOnly = false; },
              })
              PdfCapsuleOptionPill({
                label: `当前页 (${this.currentPagePdfNotes().length})`,
                selected: this.notesCurrentPageOnly,
                isDark: this.pal().isDark,
                onTap: () => { this.notesCurrentPageOnly = true; },
              })
            }
            .width('100%')

            if (this.visiblePdfNotes().length === 0) {
              Text(this.notesCurrentPageOnly ? '当前页暂无批注，点击右上角添加' : '暂无 PDF 批注，点击右上角记录本页想法')
                .fontSize(12)
                .fontColor(this.pal().secondaryText)
                .padding({ top: 18, bottom: 18 })
            } else {
              List({ space: 8 }) {
                ForEach(this.visiblePdfNotes(), (note: HighlightNoteRecord) => {
                  ListItem() {
                    Column({ space: 4 }) {
                      Row({ space: 6 }) {
                        Column()
                          .width(8)
                          .height(8)
                          .borderRadius(4)
                          .backgroundColor(resolveAnnotationColorOption(note.color).swatchHex)
                        Text(`第 ${note.chapterIndex + 1} 页`)
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.pal().accent)
                        if (normalizeHighlightTags(note.tags).length > 0) {
                          Text(normalizeHighlightTags(note.tags).map((t: string) => `#${t}`).join(' '))
                            .fontSize(10)
                            .fontColor(this.pal().secondaryText)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        } else {
                          Blank()
                        }
                        Text('编辑')
                          .fontSize(11)
                          .fontColor(this.pal().secondaryText)
                          .padding({ left: 4, right: 4 })
                          .onClick(() => { this.onEditPdfNote(note); })
                        Text('删除')
                          .fontSize(11)
                          .fontColor('#D9534F')
                          .padding({ left: 4, right: 4 })
                          .onClick(() => { this.onDeletePdfNote(note); })
                      }
                      .width('100%')
                      Text(note.noteText.trim().length > 0 ? note.noteText : note.quoteText)
                        .fontSize(13)
                        .fontColor(this.pal().primaryText)
                        .maxLines(3)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                    .width('100%')
                    .padding(10)
                    .borderRadius(10)
                    .backgroundColor(this.pal().controlBg)
                    .border({ width: 0.5, color: weReadSubtleBorder(this.pal()) })
                    .onClick(() => { this.onJumpToNotePage(note.chapterIndex); })
                  }
                }, (note: HighlightNoteRecord) => `${note.id}_${note.updatedAt}`)
              }
              .width('100%')
              .constraintSize({ maxHeight: 240 })
            }
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 4, bottom: 14 })
          .backgroundColor(this.pal().surface)
          .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet })
          .onClick(() => {})
        }

        // Bottom HUD bar
        Column() {
          Row()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.pal().hairline)
          Row() {
            this.buildHudActionItem('progress', '进度', this.activePanel === 'PROGRESS', () => {
              this.onTogglePanel('PROGRESS');
            })
            this.buildHudActionItem('typography', '版面', this.activePanel === 'LAYOUT', () => {
              this.onTogglePanel('LAYOUT');
            })
            this.buildHudActionItem(
              this.displayFilter === 'night' ? 'sun' : 'theme',
              '显示',
              this.activePanel === 'DISPLAY',
              () => {
                this.onTogglePanel('DISPLAY');
              }
            )
            this.buildHudActionItem('highlightNote', '批注', this.activePanel === 'NOTES', () => {
              this.onTogglePanel('NOTES');
            })
          }
          .width('100%')
          .height(58)
          .justifyContent(FlexAlign.SpaceEvenly)
        }
        .width('100%')
        .padding({ bottom: this.bottomSafeAreaVp })
        .backgroundColor(this.pal().surface)
        .onClick(() => {})
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}
