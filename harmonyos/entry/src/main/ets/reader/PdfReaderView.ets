import { KeyCode } from '@kit.InputKit';
import { PdfView, pdfService, pdfViewManager } from '@kit.PDFKit';
import { AnnotationColor, AppStatePersistenceCoordinator, Book, HighlightNoteRecord, HighlightStyle, Locator, ReaderSettings, SyncRecord, createDefaultReaderSettings, formatConflictTimestamp, normalizeHighlightStyle, normalizeHighlightTags, sanitizeReaderSettings } from 'core_model';
import { HarmonyVolumeKeyController } from './HarmonyVolumeKeyController';
import { WeReadAnnotationNoteDialog } from './HudTocAndNotesSheet';
import { deleteReaderHighlight, saveReaderHighlight, updateReaderHighlight } from './ReaderAnnotationActions';
import { SyncConflictComparisonCard } from './SyncConflictComparisonCard';
import {
  DebouncedSyncUploader,
  StandardWebDavClient,
  SyncCoordinator,
  SyncOutcome,
  WebDavConfig,
} from 'core_sync';
import {
  PdfDocumentMeta,
  PdfPageLayoutMode,
  PdfPlatformAdapter,
  PdfReaderEngine,
  PdfSearchMatch,
} from 'engine_reader';
import { BREAKPOINT_STORAGE_KEY, BreakpointType } from '../common/BreakpointSystem';
import {
  WEREAD_DARK_PALETTE,
  WEREAD_LIGHT_PALETTE,
  WeReadPalette,
} from '../common/WeReadTheme';
import { PdfDisplayFilter, PdfHudPanel, PdfReaderHudOverlay } from './PdfReaderHudOverlay';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  TOP_SAFE_AREA_VP_KEY,
  applySystemBarTheme,
  applyWindowBrightness,
  restoreAppSystemBarTheme,
} from '../common/WindowSystemBarHelper';
import { ReaderShortcutDispatcher } from '../workspace/ReaderShortcutDispatcher';

/**
 * HarmonyOS `@kit.PDFKit` adapter bridging `PdfReaderEngine` to `pdfViewManager.PdfController`.
 */
class HarmonyPdfKitAdapter implements PdfPlatformAdapter {
  private readonly controller: pdfViewManager.PdfController;
  private isLoaded: boolean = false;

  constructor(controller: pdfViewManager.PdfController) {
    this.controller = controller;
  }

  async openDocument(localPath: string, initialPageIndex: number): Promise<PdfDocumentMeta> {
    if (this.isLoaded) {
      this.controller.releaseDocument();
      this.isLoaded = false;
    }
    const result: pdfService.ParseResult = await this.controller.loadDocument(
      localPath,
      '',
      initialPageIndex
    );
    if (result !== pdfService.ParseResult.PARSE_SUCCESS) {
      throw new Error(`PDFKit loadDocument failed: ${result}`);
    }
    this.isLoaded = true;
    const count = Math.max(1, this.controller.getPageCount());
    return { totalPages: count };
  }

  goToPage(pageIndex: number, scrollYRatio: number): void {
    if (!this.isLoaded) {
      return;
    }
    this.controller.goToPage(pageIndex);
    if (scrollYRatio > 0) {
      this.controller.setViewOffset(0, scrollYRatio, true);
    }
  }

  setPageLayout(layoutMode: PdfPageLayoutMode): void {
    if (!this.isLoaded) {
      return;
    }
    const target =
      layoutMode === 'DOUBLE'
        ? pdfService.PageLayout.LAYOUT_DOUBLE
        : pdfService.PageLayout.LAYOUT_SINGLE;
    this.controller.setPageLayout(target);
  }

  setZoom(zoomScale: number): void {
    if (!this.isLoaded) {
      return;
    }
    this.controller.setPageZoom(zoomScale);
  }

  async searchText(query: string): Promise<PdfSearchMatch[]> {
    if (!this.isLoaded) {
      return [];
    }
    return new Promise<PdfSearchMatch[]>((resolve) => {
      this.controller.searchKey(query, (matchCount: number) => {
        const matches: PdfSearchMatch[] = [];
        for (let i = 0; i < matchCount; i++) {
          matches.push({
            pageIndex: -1,
            matchIndex: i,
            snippet: query,
          });
        }
        resolve(matches);
      });
    });
  }

  clearSearch(): void {
    if (!this.isLoaded) {
      return;
    }
    this.controller.clearSearch();
  }

  closeDocument(): void {
    if (this.isLoaded) {
      this.controller.releaseDocument();
      this.isLoaded = false;
    }
  }
}

