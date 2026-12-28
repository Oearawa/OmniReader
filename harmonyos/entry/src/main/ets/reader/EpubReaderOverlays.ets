import { AnnotationColor, EpubFootnoteEntry, HighlightNoteRecord } from 'core_model';
import { LookupResult } from './ReaderLookupService';
import { LongPressedParagraphTarget, SelectionRectVp } from './ReaderAnnotationSupport';
import {
  WeReadAnnotationNoteDialog,
  WeReadLookupSheet,
  WeReadMarkdownPreviewDialog,
  WeReadSelectionActionBar,
} from './WeReadReaderHud';
import { EpubIllustrationLightbox } from './EpubIllustrationLightbox';

@Component
export struct EpubReaderAuxOverlays {
  @Prop isDark: boolean = false;
  @Prop topSafeAreaVp: number = 0;
  @Prop extractedDir: string = '';
  @Prop longPressedParagraph: LongPressedParagraphTarget | null = null;
  @Prop selectionRects: SelectionRectVp[] = [];
  @Prop showRangeControls: boolean = false;
  @Prop activeFootnote: EpubFootnoteEntry | null = null;
  @Prop activeFootnotePopup: EpubFootnoteEntry | null = null;
  @Prop showFootnoteJumpAction: boolean = false;
  @Prop creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @Prop editingHighlightTarget: HighlightNoteRecord | null = null;
  @Prop lookupResult: LookupResult | null = null;
  @Prop lightboxImageRelPath: string = '';
  @Prop lightboxImageAltText: string = '';
  @Prop markdownPreview: string = '';

