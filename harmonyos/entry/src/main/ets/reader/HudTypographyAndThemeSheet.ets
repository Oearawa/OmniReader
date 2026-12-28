import {
  CustomFontRecord,
  CustomThemeRecord,
  previewChapterAtFraction,
} from 'core_model';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import {
  OmniGlassSurface,
  OmniGroupedCard,
  OmniMorphingPillTabs,
  OmniPressable,
  OmniSlidingNumber,
} from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  BUILT_IN_EDITORIAL_PRESET_THEMES,
  isBuiltInPresetThemeId,
} from './ReaderThemePresets';
import {
  SegmentedPillOption,
  WEREAD_TOKENS,
  WeReadCapsuleSlider,
  WeReadPalette,
  WeReadSegmentedPillControl,
  WeReadSheetDragHandle,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadAccentSoftBg,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { ReaderHudTocItem } from './HudTocAndNotesSheet';

export type ReaderTypographySubPanel = 'NONE' | 'FONT_FAMILY' | 'INDENT_AND_SPACING' | 'PAGE_TURN_OR_FLOW';

export interface ReaderHudPageTurnOption {
  wireValue: string;
  label: string;
  selected: boolean;
}

interface CharsetOptionItem {
  label: string;
  wire: string | null;
}

const CHARSET_PICKER_OPTIONS: CharsetOptionItem[] = [
  { label: '自动检测', wire: null },
  { label: 'UTF-8', wire: 'UTF-8' },
  { label: 'GB18030', wire: 'GB18030' },
  { label: 'Big5', wire: 'Big5' },
  { label: 'UTF-16LE', wire: 'UTF-16LE' },
  { label: 'UTF-16BE', wire: 'UTF-16BE' },
];

interface ThemeSwatchOption {
  wire: string;
  label: string;
  fillHex: string;
  textHex: string;
}

const THEME_SWATCH_OPTIONS: ThemeSwatchOption[] = [
  { wire: 'light', label: '浅色', fillHex: '#FFFFFF', textHex: '#1E1B16' },
  { wire: 'sepia', label: '护眼', fillHex: '#F5EFE4', textHex: '#2C2416' },
  { wire: 'green', label: '浅绿', fillHex: '#CBE6CE', textHex: '#1F3322' },
  { wire: 'dark', label: '深色', fillHex: '#191A1C', textHex: '#D0D4DA' },
];

interface FontFamilyOption {
  wire: string;
  label: string;
}

const FONT_FAMILY_OPTIONS: FontFamilyOption[] = [
  { wire: 'system', label: '系统' },
  { wire: 'serif', label: '宋体' },
  { wire: 'kai', label: '楷体' },
  { wire: 'book', label: '原书' },
];

const PARAGRAPH_SPACING_VALUES: number[] = [0.3, 0.5, 0.8];

@Component
export struct HudProgressSheet {
  @Prop isHudDark: boolean = false;
  @Prop isSidePane: boolean = false;
  @Prop maxHeightVp: number = 480;
  @Prop glassStyle: OmniGlassStyle | null = null;
  @Prop chapterTitle: string = '';
  @Prop @Watch('onProgressChanged') progressRatio: number = 0;
  @Prop pageIndicatorText: string = '';
  @Prop canPrevChapter: boolean = false;
  @Prop canNextChapter: boolean = false;
  @Prop tocItems: ReaderHudTocItem[] = [];

  onPrevChapter: () => void = () => {};
  onNextChapter: () => void = () => {};
  onScrubProgressFraction: (fraction: number) => void = () => {};

  @State private draftProgressFraction: number = 0;
  @State private isScrubbingProgress: boolean = false;
  @State private previewChapterTitle: string = '';

  aboutToAppear(): void {
    this.draftProgressFraction = Math.max(0, Math.min(1, this.progressRatio));
    this.updateProgressPreview(this.draftProgressFraction);
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  private resolvedGlassStyle(): OmniGlassStyle {
    return this.glassStyle !== null
      ? this.glassStyle
      : resolveReaderGlassStyle(this.isHudDark ? '#1B1C20' : '#F5EFE4', this.isHudDark);
  }

  private onProgressChanged(): void {
    if (!this.isScrubbingProgress) {
      this.draftProgressFraction = Math.max(0, Math.min(1, this.progressRatio));
      this.updateProgressPreview(this.draftProgressFraction);
    }
  }

  private updateProgressPreview(fraction: number): void {
    const titles: string[] = [];
    for (let i = 0; i < this.tocItems.length; i++) {
      titles.push(this.tocItems[i].title);
    }
    const info = previewChapterAtFraction(
      titles,
      fraction,
      this.chapterTitle.length > 0 ? this.chapterTitle : '阅读进度',
    );
    this.previewChapterTitle = info.chapterTitle;
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.resolvedGlassStyle(),
      radiusVp: OMNI_SHAPES.radiusSheet,
      enableBlur: true,
      shadowRadius: 14,
    }) {
      Column({ space: OMNI_SPACING.stackCard }) {
        if (!this.isSidePane) {
          WeReadSheetDragHandle({ isDark: this.isHudDark })
        }

        if (this.isScrubbingProgress) {
          Row({ space: OMNI_SPACING.inlineDefault }) {
            Text(this.previewChapterTitle.length > 0 ? this.previewChapterTitle : (this.chapterTitle.length > 0 ? this.chapterTitle : '阅读进度'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 220 })
            OmniSlidingNumber({
              valueText: `${Math.round(this.draftProgressFraction * 100)}%`,
              textColor: '#E6FFFFFF',
              fontSizeVp: 12,
              weight: FontWeight.Bold,
            })
          }
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .backgroundColor(this.pal().accent)
          .borderRadius(14)
          .shadow({ radius: 8, color: '#33000000', offsetX: 0, offsetY: 2 })
        }

        Row({ space: OMNI_SPACING.inlineDefault }) {
          Text(
            this.isScrubbingProgress && this.previewChapterTitle.length > 0
              ? this.previewChapterTitle
              : (this.chapterTitle.length > 0 ? this.chapterTitle : '阅读进度')
          )
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.isScrubbingProgress) {
            OmniSlidingNumber({
              valueText: `${Math.round(this.draftProgressFraction * 100)}%`,
              textColor: this.resolvedGlassStyle().inkSecondaryHex,
              fontSizeVp: 12,
              weight: FontWeight.Medium,
            })
          } else {
            Row({ space: OMNI_SPACING.inlineTight }) {
              if (this.pageIndicatorText.length > 0) {
                Text(this.pageIndicatorText)
                  .fontSize(12)
                  .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
              }
              OmniSlidingNumber({
                valueText: `${Math.round(this.draftProgressFraction * 100)}%`,
                textColor: this.resolvedGlassStyle().inkPrimaryHex,
                fontSizeVp: 13,
                weight: FontWeight.Medium,
              })
            }
          }
        }
        .width('100%')

        OmniGroupedCard({
          isDark: this.isHudDark,
          paddingVp: OMNI_SPACING.insetCompact,
        }) {
          Column({ space: OMNI_SPACING.stackCard }) {
            WeReadCapsuleSlider({
              value: this.draftProgressFraction,
              minValue: 0,
              maxValue: 1,
              centerPillText: `${Math.round(this.draftProgressFraction * 100)}%`,
              isDark: this.pal().isDark,
              onChange: (nextVal: number) => {
                this.isScrubbingProgress = true;
                this.draftProgressFraction = nextVal;
                this.updateProgressPreview(nextVal);
              },
              onCommit: (finalVal: number) => {
                this.isScrubbingProgress = false;
                this.onScrubProgressFraction(finalVal);
              },
            })

            Row() {
              WeReadTonalPillButton({
                label: '上一章',
                isEnabled: this.canPrevChapter,
                isDark: this.isHudDark,
                onTap: () => {
                  this.onPrevChapter();
                },
              })

              Blank()

              WeReadTonalPillButton({
                label: '下一章',
                isEnabled: this.canNextChapter,
                isDark: this.isHudDark,
                onTap: () => {
                  this.onNextChapter();
                },
              })
            }
            .width('100%')
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({
        left: OMNI_SPACING.insetDefault,
        right: OMNI_SPACING.insetDefault,
        top: this.isSidePane ? OMNI_SPACING.insetDefault : OMNI_SPACING.space050,
        bottom: OMNI_SPACING.insetDefault,
      })
      .onClick(() => {})
    }
  }
}

@Component
export struct HudThemeAndBrightnessSheet {
  @Prop isHudDark: boolean = false;
  @Prop isSidePane: boolean = false;
  @Prop maxHeightVp: number = 480;
  @Prop glassStyle: OmniGlassStyle | null = null;
  @Prop windowBrightness: number = 0.7;
  @Prop activeThemeWire: string = 'sepia';
  @Prop customThemes: CustomThemeRecord[] = [];
  @Prop columnCount: number = 1;
  @Prop dualColumnMode: string = 'auto';
  @Prop canUseDualColumn: boolean = false;
  @Prop canEditCustomThemes: boolean = false;

  onBrightnessChange: (val: number) => void = () => {};
  onSelectThemeWire: (wire: string) => void = () => {};
  onEditCustomTheme: (record: CustomThemeRecord | null) => void = () => {};
  onSelectColumnCount: (cols: number) => void = () => {};

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  private resolvedGlassStyle(): OmniGlassStyle {
    return this.glassStyle !== null
      ? this.glassStyle
      : resolveReaderGlassStyle(this.isHudDark ? '#1B1C20' : '#F5EFE4', this.isHudDark);
  }

  private buildEditorialSwatchOptions(): ThemeSwatchOption[] {
    const out: ThemeSwatchOption[] = [];
    for (let i = 0; i < BUILT_IN_EDITORIAL_PRESET_THEMES.length; i++) {
      const p = BUILT_IN_EDITORIAL_PRESET_THEMES[i];
      out.push({
        wire: `custom:${p.themeId}`,
        label: p.name,
        fillHex: p.backgroundHex,
        textHex: p.textHex,
      });
    }
    return out;
  }

  private userOnlyCustomThemes(): CustomThemeRecord[] {
    const out: CustomThemeRecord[] = [];
    for (let i = 0; i < this.customThemes.length; i++) {
      const ct = this.customThemes[i];
      if (!ct.deleted && !isBuiltInPresetThemeId(ct.themeId)) {
        out.push(ct);
      }
    }
    return out;
  }

  private buildColumnOptions(): SegmentedPillOption[] {
    return [
      { key: 'auto', label: '自动' },
      { key: 'single', label: '单栏' },
      { key: 'double', label: '双栏' },
    ];
  }

  private normalizedDualColumnKey(): string {
    const mode: string = this.dualColumnMode.trim().toLowerCase();
    if (mode === 'single' || mode === 'double') {
      return mode;
    }
    return 'auto';
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.resolvedGlassStyle(),
      radiusVp: OMNI_SHAPES.radiusSheet,
      enableBlur: true,
      shadowRadius: 14,
    }) {
      Scroll() {
        Column({ space: OMNI_SPACING.stackCard }) {
          if (!this.isSidePane) {
            WeReadSheetDragHandle({ isDark: this.isHudDark })
          }

          WeReadCapsuleSlider({
            value: this.windowBrightness,
            minValue: 0.1,
            maxValue: 1.0,
            leftLabel: '暗',
            rightLabel: '亮',
            leftIcon: 'sunDim',
            rightIcon: 'sun',
            leftId: 'hud_brightness_dec',
            rightId: 'hud_brightness_inc',
            leftAccessibility: '降低亮度',
            rightAccessibility: '提高亮度',
            isDark: this.pal().isDark,
            onChange: (nextVal: number) => {
              this.onBrightnessChange(nextVal);
            },
            onLeftClick: () => {
              this.onBrightnessChange(Math.max(0.1, this.windowBrightness - 0.12));
            },
            onRightClick: () => {
              this.onBrightnessChange(Math.min(1.0, this.windowBrightness + 0.12));
            },
          })

          OmniGroupedCard({
            isDark: this.isHudDark,
            paddingVp: OMNI_SPACING.insetCompact,
          }) {
            Column({ space: OMNI_SPACING.stackCard }) {
              Text('阅读主题')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().secondaryText)
                .width('100%')

              Row({ space: OMNI_SPACING.inlineDefault }) {
                ForEach(THEME_SWATCH_OPTIONS, (opt: ThemeSwatchOption) => {
                  Column() {
                    OmniPressable({
                      onTap: () => {
                        this.onSelectThemeWire(opt.wire);
                      },
                    }) {
                      Row() {
                        Text(opt.label)
                          .fontColor(opt.textHex)
                          .fontSize(12)
                          .fontWeight(this.activeThemeWire === opt.wire ? FontWeight.Medium : FontWeight.Normal)
                          .maxLines(1)
                      }
                      .id(`hud_theme_${opt.wire}`)
                      .accessibilityText(opt.label)
                      .accessibilityDescription(opt.label)
                      .width('100%')
                      .height(40)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .borderRadius(OMNI_SHAPES.radiusControl)
                      .backgroundColor(opt.fillHex)
                      .border({
                        width: this.activeThemeWire === opt.wire ? 2 : WEREAD_TOKENS.hairlineBorderWidth,
                        color: this.activeThemeWire === opt.wire ? this.pal().accent : weReadSubtleBorder(this.pal()),
                      })
                    }
                  }
                  .layoutWeight(1)
                }, (opt: ThemeSwatchOption) => `${opt.wire}_${this.activeThemeWire === opt.wire}_${this.isHudDark}`)
              }
              .width('100%')

              Row({ space: OMNI_SPACING.inlineDefault }) {
                ForEach(this.buildEditorialSwatchOptions(), (opt: ThemeSwatchOption) => {
                  Column() {
                    OmniPressable({
                      onTap: () => {
                        this.onSelectThemeWire(opt.wire);
                      },
                    }) {
                      Row() {
                        Text(opt.label)
                          .fontColor(opt.textHex)
                          .fontSize(12)
                          .fontWeight(this.activeThemeWire === opt.wire ? FontWeight.Medium : FontWeight.Normal)
                          .maxLines(1)
                      }
                      .id(`hud_theme_${opt.wire}`)
                      .accessibilityText(opt.label)
                      .accessibilityDescription(opt.label)
                      .width('100%')
                      .height(40)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .borderRadius(OMNI_SHAPES.radiusControl)
                      .backgroundColor(opt.fillHex)
                      .border({
                        width: this.activeThemeWire === opt.wire ? 2 : WEREAD_TOKENS.hairlineBorderWidth,
                        color: this.activeThemeWire === opt.wire ? this.pal().accent : weReadSubtleBorder(this.pal()),
                      })
                    }
                  }
                  .layoutWeight(1)
                }, (opt: ThemeSwatchOption) => `${opt.wire}_${this.activeThemeWire === opt.wire}_${this.isHudDark}`)
              }
              .width('100%')

              if (this.userOnlyCustomThemes().length > 0 || this.canEditCustomThemes) {
                Scroll() {
                  Row({ space: OMNI_SPACING.inlineDefault }) {
                    ForEach(this.userOnlyCustomThemes(), (ct: CustomThemeRecord) => {
                      Row({ space: 6 }) {
                        OmniPressable({
                          onTap: () => {
                            this.onSelectThemeWire(`custom:${ct.themeId}`);
                          },
                        }) {
                          Text(ct.name)
                            .fontSize(12)
                            .fontWeight(this.activeThemeWire === `custom:${ct.themeId}` ? FontWeight.Medium : FontWeight.Normal)
                            .fontColor(ct.textHex)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .height(30)
                        }
                        if (this.canEditCustomThemes) {
                          Row() {
                            WeReadLineIcon({
                              iconName: 'edit',
                              iconSize: 13,
                              iconColor: ct.textHex,
                              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                            })
                          }
                          .padding(2)
                          .onClick(() => {
                            this.onEditCustomTheme(ct);
                          })
                        }
                      }
                      .height(36)
                      .padding({ left: 10, right: 10 })
                      .borderRadius(OMNI_SHAPES.radiusControl)
                      .backgroundColor(ct.backgroundHex)
                      .alignItems(VerticalAlign.Center)
                      .border({
                        width: this.activeThemeWire === `custom:${ct.themeId}` ? 2 : WEREAD_TOKENS.hairlineBorderWidth,
                        color: this.activeThemeWire === `custom:${ct.themeId}` ? this.pal().accent : weReadSubtleBorder(this.pal()),
                      })
                    }, (ct: CustomThemeRecord) => `${ct.themeId}_${ct.updatedAt}_${this.activeThemeWire === `custom:${ct.themeId}`}`)

                    if (this.canEditCustomThemes) {
                      WeReadTonalPillButton({
                        label: '自定义',
                        leadingIcon: 'plus',
                        active: true,
                        isDark: this.isHudDark,
                        buttonId: 'hud_theme_add_custom',
                        onTap: () => {
                          this.onEditCustomTheme(null);
                        },
                      })
                    }
                  }
                  .constraintSize({ minWidth: '100%' })
                  .justifyContent(FlexAlign.Start)
                  .alignItems(VerticalAlign.Center)
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .align(Alignment.Start)
                .width('100%')
              }
            }
            .width('100%')
          }

          OmniGroupedCard({
            isDark: this.isHudDark,
            paddingVp: OMNI_SPACING.insetCompact,
          }) {
            Row({ space: OMNI_SPACING.inlineRelaxed }) {
              Text('分栏')
                .fontSize(13)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)

              if (this.canUseDualColumn) {
                Column() {
                  OmniMorphingPillTabs({
                    options: this.buildColumnOptions(),
                    selectedKey: this.normalizedDualColumnKey(),
                    isDark: this.isHudDark,
                    onSelect: (key: string) => {
                      const nextCols: number = key === 'double' ? 2 : (key === 'single' ? 1 : 0);
                      this.onSelectColumnCount(nextCols);
                    },
                  })
                }
                .layoutWeight(1)
              } else {
                WeReadTonalPillButton({
                  label: '单栏',
                  active: this.columnCount === 1,
                  isDark: this.isHudDark,
                  onTap: () => {
                    this.onSelectColumnCount(1);
                  },
                })

                WeReadTonalPillButton({
                  label: '双栏(横屏可用)',
                  active: false,
                  isEnabled: false,
                  isDark: this.isHudDark,
                  onTap: () => {},
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding({
          left: OMNI_SPACING.insetDefault,
          right: OMNI_SPACING.insetDefault,
          top: this.isSidePane ? OMNI_SPACING.insetDefault : OMNI_SPACING.space050,
          bottom: OMNI_SPACING.insetDefault,
        })
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .constraintSize({ maxHeight: this.maxHeightVp })
      .onClick(() => {})
    }
  }
}

@Component
export struct HudTypographySheet {
  @Prop isHudDark: boolean = false;
  @Prop isSidePane: boolean = false;
  @Prop maxHeightVp: number = 480;
  @Prop glassStyle: OmniGlassStyle | null = null;
  @Prop fontSizePx: number = 18;
  @Prop horizontalMarginDp: number = 24;
  @Prop lineHeightMultiplier: number = 1.7;
  @Prop paragraphSpacingEm: number = 0.5;
  @Prop firstLineIndent: boolean = true;
  @Prop fontFamilyWire: string = 'system';
  @Prop customFonts: CustomFontRecord[] = [];
  @Prop supportsEditorialTypography: boolean = true;
  @Prop pageTurnLabel: string = '分页';
  @Prop pageTurnOptions: ReaderHudPageTurnOption[] = [];

  onFontSizeChange: (sizePx: number) => void = () => {};
  onHorizontalMarginChange: (marginDp: number) => void = () => {};
  onLineHeightChange: (lh: number) => void = () => {};
  onParagraphSpacingChange: (spacingEm: number) => void = () => {};
  onFirstLineIndentChange: (enabled: boolean) => void = () => {};
  onFontFamilyChange: (wire: string) => void = () => {};
  onImportCustomFontClick: (() => void) | null = null;
  onDeleteCustomFont: ((fontId: string) => void) | null = null;
  onSelectPageTurnOption: (wire: string) => void = () => {};

  @State private subPanel: ReaderTypographySubPanel = 'NONE';

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  private resolvedGlassStyle(): OmniGlassStyle {
    return this.glassStyle !== null
      ? this.glassStyle
      : resolveReaderGlassStyle(this.isHudDark ? '#1B1C20' : '#F5EFE4', this.isHudDark);
  }

  private buildPageTurnSegmentedOptions(): SegmentedPillOption[] {
    const out: SegmentedPillOption[] = [];
    for (let i = 0; i < this.pageTurnOptions.length; i++) {
      out.push({ key: this.pageTurnOptions[i].wireValue, label: this.pageTurnOptions[i].label });
    }
    return out;
  }

  private selectedPageTurnWire(): string {
    for (let i = 0; i < this.pageTurnOptions.length; i++) {
      if (this.pageTurnOptions[i].selected) {
        return this.pageTurnOptions[i].wireValue;
      }
    }
    return '';
  }

  private fontFamilyLabel(): string {
    for (let i = 0; i < this.customFonts.length; i++) {
      const cf = this.customFonts[i];
      if (`custom:${cf.fontId}` === this.fontFamilyWire) {
        return cf.displayName;
      }
    }
    for (let i = 0; i < FONT_FAMILY_OPTIONS.length; i++) {
      if (FONT_FAMILY_OPTIONS[i].wire === this.fontFamilyWire) {
        return FONT_FAMILY_OPTIONS[i].label === '系统' ? '默认' : FONT_FAMILY_OPTIONS[i].label;
      }
    }
    return '默认';
  }

  private formatFontSizeText(sizeBytes: number): string {
    if (sizeBytes >= 1024 * 1024) {
      return `${(sizeBytes / (1024 * 1024)).toFixed(1)} MB`;
    }
    return `${Math.max(1, Math.round(sizeBytes / 1024))} KB`;
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.resolvedGlassStyle(),
      radiusVp: OMNI_SHAPES.radiusSheet,
      enableBlur: true,
      shadowRadius: 14,
    }) {
      Scroll() {
        Column({ space: OMNI_SPACING.stackCard }) {
          if (!this.isSidePane) {
            WeReadSheetDragHandle({ isDark: this.isHudDark })
          }

          OmniGroupedCard({
            isDark: this.isHudDark,
            paddingVp: OMNI_SPACING.insetCompact,
          }) {
            Column({ space: OMNI_SPACING.stackCard }) {
              Row({ space: OMNI_SPACING.inlineDefault }) {
                Text('字号与排版')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal().secondaryText)
                  .layoutWeight(1)

                Row({ space: OMNI_SPACING.inlineTight }) {
                  Text('字号')
                    .fontSize(11)
                    .fontColor(this.pal().secondaryText)
                  OmniSlidingNumber({
                    valueText: `${this.fontSizePx}`,
                    textColor: this.pal().primaryText,
                    fontSizeVp: 13,
                    weight: FontWeight.Bold,
                  })
                }
              }
              .width('100%')

              WeReadCapsuleSlider({
                value: this.fontSizePx,
                minValue: 12,
                maxValue: 36,
                leftIcon: 'minus',
                rightIcon: 'plus',
                centerPillText: `字号 ${this.fontSizePx}`,
                leftId: 'hud_font_dec',
                rightId: 'hud_font_inc',
                leftAccessibility: 'A-',
                rightAccessibility: 'A+',
                isDark: this.pal().isDark,
                onChange: (raw: number) => {
                  const snapped = Math.max(12, Math.min(36, Math.round(raw)));
                  if (snapped !== this.fontSizePx) {
                    this.onFontSizeChange(snapped);
                  }
                },
                onLeftClick: () => {
                  this.onFontSizeChange(Math.max(12, this.fontSizePx - 2));
                },
                onRightClick: () => {
                  this.onFontSizeChange(Math.min(36, this.fontSizePx + 2));
                },
              })

              Row({ space: OMNI_SPACING.inlineDefault }) {
                Column({ space: OMNI_SPACING.space050 }) {
                  Row() {
                    Text('边距')
                      .fontSize(11)
                      .fontColor(this.pal().secondaryText)
                    Blank()
                    OmniSlidingNumber({
                      valueText: `${this.horizontalMarginDp}`,
                      textColor: this.pal().primaryText,
                      fontSizeVp: 12,
                      weight: FontWeight.Medium,
                    })
                  }
                  .width('100%')
                  .padding({ left: OMNI_SPACING.space050, right: OMNI_SPACING.space050 })

                  WeReadCapsuleSlider({
                    value: this.horizontalMarginDp,
                    minValue: 12,
                    maxValue: 40,
                    leftLabel: '小',
                    rightLabel: '大',
                    centerPillText: `边距 ${this.horizontalMarginDp}`,
                    leftId: 'hud_margin_dec',
                    rightId: 'hud_margin_inc',
                    leftAccessibility: '减小边距',
                    rightAccessibility: '增大边距',
                    isDark: this.pal().isDark,
                    onChange: (raw: number) => {
                      const snapped = Math.max(12, Math.min(40, Math.round(raw)));
                      if (snapped !== this.horizontalMarginDp) {
                        this.onHorizontalMarginChange(snapped);
                      }
                    },
                    onLeftClick: () => {
                      this.onHorizontalMarginChange(Math.max(12, this.horizontalMarginDp - 4));
                    },
                    onRightClick: () => {
                      this.onHorizontalMarginChange(Math.min(40, this.horizontalMarginDp + 4));
                    },
                  })
                }
                .layoutWeight(1)

                Column({ space: OMNI_SPACING.space050 }) {
                  Row() {
                    Text('行距')
                      .fontSize(11)
                      .fontColor(this.pal().secondaryText)
                    Blank()
                    OmniSlidingNumber({
                      valueText: `${Math.round(this.lineHeightMultiplier * 10) / 10}`,
                      textColor: this.pal().primaryText,
                      fontSizeVp: 12,
                      weight: FontWeight.Medium,
                    })
                  }
                  .width('100%')
                  .padding({ left: OMNI_SPACING.space050, right: OMNI_SPACING.space050 })

                  WeReadCapsuleSlider({
                    value: this.lineHeightMultiplier,
                    minValue: 1.3,
                    maxValue: 2.2,
                    leftLabel: '紧',
                    rightLabel: '松',
                    centerPillText: `行距 ${Math.round(this.lineHeightMultiplier * 10) / 10}`,
                    leftId: 'hud_lh_dec',
                    rightId: 'hud_lh_inc',
                    leftAccessibility: '紧',
                    rightAccessibility: '松',
                    isDark: this.pal().isDark,
                    onChange: (raw: number) => {
                      const snapped = Math.max(1.3, Math.min(2.2, Math.round(raw * 10) / 10));
                      if (Math.abs(snapped - this.lineHeightMultiplier) >= 0.05) {
                        this.onLineHeightChange(snapped);
                      }
                    },
                    onLeftClick: () => {
                      const next = Math.max(1.3, Math.round((this.lineHeightMultiplier - 0.2) * 10) / 10);
                      this.onLineHeightChange(next);
                    },
                    onRightClick: () => {
                      const next = Math.min(2.2, Math.round((this.lineHeightMultiplier + 0.2) * 10) / 10);
                      this.onLineHeightChange(next);
                    },
                  })
                }
                .layoutWeight(1)
              }
              .width('100%')

              Row({ space: OMNI_SPACING.inlineDefault }) {
                Column() {
                  WeReadTonalPillButton({
                    label: `字体 ${this.fontFamilyLabel()}`,
                    trailingIcon: 'chevronRight',
                    active: this.subPanel === 'FONT_FAMILY',
                    fullWidth: true,
                    isDark: this.isHudDark,
                    onTap: () => {
                      this.subPanel = this.subPanel === 'FONT_FAMILY' ? 'NONE' : 'FONT_FAMILY';
                    },
                  })
                }
                .layoutWeight(1)

                Column() {
                  WeReadTonalPillButton({
                    label: this.supportsEditorialTypography ? '缩进段距' : '行段间距',
                    trailingIcon: this.supportsEditorialTypography ? 'chevronRight' : '',
                    active: this.subPanel === 'INDENT_AND_SPACING',
                    isEnabled: this.supportsEditorialTypography,
                    fullWidth: true,
                    isDark: this.isHudDark,
                    onTap: () => {
                      this.subPanel = this.subPanel === 'INDENT_AND_SPACING' ? 'NONE' : 'INDENT_AND_SPACING';
                    },
                  })
                }
                .layoutWeight(1)
              }
              .width('100%')

              if (this.subPanel === 'FONT_FAMILY') {
                Column({ space: OMNI_SPACING.stackTight }) {
                  Scroll() {
                    Row({ space: OMNI_SPACING.inlineDefault }) {
                      ForEach(FONT_FAMILY_OPTIONS, (opt: FontFamilyOption) => {
                        Text(opt.label)
                          .height(32)
                          .borderRadius(OMNI_SHAPES.radiusPill)
                          .padding({ left: 14, right: 14 })
                          .fontSize(12)
                          .textAlign(TextAlign.Center)
                          .fontColor(this.fontFamilyWire === opt.wire ? this.pal().accent : this.pal().primaryText)
                          .backgroundColor(this.fontFamilyWire === opt.wire ? weReadAccentSoftBg(this.pal()) : this.pal().controlBg)
                          .border({
                            width: this.fontFamilyWire === opt.wire ? 1 : WEREAD_TOKENS.hairlineBorderWidth,
                            color: this.fontFamilyWire === opt.wire ? this.pal().accent : weReadSubtleBorder(this.pal()),
                            radius: OMNI_SHAPES.radiusPill,
                          })
                          .onClick(() => {
                            this.onFontFamilyChange(opt.wire);
                          })
                      }, (opt: FontFamilyOption) => `${opt.wire}_${this.fontFamilyWire === opt.wire}_${this.isHudDark}`)
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')

                  if (this.customFonts.length > 0) {
                    Column({ space: 6 }) {
                      ForEach(this.customFonts, (cf: CustomFontRecord) => {
                        Row() {
                          Column({ space: 1 }) {
                            Text(cf.displayName)
                              .fontSize(13)
                              .fontWeight(`custom:${cf.fontId}` === this.fontFamilyWire ? FontWeight.Bold : FontWeight.Medium)
                              .fontColor(`custom:${cf.fontId}` === this.fontFamilyWire ? this.pal().accent : this.pal().primaryText)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text(`${cf.format.toUpperCase()} · ${this.formatFontSizeText(cf.sizeBytes)}`)
                              .fontSize(11)
                              .fontColor(this.pal().secondaryText)
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          if (this.onDeleteCustomFont !== null) {
                            Text('删除')
                              .fontSize(12)
                              .fontColor(this.pal().secondaryText)
                              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
                              .onClick(() => {
                                if (`custom:${cf.fontId}` === this.fontFamilyWire) {
                                  this.onFontFamilyChange('system');
                                }
                                if (this.onDeleteCustomFont !== null) {
                                  this.onDeleteCustomFont(cf.fontId);
                                }
                              })
                          }
                        }
                        .width('100%')
                        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                        .borderRadius(OMNI_SHAPES.radiusControl)
                        .backgroundColor(`custom:${cf.fontId}` === this.fontFamilyWire
                          ? (this.pal().isDark ? '#203B9EFF' : '#141B88EE')
                          : this.pal().controlBg)
                        .border({
                          width: `custom:${cf.fontId}` === this.fontFamilyWire ? 1 : OMNI_SHAPES.hairlineWidth,
                          color: `custom:${cf.fontId}` === this.fontFamilyWire ? this.pal().accent : this.pal().hairline,
                        })
                        .onClick(() => {
                          this.onFontFamilyChange(`custom:${cf.fontId}`);
                        })
                      }, (cf: CustomFontRecord) => `${cf.fontId}_${this.fontFamilyWire === 'custom:' + cf.fontId}`)
                    }
                    .width('100%')
                  }

                  if (this.onImportCustomFontClick !== null) {
                    WeReadTonalPillButton({
                      label: '导入本地字体（.ttf / .otf）',
                      leadingIcon: 'plus',
                      active: true,
                      fullWidth: true,
                      isDark: this.isHudDark,
                      onTap: () => {
                        if (this.onImportCustomFontClick !== null) {
                          this.onImportCustomFontClick();
                        }
                      },
                    })
                  }
                }
                .width('100%')
              } else if (this.subPanel === 'INDENT_AND_SPACING') {
                Scroll() {
                  Row({ space: OMNI_SPACING.inlineDefault }) {
                    Text('首行缩进')
                      .fontSize(12)
                      .fontColor(this.pal().secondaryText)
                    Toggle({ type: ToggleType.Switch, isOn: this.firstLineIndent })
                      .selectedColor(this.pal().accent)
                      .onChange((isOn: boolean) => {
                        this.onFirstLineIndentChange(isOn);
                      })

                    ForEach(PARAGRAPH_SPACING_VALUES, (val: number) => {
                      Button(`段距 ${val}`)
                        .type(ButtonType.Normal)
                        .height(32)
                        .borderRadius(OMNI_SHAPES.radiusPill)
                        .padding({ left: 12, right: 12 })
                        .fontSize(12)
                        .fontColor(Math.abs(this.paragraphSpacingEm - val) < 0.08 ? this.pal().accent : this.pal().primaryText)
                        .backgroundColor(Math.abs(this.paragraphSpacingEm - val) < 0.08 ? weReadAccentSoftBg(this.pal()) : this.pal().controlBg)
                        .border({
                          width: WEREAD_TOKENS.hairlineBorderWidth,
                          color: Math.abs(this.paragraphSpacingEm - val) < 0.08 ? this.pal().accent : weReadSubtleBorder(this.pal()),
                          radius: OMNI_SHAPES.radiusPill,
                        })
                        .onClick(() => {
                          this.onParagraphSpacingChange(val);
                        })
                    }, (val: number) => `ps_${val}_${Math.abs(this.paragraphSpacingEm - val) < 0.08}`)
                  }
                  .padding({ right: 2 })
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
            }
            .width('100%')
          }

          OmniGroupedCard({
            isDark: this.isHudDark,
            paddingVp: OMNI_SPACING.insetCompact,
          }) {
            Column({ space: OMNI_SPACING.stackTight }) {
              Row() {
                Text('翻页方式')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal().secondaryText)
                  .layoutWeight(1)

                Text(this.pageTurnLabel)
                  .id('hud_page_turn_capsule')
                  .accessibilityText('翻页方式')
                  .accessibilityDescription('翻页方式')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal().accent)
                  .onClick(() => {
                    this.subPanel = this.subPanel === 'PAGE_TURN_OR_FLOW' ? 'NONE' : 'PAGE_TURN_OR_FLOW';
                  })
              }
              .width('100%')

              if (this.pageTurnOptions.length > 0) {
                OmniMorphingPillTabs({
                  options: this.buildPageTurnSegmentedOptions(),
                  selectedKey: this.selectedPageTurnWire(),
                  isDark: this.isHudDark,
                  onSelect: (wire: string) => {
                    this.onSelectPageTurnOption(wire);
                  },
                })
              }
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({
          left: OMNI_SPACING.insetDefault,
          right: OMNI_SPACING.insetDefault,
          top: this.isSidePane ? OMNI_SPACING.insetDefault : OMNI_SPACING.space050,
          bottom: OMNI_SPACING.insetDefault,
        })
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .constraintSize({ maxHeight: this.maxHeightVp })
      .onClick(() => {})
    }
  }
}

@Component
export struct HudCharsetPickerModal {
  @Prop isHudDark: boolean = false;
  @Prop currentCharsetName: string = '';
  onSelectCharset: (charset: string | null) => void = () => {};
  onDismiss: () => void = () => {};

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  build() {
    Column() {
      Column({ space: 6 }) {
        Text('选择文件编码')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal().primaryText)
          .width('100%')
          .margin({ bottom: 6 })

        ForEach(CHARSET_PICKER_OPTIONS, (opt: CharsetOptionItem) => {
          Row() {
            Text(opt.label)
              .fontSize(14)
              .fontWeight(
                ((opt.wire === null && this.currentCharsetName.length === 0) ||
                  (opt.wire !== null && opt.wire.toUpperCase() === this.currentCharsetName.toUpperCase()))
                  ? FontWeight.Bold
                  : FontWeight.Normal,
              )
              .fontColor(
                ((opt.wire === null && this.currentCharsetName.length === 0) ||
                  (opt.wire !== null && opt.wire.toUpperCase() === this.currentCharsetName.toUpperCase()))
                  ? this.pal().accent
                  : this.pal().primaryText,
              )
              .layoutWeight(1)
            if ((opt.wire === null && this.currentCharsetName.length === 0) ||
              (opt.wire !== null && opt.wire.toUpperCase() === this.currentCharsetName.toUpperCase())) {
              Text('当前')
                .fontSize(12)
                .fontColor(this.pal().accent)
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(8)
          .backgroundColor(
            ((opt.wire === null && this.currentCharsetName.length === 0) ||
              (opt.wire !== null && opt.wire.toUpperCase() === this.currentCharsetName.toUpperCase()))
              ? (this.pal().isDark ? '#1F2F80ED' : '#1A2F80ED')
              : Color.Transparent,
          )
          .onClick(() => {
            this.onDismiss();
            this.onSelectCharset(opt.wire);
          })
        }, (opt: CharsetOptionItem) => opt.label)

        Button('关闭')
          .fontSize(13)
          .fontColor(this.pal().secondaryText)
          .backgroundColor(this.pal().controlBg)
          .width('100%')
          .margin({ top: 6 })
          .onClick(() => {
            this.onDismiss();
          })
      }
      .width('82%')
      .constraintSize({ maxWidth: 340 })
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
