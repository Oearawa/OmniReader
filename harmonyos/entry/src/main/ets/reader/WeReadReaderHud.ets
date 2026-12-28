import { curves } from '@kit.ArkUI';
import {
  BookBookmarkRecord,
  CustomFontRecord,
  CustomThemeRecord,
  HighlightNoteRecord,
  HighlightRecord,
  resolveActiveCustomTheme,
} from 'core_model';
import { BookSearchHit } from 'engine_reader';
import {
  OMNI_MOTION,
  OMNI_REDUCE_MOTION_STORAGE_KEY,
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniGlassStyle,
  resolveMotionDurationMs,
  resolveReaderGlassStyle,
} from '../common/OmniDesignTokens';
import { OmniLayoutSpec, resolveOmniLayoutSpec } from '../common/OmniGridSystem';
import { OmniGlassSurface } from '../common/OmniPrimitives';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import { WEREAD_TOKENS, WeReadPalette, getWeReadPalette } from '../common/WeReadTheme';
import {
  HUD_BOTTOM_SAFE_AREA_VP_KEY,
  HUD_TOP_SAFE_AREA_VP_KEY,
  WINDOW_HEIGHT_VP_KEY,
  WINDOW_WIDTH_VP_KEY,
  resolveHudSafeAreaVp,
} from '../common/WindowSystemBarHelper';
import { CustomThemeEditorView } from './CustomThemeEditorView';
import {
  AllBooksNotesExportModal,
  HudTocAndNotesSheet,
  ReaderHudTocItem,
  ReaderJumpBackPill,
  WeReadAnnotationNoteDialog,
  WeReadMarkdownPreviewDialog,
  WeReadSelectionActionBar,
} from './HudTocAndNotesSheet';
import {
  HudCharsetPickerModal,
  HudProgressSheet,
  HudThemeAndBrightnessSheet,
  HudTypographySheet,
  ReaderHudPageTurnOption,
  ReaderTypographySubPanel,
} from './HudTypographyAndThemeSheet';
import { HudBookSearchSheet, WeReadLookupSheet } from './HudSearchAndDictSheet';

export {
  AllBooksNotesExportModal,
  ReaderHudTocItem,
  ReaderHudPageTurnOption,
  ReaderJumpBackPill,
  ReaderTypographySubPanel,
  WeReadAnnotationNoteDialog,
  WeReadLookupSheet,
  WeReadMarkdownPreviewDialog,
  WeReadSelectionActionBar,
};

export type ReaderHudSheet = 'NONE' | 'SEARCH' | 'TOC' | 'PROGRESS' | 'THEME' | 'TYPOGRAPHY';

export function resolveReaderThemeBgHex(
  activeThemeWire: string,
  customThemes: CustomThemeRecord[],
): string {
  if (activeThemeWire === 'light') {
    return '#FFFFFF';
  }
  if (activeThemeWire === 'sepia') {
    return '#F5EFE4';
  }
  if (activeThemeWire === 'green') {
    return '#DCEAD6';
  }
  if (activeThemeWire === 'dark') {
    return '#111214';
  }
  const matched: CustomThemeRecord | null = resolveActiveCustomTheme(activeThemeWire, customThemes);
  if (matched !== null && matched.backgroundHex.trim().length > 0) {
    return matched.backgroundHex;
  }
  return activeThemeWire === 'dark' ? '#111214' : '#F5EFE4';
}

/**
 * Resolves the HUD viewport width before `onAreaChange` fires so wide/dual-column screens
 * never flash a single-frame `sm` layout pass on first menu open.
 */
export function resolveHudViewportWidthVp(measuredWidthVp: number, windowWidthVp: number): number {
  if (Number.isFinite(measuredWidthVp) && measuredWidthVp > 0) {
    return measuredWidthVp;
  }
  if (Number.isFinite(windowWidthVp) && windowWidthVp > 0) {
    return windowWidthVp;
  }
  return 400;
}

