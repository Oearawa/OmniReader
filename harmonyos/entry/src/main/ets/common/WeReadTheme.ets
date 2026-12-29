import { WeReadIconName, WeReadLineIcon } from './WeReadIcons';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_SHAPES,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
} from './OmniDesignTokens';

export interface WeReadDesignTokenSpec {
  radiusCover: number;
  radiusControl: number;
  radiusCard: number;
  radiusSheet: number;
  radiusPill: number;
  hairlineBorderWidth: number;
  iconStrokeWidth: number;
  sheetHandleWidth: number;
  sheetHandleHeight: number;
  pillPrimaryHeight: number;
  pillTonalHeight: number;
  segmentedTrackPadding: number;
}

export const WEREAD_TOKENS: WeReadDesignTokenSpec = {
  radiusCover: OMNI_SHAPES.radiusCover,
  radiusControl: OMNI_SHAPES.radiusControl,
  radiusCard: OMNI_SHAPES.radiusCard,
  radiusSheet: OMNI_SHAPES.radiusSheet,
  radiusPill: OMNI_SHAPES.radiusPill,
  hairlineBorderWidth: OMNI_SHAPES.borderWidth,
  iconStrokeWidth: 1.8,
  sheetHandleWidth: 36,
  sheetHandleHeight: 4,
  pillPrimaryHeight: 42,
  pillTonalHeight: 34,
  segmentedTrackPadding: 3,
};

export interface SegmentedPillOption {
  key: string;
  label: string;
}

export interface WeReadPalette {
  isDark: boolean;
  canvas: string;
  surface: string;
  primaryText: string;
  secondaryText: string;
  hairline: string;
  accent: string;
  controlBg: string;
  thumbBg: string;
  danger: string;
}

export const APP_IS_DARK_STORAGE_KEY: string = 'omniAppIsDark';

export const WEREAD_LIGHT_PALETTE: WeReadPalette = {
  isDark: false,
  canvas: '#F5F6F8',
  surface: '#FFFFFF',
  primaryText: '#18191C',
  secondaryText: '#666B75',
  hairline: '#EBECEF',
  accent: '#2F80ED',
  controlBg: '#F2F3F5',
  thumbBg: '#FFFFFF',
  danger: '#DC2626',
};

export const WEREAD_DARK_PALETTE: WeReadPalette = {
  isDark: true,
  canvas: '#0E0F12',
  surface: '#1C1D21',
  primaryText: '#ECEEF2',
  secondaryText: '#8E95A2',
  hairline: '#2A2C32',
  accent: '#2F80ED',
  controlBg: '#26282E',
  thumbBg: '#3A3D43',
  danger: '#F87171',
};

export function getWeReadPalette(isDark: boolean): WeReadPalette {
  return omniToWeReadPalette(resolveOmniSurfacePalette(isDark));
}

export function weReadSubtleBorder(palette: WeReadPalette): string {
  return palette.isDark ? '#1FFFFFFF' : '#1418191C';
}

export function weReadAccentSoftBg(palette: WeReadPalette): string {
  const hex: string = palette.accent.startsWith('#') && palette.accent.length === 7
    ? palette.accent.substring(1)
    : '2F80ED';
  return palette.isDark ? `#29${hex}` : `#1A${hex}`;
}

export function weReadHandleColor(palette: WeReadPalette): string {
  return palette.isDark ? '#2EFFFFFF' : '#2418191C';
}

export interface EditorialPaperSwatch {
  bgTop: string;
  bgBottom: string;
  spineShadow: string;
  border: string;
  titleColor: string;
  metaColor: string;
}

const EDITORIAL_PAPER_SWATCHES: EditorialPaperSwatch[] = [
  {
    bgTop: '#F7F4EC',
    bgBottom: '#ECE6D8',
    spineShadow: '#1F3E372B',
    border: '#DCD4C2',
    titleColor: '#2A2620',
    metaColor: '#7B7366',
  },
  {
    bgTop: '#EEF3EE',
    bgBottom: '#E0EAE0',
    spineShadow: '#1F273B2B',
    border: '#CBD9CC',
    titleColor: '#1E2D22',
    metaColor: '#5F7263',
  },
  {
    bgTop: '#EFF3F8',
    bgBottom: '#E1E8F2',
    spineShadow: '#1F263447',
    border: '#CAD5E4',
    titleColor: '#1E293B',
    metaColor: '#607087',
  },
  {
    bgTop: '#F5EFEF',
    bgBottom: '#EBE0DF',
    spineShadow: '#1F452D2C',
    border: '#DDCBCA',
    titleColor: '#312222',
    metaColor: '#7B6565',
  },
];

