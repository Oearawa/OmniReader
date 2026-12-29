import {
  TtsSkipRuleConfig,
  TtsVoiceOption,
  applyTtsSkipRules,
  createDefaultTtsSkipRuleConfig,
} from 'core_model';
import {
  OMNI_SHAPES,
  OmniGlassStyle,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSheetSurface, OmniPressable } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  WEREAD_TOKENS,
  WeReadPalette,
  getWeReadPalette,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';

const SAMPLE_TTS_PREVIEW: string =
  '①注：日文中的双关注释。\n第一章 启程（注：修订版）\n访问 https://example.com\n=========\n主角推开石门。';

interface TtsSkipPresetItem {
  label: string;
  pattern: string;
}

interface TtsPitchPresetItem {
  label: string;
  pitch: number;
}

const TTS_PITCH_PRESETS: TtsPitchPresetItem[] = [
  { label: '低沉', pitch: 0.85 },
  { label: '自然', pitch: 1.0 },
  { label: '清亮', pitch: 1.15 },
  { label: '轻快', pitch: 1.25 },
];

const TTS_SKIP_PRESETS: TtsSkipPresetItem[] = [
  { label: '①注：脚注行', pattern: '^[①②③④⑤⑥⑦⑧⑨⑩]\\s*注[:：].*' },
  { label: 'PS / 作者说', pattern: '^(?:PS|P\\.S\\.|作者有话说|作者说)[:：].*' },
  { label: '求票 / 广告', pattern: '^.*(?:求月票|求推荐票|本章完|未完待续).*$' },
  { label: '【方括号】', pattern: '【[^】]*】' },
];

function escapeRegexLiteral(raw: string): string {
  return raw.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function isRegexValid(pattern: string): boolean {
  try {
    new RegExp(pattern, 'gm');
    return true;
  } catch {
    return false;
  }
}

@Component
struct TtsGlassVoiceRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isSelected: boolean = false;
  @Prop isDark: boolean = false;
  @Prop primaryInk: string = '#1C1D21';
  @Prop secondaryInk: string = '#7A7E86';
  @Prop accentColor: string = '#1B88EE';
  @Prop quietFill: string = '#0B000000';
  @Prop showPreview: boolean = false;
  onSelect: () => void = () => {};
  onPreview: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(14)
          .fontWeight(this.isSelected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.isSelected ? this.accentColor : this.primaryInk)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subtitle)
          .fontSize(11)
          .fontColor(this.secondaryInk)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.showPreview) {
        OmniPressable({
          onTap: () => {
            this.onPreview();
          },
        }) {
          Text('试听')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.primaryInk)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(999)
            .backgroundColor(this.quietFill)
        }
      }

      if (this.isSelected) {
        WeReadLineIcon({
          iconName: 'check',
          iconSize: 16,
          iconColor: this.accentColor,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onSelect();
    })
  }
}

@Component
struct TtsGlassSkipSwitchRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isChecked: boolean = false;
  @Prop primaryInk: string = '#1C1D21';
  @Prop secondaryInk: string = '#7A7E86';
  @Prop accentColor: string = '#1B88EE';
  onToggle: (v: boolean) => void = () => {};

  build() {
    Row() {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.primaryInk)
        Text(this.subtitle)
          .fontSize(11)
          .fontColor(this.secondaryInk)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isChecked })
        .selectedColor(this.accentColor)
        .onChange((isOn: boolean) => {
          if (isOn !== this.isChecked) {
            this.onToggle(isOn);
          }
        })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * Single-layer frosted-glass HarmonyOS TTS system voice selector & narration skip-rule sheet.
 */
