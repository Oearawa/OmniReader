import {
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
  resolveReaderGlassStyle,
} from './OmniDesignTokens';
import { OmniGlassSurface, OmniGroupedCard, OmniShimmerBox } from './OmniPrimitives';

/**
 * Editorial 3-dot wave loading indicator for HarmonyOS paper-ink surfaces.
 * Holds calm static opacity when reduceMotion is active.
 */
@Component
export struct OmniLoadingIndicator {
  @Prop dotColor: string = '#2F80ED';
  @Prop dotSizeVp: number = 6;
  @Prop spacingVp: number = 5;
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;

  @State private activeDot: number = 0;
  private pulseTimerId: number = -1;

  private effectiveReduceMotion(): boolean {
    return this.reduceMotion || this.globalReduceMotion;
  }

  aboutToAppear(): void {
    if (this.effectiveReduceMotion()) {
      return;
    }
    this.pulseTimerId = setInterval(() => {
      this.activeDot = (this.activeDot + 1) % 3;
    }, 300);
  }

  aboutToDisappear(): void {
    if (this.pulseTimerId >= 0) {
      clearInterval(this.pulseTimerId);
      this.pulseTimerId = -1;
    }
  }

  private dotOpacity(idx: number): number {
    if (this.effectiveReduceMotion()) {
      if (idx === 0) {
        return 0.45;
      }
      if (idx === 1) {
        return 0.72;
      }
      return 0.95;
    }
    return this.activeDot === idx ? 1.0 : 0.32;
  }

  private dotScale(idx: number): number {
    if (this.effectiveReduceMotion()) {
      return 1.0;
    }
    return this.activeDot === idx ? 1.12 : 0.86;
  }

  build() {
    Row({ space: this.spacingVp }) {
      ForEach([0, 1, 2], (idx: number) => {
        Row()
          .width(this.dotSizeVp)
          .height(this.dotSizeVp)
          .borderRadius(this.dotSizeVp / 2)
          .backgroundColor(this.dotColor)
          .opacity(this.dotOpacity(idx))
          .scale({ x: this.dotScale(idx), y: this.dotScale(idx) })
          .animation(
            this.effectiveReduceMotion()
              ? { duration: 0 }
              : { duration: 240, curve: Curve.EaseInOut },
          )
      }, (idx: number) => `omni_dot_${idx}`)
    }
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * Thin 3vp indeterminate progress bar replacing hardcoded static Progress(value=50).
 * Renders a calm static bar when reduceMotion is active.
 */
@Component
export struct OmniIndeterminateBar {
  @Prop accentColor: string = '#2F80ED';
  @Prop trackColor: string = '#1F000000';
  @Prop heightVp: number = 3;
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;

  @State private trackWidthVp: number = 0;
  @State private slideAtEnd: boolean = false;
  private animStarted: boolean = false;

  private effectiveReduceMotion(): boolean {
    return this.reduceMotion || this.globalReduceMotion;
  }

  private startSlideIfReady(): void {
    if (this.animStarted || this.effectiveReduceMotion() || this.trackWidthVp <= 0) {
      return;
    }
    this.animStarted = true;
    this.slideAtEnd = false;
    this.getUIContext().animateTo(
      {
        duration: 1050,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
      },
      () => {
        this.slideAtEnd = true;
      },
    );
  }

  private segmentWidthVp(): number {
    return this.trackWidthVp > 0 ? this.trackWidthVp * 0.34 : 72;
  }

  private segmentOffsetXVp(): number {
    if (this.trackWidthVp <= 0) {
      return 0;
    }
    if (this.effectiveReduceMotion()) {
      return (this.trackWidthVp - this.segmentWidthVp()) / 2;
    }
    return this.slideAtEnd ? this.trackWidthVp - this.segmentWidthVp() : 0;
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width(this.segmentWidthVp())
        .height(this.heightVp)
        .borderRadius(OMNI_SHAPES.radiusPill)
        .backgroundColor(this.accentColor)
        .opacity(this.effectiveReduceMotion() ? 0.75 : 1.0)
        .translate({ x: this.segmentOffsetXVp() })
    }
    .width('100%')
    .height(this.heightVp)
    .borderRadius(OMNI_SHAPES.radiusPill)
    .backgroundColor(this.trackColor)
    .clip(true)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.trackWidthVp) > 1) {
        this.trackWidthVp = w;
        this.startSlideIfReady();
      }
    })
  }
}

/**
 * Floating frosted-glass loading pill card for blocking transitions (e.g. opening a book).
 */
@Component
export struct OmniLoadingPillCard {
  @Prop message: string = '正在加载…';
  @Prop isDark: boolean = false;
  @Prop cancelLabel: string = '取消';
  @Prop showCancel: boolean = true;
  onCancel: () => void = () => {};

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark);
  }

  build() {
    OmniGlassSurface({
      glassStyle: resolveReaderGlassStyle(this.surfacePal().paperSurface, this.isDark),
      radiusVp: OMNI_SHAPES.radiusCard,
      shadowRadius: 14,
    }) {
      Row({ space: 12 }) {
        OmniLoadingIndicator({
          dotColor: this.surfacePal().accent,
          dotSizeVp: 6,
          spacingVp: 5,
        })

        Text(this.message)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfacePal().inkPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.showCancel && this.cancelLabel.length > 0) {
          Button(this.cancelLabel)
            .type(ButtonType.Normal)
            .fontSize(12)
            .height(30)
            .padding({ left: 10, right: 10 })
            .fontColor(this.surfacePal().inkSecondary)
            .backgroundColor(this.isDark ? '#26FFFFFF' : '#12000000')
            .borderRadius(OMNI_SHAPES.radiusPill)
            .onClick(() => {
              this.onCancel();
            })
        }
      }
      .width('100%')
      .padding({ left: 18, right: 14, top: 15, bottom: 15 })
      .alignItems(VerticalAlign.Center)
    }
  }
}

