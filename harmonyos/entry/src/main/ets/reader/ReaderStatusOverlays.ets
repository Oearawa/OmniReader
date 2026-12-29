import { SyncConflictSummary } from 'core_model';
import { OMNI_SHAPES, resolveReaderGlassStyle } from '../common/OmniDesignTokens';
import { OmniLoadingPillCard } from '../common/OmniLoadingPrimitives';
import { OmniGlassSurface } from '../common/OmniPrimitives';
import { SyncConflictComparisonCard } from './SyncConflictComparisonCard';

@Component
export struct ReaderLoadingOverlay {
  @Prop message: string = '正在排版章节…';
  @Prop bgHex: string = '#F7F4EE';
  @Prop textHex: string = '#222222';
  @Prop metaHex: string = '#888888';
  @Prop dividerHex: string = '#E5E0D5';
  @Prop isDark: boolean = false;
  onBack: () => void = () => {};

  @State private showSlowLoadPill: boolean = false;
  private slowLoadTimerId: number = -1;

  aboutToAppear(): void {
    this.showSlowLoadPill = false;
    this.slowLoadTimerId = setTimeout(() => {
      this.slowLoadTimerId = -1;
      this.showSlowLoadPill = true;
    }, 450);
  }

  aboutToDisappear(): void {
    if (this.slowLoadTimerId >= 0) {
      clearTimeout(this.slowLoadTimerId);
      this.slowLoadTimerId = -1;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.showSlowLoadPill) {
        OmniLoadingPillCard({
          message: this.message,
          isDark: this.isDark,
        })

        Column() {
          Row() {
            Button('返回')
              .fontSize(13)
              .fontColor(this.textHex)
              .backgroundColor(this.dividerHex)
              .borderRadius(16)
              .margin({ top: 44, left: 16 })
              .onClick(() => {
                this.onBack();
              })
            Blank()
          }
          .width('100%')
          Blank()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bgHex)
  }
}

@Component
export struct ReaderNoticeBanner {
  @Prop message: string = '';
  @Prop topSafeAreaVp: number = 0;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop showHud: boolean = false;
  @Prop hasOpenSheet: boolean = false;
  @Prop hasBottomPills: boolean = false;
  @Prop isDark: boolean = false;
  @Prop bgHex: string = '';

  private resolvedBgHex(): string {
    if (this.bgHex.length > 0) {
      return this.bgHex;
    }
    return this.isDark ? '#14161A' : '#F6F5F1';
  }

  build() {
    Column() {
      if (this.showHud && this.hasOpenSheet) {
        Column() {
          OmniGlassSurface({
            glassStyle: resolveReaderGlassStyle(this.resolvedBgHex(), this.isDark),
            radiusVp: OMNI_SHAPES.radiusPill,
            enableBlur: true,
            shadowRadius: 10,
          }) {
            Text(this.message)
              .fontSize(12)
              .fontColor(resolveReaderGlassStyle(this.resolvedBgHex(), this.isDark).inkPrimaryHex)
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }
        }
        .margin({ top: this.topSafeAreaVp + 68 })
        Blank()
          .hitTestBehavior(HitTestMode.None)
      } else {
        Blank()
          .hitTestBehavior(HitTestMode.None)
        Column() {
          OmniGlassSurface({
            glassStyle: resolveReaderGlassStyle(this.resolvedBgHex(), this.isDark),
            radiusVp: OMNI_SHAPES.radiusPill,
            enableBlur: true,
            shadowRadius: 10,
          }) {
            Text(this.message)
              .fontSize(12)
              .fontColor(resolveReaderGlassStyle(this.resolvedBgHex(), this.isDark).inkPrimaryHex)
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }
        }
        .margin({
          bottom: this.bottomSafeAreaVp + (this.showHud ? 96 : (this.hasBottomPills ? 84 : 40)),
        })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct ReaderErrorFallbackView {
  @Prop title: string = '';
  @Prop author: string = '';
  @Prop message: string = '';
  @Prop showRetry: boolean = false;
  @Prop bgHex: string = '#F7F4EE';
  @Prop textHex: string = '#222222';
  @Prop metaHex: string = '#888888';
  @Prop dividerHex: string = '#E5E0D5';
  onRetry: () => void = () => {};
  onBack: () => void = () => {};

  build() {
    Column({ space: 12 }) {
      if (this.title.length > 0) {
        Text(this.title)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.textHex)
      }
      if (this.author.length > 0) {
        Text(this.author)
          .fontSize(14)
          .fontColor(this.metaHex)
      }
      Text(this.message)
        .fontSize(13)
        .fontColor(this.metaHex)
        .textAlign(TextAlign.Center)
      Row({ space: 12 }) {
        if (this.showRetry) {
          Button('重试加载')
            .fontSize(13)
            .fontColor('#FFFFFF')
            .backgroundColor('#2F80ED')
            .borderRadius(18)
            .onClick(() => {
              this.onRetry();
            })
        }
        Button('返回书架')
          .fontSize(13)
          .fontColor(this.textHex)
          .backgroundColor(this.dividerHex)
          .borderRadius(18)
          .onClick(() => {
            this.onBack();
          })
      }
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding(24)
    .width('100%')
    .height('100%')
    .backgroundColor(this.bgHex)
  }
}

@Component
export struct ReaderSyncConflictOverlay {
  @Prop summary: SyncConflictSummary = {
    local: {
      deviceName: '本机',
      chapterLabel: '当前章节',
      progressPercent: 0,
      updatedAtMs: 0,
      formattedTime: '未知时间',
    },
    remote: {
      deviceName: '其他设备',
      chapterLabel: '云端进度',
      progressPercent: 0,
      updatedAtMs: 0,
      formattedTime: '未知时间',
    },
  };
  @Prop topSafeAreaVp: number = 0;
  onAcceptRemote: () => void = () => {};
  onKeepLocal: () => void = () => {};

  build() {
    Column() {
      SyncConflictComparisonCard({
        summary: this.summary,
        onAcceptRemote: () => {
          this.onAcceptRemote();
        },
        onKeepLocal: () => {
          this.onKeepLocal();
        },
      })
        .width('92%')
        .margin({ top: this.topSafeAreaVp + 12 })
        .hitTestBehavior(HitTestMode.Default)

      Blank()
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}
