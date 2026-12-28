import { OpenLinkOptions, Want, common } from '@kit.AbilityKit';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import { OMNI_READABLE_MAX_WIDTH_VP } from '../common/OmniGridSystem';
import { OmniGroupedCard } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPrimaryPillButton,
  WeReadTonalPillButton,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  LEFT_SAFE_AREA_VP_KEY,
  RIGHT_SAFE_AREA_VP_KEY,
} from '../common/WindowSystemBarHelper';
import { copyTextToPasteboard } from '../reader/ReaderAnnotationSupport';

export const SUPPORT_AUTHOR_AFDIAN_URL: string =
  'https://afdian.com/a/oearawa?utm_source=copylink&utm_medium=link';

export const SUPPORT_AUTHOR_THANK_YOU_TITLE: string = '感谢你的支持！';
export const SUPPORT_AUTHOR_THANK_YOU_BODY: string =
  '如果你喜欢这款应用，可以在爱发电支持我！';
export const SUPPORT_AUTHOR_DISCLAIMER_TEXT: string =
  '赞助完全基于个人自愿，属于对作者持续开发与维护的无偿鼓励，不构成任何商品交易或付费服务承诺。' +
  '应用内全部功能均免费提供，不会因是否赞助而产生差异；赞助前请根据自身情况量力而行。';

export async function openSupportAuthorInBrowser(
  context: common.UIAbilityContext | null,
): Promise<boolean> {
  if (context === null) {
    return false;
  }
  try {
    const options: OpenLinkOptions = { appLinkingOnly: false };
    await context.openLink(SUPPORT_AUTHOR_AFDIAN_URL, options);
    return true;
  } catch (_openErr) {
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: SUPPORT_AUTHOR_AFDIAN_URL,
      };
      await context.startAbility(want);
      return true;
    } catch (_startErr) {
      return false;
    }
  }
}

@Component
export struct SupportAuthorView {
  @Prop embeddedInScroll: boolean = false;
  onShowToast: (message: string) => void = () => {};

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(LEFT_SAFE_AREA_VP_KEY) leftSafeAreaVp: number = 0;
  @StorageProp(RIGHT_SAFE_AREA_VP_KEY) rightSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  private getHostAbilityContext(): common.UIAbilityContext | null {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch (_err) {
      return null;
    }
  }

  private handleOpenInBrowser(): void {
    openSupportAuthorInBrowser(this.getHostAbilityContext())
      .then((opened: boolean) => {
        if (!opened) {
          this.onShowToast('未能打开浏览器，请复制链接后手动访问');
        }
      })
      .catch(() => {
        this.onShowToast('未能打开浏览器，请复制链接后手动访问');
      });
  }

  private handleCopyLink(): void {
    const copied = copyTextToPasteboard(SUPPORT_AUTHOR_AFDIAN_URL);
    this.onShowToast(copied ? '已复制爱发电链接' : '复制失败，请手动复制链接');
  }

  @Builder
  private GroupLabel(title: string) {
    Text(title)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.surfacePal().inkSecondary)
      .width('100%')
      .padding({ left: OMNI_SPACING.space050 + 2, top: OMNI_SPACING.space025 })
  }

  @Builder
  private SupportBody() {
    Column({ space: OMNI_SPACING.stackCard }) {
      // Thank-you hero card
      OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetSpacious }) {
        Row({ space: OMNI_SPACING.inlineRelaxed }) {
          Stack() {
            WeReadLineIcon({
              iconName: 'heart',
              iconSize: 22,
              iconColor: this.surfacePal().accent,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .backgroundColor(weReadAccentSoftBg(this.pal()))
          .alignContent(Alignment.Center)

          Column({ space: 4 }) {
            Text(SUPPORT_AUTHOR_THANK_YOU_TITLE)
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
              .width('100%')
            Text(SUPPORT_AUTHOR_THANK_YOU_BODY)
              .fontSize(14)
              .lineHeight(20)
              .fontColor(this.surfacePal().inkSecondary)
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // Afdian link & actions card
      this.GroupLabel('爱发电主页')
      OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
        Column({ space: OMNI_SPACING.stackDefault }) {
          Column() {
            Text(SUPPORT_AUTHOR_AFDIAN_URL)
              .fontSize(13)
              .lineHeight(19)
              .fontColor(this.surfacePal().inkPrimary)
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
          }
          .width('100%')
          .padding({
            left: OMNI_SPACING.insetCompact,
            right: OMNI_SPACING.insetCompact,
            top: 10,
            bottom: 10,
          })
          .backgroundColor(this.surfacePal().paperElevated)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .border({
            width: OMNI_SHAPES.hairlineWidth,
            color: this.surfacePal().inkHairline,
          })

          Column({ space: OMNI_SPACING.stackTight }) {
            WeReadPrimaryPillButton({
              label: '在浏览器中打开',
              isDark: this.appIsDark,
              fullWidth: true,
              onTap: () => {
                this.handleOpenInBrowser();
              },
            })

            WeReadTonalPillButton({
              label: '复制链接',
              leadingIcon: 'copy',
              isDark: this.appIsDark,
              fullWidth: true,
              onTap: () => {
                this.handleCopyLink();
              },
            })
          }
          .width('100%')
        }
        .width('100%')
      }

      // Voluntary disclaimer footer
      this.GroupLabel('免责声明')
      OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
        Row({ space: OMNI_SPACING.inlineDefault }) {
          Column() {
            WeReadLineIcon({
              iconName: 'info',
              iconSize: 16,
              iconColor: this.surfacePal().inkSecondary,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
          }
          .padding({ top: 2 })

          Text(SUPPORT_AUTHOR_DISCLAIMER_TEXT)
            .fontSize(12)
            .lineHeight(18)
            .fontColor(this.surfacePal().inkSecondary)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
    }
    .width('100%')
  }

  build() {
    if (this.embeddedInScroll) {
      Column() {
        this.SupportBody()
      }
      .width('100%')
    } else {
      Scroll() {
        Column() {
          Column() {
            this.SupportBody()
          }
          .width('100%')
          .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
          .padding({
            left: Math.max(OMNI_SPACING.insetDefault, this.leftSafeAreaVp + OMNI_SPACING.insetCompact),
            right: Math.max(OMNI_SPACING.insetDefault, this.rightSafeAreaVp + OMNI_SPACING.insetCompact),
            top: OMNI_SPACING.insetDefault,
            bottom: Math.max(OMNI_SPACING.space300, this.bottomSafeAreaVp + OMNI_SPACING.space200),
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.TopStart)
      .backgroundColor(this.surfacePal().paperCanvas)
      .scrollBar(BarState.Off)
    }
  }
}