export function resolveEditorialPaperSwatch(bookId: string): EditorialPaperSwatch {
  let hash = 0;
  for (let i = 0; i < bookId.length; i++) {
    hash = ((hash * 31) + bookId.charCodeAt(i)) | 0;
  }
  const idx = Math.abs(hash) % EDITORIAL_PAPER_SWATCHES.length;
  return EDITORIAL_PAPER_SWATCHES[idx];
}

@Component
export struct WeReadSheetDragHandle {
  @Prop isDark: boolean = false;

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  build() {
    Row() {
      Column()
        .width(WEREAD_TOKENS.sheetHandleWidth)
        .height(WEREAD_TOKENS.sheetHandleHeight)
        .borderRadius(WEREAD_TOKENS.radiusPill)
        .backgroundColor(weReadHandleColor(this.pal()))
    }
    .width('100%')
    .padding({ top: 10, bottom: 6 })
    .justifyContent(FlexAlign.Center)
  }
}

@Component
export struct WeReadPrimaryPillButton {
  @Prop label: string = '';
  @Prop leadingIcon: WeReadIconName | '' = '';
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop isEnabled: boolean = true;
  @Prop fillColor: string = '';
  @Prop buttonId: string = '';
  @Prop fullWidth: boolean = false;
  onTap: () => void = () => {};

  private pal(): WeReadPalette {
    return omniToWeReadPalette(resolveOmniSurfacePalette(this.isDark, this.appThemeId));
  }

  private resolvedFill(): string {
    if (!this.isEnabled) {
      return this.pal().controlBg;
    }
    return this.fillColor.length > 0 ? this.fillColor : this.pal().accent;
  }