@Component
export struct WeReadReaderHudOverlay {
  @Prop showHud: boolean = false;
  @Prop @Watch('onActiveSheetChanged') activeSheet: ReaderHudSheet = 'NONE';
  @Prop topSafeAreaVp: number = 0;
  @Prop bottomSafeAreaVp: number = 0;
  @Prop bookTitle: string = '';
  @Prop chapterTitle: string = '';
  @Prop progressRatio: number = 0;
  @Prop pageIndicatorText: string = '';
  @Prop activeThemeWire: string = 'sepia';
  @Prop customThemes: CustomThemeRecord[] = [];
  @Prop windowBrightness: number = 0.7;
  @Prop fontSizePx: number = 18;
  @Prop horizontalMarginDp: number = 24;
  @Prop lineHeightMultiplier: number = 1.7;
  @Prop paragraphSpacingEm: number = 0.5;
  @Prop firstLineIndent: boolean = true;
  @Prop fontFamilyWire: string = 'system';
  @Prop customFonts: CustomFontRecord[] = [];
  @Prop supportsEditorialTypography: boolean = true;
  @Prop columnCount: number = 1;
  @Prop dualColumnMode: string = 'auto';
  @Prop canUseDualColumn: boolean = false;
  @Prop pageTurnLabel: string = '分页';
  @Prop pageTurnOptions: ReaderHudPageTurnOption[] = [];
  @Prop tocItems: ReaderHudTocItem[] = [];
  @Prop highlights: HighlightRecord[] = [];
  @Prop supportsHighlights: boolean = false;
  @Prop isCurrentPageBookmarked: boolean = false;
  @Prop supportsBookmarks: boolean = true;
  @Prop bookmarks: BookBookmarkRecord[] = [];
  @Prop highlightNotes: HighlightNoteRecord[] = [];
  @Prop supportsSearch: boolean = true;
  @Prop searchQuery: string = '';
  @Prop searchResults: BookSearchHit[] = [];
  @Prop isSearching: boolean = false;
  @Prop hasSearched: boolean = false;
  @Prop supportsSourceSwitch: boolean = false;
  @Prop supportsOnlineCache: boolean = false;
  @Prop supportsReloadChapter: boolean = false;
  @Prop supportsReplaceRules: boolean = false;
  @Prop supportsCharsetSwitch: boolean = false;
  @Prop ttsEnabled: boolean = true;
  @Prop currentCharsetName: string = '';
  @Prop showAddToBookshelfAction: boolean = false;
  @Prop canPrevChapter: boolean = false;
  @Prop canNextChapter: boolean = false;

  onSelectSheet: (sheet: ReaderHudSheet) => void = () => {};
  onDismissHud: () => void = () => {};
  onBack: () => void = () => {};
  onSelectThemeWire: (wire: string) => void = () => {};
  onUpsertCustomTheme: ((record: CustomThemeRecord) => void) | null = null;
  onDeleteCustomTheme: ((themeId: string) => void) | null = null;
  onToggleDayNight: () => void = () => {};
  onBrightnessChange: (val: number) => void = () => {};
  onFontSizeChange: (sizePx: number) => void = () => {};
  onHorizontalMarginChange: (marginDp: number) => void = () => {};
  onLineHeightChange: (lh: number) => void = () => {};
  onParagraphSpacingChange: (spacingEm: number) => void = () => {};
  onFirstLineIndentChange: (enabled: boolean) => void = () => {};
  onFontFamilyChange: (wire: string) => void = () => {};
  onImportCustomFontClick: (() => void) | null = null;
  onDeleteCustomFont: ((fontId: string) => void) | null = null;
  onSelectColumnCount: (cols: number) => void = () => {};
  onSelectPageTurnOption: (wire: string) => void = () => {};
  onSelectTocIndex: (index: number) => void = () => {};
  onSelectHighlight: (record: HighlightRecord) => void = () => {};
  onCreateHighlight: () => void = () => {};
  onToggleBookmark: () => void = () => {};
  onSelectBookmark: (record: BookBookmarkRecord) => void = () => {};
  onDeleteBookmark: (record: BookBookmarkRecord) => void = () => {};
  onSelectHighlightNote: (record: HighlightNoteRecord) => void = () => {};
  onEditHighlightNote: (record: HighlightNoteRecord) => void = () => {};
  onDeleteHighlightNote: (record: HighlightNoteRecord) => void = () => {};
  onExportAnnotationsMarkdown: () => void = () => {};
  onSearchQueryChange: (query: string) => void = () => {};
  onExecuteSearch: (query: string) => void = () => {};
  onSelectSearchHit: (hit: BookSearchHit) => void = () => {};
  onSwitchSourceClick: () => void = () => {};
  onOpenOnlineCacheClick: () => void = () => {};
  onReloadChapterClick: () => void = () => {};
  onOpenReplaceRulesClick: () => void = () => {};
  onSelectCharset: (charset: string | null) => void = () => {};
  onPrevChapter: () => void = () => {};
  onNextChapter: () => void = () => {};
  onScrubProgressFraction: (fraction: number) => void = () => {};
  onStartTtsClick: () => void = () => {};
  onAddToBookshelfClick: () => void = () => {};