@Component
export struct PdfReaderView {
  @Prop book: Book;
  @Prop webDavConfig: WebDavConfig | null = null;
  @Prop persistenceCoordinator: AppStatePersistenceCoordinator | null = null;
  @Prop initialReaderSettings: ReaderSettings = createDefaultReaderSettings();
  @StorageProp(BREAKPOINT_STORAGE_KEY) @Watch('onBreakpointChanged') currentBreakpoint: BreakpointType = 'sm';
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  onBack: () => void = () => {};
  onLocatorUpdated: (locator: Locator) => void = () => {};
  onReaderSettingsChanged: (updated: ReaderSettings) => void = () => {};
  onRegisterOverlayDismiss: (dismissFn: (() => boolean) | null) => void = () => {};

  private pdfController: pdfViewManager.PdfController | null = null;
  private readonly shortcutDispatcher: ReaderShortcutDispatcher = new ReaderShortcutDispatcher();
  private readonly volumeKeyController: HarmonyVolumeKeyController = new HarmonyVolumeKeyController();
  private pdfAdapter: HarmonyPdfKitAdapter | null = null;
  private readonly engine: PdfReaderEngine = new PdfReaderEngine();
  private syncCoordinator: SyncCoordinator | null = null;
  private uploader: DebouncedSyncUploader | null = null;
  private pdfContainerWidthVp: number = 0;
  private pdfContainerHeightVp: number = 0;
  @State private pdfKitAvailable: boolean = false;

  @State totalPages: number = 1;
  @State currentPageIndex: number = 0;
  @State scrollYRatio: number = 0;
  @State layoutMode: PdfPageLayoutMode = 'SINGLE';
  @State manualLayoutOverride: boolean = false;
  @State zoomScale: number = 1.0;
  @State @Watch('syncVolumeKeyBinding') volumeKeyTurn: boolean = false;
  @State @Watch('syncVolumeKeyBinding') volumeKeyInvert: boolean = false;
  @State @Watch('syncVolumeKeyBinding') hudVisible: boolean = false;
  @State @Watch('syncVolumeKeyBinding') activePanel: PdfHudPanel = 'NONE';
  @State displayFilter: PdfDisplayFilter = 'normal';
  @State windowBrightness: number = 0.55;
  @State isFitWidthActive: boolean = true;
  @State scrubPageNumber: number = 1;
  @State isScrubbingPage: boolean = false;
  @State @Watch('syncVolumeKeyBinding') showSearchBar: boolean = false;
  @State searchInput: string = '';
  @State searchMatchCount: number = 0;
  @State currentMatchDisplayIndex: number = 0;
  @State conflictDeviceName: string = '';
  @State conflictTargetPage: number = 1;
  @State conflictUpdatedAt: number = 0;
  @State @Watch('syncVolumeKeyBinding') conflictLocator: Locator | null = null;
  @State pdfNotes: HighlightNoteRecord[] = [];
  @State @Watch('syncVolumeKeyBinding') creatingPdfNote: boolean = false;
  @State @Watch('syncVolumeKeyBinding') editingPdfNote: HighlightNoteRecord | null = null;

  private initialSyncDone: boolean = false;
  private hasUserNavigated: boolean = false;
  private settledInitialPage: number = 0;
  private settledInitialScrollY: number = 0;

  private pal(): WeReadPalette {
    return this.displayFilter === 'night' ? WEREAD_DARK_PALETTE : WEREAD_LIGHT_PALETTE;
  }

  private resolveCanvasBgHex(): string {
    if (this.displayFilter === 'night') {
      return '#141518';
    }
    if (this.displayFilter === 'eye_care') {
      return '#F5EFE4';
    }
    return '#F3F4F6';
  }

  private resolveFilterOverlayHex(): string {
    if (this.displayFilter === 'night') {
      return '#96101216';
    }
    if (this.displayFilter === 'eye_care') {
      return '#28E8D5A7';
    }
    return '#00000000';
  }

  private async loadPdfNotes(): Promise<void> {
    if (this.persistenceCoordinator === null) { return; }
    this.pdfNotes = await this.persistenceCoordinator.loadHighlights(this.book.bookId);
  }

  private currentPagePdfNotesCount(): number {
    let count = 0;
    for (let i = 0; i < this.pdfNotes.length; i++) {
      if (!this.pdfNotes[i].deleted && this.pdfNotes[i].chapterIndex === this.currentPageIndex) {
        count++;
      }
    }
    return count;
  }

