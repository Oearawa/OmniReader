import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import {
  OMNI_SHAPES,
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSurface, OmniPressable } from '../common/OmniPrimitives';

export interface NavTabItem {
  index: number;
  label: string;
  iconName: WeReadIconName;
}

export const NAV_TABS: NavTabItem[] = [
  { index: 0, label: '书架', iconName: 'bookshelf' },
  { index: 1, label: '探索', iconName: 'explore' },
  { index: 2, label: '设置', iconName: 'settings' },
];

export const STATS_NAV_TAB: NavTabItem = { index: 3, label: '统计', iconName: 'stats' };

export const NAV_RAIL_WIDTH_VP: number = 76;

function resolveNavAccentSoftBg(isDark: boolean): string {
  return isDark ? '#2E2F80ED' : '#1A2F80ED';
}

export function resolveVisibleNavTabs(showExploreTab: boolean, showStatsTab: boolean = true): NavTabItem[] {
  const tabs: NavTabItem[] = [NAV_TABS[0]];
  if (showStatsTab) {
    tabs.push(STATS_NAV_TAB);
  }
  if (showExploreTab) {
    tabs.push(NAV_TABS[1]);
  }
  tabs.push(NAV_TABS[2]);
  return tabs;
}

@Component
export struct WeReadBottomNavBar {
  @Prop selectedTabIndex: number = 0;
  @Prop appIsDark: boolean = false;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop showExploreTab: boolean = true;
  @Prop showStatsTab: boolean = true;
  onSelectTab: (index: number) => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  build() {
    OmniGlassSurface({
      glassStyle: resolveReaderGlassStyle(this.surfPal().paperCanvas, this.appIsDark),
      radiusVp: 0,
      enableBlur: true,
      shadowRadius: 8,
    }) {
      Row() {
        Row() {
          ForEach(resolveVisibleNavTabs(this.showExploreTab, this.showStatsTab), (item: NavTabItem) => {
            Column() {
              OmniPressable({
                onTap: () => {
                  this.onSelectTab(item.index);
                },
              }) {
                Column({ space: 3 }) {
                  Row() {
                    WeReadLineIcon({
                      iconName: item.iconName,
                      iconSize: 20,
                      iconColor: this.selectedTabIndex === item.index
                        ? this.surfPal().accent
                        : this.surfPal().inkSecondary,
                      strokeWidthPx: this.selectedTabIndex === item.index ? 1.9 : 1.65,
                    })
                  }
                  .width(50)
                  .height(28)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .borderRadius(OMNI_SHAPES.radiusPill)
                  .backgroundColor(this.selectedTabIndex === item.index
                    ? resolveNavAccentSoftBg(this.appIsDark)
                    : Color.Transparent)

                  Text(item.label)
                    .fontSize(11)
                    .fontWeight(this.selectedTabIndex === item.index ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(this.selectedTabIndex === item.index
                      ? this.surfPal().accent
                      : this.surfPal().inkSecondary)
                }
                .id(`nav_tab_${item.index}`)
                .accessibilityText(item.label)
                .width('100%')
                .height(54)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
              }
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }, (item: NavTabItem) => `${item.index}_${this.selectedTabIndex === item.index}_${this.appIsDark}`)
        }
        .width('100%')
        .constraintSize({ maxWidth: 520 })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 2, bottom: this.bottomSafeAreaVp })
    }
  }
}

@Component
export struct WeReadNavigationRail {
  @Prop selectedTabIndex: number = 0;
  @Prop appIsDark: boolean = false;
  @Prop topSafeAreaVp: number = 0;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop showExploreTab: boolean = true;
  @Prop showStatsTab: boolean = true;
  onSelectTab: (index: number) => void = () => {};

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  build() {
    Column({ space: 12 }) {
      ForEach(resolveVisibleNavTabs(this.showExploreTab, this.showStatsTab), (item: NavTabItem) => {
        OmniPressable({
          onTap: () => {
            this.onSelectTab(item.index);
          },
        }) {
          Column({ space: 4 }) {
            Row() {
              WeReadLineIcon({
                iconName: item.iconName,
                iconSize: 21,
                iconColor: this.selectedTabIndex === item.index
                  ? this.surfPal().accent
                  : this.surfPal().inkSecondary,
                strokeWidthPx: this.selectedTabIndex === item.index ? 2.0 : 1.7,
              })
            }
            .width(56)
            .height(34)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(OMNI_SHAPES.radiusPill)
            .backgroundColor(this.selectedTabIndex === item.index
              ? resolveNavAccentSoftBg(this.appIsDark)
              : Color.Transparent)

            Text(item.label)
              .fontSize(11)
              .fontWeight(this.selectedTabIndex === item.index ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.selectedTabIndex === item.index
                ? this.surfPal().accent
                : this.surfPal().inkSecondary)
          }
          .id(`nav_tab_${item.index}`)
          .accessibilityText(item.label)
          .width(NAV_RAIL_WIDTH_VP - 8)
          .padding({ top: 4, bottom: 4 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
      }, (item: NavTabItem) => `rail_${item.index}_${this.selectedTabIndex === item.index}_${this.appIsDark}`)
    }
    .width(NAV_RAIL_WIDTH_VP)
    .height('100%')
    .padding({
      top: this.topSafeAreaVp,
      bottom: this.bottomSafeAreaVp,
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.surfPal().paperSurface)
    .border({
      width: { right: OMNI_SHAPES.hairlineWidth },
      color: this.surfPal().inkHairline,
    })
  }
}
