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

interface ParagraphSpacingOption {
  value: number;
  label: string;
}

const PARAGRAPH_SPACING_OPTIONS: ParagraphSpacingOption[] = [
  { value: 0.3, label: '紧凑' },
  { value: 0.5, label: '适中' },
  { value: 0.8, label: '宽松' },
];

@Component
struct TypographyCompactStepper {
  @Prop label: string = '';
  @Prop valueText: string = '';
  @Prop value: number = 0;
  @Prop minValue: number = 0;
  @Prop maxValue: number = 1;
  @Prop stepValue: number = 1;
  @Prop leftLabel: string = '';
  @Prop rightLabel: string = '';
  @Prop leftId: string = '';
  @Prop rightId: string = '';
  @Prop isHudDark: boolean = false;
  @Prop accentColor: string = '#2F80ED';
  @Prop primaryTextColor: string = '#1A1918';
  @Prop secondaryTextColor: string = '#63605A';
  @Prop trackBgColor: string = '#ECEAE4';
  @Prop strokeColor: string = '#1A000000';
  onChange: (nextVal: number) => void = () => {};

  private clampedRatio(): number {
    const span: number = this.maxValue - this.minValue;
    if (span <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, (this.value - this.minValue) / span));
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text(this.label)
          .fontSize(12)
          .fontColor(this.secondaryTextColor)
        Blank()
        OmniSlidingNumber({
          valueText: this.valueText,
          textColor: this.primaryTextColor,
          fontSizeVp: 12,
          weight: FontWeight.Medium,
        })
      }
      .width('100%')
      .padding({ left: 2, right: 2 })

      Row({ space: 2 }) {
        Text(this.leftLabel)
          .id(this.leftId)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.value <= this.minValue + 0.001 ? this.secondaryTextColor : this.primaryTextColor)
          .opacity(this.value <= this.minValue + 0.001 ? 0.4 : 1)
          .width(34)
          .height(34)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            if (this.value > this.minValue + 0.001) {
              this.onChange(Math.max(this.minValue, this.value - this.stepValue));
            }
          })

        Stack({ alignContent: Alignment.Start }) {
          Slider({
            value: Math.max(this.minValue, Math.min(this.maxValue, this.value)),
            min: this.minValue,
            max: this.maxValue,
            step: this.stepValue,
            style: SliderStyle.OutSet,
          })
            .width('100%')
            .height(30)
            .trackThickness(3)
            .blockSize({ width: 14, height: 14 })
            .blockColor(this.isHudDark ? '#EAECEF' : '#FFFFFF')
            .selectedColor(this.accentColor)
            .trackColor(this.isHudDark ? '#2EFFFFFF' : '#1F000000')
            .onChange((val: number) => {
              this.onChange(val);
            })
        }
        .layoutWeight(1)
        .height(34)

        Text(this.rightLabel)
          .id(this.rightId)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.value >= this.maxValue - 0.001 ? this.secondaryTextColor : this.primaryTextColor)
          .opacity(this.value >= this.maxValue - 0.001 ? 0.4 : 1)
          .width(34)
          .height(34)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            if (this.value < this.maxValue - 0.001) {
              this.onChange(Math.min(this.maxValue, this.value + this.stepValue));
            }
          })
      }
      .width('100%')
      .height(34)
      .borderRadius(OMNI_SHAPES.radiusPill)
      .backgroundColor(this.trackBgColor)
      .border({
        width: WEREAD_TOKENS.hairlineBorderWidth,
        color: this.strokeColor,
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }
}

@Component
struct TypographySectionTrigger {
  @Prop title: string = '';
  @Prop summary: string = '';
  @Prop active: boolean = false;
  @Prop isTriggerEnabled: boolean = true;
  @Prop accentColor: string = '#2F80ED';
  @Prop activeBgColor: string = '#142F80ED';
  @Prop bgColor: string = '#ECEAE4';
  @Prop primaryTextColor: string = '#1A1918';
  @Prop secondaryTextColor: string = '#63605A';
  @Prop strokeColor: string = '#1A000000';
  onTap: () => void = () => {};