  aboutToAppear(): void {
    applySystemBarTheme(this.displayFilter === 'night');
    void this.loadPdfNotes();
    this.onRegisterOverlayDismiss((): boolean => {
      if (this.editingPdfNote !== null) {
        this.editingPdfNote = null;
        return true;
      }
      if (this.creatingPdfNote) {
        this.creatingPdfNote = false;
        return true;
      }
      if (this.showSearchBar) {
        this.showSearchBar = false;
        this.searchInput = '';
        this.engine.clearSearch();
        this.syncUiFromEngine();
        return true;
      }
      if (this.activePanel !== 'NONE') {
        this.activePanel = 'NONE';
        return true;
      }
      if (this.hudVisible) {
        this.hudVisible = false;
        return true;
      }
      return false;
    });
    try {
      const ctrl = new pdfViewManager.PdfController();
      this.pdfController = ctrl;
      this.pdfAdapter = new HarmonyPdfKitAdapter(ctrl);
      this.engine.attachAdapter(this.pdfAdapter);
      this.pdfKitAvailable = true;
    } catch {
      this.pdfController = null;
      this.pdfAdapter = null;
      this.pdfKitAvailable = false;
    }

    this.layoutMode = this.currentBreakpoint === 'lg' ? 'DOUBLE' : 'SINGLE';
    this.engine.setLayoutMode(this.layoutMode);

    if (this.webDavConfig !== null) {
      this.syncCoordinator = new SyncCoordinator(new StandardWebDavClient(this.webDavConfig));
      this.uploader = new DebouncedSyncUploader(this.syncCoordinator, 1500);
    } else {
      this.initialSyncDone = true;
    }

    if (this.pdfController !== null) {
      this.pdfController.registerPageCountChangedListener((count: number) => {
        this.engine.onPlatformPositionChanged(this.currentPageIndex, this.scrollYRatio, count);
        this.syncUiFromEngine(false);
      });
      this.pdfController.registerPageChangedListener((pageIdx: number) => {
        this.engine.onPlatformPositionChanged(pageIdx, this.scrollYRatio);
        if (this.initialSyncDone && pageIdx !== this.settledInitialPage) {
          this.hasUserNavigated = true;
        }
        this.syncUiFromEngine(this.hasUserNavigated);
        if (this.hasUserNavigated) {
          this.scheduleProgressUpload();
        }
      });
      this.pdfController.registerScrollListener((param: pdfViewManager.ScrollParam) => {
        this.engine.onPlatformPositionChanged(this.currentPageIndex, param.offsetY);
        if (this.initialSyncDone && Math.abs(param.offsetY - this.settledInitialScrollY) > 1e-3) {
          this.hasUserNavigated = true;
        }
        this.syncUiFromEngine(this.hasUserNavigated);
        if (this.hasUserNavigated) {
          this.scheduleProgressUpload();
        }
      });
      this.pdfController.registerScaleChangedListener((scale: number) => {
        this.zoomScale = scale;
      });
    }

    this.volumeKeyTurn = this.initialReaderSettings.volumeKeyTurn ?? false;
    this.volumeKeyInvert = this.initialReaderSettings.volumeKeyInvert ?? false;
    this.syncVolumeKeyBinding();
    this.openCurrentBook();
  }

  private syncVolumeKeyBinding(): void {
    const hasBlockingOverlay = this.hudVisible ||
      this.activePanel !== 'NONE' ||
      this.showSearchBar ||
      this.conflictLocator !== null ||
      this.creatingPdfNote ||
      this.editingPdfNote !== null;
    this.volumeKeyController.syncState(
      this.volumeKeyTurn,
      this.volumeKeyInvert,
      false,
      hasBlockingOverlay,
      (forward: boolean) => {
        const moved = forward ? this.engine.nextPage() : this.engine.previousPage();
        if (moved) {
          this.hasUserNavigated = true;
          this.syncUiFromEngine(true);
          this.scheduleProgressUpload();
        }
      },
    );
  }

  private persistVolumeKeySettings(nextTurn: boolean, nextInvert: boolean): void {
    const s = this.initialReaderSettings;
    this.onReaderSettingsChanged(sanitizeReaderSettings({
      schemaVersion: s.schemaVersion,
      theme: s.theme,
      fontSizeSp: s.fontSizeSp,
      lineHeightMultiplier: s.lineHeightMultiplier,
      letterSpacingEm: s.letterSpacingEm,
      paragraphSpacingDp: s.paragraphSpacingDp,
      horizontalMarginDp: s.horizontalMarginDp,
      paragraphSpacingEm: s.paragraphSpacingEm,
      firstLineIndent: s.firstLineIndent,
      fontFamily: s.fontFamily,
      typographyMode: s.typographyMode,
      darkMode: s.darkMode,
      keepScreenOn: s.keepScreenOn,
      volumeKeyTurn: nextTurn,
      volumeKeyInvert: nextInvert,
      leftTapNextPage: s.leftTapNextPage,
      preloadChapterCount: s.preloadChapterCount,
      pageTurnMode: s.pageTurnMode,
      dualColumnMode: s.dualColumnMode,
      ttsSpeechRate: s.ttsSpeechRate,
      chineseConversionMode: s.chineseConversionMode,
      tapZonePreset: s.tapZonePreset,
      nineGridTapActions: s.nineGridTapActions,
      autoTurnIntervalSec: s.autoTurnIntervalSec,
      featureModules: s.featureModules,
      updatedAt: Date.now(),
    }));
  }

