import { curves } from '@kit.ArkUI';
import { SegmentedPillOption, WEREAD_TOKENS, WeReadTonalPillButton } from './WeReadTheme';
import { WeReadIconName, WeReadLineIcon } from './WeReadIcons';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_LIGHT_SURFACE_PALETTE,
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
  resolvePressScale,
  resolveReaderGlassStyle,
} from './OmniDesignTokens';

const PILL_TRACK_PADDING_VP: number = 3;
const PILL_ITEM_HEIGHT_VP: number = 34;

@Component
export struct OmniGlassSurface {
  @Prop glassStyle: OmniGlassStyle = resolveReaderGlassStyle(OMNI_LIGHT_SURFACE_PALETTE.paperCanvas, false);
  @Prop radiusVp: number = OMNI_SHAPES.radiusCard;
  @Prop enableBlur: boolean = true;
  @Prop shadowRadius: number = 12;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  private emptyContent(): void {
  }

  private resolvedShadow(): ShadowOptions {
    if (this.shadowRadius <= 0) {
      return {
        radius: 0,
        color: '#00000000',
        offsetX: 0,
        offsetY: 0,
      };
    }
    return {
      radius: this.glassStyle.isDark ? Math.min(this.shadowRadius, 12) : Math.min(this.shadowRadius, 6),
      color: this.glassStyle.isDark ? '#2E000000' : '#0A000000',
      offsetX: 0,
      offsetY: 2,
    };
  }

  private topInsetVp(): number {
    return Math.min(this.radiusVp, 18);
  }

  private cleanBorderColor(): string {
    return this.glassStyle.isDark ? '#1AFFFFFF' : '#0D000000';
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        this.content()
      }
      .width('100%')

      Row() {
        Column()
          .layoutWeight(1)
          .height(OMNI_SHAPES.hairlineWidth)
          .backgroundColor(this.glassStyle.strokeTopHex)
      }
      .width('100%')
      .padding({ left: this.topInsetVp(), right: this.topInsetVp() })
      .hitTestBehavior(HitTestMode.None)
    }
    .borderRadius(this.radiusVp)
    .backgroundColor(this.enableBlur ? this.glassStyle.fillHex : this.glassStyle.fillFallbackHex)
    .backdropBlur(this.enableBlur ? this.glassStyle.blurRadius : 0)
    .border({
      width: 0.5,
      color: this.cleanBorderColor(),
    })
    .shadow(this.resolvedShadow())
    .clip(true)
  }
}

export function omniGlassCardFillHex(isDark: boolean): string {
  return isDark ? '#14FFFFFF' : '#A6FFFFFF';
}

export function resolveOmniGlassSheetOptions(
  isDark: boolean,
  onDisappear?: () => void,
): SheetOptions {
  const pal: OmniSurfacePalette = resolveOmniSurfacePalette(isDark);
  return {
    detents: [SheetSize.FIT_CONTENT],
    dragBar: true,
    showClose: false,
    blurStyle: isDark ? BlurStyle.BACKGROUND_THICK : BlurStyle.BACKGROUND_REGULAR,
    backgroundColor: pal.glassFill,
    preferType: SheetType.BOTTOM,
    onDisappear: onDisappear,
  };
}

@Component
export struct OmniGlassSheetSurface {
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop radiusVp: number = OMNI_SHAPES.radiusSheet;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  private emptyContent(): void {
  }

  private pal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        this.content()
      }
      .width('100%')

      Row() {
        Column()
          .layoutWeight(1)
          .height(OMNI_SHAPES.hairlineWidth)
          .backgroundColor(this.pal().glassStrokeTop)
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .borderRadius({ topLeft: this.radiusVp, topRight: this.radiusVp, bottomLeft: 0, bottomRight: 0 })
    .backgroundColor(this.pal().glassFill)
    .backdropBlur(this.pal().glassBlurRadius)
    .border({
      width: { top: 0.5, left: 0, right: 0, bottom: 0 },
      color: this.isDark ? '#1AFFFFFF' : '#0D000000',
    })
    .clip(true)
  }
}

@Component
export struct OmniGlassDialogCard {
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop widthPercent: string = '88%';
  @Prop maxWidthVp: number = 440;
  @Prop paddingVp: number = 20;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  private emptyContent(): void {
  }

