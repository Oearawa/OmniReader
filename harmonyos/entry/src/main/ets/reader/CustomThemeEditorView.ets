import {
  CustomThemeRecord,
  computeContrastRatio,
  isValidHex6,
  normalizeHex6,
} from 'core_model';
import {
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPrimaryPillButton,
  WeReadSheetDragHandle,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';

const PRESET_BG_HEXES: string[] = ['#F5EFE4', '#FFFFFF', '#EAE7DC', '#CBE6CE', '#E6EEF5', '#191A1C', '#121820', '#1F1B18'];
const PRESET_TEXT_HEXES: string[] = ['#2C261E', '#1F1F1F', '#1E2E22', '#1B2A38', '#D6DCE5', '#A6AAB0', '#E5D9C5', '#C8D6C8'];
const PRESET_SECONDARY_HEXES: string[] = ['#8A7D6B', '#8C8C8C', '#5E7563', '#64748B', '#7B8494', '#948A7C'];
const PRESET_ACCENT_HEXES: string[] = ['#1B88EE', '#2F7D57', '#B86B27', '#7C5CFF', '#D9465F', '#3B9EFF'];

/**
 * Standalone HarmonyOS custom reading theme color editor sheet with live reading preview
 * and WCAG 2.1 contrast ratio soft warning (< 4.5:1).
 */
@Component
export struct CustomThemeEditorView {
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop isHudDark: boolean = false;
  editingTheme: CustomThemeRecord | null = null;
  onSaveAndApply: (record: CustomThemeRecord) => void = () => {};
  onDelete: ((themeId: string) => void) | null = null;
  onDismiss: () => void = () => {};

  @State private themeName: string = '暖杏护眼';
  @State private bgHexInput: string = '#F7F1E3';
  @State private textHexInput: string = '#2C261E';
  @State private secondaryHexInput: string = '#7A6F60';
  @State private accentHexInput: string = '#1B88EE';
  @State private isDarkTheme: boolean = false;

  aboutToAppear(): void {
    if (this.editingTheme !== null) {
      this.themeName = this.editingTheme.name;
      this.bgHexInput = this.editingTheme.backgroundHex;
      this.textHexInput = this.editingTheme.textHex;
      this.secondaryHexInput = this.editingTheme.secondaryTextHex;
      this.accentHexInput = this.editingTheme.accentHex;
      this.isDarkTheme = this.editingTheme.isDark;
    }
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isHudDark);
  }

  private safeBg(): string {
    return normalizeHex6(this.bgHexInput, '#F5EFE4');
  }

  private safeText(): string {
    return normalizeHex6(this.textHexInput, '#2C261E');
  }

  private safeSecondary(): string {
    return normalizeHex6(this.secondaryHexInput, '#8A7D6B');
  }

  private safeAccent(): string {
    return normalizeHex6(this.accentHexInput, '#1B88EE');
  }

  private contrastRatio(): number {
    return computeContrastRatio(this.safeText(), this.safeBg());
  }

  private allHexValid(): boolean {
    return (
      isValidHex6(this.bgHexInput) &&
      isValidHex6(this.textHexInput) &&
      isValidHex6(this.secondaryHexInput) &&
      isValidHex6(this.accentHexInput) &&
      this.themeName.trim().length > 0
    );
  }

  @Builder
  private ColorSection(
    label: string,
    currentVal: string,
    presets: string[],
    onPick: (hex: string) => void,
  ) {
    Column({ space: 6 }) {
      Row() {
        Text(label)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().primaryText)
        Blank()
        Text(isValidHex6(currentVal) ? normalizeHex6(currentVal, currentVal) : '格式需为 #RRGGBB')
          .fontSize(11)
          .fontColor(isValidHex6(currentVal) ? this.pal().secondaryText : '#DC2626')
      }
      .width('100%')

      Scroll() {
        Row({ space: 8 }) {
          ForEach(presets, (hex: string) => {
            Row()
              .width(28)
              .height(28)
              .borderRadius(14)
              .backgroundColor(hex)
              .border({
                width: normalizeHex6(currentVal, '') === hex ? 2.2 : 0.75,
                color: normalizeHex6(currentVal, '') === hex ? this.pal().accent : this.pal().hairline,
              })
              .onClick(() => {
                onPick(hex);
              })
          }, (hex: string) => `${label}_${hex}_${currentVal}`)

          TextInput({ text: currentVal, placeholder: '#RRGGBB' })
            .width(106)
            .height(34)
            .fontSize(12)
            .fontColor(this.pal().primaryText)
            .placeholderColor(this.pal().secondaryText)
            .backgroundColor(this.pal().controlBg)
            .borderRadius(8)
            .maxLength(7)
            .onChange((val: string) => {
              onPick(val.toUpperCase());
            })
        }
        .padding({ top: 2, bottom: 2 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Scroll() {
        Column({ space: 12 }) {
          WeReadSheetDragHandle({ isDark: this.isHudDark })

          Row() {
            Text(this.editingTheme === null ? '新建自定义主题' : '编辑自定义主题')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)
            Blank()
            Text('取消')
              .fontSize(14)
              .fontColor(this.pal().secondaryText)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                this.onDismiss();
              })
          }
          .width('100%')

          // Live reading preview card
          Column({ space: 8 }) {
            Row() {
              Text('第一章 · 实时预览')
                .fontSize(11)
                .fontColor(this.safeSecondary())
              Blank()
              Text('强调色示例')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.safeAccent())
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(10)
                .backgroundColor('#20000000')
            }
            .width('100%')

            Text('风起青萍之末，云卷云舒间，纸页上的墨色应当温润而清晰，让长时间阅读依然从容舒适。')
              .fontSize(15)
              .lineHeight(23)
              .fontColor(this.safeText())
              .width('100%')

            Row() {
              Text(`对比度 ${this.contrastRatio().toFixed(2)}:1`)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.contrastRatio() < 4.5 ? '#D97706' : '#16A34A')
              Blank()
              Text(this.contrastRatio() < 4.5 ? '对比度偏低' : '对比度良好')
                .fontSize(11)
                .fontColor(this.contrastRatio() < 4.5 ? '#D97706' : this.safeSecondary())
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor(this.safeBg())
          .borderRadius(14)
          .border({ width: 0.75, color: this.pal().hairline })

          Column({ space: 4 }) {
            Text('主题名称')
              .fontSize(12)
              .fontColor(this.pal().secondaryText)
              .width('100%')
            TextInput({ text: this.themeName, placeholder: '输入主题名称' })
              .width('100%')
              .height(38)
              .fontSize(14)
              .fontColor(this.pal().primaryText)
              .placeholderColor(this.pal().secondaryText)
              .backgroundColor(this.pal().controlBg)
              .borderRadius(10)
              .maxLength(20)
              .onChange((val: string) => {
                this.themeName = val;
              })
          }
          .width('100%')

          this.ColorSection('背景色', this.bgHexInput, PRESET_BG_HEXES, (hex: string) => {
            this.bgHexInput = hex;
          })
          this.ColorSection('正文色', this.textHexInput, PRESET_TEXT_HEXES, (hex: string) => {
            this.textHexInput = hex;
          })
          this.ColorSection('辅助色（页眉/页脚）', this.secondaryHexInput, PRESET_SECONDARY_HEXES, (hex: string) => {
            this.secondaryHexInput = hex;
          })
          this.ColorSection('强调色（高亮/选中）', this.accentHexInput, PRESET_ACCENT_HEXES, (hex: string) => {
            this.accentHexInput = hex;
          })

          Row() {
            Column({ space: 2 }) {
              Text('深色主题模式')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal().primaryText)
              Text('深色界面与插图降亮')
                .fontSize(11)
                .fontColor(this.pal().secondaryText)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.isDarkTheme })
              .selectedColor(this.pal().accent)
              .onChange((isOn: boolean) => {
                this.isDarkTheme = isOn;
              })
          }
          .width('100%')

          Divider().strokeWidth(0.5).color(this.pal().hairline)

          Row({ space: 10 }) {
            if (this.editingTheme !== null && this.onDelete !== null) {
              WeReadTonalPillButton({
                label: '删除',
                isDark: this.isHudDark,
                onTap: () => {
                  if (this.editingTheme !== null && this.onDelete !== null) {
                    this.onDelete(this.editingTheme.themeId);
                  }
                },
              })
            }

            Blank()

            WeReadPrimaryPillButton({
              label: '保存并应用',
              buttonId: 'custom_theme_save_apply',
              isEnabled: this.allHexValid(),
              isDark: this.isHudDark,
              onTap: () => {
                const now = Date.now();
                const themeId = this.editingTheme !== null
                  ? this.editingTheme.themeId
                  : `theme_${now.toString(36)}_${Math.floor(Math.random() * 9000 + 1000)}`;
                const record: CustomThemeRecord = {
                  themeId,
                  name: this.themeName.trim().length > 0 ? this.themeName.trim() : '自定义主题',
                  backgroundHex: this.safeBg(),
                  textHex: this.safeText(),
                  secondaryTextHex: this.safeSecondary(),
                  accentHex: this.safeAccent(),
                  isDark: this.isDarkTheme,
                  createdAt: this.editingTheme !== null ? this.editingTheme.createdAt : now,
                  updatedAt: now,
                  deleted: false,
                };
                this.onSaveAndApply(record);
              },
            })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4, bottom: 18 + this.bottomSafeAreaVp })
      }
      .constraintSize({ maxHeight: '84%' })
      .width('100%')
      .backgroundColor(this.pal().surface)
      .borderRadius({ topLeft: WEREAD_TOKENS.radiusSheet, topRight: WEREAD_TOKENS.radiusSheet, bottomLeft: 0, bottomRight: 0 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}