  @State private moreMenuExpanded: boolean = false;
  @State private showCustomThemeEditor: boolean = false;
  @State private editingCustomTheme: CustomThemeRecord | null = null;
  @State private showCharsetPickerModal: boolean = false;
  @State private viewportWidthVp: number = 0;

  private pal(): WeReadPalette {
    const matched = resolveActiveCustomTheme(this.activeThemeWire, this.customThemes);
    const dark = this.activeThemeWire === 'dark' || (matched !== null && matched.isDark);
    return getWeReadPalette(dark);
  }

  private glassStyle(): OmniGlassStyle {
    const bgHex: string = resolveReaderThemeBgHex(this.activeThemeWire, this.customThemes);
    return resolveReaderGlassStyle(bgHex, this.pal().isDark);
  }

  private layoutSpec(): OmniLayoutSpec {
    return resolveOmniLayoutSpec(resolveHudViewportWidthVp(this.viewportWidthVp, this.windowWidthVp));
  }

  private maxSheetHeightVp(isSidePane: boolean): number {
    const winH: number = this.windowHeightVp > 0 ? this.windowHeightVp : 640;
    const topReserve: number = this.effectiveHudTopSafeAreaVp() + 56;
    const bottomReserve: number = this.effectiveHudBottomSafeAreaVp() + (isSidePane ? 96 : 74);
    return Math.max(160, Math.min(560, winH - topReserve - bottomReserve));
  }

  private isExpandedLayout(): boolean {
    return this.layoutSpec().breakpoint !== 'sm';
  }

  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;
  @StorageProp(WINDOW_WIDTH_VP_KEY) windowWidthVp: number = 0;
  @StorageProp(WINDOW_HEIGHT_VP_KEY) windowHeightVp: number = 0;
  @StorageProp(HUD_TOP_SAFE_AREA_VP_KEY) hudTopSafeAreaVp: number = 0;
  @StorageProp(HUD_BOTTOM_SAFE_AREA_VP_KEY) hudBottomSafeAreaVp: number = 0;

  private effectiveHudTopSafeAreaVp(): number {
    return resolveHudSafeAreaVp(this.topSafeAreaVp, this.hudTopSafeAreaVp);
  }

  private effectiveHudBottomSafeAreaVp(): number {
    return resolveHudSafeAreaVp(this.bottomSafeAreaVp, this.hudBottomSafeAreaVp);
  }