  private pal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        this.content()
      }
      .width('100%')
      .padding(this.paddingVp)

      Row() {
        Column()
          .layoutWeight(1)
          .height(OMNI_SHAPES.hairlineWidth)
          .backgroundColor(this.pal().glassStrokeTop)
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
      .hitTestBehavior(HitTestMode.None)
    }
    .width(this.widthPercent)
    .constraintSize({ maxWidth: this.maxWidthVp })
    .borderRadius(OMNI_SHAPES.radiusCard)
    .backgroundColor(this.pal().glassFill)
    .backdropBlur(this.pal().glassBlurRadius)
    .border({
      width: 0.5,
      color: this.isDark ? '#1AFFFFFF' : '#0D000000',
    })
    .shadow({
      radius: this.isDark ? 12 : 6,
      color: this.isDark ? '#2E000000' : '#0A000000',
      offsetX: 0,
      offsetY: 2,
    })
    .clip(true)
  }
}

@Component
export struct OmniPressable {
  @Prop isEnabled: boolean = true;
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;
  onTap: () => void = () => {};
  @BuilderParam content: () => void = this.emptyContent;

  @State private isPressed: boolean = false;

  @Builder
  private emptyContent(): void {
  }

  private effectiveReduceMotion(): boolean {
    return this.reduceMotion || this.globalReduceMotion;
  }

  private currentScale(): number {
    return resolvePressScale(this.isPressed && this.isEnabled, this.effectiveReduceMotion());
  }

  private pressAnimation(): AnimateParam {
    if (this.effectiveReduceMotion()) {
      return { duration: 0 };
    }
    return {
      curve: curves.springMotion(
        OMNI_MOTION.pressSpringResponse,
        OMNI_MOTION.pressSpringDampingFraction,
      ),
    };
  }

  build() {
    Column() {
      this.content()
    }
    .enabled(this.isEnabled)
    .scale({ x: this.currentScale(), y: this.currentScale() })
    .animation(this.pressAnimation())
    .onTouch((ev: TouchEvent) => {
      if (!this.isEnabled) {
        if (this.isPressed) {
          this.isPressed = false;
        }
        return;
      }
      if (ev.type === TouchType.Down) {
        this.isPressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.isPressed = false;
      }
    })
    .onClick(() => {
      if (this.isEnabled) {
        this.onTap();
      }
    })
  }
}

@Component
export struct OmniMorphingPillTabs {
  @Prop options: SegmentedPillOption[] = [];
  @Prop selectedKey: string = '';
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;
  @Prop glassMode: boolean = false;
  onSelect: (key: string) => void = () => {};

  @State private trackInnerWidthVp: number = 0;

  private palette(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  private trackBgColor(): string {
    if (this.glassMode) {
      return this.isDark ? '#1AFFFFFF' : '#0A000000';
    }
    return this.isDark ? this.palette().paperElevated : this.palette().paperCanvas;
  }

  private trackBorderColor(): string {
    if (this.glassMode) {
      return this.isDark ? '#1FFFFFFF' : '#14000000';
    }
    return this.palette().inkHairline;
  }

  private thumbBgColor(): string {
    return this.isDark ? '#3A3D43' : '#FFFFFF';
  }

  private selectedIndex(): number {
    for (let i = 0; i < this.options.length; i++) {
      if (this.options[i].key === this.selectedKey) {
        return i;
      }
    }
    return -1;
  }

  private pillWidthVp(): number {
    if (this.options.length <= 0 || this.trackInnerWidthVp <= 0) {
      return 0;
    }
    return this.trackInnerWidthVp / this.options.length;
  }

  private pillOffsetXVp(): number {
    return this.selectedIndex() * this.pillWidthVp();
  }

  private slideAnimation(): AnimateParam {
    if (this.reduceMotion || this.globalReduceMotion) {
      return { duration: 0 };
    }
    return {
      curve: curves.springMotion(
        OMNI_MOTION.pillSlideResponse,
        OMNI_MOTION.pillSlideDampingFraction,
      ),
    };
  }

  build() {
    Row() {
      Stack({ alignContent: Alignment.Start }) {
        if (this.options.length > 0 && this.trackInnerWidthVp > 0 && this.selectedIndex() >= 0) {
          Row()
            .width(this.pillWidthVp())
            .height(PILL_ITEM_HEIGHT_VP)
            .borderRadius(OMNI_SHAPES.radiusPill)
            .backgroundColor(this.thumbBgColor())
            .border({
              width: OMNI_SHAPES.hairlineWidth,
              color: this.palette().inkHairline,
            })
            .shadow({
              radius: 4,
              color: this.isDark ? '#33000000' : '#1A000000',
              offsetX: 0,
              offsetY: 1,
            })
            .translate({ x: this.pillOffsetXVp() })
            .animation(this.slideAnimation())
            .hitTestBehavior(HitTestMode.None)
        }

        Row() {
          ForEach(this.options, (opt: SegmentedPillOption) => {
            Row() {
              Text(opt.label)
                .fontSize(12)
                .fontWeight(opt.key === this.selectedKey ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(opt.key === this.selectedKey
                  ? this.palette().accent
                  : this.palette().inkSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .height(PILL_ITEM_HEIGHT_VP)
            .padding({ left: OMNI_SPACING.inlineDefault, right: OMNI_SPACING.inlineDefault })
            .alignItems(VerticalAlign.Center)
            .justifyContent(FlexAlign.Center)
            .borderRadius(OMNI_SHAPES.radiusPill)
            .onClick(() => {
              this.onSelect(opt.key);
            })
          }, (opt: SegmentedPillOption) => `${opt.key}_${this.selectedKey === opt.key}_${this.isDark}_${this.appThemeId}`)
        }
        .width('100%')
        .height(PILL_ITEM_HEIGHT_VP)
      }
      .width('100%')
      .height(PILL_ITEM_HEIGHT_VP)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 0) {
          this.trackInnerWidthVp = w;
        }
      })
    }
    .width('100%')
    .padding(PILL_TRACK_PADDING_VP)
    .borderRadius(OMNI_SHAPES.radiusPill)
    .backgroundColor(this.trackBgColor())
    .border({
      width: this.glassMode ? OMNI_SHAPES.hairlineWidth : OMNI_SHAPES.borderWidth,
      color: this.trackBorderColor(),
    })
  }
}

@Component
export struct OmniSlidingNumber {
  @Prop @Watch('onValueChanged') valueText: string = '';
  @Prop textColor: string = '';
  @Prop fontSizeVp: number = 14;
  @Prop weight: FontWeight = FontWeight.Medium;
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;

