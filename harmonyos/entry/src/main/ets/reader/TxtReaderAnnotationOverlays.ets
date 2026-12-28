import {
  AnnotationColor,
  HighlightNoteRecord,
} from 'core_model';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  copyTextToPasteboard,
} from './ReaderAnnotationSupport';
import { LookupResult } from './ReaderLookupService';
import {
  WeReadAnnotationNoteDialog,
  WeReadLookupSheet,
  WeReadMarkdownPreviewDialog,
  WeReadSelectionActionBar,
} from './WeReadReaderHud';

export function buildTxtHighlightRecord(
  bookId: string,
  bookFingerprint: string,
  target: LongPressedParagraphTarget,
  noteText: string,
  color: AnnotationColor,
  now: number,
): HighlightNoteRecord {
  return {
    id: `hl-${target.chapterIndex}-${target.startCharOffset}-${now}`,
    bookId,
    bookFingerprint,
    chapterIndex: target.chapterIndex,
    chapterTitle: target.chapterTitle,
    startCharOffset: target.startCharOffset,
    endCharOffset: target.endCharOffset,
    cfiRange: null,
    quoteText: target.quoteText,
    noteText,
    color,
    createdAt: now,
    updatedAt: now,
    deleted: false,
  };
}

@Component
export struct TxtReaderAnnotationOverlays {
  @Prop isDark: boolean = false;
  @Prop topSafeAreaVp: number = 0;
  @Prop bookTitle: string = '';
  @Prop longPressedParagraph: LongPressedParagraphTarget | null = null;
  @Prop selectionRects: SelectionRectVp[] = [];
  @Prop showRangeControls: boolean = false;
  @Prop creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @Prop editingHighlightTarget: HighlightNoteRecord | null = null;
  @Prop lookupResult: LookupResult | null = null;
  @Prop showTrialShelfDialog: boolean = false;
  @Prop markdownPreview: string = '';

  onDismissLongPress: () => void = () => {};
  onPickHighlightColor: (target: LongPressedParagraphTarget, color: AnnotationColor) => void = () => {};
  onStartWriteNote: (target: LongPressedParagraphTarget) => void = () => {};
  onStartLookup: (target: LongPressedParagraphTarget) => void = () => {};
  onCopyQuote: (quoteText: string) => void = () => {};
  onAdjustSelectionRange: (startDelta: number, endDelta: number) => void = () => {};
  onExpandSelectionSentence: () => void = () => {};
  onExpandSelectionParagraph: () => void = () => {};
  onDismissCreatingNote: () => void = () => {};
  onConfirmCreatingNote: (target: LongPressedParagraphTarget, noteText: string, color: AnnotationColor) => void = () => {};
  onDismissEditingHighlight: () => void = () => {};
  onConfirmEditingHighlight: (target: HighlightNoteRecord, noteText: string, color: AnnotationColor) => void = () => {};
  onSaveLookupToNote: (result: LookupResult) => void = () => {};
  onCopyLookupDefinition: (result: LookupResult) => void = () => {};
  onDismissLookup: () => void = () => {};
  onDismissTrialShelf: () => void = () => {};
  onBackWithoutPromote: () => void = () => {};
  onPromoteAndBack: () => void = () => {};
  onCopyMarkdownAgain: (markdown: string) => void = () => {};
  onDismissMarkdownPreview: () => void = () => {};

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
            showRangeControls: this.showRangeControls,
            selectedCharCount: this.longPressedParagraph.quoteText.length,
            onPickColor: (color: AnnotationColor) => {
              const target = this.longPressedParagraph;
              if (target !== null) {
                this.onPickHighlightColor(target, color);
              }
            },
            onWriteNote: () => {
              const target = this.longPressedParagraph;
              if (target !== null) {
                this.onStartWriteNote(target);
              }
            },
            onLookup: () => {
              const target = this.longPressedParagraph;
              if (target !== null) {
                this.onStartLookup(target);
              }
            },
            onCopyQuote: () => {
              const target = this.longPressedParagraph;
              if (target !== null) {
                copyTextToPasteboard(target.quoteText);
                this.onCopyQuote(target.quoteText);
              } else {
                this.onDismissLongPress();
              }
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
            const target = this.creatingNoteTarget;
            if (target !== null) {
              this.onConfirmCreatingNote(target, noteText, color);
            }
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
            const target = this.editingHighlightTarget;
            if (target !== null) {
              this.onConfirmEditingHighlight(target, noteText, color);
            }
          },
        })
      }

      if (this.lookupResult !== null) {
        WeReadLookupSheet({
          isDark: this.isDark,
          result: this.lookupResult,
          onSaveToNote: () => {
            const res = this.lookupResult;
            if (res !== null) {
              this.onSaveLookupToNote(res);
            }
          },
          onCopyDefinition: () => {
            const res = this.lookupResult;
            if (res !== null) {
              copyTextToPasteboard(res.summary);
              this.onCopyLookupDefinition(res);
            }
          },
          onDismiss: () => {
            this.onDismissLookup();
          },
        })
      }

      if (this.showTrialShelfDialog) {
        Column() {
          Column({ space: 14 }) {
            Text('加入书架')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor('#18191C')
            Text(`是否将《${this.bookTitle}》加入书架，方便下次继续阅读？`)
              .fontSize(14)
              .fontColor('#4E535C')
              .lineHeight(20)
            Row({ space: 12 }) {
              Button('暂不加入')
                .layoutWeight(1)
                .height(38)
                .fontSize(14)
                .fontColor('#666B75')
                .backgroundColor('#F2F3F5')
                .borderRadius(19)
                .onClick(() => {
                  this.onBackWithoutPromote();
                })
              Button('加入书架')
                .layoutWeight(1)
                .height(38)
                .fontSize(14)
                .fontColor('#FFFFFF')
                .backgroundColor('#1B88EE')
                .borderRadius(19)
                .onClick(() => {
                  this.onPromoteAndBack();
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 340 })
          .padding(20)
          .backgroundColor('#FFFFFF')
          .borderRadius(18)
          .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
          .onClick(() => {})
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.onDismissTrialShelf();
        })
      }

      if (this.markdownPreview.length > 0) {
        WeReadMarkdownPreviewDialog({
          isDark: this.isDark,
          markdownText: this.markdownPreview,
          onCopyAgain: () => {
            copyTextToPasteboard(this.markdownPreview);
            this.onCopyMarkdownAgain(this.markdownPreview);
          },
          onDismiss: () => {
            this.onDismissMarkdownPreview();
          },
        })
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
