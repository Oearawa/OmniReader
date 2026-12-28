import { common } from '@kit.AbilityKit';
import {
  Book,
  OpdsAcquisitionLink,
  OpdsCatalogConfig,
  OpdsCatalogDao,
  OpdsEntry,
  OpdsFeed,
} from 'core_model';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniListSkeleton } from '../common/OmniLoadingPrimitives';
import { OmniGlassSurface, OmniGroupedCard, OmniPressable } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPrimaryPillButton,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { importBookFromBytes } from '../reader/LocalTxtImporter';
import { OpdsCatalogService } from './OpdsCatalogService';

@Component
export struct OpdsCatalogView {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  abilityContext: common.UIAbilityContext | null = null;
  catalogDao: OpdsCatalogDao | null = null;
  existingBooksProvider: () => Promise<Book[]> = async () => [];
  onBookImported: (book: Book, isManagedCopy: boolean) => Promise<void> = async () => {};
  onOpenBook: (book: Book) => void = () => {};
  onDismiss: () => void = () => {};

  private readonly service: OpdsCatalogService = new OpdsCatalogService();
  @State catalogs: OpdsCatalogConfig[] = [];
  @State showEditDialog: boolean = false;
  @State editingCatalogId: string = '';
  @State inputName: string = '';
  @State inputBaseUrl: string = 'http://';
  @State inputUsername: string = '';
  @State inputPassword: string = '';

  @State activeCatalog: OpdsCatalogConfig | null = null;
  @State feedStack: OpdsFeed[] = [];
  @State loadingFeed: boolean = false;
  @State feedError: string = '';
  @State searchQuery: string = '';
  @State statusBanner: string = '';
  @State downloadingKey: string = '';
  @State importedEntryIds: string[] = [];
  private importedBooksMap: Map<string, Book> = new Map<string, Book>();
  private isDisposed: boolean = false;
  private feedRequestGen: number = 0;

  aboutToAppear(): void {
    this.isDisposed = false;
    this.reloadCatalogs();
  }

  aboutToDisappear(): void {
    this.isDisposed = true;
    this.feedRequestGen += 1;
  }

  private async reloadCatalogs(): Promise<void> {
    if (this.catalogDao === null) {
      return;
    }
    const list = await this.catalogDao.listAll();
    if (!this.isDisposed) {
      this.catalogs = list;
    }
  }

  private currentFeed(): OpdsFeed | null {
    return this.feedStack.length > 0 ? this.feedStack[this.feedStack.length - 1] : null;
  }

  private async openFeedUrl(catalog: OpdsCatalogConfig, url: string, pushToStack: boolean): Promise<void> {
    const gen = ++this.feedRequestGen;
    this.loadingFeed = true;
    this.feedError = '';
    const res = await this.service.fetchFeed(catalog, url);
    if (this.isDisposed || gen !== this.feedRequestGen) {
      return;
    }
    if (res.ok && res.feed !== null) {
      this.feedStack = pushToStack ? [...this.feedStack, res.feed] : [res.feed];
    } else {
      this.feedError = res.errorMessage;
    }
    this.loadingFeed = false;
  }

  private async appendNextPage(catalog: OpdsCatalogConfig, nextUrl: string): Promise<void> {
    const gen = ++this.feedRequestGen;
    this.loadingFeed = true;
    this.feedError = '';
    const res = await this.service.fetchFeed(catalog, nextUrl);
    if (this.isDisposed || gen !== this.feedRequestGen) {
      return;
    }
    const cur = this.currentFeed();
    if (res.ok && res.feed !== null && cur !== null) {
      const merged: OpdsFeed = {
        title: cur.title,
        feedUrl: cur.feedUrl,
        nextPageUrl: res.feed.nextPageUrl,
        searchTemplateUrl: cur.searchTemplateUrl,
        entries: [...cur.entries, ...res.feed.entries],
      };
      this.feedStack = [...this.feedStack.slice(0, this.feedStack.length - 1), merged];
    } else if (!res.ok) {
      this.feedError = res.errorMessage;
    }
    this.loadingFeed = false;
  }

