import {
  HarmonyAssetCredentialStore,
  StandardWebDavClient,
  SyncCredentialStore,
  WebDavConfig,
} from 'core_sync';
import { LocalBackupCard } from '../common/BookshelfEnhancements';
import {
  APP_THEME_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import { OMNI_READABLE_MAX_WIDTH_VP } from '../common/OmniGridSystem';
import { OmniGroupedCard } from '../common/OmniPrimitives';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadTonalPillButton,
} from '../common/WeReadTheme';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  TOP_SAFE_AREA_VP_KEY,
  resolveTopSafeAreaPaddingVp,
} from '../common/WindowSystemBarHelper';
import { BackupPreviewCounts } from '../persistence/LocalBackupManager';

@Component
export struct WebDavSyncView {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';

  @Prop headerLeftInsetVp: number = 0;
  @Prop showHeader: boolean = true;
  @Prop backupPreview: BackupPreviewCounts = { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 };
  @Prop backupBusy: boolean = false;
  @Prop backupStatusMessage: string = '';
  @Prop showTransferAndNotesSection: boolean = false;
  @Prop showLanTransferAction: boolean = false;
  @Prop showOpdsAction: boolean = false;
  @Prop notesCount: number = 0;
  credentialStore: SyncCredentialStore = new HarmonyAssetCredentialStore();
  onConfigSaved: (config: WebDavConfig) => void = () => {};
  onSyncNow: () => Promise<string> = async () => '未连接';
  onExportLocalBackup: () => void = () => {};
  onImportLocalBackup: () => void = () => {};
  onOpenLanTransfer: () => void = () => {};
  onOpenOpdsCatalog: () => void = () => {};
  onOpenAllNotes: () => void = () => {};
  onExportAllNotes: () => void = () => {};