  onDismissLongPress: () => void = () => {};
  onPickHighlightColor: (color: AnnotationColor) => void = () => {};
  onOpenWriteNote: () => void = () => {};
  onLookupLongPress: () => void = () => {};
  onOpenFootnote: () => void = () => {};
  onDismissFootnote: () => void = () => {};
  onJumpToFootnoteSource: () => void = () => {};
  onCopyLongPress: () => void = () => {};
  onAdjustSelectionRange: (startDelta: number, endDelta: number) => void = () => {};
  onExpandSelectionSentence: () => void = () => {};
  onExpandSelectionParagraph: () => void = () => {};
  onDismissCreatingNote: () => void = () => {};
  onConfirmCreatingNote: (noteText: string, color: AnnotationColor) => void = () => {};
  onDismissEditingHighlight: () => void = () => {};
  onConfirmEditingHighlight: (noteText: string, color: AnnotationColor) => void = () => {};
  onSaveLookupToNote: () => void = () => {};
  onCopyLookupDefinition: () => void = () => {};
  onDismissLookup: () => void = () => {};
  onDismissLightbox: () => void = () => {};
  onCopyMarkdown: () => void = () => {};
  onDismissMarkdown: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.longPressedParagraph !== null) {
        Stack({ alignContent: Alignment.Top }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .onClick(() => {
              this.onDismissLongPress();
            })

          ForEach(this.selectionRects, (rect: SelectionRectVp, idx: number) => {
            Row()
              .position({ x: rect.leftVp, y: rect.topVp })
              .width(Math.max(4, rect.rightVp - rect.leftVp))
              .height(Math.max(4, rect.bottomVp - rect.topVp))
              .borderRadius(3)
              .backgroundColor(this.isDark ? '#4D64B5F6' : '#4D1B88EE')
              .hitTestBehavior(HitTestMode.None)
          }, (rect: SelectionRectVp, idx: number) => `${idx}-${Math.round(rect.leftVp)}-${Math.round(rect.topVp)}-${Math.round(rect.rightVp)}`)

          WeReadSelectionActionBar({
            isDark: this.isDark,
            showFootnote: this.activeFootnote !== null,
            showRangeControls: this.showRangeControls,
            selectedCharCount: this.longPressedParagraph.quoteText.length,
            onPickColor: (color: AnnotationColor) => {
              this.onPickHighlightColor(color);
            },
            onWriteNote: () => {
              this.onOpenWriteNote();
            },
            onLookup: () => {
              this.onLookupLongPress();
            },
            onOpenFootnote: () => {
              this.onOpenFootnote();
            },
            onCopyQuote: () => {
              this.onCopyLongPress();
            },
            onDismiss: () => {
              this.onDismissLongPress();
            },
            onExpandStart: () => { this.onAdjustSelectionRange(-1, 0); },
            onShrinkStart: () => { this.onAdjustSelectionRange(1, 0); },
            onShrinkEnd: () => { this.onAdjustSelectionRange(0, -1); },
            onExpandEnd: () => { this.onAdjustSelectionRange(0, 1); },
            onSelectSentence: () => { this.onExpandSelectionSentence(); },
            onSelectParagraph: () => { this.onExpandSelectionParagraph(); },
          })
            .margin({ top: this.topSafeAreaVp + 72 })
        }
        .width('100%')
        .height('100%')
      }

      if (this.creatingNoteTarget !== null) {
        WeReadAnnotationNoteDialog({
          isDark: this.isDark,
          quoteText: this.creatingNoteTarget.quoteText,
          initialNoteText: '',
          initialColorWire: 'yellow',
          onDismiss: () => {
            this.onDismissCreatingNote();
          },
          onConfirm: (noteText: string, color: AnnotationColor) => {
            this.onConfirmCreatingNote(noteText, color);
          },
        })
      }

      if (this.editingHighlightTarget !== null) {
        WeReadAnnotationNoteDialog({
          isDark: this.isDark,
          quoteText: this.editingHighlightTarget.quoteText,
          initialNoteText: this.editingHighlightTarget.noteText,
          initialColorWire: this.editingHighlightTarget.color,
          onDismiss: () => {
            this.onDismissEditingHighlight();
          },
          onConfirm: (noteText: string, color: AnnotationColor) => {
            this.onConfirmEditingHighlight(noteText, color);
          },
        })
      }

      if (this.lookupResult !== null) {
        WeReadLookupSheet({
          isDark: this.isDark,
          result: this.lookupResult,
          onSaveToNote: () => {
            this.onSaveLookupToNote();
          },
          onCopyDefinition: () => {
            this.onCopyLookupDefinition();
          },
          onDismiss: () => {
            this.onDismissLookup();
          },
        })
      }

      if (this.lightboxImageRelPath.length > 0) {
        EpubIllustrationLightbox({
          relPath: this.lightboxImageRelPath,
          altText: this.lightboxImageAltText,
          extractedDir: this.extractedDir,
          onDismiss: () => {
            this.onDismissLightbox();
          },
        })
      }

      if (this.activeFootnotePopup !== null) {
        ReaderFootnotePopup({
          label: this.activeFootnotePopup.label,
          content: this.activeFootnotePopup.content,
          isDark: this.isDark,
          showJumpAction: this.showFootnoteJumpAction,
          onJumpToSource: () => {
            this.onJumpToFootnoteSource();
          },
          onDismiss: () => {
            this.onDismissFootnote();
          },
        })
      }

      if (this.markdownPreview.length > 0) {
        WeReadMarkdownPreviewDialog({
          isDark: this.isDark,
          markdownText: this.markdownPreview,
          onCopyAgain: () => {
            this.onCopyMarkdown();
          },
          onDismiss: () => {
            this.onDismissMarkdown();
          },
        })
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

@Component
export struct ReaderFootnotePopup {
  @Prop label: string = '注 1';
  @Prop content: string = '';
  @Prop isDark: boolean = false;
  @Prop showJumpAction: boolean = false;
  onJumpToSource: () => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Column() {
      Column({ space: 10 }) {
        Text(this.label)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isDark ? '#E8E6E1' : '#1F2329')
          .width('100%')

        Text(this.content)
          .fontSize(14)
          .lineHeight(22)
          .fontColor(this.isDark ? '#C5C8CE' : '#42474F')
          .width('100%')

        Row({ space: 10 }) {
          if (this.showJumpAction) {
            Button('跳转原文')
              .layoutWeight(1)
              .height(36)
              .fontSize(13)
              .fontColor('#1A82D2')
              .backgroundColor(this.isDark ? '#2B3038' : '#F2F0EB')
              .onClick(() => {
                this.onJumpToSource();
                this.onDismiss();
              })
          }
          Button('关闭')
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor('#1A82D2')
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('86%')
      .constraintSize({ maxWidth: 380 })
      .padding(18)
      .backgroundColor(this.isDark ? '#1F2227' : '#FCFBF8')
      .borderRadius(14)
      .shadow({ radius: 20, color: '#33000000', offsetX: 0, offsetY: 6 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.onDismiss();
    })
  }
}