  private async handleDownload(catalog: OpdsCatalogConfig, entry: OpdsEntry, link: OpdsAcquisitionLink): Promise<void> {
    const key = `${entry.id}::${link.href}`;
    if (this.downloadingKey.length > 0) {
      return;
    }
    this.downloadingKey = key;
    const outcome = await this.service.downloadAndImportBook(
      catalog,
      entry,
      link,
      async (displayName: string, mimeType: string, bytes: Uint8Array) => {
        if (this.abilityContext === null) {
          return { status: 'FAILED', displayName, reason: '缺少应用上下文' };
        }
        return importBookFromBytes(this.abilityContext, displayName, mimeType, bytes);
      },
      () => this.existingBooksProvider(),
      (book: Book, isManagedCopy: boolean) => this.onBookImported(book, isManagedCopy),
    );
    if (this.isDisposed) {
      return;
    }
    this.downloadingKey = '';
    if (outcome.ok && outcome.book !== null) {
      this.importedBooksMap.set(entry.id, outcome.book);
      if (this.importedEntryIds.indexOf(entry.id) < 0) {
        this.importedEntryIds = [...this.importedEntryIds, entry.id];
      }
      this.statusBanner = outcome.alreadyOnBookshelf
        ? `已在书架：${outcome.book.title}`
        : `已下载并入架：${outcome.book.title}`;
    } else {
      this.statusBanner = outcome.errorMessage;
    }
  }

  private openAddDialog(existing: OpdsCatalogConfig | null): void {
    if (existing !== null) {
      this.editingCatalogId = existing.catalogId;
      this.inputName = existing.name;
      this.inputBaseUrl = existing.baseUrl;
      this.inputUsername = existing.username ?? '';
      this.inputPassword = existing.password ?? '';
    } else {
      this.editingCatalogId = '';
      this.inputName = '';
      this.inputBaseUrl = 'http://';
      this.inputUsername = '';
      this.inputPassword = '';
    }
    this.showEditDialog = true;
  }

  private async saveEditedCatalog(): Promise<void> {
    if (this.catalogDao === null) {
      return;
    }
    const name = this.inputName.trim();
    const baseUrl = this.inputBaseUrl.trim();
    const lowerUrl = baseUrl.toLowerCase();
    if (name.length === 0 || (!lowerUrl.startsWith('http://') && !lowerUrl.startsWith('https://'))) {
      return;
    }
    const now = Date.now();
    const cat: OpdsCatalogConfig = {
      catalogId: this.editingCatalogId.length > 0 ? this.editingCatalogId : `opds-${now}`,
      name,
      baseUrl,
      username: this.inputUsername.trim().length > 0 ? this.inputUsername.trim() : null,
      password: this.inputPassword.length > 0 ? this.inputPassword : null,
      createdAt: now,
      updatedAt: now,
    };
    this.showEditDialog = false;
    await this.catalogDao.upsert(cat);
    await this.reloadCatalogs();
  }

