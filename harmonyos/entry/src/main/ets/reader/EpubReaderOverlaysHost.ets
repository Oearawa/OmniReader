import {
  AnnotationColor,
  Book,
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  EpubFootnoteEntry,
  FeatureModuleConfig,
  HighlightNoteRecord,
  HighlightRecord,
  HighlightStyle,
  Locator,
  ReaderPageTurnMode,
  ReadingJumpPoint,
  formatJumpBackLabel,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import {
  BookSearchHit,
  EpubReaderEngine,
  EpubTocItem,
  TxtReaderEngine,
} from 'engine_reader';
import { buildEpubHudTocItems } from './EpubReaderHelpers';
import { EpubReaderAuxOverlays } from './EpubReaderOverlays';
import { EpubReaderPeripheryController } from './EpubReaderPeripheryController';
import { buildReaderConflictSummary } from './ReaderAnnotationActions';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  copyTextToPasteboard,
  hasBookmarkOnSpread,
} from './ReaderAnnotationSupport';
import { ReaderLayoutSpec } from './ReaderKitConfigMapper';
import { LookupResult } from './ReaderLookupService';
import {
  ReaderNoticeBanner,
  ReaderSyncConflictOverlay,
} from './ReaderStatusOverlays';
import {
  buildTxtPageTurnOptions,
  getPageTurnModeLabel,
} from './TxtReaderAdapters';
import { resolveReaderGlassStyle } from '../common/OmniDesignTokens';
import {
  ReaderHudSheet,
  ReaderJumpBackPill,
  WeReadReaderHudOverlay,
  resolveReaderThemeBgHex,
} from './WeReadReaderHud';

@Component
export struct EpubReaderOverlaysHost {
  @Prop book: Book;
  @Prop webDavConfig: WebDavConfig | null = null;
  @Prop topSafeAreaVp: number = 0;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop noticeBanner: string = '';
  @Prop conflictLocator: Locator | null = null;
  @Prop conflictDeviceName: string = '';
  @Prop conflictChapterLabel: string = '';
  @Prop conflictUpdatedAt: number = 0;
  @Prop showHud: boolean = false;
  @Prop activeSheet: ReaderHudSheet = 'NONE';
  @Prop chapterTitle: string = '';
  @Prop bookFraction: number = 0;
  @Prop pageInChapter: number = 0;
  @Prop totalPagesInChapter: number = 1;
  @Prop themeWire: string = 'sepia';
  @Prop isThemeDark: boolean = false;
  @Prop effectiveCustomThemes: CustomThemeRecord[] = [];
  @Prop featureModules: FeatureModuleConfig = {
    ttsEnabled: true,
    syncAndBackupEnabled: true,
    transferAndOpdsEnabled: true,
    statsAndCustomStylingEnabled: true,
  };
  @Prop windowBrightness: number = 0.7;
  @Prop fontSizePx: number = 18;
  @Prop marginPx: number = 24;
  @Prop lineHeight: number = 1.7;
  @Prop paragraphSpacingEm: number = 0.5;
  @Prop firstLineIndent: boolean = true;
  @Prop fontFamily: string = 'system';
  @Prop customFonts: CustomFontRecord[] = [];
  @Prop layoutSpec: ReaderLayoutSpec;
  @Prop pageTurnMode: ReaderPageTurnMode = 'slide';
  @Prop dualColumnMode: string = 'auto';
  @Prop tocItems: EpubTocItem[] = [];
  @Prop currentSpineIndex: number = 0;
  @Prop highlights: HighlightRecord[] = [];
  @Prop bookmarks: BookBookmarkRecord[] = [];
  @Prop highlightNotes: HighlightNoteRecord[] = [];
  @Prop purifiedReady: boolean = false;
  @Prop searchQuery: string = '';
  @Prop searchResults: BookSearchHit[] = [];
  @Prop isSearching: boolean = false;
  @Prop hasSearched: boolean = false;
  @Prop jumpBackStack: ReadingJumpPoint[] = [];
  @Prop autoTurnIntervalSec: number = 0;
  @Prop autoTurnPaused: boolean = false;
  @Prop extractedDir: string = '';
  @Prop longPressedParagraph: LongPressedParagraphTarget | null = null;
  @Prop selectionRects: SelectionRectVp[] = [];
  @Prop isDraggingSelection: boolean = false;
  @Prop activeFootnoteForSelection: EpubFootnoteEntry | null = null;
  @Prop activeFootnotePopup: EpubFootnoteEntry | null = null;
  @Prop creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @Prop editingHighlightTarget: HighlightNoteRecord | null = null;
  @Prop lookupResult: LookupResult | null = null;
  @Prop lightboxImageRelPath: string = '';
  @Prop lightboxImageAltText: string = '';
  @Prop markdownPreview: string = '';

