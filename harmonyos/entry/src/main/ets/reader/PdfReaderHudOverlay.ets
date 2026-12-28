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

export type PdfHudPanel = 'NONE' | 'PROGRESS' | 'LAYOUT' | 'DISPLAY';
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
