import { BookSearchHit } from 'engine_reader';
import { BasicDataSource } from '../common/BasicDataSource';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSurface } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPillSearchBar,
  WeReadPrimaryPillButton,
  WeReadSheetDragHandle,
  getWeReadPalette,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { LookupDefinition, LookupResult } from './ReaderLookupService';

@Component
export struct HudBookSearchSheet {
  @Prop isHudDark: boolean = false;
  @Prop isSidePane: boolean = false;
  @Prop glassStyle: OmniGlassStyle | null = null;
  @Prop searchQuery: string = '';
  @Prop @Watch('onSearchResultsChanged') searchResults: BookSearchHit[] = [];
  @Prop isSearching: boolean = false;
  @Prop hasSearched: boolean = false;

  onSearchQueryChange: (query: string) => void = () => {};
  onExecuteSearch: (query: string) => void = () => {};
  onSelectSearchHit: (hit: BookSearchHit) => void = () => {};

  private readonly searchResultsDataSource: BasicDataSource<BookSearchHit> = new BasicDataSource<BookSearchHit>();

  aboutToAppear(): void {
    this.searchResultsDataSource.reload(this.searchResults);
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  private resolvedGlassStyle(): OmniGlassStyle {
    return this.glassStyle !== null
      ? this.glassStyle
      : resolveReaderGlassStyle(this.isHudDark ? '#1B1C20' : '#F5EFE4', this.isHudDark);
  }

  private onSearchResultsChanged(): void {
    this.searchResultsDataSource.reload(this.searchResults);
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
            WeReadPillSearchBar({
              query: this.searchQuery,
              placeholder: '搜索书中内容',
              isDark: this.isHudDark,
              glassMode: true,
              onQueryChange: (val: string) => {
                this.onSearchQueryChange(val);
              },
              onSubmit: () => {
                this.onExecuteSearch(this.searchQuery);
              },
            })
          }
          .layoutWeight(1)

          WeReadPrimaryPillButton({
            label: '搜索',
            isDark: this.isHudDark,
            buttonId: 'hud_search_submit',
            onTap: () => {
              this.onExecuteSearch(this.searchQuery);
            },
          })
        }
        .width('100%')
        .padding({
          left: OMNI_SPACING.insetDefault,
          right: OMNI_SPACING.insetDefault,
          top: this.isSidePane ? OMNI_SPACING.insetDefault : OMNI_SPACING.space050,
        })

        Text(
          this.isSearching
            ? '正在全文检索…'
            : (!this.hasSearched && this.searchQuery.trim().length === 0
              ? '输入关键词搜索全书章节'
              : (this.hasSearched && this.searchResults.length === 0
                ? '未找到匹配内容'
                : (this.searchResults.length >= 500 ? '已显示前 500 处结果' : `共 ${this.searchResults.length} 处结果`)))
        )
          .fontSize(12)
          .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
          .width('100%')
          .padding({
            left: OMNI_SPACING.insetDefault,
            right: OMNI_SPACING.insetDefault,
            top: OMNI_SPACING.space100,
            bottom: OMNI_SPACING.space100,
          })

        Divider()
          .strokeWidth(OMNI_SHAPES.hairlineWidth)
          .color(this.resolvedGlassStyle().strokeOuterHex)

