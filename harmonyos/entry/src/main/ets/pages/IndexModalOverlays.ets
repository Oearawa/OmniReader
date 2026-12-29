import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AnnotationColor,
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  HighlightNoteRecord,
  ReadingSessionRecord,
  ReadingStatsSnapshot,
  ReplaceRuleRecord,
  TtsSkipRuleConfig,
  TtsVoiceOption,
  createDefaultTtsSkipRuleConfig,
  epochMsToLocalDateKey,
  validateCustomChapterRegex,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import {
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OmniSurfacePalette,
  resolveDialogEnterScale,
  resolveOmniSurfacePalette,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniLoadingIndicator, OmniLoadingPillCard } from '../common/OmniLoadingPrimitives';
import { OmniGlassDialogCard, OmniGlassSheetSurface, OmniGlassSurface } from '../common/OmniPrimitives';
import { BookImportProgress, createIdleBookImportProgress } from '../reader';
import { copyTextToPasteboard } from '../reader/ReaderAnnotationSupport';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadSheetDragHandle,
  WeReadTonalPillButton,
  getWeReadPalette,
  weReadSubtleBorder,
} from '../common/WeReadTheme';
import { AllNotesView } from '../notes/AllNotesView';
import { HarmonyArkDataPersistenceStore } from '../persistence/HarmonyArkDataPersistenceStore';
import { BackupPreviewCounts } from '../persistence/LocalBackupManager';
import { formatReadingDuration } from '../stats/ReadingStatsView';
import { TtsPlaybackEngine } from '../tts/TtsPlaybackEngine';
import { TtsVoiceAndSkipView } from '../tts/TtsVoiceAndSkipView';
import { BookshelfGroupAndBackupModals } from './BookshelfTabView';
import { BackupUiState } from './HarmonySyncAndBackupService';

export type IndexActiveOverlay =
  | 'NONE'
  | 'READING_STATS'
  | 'TTS_VOICE'
  | 'GROUP_MANAGER'
  | 'ASSIGN_GROUP'
  | 'BATCH_DELETE'
  | 'BACKUP_DIALOG'
  | 'LAN_TRANSFER'
  | 'REPLACE_RULES'
  | 'QUICK_IMPORT_SOURCE'
  | 'TRIAL_HISTORY'
  | 'ALL_NOTES';

export interface IndexBannerState {
  syncBannerMessage: string;
  exitPromptMessage: string;
  continuationBannerMessage: string;
}

export interface BookOpeningUiState {
  isOpeningBook: boolean;
  openingStageMessage: string;
}

export interface ReadingStatsUiData {
  snapshot: ReadingStatsSnapshot;
  sessions: ReadingSessionRecord[];
}

export interface ReplaceRulesUiState {
  rules: ReplaceRuleRecord[];
  revision: number;
  bookEnabledMap: Record<string, boolean>;
}

export interface SourcesUiState {
  snapshot: Object[];
  revision: number;
}

export interface CloudSyncUiState {
  webDavConfig: WebDavConfig | null;
  unreadUpdatesMap: Record<string, number>;
  isRefreshingUpdates: boolean;
}

function formatOverlayFileSizeLabel(bytes?: number): string {
  const val = bytes ?? 0;
  if (val <= 0) {
    return '未知大小';
  }
  if (val < 1024) {
    return `${val} B`;
  }
  if (val < 1024 * 1024) {
    return `${(val / 1024).toFixed(1)} KB`;
  }
  return `${(val / (1024 * 1024)).toFixed(2)} MB`;
}

function resolveSourceOrPathLabel(target: Book): string {
  if (target.format === 'WEB') {
    return target.bookUrl ?? '远程来源';
  }
  const localPath = target.localPath ?? '';
  return localPath.length > 0 ? localPath : '本地存储';
}

function modalScrimTransition(reduceMotion: boolean): TransitionEffect {
  if (reduceMotion) {
    return TransitionEffect.IDENTITY;
  }
  return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
}

function centeredDialogTransition(reduceMotion: boolean): TransitionEffect {
  if (reduceMotion) {
    return TransitionEffect.IDENTITY;
  }
  const scale: number = resolveDialogEnterScale(reduceMotion);
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: scale, y: scale }))
      .animation({ duration: 200, curve: Curve.FastOutSlowIn }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: scale, y: scale }))
      .animation({ duration: 160, curve: Curve.FastOutSlowIn }),
  );
}

