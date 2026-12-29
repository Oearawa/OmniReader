import {
  AnnotationColor,
  Book,
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  FeatureModuleConfig,
  HighlightNoteRecord,
  HighlightStyle,
  Locator,
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  ReaderThemeMode,
  ReadingJumpPoint,
  formatJumpBackLabel,
  sanitizeFontFamilyWire,
} from 'core_model';
import { WebDavConfig } from 'core_sync';
import { BookSearchHit, ChapterIndex, TxtReaderEngine } from 'engine_reader';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  hasBookmarkOnSpread,
} from './ReaderAnnotationSupport';
import { buildReaderConflictSummary } from './ReaderAnnotationActions';
import {
  ChapterWindowSwitchCoordinator,
  ReaderLayoutSpec,
} from './ReaderKitConfigMapper';
import { LookupResult } from './ReaderLookupService';
import {
  ReaderNoticeBanner,
  ReaderSyncConflictOverlay,
} from './ReaderStatusOverlays';
import {
  buildTxtPageTurnOptions as buildTxtPageTurnOptionsList,
  buildTxtTocItems as buildTxtTocItemsList,
  computeTxtProgressRatio,
  getPageTurnModeLabel,
} from './TxtReaderAdapters';
import { TxtReaderAnnotationOverlays } from './TxtReaderAnnotationOverlays';
import { TxtReaderPeripheryController } from './TxtReaderPeripheryController';
import { resolveReaderGlassStyle } from '../common/OmniDesignTokens';
import {
  ReaderHudSheet,
  ReaderJumpBackPill,
  WeReadReaderHudOverlay,
  resolveReaderThemeBgHex,
} from './WeReadReaderHud';

@Component
export struct TxtReaderOverlaysHost {
  @Prop book: Book;
  @Prop webDavConfig: WebDavConfig | null = null;
  @Prop topSafeAreaVp: number = 0;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop boundaryNotice: string = '';
  @Prop conflictLocator: Locator | null = null;
  @Prop conflictDeviceName: string = '';
  @Prop conflictChapterLabel: string = '';
  @Prop conflictUpdatedAt: number = 0;
  @Prop showHud: boolean = false;
  @Prop activeSheet: ReaderHudSheet = 'NONE';
  @Prop isBookInShelf: boolean = true;
  @Prop chapterTitle: string = '';
  @Prop charsetLabel: string = 'UTF-8';
  @Prop spreadNumber: number = 1;
  @Prop totalSpreads: number = 1;
  @Prop themeMode: ReaderThemeMode = 'sepia';
  @Prop effectiveCustomThemes: CustomThemeRecord[] = [];
  @Prop featureModules: FeatureModuleConfig = {
    ttsEnabled: true,
    syncAndBackupEnabled: true,
    transferAndOpdsEnabled: true,
    statsAndCustomStylingEnabled: true,
  };
  @Prop windowBrightness: number = 0.7;
  @Prop fontSizeVp: number = 18;
  @Prop horizontalMarginVp: number = 24;
  @Prop lineHeightMultiplier: number = 1.7;
  @Prop paragraphSpacingEm: number = 0.5;
  @Prop firstLineIndent: boolean = true;
  @Prop fontFamily: string = 'system';
  @Prop customFonts: CustomFontRecord[] = [];
  @Prop layoutSpec: ReaderLayoutSpec;
  @Prop pageTurnMode: ReaderPageTurnMode = 'slide';
  @Prop dualColumnMode: ReaderDualColumnMode = 'auto';
  @Prop chapters: ChapterIndex[] = [];
  @Prop currentChapterIndex: number = 0;
  @Prop cachedChapterIndices: Set<number> = new Set<number>();
  @Prop bookmarks: BookBookmarkRecord[] = [];
  @Prop highlightNotes: HighlightNoteRecord[] = [];
  @Prop searchQuery: string = '';
  @Prop searchResults: BookSearchHit[] = [];
  @Prop isSearching: boolean = false;
  @Prop hasSearched: boolean = false;
  @Prop selectedCharsetOverride: string = '';
  @Prop supportsReloadChapter: boolean = false;
  @Prop chapterLoadError: string = '';
  @Prop isBookContentLoading: boolean = false;
  @Prop isSwitchingChapter: boolean = false;
  @Prop showSourceSwitcher: boolean = false;
  @Prop activeSourceUrl: string = '';
  @Prop searchingSwitchSources: boolean = false;
  @Prop showCacheDrawer: boolean = false;
  @Prop jumpBackStack: ReadingJumpPoint[] = [];
  @Prop autoTurnIntervalSec: number = 0;
  @Prop autoTurnPaused: boolean = false;
  @Prop longPressedParagraph: LongPressedParagraphTarget | null = null;
  @Prop selectionRects: SelectionRectVp[] = [];
  @Prop isDraggingSelection: boolean = false;
  @Prop creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @Prop editingHighlightTarget: HighlightNoteRecord | null = null;
  @Prop lookupResult: LookupResult | null = null;
  @Prop showTrialShelfDialog: boolean = false;
  @Prop markdownPreview: string = '';