        if (this.searchResults.length === 0) {
          Column() {
            Text(
              this.isSearching
                ? '正在搜索…'
                : (this.hasSearched ? '未找到匹配内容' : '支持中英文全文搜索与跳转')
            )
              .fontSize(13)
              .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          List() {
            LazyForEach(this.searchResultsDataSource, (hit: BookSearchHit, idx: number) => {
              ListItem() {
                Column() {
                  if (idx === 0 || (idx > 0 && idx - 1 < this.searchResults.length && this.searchResults[idx - 1].chapterIndex !== hit.chapterIndex)) {
                    Text(hit.chapterTitle)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                      .width('100%')
                      .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 6, bottom: 6 })
                      .backgroundColor(this.pal().controlBg)
                  }
                  Text() {
                    Span(hit.snippet.slice(0, Math.max(0, Math.min(hit.matchStart, hit.snippet.length))))
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    Span(
                      hit.snippet.slice(
                        Math.max(0, Math.min(hit.matchStart, hit.snippet.length)),
                        Math.max(0, Math.min(hit.matchStart + hit.matchLength, hit.snippet.length))
                      )
                    )
                      .fontColor(this.pal().accent)
                      .fontWeight(FontWeight.Bold)
                    Span(
                      hit.snippet.slice(
                        Math.max(0, Math.min(hit.matchStart + hit.matchLength, hit.snippet.length))
                      )
                    )
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                  }
                  .fontSize(14)
                  .lineHeight(20)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: OMNI_SPACING.space150, bottom: OMNI_SPACING.space150 })

                  Divider()
                    .strokeWidth(OMNI_SHAPES.hairlineWidth)
                    .color(this.resolvedGlassStyle().strokeOuterHex)
                    .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })
                }
                .width('100%')
                .onClick(() => {
                  this.onSelectSearchHit(hit);
                })
              }
            }, (hit: BookSearchHit, idx: number) => `${hit.chapterIndex}_${hit.charOffset}_${idx}`)
          }
          .cachedCount(6)
          .width('100%')
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height(this.isSidePane ? '100%' : 410)
      .onClick(() => {})
    }
  }
}

@Component
export struct WeReadLookupSheet {
  @Prop isDark: boolean = false;
  @Prop result: LookupResult;
  onSaveToNote: () => void = () => {};
  onCopyDefinition: () => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(this.result.normalizedQuery.length > 0 ? this.result.normalizedQuery : this.result.rawQuery)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text(this.result.source === 'online' ? '在线查询' : '离线释义')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(getWeReadPalette(this.isDark).accent)
            .backgroundColor('#141B88EE')
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })

          Button({ type: ButtonType.Normal }) {
            WeReadLineIcon({
              iconName: 'close',
              iconSize: 16,
              iconColor: getWeReadPalette(this.isDark).secondaryText,
            })
          }
            .width(28)
            .height(28)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')

        Divider().strokeWidth(0.5).color(getWeReadPalette(this.isDark).hairline)

        if (this.result.definitions.length === 0) {
          Text(this.result.summary)
            .fontSize(14)
            .fontColor(getWeReadPalette(this.isDark).secondaryText)
            .width('100%')
        } else {
          Column({ space: 8 }) {
            ForEach(this.result.definitions, (def: LookupDefinition, idx: number) => {
              Row({ space: 8 }) {
                if (def.partOfSpeech.length > 0) {
                  Text(def.partOfSpeech)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(getWeReadPalette(this.isDark).accent)
                }
                Text(def.meaning)
                  .fontSize(14)
                  .fontColor(getWeReadPalette(this.isDark).primaryText)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }, (_def: LookupDefinition, idx: number) => `def_${idx}`)
          }
          .width('100%')
        }

        Row({ space: 10 }) {
          Button('复制释义')
            .type(ButtonType.Normal)
            .height(38)
            .borderRadius(10)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(getWeReadPalette(this.isDark).primaryText)
            .backgroundColor(getWeReadPalette(this.isDark).controlBg)
            .layoutWeight(1)
            .onClick(() => {
              this.onCopyDefinition();
            })

          Button('记入笔记')
            .type(ButtonType.Normal)
            .height(38)
            .borderRadius(10)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(getWeReadPalette(this.isDark).accent)
            .layoutWeight(1)
            .onClick(() => {
              this.onSaveToNote();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 18, bottom: 24 })
      .backgroundColor(getWeReadPalette(this.isDark).surface)
      .borderRadius({ topLeft: 20, topRight: 20 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}