/**
 * Theme-matched book-page typography skeleton for initial reader typesetting / chapter loading.
 */
@Component
export struct OmniReaderPageSkeleton {
  @Prop message: string = '正在排版章节…';
  @Prop bgHex: string = '#F7F4EE';
  @Prop textHex: string = '#222222';
  @Prop metaHex: string = '#888888';
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;

  @State private lineOpacity: number = 0.12;

  private readonly firstParagraphWidths: string[] = ['94%', '100%', '96%', '88%', '72%'];
  private readonly secondParagraphWidths: string[] = ['92%', '98%', '95%', '64%'];

  private effectiveReduceMotion(): boolean {
    return this.reduceMotion || this.globalReduceMotion;
  }

  aboutToAppear(): void {
    if (this.effectiveReduceMotion()) {
      this.lineOpacity = 0.13;
      return;
    }
    this.lineOpacity = 0.08;
    this.getUIContext().animateTo(
      {
        duration: 950,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
      },
      () => {
        this.lineOpacity = 0.18;
      },
    );
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column({ space: 14 }) {
        Row()
          .width('46%')
          .height(20)
          .borderRadius(6)
          .backgroundColor(this.textHex)
          .opacity(this.effectiveReduceMotion() ? 0.16 : Math.min(0.24, this.lineOpacity * 1.25))

        Blank().height(6)

        ForEach(this.firstParagraphWidths, (w: string, idx: number) => {
          Row()
            .width(w)
            .height(13)
            .borderRadius(6)
            .backgroundColor(this.textHex)
            .opacity(this.effectiveReduceMotion() ? 0.13 : this.lineOpacity)
        }, (_w: string, idx: number) => `p1_${idx}`)

        Blank().height(10)

        ForEach(this.secondParagraphWidths, (w: string, idx: number) => {
          Row()
            .width(w)
            .height(13)
            .borderRadius(6)
            .backgroundColor(this.textHex)
            .opacity(this.effectiveReduceMotion() ? 0.13 : this.lineOpacity)
        }, (_w: string, idx: number) => `p2_${idx}`)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .height('100%')
      .padding({ left: 26, right: 26, top: 100, bottom: 100 })

      Row({ space: 10 }) {
        OmniLoadingIndicator({
          dotColor: this.metaHex,
          dotSizeVp: 5,
          spacingVp: 4,
          reduceMotion: this.reduceMotion,
        })
        Text(this.message)
          .fontSize(13)
          .fontColor(this.metaHex)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .padding({ left: 16, right: 16, top: 9, bottom: 9 })
      .borderRadius(OMNI_SHAPES.radiusPill)
      .backgroundColor('#12888888')
      .margin({ bottom: 52 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bgHex)
  }
}

/**
 * Reusable skeleton list placeholder for OPDS catalogs, search results, and source candidates.
 */
@Component
export struct OmniListSkeleton {
  @Prop isDark: boolean = false;
  @Prop rowCount: number = 5;
  @Prop showThumbnail: boolean = true;
  @Prop statusMessage: string = '';

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark);
  }

  private rowIndices(): number[] {
    const clamped: number = Math.max(1, Math.min(8, Math.floor(this.rowCount)));
    const result: number[] = [];
    for (let i = 0; i < clamped; i++) {
      result.push(i);
    }
    return result;
  }

  build() {
    Column({ space: OMNI_SPACING.stackDefault }) {
      if (this.statusMessage.length > 0) {
        Row({ space: 8 }) {
          OmniLoadingIndicator({
            dotColor: this.surfacePal().accent,
            dotSizeVp: 5,
            spacingVp: 4,
          })
          Text(this.statusMessage)
            .fontSize(12)
            .fontColor(this.surfacePal().inkSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
        .alignItems(VerticalAlign.Center)
      }

      ForEach(this.rowIndices(), (idx: number) => {
        OmniGroupedCard({ isDark: this.isDark }) {
          Row({ space: 12 }) {
            if (this.showThumbnail) {
              OmniShimmerBox({
                isDark: this.isDark,
                widthValue: 44,
                heightVp: 58,
                radiusVp: OMNI_SHAPES.radiusCover,
              })
            }
            Column({ space: 8 }) {
              OmniShimmerBox({
                isDark: this.isDark,
                widthValue: idx % 2 === 0 ? '68%' : '56%',
                heightVp: 15,
              })
              OmniShimmerBox({
                isDark: this.isDark,
                widthValue: idx % 2 === 0 ? '44%' : '52%',
                heightVp: 12,
              })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }, (idx: number) => `omni_skeleton_row_${idx}`)
    }
    .width('100%')
  }
}
