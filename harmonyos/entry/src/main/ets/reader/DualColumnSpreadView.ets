import { image } from '@kit.ImageKit';
import { HighlightNoteRecord } from 'core_model';
import {
  PageSpreadSnapshot,
  RenderedPage,
  RichTextAlign,
  TypographyConfig,
  createDefaultTypographyConfig,
  resolveSymmetricDualColumnGutter,
} from 'engine_reader';
import {
  BOOK_SPINE_GUTTER_WIDTH_VP,
  DualColumnAnnotationContext,
  DualColumnRenderBlock,
  DualColumnTextSpan,
  buildDualColumnBlocks,
  computeCenterSpinePeakAlpha,
} from './DualColumnSpreadModel';
import { EpubIllustrationPixelMapCache } from './EpubIllustrationLightbox';
import { TxtThemePalette, isPaletteDark, resolveTxtThemePalette } from './TxtPageTurnRenderer';

@Component
struct DualColumnSingleColumnView {
  @Prop blocks: DualColumnRenderBlock[] = [];
  @Prop typography: TypographyConfig = createDefaultTypographyConfig(2);
  @Prop palette: TxtThemePalette = resolveTxtThemePalette('sepia', []);
  @Prop illustrationRevision: number = 0;
  illustrationCache: EpubIllustrationPixelMapCache | null = null;
  onOpenLightbox: (relPath: string, altText: string) => void = () => {};

  private resolveTextAlign(align: RichTextAlign, isBodyRun: boolean): TextAlign {
    if (align === 'CENTER') {
      return TextAlign.Center;
    }
    if (align === 'RIGHT') {
      return TextAlign.End;
    }
    return isBodyRun ? TextAlign.JUSTIFY : TextAlign.Start;
  }

  private resolveBlockTextDecoration(sp: DualColumnTextSpan): DecorationStyleInterface {
    if (sp.highlightUnderlineHex.length > 0) {
      return {
        type: TextDecorationType.Underline,
        color: sp.highlightUnderlineHex,
      };
    }
    return {
      type: TextDecorationType.None,
      color: Color.Transparent,
    };
  }

  private resolveBlockFontSizeVp(block: DualColumnRenderBlock): number {
    if (block.kind === 'HEADING') {
      return this.typography.fontSizeVp * block.fontScale;
    }
    if (block.kind === 'CAPTION') {
      return this.typography.fontSizeVp * 0.86;
    }
    return this.typography.fontSizeVp;
  }

  private resolveBlockLineHeightVp(block: DualColumnRenderBlock): number {
    const baseStep = Math.max(1, this.typography.fontSizeVp * 1.25 * this.typography.lineSpacingMultiplier);
    if (block.kind === 'HEADING') {
      return baseStep * block.fontScale;
    }
    if (block.kind === 'CAPTION') {
      return baseStep * 0.88;
    }
    return baseStep;
  }

  private resolveBlockColorHex(block: DualColumnRenderBlock): string {
    if (block.kind === 'BLOCKQUOTE' || block.kind === 'CAPTION') {
      return this.palette.metaHex;
    }
    return this.palette.textHex;
  }

  private getLineStepVp(): number {
    return Math.max(1, this.typography.fontSizeVp * 1.25 * this.typography.lineSpacingMultiplier);
  }

  private getFontCss(): string {
    return this.typography.fontFamilyCss ?? 'sans-serif';
  }

  private getIllustrationPixelMap(block: DualColumnRenderBlock): image.PixelMap | null {
    if (this.illustrationCache === null || block.imageRelPath.length === 0) {
      return null;
    }
    return this.illustrationCache.getCachedPixelMap(
      block.imageRelPath,
      block.imageWidthVp,
      block.imageHeightVp,
    );
  }