function bottomSheetTransition(reduceMotion: boolean): TransitionEffect {
  if (reduceMotion) {
    return TransitionEffect.IDENTITY;
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 36 }))
      .animation({ duration: 200, curve: Curve.FastOutSlowIn }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 36 }))
      .animation({ duration: 160, curve: Curve.FastOutSlowIn }),
  );
}

@Component
export struct BookDetailsEditModal {
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop target: Book;
  @Prop isDark: boolean = false;
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  onDismiss: () => void = () => {};
  onSaveEdited: (updated: Book) => Promise<void> = async () => {};

  @State private editTitle: string = '';
  @State private editAuthor: string = '';
  @State private editCoverUri: string = '';
  @State private editChapterRegex: string = '';
  @State private titleError: boolean = false;
  @State private regexError: boolean = false;
  @State private readSec: number = 0;
  @State private bookmarkCount: number = 0;
  @State private noteCount: number = 0;
  @State private cachedChapters: number = 0;

  aboutToAppear(): void {
    this.editTitle = this.target.title;
    this.editAuthor = this.target.author;
    this.editCoverUri = this.target.coverUri ?? '';
    this.editChapterRegex = this.target.chapterRegexOverride ?? '';
    this.titleError = false;
    this.regexError = false;
    this.loadAsyncStats().catch(() => {});
  }

  private async loadAsyncStats(): Promise<void> {
    if (this.persistenceCoordinator === null) {
      return;
    }
    try {
      this.readSec = await this.persistenceCoordinator.getBookTotalReadingSec(
        this.target.bookId,
        this.target.partialHash ?? '',
      );
      this.bookmarkCount = (await this.persistenceCoordinator.loadBookmarks(this.target.bookId)).length;
      this.noteCount = (await this.persistenceCoordinator.loadHighlights(this.target.bookId)).length;
    } catch {
      // Fallback to 0 in previewer
    }
  }

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .transition(modalScrimTransition(this.reduceMotion))

      Column({ space: 10 }) {
        Text('书籍信息与详情')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal().primaryText)

        Text('书名')
          .fontSize(12)
          .fontColor(this.pal().secondaryText)
        TextInput({ text: this.editTitle, placeholder: '请输入书名' })
          .height(40)
          .fontSize(14)
          .fontColor(this.pal().primaryText)
          .backgroundColor(this.pal().canvas)
          .borderRadius(8)
          .padding({ left: 10, right: 10 })
          .onChange((val: string) => {
            this.editTitle = val;
            if (this.titleError && val.trim().length > 0) {
              this.titleError = false;
            }
          })
        if (this.titleError) {
          Text('书名不能为空')
            .fontSize(11)
            .fontColor(this.pal().danger)
        }

        Text('作者')
          .fontSize(12)
          .fontColor(this.pal().secondaryText)
        TextInput({ text: this.editAuthor, placeholder: '请输入作者' })
          .height(40)
          .fontSize(14)
          .fontColor(this.pal().primaryText)
          .backgroundColor(this.pal().canvas)
          .borderRadius(8)
          .padding({ left: 10, right: 10 })
          .onChange((val: string) => {
            this.editAuthor = val;
          })

        Text('封面地址（留空默认）')
          .fontSize(12)
          .fontColor(this.pal().secondaryText)
        TextInput({ text: this.editCoverUri, placeholder: '本地图片路径或封面地址' })
          .height(40)
          .fontSize(13)
          .fontColor(this.pal().primaryText)
          .backgroundColor(this.pal().canvas)
          .borderRadius(8)
          .padding({ left: 10, right: 10 })
          .onChange((val: string) => {
            this.editCoverUri = val;
          })

