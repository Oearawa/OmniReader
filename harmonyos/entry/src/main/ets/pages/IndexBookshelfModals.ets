import {
  AppStatePersistenceCoordinator,
  Book,
  BookGroupRecord,
  BookshelfFilterState,
  HighlightNoteRecord,
  Locator,
  computeReadingStatsSnapshot,
  createDefaultBookshelfFilterState,
  epochMsToLocalDateKey,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import {
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OmniSurfacePalette,
  resolveMotionDurationMs,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import {
  omniGlassCardFillHex,
  resolveOmniGlassSheetOptions,
} from '../common/OmniPrimitives';
import { HarmonyArkDataPersistenceStore } from '../persistence/HarmonyArkDataPersistenceStore';
import { ReadingStatsSheet } from '../stats/ReadingStatsView';
import {
  BackupUiState,
  isLocalBookFileAccessible,
} from './HarmonySyncAndBackupService';
import {
  AllNotesModalHost,
  BookActionSheetModal,
  BookDetailsEditModal,
  GroupAndBackupModalBridge,
  IndexActiveOverlay,
  QuickImportSourceModal,
  ReadingStatsUiData,
  TrialHistoryModal,
} from './IndexModalOverlays';
import {
  NotesStatsSnapshot,
  computeNotesStatsSnapshot,
  createEmptyNotesStatsSnapshot,
} from 'core_model';

@Component
export struct IndexBookshelfModals {
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @Prop @Watch('onActiveOverlayChanged') activeOverlay: IndexActiveOverlay = 'NONE';
  @Prop appIsDark: boolean = false;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop syncAndBackupEnabled: boolean = true;
  @Prop books: Book[] = [];
  @Prop trialBooks: Book[] = [];
  @Prop bookProgressJson: string = '{}';
  @Prop statsData: ReadingStatsUiData = {
    snapshot: computeReadingStatsSnapshot([], epochMsToLocalDateKey(Date.now())),
    sessions: [],
  };
  @Prop @Watch('onActionSheetBookChanged') actionSheetBook: Book | null = null;
  @State private showBookActionSheet: boolean = false;
  @State private sheetNotesStats: NotesStatsSnapshot = createEmptyNotesStatsSnapshot();
  @Prop detailsModalBook: Book | null = null;
  @Prop bookGroups: BookGroupRecord[] = [];
  @Prop bookshelfFilterState: BookshelfFilterState = createDefaultBookshelfFilterState();
  @Prop selectedBookIds: string[] = [];
  @Prop backupUiState: BackupUiState = {
    preview: {
      books: 0,
      groups: 0,
      annotations: 0,
      sessions: 0,
      fonts: 0,
    },
    busy: false,
    statusMessage: '',
  };
  webDavConfig: WebDavConfig | null = null;
  persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  arkDataStore: HarmonyArkDataPersistenceStore | null = null;
  onDismissOverlay: () => void = () => {};
  onDismissActionSheet: () => void = () => {};
  onDismissDetailsModal: () => void = () => {};
  onPickImportSourceFile: () => void = () => {};
  onImportSourceJson: (payload: string) => void = () => {};
  onOpenBook: (book: Book, overrideLocator?: Locator) => void = () => {};
  onExportAllNotes: () => void = () => {};
  onOpenNotesManager: () => void = () => {};
  onOpenNotesForBook: (bookId: string) => void = () => {};
  onOpenDetails: (book: Book) => void = () => {};
  onTogglePin: (book: Book) => void = () => {};
  onSyncBook: (book: Book) => void = () => {};
  onMoveToGroup: (book: Book) => void = () => {};
  onStartBatchManage: (book: Book) => void = () => {};
  onRemoveFromShelf: (book: Book) => void = () => {};
  onSaveEditedBook: (updated: Book) => Promise<void> = async () => {};
  onShowToast: (message: string) => void = () => {};
  onPromoteTrialBook: (book: Book) => void = () => {};
  onDeleteTrialBook: (bookId: string) => void = () => {};
  onClearAllTrialBooks: (targets: Book[]) => void = () => {};
  onRefreshGroupsAndBackup: () => Promise<void> = async () => {};
  onResetFilterState: (reset: BookshelfFilterState) => Promise<void> = async () => {};
  onAssignBooksDone: () => void = () => {};
  onBatchDeleteBooks: (idsToDelete: string[]) => Promise<void> = async () => {};
  onExportBackup: () => void = () => {};
  onImportBackup: () => void = () => {};

  private onActionSheetBookChanged(): void {
    this.showBookActionSheet = this.actionSheetBook !== null;
  }

  private surfPal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  @Builder
  private BookActionSheetBuilder() {
    if (this.actionSheetBook !== null) {
      Column({ space: 14 }) {
        Column({ space: 4 }) {
          Text(this.actionSheetBook.title)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.surfPal().inkPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.actionSheetBook.author} · ${this.actionSheetBook.format} · 已读 ${Math.round(this.actionSheetBook.progressRatio * 100)}%`)
            .fontSize(12)
            .fontColor(this.surfPal().inkSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Column() {
          Text('书籍详情与编辑')
            .fontSize(15)
            .fontColor(this.surfPal().inkPrimary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
            .onClick(() => {
              const target = this.actionSheetBook;
              this.showBookActionSheet = false;
              this.onDismissActionSheet();
              if (target !== null) {
                this.onOpenDetails(target);
              }
            })

          Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfPal().inkHairline)

          Text(this.actionSheetBook.isPinned === true ? '取消置顶' : '置顶本书')
            .fontSize(15)
            .fontColor(this.surfPal().accent)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
            .onClick(() => {
              const target = this.actionSheetBook;
              this.showBookActionSheet = false;
              this.onDismissActionSheet();
              if (target !== null) {
                this.onTogglePin(target);
              }
            })

          if (this.syncAndBackupEnabled) {
            Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfPal().inkHairline)
            Text('同步本书进度')
              .fontSize(15)
              .fontColor(this.surfPal().accent)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 14, bottom: 14 })
              .onClick(() => {
                const target = this.actionSheetBook;
                this.showBookActionSheet = false;
                this.onDismissActionSheet();
                if (target !== null) {
                  this.onSyncBook(target);
                }
              })
          }

          Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfPal().inkHairline)

          Text('移入分组')
            .fontSize(15)
            .fontColor(this.surfPal().inkPrimary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
            .onClick(() => {
              const target = this.actionSheetBook;
              this.showBookActionSheet = false;
              this.onDismissActionSheet();
              if (target !== null) {
                this.onMoveToGroup(target);
              }
            })

          Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfPal().inkHairline)

          Text('批量管理')
            .fontSize(15)
            .fontColor(this.surfPal().inkPrimary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
            .onClick(() => {
              const target = this.actionSheetBook;
              this.showBookActionSheet = false;
              this.onDismissActionSheet();
              if (target !== null) {
                this.onStartBatchManage(target);
              }
            })

          Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfPal().inkHairline)

          Text('移出书架')
            .fontSize(15)
            .fontColor(this.surfPal().danger)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
            .onClick(() => {
              const target = this.actionSheetBook;
              this.showBookActionSheet = false;
              this.onDismissActionSheet();
              if (target !== null) {
                this.onRemoveFromShelf(target);
              }
            })
        }
        .width('100%')
        .backgroundColor(omniGlassCardFillHex(this.appIsDark))
        .borderRadius(14)
        .border({ width: OMNI_SHAPES.hairlineWidth, color: this.surfPal().inkHairline })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 28 })
      .backgroundColor(Color.Transparent)
    }
  }

  private onActiveOverlayChanged(): void {
    if (this.activeOverlay === 'READING_STATS' && this.persistenceCoordinator !== null) {
      this.persistenceCoordinator.loadAllActiveHighlights(this.books).then((loaded: HighlightNoteRecord[]) => {
        this.sheetNotesStats = computeNotesStatsSnapshot(loaded, this.books, epochMsToLocalDateKey(Date.now()));
      }).catch(() => {});
    }
  }

  private scrimFadeTransition(): TransitionEffect {
    if (this.reduceMotion) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private fullScreenPushTransition(): TransitionEffect {
    const enterMs: number = resolveMotionDurationMs(OMNI_MOTION.pagePushEnterMs, this.reduceMotion);
    const exitMs: number = resolveMotionDurationMs(OMNI_MOTION.pagePushExitMs, this.reduceMotion);
    if (enterMs === 0 && exitMs === 0) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: '100%' }))
        .animation({ duration: enterMs, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: '100%' }))
        .animation({ duration: exitMs, curve: Curve.FastOutSlowIn }),
    );
  }

  build() {
    Stack() {
      if (this.activeOverlay === 'QUICK_IMPORT_SOURCE') {
        Column() {
          QuickImportSourceModal({
            isDark: this.appIsDark,
            onDismiss: () => {
              this.onDismissOverlay();
            },
            onPickFromFile: () => {
              this.onPickImportSourceFile();
            },
            onImportJson: (payload: string) => {
              this.onImportSourceJson(payload);
            },
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (this.activeOverlay === 'READING_STATS') {
        Column() {
          ReadingStatsSheet({
          snapshot: this.statsData.snapshot,
          sessions: this.statsData.sessions,
          notesStats: this.sheetNotesStats,
          bookProgressJson: this.bookProgressJson,
          onOpenBook: (targetBookId: string) => {
            for (let i = 0; i < this.books.length; i++) {
              if (this.books[i].bookId === targetBookId) {
                this.onDismissOverlay();
                this.onOpenBook(this.books[i]);
                break;
              }
            }
          },
          onOpenNotesManager: () => {
            this.onOpenNotesManager();
          },
          onOpenNotesForBook: (bookId: string) => {
            this.onOpenNotesForBook(bookId);
          },
          onDismiss: () => {
            this.onDismissOverlay();
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      Column()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.showBookActionSheet,
          this.BookActionSheetBuilder(),
          resolveOmniGlassSheetOptions(this.appIsDark, () => {
            if (this.actionSheetBook !== null) {
              this.onDismissActionSheet();
            }
          }),
        )

      if (this.detailsModalBook !== null && this.persistenceCoordinator !== null) {
        Column() {
          BookDetailsEditModal({
          target: this.detailsModalBook,
          isDark: this.appIsDark,
          persistenceCoordinator: this.persistenceCoordinator,
          onDismiss: () => {
            this.onDismissDetailsModal();
          },
          onSaveEdited: async (updated: Book) => {
            await this.onSaveEditedBook(updated);
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (this.activeOverlay === 'ALL_NOTES' && this.persistenceCoordinator !== null) {
        Column() {
          AllNotesModalHost({
          books: this.books,
          persistenceCoordinator: this.persistenceCoordinator,
          onDismiss: () => {
            this.onDismissOverlay();
          },
          onExportMarkdown: () => {
            this.onExportAllNotes();
          },
          onExportBookMarkdown: (_title: string, md: string) => {
            // Route through the same markdown export preview/file flow when opened as overlay.
            this.onShowToast('请点击「复制」或「导出全部」保存 Markdown');
          },
          onShowToast: (msg: string) => {
            this.onShowToast(msg);
          },
          onJumpToNote: (note: HighlightNoteRecord) => {
            let targetBook: Book | null = null;
            for (let i = 0; i < this.books.length; i++) {
              if (this.books[i].bookId === note.bookId) {
                targetBook = this.books[i];
                break;
              }
            }
            if (targetBook === null) {
              this.onShowToast('该书籍已从书架移除，无法打开原文');
              return;
            }
            const localPath = targetBook.localPath ?? '';
            if (targetBook.sourceType === 'LOCAL' && localPath.length > 0 && !isLocalBookFileAccessible(localPath)) {
              this.onShowToast(`本地文件不存在，无法打开《${targetBook.title}》`);
              return;
            }
            this.onDismissOverlay();
            const jumpLocator: Locator = {
              format: targetBook.format,
              chapterIndex: note.chapterIndex,
              chapterTitle: note.chapterTitle,
              charOffset: note.startCharOffset,
              progressRatio: targetBook.progressRatio,
              epubCfi: note.cfiRange ?? null,
              anchorText: note.quoteText.substring(0, Math.min(32, note.quoteText.length)),
            };
            this.onOpenBook(targetBook, jumpLocator);
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.fullScreenPushTransition())
      }

      if (this.activeOverlay === 'TRIAL_HISTORY') {
        Column() {
          TrialHistoryModal({
          trialBooks: this.trialBooks,
          isDark: this.appIsDark,
          onDismiss: () => {
            this.onDismissOverlay();
          },
          onOpenBook: (book: Book) => {
            this.onOpenBook(book);
          },
          onPromoteBook: (book: Book) => {
            this.onPromoteTrialBook(book);
          },
          onDeleteBook: (bookId: string) => {
            this.onDeleteTrialBook(bookId);
          },
          onClearAll: (targets: Book[]) => {
            this.onClearAllTrialBooks(targets);
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }

      if (
        (this.activeOverlay === 'GROUP_MANAGER' ||
          this.activeOverlay === 'ASSIGN_GROUP' ||
          this.activeOverlay === 'BATCH_DELETE' ||
          this.activeOverlay === 'BACKUP_DIALOG') &&
        this.persistenceCoordinator !== null
      ) {
        Column() {
          GroupAndBackupModalBridge({
          activeOverlay: this.activeOverlay,
          bookGroups: this.bookGroups,
          bookshelfFilterState: this.bookshelfFilterState,
          selectedBookIds: this.selectedBookIds,
          backupUiState: this.backupUiState,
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
          onDismiss: () => {
            this.onDismissOverlay();
          },
        })
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimFadeTransition())
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
