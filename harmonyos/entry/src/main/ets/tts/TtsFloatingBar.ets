import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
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
 * Minimalist WeRead-style floating TTS playback bar.
 * Stays visible across bookshelf, sources, and reader screens.
 */
@Component
export struct TtsFloatingBar {
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop snapshot: TtsEngineSnapshot;
  @Prop isDark: boolean = false;
  @Prop showBackToReading: boolean = false;
  sleepTimerController: TtsSleepTimerController | null = null;
  onTogglePlayPause: () => void = () => {};
  onNextChapter: () => void = () => {};
  onCycleSpeed: (nextSpeed: number) => void = () => {};
  onSelectSleepTimerMode: (mode: TtsSleepTimerMode) => void = () => {};
  onToggleFollowReading: () => void = () => {};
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
    return resolveReaderGlassStyle(this.isDark ? '#1B1C20' : '#FFFFFF', this.isDark);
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
    if (this.snapshot.status === 'ERROR') {
      Column() {
        OmniGlassSurface({
          glassStyle: this.resolvedGlassStyle(),
          radiusVp: OMNI_SHAPES.radiusSheet,
          enableBlur: true,
          shadowRadius: 14,
        }) {
          Row({ space: 8 }) {
            Text(this.snapshot.errorMessage.length > 0 ? this.snapshot.errorMessage : '语音朗读异常')
              .fontSize(12)
              .fontColor(this.pal().danger)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Button('关闭')
              .type(ButtonType.Normal)
              .height(26)
              .borderRadius(13)
              .fontSize(11)
              .fontColor(this.pal().primaryText)
              .backgroundColor(this.pal().controlBg)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                this.onClose();
              })
          }
          .width(280)
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .margin({ right: 16, bottom: 20 + this.bottomSafeAreaVp })
    } else if (this.snapshot.status === 'PLAYING' || this.snapshot.status === 'PAUSED') {
      Column() {
        if (this.collapsed) {
          Column() {
            OmniGlassSurface({
              glassStyle: this.resolvedGlassStyle(),
              radiusVp: OMNI_SHAPES.radiusSheet,
              enableBlur: true,
              shadowRadius: 14,
            }) {
              Row({ space: 6 }) {
                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(this.snapshot.status === 'PLAYING' ? this.pal().accent : this.resolvedGlassStyle().inkSecondaryHex)

                Text(this.snapshot.status === 'PLAYING' ? '听书中' : '已暂停')
                  .fontSize(12)
                  .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                  .fontWeight(FontWeight.Medium)

                OmniPressable({
                  onTap: () => {
                    this.onTogglePlayPause();
                  },
                }) {
                  Row() {
                    WeReadLineIcon({
                      iconName: this.snapshot.status === 'PLAYING' ? 'pause' : 'play',
                      iconSize: 15,
                      iconColor: this.pal().accent,
                      strokeWidthPx: 1.8,
                    })
                  }
                  .id('tts_bar_toggle_collapsed')
                  .accessibilityText(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                  .accessibilityDescription(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor(this.pal().isDark ? '#203B9EFF' : '#141B88EE')
                }

                OmniPressable({
                  onTap: () => {
                    this.collapsed = false;
                  },
                }) {
                  Row() {
                    WeReadLineIcon({
                      iconName: 'chevronUp',
                      iconSize: 15,
                      iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                      strokeWidthPx: 1.8,
                    })
                  }
                  .id('tts_bar_expand')
                  .accessibilityText('展开')
                  .accessibilityDescription('展开')
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor(this.pal().controlBg)
                }
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ left: OMNI_SPACING.insetCompact, right: OMNI_SPACING.space100, top: 6, bottom: 6 })
            }
          }
          .width(156)
        } else {
          Column() {
            OmniGlassSurface({
              glassStyle: this.resolvedGlassStyle(),
              radiusVp: OMNI_SHAPES.radiusSheet,
              enableBlur: true,
              shadowRadius: 16,
            }) {
              Column({ space: 10 }) {
                Row({ space: OMNI_SPACING.inlineDefault }) {
                  Column({ space: 2 }) {
                    Text(`${this.snapshot.bookTitle} · ${this.snapshot.chapterTitle}`)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.resolvedGlassStyle().inkPrimaryHex)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.snapshot.currentSentenceText || '准备朗读...')
                      .fontSize(11)
                      .fontColor(this.resolvedGlassStyle().inkSecondaryHex)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  OmniPressable({
                    onTap: () => {
                      this.collapsed = true;
                    },
                  }) {
                    Row() {
                      WeReadLineIcon({
                        iconName: 'chevronDown',
                        iconSize: 15,
                        iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                        strokeWidthPx: 1.8,
                      })
                    }
                    .id('tts_bar_collapse')
                    .accessibilityText('收起')
                    .accessibilityDescription('收起')
                    .width(28)
                    .height(28)
                    .borderRadius(14)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.pal().controlBg)
                  }
                }
                .width('100%')

                Divider()
                  .strokeWidth(OMNI_SHAPES.hairlineWidth)
                  .color(this.resolvedGlassStyle().strokeOuterHex)

                Row({ space: OMNI_SPACING.inlineDefault }) {
                  OmniPressable({
                    onTap: () => {
                      this.onTogglePlayPause();
                    },
                  }) {
                    Row({ space: OMNI_SPACING.inlineTight }) {
                      WeReadLineIcon({
                        iconName: this.snapshot.status === 'PLAYING' ? 'pause' : 'play',
                        iconSize: 14,
                        iconColor: this.pal().accent,
                        strokeWidthPx: 1.8,
                      })
                      Text(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal().accent)
                    }
                    .id('tts_bar_toggle')
                    .accessibilityText(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                    .accessibilityDescription(this.snapshot.status === 'PLAYING' ? '暂停' : '继续')
                    .height(30)
                    .borderRadius(15)
                    .padding({ left: OMNI_SPACING.insetCompact, right: OMNI_SPACING.insetCompact })
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.pal().isDark ? '#203B9EFF' : '#141B88EE')
                  }

                  OmniPressable({
                    onTap: () => {
                      this.onCycleSpeed(this.getNextSpeed());
                    },
                  }) {
                    Row() {
                      Text(`${this.snapshot.speed}x`)
                        .fontSize(12)
                        .fontColor(this.pal().primaryText)
                    }
                    .id('tts_bar_speed')
                    .accessibilityText(`语速 ${this.snapshot.speed}x`)
                    .height(30)
                    .borderRadius(15)
                    .padding({ left: 10, right: 10 })
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.pal().controlBg)
                  }

                  OmniPressable({
                    onTap: () => {
                      this.onNextChapter();
                    },
                  }) {
                    Row({ space: 3 }) {
                      WeReadLineIcon({
                        iconName: 'skipNext',
                        iconSize: 13,
                        iconColor: this.pal().primaryText,
                        strokeWidthPx: 1.8,
                      })
                      Text('下一章')
                        .fontSize(12)
                        .fontColor(this.pal().primaryText)
                    }
                    .id('tts_bar_next')
                    .accessibilityText('下一章')
                    .accessibilityDescription('下一章')
                    .height(30)
                    .borderRadius(15)
                    .padding({ left: 10, right: 10 })
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.pal().controlBg)
                  }

                  Blank()

                  OmniPressable({
                    onTap: () => {
                      this.onClose();
                    },
                  }) {
                    Row() {
                      WeReadLineIcon({
                        iconName: 'close',
                        iconSize: 14,
                        iconColor: this.resolvedGlassStyle().inkSecondaryHex,
                        strokeWidthPx: 1.8,
                      })
                    }
                    .id('tts_bar_close')
                    .accessibilityText('关闭')
                    .accessibilityDescription('关闭')
                    .width(30)
                    .height(30)
                    .borderRadius(15)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .backgroundColor(this.pal().controlBg)
                  }
                }
                .width('100%')

                Row({ space: 6 }) {
                  Button(this.showBackToReading ? '回到朗读' : ((this.snapshot.followReading ?? true) ? '跟随中' : '跟随'))
                    .type(ButtonType.Normal)
                    .height(26)
                    .borderRadius(13)
                    .fontSize(11)
                    .fontColor((this.snapshot.followReading ?? true) || this.showBackToReading ? this.pal().accent : this.pal().secondaryText)
                    .backgroundColor((this.snapshot.followReading ?? true) || this.showBackToReading ? (this.pal().isDark ? '#203B9EFF' : '#141B88EE') : this.pal().controlBg)
                    .padding({ left: 10, right: 10 })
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
                    .height(26)
                    .borderRadius(13)
                    .fontSize(11)
                    .fontColor(this.timerState.mode !== 'off' ? this.pal().accent : this.pal().primaryText)
                    .backgroundColor(this.timerState.mode !== 'off' ? (this.pal().isDark ? '#203B9EFF' : '#141B88EE') : this.pal().controlBg)
                    .padding({ left: 10, right: 10 })
                    .onClick(() => {
                      this.showTimerMenu = !this.showTimerMenu;
                    })

                  if (this.onOpenVoiceAndSkipSheet !== null) {
                    Button('音色')
                      .id('tts_bar_voice')
                      .accessibilityText('音色与跳过规则')
                      .type(ButtonType.Normal)
                      .height(26)
                      .borderRadius(13)
                      .fontSize(11)
                      .fontColor((this.snapshot.selectedVoiceId ?? '').length > 0 ? this.pal().accent : this.pal().primaryText)
                      .backgroundColor((this.snapshot.selectedVoiceId ?? '').length > 0 ? (this.pal().isDark ? '#203B9EFF' : '#141B88EE') : this.pal().controlBg)
                      .padding({ left: 10, right: 10 })
                      .onClick(() => {
                        if (this.onOpenVoiceAndSkipSheet !== null) {
                          this.onOpenVoiceAndSkipSheet();
                        }
                      })
                  }
                }
                .width('100%')

                if (this.showTimerMenu) {
                  Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.resolvedGlassStyle().strokeOuterHex)
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(TIMER_MODES, (mode: TtsSleepTimerMode) => {
                      Button(getSleepTimerModeLabel(mode))
                        .type(ButtonType.Normal)
                        .height(26)
                        .borderRadius(13)
                        .fontSize(11)
                        .fontColor(this.timerState.mode === mode ? this.pal().accent : this.pal().primaryText)
                        .backgroundColor(this.timerState.mode === mode ? (this.pal().isDark ? '#203B9EFF' : '#141B88EE') : this.pal().controlBg)
                        .padding({ left: 9, right: 9 })
                        .margin({ right: 6, bottom: 4 })
                        .onClick(() => {
                          this.onSelectSleepTimerMode(mode);
                          this.showTimerMenu = false;
                        })
                    }, (mode: TtsSleepTimerMode) => mode)
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: OMNI_SPACING.insetCompact, bottom: OMNI_SPACING.insetCompact })
            }
          }
          .width(316)
        }
      }
      .translate({ x: this.offsetX, y: this.offsetY })
      .gesture(
        PanGesture()
          .onActionStart(() => {
            this.dragStartX = this.offsetX;
            this.dragStartY = this.offsetY;
          })
          .onActionUpdate((event: GestureEvent) => {
            this.offsetX = Math.max(-240, Math.min(240, this.dragStartX + event.offsetX));
            this.offsetY = Math.max(-420, Math.min(120, this.dragStartY + event.offsetY));
          }),
      )
      .margin({ right: 16, bottom: 20 + this.bottomSafeAreaVp })
    }
  }
}
