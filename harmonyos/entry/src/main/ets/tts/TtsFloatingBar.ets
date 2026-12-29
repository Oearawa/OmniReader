import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import {
  OMNI_SHAPES,
  OmniGlassStyle,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSurface, OmniPressable } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import { WeReadPalette, getWeReadPalette } from '../common/WeReadTheme';
import { TtsEngineSnapshot } from './TtsPlaybackEngine';
import {
  TtsSleepTimerController,
  TtsSleepTimerMode,
  TtsSleepTimerState,
  createOffSleepTimerState,
  formatSleepTimerShortLabel,
  getSleepTimerModeLabel,
} from './TtsSleepTimerController';

const SPEED_PRESETS: number[] = [0.75, 1.0, 1.25, 1.5, 2.0];
const TIMER_MODES: TtsSleepTimerMode[] = ['off', 'minutes_15', 'minutes_30', 'minutes_60', 'end_of_chapter'];

/**
 * Single-layer frosted-glass floating TTS playback bar,
 * visually aligned with Reader HUD sheets and Android `TtsFloatingBar.kt`.
 */
@Component
export struct TtsFloatingBar {
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop snapshot: TtsEngineSnapshot;
  @Prop isDark: boolean = false;
  @Prop showBackToReading: boolean = false;
  sleepTimerController: TtsSleepTimerController | null = null;
  onTogglePlayPause: () => void = () => {};
  onPreviousSentence: (() => void) | null = null;
  onNextSentence: (() => void) | null = null;
  onNextChapter: () => void = () => {};
  onCycleSpeed: (nextSpeed: number) => void = () => {};
  onSelectSleepTimerMode: (mode: TtsSleepTimerMode) => void = () => {};
  onToggleFollowReading: () => void = () => {};
  onToggleBackgroundPlayback: (() => void) | null = null;
  onOpenVoiceAndSkipSheet: (() => void) | null = null;
  onBackToReading: () => void = () => {};
  onClose: () => void = () => {};

  @State collapsed: boolean = false;
  @State showTimerMenu: boolean = false;
  @State timerState: TtsSleepTimerState = createOffSleepTimerState();
  @State offsetX: number = 0;
  @State offsetY: number = 0;
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private detachTimerListener: (() => void) | null = null;

  aboutToAppear(): void {
    if (this.sleepTimerController !== null) {
      this.detachTimerListener = this.sleepTimerController.addListener((st: TtsSleepTimerState) => {
        this.timerState = st;
      });
    }
  }