        if (this.target.format === 'TXT') {
          Text('自定义分章规则（留空默认）')
            .fontSize(12)
            .fontColor(this.pal().secondaryText)
          TextInput({ text: this.editChapterRegex, placeholder: '例如：^第[0-9]+回.*$' })
            .height(40)
            .fontSize(13)
            .fontColor(this.pal().primaryText)
            .backgroundColor(this.pal().canvas)
            .borderRadius(8)
            .padding({ left: 10, right: 10 })
            .onChange((val: string) => {
              this.editChapterRegex = val;
              if (this.regexError) {
                this.regexError = false;
              }
            })
          if (this.regexError) {
            Text('分章规则语法无效或复杂度过高')
              .fontSize(11)
              .fontColor(this.pal().danger)
          }
        }

        Text(
          this.target.format === 'WEB'
            ? `格式：WEB · 已缓存 ${this.cachedChapters} / ${this.target.totalChapters} 章`
            : `格式：${this.target.format} · ${formatOverlayFileSizeLabel(this.target.fileSize ?? 0)}`,
        )
          .fontSize(12)
          .fontColor(this.pal().primaryText)

        Text(
          `${this.target.format === 'WEB' ? '来源地址' : '存储路径'}：${resolveSourceOrPathLabel(this.target)}`,
        )
          .fontSize(12)
          .fontColor(this.pal().secondaryText)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(
          `阅读进度：已读 ${Math.round(this.target.progressRatio * 100)}% · 累计 ${formatReadingDuration(this.readSec)}`,
        )
          .fontSize(12)
          .fontColor(this.pal().accent)

        Text(
          `书签与标注：${this.bookmarkCount} 条书签 · ${this.noteCount} 条划线 · 最近阅读 ${this.target.lastReadAt > 0 ? epochMsToLocalDateKey(this.target.lastReadAt) : '暂无'}`,
        )
          .fontSize(11)
          .fontColor(this.pal().secondaryText)