  @State private displayedText: string = '';
  @State private offsetY: number = 0;
  @State private textOpacity: number = 1;

  aboutToAppear(): void {
    this.displayedText = this.valueText;
  }

  private onValueChanged(): void {
    if (this.valueText === this.displayedText) {
      return;
    }
    if (this.reduceMotion || this.globalReduceMotion) {
      this.displayedText = this.valueText;
      this.offsetY = 0;
      this.textOpacity = 1;
      return;
    }
    this.displayedText = this.valueText;
    this.offsetY = 6;
    this.textOpacity = 0;
    this.getUIContext().animateTo(
      {
        duration: OMNI_MOTION.numberRollMs,
        curve: Curve.EaseOut,
      },
      () => {
        this.offsetY = 0;
        this.textOpacity = 1;
      },
    );
  }

  private resolvedColor(): string {
    return this.textColor.length > 0 ? this.textColor : OMNI_LIGHT_SURFACE_PALETTE.inkPrimary;
  }

  build() {
    Text(this.displayedText)
      .fontSize(this.fontSizeVp)
      .fontWeight(this.weight)
      .fontColor(this.resolvedColor())
      .maxLines(1)
      .translate({ y: this.offsetY })
      .opacity(this.textOpacity)
      .clip(true)
  }
}

@Component
export struct OmniGroupedCard {
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop paddingVp: number = OMNI_SPACING.insetDefault;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  private emptyContent(): void {
  }

  private palette(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding(this.paddingVp)
    .borderRadius(OMNI_SHAPES.radiusCard)
    .backgroundColor(this.palette().paperSurface)
    .border({
      width: OMNI_SHAPES.borderWidth,
      color: this.palette().inkHairline,
    })
  }
}

@Component
export struct OmniShimmerBox {
  @Prop isDark: boolean = false;
  @Prop widthValue: Length = '100%';
  @Prop heightVp: number = 16;
  @Prop radiusVp: number = OMNI_SHAPES.radiusControl;
  @Prop reduceMotion: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) globalReduceMotion: boolean = false;

  @State private shimmerOpacity: number = 0.65;

  private effectiveReduceMotion(): boolean {
    return this.reduceMotion || this.globalReduceMotion;
  }

  aboutToAppear(): void {
    if (this.effectiveReduceMotion()) {
      this.shimmerOpacity = 0.65;
      return;
    }
    this.shimmerOpacity = 0.48;
    this.getUIContext().animateTo(
      {
        duration: 900,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
      },
      () => {
        this.shimmerOpacity = 0.88;
      },
    );
  }