  @State baseUrl: string = '';
  @State username: string = '';
  @State password: string = '';
  @State deviceId: string = `harmony-dev-${Date.now()}`;
  @State deviceName: string = 'HarmonyOS Tablet';
  @State syncProgress: boolean = true;
  @State syncAnnotations: boolean = true;
  @State syncSettings: boolean = true;
  @State syncStats: boolean = true;
  @State statusMessage: string = '填写 WebDAV 服务器地址并保存';
  @State lastSyncSummary: string = '';
  @State isBusy: boolean = false;
  @State lastTestSucceeded: boolean = false;
  @State suggestedFolders: string[] = [];
  @State showHelpDialog: boolean = false;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark, this.appThemeId);
  }

  aboutToAppear(): void {
    this.loadSavedConfig();
  }

  private async loadSavedConfig(): Promise<void> {
    try {
      const existing = await this.credentialStore.load();
      if (existing !== null) {
        this.baseUrl = existing.baseUrl;
        this.username = existing.username;
        this.password = existing.password;
        this.deviceId = existing.deviceId;
        this.deviceName = existing.deviceName;
        this.syncProgress = existing.syncProgress !== false;
        this.syncAnnotations = existing.syncAnnotations !== false;
        this.syncSettings = existing.syncSettings !== false;
        this.syncStats = existing.syncStats !== false;
        this.statusMessage = existing.baseUrl.trim().length > 0 ? '已加载配置' : '填写 WebDAV 服务器地址并保存';
        this.onConfigSaved(existing);
      }
    } catch {
      // Ignore storage read failure
    }
  }

  private buildConfig(): WebDavConfig {
    return {
      baseUrl: this.baseUrl.trim(),
      username: this.username.trim(),
      password: this.password,
      deviceId: this.deviceId.trim().length > 0 ? this.deviceId.trim() : `harmony-dev-${Date.now()}`,
      deviceName: this.deviceName.trim().length > 0 ? this.deviceName.trim() : 'HarmonyOS Device',
      syncProgress: this.syncProgress,
      syncAnnotations: this.syncAnnotations,
      syncSettings: this.syncSettings,
      syncStats: this.syncStats,
    };
  }

  private async saveConfig(): Promise<WebDavConfig> {
    const cfg = this.buildConfig();
    await this.credentialStore.save(cfg);
    this.onConfigSaved(cfg);
    return cfg;
  }

  private isConfigured(): boolean {
    return this.baseUrl.trim().length > 0;
  }

  @Builder
  private GroupLabel(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.surfacePal().inkSecondary)
      .width('100%')
      .padding({ left: 4, top: 4 })
  }

  @Builder
  private NavActionRow(icon: WeReadIconName, title: string, valueText: string, onClick: () => void) {
    Row({ space: OMNI_SPACING.inlineRelaxed }) {
      WeReadLineIcon({
        iconName: icon,
        iconSize: 18,
        iconColor: this.surfacePal().inkSecondary,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
      Text(title)
        .fontSize(14)
        .fontColor(this.surfacePal().inkPrimary)
      Blank()
      if (valueText.length > 0) {
        Text(valueText)
          .fontSize(13)
          .fontColor(this.surfacePal().inkSecondary)
      }
      WeReadLineIcon({
        iconName: 'chevronRight',
        iconSize: 16,
        iconColor: this.surfacePal().inkSecondary,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
    }
    .width('100%')
    .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 13, bottom: 13 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onClick();
    })
  }

  @Builder
  private SyncScopeToggleRow(
    title: string,
    subtitle: string,
    checked: boolean,
    onChange: (isOn: boolean) => void,
  ) {
    Row() {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontColor(this.surfacePal().inkPrimary)
        Text(subtitle)
          .fontSize(12)
          .fontColor(this.surfacePal().inkSecondary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ right: 12 })

      Toggle({ type: ToggleType.Switch, isOn: checked })
        .selectedColor(this.surfacePal().accent)
        .onChange((isOn: boolean) => {
          onChange(isOn);
        })
    }
    .width('100%')
    .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
    Column() {
      if (this.showHeader) {
        Row() {
          Text('同步与备份')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.surfacePal().inkPrimary)
          Blank()
        }
        .width('100%')
        .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
        .padding({
          left: OMNI_SPACING.insetDefault + this.headerLeftInsetVp,
          right: OMNI_SPACING.insetDefault,
          top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, OMNI_SPACING.insetDefault),
          bottom: OMNI_SPACING.stackTight,
        })
      }

      Scroll() {
        Column({ space: OMNI_SPACING.stackCard }) {
          // 1. Compact Status & Primary Sync Card
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                Row()
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(
                    this.lastTestSucceeded
                      ? '#16A34A'
                      : (this.isConfigured() ? this.surfacePal().accent : this.surfacePal().inkSecondary)
                  )

                Text(this.lastTestSucceeded ? 'WebDAV 已连通' : (this.isConfigured() ? 'WebDAV 已配置' : '未配置 WebDAV'))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.surfacePal().inkPrimary)

                Blank()

                Button(this.isBusy ? '同步中…' : '立即同步')
                  .type(ButtonType.Normal)
                  .height(32)
                  .borderRadius(OMNI_SHAPES.radiusPill)
                  .padding({ left: 14, right: 14 })
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.isConfigured() && !this.isBusy ? '#FFFFFF' : this.surfacePal().inkSecondary)
                  .backgroundColor(this.isConfigured() && !this.isBusy ? this.surfacePal().accent : this.surfacePal().paperElevated)
                  .enabled(this.isConfigured() && !this.isBusy)
                  .onClick(async () => {
                    this.isBusy = true;
                    this.statusMessage = '正在同步…';
                    try {
                      await this.saveConfig();
                      const res = await this.onSyncNow();
                      this.statusMessage = res;
                      this.lastSyncSummary = res;
                    } finally {
                      this.isBusy = false;
                    }
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text(this.statusMessage)
                .fontSize(12)
                .fontColor(this.surfacePal().inkSecondary)
                .width('100%')

              if (this.lastSyncSummary.length > 0 && this.lastSyncSummary !== this.statusMessage) {
                Text(`上次同步：${this.lastSyncSummary}`)
                  .fontSize(12)
                  .fontColor(this.surfacePal().accent)
                  .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 2. Server Configuration Card (clean inline-label rows)
          Row({ space: 6 }) {
            Text('WebDAV 服务器')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.surfacePal().inkSecondary)
            Column() {
              Text('?')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkSecondary)
            }
            .width(20)
            .height(20)
            .borderRadius(10)
            .border({
              width: OMNI_SHAPES.hairlineWidth,
              color: this.surfacePal().inkSecondary,
            })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              this.showHelpDialog = true;
            })
          }
          .width('100%')
          .padding({ left: 4, top: 4 })
          .alignItems(VerticalAlign.Center)
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
            Column() {
              Row({ space: OMNI_SPACING.inlineDefault }) {
                Text('服务器地址')
                  .fontSize(13)
                  .fontColor(this.surfacePal().inkSecondary)
                  .width(74)
                TextInput({ placeholder: 'https://dav.jianguoyun.com/dav/', text: this.baseUrl })
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14)
                  .fontColor(this.surfacePal().inkPrimary)
                  .placeholderColor(this.surfacePal().inkSecondary)
                  .caretColor(this.surfacePal().accent)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 4, right: 4 })
                  .onChange((val: string) => {
                    this.baseUrl = val;
                    if (this.suggestedFolders.length > 0) {
                      this.suggestedFolders = [];
                    }
                  })
              }
              .width('100%')
              .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetCompact, top: 2, bottom: 2 })
              .alignItems(VerticalAlign.Center)

              if (this.suggestedFolders.length > 0) {
                Column({ space: 6 }) {
                  Text('检测到共享文件夹，点击自动填入：')
                    .fontSize(12)
                    .fontColor(this.surfacePal().inkSecondary)
                    .width('100%')
                  Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                    ForEach(this.suggestedFolders, (folder: string) => {
                      Text(`/${folder}`)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.surfacePal().accent)
                        .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                        .margin({ right: 8, bottom: 6 })
                        .borderRadius(OMNI_SHAPES.radiusPill)
                        .backgroundColor(this.surfacePal().paperElevated)
                        .border({
                          width: OMNI_SHAPES.hairlineWidth,
                          color: this.surfacePal().accent,
                        })
                        .onClick(async () => {
                          const cleanBase = this.baseUrl.trim().replace(/\/+$/, '');
                          this.baseUrl = `${cleanBase}/${folder}/`;
                          this.suggestedFolders = [];
                          await this.saveConfig();
                          this.statusMessage = `已选择 /${folder}/，点击「测试连接」验证写入权限`;
                        })
                    }, (folder: string) => folder)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({
                  left: OMNI_SPACING.insetDefault,
                  right: OMNI_SPACING.insetDefault,
                  bottom: OMNI_SPACING.space100,
                })
                .alignItems(HorizontalAlign.Start)
              }

              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })

              Row({ space: OMNI_SPACING.inlineDefault }) {
                Text('账号')
                  .fontSize(13)
                  .fontColor(this.surfacePal().inkSecondary)
                  .width(74)
                TextInput({ placeholder: '用户名 / 账号邮箱', text: this.username })
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14)
                  .fontColor(this.surfacePal().inkPrimary)
                  .placeholderColor(this.surfacePal().inkSecondary)
                  .caretColor(this.surfacePal().accent)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 4, right: 4 })
                  .onChange((val: string) => {
                    this.username = val;
                  })
              }
              .width('100%')
              .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetCompact, top: 2, bottom: 2 })
              .alignItems(VerticalAlign.Center)

              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })

              Row({ space: OMNI_SPACING.inlineDefault }) {
                Text('应用密码')
                  .fontSize(13)
                  .fontColor(this.surfacePal().inkSecondary)
                  .width(74)
                TextInput({ placeholder: '应用专用密码', text: this.password })
                  .type(InputType.Password)
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14)
                  .fontColor(this.surfacePal().inkPrimary)
                  .placeholderColor(this.surfacePal().inkSecondary)
                  .caretColor(this.surfacePal().accent)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 4, right: 4 })
                  .onChange((val: string) => {
                    this.password = val;
                  })
              }
              .width('100%')
              .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetCompact, top: 2, bottom: 2 })
              .alignItems(VerticalAlign.Center)

              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })

              Row({ space: OMNI_SPACING.inlineDefault }) {
                Text('设备名称')
                  .fontSize(13)
                  .fontColor(this.surfacePal().inkSecondary)
                  .width(74)
                TextInput({ placeholder: '本机设备名', text: this.deviceName })
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14)
                  .fontColor(this.surfacePal().inkPrimary)
                  .placeholderColor(this.surfacePal().inkSecondary)
                  .caretColor(this.surfacePal().accent)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 4, right: 4 })
                  .onChange((val: string) => {
                    this.deviceName = val;
                  })
              }
              .width('100%')
              .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetCompact, top: 2, bottom: 2 })
              .alignItems(VerticalAlign.Center)

              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)

              Row({ space: OMNI_SPACING.inlineDefault }) {
                Column() {
                  WeReadTonalPillButton({
                    label: '保存配置',
                    fullWidth: true,
                    isDark: this.appIsDark,
                    onTap: async () => {
                      await this.saveConfig();
                      this.statusMessage = '已保存配置';
                    },
                  })
                }
                .layoutWeight(1)

                Column() {
                  WeReadTonalPillButton({
                    label: '测试连接',
                    active: true,
                    fullWidth: true,
                    isEnabled: !this.isBusy && this.isConfigured(),
                    isDark: this.appIsDark,
                    onTap: async () => {
                      this.isBusy = true;
                      this.statusMessage = '正在检测连接…';
                      try {
                        const cfg = await this.saveConfig();
                        if (cfg.baseUrl.length === 0) {
                          this.lastTestSucceeded = false;
                          this.statusMessage = '请先填写有效的 WebDAV 服务器地址';
                        } else {
                          const client = new StandardWebDavClient(cfg);
                          const probe = await client.probeConnection();
                          this.lastTestSucceeded = probe.connected && probe.writable;
                          this.suggestedFolders = probe.needsSubpath ? probe.folders : [];
                          this.statusMessage = probe.message.length > 0
                            ? probe.message
                            : (probe.connected ? '连接成功' : '连接失败，请检查地址与账号');
                        }
                      } catch {
                        this.lastTestSucceeded = false;
                        this.statusMessage = '连接异常，请检查网络或证书状态';
                      } finally {
                        this.isBusy = false;
                      }
                    },
                  })
                }
                .layoutWeight(1)
              }
              .width('100%')
              .padding({
                left: OMNI_SPACING.insetDefault,
                right: OMNI_SPACING.insetDefault,
                top: OMNI_SPACING.insetCompact,
                bottom: OMNI_SPACING.insetCompact,
              })
            }
            .width('100%')
          }

          // 3. Sync Scope Toggles Card
          this.GroupLabel('同步内容')
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
            Column() {
              this.SyncScopeToggleRow('阅读进度', '跨端同步阅读位置', this.syncProgress, (val: boolean) => {
                this.syncProgress = val;
                this.saveConfig();
              })
              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })
              this.SyncScopeToggleRow('书签与笔记', '合并书签、划线与批注', this.syncAnnotations, (val: boolean) => {
                this.syncAnnotations = val;
                this.saveConfig();
              })
              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })
              this.SyncScopeToggleRow('排版偏好', '同步主题、字号与翻页方式', this.syncSettings, (val: boolean) => {
                this.syncSettings = val;
                this.saveConfig();
              })
              Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)
                .margin({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault })
              this.SyncScopeToggleRow('阅读时长', '合并各设备阅读时长', this.syncStats, (val: boolean) => {
                this.syncStats = val;
                this.saveConfig();
              })
            }
            .width('100%')
          }

          // 4. Local Backup Card
          this.GroupLabel('本地备份')
          LocalBackupCard({
            preview: this.backupPreview,
            busy: this.backupBusy,
            statusMessage: this.backupStatusMessage,
            onExportBackup: () => {
              this.onExportLocalBackup();
            },
            onImportBackup: () => {
              this.onImportLocalBackup();
            },
          })

          // 5. Transfer Tools Section (legacy optional hook; kept Wi-Fi only)
          if (this.showTransferAndNotesSection && this.showLanTransferAction) {
            this.GroupLabel('传书与书库')
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Column() {
                this.NavActionRow('wifiTransfer', 'Wi-Fi 传书', '', () => {
                  this.onOpenLanTransfer();
                })
              }
              .width('100%')
            }
          }
        }
        .constraintSize({ maxWidth: OMNI_READABLE_MAX_WIDTH_VP })
        .padding({
          left: OMNI_SPACING.insetDefault + this.headerLeftInsetVp,
          right: OMNI_SPACING.insetDefault,
          top: this.showHeader ? 0 : OMNI_SPACING.space050,
          bottom: this.bottomSafeAreaVp + OMNI_SPACING.insetSpacious + 24,
        })
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.surfacePal().paperCanvas)

    if (this.showHelpDialog) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#66000000')
          .onClick(() => {
            this.showHelpDialog = false;
          })

        Column({ space: 12 }) {
          Text('WebDAV 连接教程')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.surfacePal().inkPrimary)
            .width('100%')

          Text('1. 坚果云等网盘\n地址填 https://dav.jianguoyun.com/dav/，账号填注册邮箱，密码必须在网页端「账户信息 → 安全选项」生成应用专用密码（非登录密码）。')
            .fontSize(13)
            .lineHeight(19)
            .fontColor(this.surfacePal().inkSecondary)
            .width('100%')

          Text('2. 群晖 / 飞牛 / QNAP 等 NAS\n根目录通常不可直接创建文件夹。可先填 http://NAS地址:5005 后点「测试连接」，自动选择下方探测到的共享文件夹（如 /home/ 或 /books/）。')
            .fontSize(13)
            .lineHeight(19)
            .fontColor(this.surfacePal().inkSecondary)
            .width('100%')

          Text('3. 权限与网络\n确保该账号拥有对应共享文件夹的读写权限；局域网地址需保证设备与 NAS 在同一网络。')
            .fontSize(13)
            .lineHeight(19)
            .fontColor(this.surfacePal().inkSecondary)
            .width('100%')

          Row() {
            Blank()
            Text('知道了')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.surfacePal().accent)
              .padding({ left: 16, right: 8, top: 8, bottom: 4 })
              .onClick(() => {
                this.showHelpDialog = false;
              })
          }
          .width('100%')
        }
        .width('86%')
        .constraintSize({ maxWidth: 400 })
        .padding(20)
        .borderRadius(16)
        .backgroundColor(this.surfacePal().paperSurface)
      }
      .width('100%')
      .height('100%')
    }
    }
    .width('100%')
    .height('100%')
  }
}