  build() {
    Row({ space: 6 }) {
      Text(this.title)
        .fontSize(12)
        .fontColor(this.active ? this.accentColor : this.secondaryTextColor)
        .flexShrink(0)
      Text(this.summary)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.active ? this.accentColor : this.primaryTextColor)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
        .layoutWeight(1)
      WeReadLineIcon({
        iconName: 'chevronRight',
        iconSize: 13,
        iconColor: this.active ? this.accentColor : this.secondaryTextColor,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
    }
    .width('100%')
    .height(38)
    .padding({ left: 12, right: 10 })
    .borderRadius(OMNI_SHAPES.radiusControl)
    .backgroundColor(this.active ? this.activeBgColor : this.bgColor)
    .border({
      width: this.active ? 1 : WEREAD_TOKENS.hairlineBorderWidth,
      color: this.active ? this.accentColor : this.strokeColor,
    })
    .opacity(this.isTriggerEnabled ? 1 : 0.45)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.isTriggerEnabled) {
        this.onTap();
      }
    })
  }
}

const AUTO_TURN_SPEED_STOPS: number[] = [25, 15, 10, 5];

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
  @Prop autoTurnIntervalSec: number = 0;
  @Prop autoTurnPaused: boolean = false;

  onPrevChapter: () => void = () => {};
  onNextChapter: () => void = () => {};
  onScrubProgressFraction: (fraction: number) => void = () => {};
  onAutoTurnIntervalChange: ((sec: number) => void) | null = null;
  onToggleAutoTurnPause: (() => void) | null = null;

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

  private quietControlBg(): string {
    return this.pal().isDark ? '#1AFFFFFF' : '#0A000000';
  }

  private subtleDividerColor(): string {
    return this.pal().isDark ? '#1FFFFFFF' : '#14000000';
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
      Column({ space: 0 }) {
        if (!this.isSidePane) {
          WeReadSheetDragHandle({ isDark: this.isHudDark })
        }

        // Section 1: 章节进度
        Column({ space: 12 }) {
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
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .backgroundColor(this.pal().accent)
            .borderRadius(14)
            .shadow({ radius: 8, color: '#29000000', offsetX: 0, offsetY: 2 })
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
              Row({ space: 6 }) {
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

          Row({ space: 10 }) {
            Text('上一章')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.canPrevChapter ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().inkSecondaryHex)
              .opacity(this.canPrevChapter ? 1 : 0.4)
              .height(32)
              .padding({ left: 12, right: 12 })
              .textAlign(TextAlign.Center)
              .borderRadius(OMNI_SHAPES.radiusPill)
              .backgroundColor(this.quietControlBg())
              .border({
                width: WEREAD_TOKENS.hairlineBorderWidth,
                color: this.subtleDividerColor(),
              })
              .onClick(() => {
                if (this.canPrevChapter) {
                  this.onPrevChapter();
                }
              })

            Slider({
              value: Math.max(0, Math.min(1, this.draftProgressFraction)),
              min: 0,
              max: 1,
              step: 0.005,
              style: SliderStyle.OutSet,
            })
              .layoutWeight(1)
              .height(32)
              .trackThickness(3.5)
              .blockSize({ width: 16, height: 16 })
              .blockColor(this.pal().isDark ? '#EAECEF' : '#FFFFFF')
              .selectedColor(this.pal().accent)
              .trackColor(this.pal().isDark ? '#2EFFFFFF' : '#1F000000')
              .onChange((nextVal: number, mode: SliderChangeMode) => {
                this.draftProgressFraction = Math.max(0, Math.min(1, nextVal));
                this.updateProgressPreview(this.draftProgressFraction);
                if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                  this.isScrubbingProgress = false;
                  this.onScrubProgressFraction(this.draftProgressFraction);
                } else {
                  this.isScrubbingProgress = true;
                }
              })

            Text('下一章')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.canNextChapter ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().inkSecondaryHex)
              .opacity(this.canNextChapter ? 1 : 0.4)
              .height(32)
              .padding({ left: 12, right: 12 })
              .textAlign(TextAlign.Center)
              .borderRadius(OMNI_SHAPES.radiusPill)
              .backgroundColor(this.quietControlBg())
              .border({
                width: WEREAD_TOKENS.hairlineBorderWidth,
                color: this.subtleDividerColor(),
              })
              .onClick(() => {
                if (this.canNextChapter) {
                  this.onNextChapter();
                }
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ top: 4, bottom: this.onAutoTurnIntervalChange !== null ? 14 : 6 })

        // Section 2: 自动翻页（微信读书式集成）
        if (this.onAutoTurnIntervalChange !== null) {
          Divider()
            .strokeWidth(OMNI_SHAPES.hairlineWidth)
            .color(this.subtleDividerColor())

          Column({ space: 10 }) {
            Row({ space: 8 }) {
              Text('自动翻页')
                .fontSize(13)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                .layoutWeight(1)

              if (this.autoTurnIntervalSec > 0) {
                if (this.onToggleAutoTurnPause !== null) {
                  Text(this.autoTurnPaused ? '继续' : '暂停')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(OMNI_SHAPES.radiusPill)
                    .backgroundColor(this.quietControlBg())
                    .border({
                      width: WEREAD_TOKENS.hairlineBorderWidth,
                      color: this.subtleDividerColor(),
                    })
                    .onClick(() => {
                      if (this.onToggleAutoTurnPause !== null) {
                        this.onToggleAutoTurnPause();
                      }
                    })
                }
                Text('关闭自动翻页')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal().accent)
                  .padding({ left: 6, right: 2, top: 4, bottom: 4 })
                  .onClick(() => {
                    if (this.onAutoTurnIntervalChange !== null) {
                      this.onAutoTurnIntervalChange(0);
                    }
                  })
              } else {
                Text('开启')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                  .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                  .borderRadius(OMNI_SHAPES.radiusPill)
                  .backgroundColor(this.quietControlBg())
                  .border({
                    width: WEREAD_TOKENS.hairlineBorderWidth,
                    color: this.subtleDividerColor(),
                  })
                  .onClick(() => {
                    if (this.onAutoTurnIntervalChange !== null) {
                      this.onAutoTurnIntervalChange(10);
                    }
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 2 }) {
              Text('慢')
                .fontSize(11)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                .width(28)
                .textAlign(TextAlign.Center)

              Row({ space: 4 }) {
                ForEach(AUTO_TURN_SPEED_STOPS, (sec: number) => {
                  Text(`${sec}s`)
                    .fontSize(12)
                    .fontWeight(this.autoTurnIntervalSec === sec ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(
                      this.autoTurnIntervalSec === sec
                        ? this.pal().accent
                        : this.resolvedGlassStyle().inkPrimaryHex,
                    )
                    .layoutWeight(1)
                    .height(28)
                    .textAlign(TextAlign.Center)
                    .borderRadius(OMNI_SHAPES.radiusPill)
                    .backgroundColor(
                      this.autoTurnIntervalSec === sec
                        ? (this.pal().isDark ? '#3A3D43' : '#FFFFFF')
                        : Color.Transparent,
                    )
                    .shadow(
                      this.autoTurnIntervalSec === sec
                        ? { radius: 4, color: this.pal().isDark ? '#33000000' : '#14000000', offsetX: 0, offsetY: 1 }
                        : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 },
                    )
                    .onClick(() => {
                      if (this.onAutoTurnIntervalChange !== null) {
                        this.onAutoTurnIntervalChange(sec);
                      }
                    })
                }, (sec: number) => `auto_${sec}_${this.autoTurnIntervalSec === sec}_${this.isHudDark}`)
              }
              .layoutWeight(1)

              Text('快')
                .fontSize(11)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                .width(28)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .height(36)
            .padding({ left: 6, right: 6 })
            .borderRadius(OMNI_SHAPES.radiusPill)
            .backgroundColor(this.quietControlBg())
            .border({
              width: WEREAD_TOKENS.hairlineBorderWidth,
              color: this.subtleDividerColor(),
            })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ top: 12, bottom: 4 })
        }
      }
      .width('100%')
      .padding({
        left: 18,
        right: 18,
        top: this.isSidePane ? 14 : 6,
        bottom: 14,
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

  private quietControlBg(): string {
    return this.pal().isDark ? '#1AFFFFFF' : '#0A000000';
  }

  private subtleDividerColor(): string {
    return this.pal().isDark ? '#1FFFFFFF' : '#14000000';
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.resolvedGlassStyle(),
      radiusVp: OMNI_SHAPES.radiusSheet,
      enableBlur: true,
      shadowRadius: 14,
    }) {
      Scroll() {
        Column({ space: 0 }) {
          if (!this.isSidePane) {
            WeReadSheetDragHandle({ isDark: this.isHudDark })
          }

          // Section 1: 亮度
          Row({ space: 10 }) {
            Row() {
              WeReadLineIcon({
                iconName: 'sunDim',
                iconSize: 16,
                iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            }
            .id('hud_brightness_dec')
            .accessibilityText('降低亮度')
            .width(32)
            .height(32)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(OMNI_SHAPES.radiusControl)
            .backgroundColor(this.quietControlBg())
            .onClick(() => {
              this.onBrightnessChange(Math.max(0.1, this.windowBrightness - 0.12));
            })

            Slider({
              value: Math.max(0.1, Math.min(1.0, this.windowBrightness)),
              min: 0.1,
              max: 1.0,
              step: 0.02,
              style: SliderStyle.OutSet,
            })
              .layoutWeight(1)
              .height(32)
              .trackThickness(3.5)
              .blockSize({ width: 16, height: 16 })
              .blockColor(this.pal().isDark ? '#EAECEF' : '#FFFFFF')
              .selectedColor(this.pal().accent)
              .trackColor(this.pal().isDark ? '#2EFFFFFF' : '#1F000000')
              .onChange((nextVal: number) => {
                this.onBrightnessChange(nextVal);
              })

            Row() {
              WeReadLineIcon({
                iconName: 'sun',
                iconSize: 16,
                iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            }
            .id('hud_brightness_inc')
            .accessibilityText('提高亮度')
            .width(32)
            .height(32)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(OMNI_SHAPES.radiusControl)
            .backgroundColor(this.quietControlBg())
            .onClick(() => {
              this.onBrightnessChange(Math.min(1.0, this.windowBrightness + 0.12));
            })
          }
          .width('100%')
          .padding({ top: 4, bottom: 12 })
          .alignItems(VerticalAlign.Center)

          Divider()
            .strokeWidth(OMNI_SHAPES.hairlineWidth)
            .color(this.subtleDividerColor())

          // Section 2: 阅读主题
          Column({ space: 10 }) {
            Text('阅读主题')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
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
                      color: this.activeThemeWire === opt.wire ? this.pal().accent : this.subtleDividerColor(),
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
                      color: this.activeThemeWire === opt.wire ? this.pal().accent : this.subtleDividerColor(),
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
                    .height(34)
                    .padding({ left: 10, right: 10 })
                    .borderRadius(OMNI_SHAPES.radiusControl)
                    .backgroundColor(ct.backgroundHex)
                    .alignItems(VerticalAlign.Center)
                    .border({
                      width: this.activeThemeWire === `custom:${ct.themeId}` ? 2 : WEREAD_TOKENS.hairlineBorderWidth,
                      color: this.activeThemeWire === `custom:${ct.themeId}` ? this.pal().accent : this.subtleDividerColor(),
                    })
                  }, (ct: CustomThemeRecord) => `${ct.themeId}_${ct.updatedAt}_${this.activeThemeWire === `custom:${ct.themeId}`}`)

                  if (this.canEditCustomThemes) {
                    Row({ space: 4 }) {
                      WeReadLineIcon({
                        iconName: 'plus',
                        iconSize: 13,
                        iconColor: this.resolvedGlassStyle().inkPrimaryHex,
                        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                      })
                      Text('自定义')
                        .fontSize(12)
                        .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    }
                    .id('hud_theme_add_custom')
                    .height(34)
                    .padding({ left: 11, right: 13 })
                    .borderRadius(OMNI_SHAPES.radiusPill)
                    .backgroundColor(this.quietControlBg())
                    .border({
                      width: WEREAD_TOKENS.hairlineBorderWidth,
                      color: this.subtleDividerColor(),
                    })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.onEditCustomTheme(null);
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
          .padding({ top: 12, bottom: 14 })

          Divider()
            .strokeWidth(OMNI_SHAPES.hairlineWidth)
            .color(this.subtleDividerColor())

          // Section 3: 分栏
          Row({ space: 12 }) {
            Text('分栏')
              .fontSize(13)
              .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
              .flexShrink(0)

            if (this.canUseDualColumn) {
              Column() {
                OmniMorphingPillTabs({
                  options: this.buildColumnOptions(),
                  selectedKey: this.normalizedDualColumnKey(),
                  isDark: this.isHudDark,
                  glassMode: true,
                  onSelect: (key: string) => {
                    const nextCols: number = key === 'double' ? 2 : (key === 'single' ? 1 : 0);
                    this.onSelectColumnCount(nextCols);
                  },
                })
              }
              .layoutWeight(1)
            } else {
              Text('单栏')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.columnCount === 1 ? this.pal().accent : this.resolvedGlassStyle().inkPrimaryHex)
                .height(32)
                .padding({ left: 14, right: 14 })
                .textAlign(TextAlign.Center)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .backgroundColor(this.columnCount === 1 ? weReadAccentSoftBg(this.pal()) : this.quietControlBg())
                .border({
                  width: WEREAD_TOKENS.hairlineBorderWidth,
                  color: this.columnCount === 1 ? this.pal().accent : this.subtleDividerColor(),
                })
                .onClick(() => {
                  this.onSelectColumnCount(1);
                })

              Text('双栏（横屏可用）')
                .fontSize(12)
                .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                .opacity(0.45)
                .height(32)
                .padding({ left: 14, right: 14 })
                .textAlign(TextAlign.Center)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .backgroundColor(this.quietControlBg())
                .border({
                  width: WEREAD_TOKENS.hairlineBorderWidth,
                  color: this.subtleDividerColor(),
                })
            }
          }
          .width('100%')
          .padding({ top: 12, bottom: 4 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({
          left: 18,
          right: 18,
          top: this.isSidePane ? 14 : 6,
          bottom: 14,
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

  private paragraphSummaryLabel(): string {
    if (!this.supportsEditorialTypography) {
      return '默认';
    }
    const indentText: string = this.firstLineIndent ? '缩进' : '无缩进';
    let spacingText: string = '适中';
    if (this.paragraphSpacingEm < 0.4) {
      spacingText = '紧凑';
    } else if (this.paragraphSpacingEm > 0.65) {
      spacingText = '宽松';
    }
    return `${indentText} · ${spacingText}`;
  }

  private quietControlBg(): string {
    return this.pal().isDark ? '#1AFFFFFF' : '#0A000000';
  }

  private subtleDividerColor(): string {
    return this.pal().isDark ? '#1FFFFFFF' : '#14000000';
  }

  private formattedLineHeight(): string {
    const val: number = Math.round(this.lineHeightMultiplier * 10) / 10;
    return val.toFixed(1);
  }

  build() {
    OmniGlassSurface({
      glassStyle: this.resolvedGlassStyle(),
      radiusVp: OMNI_SHAPES.radiusSheet,
      enableBlur: true,
      shadowRadius: 14,
    }) {
      Scroll() {
        Column({ space: 0 }) {
          if (!this.isSidePane) {
            WeReadSheetDragHandle({ isDark: this.isHudDark })
          }

          // Section 1: 字号 (primary row)
          Row({ space: 10 }) {
            Row({ space: 6 }) {
              Text('字号')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
              OmniSlidingNumber({
                valueText: `${this.fontSizePx}`,
                textColor: this.pal().primaryText,
                fontSizeVp: 14,
                weight: FontWeight.Bold,
              })
            }
            .width(56)
            .alignItems(VerticalAlign.Center)

            Text('A−')
              .id('hud_font_dec')
              .accessibilityText('A-')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fontSizePx <= 12 ? this.pal().secondaryText : this.pal().primaryText)
              .opacity(this.fontSizePx <= 12 ? 0.4 : 1)
              .width(34)
              .height(32)
              .textAlign(TextAlign.Center)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.quietControlBg())
              .border({
                width: WEREAD_TOKENS.hairlineBorderWidth,
                color: this.subtleDividerColor(),
              })
              .onClick(() => {
                this.onFontSizeChange(Math.max(12, this.fontSizePx - 1));
              })

            Slider({
              value: Math.max(12, Math.min(36, this.fontSizePx)),
              min: 12,
              max: 36,
              step: 1,
              style: SliderStyle.OutSet,
            })
              .layoutWeight(1)
              .height(32)
              .trackThickness(3.5)
              .blockSize({ width: 16, height: 16 })
              .blockColor(this.pal().isDark ? '#EAECEF' : '#FFFFFF')
              .selectedColor(this.pal().accent)
              .trackColor(this.pal().isDark ? '#2EFFFFFF' : '#1F000000')
              .onChange((raw: number) => {
                const snapped = Math.max(12, Math.min(36, Math.round(raw)));
                if (snapped !== this.fontSizePx) {
                  this.onFontSizeChange(snapped);
                }
              })

            Text('A+')
              .id('hud_font_inc')
              .accessibilityText('A+')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fontSizePx >= 36 ? this.pal().secondaryText : this.pal().primaryText)
              .opacity(this.fontSizePx >= 36 ? 0.4 : 1)
              .width(34)
              .height(32)
              .textAlign(TextAlign.Center)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.quietControlBg())
              .border({
                width: WEREAD_TOKENS.hairlineBorderWidth,
                color: this.subtleDividerColor(),
              })
              .onClick(() => {
                this.onFontSizeChange(Math.min(36, this.fontSizePx + 1));
              })
          }
          .width('100%')
          .height(44)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 4, bottom: 8 })

          Divider()
            .strokeWidth(OMNI_SHAPES.hairlineWidth)
            .color(this.subtleDividerColor())

          // Section 2: 行距 & 边距 (compact 2-column stepper-scrubbers)
          Row({ space: 14 }) {
            Column() {
              TypographyCompactStepper({
                label: '行距',
                valueText: this.formattedLineHeight(),
                value: this.lineHeightMultiplier,
                minValue: 1.3,
                maxValue: 2.2,
                stepValue: 0.1,
                leftLabel: '紧',
                rightLabel: '松',
                leftId: 'hud_lh_dec',
                rightId: 'hud_lh_inc',
                isHudDark: this.pal().isDark,
                accentColor: this.pal().accent,
                primaryTextColor: this.pal().primaryText,
                secondaryTextColor: this.pal().secondaryText,
                trackBgColor: this.quietControlBg(),
                strokeColor: this.subtleDividerColor(),
                onChange: (raw: number) => {
                  const snapped = Math.max(1.3, Math.min(2.2, Math.round(raw * 10) / 10));
                  if (Math.abs(snapped - this.lineHeightMultiplier) >= 0.05) {
                    this.onLineHeightChange(snapped);
                  }
                },
              })
            }
            .layoutWeight(1)

            Column() {
              TypographyCompactStepper({
                label: '边距',
                valueText: `${this.horizontalMarginDp}`,
                value: this.horizontalMarginDp,
                minValue: 12,
                maxValue: 40,
                stepValue: 4,
                leftLabel: '小',
                rightLabel: '大',
                leftId: 'hud_margin_dec',
                rightId: 'hud_margin_inc',
                isHudDark: this.pal().isDark,
                accentColor: this.pal().accent,
                primaryTextColor: this.pal().primaryText,
                secondaryTextColor: this.pal().secondaryText,
                trackBgColor: this.quietControlBg(),
                strokeColor: this.subtleDividerColor(),
                onChange: (raw: number) => {
                  const snapped = Math.max(12, Math.min(40, Math.round(raw)));
                  if (snapped !== this.horizontalMarginDp) {
                    this.onHorizontalMarginChange(snapped);
                  }
                },
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 12, bottom: 14 })

          Divider()
            .strokeWidth(OMNI_SHAPES.hairlineWidth)
            .color(this.subtleDividerColor())

          // Section 3: 字体 & 段落 (restrained 2-column triggers + compact inline drawer)
          Column({ space: 10 }) {
            Row({ space: 10 }) {
              Column() {
                TypographySectionTrigger({
                  title: '字体',
                  summary: this.fontFamilyLabel(),
                  active: this.subPanel === 'FONT_FAMILY',
                  isTriggerEnabled: true,
                  accentColor: this.pal().accent,
                  activeBgColor: weReadAccentSoftBg(this.pal()),
                  bgColor: this.quietControlBg(),
                  primaryTextColor: this.pal().primaryText,
                  secondaryTextColor: this.pal().secondaryText,
                  strokeColor: this.subtleDividerColor(),
                  onTap: () => {
                    this.subPanel = this.subPanel === 'FONT_FAMILY' ? 'NONE' : 'FONT_FAMILY';
                  },
                })
              }
              .layoutWeight(1)

              Column() {
                TypographySectionTrigger({
                  title: '段落',
                  summary: this.paragraphSummaryLabel(),
                  active: this.subPanel === 'INDENT_AND_SPACING',
                  isTriggerEnabled: this.supportsEditorialTypography,
                  accentColor: this.pal().accent,
                  activeBgColor: weReadAccentSoftBg(this.pal()),
                  bgColor: this.quietControlBg(),
                  primaryTextColor: this.pal().primaryText,
                  secondaryTextColor: this.pal().secondaryText,
                  strokeColor: this.subtleDividerColor(),
                  onTap: () => {
                    this.subPanel = this.subPanel === 'INDENT_AND_SPACING' ? 'NONE' : 'INDENT_AND_SPACING';
                  },
                })
              }
              .layoutWeight(1)
            }
            .width('100%')

            if (this.subPanel === 'FONT_FAMILY') {
              Column({ space: 10 }) {
                Scroll() {
                  Row({ space: 8 }) {
                    ForEach(FONT_FAMILY_OPTIONS, (opt: FontFamilyOption) => {
                      Text(opt.label)
                        .height(32)
                        .borderRadius(OMNI_SHAPES.radiusPill)
                        .padding({ left: 14, right: 14 })
                        .fontSize(12)
                        .fontWeight(this.fontFamilyWire === opt.wire ? FontWeight.Medium : FontWeight.Regular)
                        .textAlign(TextAlign.Center)
                        .fontColor(this.fontFamilyWire === opt.wire ? this.pal().accent : this.pal().primaryText)
                        .backgroundColor(this.fontFamilyWire === opt.wire ? weReadAccentSoftBg(this.pal()) : this.quietControlBg())
                        .border({
                          width: WEREAD_TOKENS.hairlineBorderWidth,
                          color: this.fontFamilyWire === opt.wire ? this.pal().accent : this.subtleDividerColor(),
                        })
                        .onClick(() => {
                          this.onFontFamilyChange(opt.wire);
                        })
                    }, (opt: FontFamilyOption) => `${opt.wire}_${this.fontFamilyWire === opt.wire}_${this.isHudDark}`)

                    if (this.onImportCustomFontClick !== null) {
                      Row({ space: 4 }) {
                        WeReadLineIcon({
                          iconName: 'plus',
                          iconSize: 13,
                          iconColor: this.pal().primaryText,
                          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                        })
                        Text('导入')
                          .fontSize(12)
                          .fontColor(this.pal().primaryText)
                      }
                      .height(32)
                      .padding({ left: 12, right: 13 })
                      .borderRadius(OMNI_SHAPES.radiusPill)
                      .backgroundColor(this.quietControlBg())
                      .border({
                        width: WEREAD_TOKENS.hairlineBorderWidth,
                        color: this.subtleDividerColor(),
                      })
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => {
                        if (this.onImportCustomFontClick !== null) {
                          this.onImportCustomFontClick();
                        }
                      })
                    }
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')

                if (this.customFonts.length > 0) {
                  Column() {
                    ForEach(this.customFonts, (cf: CustomFontRecord, idx: number) => {
                      Column() {
                        if (idx > 0) {
                          Divider()
                            .strokeWidth(OMNI_SHAPES.hairlineWidth)
                            .color(this.subtleDividerColor())
                            .margin({ left: 12, right: 12 })
                        }
                        Row() {
                          Column({ space: 1 }) {
                            Text(cf.displayName)
                              .fontSize(13)
                              .fontWeight(`custom:${cf.fontId}` === this.fontFamilyWire ? FontWeight.Medium : FontWeight.Regular)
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
                              .padding({ left: 10, right: 4, top: 6, bottom: 6 })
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
                        .constraintSize({ minHeight: 42 })
                        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                        .alignItems(VerticalAlign.Center)
                        .onClick(() => {
                          this.onFontFamilyChange(`custom:${cf.fontId}`);
                        })
                      }
                      .width('100%')
                    }, (cf: CustomFontRecord) => `${cf.fontId}_${this.fontFamilyWire === 'custom:' + cf.fontId}_${this.isHudDark}`)
                  }
                  .width('100%')
                  .borderRadius(OMNI_SHAPES.radiusControl)
                  .backgroundColor(this.quietControlBg())
                  .border({
                    width: WEREAD_TOKENS.hairlineBorderWidth,
                    color: this.subtleDividerColor(),
                  })
                }
              }
              .width('100%')
            } else if (this.subPanel === 'INDENT_AND_SPACING') {
              Column() {
                Row() {
                  Text('首行缩进')
                    .fontSize(13)
                    .fontColor(this.pal().primaryText)
                  Blank()
                  Toggle({ type: ToggleType.Switch, isOn: this.firstLineIndent })
                    .selectedColor(this.pal().accent)
                    .onChange((isOn: boolean) => {
                      if (isOn !== this.firstLineIndent) {
                        this.onFirstLineIndentChange(isOn);
                      }
                    })
                }
                .width('100%')
                .height(42)
                .alignItems(VerticalAlign.Center)

                Divider()
                  .strokeWidth(OMNI_SHAPES.hairlineWidth)
                  .color(this.subtleDividerColor())

                Row({ space: 8 }) {
                  Text('段距')
                    .fontSize(13)
                    .fontColor(this.pal().primaryText)
                  Blank()
                  ForEach(PARAGRAPH_SPACING_OPTIONS, (opt: ParagraphSpacingOption) => {
                    Text(opt.label)
                      .height(30)
                      .borderRadius(OMNI_SHAPES.radiusPill)
                      .padding({ left: 13, right: 13 })
                      .fontSize(12)
                      .fontWeight(Math.abs(this.paragraphSpacingEm - opt.value) < 0.08 ? FontWeight.Medium : FontWeight.Regular)
                      .textAlign(TextAlign.Center)
                      .fontColor(Math.abs(this.paragraphSpacingEm - opt.value) < 0.08 ? this.pal().accent : this.pal().primaryText)
                      .backgroundColor(Math.abs(this.paragraphSpacingEm - opt.value) < 0.08 ? weReadAccentSoftBg(this.pal()) : (this.pal().isDark ? '#14FFFFFF' : '#FFFFFF'))
                      .border({
                        width: WEREAD_TOKENS.hairlineBorderWidth,
                        color: Math.abs(this.paragraphSpacingEm - opt.value) < 0.08 ? this.pal().accent : this.subtleDividerColor(),
                      })
                      .onClick(() => {
                        this.onParagraphSpacingChange(opt.value);
                      })
                  }, (opt: ParagraphSpacingOption) => `ps_${opt.value}_${Math.abs(this.paragraphSpacingEm - opt.value) < 0.08}_${this.isHudDark}`)
                }
                .width('100%')
                .height(46)
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .padding({ left: 12, right: 12 })
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.quietControlBg())
              .border({
                width: WEREAD_TOKENS.hairlineBorderWidth,
                color: this.subtleDividerColor(),
              })
            }
          }
          .width('100%')
          .padding({ top: 12, bottom: 12 })

          if (this.pageTurnOptions.length > 0) {
            Divider()
              .strokeWidth(OMNI_SHAPES.hairlineWidth)
              .color(this.subtleDividerColor())

            // Section 4: 翻页 (clean inline segmented row)
            Row({ space: 12 }) {
              Text('翻页')
                .id('hud_page_turn_capsule')
                .accessibilityText('翻页方式')
                .accessibilityDescription('翻页方式')
                .fontSize(13)
                .fontColor(this.pal().secondaryText)
                .flexShrink(0)

              Column() {
                OmniMorphingPillTabs({
                  options: this.buildPageTurnSegmentedOptions(),
                  selectedKey: this.selectedPageTurnWire(),
                  isDark: this.isHudDark,
                  glassMode: true,
                  onSelect: (wire: string) => {
                    this.onSelectPageTurnOption(wire);
                  },
                })
              }
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 12, bottom: 4 })
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding({
          left: 18,
          right: 18,
          top: this.isSidePane ? 14 : 6,
          bottom: 14,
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