  aboutToDisappear(): void {
    if (this.detachTimerListener !== null) {
      this.detachTimerListener();
      this.detachTimerListener = null;
    }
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

  private accentPillBg(): string {
    return this.isDark ? '#283B9EFF' : '#181B88EE';
  }

  private getNextSpeed(): number {
    for (let i = 0; i < SPEED_PRESETS.length; i++) {
      if (SPEED_PRESETS[i] > this.snapshot.speed + 0.05) {
        return SPEED_PRESETS[i];
      }
    }
    return SPEED_PRESETS[0];
  }

  build() {
    if (this.snapshot.status === 'ERROR' || this.snapshot.status === 'PLAYING' || this.snapshot.status === 'PAUSED') {
      Column() {
        if (this.collapsed) {
          Column() {
            OmniGlassSurface({
              glassStyle: this.resolvedGlassStyle(),
              radiusVp: OMNI_SHAPES.radiusPill,
              enableBlur: true,
              shadowRadius: 14,
            }) {
              Row({ space: 8 }) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(
                    this.snapshot.status === 'PLAYING'
                      ? this.pal().accent
                      : (this.snapshot.status === 'ERROR' ? this.pal().danger : this.resolvedGlassStyle().inkSecondaryHex),
                  )

                Text(
                  this.snapshot.status === 'PLAYING'
                    ? '听书中'
                    : (this.snapshot.status === 'ERROR' ? '朗读异常' : '已暂停'),
                )
                  .fontSize(12)
                  .fontColor(this.snapshot.status === 'ERROR' ? this.pal().danger : this.resolvedGlassStyle().inkPrimaryHex)
                  .fontWeight(FontWeight.Medium)

                if (this.snapshot.status !== 'ERROR') {
                  OmniPressable({
                    onTap: () => {
                      this.onTogglePlayPause();
                    },
                  }) {
                    Row() {
                      WeReadLineIcon({
                        iconName: this.snapshot.status === 'PLAYING' ? 'pause' : 'play',
                        iconSize: 13,
                        iconColor: this.pal().accent,
                        strokeWidthPx: 1.8,
                      })
                    }
                    .id('tts_bar_toggle_collapsed')
                    .accessibilityText(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                    .width(28)
                    .height(28)
                    .borderRadius(14)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.accentPillBg())
                  }
                }

                OmniPressable({
                  onTap: () => {
                    this.collapsed = false;
                  },
                }) {
                  Row() {
                    WeReadLineIcon({
                      iconName: 'chevronUp',
                      iconSize: 13,
                      iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                      strokeWidthPx: 1.8,
                    })
                  }
                  .id('tts_bar_expand')
                  .accessibilityText('展开')
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor(this.quietFill())
                }
              }
              .alignItems(VerticalAlign.Center)
              .padding({ left: 14, right: 8, top: 7, bottom: 7 })
            }
          }
        } else {
          Column() {
            OmniGlassSurface({
              glassStyle: this.resolvedGlassStyle(),
              radiusVp: OMNI_SHAPES.radiusSheet,
              enableBlur: true,
              shadowRadius: 16,
            }) {
              Column({ space: 10 }) {
                // Tier 1: Header with live dot, title, sentence progress, collapse & close
                Row({ space: 8 }) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(4)
                    .backgroundColor(
                      this.snapshot.status === 'PLAYING'
                        ? this.pal().accent
                        : (this.snapshot.status === 'ERROR' ? this.pal().danger : this.resolvedGlassStyle().inkSecondaryHex),
                    )

                  Text(`${this.snapshot.bookTitle} · ${this.snapshot.chapterTitle}`)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (this.snapshot.status !== 'ERROR' && this.snapshot.totalSentences > 0) {
                    Text(`${this.snapshot.sentenceIndex + 1}/${this.snapshot.totalSentences}`)
                      .fontSize(11)
                      .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                      .maxLines(1)
                  }

                  OmniPressable({
                    onTap: () => {
                      this.collapsed = true;
                    },
                  }) {
                    Row() {
                      WeReadLineIcon({
                        iconName: 'chevronDown',
                        iconSize: 13,
                        iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                        strokeWidthPx: 1.8,
                      })
                    }
                    .id('tts_bar_collapse')
                    .accessibilityText('收起')
                    .width(28)
                    .height(28)
                    .borderRadius(14)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.quietFill())
                  }

                  OmniPressable({
                    onTap: () => {
                      this.onClose();
                    },
                  }) {
                    Row() {
                      WeReadLineIcon({
                        iconName: 'close',
                        iconSize: 13,
                        iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                        strokeWidthPx: 1.8,
                      })
                    }
                    .id('tts_bar_close')
                    .accessibilityText('关闭')
                    .width(28)
                    .height(28)
                    .borderRadius(14)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.quietFill())
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                // Tier 2: Current sentence preview
                Text(
                  this.snapshot.status === 'ERROR'
                    ? (this.snapshot.errorMessage.length > 0 ? this.snapshot.errorMessage : '语音引擎不可用')
                    : (this.snapshot.currentSentenceText.length > 0 ? this.snapshot.currentSentenceText : '准备朗读…'),
                )
                  .fontSize(12)
                  .lineHeight(18)
                  .fontColor(this.snapshot.status === 'ERROR' ? this.pal().danger : this.resolvedGlassStyle().inkSecondaryHex)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                // Tier 3: Primary transport row
                if (this.snapshot.status !== 'ERROR') {
                  Row({ space: 8 }) {
                    if (this.onPreviousSentence !== null) {
                      Button('上句')
                        .type(ButtonType.Normal)
                        .layoutWeight(1)
                        .height(34)
                        .borderRadius(17)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                        .backgroundColor(this.quietFill())
                        .onClick(() => {
                          if (this.onPreviousSentence !== null) {
                            this.onPreviousSentence();
                          }
                        })
                    }

                    Row({ space: 5 }) {
                      WeReadLineIcon({
                        iconName: this.snapshot.status === 'PLAYING' ? 'pause' : 'play',
                        iconSize: 13,
                        iconColor: this.pal().accent,
                        strokeWidthPx: 1.9,
                      })
                      Text(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal().accent)
                    }
                    .id('tts_bar_toggle')
                    .accessibilityText(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                    .layoutWeight(1.35)
                    .height(34)
                    .borderRadius(17)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.accentPillBg())
                    .onClick(() => {
                      this.onTogglePlayPause();
                    })

                    if (this.onNextSentence !== null) {
                      Button('下句')
                        .type(ButtonType.Normal)
                        .layoutWeight(1)
                        .height(34)
                        .borderRadius(17)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                        .backgroundColor(this.quietFill())
                        .onClick(() => {
                          if (this.onNextSentence !== null) {
                            this.onNextSentence();
                          }
                        })
                    }

                    Row({ space: 3 }) {
                      Text('下章')
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                      WeReadLineIcon({
                        iconName: 'skipNext',
                        iconSize: 12,
                        iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                        strokeWidthPx: 1.7,
                      })
                    }
                    .id('tts_bar_next')
                    .accessibilityText('下一章')
                    .layoutWeight(1.1)
                    .height(34)
                    .borderRadius(17)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.quietFill())
                    .onClick(() => {
                      this.onNextChapter();
                    })
                  }
                  .width('100%')
                }

                Divider()
                  .strokeWidth(0.5)
                  .color(this.resolvedGlassStyle().strokeOuterHex)

                // Tier 4: Utility row (speed, settings, follow, timer)
                Row({ space: 8 }) {
                  Button(`${this.snapshot.speed}x`)
                    .id('tts_bar_speed')
                    .accessibilityText(`语速 ${this.snapshot.speed}x`)
                    .type(ButtonType.Normal)
                    .layoutWeight(1)
                    .height(30)
                    .borderRadius(15)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                    .backgroundColor(this.quietFill())
                    .onClick(() => {
                      this.onCycleSpeed(this.getNextSpeed());
                    })

                  if (this.onOpenVoiceAndSkipSheet !== null) {
                    Button('设置')
                      .id('tts_bar_voice')
                      .accessibilityText('听书设置与跳过规则')
                      .type(ButtonType.Normal)
                      .layoutWeight(1)
                      .height(30)
                      .borderRadius(15)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                      .backgroundColor(this.quietFill())
                      .onClick(() => {
                        if (this.onOpenVoiceAndSkipSheet !== null) {
                          this.onOpenVoiceAndSkipSheet();
                        }
                      })
                  }

                  Button(this.showBackToReading ? '回朗读' : ((this.snapshot.followReading ?? true) ? '跟随中' : '跟随'))
                    .type(ButtonType.Normal)
                    .layoutWeight(1)
                    .height(30)
                    .borderRadius(15)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor((this.snapshot.followReading ?? true) || this.showBackToReading ? this.pal().accent : this.resolvedGlassStyle().inkSecondaryHex)
                    .backgroundColor((this.snapshot.followReading ?? true) || this.showBackToReading ? this.accentPillBg() : this.quietFill())
                    .onClick(() => {
                      if (this.showBackToReading) {
                        this.onBackToReading();
                      } else {
                        this.onToggleFollowReading();
                      }
                    })

                  Button(formatSleepTimerShortLabel(this.timerState))
                    .id('tts_bar_timer')
                    .type(ButtonType.Normal)
                    .layoutWeight(1)
                    .height(30)
                    .borderRadius(15)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.timerState.mode !== 'off' ? this.pal().accent : this.resolvedGlassStyle().inkPrimaryHex)
                    .backgroundColor(this.timerState.mode !== 'off' ? this.accentPillBg() : this.quietFill())
                    .onClick(() => {
                      this.showTimerMenu = !this.showTimerMenu;
                    })
                }
                .width('100%')

                if (this.showTimerMenu) {
                  Divider().strokeWidth(0.5).color(this.resolvedGlassStyle().strokeOuterHex)
                  Row({ space: 6 }) {
                    ForEach(TIMER_MODES, (mode: TtsSleepTimerMode) => {
                      Button(getSleepTimerModeLabel(mode))
                        .type(ButtonType.Normal)
                        .layoutWeight(1)
                        .height(28)
                        .borderRadius(14)
                        .fontSize(11)
                        .fontColor(this.timerState.mode === mode ? this.pal().accent : this.resolvedGlassStyle().inkPrimaryHex)
                        .backgroundColor(this.timerState.mode === mode ? this.accentPillBg() : this.quietFill())
                        .onClick(() => {
                          this.onSelectSleepTimerMode(mode);
                          this.showTimerMenu = false;
                        })
                    }, (mode: TtsSleepTimerMode) => `${mode}_${this.timerState.mode === mode}`)
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 392 })
          .padding({ left: 16, right: 16 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .translate({ x: this.offsetX, y: this.offsetY })
      .gesture(
        PanGesture()
          .onActionStart(() => {
            this.dragStartX = this.offsetX;
            this.dragStartY = this.offsetY;
          })
          .onActionUpdate((event: GestureEvent) => {
            this.offsetX = Math.max(-180, Math.min(180, this.dragStartX + event.offsetX));
            this.offsetY = Math.max(-420, Math.min(120, this.dragStartY + event.offsetY));
          }),
      )
      .margin({ bottom: 18 + this.bottomSafeAreaVp })
    }
  }
}