  engine: TxtReaderEngine | null = null;
  chapterSwitchCoord: ChapterWindowSwitchCoordinator | null = null;
  periphery: TxtReaderPeripheryController | null = null;

  onPromoteToBookshelf: () => void = () => {};
  onUpsertCustomTheme: ((record: CustomThemeRecord) => void) | null = null;
  onDeleteCustomTheme: ((themeId: string) => void) | null = null;
  onSelectSheet: (sheet: ReaderHudSheet) => void = () => {};
  onDismissHud: () => void = () => {};
  onRequestBack: () => void = () => {};
  onOpenReplaceRulesClick: () => void = () => {};
  onDismissTrialShelf: () => void = () => {};
  onBackWithoutPromote: () => void = () => {};
  onPromoteAndBack: () => void = () => {};
  onDragSelectionHandle: ((isStartHandle: boolean, xVp: number, yVp: number) => void) | null = null;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.conflictLocator !== null && !this.showHud && this.engine !== null) {
        ReaderSyncConflictOverlay({
          summary: buildReaderConflictSummary(
            this.webDavConfig?.deviceName ?? '本机',
            this.chapterTitle.length > 0 ? this.chapterTitle : `第 ${this.currentChapterIndex + 1} 章`,
            this.engine.getCurrentLocator()?.progressRatio ?? this.book.progressRatio,
            this.book.lastReadAt ?? Date.now(),
            this.conflictDeviceName,
            this.conflictChapterLabel,
            this.conflictLocator.progressRatio ?? 0,
            this.conflictUpdatedAt,
          ),
          topSafeAreaVp: this.topSafeAreaVp,
          onAcceptRemote: () => { this.periphery?.acceptRemoteJump(); },
          onKeepLocal: () => { this.periphery?.dismissConflict(); },
        })
      }

      WeReadReaderHudOverlay({
        showHud: this.showHud,
        activeSheet: this.activeSheet,
        topSafeAreaVp: this.topSafeAreaVp,
        bottomSafeAreaVp: this.bottomSafeAreaVp,
        bookTitle: this.book.title,
        showAddToBookshelfAction: this.book.format === 'WEB' && !this.isBookInShelf,
        onAddToBookshelfClick: () => { this.onPromoteToBookshelf(); },
        chapterTitle: this.book.format === 'WEB' ? this.chapterTitle : `${this.chapterTitle} (${this.charsetLabel})`,
        progressRatio: computeTxtProgressRatio(
          this.book.format === 'WEB',
          this.chapters.length,
          this.currentChapterIndex,
          this.engine !== null ? this.engine.getCurrentLocator() : null,
        ),
        pageIndicatorText: `第 ${this.spreadNumber}/${this.totalSpreads} 页`,
        activeThemeWire: this.themeMode,
        customThemes: this.effectiveCustomThemes,
        onUpsertCustomTheme: this.featureModules.statsAndCustomStylingEnabled ? this.onUpsertCustomTheme : null,
        onDeleteCustomTheme: this.featureModules.statsAndCustomStylingEnabled ? this.onDeleteCustomTheme : null,
        windowBrightness: this.windowBrightness,
        fontSizePx: this.fontSizeVp,
        horizontalMarginDp: this.horizontalMarginVp,
        lineHeightMultiplier: this.lineHeightMultiplier,
        paragraphSpacingEm: this.paragraphSpacingEm,
        firstLineIndent: this.firstLineIndent,
        fontFamilyWire: this.fontFamily,
        customFonts: this.customFonts,
        supportsEditorialTypography: true,
        columnCount: this.layoutSpec.effectiveColumnCount,
        dualColumnMode: this.dualColumnMode,
        canUseDualColumn: this.layoutSpec.canUseDualColumn,
        pageTurnLabel: `翻页 ${getPageTurnModeLabel(this.pageTurnMode)}`,
        pageTurnOptions: buildTxtPageTurnOptionsList(this.pageTurnMode),
        tocItems: buildTxtTocItemsList(
          this.chapters,
          this.currentChapterIndex,
          this.book.format === 'WEB',
          this.cachedChapterIndices,
        ),
        highlights: [],
        supportsHighlights: false,
        isCurrentPageBookmarked: this.engine !== null
          ? hasBookmarkOnSpread(this.bookmarks, this.currentChapterIndex, this.engine.getFrameSlots().current)
          : false,
        supportsBookmarks: true,
        bookmarks: this.bookmarks,
        highlightNotes: this.highlightNotes,
        supportsSearch: true,
        searchQuery: this.searchQuery,
        searchResults: this.searchResults,
        isSearching: this.isSearching,
        hasSearched: this.hasSearched,
        supportsSourceSwitch: false,
        supportsOnlineCache: false,
        supportsReplaceRules: true,
        ttsEnabled: this.featureModules.ttsEnabled,
        supportsCharsetSwitch: this.book.format === 'TXT',
        currentCharsetName: this.book.format === 'TXT'
          ? (this.selectedCharsetOverride.length > 0
            ? this.selectedCharsetOverride
            : (this.book.charset ?? (this.engine !== null ? this.engine.getState().detectedCharsetName : 'UTF-8')))
          : '',
        canPrevChapter: this.currentChapterIndex > 0,
        canNextChapter: this.currentChapterIndex + 1 < this.chapters.length,
        autoTurnIntervalSec: this.autoTurnIntervalSec,
        autoTurnPaused: this.autoTurnPaused,
        onAutoTurnIntervalChange: (sec: number) => { this.periphery?.setAutoTurnInterval(sec); },
        onToggleAutoTurnPause: () => { this.periphery?.toggleAutoTurnPause(); },
        onSelectSheet: (sheet: ReaderHudSheet) => this.onSelectSheet(sheet),
        onDismissHud: () => this.onDismissHud(),
        onBack: () => this.onRequestBack(),
        onSelectThemeWire: (wire: string) => { this.periphery?.selectThemeWire(wire); },
        onToggleDayNight: () => { this.periphery?.toggleDayNight(); },
        onBrightnessChange: (val: number) => { this.periphery?.onBrightnessChange(val); },
        onFontSizeChange: (sizePx: number) => { this.periphery?.onFontSizeChange(sizePx); },
        onHorizontalMarginChange: (marginDp: number) => { this.periphery?.onHorizontalMarginChange(marginDp); },
        onLineHeightChange: (lh: number) => { this.periphery?.onLineHeightChange(lh); },
        onParagraphSpacingChange: (em: number) => { this.periphery?.onParagraphSpacingChange(em); },
        onFirstLineIndentChange: (enabled: boolean) => { this.periphery?.onFirstLineIndentChange(enabled); },
        onFontFamilyChange: (wire: string) => { this.periphery?.onFontFamilyChange(sanitizeFontFamilyWire(wire)); },
        onImportCustomFontClick: this.featureModules.statsAndCustomStylingEnabled
          ? () => { void this.periphery?.importCustomFont(); }
          : null,
        onDeleteCustomFont: this.featureModules.statsAndCustomStylingEnabled
          ? (fontId: string) => { void this.periphery?.deleteCustomFont(fontId); }
          : null,
        onSelectColumnCount: (cols: number) => { this.periphery?.onSelectColumnCount(cols); },
        onSelectPageTurnOption: (wire: string) => { this.periphery?.onSelectPageTurnOption(wire); },
        onSelectTocIndex: (index: number) => {
          if (index >= 0 && index < this.chapters.length) {
            const targetCh = this.chapters[index].chapterIndex;
            if (targetCh !== this.currentChapterIndex) {
              this.periphery?.recordJumpOrigin('目录');
            }
            void this.periphery?.jumpToChapter(targetCh);
          }
        },
        onToggleBookmark: () => { void this.periphery?.toggleBookmark(); },
        onSelectBookmark: (record: BookBookmarkRecord) => { void this.periphery?.selectBookmark(record); },
        onDeleteBookmark: (record: BookBookmarkRecord) => { void this.periphery?.deleteBookmark(record); },
        onSelectHighlightNote: (record: HighlightNoteRecord) => { void this.periphery?.selectHighlightNote(record); },
        onEditHighlightNote: (record: HighlightNoteRecord) => { this.periphery?.editHighlightNote(record); },
        onDeleteHighlightNote: (record: HighlightNoteRecord) => { void this.periphery?.deleteHighlightNote(record); },
        onExportAnnotationsMarkdown: () => { this.periphery?.exportAnnotationsMarkdown(); },
        onSearchQueryChange: (q: string) => { this.periphery?.onSearchQueryChange(q); },
        onExecuteSearch: (q: string) => { void this.periphery?.executeSearch(q); },
        onSelectSearchHit: (hit: BookSearchHit) => { void this.periphery?.selectSearchHit(hit); },
        onSwitchSourceClick: () => { this.periphery?.openSourceSwitcherWithSearch(); },
        onOpenOnlineCacheClick: () => { this.periphery?.openOnlineCacheDrawer(); },
        supportsReloadChapter: this.supportsReloadChapter,
        onReloadChapterClick: () => { void this.periphery?.reloadCurrentChapter(); },
        onOpenReplaceRulesClick: () => this.onOpenReplaceRulesClick(),
        onSelectCharset: (nextCharset: string | null) => { this.periphery?.selectCharset(nextCharset); },
        onPrevChapter: () => {
          const targetIdx = this.currentChapterIndex - 1;
          if (targetIdx >= 0) { void this.periphery?.jumpToChapter(targetIdx); }
        },
        onNextChapter: () => {
          const targetIdx = this.currentChapterIndex + 1;
          if (targetIdx < this.chapters.length) { void this.periphery?.jumpToChapter(targetIdx); }
        },
        onScrubProgressFraction: (fraction: number) => {
          if (this.chapters.length > 0) {
            const targetIdx = Math.max(0, Math.min(this.chapters.length - 1, Math.round(fraction * Math.max(0, this.chapters.length - 1))));
            const targetCh = this.chapters[targetIdx].chapterIndex;
            if (Math.abs(targetCh - this.currentChapterIndex) >= 1) {
              this.periphery?.recordJumpOrigin('进度');
            }
            const targetOffset = (fraction >= 0.995 && targetIdx >= this.chapters.length - 1) ? 0x3fffffff : 0;
            void this.periphery?.jumpToChapter(targetCh, targetOffset);
          }
        },
        onStartTtsClick: () => {
          this.onDismissHud();
          this.periphery?.dismissSourceSwitcher();
          this.periphery?.triggerStartTts();
        },
      })



      if ((this.jumpBackStack.length > 0 || this.autoTurnIntervalSec > 0) && !this.showHud && this.longPressedParagraph === null) {
        Column() {
          Row({ space: 8 }) {
            if (this.jumpBackStack.length > 0) {
              ReaderJumpBackPill({
                label: `↩ ${formatJumpBackLabel(this.jumpBackStack[this.jumpBackStack.length - 1])}`,
                isDark: this.themeMode === 'dark',
                glassStyle: resolveReaderGlassStyle(
                  resolveReaderThemeBgHex(this.themeMode, this.effectiveCustomThemes),
                  this.themeMode === 'dark',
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
                isDark: this.themeMode === 'dark',
                glassStyle: resolveReaderGlassStyle(
                  resolveReaderThemeBgHex(this.themeMode, this.effectiveCustomThemes),
                  this.themeMode === 'dark',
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
        .padding({
          left: 12,
          right: 12,
          bottom: Math.max(0, this.bottomSafeAreaVp) + (this.pageTurnMode === 'scroll' ? 12 : 32),
        })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.boundaryNotice.length > 0) {
        ReaderNoticeBanner({
          message: this.boundaryNotice,
          topSafeAreaVp: this.topSafeAreaVp,
          bottomSafeAreaVp: this.bottomSafeAreaVp,
          showHud: this.showHud,
          hasOpenSheet: this.activeSheet !== 'NONE',
          hasBottomPills: !this.showHud && this.longPressedParagraph === null && (this.jumpBackStack.length > 0 || this.autoTurnIntervalSec > 0),
          isDark: this.themeMode === 'dark',
          bgHex: resolveReaderThemeBgHex(this.themeMode, this.effectiveCustomThemes),
        })
      }

      TxtReaderAnnotationOverlays({
        isDark: this.themeMode === 'dark',
        topSafeAreaVp: this.topSafeAreaVp,
        bookTitle: this.book.title,
        longPressedParagraph: this.longPressedParagraph,
        selectionRects: this.selectionRects,
        isDraggingSelection: this.isDraggingSelection,
        showRangeControls: this.longPressedParagraph !== null,
        showExtendNextPage: this.periphery !== null && this.periphery.canExtendSelectionNextPage(),
        creatingNoteTarget: this.creatingNoteTarget,
        editingHighlightTarget: this.editingHighlightTarget,
        lookupResult: this.lookupResult,
        showTrialShelfDialog: this.showTrialShelfDialog,
        markdownPreview: this.markdownPreview,
        onDismissLongPress: () => { this.periphery?.dismissLongPress(); },
        onDragSelectionHandle: this.onDragSelectionHandle,
        onAdjustSelectionRange: (startDelta: number, endDelta: number) => {
          this.periphery?.adjustSelection(startDelta, endDelta);
        },
        onExpandSelectionSentence: () => { this.periphery?.expandSelectionSentence(); },
        onExpandSelectionParagraph: () => { this.periphery?.expandSelectionParagraph(); },
        onExtendSelectionNextPage: () => { this.periphery?.extendSelectionNextPage(); },
        onPickHighlightColor: (target: LongPressedParagraphTarget, color: AnnotationColor) => {
          void this.periphery?.pickHighlightColor(target, color);
        },
        onPickHighlightColorWithStyle: (target: LongPressedParagraphTarget, color: AnnotationColor, style: HighlightStyle) => {
          void this.periphery?.pickHighlightColor(target, color, style);
        },
        onStartWriteNote: (target: LongPressedParagraphTarget) => { this.periphery?.startWriteNote(target); },
        onStartLookup: (target: LongPressedParagraphTarget) => { void this.periphery?.startLookup(target); },
        onCopyQuote: () => { this.periphery?.dismissLongPress(); },
        onDismissCreatingNote: () => { this.periphery?.dismissCreatingNote(); },
        onConfirmCreatingNote: (target: LongPressedParagraphTarget, noteText: string, color: AnnotationColor) => {
          void this.periphery?.confirmCreatingNote(target, noteText, color);
        },
        onConfirmCreatingNoteFull: (target: LongPressedParagraphTarget, noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
          void this.periphery?.confirmCreatingNote(target, noteText, color, style, tags);
        },
        onDismissEditingHighlight: () => { this.periphery?.dismissEditingHighlight(); },
        onConfirmEditingHighlight: (target: HighlightNoteRecord, noteText: string, color: AnnotationColor) => {
          this.periphery?.dismissEditingHighlight();
          void this.periphery?.updateExistingHighlightRecord(target.id, noteText, color);
        },
        onConfirmEditingHighlightFull: (target: HighlightNoteRecord, noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
          this.periphery?.dismissEditingHighlight();
          void this.periphery?.updateExistingHighlightRecord(target.id, noteText, color, style, tags);
        },
        onDeleteEditingHighlight: (target: HighlightNoteRecord) => {
          this.periphery?.dismissEditingHighlight();
          void this.periphery?.deleteHighlightNote(target);
        },
        onSaveLookupToNote: (res: LookupResult) => { void this.periphery?.saveLookupToNote(res); },
        onCopyLookupDefinition: () => { this.periphery?.dismissLookup(); },
        onDismissLookup: () => { this.periphery?.dismissLookup(); },
        onDismissTrialShelf: () => this.onDismissTrialShelf(),
        onBackWithoutPromote: () => this.onBackWithoutPromote(),
        onPromoteAndBack: () => this.onPromoteAndBack(),
        onCopyMarkdownAgain: () => {},
        onDismissMarkdownPreview: () => { this.periphery?.dismissMarkdownPreview(); },
      })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