  engine: EpubReaderEngine | null = null;
  purifiedEngine: TxtReaderEngine | null = null;
  periphery: EpubReaderPeripheryController | null = null;

  onUpsertCustomTheme: ((record: CustomThemeRecord) => void) | null = null;
  onDeleteCustomTheme: ((themeId: string) => void) | null = null;
  onSelectSheet: (sheet: ReaderHudSheet) => void = () => {};
  onDismissHud: () => void = () => {};
  onBack: () => void = () => {};
  onEditHighlightNote: (rec: HighlightNoteRecord) => void = () => {};
  onOpenReplaceRulesClick: () => void = () => {};
  onDismissFootnote: () => void = () => {};
  onDismissCreatingNote: () => void = () => {};
  onDismissEditingHighlight: () => void = () => {};
  onDismissLightbox: () => void = () => {};
  onDismissMarkdown: () => void = () => {};
  onShowBoundaryHint: (msg: string) => void = () => {};
  onDragSelectionHandle: ((isStartHandle: boolean, xVp: number, yVp: number) => void) | null = null;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.conflictLocator !== null && !this.showHud && this.engine !== null) {
        ReaderSyncConflictOverlay({
          summary: buildReaderConflictSummary(
            this.webDavConfig?.deviceName ?? '本机',
            this.chapterTitle.length > 0 ? this.chapterTitle : `第 ${this.currentSpineIndex + 1} 章`,
            this.engine.getCurrentLocator()?.progressRatio ?? this.book.progressRatio,
            this.book.lastReadAt ?? Date.now(),
            this.conflictDeviceName,
            this.conflictChapterLabel,
            this.conflictLocator.progressRatio ?? 0,
            this.conflictUpdatedAt,
          ),
          topSafeAreaVp: this.topSafeAreaVp,
          onAcceptRemote: () => { void this.periphery?.acceptRemoteJump(); },
          onKeepLocal: () => { this.periphery?.dismissConflict(); },
        })
      }

      WeReadReaderHudOverlay({
        showHud: this.showHud,
        activeSheet: this.activeSheet,
        topSafeAreaVp: this.topSafeAreaVp,
        bottomSafeAreaVp: this.bottomSafeAreaVp,
        bookTitle: this.book.title,
        chapterTitle: this.chapterTitle,
        progressRatio: this.bookFraction,
        pageIndicatorText: `${this.pageInChapter + 1}/${Math.max(1, this.totalPagesInChapter)} 页`,
        activeThemeWire: this.themeWire,
        customThemes: this.effectiveCustomThemes,
        onUpsertCustomTheme: this.featureModules.statsAndCustomStylingEnabled ? this.onUpsertCustomTheme : null,
        onDeleteCustomTheme: this.featureModules.statsAndCustomStylingEnabled ? this.onDeleteCustomTheme : null,
        windowBrightness: this.windowBrightness,
        fontSizePx: this.fontSizePx,
        horizontalMarginDp: this.marginPx,
        lineHeightMultiplier: this.lineHeight,
        paragraphSpacingEm: this.paragraphSpacingEm,
        firstLineIndent: this.firstLineIndent,
        fontFamilyWire: this.fontFamily,
        customFonts: this.customFonts,
        supportsEditorialTypography: true,
        columnCount: this.layoutSpec.effectiveColumnCount,
        dualColumnMode: this.dualColumnMode,
        canUseDualColumn: this.layoutSpec.canUseDualColumn,
        pageTurnLabel: getPageTurnModeLabel(this.pageTurnMode),
        pageTurnOptions: buildTxtPageTurnOptions(this.pageTurnMode),
        tocItems: buildEpubHudTocItems(this.tocItems, this.currentSpineIndex),
        highlights: this.highlights,
        supportsHighlights: false,
        isCurrentPageBookmarked: this.purifiedEngine !== null
          ? hasBookmarkOnSpread(this.bookmarks, this.currentSpineIndex, this.purifiedEngine.getFrameSlots().current, null)
          : false,
        supportsBookmarks: true,
        bookmarks: this.bookmarks,
        highlightNotes: this.highlightNotes,
        supportsSearch: this.purifiedReady,
        searchQuery: this.searchQuery,
        searchResults: this.searchResults,
        isSearching: this.isSearching,
        hasSearched: this.hasSearched,
        supportsSourceSwitch: false,
        supportsReplaceRules: true,
        ttsEnabled: this.featureModules.ttsEnabled,
        canPrevChapter: this.currentSpineIndex > 0,
        canNextChapter: this.currentSpineIndex + 1 < Math.max(
          1,
          (this.engine !== null ? (this.engine.getState().epubPackage?.spine.length ?? this.tocItems.length) : this.tocItems.length),
        ),
        onSelectSheet: (sheet: ReaderHudSheet) => this.onSelectSheet(sheet),
        onDismissHud: () => this.onDismissHud(),
        onBack: () => this.onBack(),
        onSelectThemeWire: (wire: string) => { this.periphery?.selectThemeWire(wire); },
        onToggleDayNight: () => { this.periphery?.toggleDayNight(); },
        onBrightnessChange: (val: number) => { this.periphery?.onBrightnessChange(val); },
        onFontSizeChange: (sizePx: number) => { this.periphery?.onFontSizeChange(sizePx); },
        onHorizontalMarginChange: (marginDp: number) => { this.periphery?.onHorizontalMarginChange(marginDp); },
        onLineHeightChange: (lh: number) => { this.periphery?.onLineHeightChange(lh); },
        onParagraphSpacingChange: (spacingEm: number) => { this.periphery?.onParagraphSpacingChange(spacingEm); },
        onFirstLineIndentChange: (enabled: boolean) => { this.periphery?.onFirstLineIndentChange(enabled); },
        onFontFamilyChange: (wire: string) => { this.periphery?.onFontFamilyChange(wire); },
        onImportCustomFontClick: this.featureModules.statsAndCustomStylingEnabled
          ? () => { void this.periphery?.importCustomFont(); }
          : null,
        onDeleteCustomFont: this.featureModules.statsAndCustomStylingEnabled
          ? (fontId: string) => { void this.periphery?.deleteCustomFont(fontId); }
          : null,
        onSelectColumnCount: (cols: number) => { this.periphery?.onSelectColumnCount(cols); },
        onSelectPageTurnOption: (wire: string) => { this.periphery?.onSelectPageTurnOption(wire); },
        onSelectTocIndex: (index: number) => { void this.periphery?.selectTocIndex(index); },
        onSelectHighlight: (record: HighlightRecord) => { void this.periphery?.selectHighlight(record); },
        onCreateHighlight: () => {},
        onToggleBookmark: () => { void this.periphery?.toggleBookmark(); },
        onSelectBookmark: (record: BookBookmarkRecord) => { void this.periphery?.selectBookmark(record); },
        onDeleteBookmark: (record: BookBookmarkRecord) => { void this.periphery?.deleteBookmark(record); },
        onSelectHighlightNote: (record: HighlightNoteRecord) => { void this.periphery?.selectHighlightNote(record); },
        onEditHighlightNote: (record: HighlightNoteRecord) => this.onEditHighlightNote(record),
        onDeleteHighlightNote: (record: HighlightNoteRecord) => { void this.periphery?.deleteHighlightNote(record); },
        onExportAnnotationsMarkdown: () => { this.periphery?.exportAnnotationsMarkdown(); },
        onSearchQueryChange: (q: string) => { this.periphery?.onSearchQueryChange(q); },
        onExecuteSearch: (q: string) => { void this.periphery?.executeSearch(q); },
        onSelectSearchHit: (hit: BookSearchHit) => { void this.periphery?.selectSearchHit(hit); },
        onPrevChapter: () => { void this.periphery?.prevChapter(); },
        onNextChapter: () => { void this.periphery?.nextChapter(); },
        onScrubProgressFraction: (fraction: number) => { void this.periphery?.scrubProgressFraction(fraction); },
        autoTurnIntervalSec: this.autoTurnIntervalSec,
        autoTurnPaused: this.autoTurnPaused,
        onAutoTurnIntervalChange: (sec: number) => { this.periphery?.setAutoTurnInterval(sec); },
        onToggleAutoTurnPause: () => { this.periphery?.toggleAutoTurnPause(); },
        onStartTtsClick: () => {
          this.onDismissHud();
          void this.periphery?.triggerStartTts();
        },
        onOpenReplaceRulesClick: () => this.onOpenReplaceRulesClick(),
      })

      if ((this.jumpBackStack.length > 0 || this.autoTurnIntervalSec > 0) && !this.showHud && this.longPressedParagraph === null) {
        Column() {
          Row({ space: 8 }) {
            if (this.jumpBackStack.length > 0) {
              ReaderJumpBackPill({
                label: `↩ ${formatJumpBackLabel(this.jumpBackStack[this.jumpBackStack.length - 1])}`,
                isDark: this.isThemeDark,
                glassStyle: resolveReaderGlassStyle(
                  resolveReaderThemeBgHex(this.themeWire, this.effectiveCustomThemes),
                  this.isThemeDark,
                ),
                maxPillWidthVp: this.autoTurnIntervalSec > 0 ? 168 : 200,
                onJumpBack: () => { void this.periphery?.popAndJumpBack(); },
                onDismiss: () => { this.periphery?.dismissJumpBack(); },
              })
            }
            Blank()
            if (this.autoTurnIntervalSec > 0) {
              ReaderJumpBackPill({
                label: this.autoTurnPaused ? '⏸ 已暂停' : `▶ 自动翻页 ${this.autoTurnIntervalSec}s`,
                isDark: this.isThemeDark,
                glassStyle: resolveReaderGlassStyle(
                  resolveReaderThemeBgHex(this.themeWire, this.effectiveCustomThemes),
                  this.isThemeDark,
                ),
                maxPillWidthVp: this.jumpBackStack.length > 0 ? 150 : 200,
                onJumpBack: () => { this.periphery?.toggleAutoTurnPause(); },
                onDismiss: () => { this.periphery?.persistAutoTurnDisabled(); },
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 12, right: 12, bottom: Math.max(0, this.bottomSafeAreaVp) + 32 })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.noticeBanner.length > 0) {
        ReaderNoticeBanner({
          message: this.noticeBanner,
          topSafeAreaVp: this.topSafeAreaVp,
          bottomSafeAreaVp: this.bottomSafeAreaVp,
          showHud: this.showHud,
          hasOpenSheet: this.activeSheet !== 'NONE',
          hasBottomPills: !this.showHud && this.longPressedParagraph === null && (this.jumpBackStack.length > 0 || this.autoTurnIntervalSec > 0),
          isDark: this.isThemeDark,
          bgHex: resolveReaderThemeBgHex(this.themeWire, this.effectiveCustomThemes),
        })
      }

      EpubReaderAuxOverlays({
        isDark: this.isThemeDark,
        topSafeAreaVp: this.topSafeAreaVp,
        extractedDir: this.extractedDir,
        longPressedParagraph: this.longPressedParagraph,
        selectionRects: this.selectionRects,
        isDraggingSelection: this.isDraggingSelection,
        showRangeControls: this.longPressedParagraph !== null,
        showExtendNextPage: this.periphery !== null && this.periphery.canExtendSelectionNextPage(),
        activeFootnote: this.activeFootnoteForSelection,
        activeFootnotePopup: this.activeFootnotePopup,
        showFootnoteJumpAction: this.activeFootnotePopup !== null && this.activeFootnotePopup.chapterIndex !== this.currentSpineIndex,
        creatingNoteTarget: this.creatingNoteTarget,
        editingHighlightTarget: this.editingHighlightTarget,
        lookupResult: this.lookupResult,
        lightboxImageRelPath: this.lightboxImageRelPath,
        lightboxImageAltText: this.lightboxImageAltText,
        markdownPreview: this.markdownPreview,
        onDismissLongPress: () => { this.periphery?.dismissLongPress(); },
        onDragSelectionHandle: this.onDragSelectionHandle,
        onAdjustSelectionRange: (startDelta: number, endDelta: number) => { this.periphery?.adjustSelection(startDelta, endDelta); },
        onExpandSelectionSentence: () => { this.periphery?.expandSelectionSentence(); },
        onExpandSelectionParagraph: () => { this.periphery?.expandSelectionParagraph(); },
        onExtendSelectionNextPage: () => { this.periphery?.extendSelectionNextPage(); },
        onPickHighlightColor: (color: AnnotationColor) => { void this.periphery?.pickHighlightColor(color); },
        onPickHighlightColorWithStyle: (color: AnnotationColor, style: HighlightStyle) => { void this.periphery?.pickHighlightColor(color, style); },
        onOpenWriteNote: () => { this.periphery?.openWriteNote(); },
        onLookupLongPress: () => { void this.periphery?.lookupLongPress(); },
        onOpenFootnote: () => { this.periphery?.openFootnote(); },
        onDismissFootnote: () => this.onDismissFootnote(),
        onJumpToFootnoteSource: () => { this.periphery?.jumpToFootnoteSource(); },
        onCopyLongPress: () => { this.periphery?.copyLongPress(); },
        onDismissCreatingNote: () => this.onDismissCreatingNote(),
        onConfirmCreatingNote: (noteText: string, color: AnnotationColor) => { void this.periphery?.confirmCreatingNote(noteText, color); },
        onConfirmCreatingNoteFull: (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => { void this.periphery?.confirmCreatingNote(noteText, color, style, tags); },
        onDismissEditingHighlight: () => this.onDismissEditingHighlight(),
        onConfirmEditingHighlight: (noteText: string, color: AnnotationColor) => { void this.periphery?.confirmEditingHighlight(noteText, color); },
        onConfirmEditingHighlightFull: (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => { void this.periphery?.confirmEditingHighlight(noteText, color, style, tags); },
        onDeleteEditingHighlight: (target: HighlightNoteRecord) => {
          this.onDismissEditingHighlight();
          void this.periphery?.deleteHighlightNote(target);
        },
        onSaveLookupToNote: () => { void this.periphery?.saveLookupToNote(); },
        onCopyLookupDefinition: () => { this.periphery?.copyLookupDefinition(); },
        onDismissLookup: () => { this.periphery?.dismissLookup(); },
        onDismissLightbox: () => this.onDismissLightbox(),
        onCopyMarkdown: () => {
          copyTextToPasteboard(this.markdownPreview);
          this.onShowBoundaryHint('已复制到剪贴板');
        },
        onDismissMarkdown: () => this.onDismissMarkdown(),
      })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