  aboutToDisappear(): void {
    this.volumeKeyController.release();
    this.onRegisterOverlayDismiss(null);
    restoreAppSystemBarTheme();
    applyWindowBrightness(-1);
    if (this.hasUserNavigated) {
      const lastLoc = this.engine.getCurrentLocator();
      if (lastLoc !== null) {
        this.onLocatorUpdated(lastLoc);
      }
      const finalRec = this.buildCurrentSyncRecord();
      if (finalRec !== null && this.conflictLocator === null && this.uploader !== null) {
        this.uploader.flushNow(finalRec);
      }
    }
    if (this.uploader !== null) {
      this.uploader.close();
      this.uploader = null;
    }
    this.engine.close();
  }

  private onBreakpointChanged(): void {
    if (!this.manualLayoutOverride) {
      const targetMode: PdfPageLayoutMode = this.currentBreakpoint === 'lg' ? 'DOUBLE' : 'SINGLE';
      this.engine.setLayoutMode(targetMode);
      this.syncUiFromEngine(false);
    }
  }

  private buildCurrentSyncRecord(updatedAtOverride: number = -1): SyncRecord | null {
    if (this.webDavConfig === null) {
      return null;
    }
    const loc = this.engine.getCurrentLocator();
    if (loc === null) {
      return null;
    }
    return {
      schemaVersion: 1,
      bookId: this.book.bookId,
      bookTitle: this.book.title,
      bookAuthor: this.book.author,
      format: 'PDF',
      deviceId: this.webDavConfig.deviceId,
      deviceName: this.webDavConfig.deviceName,
      platform: 'HARMONYOS',
      updatedAt: updatedAtOverride >= 0 ? updatedAtOverride : Date.now(),
      locator: loc,
    };
  }

  private buildInitialSyncRecord(): SyncRecord | null {
    const hasLocalProgress = this.book.currentLocator !== undefined && this.book.currentLocator !== null &&
      (this.book.progressRatio > 0 || this.book.lastReadAt > this.book.addedAt);
    return hasLocalProgress ? this.buildCurrentSyncRecord(this.book.lastReadAt) : null;
  }

  private scheduleProgressUpload(): void {
    if (!this.initialSyncDone || !this.hasUserNavigated || this.conflictLocator !== null || this.uploader === null) {
      return;
    }
    const rec = this.buildCurrentSyncRecord();
    if (rec !== null) {
      this.uploader.scheduleUpload(rec);
    }
  }

  private syncUiFromEngine(persistProgress: boolean = false): void {
    const s = this.engine.getState();
    this.totalPages = s.totalPages;
    this.currentPageIndex = s.currentPageIndex;
    this.scrollYRatio = s.scrollYRatio;
    this.layoutMode = s.layoutMode;
    this.zoomScale = s.zoomScale;
    this.searchMatchCount = s.searchMatches.length;
    this.currentMatchDisplayIndex = s.currentSearchMatchIndex;
    if (!this.isScrubbingPage) {
      this.scrubPageNumber = s.currentPageIndex + 1;
    }
    if (persistProgress) {
      const loc = this.engine.getCurrentLocator();
      if (loc !== null) {
        this.onLocatorUpdated(loc);
      }
    }
  }

  private async openCurrentBook(): Promise<void> {
    await this.engine.open(this.book, this.book.currentLocator ?? null);
    this.settledInitialPage = this.engine.getState().currentPageIndex;
    this.settledInitialScrollY = this.engine.getState().scrollYRatio;
    this.syncUiFromEngine(false);

    if (this.syncCoordinator !== null) {
      const localRec = this.buildInitialSyncRecord();
      const outcome: SyncOutcome = await this.syncCoordinator.syncBook(localRec, this.book.bookId);
      if (outcome.type === 'PROMPT_REMOTE_JUMP' && outcome.locator !== undefined && outcome.locator !== null) {
        this.conflictDeviceName = outcome.deviceName ?? '其他设备';
        this.conflictUpdatedAt = outcome.remoteRecord?.updatedAt ?? Date.now();
        this.conflictTargetPage = (outcome.locator.pageIndex ?? 0) + 1;
        this.conflictLocator = outcome.locator;
      } else if (
        outcome.type === 'APPLIED_REMOTE_SILENT' &&
        outcome.locator !== undefined &&
        outcome.locator !== null
      ) {
        this.settledInitialPage = outcome.locator.pageIndex ?? 0;
        this.settledInitialScrollY = outcome.locator.scrollYRatio ?? 0;
        await this.engine.goTo(outcome.locator);
        this.syncUiFromEngine(true);
      }
    }
    this.initialSyncDone = true;
  }