  private hudEdgeBarTransition(isTop: boolean): TransitionEffect {
    if (this.reduceMotion) {
      return TransitionEffect.IDENTITY;
    }
    const shiftVp: number = isTop ? -48 : 48;
    const springCurve = curves.springMotion(
      OMNI_MOTION.hudSpringResponse,
      OMNI_MOTION.hudSpringDampingFraction,
    );
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: shiftVp }))
      .animation({ curve: springCurve });
  }

  private sheetCrossfadeTransition(): TransitionEffect {
    if (this.reduceMotion) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 140, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.animation({ duration: 90, curve: Curve.FastOutSlowIn }),
    );
  }

  private panelTransition(isSidePane: boolean): TransitionEffect {
    if (this.reduceMotion) {
      return TransitionEffect.IDENTITY;
    }
    const appearOffset = isSidePane
      ? TransitionEffect.translate({ x: 24 })
      : TransitionEffect.translate({ y: 24 });
    const disappearOffset = isSidePane
      ? TransitionEffect.translate({ x: 20 })
      : TransitionEffect.translate({ y: 20 });
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(appearOffset).animation({
        duration: 200,
        curve: Curve.FastOutSlowIn,
      }),
      TransitionEffect.OPACITY.combine(disappearOffset).animation({
        duration: resolveMotionDurationMs(OMNI_MOTION.sheetExitMs, this.reduceMotion),
        curve: Curve.EaseIn,
      }),
    );
  }

  private onActiveSheetChanged(): void {
    this.moreMenuExpanded = false;
  }

  @Builder
  private ActiveSheetContent(isSidePane: boolean) {
    Stack({ alignContent: isSidePane ? Alignment.TopStart : Alignment.Bottom }) {
    if (this.activeSheet === 'SEARCH') {
      Column() {
      HudBookSearchSheet({
        isHudDark: this.pal().isDark,
        isSidePane: isSidePane,
        glassStyle: this.glassStyle(),
        searchQuery: this.searchQuery,
        searchResults: this.searchResults,
        isSearching: this.isSearching,
        hasSearched: this.hasSearched,
        onSearchQueryChange: (q: string) => {
          this.onSearchQueryChange(q);
        },
        onExecuteSearch: (q: string) => {
          this.onExecuteSearch(q);
        },
        onSelectSearchHit: (hit: BookSearchHit) => {
          this.onSelectSearchHit(hit);
        },
      })
      }
      .width('100%')
      .transition(this.sheetCrossfadeTransition())
    } else if (this.activeSheet === 'TOC') {
      Column() {
      HudTocAndNotesSheet({
        isHudDark: this.pal().isDark,
        isSidePane: isSidePane,
        glassStyle: this.glassStyle(),
        tocItems: this.tocItems,
        bookmarks: this.bookmarks,
        highlightNotes: this.highlightNotes,
        highlights: this.highlights,
        supportsHighlights: this.supportsHighlights,
        onSelectTocIndex: (index: number) => {
          this.onSelectTocIndex(index);
        },
        onSelectBookmark: (record: BookBookmarkRecord) => {
          this.onSelectBookmark(record);
        },
        onDeleteBookmark: (record: BookBookmarkRecord) => {
          this.onDeleteBookmark(record);
        },
        onSelectHighlightNote: (record: HighlightNoteRecord) => {
          this.onSelectHighlightNote(record);
        },
        onEditHighlightNote: (record: HighlightNoteRecord) => {
          this.onEditHighlightNote(record);
        },
        onDeleteHighlightNote: (record: HighlightNoteRecord) => {
          this.onDeleteHighlightNote(record);
        },
        onSelectHighlight: (record: HighlightRecord) => {
          this.onSelectHighlight(record);
        },
        onCreateHighlight: () => {
          this.onCreateHighlight();
        },
        onExportAnnotationsMarkdown: () => {
          this.onExportAnnotationsMarkdown();
        },
      })
      }
      .width('100%')
      .transition(this.sheetCrossfadeTransition())
    } else if (this.activeSheet === 'PROGRESS') {
      Column() {
      HudProgressSheet({
        isHudDark: this.pal().isDark,
        isSidePane: isSidePane,
        glassStyle: this.glassStyle(),
        chapterTitle: this.chapterTitle,
        progressRatio: this.progressRatio,
        pageIndicatorText: this.pageIndicatorText,
        canPrevChapter: this.canPrevChapter,
        canNextChapter: this.canNextChapter,
        tocItems: this.tocItems,
        onPrevChapter: () => {
          this.onPrevChapter();
        },
        onNextChapter: () => {
          this.onNextChapter();
        },
        onScrubProgressFraction: (fraction: number) => {
          this.onScrubProgressFraction(fraction);
        },
      })
      }
      .width('100%')
      .transition(this.sheetCrossfadeTransition())
    } else if (this.activeSheet === 'THEME') {
      Column() {
      HudThemeAndBrightnessSheet({
        isHudDark: this.pal().isDark,
        isSidePane: isSidePane,
        maxHeightVp: this.maxSheetHeightVp(isSidePane),
        glassStyle: this.glassStyle(),
        windowBrightness: this.windowBrightness,
        activeThemeWire: this.activeThemeWire,
        customThemes: this.customThemes,
        columnCount: this.columnCount,
        dualColumnMode: this.dualColumnMode,
        canUseDualColumn: this.canUseDualColumn,
        canEditCustomThemes: this.onUpsertCustomTheme !== null,
        onBrightnessChange: (val: number) => {
          this.onBrightnessChange(val);
        },
        onSelectThemeWire: (wire: string) => {
          this.onSelectThemeWire(wire);
        },
        onEditCustomTheme: (record: CustomThemeRecord | null) => {
          this.editingCustomTheme = record;
          this.showCustomThemeEditor = true;
        },
        onSelectColumnCount: (cols: number) => {
          this.onSelectColumnCount(cols);
        },
      })
      }
      .width('100%')
      .transition(this.sheetCrossfadeTransition())
    } else if (this.activeSheet === 'TYPOGRAPHY') {
      Column() {
      HudTypographySheet({
        isHudDark: this.pal().isDark,
        isSidePane: isSidePane,
        maxHeightVp: this.maxSheetHeightVp(isSidePane),
        glassStyle: this.glassStyle(),
        fontSizePx: this.fontSizePx,
        horizontalMarginDp: this.horizontalMarginDp,
        lineHeightMultiplier: this.lineHeightMultiplier,
        paragraphSpacingEm: this.paragraphSpacingEm,
        firstLineIndent: this.firstLineIndent,
        fontFamilyWire: this.fontFamilyWire,
        customFonts: this.customFonts,
        supportsEditorialTypography: this.supportsEditorialTypography,
        pageTurnLabel: this.pageTurnLabel,
        pageTurnOptions: this.pageTurnOptions,
        onFontSizeChange: (sizePx: number) => {
          this.onFontSizeChange(sizePx);
        },
        onHorizontalMarginChange: (marginDp: number) => {
          this.onHorizontalMarginChange(marginDp);
        },
        onLineHeightChange: (lh: number) => {
          this.onLineHeightChange(lh);
        },
        onParagraphSpacingChange: (spacingEm: number) => {
          this.onParagraphSpacingChange(spacingEm);
        },
        onFirstLineIndentChange: (enabled: boolean) => {
          this.onFirstLineIndentChange(enabled);
        },
        onFontFamilyChange: (wire: string) => {
          this.onFontFamilyChange(wire);
        },
        onImportCustomFontClick: this.onImportCustomFontClick,
        onDeleteCustomFont: this.onDeleteCustomFont,
        onSelectPageTurnOption: (wire: string) => {
          this.onSelectPageTurnOption(wire);
        },
      })
      }
      .width('100%')
      .transition(this.sheetCrossfadeTransition())
    }
    }
    .width('100%')
    .animation(
      this.reduceMotion
        ? { duration: 0 }
        : { duration: 200, curve: Curve.FastOutSlowIn },
    )
  }

  @Builder
  private BottomTabRow() {
    Row() {
      this.BottomTabItem(
        'hud_tab_toc',
        'toc',
        '目录',
        '目录',
        'TOC',
        () => {
          this.onSelectSheet(this.activeSheet === 'TOC' ? 'NONE' : 'TOC');
        }
      )
      this.BottomTabItem(
        'hud_tab_progress',
        'progress',
        '进度',
        '进度',
        'PROGRESS',
        () => {
          this.onSelectSheet(this.activeSheet === 'PROGRESS' ? 'NONE' : 'PROGRESS');
        }
      )
      this.BottomTabItem(
        'hud_tab_theme',
        'theme',
        '主题',
        '主题',
        'THEME',
        () => {
          this.onSelectSheet(this.activeSheet === 'THEME' ? 'NONE' : 'THEME');
        }
      )
      this.BottomTabItem(
        'hud_tab_typography',
        'typography',
        '排版',
        '排版',
        'TYPOGRAPHY',
        () => {
          this.onSelectSheet(this.activeSheet === 'TYPOGRAPHY' ? 'NONE' : 'TYPOGRAPHY');
        }
      )
      if (this.pal().isDark) {
        this.BottomTabItem(
          'hud_tab_daynight',
          'sun',
          '日间',
          '日间模式',
          'NONE',
          () => {
            this.onToggleDayNight();
          }
        )
      } else {
        this.BottomTabItem(
          'hud_tab_daynight',
          'moon',
          '夜间',
          '夜间模式',
          'NONE',
          () => {
            this.onToggleDayNight();
          }
        )
      }
    }
    .width('100%')
    .height(58)
    .padding({ left: OMNI_SPACING.space100, right: OMNI_SPACING.space100 })
  }

  @Builder
  private BottomTabItem(
    id: string,
    iconName: WeReadIconName,
    label: string,
    accessibilityLabel: string,
    targetSheet: ReaderHudSheet,
    onTap: () => void
  ) {
    Column({ space: 3 }) {
      WeReadLineIcon({
        iconName: iconName,
        iconSize: 20,
        iconColor: targetSheet !== 'NONE' && this.activeSheet === targetSheet
          ? this.pal().accent
          : this.glassStyle().inkPrimaryHex,
        strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
      })
      Text(label)
        .fontSize(10)
        .fontColor(targetSheet !== 'NONE' && this.activeSheet === targetSheet
          ? this.pal().accent
          : this.glassStyle().inkSecondaryHex)
        .maxLines(1)
    }
    .id(id)
    .accessibilityText(accessibilityLabel)
    .accessibilityDescription(accessibilityLabel)
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onClick(onTap)
  }

  build() {
    if (this.showHud || this.showCustomThemeEditor) {
      Stack() {
        if (this.showHud) {
          Column() {
            // Top minimal glass bar
            Column() {
              OmniGlassSurface({
                glassStyle: this.glassStyle(),
                radiusVp: 0,
                enableBlur: false,
                shadowRadius: 8,
              }) {
                Column() {
                  Row() {
                    Button({ type: ButtonType.Normal }) {
                      WeReadLineIcon({
                        iconName: 'back',
                        iconSize: 22,
                        iconColor: this.glassStyle().inkPrimaryHex,
                        strokeWidthPx: 1.8,
                      })
                    }
                      .id('hud_back')
                      .accessibilityText('返回')
                      .accessibilityDescription('返回')
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .width(44)
                      .height(44)
                      .onClick(() => {
                        this.onBack();
                      })

                    Column({ space: 1 }) {
                      Text(this.bookTitle)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.glassStyle().inkPrimaryHex)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(
                        this.chapterTitle.length > 0
                          ? `${this.chapterTitle} · ${Math.round(this.progressRatio * 100)}%`
                          : `已读 ${Math.round(this.progressRatio * 100)}%`
                      )
                        .fontSize(11)
                        .fontColor(this.glassStyle().inkSecondaryHex)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Center)
                    .padding({ left: 6, right: 6 })

                    if (this.showAddToBookshelfAction) {
                      Row({ space: 4 }) {
                        WeReadLineIcon({
                          iconName: 'plus',
                          iconSize: 13,
                          iconColor: '#FFFFFF',
                          strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
                        })
                        Text('书架')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                      }
                        .height(30)
                        .padding({ left: 11, right: 11 })
                        .borderRadius(OMNI_SHAPES.radiusPill)
                        .backgroundColor(this.pal().accent)
                        .margin({ right: 4 })
                        .alignItems(VerticalAlign.Center)
                        .onClick(() => {
                          this.onAddToBookshelfClick();
                        })
                    }

                    if (this.supportsSearch) {
                      Button({ type: ButtonType.Normal }) {
                        WeReadLineIcon({
                          iconName: 'search',
                          iconSize: 20,
                          iconColor: this.activeSheet === 'SEARCH'
                            ? this.pal().accent
                            : this.glassStyle().inkPrimaryHex,
                          strokeWidthPx: 1.8,
                        })
                      }
                        .id('hud_search')
                        .accessibilityText('书内搜索')
                        .accessibilityDescription('书内搜索')
                        .backgroundColor(Color.Transparent)
                        .padding(0)
                        .width(40)
                        .height(44)
                        .onClick(() => {
                          this.onSelectSheet(this.activeSheet === 'SEARCH' ? 'NONE' : 'SEARCH');
                        })
                    }

                    if (this.ttsEnabled) {
                      Button({ type: ButtonType.Normal }) {
                        WeReadLineIcon({
                          iconName: 'headphones',
                          iconSize: 20,
                          iconColor: this.glassStyle().inkPrimaryHex,
                          strokeWidthPx: 1.8,
                        })
                      }
                        .id('hud_tts_fab')
                        .accessibilityText('听书')
                        .accessibilityDescription('听书')
                        .backgroundColor(Color.Transparent)
                        .padding(0)
                        .width(40)
                        .height(44)
                        .onClick(() => {
                          this.onStartTtsClick();
                        })
                    }

                    if (this.supportsBookmarks) {
                      Button({ type: ButtonType.Normal }) {
                        WeReadLineIcon({
                          iconName: 'bookmark',
                          iconSize: 20,
                          iconColor: this.isCurrentPageBookmarked
                            ? this.pal().accent
                            : this.glassStyle().inkPrimaryHex,
                          strokeWidthPx: 1.8,
                          filled: this.isCurrentPageBookmarked,
                        })
                      }
                        .id('hud_bookmark')
                        .accessibilityText('书签')
                        .accessibilityDescription('书签')
                        .backgroundColor(Color.Transparent)
                        .padding(0)
                        .width(40)
                        .height(44)
                        .onClick(() => {
                          this.onToggleBookmark();
                        })
                    }

                    Button({ type: ButtonType.Normal }) {
                      WeReadLineIcon({
                        iconName: 'more',
                        iconSize: 20,
                        iconColor: this.glassStyle().inkPrimaryHex,
                        strokeWidthPx: 1.8,
                      })
                    }
                      .id('hud_more')
                      .accessibilityText('更多')
                      .accessibilityDescription('更多')
                      .backgroundColor(Color.Transparent)
                      .padding(0)
                      .width(40)
                      .height(44)
                      .onClick(() => {
                        this.moreMenuExpanded = !this.moreMenuExpanded;
                      })
                  }
                  .width('100%')
                  .height(52)
                  .padding({ left: 6, right: 6 })
                }
                .width('100%')
                .padding({ top: this.effectiveHudTopSafeAreaVp() })
              }
            }
            .width('100%')
            .transition(this.hudEdgeBarTransition(true))

            // Middle area + expanded right-side Supporting Pane + optional More menu
            Stack({ alignContent: Alignment.TopEnd }) {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .onClick(() => {
                  if (this.moreMenuExpanded) {
                    this.moreMenuExpanded = false;
                    return;
                  }
                  if (this.activeSheet !== 'NONE') {
                    this.onSelectSheet('NONE');
                  } else {
                    this.onDismissHud();
                  }
                })

              if (this.isExpandedLayout() && this.activeSheet !== 'NONE') {
                if (this.activeSheet === 'TOC' || this.activeSheet === 'SEARCH') {
                  Column() {
                    this.ActiveSheetContent(true)
                  }
                  .width(this.layoutSpec().sidePaneWidthVp)
                  .height('100%')
                  .padding({
                    top: OMNI_SPACING.space150,
                    right: OMNI_SPACING.space150,
                    bottom: OMNI_SPACING.space100,
                  })
                  .transition(this.panelTransition(true))
                } else {
                  Column() {
                    this.ActiveSheetContent(true)
                  }
                  .width(this.layoutSpec().sidePaneWidthVp)
                  .constraintSize({ maxHeight: '100%' })
                  .padding({
                    top: OMNI_SPACING.space150,
                    right: OMNI_SPACING.space150,
                    bottom: OMNI_SPACING.space100,
                  })
                  .transition(this.panelTransition(true))
                }
              }

              if (this.moreMenuExpanded) {
                Column() {
                  OmniGlassSurface({
                    glassStyle: this.glassStyle(),
                    radiusVp: OMNI_SHAPES.radiusCard,
                    enableBlur: true,
                    shadowRadius: 12,
                  }) {
                    Column() {
                      if (this.supportsHighlights) {
                        Text('划线高亮')
                          .fontSize(14)
                          .fontColor(this.glassStyle().inkPrimaryHex)
                          .width('100%')
                          .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 12, bottom: 12 })
                          .onClick(() => {
                            this.moreMenuExpanded = false;
                            this.onCreateHighlight();
                          })
                        Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.glassStyle().strokeOuterHex)
                      }
                      if (this.supportsOnlineCache) {
                        Text('离线缓存')
                          .fontSize(14)
                          .fontColor(this.glassStyle().inkPrimaryHex)
                          .width('100%')
                          .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 12, bottom: 12 })
                          .onClick(() => {
                            this.moreMenuExpanded = false;
                            this.onOpenOnlineCacheClick();
                          })
                        Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.glassStyle().strokeOuterHex)
                      }
                      if (this.supportsReloadChapter) {
                        Text('重新加载本章')
                          .fontSize(14)
                          .fontColor(this.glassStyle().inkPrimaryHex)
                          .width('100%')
                          .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 12, bottom: 12 })
                          .onClick(() => {
                            this.moreMenuExpanded = false;
                            this.onReloadChapterClick();
                          })
                        Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.glassStyle().strokeOuterHex)
                      }
                      if (this.supportsReplaceRules) {
                        Text('替换净化')
                          .fontSize(14)
                          .fontColor(this.glassStyle().inkPrimaryHex)
                          .width('100%')
                          .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 12, bottom: 12 })
                          .onClick(() => {
                            this.moreMenuExpanded = false;
                            this.onOpenReplaceRulesClick();
                          })
                        Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.glassStyle().strokeOuterHex)
                      }
                      if (this.supportsCharsetSwitch) {
                        Text(this.currentCharsetName.length > 0 ? `文件编码 (${this.currentCharsetName})` : '文件编码')
                          .fontSize(14)
                          .fontColor(this.glassStyle().inkPrimaryHex)
                          .width('100%')
                          .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 12, bottom: 12 })
                          .onClick(() => {
                            this.moreMenuExpanded = false;
                            this.showCharsetPickerModal = true;
                          })
                        Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.glassStyle().strokeOuterHex)
                      }
                      Text('章节目录')
                        .fontSize(14)
                        .fontColor(this.glassStyle().inkPrimaryHex)
                        .width('100%')
                        .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 12, bottom: 12 })
                        .onClick(() => {
                          this.moreMenuExpanded = false;
                          this.onSelectSheet('TOC');
                        })
                    }
                    .width('100%')
                  }
                }
                .width(this.supportsCharsetSwitch ? 176 : 144)
                .margin({ top: 6, right: OMNI_SPACING.space150 })
              }
            }
            .width('100%')
            .layoutWeight(1)

            // Bottom stack: compact sheet (sm only) + bottom bar (full-width on sm, floating capsule on md/lg)
            Column() {
              if (!this.isExpandedLayout() && this.activeSheet !== 'NONE') {
                Column() {
                  this.ActiveSheetContent(false)
                }
                .width('100%')
                .constraintSize({ maxHeight: this.maxSheetHeightVp(false) })
                .padding({
                  left: OMNI_SPACING.space100,
                  right: OMNI_SPACING.space100,
                  bottom: OMNI_SPACING.space100,
                })
                .transition(this.panelTransition(false))
              }

              if (this.isExpandedLayout()) {
                Row() {
                  Column() {
                    OmniGlassSurface({
                      glassStyle: this.glassStyle(),
                      radiusVp: OMNI_SHAPES.radiusSheet,
                      enableBlur: true,
                      shadowRadius: 12,
                    }) {
                      this.BottomTabRow()
                    }
                  }
                  .constraintSize({ maxWidth: this.layoutSpec().hudBarMaxWidthVp })
                  .width('100%')
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({
                  left: OMNI_SPACING.space200,
                  right: OMNI_SPACING.space200,
                  bottom: OMNI_SPACING.space150 + this.effectiveHudBottomSafeAreaVp(),
                })
              } else {
                Column() {
                  OmniGlassSurface({
                    glassStyle: this.glassStyle(),
                    radiusVp: 0,
                    enableBlur: true,
                    shadowRadius: 8,
                  }) {
                    Column() {
                      this.BottomTabRow()
                    }
                    .width('100%')
                    .padding({ bottom: this.effectiveHudBottomSafeAreaVp() })
                  }
                }
                .width('100%')
              }
            }
            .width('100%')
            .transition(this.hudEdgeBarTransition(false))
          }
          .width('100%')
          .height('100%')
        }

        if (this.showCharsetPickerModal) {
          HudCharsetPickerModal({
            isHudDark: this.pal().isDark,
            currentCharsetName: this.currentCharsetName,
            onSelectCharset: (charset: string | null) => {
              this.showCharsetPickerModal = false;
              this.onSelectCharset(charset);
            },
            onDismiss: () => {
              this.showCharsetPickerModal = false;
            },
          })
        }

        if (this.showCustomThemeEditor && this.onUpsertCustomTheme !== null) {
          CustomThemeEditorView({
            isHudDark: this.pal().isDark,
            editingTheme: this.editingCustomTheme,
            onSaveAndApply: (saved: CustomThemeRecord) => {
              if (this.onUpsertCustomTheme !== null) {
                this.onUpsertCustomTheme(saved);
              }
              this.onSelectThemeWire(`custom:${saved.themeId}`);
              this.showCustomThemeEditor = false;
              this.editingCustomTheme = null;
            },
            onDelete: this.onDeleteCustomTheme !== null
              ? (themeId: string) => {
                if (this.onDeleteCustomTheme !== null) {
                  this.onDeleteCustomTheme(themeId);
                }
                this.showCustomThemeEditor = false;
                this.editingCustomTheme = null;
              }
              : null,
            onDismiss: () => {
              this.showCustomThemeEditor = false;
              this.editingCustomTheme = null;
            },
          })
        }
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 0 && Math.abs(w - this.viewportWidthVp) >= 1) {
          this.viewportWidthVp = w;
        }
      })
    }
  }
}
