import {
  TtsSkipRuleConfig,
  TtsVoiceOption,
  applyTtsSkipRules,
  createDefaultTtsSkipRuleConfig,
} from 'core_model';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPrimaryPillButton,
  WeReadSheetDragHandle,
  getWeReadPalette,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';

const SAMPLE_TTS_PREVIEW: string =
  '第一章 启程（注：修订版）\n正文访问 https://example.com 了解更多。\n=========\n主角推开石门。';

/**
 * Standalone HarmonyOS TTS system voice selector & narration skip-rule sheet.
 */
@Component
export struct TtsVoiceAndSkipView {
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop voices: TtsVoiceOption[] = [];
  @Prop selectedVoiceId: string = '';
  @Prop @Watch('onSkipConfigChanged') skipConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  @Prop isDark: boolean = false;
  onSelectVoice: (voiceId: string | null) => void = () => {};
  onSaveSkipConfig: (config: TtsSkipRuleConfig) => void = () => {};
  onDismiss: () => void = () => {};

  @State private skipBracketed: boolean = true;
  @State private skipUrls: boolean = true;
  @State private skipSymbols: boolean = true;
  @State private customPatternsText: string = '';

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
    this.customPatternsText = this.skipConfig.customSkipPatterns.join('\n');
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  private buildDraftConfig(): TtsSkipRuleConfig {
    const rawLines = this.customPatternsText.split('\n');
    const patterns: string[] = [];
    for (let i = 0; i < rawLines.length; i++) {
      const trimmed = rawLines[i].trim();
      if (trimmed.length > 0) {
        patterns.push(trimmed);
      }
    }
    return {
      skipBracketedNotes: this.skipBracketed,
      skipUrlsAndEmails: this.skipUrls,
      skipSymbolOnlyLines: this.skipSymbols,
      customSkipPatterns: patterns,
    };
  }

  private previewFiltered(): string {
    const res = applyTtsSkipRules(SAMPLE_TTS_PREVIEW, this.buildDraftConfig());
    return res.length > 0 ? res : '（过滤后无内容）';
  }

  @Builder
  private VoiceRow(title: string, subtitle: string, selected: boolean, onClickAction: () => void) {
    Row() {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(13)
          .fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(selected ? this.pal().accent : this.pal().primaryText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(subtitle)
          .fontSize(11)
          .fontColor(this.pal().secondaryText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (selected) {
        WeReadLineIcon({
          iconName: 'check',
          iconSize: 15,
          iconColor: this.pal().accent,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .onClick(() => {
      onClickAction();
    })
  }

  @Builder
  private SkipSwitchRow(title: string, subtitle: string, checked: boolean, onToggle: (v: boolean) => void) {
    Row() {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().primaryText)
        Text(subtitle)
          .fontSize(11)
          .fontColor(this.pal().secondaryText)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: checked })
        .selectedColor(this.pal().accent)
        .onChange((isOn: boolean) => {
          onToggle(isOn);
        })
    }
    .width('100%')
  }

  build() {
    Column() {
      Blank()
        .width('100%')
        .layoutWeight(1)
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        WeReadSheetDragHandle({ isDark: this.isDark })

        Scroll() {
          Column({ space: 12 }) {
          Row() {
            Text('听书音色与跳过规则')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)
            Blank()
            Text('关闭')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().accent)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                this.onDismiss();
              })
          }
          .width('100%')

          Text('系统音色')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().primaryText)
            .width('100%')

          Column() {
            this.VoiceRow('系统默认音色', '使用系统默认语音', this.selectedVoiceId.length === 0, () => {
              this.onSelectVoice(null);
            })

            if (this.voices.length === 0) {
              Divider().strokeWidth(0.5).color(this.pal().hairline)
              Text('暂无其他可选音色，将使用系统默认语音')
                .fontSize(12)
                .fontColor(this.pal().secondaryText)
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .width('100%')
            } else {
              ForEach(this.voices.slice(0, 12), (voice: TtsVoiceOption) => {
                Divider().strokeWidth(0.5).color(this.pal().hairline)
                this.VoiceRow(
                  voice.displayName,
                  `${voice.locale} · ${voice.isNetworkRequired ? '在线' : '离线'}`,
                  this.selectedVoiceId === voice.voiceId,
                  () => {
                    this.onSelectVoice(voice.voiceId);
                  },
                )
              }, (voice: TtsVoiceOption) => `${voice.voiceId}_${this.selectedVoiceId === voice.voiceId}`)
            }
          }
          .width('100%')
          .backgroundColor(this.pal().controlBg)
          .borderRadius(12)
          .border({ width: 0.5, color: this.pal().hairline })

          Divider().strokeWidth(0.5).color(this.pal().hairline)

          Text('朗读跳过规则')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().primaryText)
            .width('100%')

          this.SkipSwitchRow('跳过括号内注释/旁白', '（…）(…)【…】[…]', this.skipBracketed, (v: boolean) => {
            this.skipBracketed = v;
          })
          this.SkipSwitchRow('跳过网址与邮箱', 'http(s)://、www.、邮箱', this.skipUrls, (v: boolean) => {
            this.skipUrls = v;
          })
          this.SkipSwitchRow('跳过纯符号分割线', '===、---、*** 等符号行', this.skipSymbols, (v: boolean) => {
            this.skipSymbols = v;
          })

          TextArea({ text: this.customPatternsText, placeholder: '自定义跳过正则（每行一条），例如：PS[:：].*' })
            .width('100%')
            .height(72)
            .fontSize(12)
            .fontColor(this.pal().primaryText)
            .backgroundColor(this.pal().controlBg)
            .borderRadius(10)
            .onChange((val: string) => {
              this.customPatternsText = val;
            })

          Column({ space: 4 }) {
            Text('朗读过滤预览')
              .fontSize(11)
              .fontColor(this.pal().secondaryText)
              .width('100%')
            Text(this.previewFiltered())
              .fontSize(12)
              .lineHeight(18)
              .fontColor(this.pal().primaryText)
              .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor(this.pal().controlBg)
          .borderRadius(10)

          Row() {
            Blank()
            WeReadPrimaryPillButton({
              label: '保存规则',
              isDark: this.isDark,
              buttonId: 'tts_skip_save_btn',
              onTap: () => {
                this.onSaveSkipConfig(this.buildDraftConfig());
                this.onDismiss();
              },
            })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 6, bottom: 18 + this.bottomSafeAreaVp })
        }
        .layoutWeight(1)
        .width('100%')
      }
      .constraintSize({ maxHeight: '82%' })
      .width('100%')
      .backgroundColor(this.pal().surface)
      .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet, bottomLeft: 0, bottomRight: 0 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}