  private async acceptRemoteJump(): Promise<void> {
    const target = this.conflictLocator;
    this.conflictLocator = null;
    if (target !== null) {
      this.settledInitialPage = target.pageIndex ?? 0;
      this.settledInitialScrollY = target.scrollYRatio ?? 0;
      this.hasUserNavigated = false;
      await this.engine.goTo(target);
      this.syncUiFromEngine(true);
    }
  }

  private handleKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    let ctrlPressed = false;
    try {
      if (event.getModifierKeyState !== undefined) {
        ctrlPressed = event.getModifierKeyState(['Ctrl']);
      }
    } catch {
      ctrlPressed = false;
    }
    // Hardware volume keys are exclusively handled by HarmonyVolumeKeyController
    const action = this.shortcutDispatcher.resolve(
      event.keyCode,
      ctrlPressed,
      false,
    );
    if (action === 'NEXT_PAGE') {
      if (this.engine.nextPage()) {
        this.syncUiFromEngine(true);
        this.scheduleProgressUpload();
      }
    } else if (action === 'PREV_PAGE') {
      if (this.engine.previousPage()) {
        this.syncUiFromEngine(true);
        this.scheduleProgressUpload();
      }
    } else if (action === 'ZOOM_OR_FONT_INCREASE' || event.keyCode === KeyCode.KEYCODE_PLUS || event.keyCode === KeyCode.KEYCODE_EQUALS) {
      this.isFitWidthActive = false;
      this.engine.zoomIn();
      this.syncUiFromEngine();
    } else if (action === 'ZOOM_OR_FONT_DECREASE' || event.keyCode === KeyCode.KEYCODE_MINUS) {
      this.isFitWidthActive = false;
      this.engine.zoomOut();
      this.syncUiFromEngine();
    } else if (action === 'ZOOM_OR_FONT_RESET' || event.keyCode === KeyCode.KEYCODE_0) {
      this.isFitWidthActive = true;
      this.engine.resetZoom();
      this.syncUiFromEngine();
    } else if (action === 'ESCAPE') {
      if (this.showSearchBar) {
        this.showSearchBar = false;
        this.searchInput = '';
        this.engine.clearSearch();
        this.syncUiFromEngine();
      } else if (this.activePanel !== 'NONE') {
        this.activePanel = 'NONE';
      } else if (this.hudVisible) {
        this.hudVisible = false;
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Fullscreen PDF surface (never squeezed when toggling HUD/panels)
      Stack({ alignContent: Alignment.Center }) {
        if (this.pdfKitAvailable && this.pdfController !== null && this.book.localPath && this.book.localPath.length > 0) {
          PdfView({
            controller: this.pdfController,
            pageLayout:
              this.layoutMode === 'DOUBLE'
                ? pdfService.PageLayout.LAYOUT_DOUBLE
                : pdfService.PageLayout.LAYOUT_SINGLE,
            isContinuous: true,
            showScroll: true,
            pageFit: pdfService.PageFit.FIT_WIDTH,
          })
            .width('100%')
            .height('100%')
        } else {
          Column({ space: 10 }) {
            Text(this.book.title)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal().primaryText)
            Text(`当前页：第 ${this.currentPageIndex + 1} / ${this.totalPages} 页 · ${Math.round(this.scrollYRatio * 100)}%`)
              .fontSize(14)
              .fontColor(this.pal().primaryText)
            Text(`版面：${this.layoutMode === 'DOUBLE' ? '双页' : '单页'} · 缩放 ${Math.round(this.zoomScale * 100)}%`)
              .fontSize(13)
              .fontColor(this.pal().secondaryText)
            Text('请从书架导入本地 PDF 文件')
              .fontSize(12)
              .fontColor(this.pal().secondaryText)
          }
          .padding(24)
        }
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.topSafeAreaVp > 0 ? this.topSafeAreaVp : 0,
        bottom: this.bottomSafeAreaVp > 0 ? this.bottomSafeAreaVp : 0,
      })
      .backgroundColor(this.resolveCanvasBgHex())
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = Number(newArea.width);
        const h = Number(newArea.height);
        if (!Number.isNaN(w) && w > 0) {
          this.pdfContainerWidthVp = w;
        }
        if (!Number.isNaN(h) && h > 0) {
          this.pdfContainerHeightVp = h;
        }
      })
      .parallelGesture(
        TapGesture({ count: 1 }).onAction((event: GestureEvent) => {
          if (this.showSearchBar) {
            return;
          }
          const w = Math.max(1, this.pdfContainerWidthVp);
          const h = Math.max(1, this.pdfContainerHeightVp);
          if (event.fingerList !== undefined && event.fingerList.length > 0) {
            const tapX = event.fingerList[0].localX;
            const tapY = event.fingerList[0].localY;
            const xRatio = tapX / w;
            const yRatio = tapY / h;
            if (xRatio < 0.22 || xRatio > 0.78 || yRatio < 0.16 || yRatio > 0.84) {
              return;
            }
          }
          if (this.activePanel !== 'NONE') {
            this.activePanel = 'NONE';
          } else {
            this.hudVisible = !this.hudVisible;
          }
        })
      )

      // Eye-care / Night passive display filter veil
      if (this.displayFilter !== 'normal') {
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor(this.resolveFilterOverlayHex())
          .hitTestBehavior(HitTestMode.None)
      }

      // Non-intrusive top sync conflict comparison card (Local vs Remote)
      if (this.conflictLocator !== null && !this.hudVisible) {
        Column() {
          SyncConflictComparisonCard({
            summary: {
              local: {
                deviceName: this.webDavConfig?.deviceName ?? '本机',
                chapterLabel: `第 ${this.currentPageIndex + 1} 页`,
                progressPercent: this.totalPages > 1
                  ? Math.max(0, Math.min(100, Math.round((this.currentPageIndex / (this.totalPages - 1)) * 100)))
                  : 0,
                updatedAtMs: this.book.lastReadAt ?? Date.now(),
                formattedTime: formatConflictTimestamp(this.book.lastReadAt ?? Date.now()),
              },
              remote: {
                deviceName: this.conflictDeviceName.length > 0 ? this.conflictDeviceName : '其他设备',
                chapterLabel: `第 ${this.conflictTargetPage} 页`,
                progressPercent: Math.max(0, Math.min(100, Math.round((this.conflictLocator.progressRatio ?? 0) * 100))),
                updatedAtMs: this.conflictUpdatedAt,
                formattedTime: formatConflictTimestamp(this.conflictUpdatedAt),
              },
            },
            onAcceptRemote: () => {
              this.acceptRemoteJump();
            },
            onKeepLocal: () => {
              this.conflictLocator = null;
            },
          })
            .width('92%')
            .margin({ top: this.topSafeAreaVp + 12 })

          Blank().hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }

      // Pure-overlay WeRead minimalist Top & Bottom HUD
      if (this.hudVisible || this.activePanel !== 'NONE' || this.showSearchBar) {
        PdfReaderHudOverlay({
          bookTitle: this.book.title,
          currentPageIndex: this.currentPageIndex,
          totalPages: this.totalPages,
          zoomScale: this.zoomScale,
          layoutMode: this.layoutMode,
          isFitWidthActive: this.isFitWidthActive,
          activePanel: this.activePanel,
          displayFilter: this.displayFilter,
          windowBrightness: this.windowBrightness,
          scrubPageNumber: this.scrubPageNumber,
          isScrubbingPage: this.isScrubbingPage,
          showSearchBar: this.showSearchBar,
          searchInput: this.searchInput,
          searchMatchCount: this.searchMatchCount,
          currentMatchDisplayIndex: this.currentMatchDisplayIndex,
          topSafeAreaVp: this.topSafeAreaVp,
          bottomSafeAreaVp: this.bottomSafeAreaVp,
          onBack: () => {
            this.onBack();
          },
          onToggleSearchBar: () => {
            this.showSearchBar = !this.showSearchBar;
            if (!this.showSearchBar) {
              this.searchInput = '';
              this.engine.clearSearch();
              this.syncUiFromEngine();
            }
          },
          onSearchInputChange: (val: string) => {
            this.searchInput = val;
          },
          onSearchSubmit: async () => {
            await this.engine.search(this.searchInput);
            this.syncUiFromEngine();
          },
          onPreviousSearchMatch: () => {
            this.engine.previousSearchMatch();
            if (this.pdfController !== null) {
              this.pdfController.setSearchIndex(this.engine.getState().currentSearchMatchIndex);
            }
            this.syncUiFromEngine();
          },
          onNextSearchMatch: () => {
            this.engine.nextSearchMatch();
            if (this.pdfController !== null) {
              this.pdfController.setSearchIndex(this.engine.getState().currentSearchMatchIndex);
            }
            this.syncUiFromEngine();
          },
          onCloseSearchBar: () => {
            this.showSearchBar = false;
            this.searchInput = '';
            this.engine.clearSearch();
            this.syncUiFromEngine();
          },
          onDismissHudOrPanel: () => {
            if (this.activePanel !== 'NONE') {
              this.activePanel = 'NONE';
            } else {
              this.hudVisible = false;
              this.showSearchBar = false;
            }
          },
          onScrubChange: (raw: number) => {
            this.isScrubbingPage = true;
            this.scrubPageNumber = Math.max(1, Math.min(Math.max(1, this.totalPages), Math.round(raw)));
          },
          onScrubCommit: async (raw: number) => {
            const targetNum = Math.max(1, Math.min(Math.max(1, this.totalPages), Math.round(raw)));
            const targetIdx = targetNum - 1;
            this.isScrubbingPage = false;
            this.hasUserNavigated = true;
            await this.engine.goTo({
              format: 'PDF',
              progressRatio: this.totalPages <= 1 ? 1 : Math.max(0, Math.min(1, targetIdx / (this.totalPages - 1))),
              pageIndex: targetIdx,
              scrollYRatio: 0,
            });
            this.syncUiFromEngine(true);
            this.scheduleProgressUpload();
          },
          onPreviousPage: () => {
            this.isScrubbingPage = false;
            if (this.engine.previousPage()) {
              this.hasUserNavigated = true;
              this.syncUiFromEngine(true);
              this.scheduleProgressUpload();
            }
          },
          onNextPage: () => {
            this.isScrubbingPage = false;
            if (this.engine.nextPage()) {
              this.hasUserNavigated = true;
              this.syncUiFromEngine(true);
              this.scheduleProgressUpload();
            }
          },
          onZoomOut: () => {
            this.isFitWidthActive = false;
            this.engine.zoomOut();
            this.syncUiFromEngine();
          },
          onZoomIn: () => {
            this.isFitWidthActive = false;
            this.engine.zoomIn();
            this.syncUiFromEngine();
          },
          onResetZoom: () => {
            this.isFitWidthActive = true;
            this.engine.resetZoom();
            this.syncUiFromEngine();
          },
          onSetLayoutMode: (mode: PdfPageLayoutMode) => {
            this.manualLayoutOverride = true;
            this.engine.setLayoutMode(mode);
            this.syncUiFromEngine();
          },
          onBrightnessChange: (val: number) => {
            const clamped = Math.max(0.1, Math.min(1.0, val));
            this.windowBrightness = clamped;
            applyWindowBrightness(clamped);
          },
          onSelectDisplayFilter: (filter: PdfDisplayFilter) => {
            this.displayFilter = filter;
            applySystemBarTheme(filter === 'night');
          },
          onTogglePanel: (panel: PdfHudPanel) => {
            this.activePanel = this.activePanel === panel ? 'NONE' : panel;
          },
          pdfNotes: this.pdfNotes,
          onAddNoteForCurrentPage: () => {
            this.creatingPdfNote = true;
          },
          onJumpToNotePage: async (pageIdx: number) => {
            const clamped = Math.max(0, Math.min(Math.max(0, this.totalPages - 1), pageIdx));
            this.hasUserNavigated = true;
            this.activePanel = 'NONE';
            this.hudVisible = false;
            await this.engine.goTo({
              format: 'PDF',
              progressRatio: this.totalPages <= 1 ? 1 : Math.max(0, Math.min(1, clamped / (this.totalPages - 1))),
              pageIndex: clamped,
              scrollYRatio: 0,
            });
            this.syncUiFromEngine(true);
            this.scheduleProgressUpload();
          },
          onEditPdfNote: (note: HighlightNoteRecord) => {
            this.editingPdfNote = note;
          },
          onDeletePdfNote: async (note: HighlightNoteRecord) => {
            this.pdfNotes = await deleteReaderHighlight(
              this.persistenceCoordinator,
              this.pdfNotes,
              this.book.bookId,
              note.id,
              Date.now(),
            );
          },
        })
      }

      if (!this.hudVisible && this.activePanel === 'NONE' && this.currentPagePdfNotesCount() > 0) {
        Row() {
          Text(`本页 ${this.currentPagePdfNotesCount()} 条批注`)
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().accent)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(16)
            .backgroundColor(this.pal().surface)
            .onClick(() => {
              this.hudVisible = true;
              this.activePanel = 'NOTES';
            })
        }
        .position({ x: '100%', y: this.topSafeAreaVp + 12 })
        .translate({ x: -118 })
      }

      if (this.creatingPdfNote) {
        WeReadAnnotationNoteDialog({
          isDark: this.displayFilter === 'night',
          quoteText: `《${this.book.title}》 · 第 ${this.currentPageIndex + 1} 页`,
          initialNoteText: '',
          initialColorWire: 'yellow',
          initialStyleWire: 'marker',
          onDismiss: () => { this.creatingPdfNote = false; },
          onConfirm: async (noteText: string, color: AnnotationColor) => {
            const now = Date.now();
            const pageLabel = `第 ${this.currentPageIndex + 1} 页`;
            const rec: HighlightNoteRecord = {
              id: `pdf_${this.book.bookId}_${this.currentPageIndex}_${now}`,
              bookId: this.book.bookId,
              bookFingerprint: (this.book.partialHash !== undefined && this.book.partialHash !== null && this.book.partialHash.length > 0) ? this.book.partialHash : this.book.bookId,
              chapterIndex: this.currentPageIndex,
              chapterTitle: pageLabel,
              startCharOffset: 0,
              endCharOffset: 0,
              cfiRange: `pdf:page=${this.currentPageIndex + 1}`,
              quoteText: (noteText.trim().length > 0 ? noteText.trim() : `${pageLabel}批注`).slice(0, 120),
              noteText: noteText.trim(),
              color,
              style: 'marker',
              tags: [],
              createdAt: now,
              updatedAt: now,
              deleted: false,
            };
            this.creatingPdfNote = false;
            this.pdfNotes = await saveReaderHighlight(this.persistenceCoordinator, this.pdfNotes, this.book.bookId, rec);
          },
          onConfirmFull: async (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
            const now = Date.now();
            const pageLabel = `第 ${this.currentPageIndex + 1} 页`;
            const rec: HighlightNoteRecord = {
              id: `pdf_${this.book.bookId}_${this.currentPageIndex}_${now}`,
              bookId: this.book.bookId,
              bookFingerprint: (this.book.partialHash !== undefined && this.book.partialHash !== null && this.book.partialHash.length > 0) ? this.book.partialHash : this.book.bookId,
              chapterIndex: this.currentPageIndex,
              chapterTitle: pageLabel,
              startCharOffset: 0,
              endCharOffset: 0,
              cfiRange: `pdf:page=${this.currentPageIndex + 1}`,
              quoteText: (noteText.trim().length > 0 ? noteText.trim() : `${pageLabel}批注`).slice(0, 120),
              noteText: noteText.trim(),
              color,
              style,
              tags: normalizeHighlightTags(tags),
              createdAt: now,
              updatedAt: now,
              deleted: false,
            };
            this.creatingPdfNote = false;
            this.pdfNotes = await saveReaderHighlight(this.persistenceCoordinator, this.pdfNotes, this.book.bookId, rec);
          },
        })
      }

      if (this.editingPdfNote !== null) {
        WeReadAnnotationNoteDialog({
          isDark: this.displayFilter === 'night',
          quoteText: this.editingPdfNote.quoteText,
          initialNoteText: this.editingPdfNote.noteText,
          initialColorWire: this.editingPdfNote.color,
          initialStyleWire: normalizeHighlightStyle(this.editingPdfNote.style),
          initialTags: this.editingPdfNote.tags ?? [],
          showDelete: true,
          onDismiss: () => { this.editingPdfNote = null; },
          onConfirm: async (noteText: string, color: AnnotationColor) => {
            const target = this.editingPdfNote;
            this.editingPdfNote = null;
            if (target !== null) {
              this.pdfNotes = await updateReaderHighlight(
                this.persistenceCoordinator,
                this.pdfNotes,
                this.book.bookId,
                target.id,
                noteText.trim(),
                color,
                Date.now(),
              );
            }
          },
          onConfirmFull: async (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
            const target = this.editingPdfNote;
            this.editingPdfNote = null;
            if (target !== null) {
              this.pdfNotes = await updateReaderHighlight(
                this.persistenceCoordinator,
                this.pdfNotes,
                this.book.bookId,
                target.id,
                noteText.trim(),
                color,
                Date.now(),
                style,
                tags,
              );
            }
          },
          onDelete: async () => {
            const target = this.editingPdfNote;
            this.editingPdfNote = null;
            if (target !== null) {
              this.pdfNotes = await deleteReaderHighlight(
                this.persistenceCoordinator,
                this.pdfNotes,
                this.book.bookId,
                target.id,
                Date.now(),
              );
            }
          },
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.resolveCanvasBgHex())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .focusable(true)
    .defaultFocus(true)
    .onKeyEvent((event: KeyEvent) => {
      this.handleKeyEvent(event);
    })
  }
}