@Component
export struct TtsVoiceAndSkipView {
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop voices: TtsVoiceOption[] = [];
  @Prop selectedVoiceId: string = '';
  @Prop @Watch('onSkipConfigChanged') skipConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  @Prop isDark: boolean = false;
  @Prop currentPitch: number = 1.0;
  @Prop backgroundPlaybackEnabled: boolean = true;
  @Prop currentSentencePreview: string = '';
  @Prop statusFeedback: string = '';
  onSelectVoice: (voiceId: string | null) => void = () => {};
  onSelectPitch: ((pitch: number) => void) | null = null;
  onToggleBackgroundPlayback: ((enabled: boolean) => void) | null = null;
  onOpenSystemTtsSettings: (() => void) | null = null;
  onPreviewVoice: ((voiceId: string | null) => void) | null = null;
  onSaveSkipConfig: (config: TtsSkipRuleConfig) => void = () => {};
  onDismiss: () => void = () => {};

  @State private activeTab: number = 0; // 0 = 音色, 1 = 跳过规则
  @State private skipBracketed: boolean = true;
  @State private skipUrls: boolean = true;
  @State private skipSymbols: boolean = true;
  @State private customPatterns: string[] = [];
  @State private ruleDraft: string = '';
  @State private useRegexMode: boolean = false;
  @State private draftError: string = '';

  aboutToAppear(): void {
    this.syncFromSkipConfig();
  }

  private onSkipConfigChanged(): void {
    this.syncFromSkipConfig();
  }

  private syncFromSkipConfig(): void {
    this.skipBracketed = this.skipConfig.skipBracketedNotes;
    this.skipUrls = this.skipConfig.skipUrlsAndEmails;
    this.skipSymbols = this.skipConfig.skipSymbolOnlyLines;
    this.customPatterns = this.skipConfig.customSkipPatterns.slice();
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  private resolvedGlassStyle(): OmniGlassStyle {
    return resolveReaderGlassStyle(this.isDark ? '#14161A' : '#F6F5F1', this.isDark);
  }

  private quietFill(): string {
    return this.isDark ? '#18FFFFFF' : '#0B000000';
  }

  private accentFill(): string {
    return this.isDark ? '#283B9EFF' : '#161B88EE';
  }

  private activeChipFill(): string {
    return this.isDark ? '#2AFFFFFF' : '#D9FFFFFF';
  }

  private buildDraftConfig(): TtsSkipRuleConfig {
    return {
      skipBracketedNotes: this.skipBracketed,
      skipUrlsAndEmails: this.skipUrls,
      skipSymbolOnlyLines: this.skipSymbols,
      customSkipPatterns: this.customPatterns.slice(),
    };
  }

  private previewFiltered(): string {
    const src = this.currentSentencePreview.trim().length > 0
      ? this.currentSentencePreview.trim()
      : SAMPLE_TTS_PREVIEW;
    const res = applyTtsSkipRules(src, this.buildDraftConfig());
    return res.length > 0 ? res : '（过滤后无内容）';
  }

  private hasPattern(pattern: string): boolean {
    return this.customPatterns.indexOf(pattern) >= 0;
  }

  private togglePresetPattern(pattern: string): void {
    if (this.hasPattern(pattern)) {
      this.customPatterns = this.customPatterns.filter((p: string) => p !== pattern);
    } else {
      const next = this.customPatterns.slice();
      next.push(pattern);
      this.customPatterns = next;
    }
  }

  private tryAddDraftRule(): void {
    const trimmed = this.ruleDraft.trim();
    if (trimmed.length === 0) {
      this.draftError = '请输入要跳过的关键词或正则表达式';
      return;
    }
    let finalPattern = trimmed;
    if (this.useRegexMode) {
      if (!isRegexValid(trimmed)) {
        this.draftError = '正则语法有误，请检查括号或转义字符';
        return;
      }
    } else {
      finalPattern = escapeRegexLiteral(trimmed);
    }
    if (!this.hasPattern(finalPattern)) {
      const next = this.customPatterns.slice();
      next.push(finalPattern);
      this.customPatterns = next;
    }
    this.ruleDraft = '';
    this.draftError = '';
  }

  private removeCustomPatternAt(idx: number): void {
    const next: string[] = [];
    for (let i = 0; i < this.customPatterns.length; i++) {
      if (i !== idx) {
        next.push(this.customPatterns[i]);
      }
    }
    this.customPatterns = next;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#52000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        OmniGlassSheetSurface({
          isDark: this.isDark,
          radiusVp: OMNI_SHAPES.radiusSheet,
        }) {
          Column() {
            // Drag handle
            Row() {
              Row()
                .width(36)
                .height(4)
                .borderRadius(2)
                .backgroundColor(this.resolvedGlassStyle().strokeOuterHex)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 10, bottom: 6 })

            // Header with segmented tabs + Done
            Row() {
              Row({ space: 2 }) {
                Text('音色')
                  .fontSize(13)
                  .fontWeight(this.activeTab === 0 ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.activeTab === 0 ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().inkSecondaryHex)
                  .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                  .borderRadius(999)
                  .backgroundColor(this.activeTab === 0 ? this.activeChipFill() : Color.Transparent)
                  .onClick(() => {
                    this.activeTab = 0;
                  })

                Text('跳过规则')
                  .fontSize(13)
                  .fontWeight(this.activeTab === 1 ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.activeTab === 1 ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().inkSecondaryHex)
                  .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                  .borderRadius(999)
                  .backgroundColor(this.activeTab === 1 ? this.activeChipFill() : Color.Transparent)
                  .onClick(() => {
                    this.activeTab = 1;
                  })
              }
              .padding(3)
              .borderRadius(999)
              .backgroundColor(this.quietFill())

              Blank()

              Text('完成')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().accent)
                .padding({ left: 8, right: 4, top: 4, bottom: 4 })
                .onClick(() => {
                  this.onDismiss();
                })
            }
            .width('100%')
            .padding({ left: 20, right: 20, top: 4, bottom: 8 })
            .alignItems(VerticalAlign.Center)