  build() {
    Column() {
      ForEach(this.blocks, (block: DualColumnRenderBlock) => {
        if (block.kind === 'HR') {
          Row() {
            Row()
              .width('44%')
              .height(1)
              .backgroundColor(this.palette.metaHex)
              .opacity(0.45)
          }
          .width('100%')
          .height(this.getLineStepVp())
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        } else if (block.kind === 'IMAGE') {
          Row() {
            if (this.getIllustrationPixelMap(block) !== null) {
              Image(this.getIllustrationPixelMap(block) as image.PixelMap)
                .width(block.imageWidthVp)
                .height(block.imageHeightVp)
                .objectFit(ImageFit.Contain)
                .opacity(isPaletteDark(this.palette) ? 0.88 : 1.0)
                .onClick(() => {
                  if (block.imageRelPath.length > 0) {
                    this.onOpenLightbox(block.imageRelPath, block.imageAltText);
                  }
                })
            } else {
              Column() {
                Text(block.imageAltText.length > 0 ? block.imageAltText : '插图加载中…')
                  .fontSize('12vp')
                  .fontColor(this.palette.metaHex)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.Center)
                  .padding({ left: 8, right: 8 })
              }
              .width(block.imageWidthVp)
              .height(block.imageHeightVp)
              .backgroundColor(isPaletteDark(this.palette) ? 'rgba(255, 255, 255, 0.08)' : 'rgba(0, 0, 0, 0.05)')
              .borderRadius(6)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .margin({
            top: Math.max(2, this.typography.paragraphSpacingVp * 0.35),
            bottom: Math.max(4, this.typography.paragraphSpacingVp * 0.7),
          })
        } else {
          Column() {
            if (!block.hasRichSpans) {
              Text(block.plainText)
                .width('100%')
                .fontSize(`${this.resolveBlockFontSizeVp(block)}vp`)
                .lineHeight(`${this.resolveBlockLineHeightVp(block)}vp`)
                .fontColor(this.resolveBlockColorHex(block))
                .fontFamily(this.getFontCss())
                .fontWeight(block.isBold ? FontWeight.Bold : FontWeight.Normal)
                .letterSpacing(this.typography.letterSpacingVp)
                .textAlign(this.resolveTextAlign(block.align, block.kind === 'TEXT_RUN'))
                .wordBreak(WordBreak.BREAK_WORD)
            } else {
              Text() {
                ForEach(block.spans, (sp: DualColumnTextSpan) => {
                  Span(sp.text)
                    .fontColor(this.resolveBlockColorHex(block))
                    .fontWeight(sp.bold ? FontWeight.Bold : FontWeight.Normal)
                    .fontStyle(sp.italic ? FontStyle.Italic : FontStyle.Normal)
                    .textBackgroundStyle({
                      color: sp.highlightBgHex.length > 0 ? sp.highlightBgHex : Color.Transparent,
                    })
                    .decoration(this.resolveBlockTextDecoration(sp))
                }, (sp: DualColumnTextSpan) => sp.key)
              }
              .width('100%')
              .fontSize(`${this.resolveBlockFontSizeVp(block)}vp`)
              .lineHeight(`${this.resolveBlockLineHeightVp(block)}vp`)
              .fontColor(this.resolveBlockColorHex(block))
              .fontFamily(this.getFontCss())
              .letterSpacing(this.typography.letterSpacingVp)
              .textAlign(this.resolveTextAlign(block.align, block.kind === 'TEXT_RUN'))
              .wordBreak(WordBreak.BREAK_WORD)
            }
          }
          .width('100%')
          .padding(block.kind === 'BLOCKQUOTE' ? { left: 10 } : 0)
          .border(
            block.kind === 'BLOCKQUOTE'
              ? { width: { left: 2.5 }, color: this.palette.metaHex }
              : { width: 0 }
          )
          .margin(
            block.kind === 'HEADING'
              ? {
                  top: Math.max(2, this.typography.paragraphSpacingVp * 0.4),
                  bottom: Math.max(4, this.typography.paragraphSpacingVp * 0.8),
                }
              : block.kind === 'BLOCKQUOTE'
                ? { top: 4, bottom: Math.max(4, this.typography.paragraphSpacingVp * 0.6) }
                : block.kind === 'CAPTION'
                  ? { bottom: Math.max(4, this.typography.paragraphSpacingVp * 0.6) }
                  : 0
          )
        }
      }, (block: DualColumnRenderBlock) => block.key)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .clip(true)
  }
}

/**
 * Unified native declarative ArkUI paged spread view supporting BOTH single-column (`columnCount === 1`,
 * full-width body with NO center-spine gutter shadow) and dual-column (`columnCount === 2`, side-by-side
 * columns with 22vp soft center-spine crease shadow). Zero OffscreenCanvas.
 * Matches `TxtPaginator.computeColumnWidth` and `computeContentHeight` layout bounds 1:1
 * while coalescing plain body paragraphs so each column stays at minimal text node count.
 */
@Component
export struct DualColumnSpreadView {
  @Prop spread: PageSpreadSnapshot | null = null;
  @Prop typography: TypographyConfig = createDefaultTypographyConfig(2);
  @Prop palette: TxtThemePalette = resolveTxtThemePalette('sepia', []);
  @Prop highlightNotes: HighlightNoteRecord[] = [];
  @Prop annotationRevision: number = 0;
  @Prop searchPulseChapter: number = -1;
  @Prop searchPulseStart: number = -1;
  @Prop searchPulseEnd: number = -1;
  @Prop ttsHighlightChapter: number = -1;
  @Prop ttsHighlightStart: number = -1;
  @Prop ttsHighlightEnd: number = -1;
  @Prop illustrationRevision: number = 0;
  illustrationCache: EpubIllustrationPixelMapCache | null = null;
  onOpenLightbox: (relPath: string, altText: string) => void = () => {};

  private cachedSignature: string = '';
  private cachedLeftBlocks: DualColumnRenderBlock[] = [];
  private cachedRightBlocks: DualColumnRenderBlock[] = [];

  private resolveColumnBlocks(colIndex: number): DualColumnRenderBlock[] {
    const curSpread = this.spread;
    if (curSpread === null || curSpread.pages.length === 0) {
      this.cachedSignature = '';
      this.cachedLeftBlocks = [];
      this.cachedRightBlocks = [];
      return [];
    }
    const sig = `${curSpread.chapterIndex}:${curSpread.startPageIndex}:${curSpread.slotKey ?? ''}|${this.typography.fontSizeVp}_${this.typography.lineSpacingMultiplier}_${this.typography.columnCount}_${this.typography.firstLineIndentEm}_${this.typography.paddingHorizontalVp}_${this.typography.columnGutterVp}|${this.palette.wireValue}|${isPaletteDark(this.palette)}|a${this.annotationRevision}|s${this.searchPulseChapter}:${this.searchPulseStart}:${this.searchPulseEnd}|t${this.ttsHighlightChapter}:${this.ttsHighlightStart}:${this.ttsHighlightEnd}|i${this.illustrationRevision}`;
    if (this.cachedSignature !== sig) {
      const ctx: DualColumnAnnotationContext = {
        highlights: this.highlightNotes,
        searchPulseChapter: this.searchPulseChapter,
        searchPulseStart: this.searchPulseStart,
        searchPulseEnd: this.searchPulseEnd,
        ttsHighlightChapter: this.ttsHighlightChapter,
        ttsHighlightStart: this.ttsHighlightStart,
        ttsHighlightEnd: this.ttsHighlightEnd,
        isDark: isPaletteDark(this.palette),
      };
      const leftPage: RenderedPage | null = curSpread.pages.length > 0 ? curSpread.pages[0] : null;
      const rightPage: RenderedPage | null =
        this.typography.columnCount === 2 && curSpread.pages.length > 1 ? curSpread.pages[1] : null;
      this.cachedSignature = sig;
      this.cachedLeftBlocks = buildDualColumnBlocks(leftPage, this.typography, ctx);
      this.cachedRightBlocks = buildDualColumnBlocks(rightPage, this.typography, ctx);
    }
    return colIndex === 0 ? this.cachedLeftBlocks : this.cachedRightBlocks;
  }

  private getFooterBookTitle(): string {
    if (this.spread === null) {
      return '';
    }
    const bt = this.spread.bookTitle;
    if (bt !== undefined && bt.length > 0) {
      return bt;
    }
    return this.spread.chapterTitle;
  }

  private getFooterProgressText(): string {
    if (this.spread === null) {
      return '';
    }
    return `${this.spread.spreadNumber} / ${this.spread.totalSpreads}   ${this.spread.progressPercent}%`;
  }

  private buildCenterSpineGradientColors(): [ResourceColor, number][] {
    const peak = computeCenterSpinePeakAlpha(isPaletteDark(this.palette), this.palette.wireValue);
    const fmt = (a: number): string => `rgba(0, 0, 0, ${Math.max(0, Math.min(1, a)).toFixed(4)})`;
    return [
      [fmt(0), 0.0],
      [fmt(peak * 0.42), 0.28],
      [fmt(peak), 0.48],
      [fmt(peak * 0.32), 0.70],
      [fmt(0), 1.0],
    ];
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        Row() {
          Text(this.spread !== null ? this.spread.chapterTitle : '')
            .width('100%')
            .fontSize('11.5vp')
            .fontColor(this.palette.metaHex)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(this.typography.paddingVerticalVp)
        .alignItems(VerticalAlign.Center)

        if (this.typography.columnCount === 2) {
          Row() {
            DualColumnSingleColumnView({
              blocks: this.resolveColumnBlocks(0),
              typography: this.typography,
              palette: this.palette,
              illustrationRevision: this.illustrationRevision,
              illustrationCache: this.illustrationCache,
              onOpenLightbox: this.onOpenLightbox,
            })
              .layoutWeight(1)
              .height('100%')

            Row()
              .width(resolveSymmetricDualColumnGutter(this.typography.paddingHorizontalVp))
              .height('100%')

            DualColumnSingleColumnView({
              blocks: this.resolveColumnBlocks(1),
              typography: this.typography,
              palette: this.palette,
              illustrationRevision: this.illustrationRevision,
              illustrationCache: this.illustrationCache,
              onOpenLightbox: this.onOpenLightbox,
            })
              .layoutWeight(1)
              .height('100%')
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(VerticalAlign.Top)
        } else {
          DualColumnSingleColumnView({
            blocks: this.resolveColumnBlocks(0),
            typography: this.typography,
            palette: this.palette,
            illustrationRevision: this.illustrationRevision,
            illustrationCache: this.illustrationCache,
            onOpenLightbox: this.onOpenLightbox,
          })
            .width('100%')
            .layoutWeight(1)
        }

        Row() {
          Text(this.getFooterBookTitle())
            .fontSize('11.5vp')
            .fontColor(this.palette.metaHex)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: this.typography.columnCount === 2 ? '55%' : '60%' })

          Text(this.getFooterProgressText())
            .fontSize('11.5vp')
            .fontColor(this.palette.metaHex)
            .maxLines(1)
        }
        .width('100%')
        .height(this.typography.paddingVerticalVp)
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.typography.safeTopVp ?? 0,
        bottom: this.typography.safeBottomVp ?? 0,
        left: this.typography.paddingHorizontalVp,
        right: this.typography.paddingHorizontalVp,
      })

      if (this.typography.columnCount === 2) {
        Row()
          .width(BOOK_SPINE_GUTTER_WIDTH_VP)
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
          .linearGradient({
            angle: 90,
            colors: this.buildCenterSpineGradientColors(),
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bgHex)
  }
}