  build() {
    Row({ space: 6 }) {
      if (this.leadingIcon !== '') {
        WeReadLineIcon({
          iconName: this.leadingIcon,
          iconSize: 16,
          iconColor: this.isEnabled ? '#FFFFFF' : this.pal().secondaryText,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
      Text(this.label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isEnabled ? '#FFFFFF' : this.pal().secondaryText)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .id(this.buttonId.length > 0 ? this.buttonId : undefined)
    .enabled(this.isEnabled)
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .width(this.fullWidth ? '100%' : 'auto')
    .height(WEREAD_TOKENS.pillPrimaryHeight)
    .constraintSize({ minWidth: 40 })
    .padding({ left: 18, right: 18 })
    .borderRadius(WEREAD_TOKENS.radiusPill)
    .backgroundColor(this.resolvedFill())
    .onClick(() => {
      if (this.isEnabled) {
        this.onTap();
      }
    })
  }
}

@Component
export struct WeReadTonalPillButton {
  @Prop label: string = '';
  @Prop leadingIcon: WeReadIconName | '' = '';
  @Prop trailingIcon: WeReadIconName | '' = '';
  @Prop active: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop buttonId: string = '';
  @Prop accessibilityLabel: string = '';
  @Prop fullWidth: boolean = false;
  @Prop glassMode: boolean = false;
  onTap: () => void = () => {};

  private pal(): WeReadPalette {
    return omniToWeReadPalette(resolveOmniSurfacePalette(this.isDark, this.appThemeId));
  }

  private resolvedBg(): string {
    if (this.active && this.isEnabled) {
      return weReadAccentSoftBg(this.pal());
    }
    if (this.glassMode) {
      return this.isDark ? '#1AFFFFFF' : '#0A000000';
    }
    return this.pal().controlBg;
  }

  private resolvedBorder(): string {
    if (this.active && this.isEnabled) {
      return this.pal().accent;
    }
    if (this.glassMode) {
      return this.isDark ? '#1FFFFFFF' : '#14000000';
    }
    return weReadSubtleBorder(this.pal());
  }

  private resolvedFg(): string {
    if (!this.isEnabled) {
      return this.pal().secondaryText;
    }
    return this.active ? this.pal().accent : this.pal().primaryText;
  }

  build() {
    Row({ space: 5 }) {
      if (this.leadingIcon !== '') {
        WeReadLineIcon({
          iconName: this.leadingIcon,
          iconSize: 14,
          iconColor: this.resolvedFg(),
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
      Text(this.label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.resolvedFg())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.trailingIcon !== '') {
        WeReadLineIcon({
          iconName: this.trailingIcon,
          iconSize: 13,
          iconColor: this.active ? this.pal().accent : this.pal().secondaryText,
          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
        })
      }
    }
    .id(this.buttonId.length > 0 ? this.buttonId : undefined)
    .accessibilityText(this.accessibilityLabel.length > 0 ? this.accessibilityLabel : this.label)
    .accessibilityDescription(this.accessibilityLabel.length > 0 ? this.accessibilityLabel : this.label)
    .enabled(this.isEnabled)
    .opacity(this.isEnabled ? 1.0 : 0.5)
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .width(this.fullWidth ? '100%' : 'auto')
    .height(WEREAD_TOKENS.pillTonalHeight)
    .constraintSize({ minWidth: 40 })
    .padding({ left: 14, right: 14 })
    .borderRadius(WEREAD_TOKENS.radiusPill)
    .backgroundColor(this.resolvedBg())
    .border({
      width: WEREAD_TOKENS.hairlineBorderWidth,
      color: this.resolvedBorder(),
    })
    .onClick(() => {
      if (this.isEnabled) {
        this.onTap();
      }
    })
  }
}

@Component
export struct WeReadSegmentedPillControl {
  @Prop options: SegmentedPillOption[] = [];
  @Prop selectedKey: string = '';
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  onSelect: (key: string) => void = () => {};

  private pal(): WeReadPalette {
    return omniToWeReadPalette(resolveOmniSurfacePalette(this.isDark, this.appThemeId));
  }

  build() {
    Row({ space: 2 }) {
      ForEach(this.options, (opt: SegmentedPillOption) => {
        Row() {
          Text(opt.label)
            .fontSize(12)
            .fontWeight(opt.key === this.selectedKey ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(opt.key === this.selectedKey ? this.pal().accent : this.pal().secondaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .height(WEREAD_TOKENS.pillTonalHeight)
        .padding({ left: 8, right: 8 })
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
        .borderRadius(WEREAD_TOKENS.radiusPill)
        .backgroundColor(opt.key === this.selectedKey ? this.pal().thumbBg : Color.Transparent)
        .shadow(opt.key === this.selectedKey
          ? { radius: 4, color: '#1A000000', offsetX: 0, offsetY: 1 }
          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
        .onClick(() => {
          this.onSelect(opt.key);
        })
      }, (opt: SegmentedPillOption) => `${opt.key}_${this.selectedKey === opt.key}_${this.isDark}_${this.appThemeId}`)
    }
    .width('100%')
    .padding(WEREAD_TOKENS.segmentedTrackPadding)
    .borderRadius(WEREAD_TOKENS.radiusPill)
    .backgroundColor(this.pal().controlBg)
    .border({
      width: WEREAD_TOKENS.hairlineBorderWidth,
      color: weReadSubtleBorder(this.pal()),
    })
  }
}

@Component
export struct WeReadPillSearchBar {
  @Prop query: string = '';
  @Prop placeholder: string = '搜索…';
  @Prop isDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @Prop inputId: string = '';
  @Prop glassMode: boolean = false;
  onQueryChange: (next: string) => void = () => {};
  onSubmit: (() => void) | null = null;
  @State private isFocused: boolean = false;

  private pal(): WeReadPalette {
    return omniToWeReadPalette(resolveOmniSurfacePalette(this.isDark, this.appThemeId));
  }

  private glassFillHex(): string {
    if (this.glassMode) {
      if (this.isDark) {
        return this.isFocused ? '#26FFFFFF' : '#1AFFFFFF';
      }
      return this.isFocused ? '#14000000' : '#0A000000';
    }
    if (this.isDark) {
      return this.isFocused ? '#D62A2D36' : '#BD242730';
    }
    return this.isFocused ? '#EEFFFFFF' : '#D6FFFFFF';
  }

  private glassBorderHex(): string {
    if (this.isFocused) {
      return this.pal().accent;
    }
    if (this.glassMode) {
      return this.isDark ? '#1FFFFFFF' : '#14000000';
    }
    return this.pal().hairline;
  }

  private clearBadgeBgHex(): string {
    return this.isDark ? '#28FFFFFF' : '#141A1918';
  }

  build() {
    Row({ space: 8 }) {
      WeReadLineIcon({
        iconName: 'search',
        iconSize: 16,
        iconColor: this.isFocused ? this.pal().accent : this.pal().secondaryText,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
      TextInput({ text: this.query, placeholder: this.placeholder })
        .id(this.inputId.length > 0 ? this.inputId : undefined)
        .layoutWeight(1)
        .height(38)
        .fontSize(14)
        .fontColor(this.pal().primaryText)
        .placeholderColor(this.pal().secondaryText)
        .caretColor(this.pal().accent)
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0 })
        .enterKeyType(this.onSubmit !== null ? EnterKeyType.Search : EnterKeyType.Done)
        .onFocus(() => {
          this.isFocused = true;
        })
        .onBlur(() => {
          this.isFocused = false;
        })
        .onChange((val: string) => {
          this.onQueryChange(val);
        })
        .onSubmit(() => {
          if (this.onSubmit !== null) {
            this.onSubmit();
          }
        })
      if (this.query.length > 0) {
        Button({ type: ButtonType.Normal }) {
          Row() {
            WeReadLineIcon({
              iconName: 'close',
              iconSize: 11,
              iconColor: this.pal().secondaryText,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
          }
          .width(20)
          .height(20)
          .borderRadius(10)
          .backgroundColor(this.clearBadgeBgHex())
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        }
        .accessibilityText('清空搜索')
        .width(36)
        .height(36)
        .padding(0)
        .borderRadius(18)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.onQueryChange('');
        })
      }
    }
    .width('100%')
    .height(42)
    .padding({ left: 14, right: 4 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(WEREAD_TOKENS.radiusPill)
    .backgroundColor(this.glassFillHex())
    .backgroundBlurStyle(BlurStyle.Thin)
    .border({
      width: 1,
      color: this.glassBorderHex(),
    })
    .clip(true)
  }
}

@Component
export struct WeReadCapsuleSlider {
  @Prop value: number = 0.5;
  @Prop minValue: number = 0;
  @Prop maxValue: number = 1;
  @Prop trackHeightVp: number = 40;
  @Prop leftLabel: string = '';
  @Prop rightLabel: string = '';
  @Prop leftIcon: WeReadIconName | '' = '';
  @Prop rightIcon: WeReadIconName | '' = '';
  @Prop centerPillText: string = '';
  @Prop leftId: string = '';
  @Prop rightId: string = '';
  @Prop leftAccessibility: string = '';
  @Prop rightAccessibility: string = '';
  @Prop isDark: boolean = false;
  onChange: (nextVal: number) => void = () => {};
  onCommit: (finalVal: number) => void = () => {};
  onLeftClick: () => void = () => {};
  onRightClick: () => void = () => {};

  @State private trackWidthVp: number = 220;
  private touchStartedOnEndButton: boolean = false;

  private normalizedFraction(): number {
    const span = Math.max(0.0001, this.maxValue - this.minValue);
    return Math.max(0, Math.min(1, (this.value - this.minValue) / span));
  }

  private thumbWidthVp(): number {
    return this.centerPillText.length > 0 ? 70 : (this.trackHeightVp - 8);
  }

  private canReserveEndInsets(): boolean {
    const thumbW = this.thumbWidthVp();
    const desiredLeft = (this.leftIcon !== '' || this.leftLabel.length > 0) ? 28 : 0;
    const desiredRight = (this.rightIcon !== '' || this.rightLabel.length > 0) ? 28 : 0;
    return (this.trackWidthVp - 8) > (thumbW + desiredLeft + desiredRight + 8);
  }

  private leftInsetVp(): number {
    const hasLeft = this.leftIcon !== '' || this.leftLabel.length > 0;
    return (hasLeft && this.canReserveEndInsets()) ? 28 : 0;
  }

  private rightInsetVp(): number {
    const hasRight = this.rightIcon !== '' || this.rightLabel.length > 0;
    return (hasRight && this.canReserveEndInsets()) ? 28 : 0;
  }

  private thumbLeftVp(): number {
    const thumbW = this.thumbWidthVp();
    const leftInset = this.leftInsetVp();
    const rightInset = this.rightInsetVp();
    const usable = Math.max(1, this.trackWidthVp - 8 - thumbW - leftInset - rightInset);
    return 4 + leftInset + Math.round(this.normalizedFraction() * usable);
  }

  private valueFromLocalX(localX: number): number {
    const thumbW = this.thumbWidthVp();
    const leftInset = this.leftInsetVp();
    const rightInset = this.rightInsetVp();
    const usable = Math.max(1, this.trackWidthVp - 8 - thumbW - leftInset - rightInset);
    const f = Math.max(0, Math.min(1, (localX - 4 - leftInset - thumbW / 2) / usable));
    return this.minValue + f * (this.maxValue - this.minValue);
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      // Draggable / clickable capsule track
      Row()
        .width('100%')
        .height(this.trackHeightVp)
        .backgroundColor(this.pal().controlBg)
        .borderRadius(WEREAD_TOKENS.radiusPill)
        .border({
          width: WEREAD_TOKENS.hairlineBorderWidth,
          color: weReadSubtleBorder(this.pal()),
          radius: WEREAD_TOKENS.radiusPill,
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const w = Number(newArea.width);
          if (!Number.isNaN(w) && w > 0) {
            this.trackWidthVp = w;
          }
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.touches.length === 0) {
            return;
          }
          const x = ev.touches[0].x;
          if (ev.type === TouchType.Down) {
            const hasLeft = this.leftIcon !== '' || this.leftLabel.length > 0;
            const hasRight = this.rightIcon !== '' || this.rightLabel.length > 0;
            const guard = Math.min(34, this.trackWidthVp * 0.22);
            this.touchStartedOnEndButton =
              (hasLeft && x <= guard) || (hasRight && x >= this.trackWidthVp - guard);
          }
          if (this.touchStartedOnEndButton) {
            if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.touchStartedOnEndButton = false;
            }
            return;
          }
          const next = this.valueFromLocalX(x);
          if (ev.type === TouchType.Down || ev.type === TouchType.Move) {
            this.onChange(next);
          } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.onChange(next);
            this.onCommit(next);
          }
        })

      // Floating white thumb
      Row() {
        if (this.centerPillText.length > 0) {
          Text(this.centerPillText)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal().primaryText)
            .maxLines(1)
        }
      }
      .width(this.thumbWidthVp())
      .height(this.trackHeightVp - 8)
      .margin({
        left: this.thumbLeftVp(),
      })
      .backgroundColor(this.pal().thumbBg)
      .borderRadius((this.trackHeightVp - 8) / 2)
      .justifyContent(FlexAlign.Center)
      .shadow({ radius: 6, color: '#1F000000', offsetX: 0, offsetY: 1 })
      .hitTestBehavior(HitTestMode.None)

      // End action buttons / labels
      Row() {
        if (this.leftIcon !== '' || this.leftLabel.length > 0) {
          Button({ type: ButtonType.Normal }) {
            if (this.leftIcon !== '') {
              WeReadLineIcon({
                iconName: this.leftIcon,
                iconSize: 16,
                iconColor: this.pal().secondaryText,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            } else {
              Text(this.leftLabel)
                .fontColor(this.pal().secondaryText)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
            }
          }
            .id(this.leftId.length > 0 ? this.leftId : undefined)
            .accessibilityText(this.leftAccessibility.length > 0 ? this.leftAccessibility : this.leftLabel)
            .accessibilityDescription(this.leftAccessibility.length > 0 ? this.leftAccessibility : this.leftLabel)
            .backgroundColor(Color.Transparent)
            .height(this.trackHeightVp - 4)
            .padding({ left: 10, right: 10 })
            .onClick(() => {
              this.onLeftClick();
            })
        } else {
          Blank()
        }

        Blank()

        if (this.rightIcon !== '' || this.rightLabel.length > 0) {
          Button({ type: ButtonType.Normal }) {
            if (this.rightIcon !== '') {
              WeReadLineIcon({
                iconName: this.rightIcon,
                iconSize: 18,
                iconColor: this.pal().secondaryText,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            } else {
              Text(this.rightLabel)
                .fontColor(this.pal().secondaryText)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
            }
          }
            .id(this.rightId.length > 0 ? this.rightId : undefined)
            .accessibilityText(this.rightAccessibility.length > 0 ? this.rightAccessibility : this.rightLabel)
            .accessibilityDescription(this.rightAccessibility.length > 0 ? this.rightAccessibility : this.rightLabel)
            .backgroundColor(Color.Transparent)
            .height(this.trackHeightVp - 4)
            .padding({ left: 10, right: 10 })
            .onClick(() => {
              this.onRightClick();
            })
        }
      }
      .width('100%')
      .height(this.trackHeightVp)
      .padding({ left: 4, right: 4 })
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height(this.trackHeightVp)
    .priorityGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 4 })
        .onActionStart((event: GestureEvent) => {
          if (event.fingerList.length > 0) {
            this.onChange(this.valueFromLocalX(event.fingerList[0].localX));
          }
        })
        .onActionUpdate((event: GestureEvent) => {
          if (event.fingerList.length > 0) {
            this.onChange(this.valueFromLocalX(event.fingerList[0].localX));
          }
        })
        .onActionEnd((event: GestureEvent) => {
          if (event.fingerList.length > 0) {
            const finalVal = this.valueFromLocalX(event.fingerList[0].localX);
            this.onChange(finalVal);
            this.onCommit(finalVal);
          }
        }),
    )
  }
}