            if (this.statusFeedback.length > 0) {
              Text(this.statusFeedback)
                .fontSize(12)
                .fontColor(this.pal().accent)
                .width('100%')
                .padding({ left: 20, right: 20, bottom: 6 })
            }

            Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)

            Scroll() {
              Column({ space: 10 }) {
                if (this.activeTab === 0) {
                  if (this.onSelectPitch !== null) {
                    Row() {
                      Text('音调质感')
                        .fontSize(12)
                        .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                      Blank()
                      Text(`${this.currentPitch.toFixed(2)}x`)
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal().accent)
                    }
                    .width('100%')

                    Row({ space: 8 }) {
                      ForEach(TTS_PITCH_PRESETS, (item: TtsPitchPresetItem) => {
                        Button(item.label)
                          .type(ButtonType.Normal)
                          .layoutWeight(1)
                          .height(34)
                          .borderRadius(17)
                          .fontSize(12)
                          .fontWeight(Math.abs(this.currentPitch - item.pitch) < 0.04 ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(Math.abs(this.currentPitch - item.pitch) < 0.04 ? this.pal().accent : this.resolvedGlassStyle().inkPrimaryHex)
                          .backgroundColor(Math.abs(this.currentPitch - item.pitch) < 0.04 ? this.accentFill() : this.quietFill())
                          .onClick(() => {
                            if (this.onSelectPitch !== null) {
                              this.onSelectPitch(item.pitch);
                            }
                          })
                      }, (item: TtsPitchPresetItem) => `${item.label}_${Math.abs(this.currentPitch - item.pitch) < 0.04}`)
                    }
                    .width('100%')

                    Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)
                  }

                  TtsGlassVoiceRow({
                    title: '系统默认音色',
                    subtitle: '跟随设备系统默认语音引擎',
                    isSelected: true,
                    isDark: this.isDark,
                    primaryInk: this.resolvedGlassStyle().inkPrimaryHex,
                    secondaryInk: this.resolvedGlassStyle().inkSecondaryHex,
                    accentColor: this.pal().accent,
                    quietFill: this.quietFill(),
                    showPreview: this.onPreviewVoice !== null,
                    onSelect: () => {
                      this.onSelectVoice(null);
                    },
                    onPreview: () => {
                      if (this.onPreviewVoice !== null) {
                        this.onPreviewVoice(null);
                      }
                    },
                  })

                  if (this.onToggleBackgroundPlayback !== null) {
                    Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)
                    TtsGlassSkipSwitchRow({
                      title: '后台播放',
                      subtitle: '切到后台或息屏时继续听书',
                      isChecked: this.backgroundPlaybackEnabled,
                      primaryInk: this.resolvedGlassStyle().inkPrimaryHex,
                      secondaryInk: this.resolvedGlassStyle().inkSecondaryHex,
                      accentColor: this.pal().accent,
                      onToggle: (v: boolean) => {
                        if (this.onToggleBackgroundPlayback !== null) {
                          this.onToggleBackgroundPlayback(v);
                        }
                      },
                    })
                  }

                  Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)
                  Text('当前使用鸿蒙系统默认语音引擎，可使用上方「音调质感」即时调整声音风格。')
                    .fontSize(11)
                    .lineHeight(16)
                    .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                    .width('100%')
                } else {
                  TtsGlassSkipSwitchRow({
                    title: '跳过括号内注释/旁白',
                    subtitle: '（注…）(PS…)【作者说…】',
                    isChecked: this.skipBracketed,
                    primaryInk: this.resolvedGlassStyle().inkPrimaryHex,
                    secondaryInk: this.resolvedGlassStyle().inkSecondaryHex,
                    accentColor: this.pal().accent,
                    onToggle: (v: boolean) => {
                      this.skipBracketed = v;
                    },
                  })
                  Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)
                  TtsGlassSkipSwitchRow({
                    title: '跳过网址与邮箱',
                    subtitle: 'http(s)://、www.、邮箱地址',
                    isChecked: this.skipUrls,
                    primaryInk: this.resolvedGlassStyle().inkPrimaryHex,
                    secondaryInk: this.resolvedGlassStyle().inkSecondaryHex,
                    accentColor: this.pal().accent,
                    onToggle: (v: boolean) => {
                      this.skipUrls = v;
                    },
                  })
                  Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)
                  TtsGlassSkipSwitchRow({
                    title: '跳过纯符号分割线',
                    subtitle: '===、---、*** 等分隔行',
                    isChecked: this.skipSymbols,
                    primaryInk: this.resolvedGlassStyle().inkPrimaryHex,
                    secondaryInk: this.resolvedGlassStyle().inkSecondaryHex,
                    accentColor: this.pal().accent,
                    onToggle: (v: boolean) => {
                      this.skipSymbols = v;
                    },
                  })
                  Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)

                  Text('常用跳过模板（点击启用/移除）')
                    .fontSize(12)
                    .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                    .width('100%')

                  Scroll() {
                    Row({ space: 8 }) {
                      ForEach(TTS_SKIP_PRESETS, (preset: TtsSkipPresetItem) => {
                        Text(this.hasPattern(preset.pattern) ? `✓ ${preset.label}` : `+ ${preset.label}`)
                          .fontSize(12)
                          .fontWeight(this.hasPattern(preset.pattern) ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.hasPattern(preset.pattern) ? this.pal().accent : this.resolvedGlassStyle().inkPrimaryHex)
                          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                          .borderRadius(999)
                          .backgroundColor(this.hasPattern(preset.pattern) ? this.accentFill() : this.quietFill())
                          .onClick(() => {
                            this.togglePresetPattern(preset.pattern);
                          })
                      }, (preset: TtsSkipPresetItem) => `${preset.label}_${this.hasPattern(preset.pattern)}`)
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')

                  Row() {
                    Text('自定义跳过规则')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    Blank()
                    Row({ space: 2 }) {
                      Text('关键词')
                        .fontSize(11)
                        .fontColor(!this.useRegexMode ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().inkSecondaryHex)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(999)
                        .backgroundColor(!this.useRegexMode ? this.activeChipFill() : Color.Transparent)
                        .onClick(() => {
                          this.useRegexMode = false;
                          this.draftError = '';
                        })
                      Text('正则')
                        .fontSize(11)
                        .fontColor(this.useRegexMode ? this.resolvedGlassStyle().inkPrimaryHex : this.resolvedGlassStyle().inkSecondaryHex)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(999)
                        .backgroundColor(this.useRegexMode ? this.activeChipFill() : Color.Transparent)
                        .onClick(() => {
                          this.useRegexMode = true;
                          this.draftError = '';
                        })
                    }
                    .padding(2)
                    .borderRadius(999)
                    .backgroundColor(this.quietFill())
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    TextInput({
                      text: this.ruleDraft,
                      placeholder: this.useRegexMode ? '例如：^第\\d+页$' : '输入不想朗读的词句',
                    })
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(12)
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                      .placeholderColor(this.resolvedGlassStyle().inkSecondaryHex)
                      .backgroundColor(this.quietFill())
                      .borderRadius(12)
                      .padding({ left: 12, right: 12 })
                      .onChange((val: string) => {
                        this.ruleDraft = val;
                        if (this.draftError.length > 0) {
                          this.draftError = '';
                        }
                      })

                    Button('添加')
                      .type(ButtonType.Normal)
                      .height(40)
                      .borderRadius(12)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal().accent)
                      .backgroundColor(this.accentFill())
                      .padding({ left: 14, right: 14 })
                      .onClick(() => {
                        this.tryAddDraftRule();
                      })
                  }
                  .width('100%')

                  if (this.draftError.length > 0) {
                    Text(this.draftError)
                      .fontSize(11)
                      .fontColor(this.pal().danger)
                      .width('100%')
                  }

                  if (this.customPatterns.length > 0) {
                    Column({ space: 6 }) {
                      ForEach(this.customPatterns, (pat: string, idx: number) => {
                        Row({ space: 8 }) {
                          Text(pat)
                            .fontSize(12)
                            .fontColor(isRegexValid(pat) ? this.resolvedGlassStyle().inkPrimaryHex : this.pal().danger)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                          if (!isRegexValid(pat)) {
                            Text('语法错')
                              .fontSize(10)
                              .fontColor(this.pal().danger)
                          }
                          Row() {
                            WeReadLineIcon({
                              iconName: 'close',
                              iconSize: 12,
                              iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                              strokeWidthPx: 1.8,
                            })
                          }
                          .width(24)
                          .height(24)
                          .borderRadius(12)
                          .justifyContent(FlexAlign.Center)
                          .alignItems(VerticalAlign.Center)
                          .onClick(() => {
                            this.removeCustomPatternAt(idx);
                          })
                        }
                        .width('100%')
                        .padding({ left: 12, right: 8, top: 7, bottom: 7 })
                        .borderRadius(10)
                        .backgroundColor(this.quietFill())
                        .alignItems(VerticalAlign.Center)
                      }, (pat: string, idx: number) => `${idx}_${pat}`)
                    }
                    .width('100%')
                  }

                  Column({ space: 4 }) {
                    Text(this.currentSentencePreview.trim().length > 0 ? '当前朗读句过滤预览' : '朗读过滤效果预览')
                      .fontSize(11)
                      .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                      .width('100%')
                    Text(this.previewFiltered())
                      .fontSize(12)
                      .lineHeight(18)
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                      .width('100%')
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(this.quietFill())
                  .borderRadius(12)

                  Button('保存并立即应用')
                    .id('tts_skip_save_btn')
                    .type(ButtonType.Normal)
                    .width('100%')
                    .height(42)
                    .borderRadius(21)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .backgroundColor(this.pal().accent)
                    .onClick(() => {
                      this.onSaveSkipConfig(this.buildDraftConfig());
                      this.onDismiss();
                    })
                }
              }
              .width('100%')
              .padding({ left: 20, right: 20, top: 12, bottom: 20 + this.bottomSafeAreaVp })
            }
            .constraintSize({ maxHeight: '68%' })
            .align(Alignment.TopStart)
            .scrollBar(BarState.Off)
            .width('100%')
          }
          .width('100%')
        }
      }
      .width('100%')
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}