        Row({ space: 10 }) {
          Button('关闭')
            .layoutWeight(1)
            .height(38)
            .fontSize(14)
            .fontColor(this.pal().secondaryText)
            .backgroundColor(this.pal().canvas)
            .onClick(() => {
              this.onDismiss();
            })
          Button('保存')
            .layoutWeight(1)
            .height(38)
            .fontSize(14)
            .fontColor(Color.White)
            .backgroundColor(this.pal().accent)
            .onClick(() => {
              const trimmedTitle = this.editTitle.trim();
              if (trimmedTitle.length === 0) {
                this.titleError = true;
                return;
              }
              const rawRegex = this.editChapterRegex.trim();
              let safeRegex: string | null = null;
              if (rawRegex.length > 0) {
                safeRegex = validateCustomChapterRegex(rawRegex);
                if (safeRegex === null) {
                  this.regexError = true;
                  return;
                }
              }
              const trimmedAuthor = this.editAuthor.trim().length > 0 ? this.editAuthor.trim() : '未知作者';
              const trimmedCover = this.editCoverUri.trim();
              const updated: Book = {
                bookId: this.target.bookId,
                format: this.target.format,
                title: trimmedTitle,
                author: trimmedAuthor,
                coverUri: trimmedCover.length > 0 ? trimmedCover : null,
                sourceType: this.target.sourceType,
                localPath: this.target.localPath,
                fileSize: this.target.fileSize,
                partialHash: this.target.partialHash,
                charset: this.target.charset,
                bookUrl: this.target.bookUrl,
                totalChapters: this.target.totalChapters,
                addedAt: this.target.addedAt,
                lastReadAt: this.target.lastReadAt,
                progressRatio: this.target.progressRatio,
                currentLocator: this.target.currentLocator,
                groupName: this.target.groupName,
                inBookshelf: this.target.inBookshelf,
                isPinned: this.target.isPinned,
                chapterRegexOverride: safeRegex,
              };
              this.onSaveEdited(updated).catch(() => {});
            })
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('88%')
      .constraintSize({ maxWidth: 420 })
      .padding(18)
      .backgroundColor(this.pal().surface)
      .borderRadius(16)
      .alignItems(HorizontalAlign.Start)
      .transition(centeredDialogTransition(this.reduceMotion))
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct QuickImportSourceModal {
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop isDark: boolean = false;
  onDismiss: () => void = () => {};
  onPickFromFile: () => void = () => {};
  onImportJson: (jsonText: string) => void = () => {};

  @State private jsonText: string = '';

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .transition(modalScrimTransition(this.reduceMotion))
        .onClick(() => {
          this.onDismiss();
        })
      Column() {
        OmniGlassDialogCard({ isDark: this.isDark, widthPercent: '88%', maxWidthVp: 440, paddingVp: 20 }) {
          Column({ space: 12 }) {
            Text('导入 JSON')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal().primaryText)
          .width('100%')
        TextArea({ placeholder: '粘贴 JSON 对象或数组', text: this.jsonText })
          .height(140)
          .fontSize(13)
          .fontColor(this.pal().primaryText)
          .placeholderColor(this.pal().secondaryText)
          .backgroundColor(this.pal().controlBg)
          .borderRadius(12)
          .onChange((val: string) => {
            this.jsonText = val;
          })
        Row({ space: 10 }) {
          Button('从文件导入')
            .fontSize(13)
            .fontColor(this.pal().accent)
            .backgroundColor(this.pal().controlBg)
            .borderRadius(18)
            .onClick(() => {
              this.onDismiss();
              this.onPickFromFile();
            })
          Blank()
          Button('取消')
            .fontSize(13)
            .fontColor(this.pal().secondaryText)
            .backgroundColor(this.pal().controlBg)
            .borderRadius(18)
            .onClick(() => {
              this.onDismiss();
            })
          Button('导入')
            .fontSize(13)
            .fontColor('#FFFFFF')
            .backgroundColor(this.pal().accent)
            .borderRadius(18)
            .onClick(() => {
              const payload = this.jsonText;
              this.onDismiss();
              this.onImportJson(payload);
            })
        }
        .width('100%')
          }
          .width('100%')
        }
      }
      .transition(centeredDialogTransition(this.reduceMotion))
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct TrialHistoryModal {
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop trialBooks: Book[] = [];
  @Prop isDark: boolean = false;
  onDismiss: () => void = () => {};
  onOpenBook: (book: Book) => void = () => {};
  onPromoteBook: (book: Book) => void = () => {};
  onDeleteBook: (bookId: string) => void = () => {};
  onClearAll: (targets: Book[]) => void = () => {};

  private pal(): WeReadPalette {
    return getWeReadPalette(this.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .transition(modalScrimTransition(this.reduceMotion))

      Column({ space: 10 }) {
        Row() {
          Text(`浏览历史 (${this.trialBooks.length})`)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().primaryText)
          Blank()
          if (this.trialBooks.length > 0) {
            Text('清空历史')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal().danger)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                try {
                  this.getUIContext().showAlertDialog({
                    title: '清空浏览历史',
                    message: `清空全部 ${this.trialBooks.length} 条浏览记录及缓存？书架书籍不受影响。`,
                    primaryButton: {
                      value: '取消',
                      action: () => {},
                    },
                    secondaryButton: {
                      value: '清空',
                      fontColor: this.pal().danger,
                      action: () => {
                        this.onClearAll(this.trialBooks);
                      },
                    },
                  });
                } catch (err) {
                  hilog.warn(0x0000, 'YueDu', 'clear trial history dialog failed: %{public}s', `${err}`);
                }
              })
          }
        }
        .width('100%')

        if (this.trialBooks.length === 0) {
          Text('暂无浏览记录（近 30 天最多保留 50 本）')
            .fontSize(13)
            .fontColor(this.pal().secondaryText)
            .padding({ top: 8, bottom: 8 })
        } else {
          List({ space: 8 }) {
            ForEach(this.trialBooks, (item: Book) => {
              ListItem() {
                Row({ space: 8 }) {
                  Column({ space: 3 }) {
                    Text(item.title)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal().primaryText)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(
                      `${item.author.length > 0 ? item.author : '未知'} · ${item.currentLocator !== undefined && item.currentLocator !== null && item.currentLocator.chapterIndex !== undefined && item.currentLocator.chapterIndex !== null ? `第 ${item.currentLocator.chapterIndex + 1} 章 · ` : ''}${Math.round(item.progressRatio * 100)}%${item.lastReadAt > 0 ? ` · ${epochMsToLocalDateKey(item.lastReadAt)}` : ''}`,
                    )
                      .fontSize(11)
                      .fontColor(this.pal().secondaryText)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    this.onDismiss();
                    this.onOpenBook(item);
                  })

                  WeReadTonalPillButton({
                    label: '书架',
                    leadingIcon: 'plus',
                    active: true,
                    isDark: this.isDark,
                    onTap: () => {
                      this.onPromoteBook(item);
                    },
                  })

                  Text('删除')
                    .fontSize(12)
                    .fontColor(this.pal().secondaryText)
                    .padding({ left: 6, right: 4, top: 6, bottom: 6 })
                    .onClick(() => {
                      this.onDeleteBook(item.bookId);
                    })
                }
                .width('100%')
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .backgroundColor(this.pal().canvas)
                .borderRadius(10)
              }
            }, (item: Book) => `${item.bookId}_${item.lastReadAt}`)
          }
          .width('100%')
          .constraintSize({ maxHeight: 340 })
        }

        Button('关闭')
          .width('100%')
          .height(38)
          .fontSize(14)
          .fontColor(this.pal().accent)
          .backgroundColor(this.pal().canvas)
          .onClick(() => {
            this.onDismiss();
          })
      }
      .width('90%')
      .constraintSize({ maxWidth: 440 })
      .padding(18)
      .backgroundColor(this.pal().surface)
      .borderRadius(16)
      .alignItems(HorizontalAlign.Start)
      .transition(centeredDialogTransition(this.reduceMotion))
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct BookActionSheetModal {
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop target: Book;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop syncAndBackupEnabled: boolean = true;
  onDismiss: () => void = () => {};
  onOpenDetails: (book: Book) => void = () => {};
  onTogglePin: (book: Book) => void = () => {};
  onSyncBook: (book: Book) => void = () => {};
  onMoveToGroup: (book: Book) => void = () => {};
  onStartBatchManage: (book: Book) => void = () => {};
  onRemoveFromShelf: (book: Book) => void = () => {};

  private pal(): WeReadPalette {
    return getWeReadPalette(this.appIsDark);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .transition(modalScrimTransition(this.reduceMotion))
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        OmniGlassSheetSurface({ isDark: this.appIsDark }) {
          Column() {
            WeReadSheetDragHandle({ isDark: this.appIsDark })

        Column({ space: 4 }) {
          Text(this.target.title)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().primaryText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.target.author} · ${this.target.format} · 已读 ${Math.round(this.target.progressRatio * 100)}%`)
            .fontSize(12)
            .fontColor(this.pal().secondaryText)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 20, right: 20, top: 8, bottom: 14 })

        Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

        Text('书籍详情与编辑')
          .fontSize(15)
          .fontColor(this.pal().primaryText)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: 14 })
          .onClick(() => {
            this.onDismiss();
            this.onOpenDetails(this.target);
          })

        Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

        Text(this.target.isPinned === true ? '取消置顶' : '置顶本书')
          .fontSize(15)
          .fontColor(this.pal().accent)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: 14 })
          .onClick(() => {
            this.onDismiss();
            this.onTogglePin(this.target);
          })

        if (this.syncAndBackupEnabled) {
          Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

          Text('同步本书进度')
            .fontSize(15)
            .fontColor(this.pal().primaryText)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
            .onClick(() => {
              this.onDismiss();
              this.onSyncBook(this.target);
            })
        }

        Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

        Text('移入分组')
          .fontSize(15)
          .fontColor(this.pal().primaryText)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: 14 })
          .onClick(() => {
            this.onDismiss();
            this.onMoveToGroup(this.target);
          })

        Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

        Text('批量管理')
          .fontSize(15)
          .fontColor(this.pal().primaryText)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: 14 })
          .onClick(() => {
            this.onDismiss();
            this.onStartBatchManage(this.target);
          })

        Divider().strokeWidth(WEREAD_TOKENS.hairlineBorderWidth).color(weReadSubtleBorder(this.pal()))

        Text('移出书架')
          .fontSize(15)
          .fontColor(this.pal().danger)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: 14 })
          .onClick(() => {
            this.onDismiss();
            this.onRemoveFromShelf(this.target);
          })

        Divider().strokeWidth(6).color(this.pal().canvas)

        Text('取消')
          .fontSize(15)
          .fontColor(this.pal().secondaryText)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 14, bottom: this.bottomSafeAreaVp + 14 })
          .onClick(() => {
            this.onDismiss();
          })
          }
          .width('100%')
        }
      }
      .width('100%')
      .transition(bottomSheetTransition(this.reduceMotion))
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct AllNotesModalHost {
  @Prop books: Book[] = [];
  @Prop initialBookId: string = '';
  @Prop showTopBackButton: boolean = true;
  @Prop applyTopSafeArea: boolean = true;
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  onDismiss: () => void = () => {};
  onExportMarkdown: () => void = () => {};
  onExportBookMarkdown: (bookTitle: string, markdown: string) => void = () => {};
  onJumpToNote: (note: HighlightNoteRecord) => void = () => {};
  onShowToast: (message: string) => void = () => {};

  @State private notesList: HighlightNoteRecord[] = [];

  aboutToAppear(): void {
    this.reloadNotes().catch(() => {});
  }

  private async reloadNotes(): Promise<void> {
    if (this.persistenceCoordinator === null) {
      this.notesList = [];
      return;
    }
    try {
      this.notesList = await this.persistenceCoordinator.loadAllActiveHighlights(this.books);
    } catch {
      this.notesList = [];
    }
  }

  build() {
    AllNotesView({
      notes: this.notesList,
      books: this.books,
      initialBookId: this.initialBookId,
      showTopBackButton: this.showTopBackButton,
      applyTopSafeArea: this.applyTopSafeArea,
      onBack: () => {
        this.onDismiss();
      },
      onExportMarkdown: () => {
        this.onExportMarkdown();
      },
      onExportBookMarkdown: (bookTitle: string, markdown: string) => {
        this.onExportBookMarkdown(bookTitle, markdown);
      },
      onCopyText: (_label: string, text: string) => {
        copyTextToPasteboard(text);
        this.onShowToast('已复制到剪贴板');
      },
      onJumpToNote: (note: HighlightNoteRecord) => {
        this.onJumpToNote(note);
      },
      onUpdateNote: (id: string, nextText: string, nextColor: AnnotationColor) => {
        if (this.persistenceCoordinator === null) {
          return;
        }
        this.persistenceCoordinator.updateHighlightNoteAndColor(id, nextText, nextColor).then(async () => {
          await this.reloadNotes();
        }).catch(() => {});
      },
      onDeleteNote: (id: string) => {
        if (this.persistenceCoordinator === null) {
          return;
        }
        this.persistenceCoordinator.deleteHighlight(id).then(async () => {
          await this.reloadNotes();
        }).catch(() => {});
      },
      onDeleteAllNotesForBook: (_bookId: string, noteIds: string[]) => {
        if (this.persistenceCoordinator === null) {
          return;
        }
        const coord = this.persistenceCoordinator;
        const now = Date.now();
        Promise.all(noteIds.map((id: string) => coord.deleteHighlight(id, now))).then(async () => {
          await this.reloadNotes();
          this.onShowToast(`已清空 ${noteIds.length} 条笔记`);
        }).catch(() => {});
      },
    })
  }
}

@Component
export struct TtsVoiceModalHost {
  @Prop selectedVoiceId: string = '';
  @Prop skipConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  @Prop isDark: boolean = false;
  @Prop currentPitch: number = 1.0;
  @Prop backgroundPlaybackEnabled: boolean = true;
  @Prop currentSentencePreview: string = '';
  ttsEngine: TtsPlaybackEngine | null = null;
  arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  onSaveSkipConfig: (cfg: TtsSkipRuleConfig) => void = () => {};
  onDismiss: () => void = () => {};

  @State private voices: TtsVoiceOption[] = [];
  @State private statusFeedback: string = '';

  private openSystemTtsSettings(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      ctx.startAbility({
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'accessibility_settings',
      }).then(() => {
        this.statusFeedback = '已打开系统设置';
      }).catch(() => {
        ctx.startAbility({
          bundleName: 'com.huawei.hmos.settings',
          abilityName: 'com.huawei.hmos.settings.MainAbility',
        }).then(() => {
          this.statusFeedback = '已打开系统设置';
        }).catch(() => {
          this.statusFeedback = '请在系统设置 → 辅助功能中管理语音包';
        });
      });
    } catch {
      this.statusFeedback = '请在系统设置 → 辅助功能中管理语音包';
    }
  }

  build() {
    TtsVoiceAndSkipView({
      voices: this.voices,
      selectedVoiceId: this.selectedVoiceId,
      skipConfig: this.skipConfig,
      isDark: this.isDark,
      currentPitch: this.currentPitch,
      backgroundPlaybackEnabled: this.backgroundPlaybackEnabled,
      currentSentencePreview: this.currentSentencePreview,
      statusFeedback: this.statusFeedback,
      onSelectPitch: (pitch: number) => {
        if (this.ttsEngine !== null) {
          this.ttsEngine.setPitch(pitch);
          this.statusFeedback = `已调整音调为 ${pitch.toFixed(2)}x`;
        }
      },
      onToggleBackgroundPlayback: (enabled: boolean) => {
        if (this.ttsEngine !== null) {
          this.ttsEngine.setBackgroundPlaybackEnabled(enabled);
          this.statusFeedback = enabled ? '已开启后台播放' : '已关闭后台播放（切后台自动暂停）';
        }
      },
      onOpenSystemTtsSettings: () => {
        this.openSystemTtsSettings();
      },
      onSelectVoice: (voiceId: string | null) => {
        if (this.ttsEngine !== null) {
          this.ttsEngine.setVoiceId(voiceId).then(() => {
            if (this.arkDataStore !== null) {
              this.arkDataStore.saveTtsVoiceId(null);
            }
            this.statusFeedback = '已使用系统默认音色';
          }).catch(() => {});
        }
      },
      onPreviewVoice: (voiceId: string | null) => {
        if (this.ttsEngine !== null) {
          this.ttsEngine.previewVoice(voiceId).then((ok: boolean) => {
            this.statusFeedback = ok ? '正在试听系统默认音色' : '试听失败，请检查系统语音包';
          }).catch(() => {
            this.statusFeedback = '试听失败，请检查系统语音包';
          });
        }
      },
      onSaveSkipConfig: (cfg: TtsSkipRuleConfig) => {
        this.onSaveSkipConfig(cfg);
      },
      onDismiss: () => {
        this.onDismiss();
      },
    })
  }
}

@Component
export struct GroupAndBackupModalBridge {
  @Prop @Watch('syncFlagsFromOverlay') activeOverlay: IndexActiveOverlay = 'NONE';
  @Prop bookGroups: BookGroupRecord[] = [];
  @Prop bookshelfFilterState: BookshelfFilterState;
  @Prop selectedBookIds: string[] = [];
  @Prop backupUiState: BackupUiState = {
    preview: { books: 0, groups: 0, annotations: 0, sessions: 0, fonts: 0 },
    busy: false,
    statusMessage: '',
  };
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  onRefreshGroupsAndBackup: () => Promise<void> = async () => {};
  onResetFilterState: (next: BookshelfFilterState) => Promise<void> = async () => {};
  onAssignBooksDone: () => void = () => {};
  onBatchDeleteBooks: (ids: string[]) => Promise<void> = async () => {};
  onExportBackup: () => void = () => {};
  onImportBackup: () => void = () => {};
  onDismiss: () => void = () => {};

  @State @Watch('onLocalFlagChanged') showGroupManager: boolean = false;
  @State @Watch('onLocalFlagChanged') showAssignGroupDialog: boolean = false;
  @State @Watch('onLocalFlagChanged') showBatchDeleteConfirm: boolean = false;
  @State @Watch('onLocalFlagChanged') showBackupDialog: boolean = false;
  private syncingFromProp: boolean = false;

  aboutToAppear(): void {
    this.syncFlagsFromOverlay();
  }

  private syncFlagsFromOverlay(): void {
    this.syncingFromProp = true;
    this.showGroupManager = this.activeOverlay === 'GROUP_MANAGER';
    this.showAssignGroupDialog = this.activeOverlay === 'ASSIGN_GROUP';
    this.showBatchDeleteConfirm = this.activeOverlay === 'BATCH_DELETE';
    this.showBackupDialog = this.activeOverlay === 'BACKUP_DIALOG';
    this.syncingFromProp = false;
  }

  private onLocalFlagChanged(): void {
    if (this.syncingFromProp) {
      return;
    }
    if (!this.showGroupManager && !this.showAssignGroupDialog && !this.showBatchDeleteConfirm && !this.showBackupDialog) {
      this.onDismiss();
    }
  }

  build() {
    BookshelfGroupAndBackupModals({
      bookGroups: this.bookGroups,
      bookshelfFilterState: this.bookshelfFilterState,
      selectedBookIds: this.selectedBookIds,
      backupPreview: this.backupUiState.preview,
      backupBusy: this.backupUiState.busy,
      backupStatusMessage: this.backupUiState.statusMessage,
      showGroupManager: $showGroupManager,
      showAssignGroupDialog: $showAssignGroupDialog,
      showBatchDeleteConfirm: $showBatchDeleteConfirm,
      showBackupDialog: $showBackupDialog,
      persistenceCoordinator: this.persistenceCoordinator,
      arkDataStore: this.arkDataStore,
      onRefreshGroupsAndBackup: async () => {
        await this.onRefreshGroupsAndBackup();
      },
      onResetFilterState: async (reset: BookshelfFilterState) => {
        await this.onResetFilterState(reset);
      },
      onAssignBooksDone: () => {
        this.onAssignBooksDone();
      },
      onBatchDeleteBooks: async (idsToDelete: string[]) => {
        await this.onBatchDeleteBooks(idsToDelete);
      },
      onExportBackup: () => {
        this.onExportBackup();
      },
      onImportBackup: () => {
        this.onImportBackup();
      },
    })
  }
}

@Component
export struct BookOpeningOverlay {
  @Prop stageMessage: string = '';
  @Prop isDark: boolean = false;
  onCancel: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#47000000')
        .onClick(() => {
          // Intercept duplicate taps while opening a book
        })
      Column() {
        OmniLoadingPillCard({
          message: this.stageMessage.length > 0 ? this.stageMessage : '正在打开书籍…',
          isDark: this.isDark,
          cancelLabel: '取消',
          showCancel: true,
          onCancel: () => {
            this.onCancel();
          },
        })
      }
      .constraintSize({ maxWidth: '88%' })
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct BookImportProgressOverlay {
  @Prop progress: BookImportProgress = createIdleBookImportProgress();
  @Prop isDark: boolean = false;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.isDark);
  }

  private clampedPercent(): number {
    return Math.max(0, Math.min(100, Math.round(this.progress.fraction * 100)));
  }

  private counterLabel(): string {
    const pct = this.clampedPercent();
    if (this.progress.totalCount > 1) {
      const idx = Math.max(1, Math.min(this.progress.totalCount, this.progress.currentIndex));
      return `${idx} / ${this.progress.totalCount} · ${pct}%`;
    }
    return `${pct}%`;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#47000000')
        .onClick(() => {
          // Intercept taps while importing books
        })
      Column() {
        OmniGlassSurface({
          glassStyle: resolveReaderGlassStyle(this.surfacePal().paperSurface, this.isDark),
          radiusVp: OMNI_SHAPES.radiusCard,
          shadowRadius: 14,
        }) {
          Column({ space: 10 }) {
            Row() {
              Row({ space: 10 }) {
                OmniLoadingIndicator({
                  dotColor: this.surfacePal().accent,
                  dotSizeVp: 6,
                  spacingVp: 5,
                })
                Text('正在导入书籍')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.surfacePal().inkPrimary)
              }
              Blank()
              Text(this.counterLabel())
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().accent)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.progress.fileName.length > 0) {
              Text(this.progress.fileName)
                .fontSize(13)
                .fontColor(this.surfacePal().inkPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width('100%')
                .height(6)
                .borderRadius(999)
                .backgroundColor(this.surfacePal().inkHairline)
              Row()
                .width(`${Math.max(3, this.clampedPercent())}%`)
                .height(6)
                .borderRadius(999)
                .backgroundColor(this.surfacePal().accent)
                .animation({ duration: 160, curve: Curve.EaseOut })
            }
            .width('100%')
            .height(6)

            Text(this.progress.stage.length > 0 ? this.progress.stage : '正在处理本地文件…')
              .fontSize(12)
              .fontColor(this.surfacePal().inkSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 18, bottom: 18 })
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('82%')
      .constraintSize({ minWidth: 260, maxWidth: 340 })
    }
    .width('100%')
    .height('100%')
  }
}