  build() {
    Row()
      .width(this.widthValue)
      .height(this.heightVp)
      .borderRadius(this.radiusVp)
      .backgroundColor(this.isDark ? '#2C2F36' : '#E7E4DC')
      .opacity(this.effectiveReduceMotion() ? 0.65 : this.shimmerOpacity)
  }
}

function accentAlphaHex(accentHex: string, alphaHex: string): string {
  const raw: string = accentHex.startsWith('#') && accentHex.length === 7
    ? accentHex.substring(1)
    : '2F80ED';
  return `#${alphaHex}${raw}`;
}

@Component
export struct OmniSectionHeader {
  @Prop title: string = '';
  @Prop trailingText: string = '';
  @Prop hasTrailingAction: boolean = false;
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  onTrailingTap: () => void = () => {};

  private palette(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  build() {
    Row() {
      Text(this.title)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().inkSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.trailingText.length > 0) {
        Text(this.trailingText)
          .fontSize(12)
          .fontWeight(this.hasTrailingAction ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.hasTrailingAction ? this.palette().accent : this.palette().inkMuted)
          .maxLines(1)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .onClick(() => {
            if (this.hasTrailingAction) {
              this.onTrailingTap();
            }
          })
      }
    }
    .width('100%')
    .padding({ left: 4, right: 4 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct OmniMetricCell {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop subtitle: string = '';
  @Prop highlight: boolean = false;
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';

  private palette(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  private resolveBgColor(): string {
    const p: OmniSurfacePalette = this.palette();
    if (this.highlight) {
      return accentAlphaHex(p.accent, p.isDark ? '29' : '1A');
    }
    return p.isDark ? p.paperElevated : p.paperCanvas;
  }

  private resolveBorderColor(): string {
    const p: OmniSurfacePalette = this.palette();
    if (this.highlight) {
      return accentAlphaHex(p.accent, p.isDark ? '66' : '47');
    }
    return p.inkHairline;
  }

  build() {
    Column({ space: 3 }) {
      Text(this.label)
        .fontSize(11)
        .fontColor(this.palette().inkSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.value)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.highlight ? this.palette().accent : this.palette().inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(10)
          .fontColor(this.palette().inkMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(OMNI_SHAPES.radiusControl)
    .backgroundColor(this.resolveBgColor())
    .border({
      width: OMNI_SHAPES.borderWidth,
      color: this.resolveBorderColor(),
    })
  }
}

@Component
export struct OmniFilterPill {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  @Prop leadingDotColor: string = '';
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  onTap: () => void = () => {};

  private palette(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  private bgColor(): string {
    const p: OmniSurfacePalette = this.palette();
    if (this.selected) {
      return accentAlphaHex(p.accent, p.isDark ? '33' : '1F');
    }
    return p.isDark ? p.paperElevated : p.paperSurface;
  }

  build() {
    Row({ space: 6 }) {
      if (this.leadingDotColor.length > 0) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.leadingDotColor)
      }
      Text(this.label)
        .fontSize(12)
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.selected ? this.palette().accent : this.palette().inkSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .borderRadius(OMNI_SHAPES.radiusPill)
    .backgroundColor(this.bgColor())
    .border({
      width: OMNI_SHAPES.borderWidth,
      color: this.selected ? this.palette().accent : this.palette().inkHairline,
    })
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct OmniEmptyStateCard {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop iconName: WeReadIconName | '' = '';
  @Prop actionLabel: string = '';
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  onAction: () => void = () => {};

  private palette(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark, this.appThemeId);
  }

  build() {
    OmniGroupedCard({ isDark: this.isDark, paddingVp: 24 }) {
      Column({ space: 8 }) {
        if (this.iconName !== '') {
          Row() {
            WeReadLineIcon({
              iconName: this.iconName,
              iconSize: 22,
              iconColor: this.palette().accent,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .backgroundColor(accentAlphaHex(this.palette().accent, this.palette().isDark ? '29' : '1A'))
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        }
        Text(this.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().inkPrimary)
          .textAlign(TextAlign.Center)
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(12)
            .lineHeight(18)
            .fontColor(this.palette().inkSecondary)
            .textAlign(TextAlign.Center)
        }
        if (this.actionLabel.length > 0) {
          Row() {
            WeReadTonalPillButton({
              label: this.actionLabel,
              active: true,
              isDark: this.isDark,
              onTap: () => {
                this.onAction();
              },
            })
          }
          .margin({ top: 4 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
  }
}