  @Builder
  private EditCatalogModal() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.showEditDialog = false;
        })

      Column() {
        OmniGlassSurface({
          glassStyle: resolveReaderGlassStyle(this.surfacePal().paperSurface, this.appIsDark),
          radiusVp: OMNI_SHAPES.radiusCard,
          enableBlur: true,
          shadowRadius: 18,
        }) {
          Column({ space: 10 }) {
            Text(this.editingCatalogId.length > 0 ? '编辑 OPDS 书库' : '添加 OPDS 书库')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
              .width('100%')

            TextInput({ placeholder: '书库名称（例如：家庭 Calibre）', text: this.inputName })
              .height(40)
              .fontColor(this.surfacePal().inkPrimary)
              .placeholderColor(this.surfacePal().inkSecondary)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.pal().controlBg)
              .onChange((v: string) => {
                this.inputName = v;
              })

            TextInput({ placeholder: 'OPDS 地址（http://...）', text: this.inputBaseUrl })
              .height(40)
              .fontColor(this.surfacePal().inkPrimary)
              .placeholderColor(this.surfacePal().inkSecondary)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.pal().controlBg)
              .onChange((v: string) => {
                this.inputBaseUrl = v;
              })

            TextInput({ placeholder: '账号（可选）', text: this.inputUsername })
              .height(40)
              .fontColor(this.surfacePal().inkPrimary)
              .placeholderColor(this.surfacePal().inkSecondary)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.pal().controlBg)
              .onChange((v: string) => {
                this.inputUsername = v;
              })

            TextInput({ placeholder: '密码（可选）', text: this.inputPassword })
              .type(InputType.Password)
              .height(40)
              .fontColor(this.surfacePal().inkPrimary)
              .placeholderColor(this.surfacePal().inkSecondary)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.pal().controlBg)
              .onChange((v: string) => {
                this.inputPassword = v;
              })

            Row({ space: 10 }) {
              Button('取消')
                .type(ButtonType.Normal)
                .height(38)
                .borderRadius(OMNI_SHAPES.radiusControl)
                .fontSize(13)
                .fontColor(this.surfacePal().inkSecondary)
                .backgroundColor(this.pal().controlBg)
                .layoutWeight(1)
                .onClick(() => {
                  this.showEditDialog = false;
                })

              Button('保存')
                .type(ButtonType.Normal)
                .height(38)
                .borderRadius(OMNI_SHAPES.radiusControl)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .backgroundColor(this.surfacePal().accent)
                .layoutWeight(1)
                .onClick(() => {
                  this.saveEditedCatalog();
                })
            }
            .width('100%')
            .margin({ top: OMNI_SPACING.space050 })
          }
          .width('100%')
          .padding(OMNI_SPACING.insetSpacious)
        }
      }
      .width('86%')
      .constraintSize({ maxWidth: 440 })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        // Top header bar
        Row({ space: OMNI_SPACING.inlineDefault }) {
          if (this.activeCatalog !== null) {
            Button({ type: ButtonType.Normal }) {
              WeReadLineIcon({
                iconName: 'back',
                iconSize: 18,
                iconColor: this.surfacePal().inkPrimary,
                strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
              })
            }
              .width(34)
              .height(34)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                if (this.feedStack.length > 1) {
                  this.feedStack = this.feedStack.slice(0, this.feedStack.length - 1);
                  this.feedError = '';
                } else {
                  this.activeCatalog = null;
                  this.feedStack = [];
                  this.feedError = '';
                  this.searchQuery = '';
                }
              })
          } else {
            WeReadLineIcon({
              iconName: 'opdsCatalog',
              iconSize: 20,
              iconColor: this.surfacePal().accent,
              strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
            })
          }

          Column({ space: OMNI_SPACING.space025 }) {
            Text(
              this.activeCatalog === null
                ? 'OPDS 书库'
                : (this.currentFeed()?.title ?? this.activeCatalog.name),
            )
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.activeCatalog !== null) {
              Text(this.activeCatalog.name)
                .fontSize(11)
                .fontColor(this.surfacePal().inkSecondary)
                .maxLines(1)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.activeCatalog === null) {
            WeReadPrimaryPillButton({
              label: '添加书库',
              leadingIcon: 'plus',
              isDark: this.appIsDark,
              onTap: () => {
                this.openAddDialog(null);
              },
            })
          }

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
              this.onDismiss();
            })
        }
        .width('100%')
        .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetCompact, top: OMNI_SPACING.insetCompact, bottom: OMNI_SPACING.insetCompact })
        .backgroundColor(this.surfacePal().paperSurface)

        Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)

        if (this.statusBanner.length > 0) {
          Text(this.statusBanner)
            .fontSize(12)
            .fontColor(this.surfacePal().accent)
            .width('100%')
            .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: OMNI_SPACING.space100, bottom: OMNI_SPACING.space100 })
            .backgroundColor(weReadAccentSoftBg(this.pal()))
        }

        if (this.activeCatalog === null) {
          if (this.catalogs.length === 0) {
            Column({ space: 10 }) {
              Text('暂无 OPDS 书库')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkPrimary)
              Text('支持 Calibre-Web、Komga、Kavita 等书库')
                .fontSize(13)
                .fontColor(this.surfacePal().inkSecondary)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .padding(OMNI_SPACING.space300)
          } else {
            List({ space: 10 }) {
              ForEach(this.catalogs, (cat: OpdsCatalogConfig) => {
                ListItem() {
                  OmniPressable({
                    onTap: () => {
                      this.activeCatalog = cat;
                      this.feedStack = [];
                      this.searchQuery = '';
                      this.openFeedUrl(cat, cat.baseUrl, false);
                    },
                  }) {
                    OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 14 }) {
                      Row({ space: 10 }) {
                        Column({ space: OMNI_SPACING.space050 }) {
                          Text(cat.name)
                            .fontSize(15)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.surfacePal().inkPrimary)
                          Text(cat.baseUrl)
                            .fontSize(12)
                            .fontColor(this.surfacePal().inkSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        Button('编辑')
                          .type(ButtonType.Normal)
                          .height(30)
                          .backgroundColor(Color.Transparent)
                          .fontSize(12)
                          .fontColor(this.surfacePal().accent)
                          .onClick(() => {
                            this.openAddDialog(cat);
                          })

                        Button('删除')
                          .type(ButtonType.Normal)
                          .height(30)
                          .backgroundColor(Color.Transparent)
                          .fontSize(12)
                          .fontColor(this.surfacePal().danger)
                          .onClick(async () => {
                            if (this.catalogDao !== null) {
                              await this.catalogDao.deleteById(cat.catalogId);
                              await this.reloadCatalogs();
                            }
                          })
                      }
                      .width('100%')
                    }
                  }
                }
              }, (cat: OpdsCatalogConfig) => cat.catalogId)
            }
            .width('100%')
            .layoutWeight(1)
            .padding(14)
          }
        } else {
          // Feed view
          if ((this.currentFeed()?.searchTemplateUrl ?? '').length > 0) {
            Row({ space: OMNI_SPACING.inlineDefault }) {
              TextInput({ placeholder: '在当前书库中搜索...', text: this.searchQuery })
                .height(38)
                .fontColor(this.surfacePal().inkPrimary)
                .placeholderColor(this.surfacePal().inkSecondary)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .backgroundColor(this.pal().controlBg)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.searchQuery = v;
                })

              Button('搜索')
                .type(ButtonType.Normal)
                .height(38)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .padding({ left: 16, right: 16 })
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .backgroundColor(this.surfacePal().accent)
                .onClick(async () => {
                  const cat = this.activeCatalog;
                  const tpl = this.currentFeed()?.searchTemplateUrl ?? '';
                  if (cat !== null && tpl.length > 0 && this.searchQuery.trim().length > 0) {
                    this.loadingFeed = true;
                    this.feedError = '';
                    const res = await this.service.searchFeed(cat, tpl, this.searchQuery.trim());
                    if (res.ok && res.feed !== null) {
                      this.feedStack = [...this.feedStack, res.feed];
                    } else {
                      this.feedError = res.errorMessage;
                    }
                    this.loadingFeed = false;
                  }
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: OMNI_SPACING.space100, bottom: OMNI_SPACING.space100 })
            .backgroundColor(this.surfacePal().paperSurface)
          }

          if (this.loadingFeed && this.currentFeed() === null) {
            Column() {
              OmniListSkeleton({
                isDark: this.appIsDark,
                rowCount: 5,
                showThumbnail: false,
                statusMessage: '正在加载书库目录…',
              })
            }
            .width('100%')
            .layoutWeight(1)
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          } else if (this.feedError.length > 0 && this.currentFeed() === null) {
            Column({ space: 10 }) {
              Text(this.feedError)
                .fontSize(14)
                .fontColor(this.surfacePal().danger)
              Button('重试')
                .type(ButtonType.Normal)
                .height(34)
                .borderRadius(OMNI_SHAPES.radiusPill)
                .padding({ left: 18, right: 18 })
                .fontSize(13)
                .fontColor(this.surfacePal().accent)
                .backgroundColor(this.pal().controlBg)
                .onClick(() => {
                  const cat = this.activeCatalog;
                  if (cat !== null) {
                    this.openFeedUrl(cat, cat.baseUrl, false);
                  }
                })
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .padding(OMNI_SPACING.space300)
          } else if (this.currentFeed() !== null) {
            List({ space: 10 }) {
              ForEach(this.currentFeed()!.entries, (entry: OpdsEntry) => {
                ListItem() {
                  if (entry.isNavigation && (entry.navigationUrl ?? '').length > 0) {
                    OmniPressable({
                      onTap: () => {
                        const cat = this.activeCatalog;
                        const navUrl = entry.navigationUrl ?? '';
                        if (cat !== null && navUrl.length > 0) {
                          this.openFeedUrl(cat, navUrl, true);
                        }
                      },
                    }) {
                      OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 14 }) {
                        Row({ space: OMNI_SPACING.inlineDefault }) {
                          Column({ space: 3 }) {
                            Text(entry.title)
                              .fontSize(15)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.surfacePal().inkPrimary)
                            if (entry.summary.length > 0) {
                              Text(entry.summary)
                                .fontSize(12)
                                .fontColor(this.surfacePal().inkSecondary)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)

                          WeReadLineIcon({
                            iconName: 'chevronRight',
                            iconSize: 18,
                            iconColor: this.surfacePal().inkSecondary,
                            strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                          })
                        }
                        .width('100%')
                      }
                    }
                  } else {
                    OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetCompact }) {
                      Row({ space: OMNI_SPACING.inlineRelaxed }) {
                        Column() {
                          Text(entry.title.slice(0, 6))
                            .fontSize(10)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.appIsDark ? '#EAECEF' : '#4A4238')
                            .textAlign(TextAlign.Center)
                            .maxLines(3)
                        }
                        .width(54)
                        .height(74)
                        .padding(6)
                        .justifyContent(FlexAlign.Center)
                        .backgroundColor(this.appIsDark ? this.surfacePal().paperElevated : '#F3EFE6')
                        .borderRadius(OMNI_SHAPES.radiusCover)
                        .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfacePal().inkHairline })

                        Column({ space: OMNI_SPACING.space050 }) {
                          Text(entry.title)
                            .fontSize(15)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.surfacePal().inkPrimary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          if (entry.author.length > 0) {
                            Text(entry.author)
                              .fontSize(12)
                              .fontColor(this.surfacePal().inkSecondary)
                              .maxLines(1)
                          }
                          if (entry.summary.length > 0) {
                            Text(entry.summary)
                              .fontSize(11)
                              .fontColor(this.surfacePal().inkSecondary)
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                          Row({ space: OMNI_SPACING.inlineDefault }) {
                            if (this.importedEntryIds.indexOf(entry.id) >= 0) {
                              Button('已入架 · 阅读')
                                .type(ButtonType.Normal)
                                .height(30)
                                .borderRadius(OMNI_SHAPES.radiusPill)
                                .padding({ left: 12, right: 12 })
                                .fontSize(12)
                                .fontColor('#FFFFFF')
                                .backgroundColor('#14A44D')
                                .onClick(() => {
                                  const b = this.importedBooksMap.get(entry.id);
                                  if (b !== undefined) {
                                    this.onDismiss();
                                    this.onOpenBook(b);
                                  }
                                })
                            } else {
                              ForEach(entry.acquisitions.slice(0, 3), (link: OpdsAcquisitionLink) => {
                                Button(
                                  this.downloadingKey === `${entry.id}::${link.href}`
                                    ? '下载中...'
                                    : `下载 ${link.format.toUpperCase()}`,
                                )
                                  .type(ButtonType.Normal)
                                  .enabled(this.downloadingKey.length === 0)
                                  .height(30)
                                  .borderRadius(OMNI_SHAPES.radiusPill)
                                  .padding({ left: 12, right: 12 })
                                  .fontSize(12)
                                  .fontColor(this.surfacePal().accent)
                                  .backgroundColor(weReadAccentSoftBg(this.pal()))
                                  .onClick(() => {
                                    const cat = this.activeCatalog;
                                    if (cat !== null) {
                                      this.handleDownload(cat, entry, link);
                                    }
                                  })
                              }, (link: OpdsAcquisitionLink) => `${entry.id}_${link.format}_${link.href}`)
                            }
                          }
                          .margin({ top: OMNI_SPACING.space025 })
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)
                      }
                      .width('100%')
                    }
                  }
                }
              }, (entry: OpdsEntry) => `${entry.id}_${entry.title}`)

              if ((this.currentFeed()?.nextPageUrl ?? '').length > 0) {
                ListItem() {
                  Row() {
                    Button(this.loadingFeed ? '正在加载...' : '加载下一页')
                      .type(ButtonType.Normal)
                      .enabled(!this.loadingFeed)
                      .height(36)
                      .borderRadius(OMNI_SHAPES.radiusPill)
                      .padding({ left: 20, right: 20 })
                      .fontSize(13)
                      .fontColor(this.surfacePal().accent)
                      .backgroundColor(this.surfacePal().paperSurface)
                      .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfacePal().inkHairline })
                      .onClick(() => {
                        const cat = this.activeCatalog;
                        const nextUrl = this.currentFeed()?.nextPageUrl ?? '';
                        if (cat !== null && nextUrl.length > 0) {
                          this.appendNextPage(cat, nextUrl);
                        }
                      })
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 6, bottom: OMNI_SPACING.insetCompact })
                }
              }
            }
            .width('100%')
            .layoutWeight(1)
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          }
        }
      }
      .width('94%')
      .height('86%')
      .constraintSize({ maxWidth: 660 })
      .backgroundColor(this.surfacePal().paperCanvas)
      .borderRadius(OMNI_SHAPES.radiusSheet)
      .border({ width: OMNI_SHAPES.borderWidth, color: this.surfacePal().inkHairline })
      .clip(true)
      .shadow({ radius: 22, color: '#33000000', offsetX: 0, offsetY: 6 })

      if (this.showEditDialog) {
        this.EditCatalogModal()
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topSafeAreaVp, bottom: this.bottomSafeAreaVp })
  }
}
