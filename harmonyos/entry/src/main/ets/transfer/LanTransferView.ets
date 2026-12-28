import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { Book, LanTransferRecord } from 'core_model';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniGlassSurface, OmniGroupedCard, OmniPressable } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { importBookFromBytes } from '../reader/LocalTxtImporter';
import { HarmonyLanTransferServer, LanServerState } from './LanTransferServer';

function formatBriefSize(bytes: number): string {
  if (bytes >= 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }
  if (bytes >= 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${bytes} B`;
}

@Component
export struct LanTransferView {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  abilityContext: common.UIAbilityContext | null = null;
  existingBooksProvider: () => Promise<Book[]> = async () => [];
  onBookImported: (book: Book, isManagedCopy: boolean) => Promise<void> = async () => {};
  onOpenBookById: (bookId: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State serverState: LanServerState = {
    running: false,
    host: '127.0.0.1',
    port: 0,
    serverUrl: '',
    errorMessage: '',
  };
  @State records: LanTransferRecord[] = [];
  @State copyHint: string = '';
  private server: HarmonyLanTransferServer | null = null;

  aboutToAppear(): void {
    this.server = new HarmonyLanTransferServer({
      importBytes: async (displayName: string, mimeType: string, bytes: Uint8Array) => {
        if (this.abilityContext === null) {
          return { status: 'FAILED', displayName, reason: '缺少应用上下文' };
        }
        return importBookFromBytes(this.abilityContext, displayName, mimeType, bytes);
      },
      existingBooksProvider: () => this.existingBooksProvider(),
      onBookImported: (book: Book, isManagedCopy: boolean) => this.onBookImported(book, isManagedCopy),
      onRecordAdded: (rec: LanTransferRecord) => {
        this.records = [rec, ...this.records];
      },
    });
    this.startServer();
  }

  aboutToDisappear(): void {
    this.stopServer();
  }

  private async startServer(): Promise<void> {
    if (this.server === null) {
      return;
    }
    this.serverState = await this.server.start();
  }

  private async stopServer(): Promise<void> {
    if (this.server === null) {
      return;
    }
    this.serverState = await this.server.stop();
  }

  private copyAddress(): void {
    if (!this.serverState.running || this.serverState.serverUrl.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.serverState.serverUrl);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.copyHint = `已复制：${this.serverState.serverUrl}`;
    } catch (_err) {
      this.copyHint = this.serverState.serverUrl;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.stopServer();
          this.onDismiss();
        })

      Column() {
        OmniGlassSurface({
          glassStyle: resolveReaderGlassStyle(this.surfacePal().paperSurface, this.appIsDark),
          radiusVp: OMNI_SHAPES.radiusSheet,
          enableBlur: true,
          shadowRadius: 20,
        }) {
          Column({ space: 14 }) {
            // Header
            Row({ space: OMNI_SPACING.inlineDefault }) {
              WeReadLineIcon({
                iconName: 'wifiTransfer',
                iconSize: 20,
                iconColor: this.surfacePal().accent,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
              Text('Wi-Fi 传书')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.surfacePal().inkPrimary)

              Blank()

              Row({ space: 5 }) {
                Circle({ width: 7, height: 7 })
                  .fill(this.serverState.running ? '#14A44D' : this.surfacePal().inkSecondary)
                Text(this.serverState.running ? '运行中' : '已停止')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.serverState.running
                    ? (this.appIsDark ? '#5CDB7A' : '#0E8A44')
                    : this.surfacePal().inkSecondary)
              }
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(OMNI_SHAPES.radiusPill)
              .backgroundColor(this.serverState.running
                ? (this.appIsDark ? '#1A3321' : '#E7F7EE')
                : this.pal().controlBg)

              Button({ type: ButtonType.Normal }) {
                WeReadLineIcon({
                  iconName: 'close',
                  iconSize: 18,
                  iconColor: this.surfacePal().inkSecondary,
                  strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                })
              }
                .width(32)
                .height(32)
                .backgroundColor(Color.Transparent)
                .onClick(() => {
                  this.stopServer();
                  this.onDismiss();
                })
            }
            .width('100%')

            // Address card
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
              Column({ space: 10 }) {
                Text('请在电脑或同一 Wi-Fi 设备浏览器中访问')
                  .fontSize(12)
                  .fontColor(this.surfacePal().inkSecondary)
                  .width('100%')

                Text(
                  this.serverState.running
                    ? this.serverState.serverUrl
                    : (this.serverState.errorMessage.length > 0 ? this.serverState.errorMessage : '服务未启动'),
                )
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.serverState.running ? this.surfacePal().accent : this.surfacePal().danger)
                  .maxLines(2)
                  .width('100%')

                Row({ space: 10 }) {
                  Button('复制地址')
                    .type(ButtonType.Normal)
                    .enabled(this.serverState.running)
                    .height(38)
                    .borderRadius(OMNI_SHAPES.radiusControl)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .backgroundColor(this.surfacePal().accent)
                    .layoutWeight(1)
                    .onClick(() => {
                      this.copyAddress();
                    })

                  Button(this.serverState.running ? '停止服务' : '启动服务')
                    .type(ButtonType.Normal)
                    .height(38)
                    .borderRadius(OMNI_SHAPES.radiusControl)
                    .padding({ left: 16, right: 16 })
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.surfacePal().inkPrimary)
                    .backgroundColor(this.pal().controlBg)
                    .onClick(() => {
                      if (this.serverState.running) {
                        this.stopServer();
                      } else {
                        this.startServer();
                      }
                    })
                }
                .width('100%')

                if (this.copyHint.length > 0) {
                  Text(this.copyHint)
                    .fontSize(11)
                    .fontColor(this.surfacePal().accent)
                    .width('100%')
                }

                Text(
                  '同一 Wi-Fi 下用电脑浏览器打开上方地址即可传书（支持 EPUB / MOBI / AZW3 / FB2 / TXT / PDF），关闭本页自动停止服务',
                )
                  .fontSize(11)
                  .lineHeight(17)
                  .fontColor(this.surfacePal().inkSecondary)
                  .width('100%')
              }
              .width('100%')
            }

            // Received list
            Text(`本次已接收（${this.records.length}）`)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.surfacePal().inkPrimary)
              .width('100%')

            if (this.records.length === 0) {
              Text('等待浏览器上传电子书...')
                .fontSize(13)
                .fontColor(this.surfacePal().inkSecondary)
                .padding({ top: 18, bottom: 18 })
            } else {
              List({ space: 6 }) {
                ForEach(this.records, (rec: LanTransferRecord) => {
                  ListItem() {
                    OmniPressable({
                      onTap: () => {
                        this.stopServer();
                        this.onDismiss();
                        this.onOpenBookById(rec.bookId);
                      },
                    }) {
                      OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
                        Row({ space: 10 }) {
                          Column({ space: OMNI_SPACING.space025 }) {
                            Text(rec.fileName)
                              .fontSize(13)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.surfacePal().inkPrimary)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text(
                              `${rec.format} · ${formatBriefSize(rec.sizeBytes)} · ${rec.status === 'DUPLICATE' ? '已在书架' : '已入架'}`,
                            )
                              .fontSize(11)
                              .fontColor(this.surfacePal().inkSecondary)
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          Button('立即阅读')
                            .type(ButtonType.Normal)
                            .height(30)
                            .borderRadius(OMNI_SHAPES.radiusPill)
                            .padding({ left: 12, right: 12 })
                            .fontSize(12)
                            .fontColor(this.surfacePal().accent)
                            .backgroundColor(weReadAccentSoftBg(this.pal()))
                            .onClick(() => {
                              this.stopServer();
                              this.onDismiss();
                              this.onOpenBookById(rec.bookId);
                            })
                        }
                        .width('100%')
                        .padding({ left: OMNI_SPACING.insetCompact, right: OMNI_SPACING.insetCompact, top: 10, bottom: 10 })
                      }
                    }
                  }
                }, (rec: LanTransferRecord) => `${rec.bookId}_${rec.receivedAt}`)
              }
              .width('100%')
              .constraintSize({ maxHeight: 248 })
              .padding({ bottom: 6 })
            }
          }
          .width('100%')
          .padding(OMNI_SPACING.insetSpacious)
        }
      }
      .width('92%')
      .constraintSize({ maxWidth: 540, maxHeight: '85%' })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topSafeAreaVp, bottom: this.bottomSafeAreaVp })
  }
}
