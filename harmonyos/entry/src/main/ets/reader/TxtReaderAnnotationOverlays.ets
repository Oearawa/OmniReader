import {
  AnnotationColor,
  HighlightNoteRecord,
  HighlightStyle,
  normalizeHighlightStyle,
  normalizeHighlightTags,
} from 'core_model';
import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  computeSelectionActionBarTopVp,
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
  style: HighlightStyle = 'marker',
  tags: string[] = [],
  contextPrefix: string = '',
  contextSuffix: string = '',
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
    style: normalizeHighlightStyle(style),
    tags: normalizeHighlightTags(tags),
    contextPrefix,
    contextSuffix,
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
  @Prop isDraggingSelection: boolean = false;
  @Prop showRangeControls: boolean = false;
  @Prop showExtendNextPage: boolean = false;
  @Prop creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @Prop editingHighlightTarget: HighlightNoteRecord | null = null;
  @Prop lookupResult: LookupResult | null = null;
  @Prop showTrialShelfDialog: boolean = false;
  @Prop markdownPreview: string = '';

  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @State private activeStyle: HighlightStyle = 'marker';
  @State private overlayHeightVp: number = 0;
  @State private actionBarHeightVp: number = 148;
  private startDragBaseX: number = 0;
  private startDragBaseY: number = 0;
  private endDragBaseX: number = 0;
  private endDragBaseY: number = 0;

  onDismissLongPress: () => void = () => {};
  onDragSelectionHandle: ((isStartHandle: boolean, xVp: number, yVp: number) => void) | null = null;
  onPickHighlightColor: (target: LongPressedParagraphTarget, color: AnnotationColor) => void = () => {};
  onPickHighlightColorWithStyle: ((target: LongPressedParagraphTarget, color: AnnotationColor, style: HighlightStyle) => void) | null = null;
  onStartWriteNote: (target: LongPressedParagraphTarget) => void = () => {};
  onStartLookup: (target: LongPressedParagraphTarget) => void = () => {};
  onCopyQuote: (quoteText: string) => void = () => {};
  onAdjustSelectionRange: (startDelta: number, endDelta: number) => void = () => {};
  onExpandSelectionSentence: () => void = () => {};
  onExpandSelectionParagraph: () => void = () => {};
  onExtendSelectionNextPage: () => void = () => {};
  onDismissCreatingNote: () => void = () => {};
  onConfirmCreatingNote: (target: LongPressedParagraphTarget, noteText: string, color: AnnotationColor) => void = () => {};
  onConfirmCreatingNoteFull: ((target: LongPressedParagraphTarget, noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => void) | null = null;
  onDismissEditingHighlight: () => void = () => {};
  onConfirmEditingHighlight: (target: HighlightNoteRecord, noteText: string, color: AnnotationColor) => void = () => {};
  onConfirmEditingHighlightFull: ((target: HighlightNoteRecord, noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => void) | null = null;
  onDeleteEditingHighlight: ((target: HighlightNoteRecord) => void) | null = null;
  onSaveLookupToNote: (result: LookupResult) => void = () => {};
  onCopyLookupDefinition: (result: LookupResult) => void = () => {};
  onDismissLookup: () => void = () => {};
  onDismissTrialShelf: () => void = () => {};
  onBackWithoutPromote: () => void = () => {};
  onPromoteAndBack: () => void = () => {};
  onCopyMarkdownAgain: (markdown: string) => void = () => {};
  onDismissMarkdownPreview: () => void = () => {};

  private computeActionBarTopVp(): number {
    return computeSelectionActionBarTopVp(
      this.selectionRects,
      this.actionBarHeightVp,
      this.overlayHeightVp,
      this.topSafeAreaVp,
      this.bottomSafeAreaVp,
    );
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.longPressedParagraph !== null) {
        if (this.isDraggingSelection) {
          Stack({ alignContent: Alignment.TopStart }) {
            ForEach(this.selectionRects, (rect: SelectionRectVp, idx: number) => {
              Row()
                .position({ x: rect.leftVp, y: rect.topVp })
                .width(Math.max(4, rect.rightVp - rect.leftVp))
                .height(Math.max(4, rect.bottomVp - rect.topVp))
                .borderRadius(3)
                .backgroundColor(this.isDark ? '#4D64B5F6' : '#4D1B88EE')
                .hitTestBehavior(HitTestMode.None)
            }, (rect: SelectionRectVp, idx: number) => `drag-${idx}-${Math.round(rect.leftVp)}-${Math.round(rect.topVp)}-${Math.round(rect.rightVp)}`)
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
        } else {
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

            if (this.selectionRects.length > 0 && this.onDragSelectionHandle !== null) {
              Column() {
                Row()
                  .width(2)
                  .height(10)
                  .backgroundColor(this.isDark ? '#64B5F6' : '#1B88EE')
                Row()
                  .width(14)
                  .height(14)
                  .borderRadius(7)
                  .backgroundColor(this.isDark ? '#64B5F6' : '#1B88EE')
              }
              .width(40)
              .height(40)
              .justifyContent(FlexAlign.Start)
              .alignItems(HorizontalAlign.Center)
              .position({
                x: this.selectionRects[0].leftVp - 20,
                y: this.selectionRects[0].bottomVp - 8,
              })
              .gesture(
                PanGesture({ fingers: 1, direction: PanDirection.All, distance: 1 })
                  .onActionStart(() => {
                    if (this.selectionRects.length > 0) {
                      const r = this.selectionRects[0];
                      this.startDragBaseX = r.leftVp;
                      this.startDragBaseY = (r.topVp + r.bottomVp) * 0.5;
                    }
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    if (this.onDragSelectionHandle !== null) {
                      this.onDragSelectionHandle(true, this.startDragBaseX + event.offsetX, this.startDragBaseY + event.offsetY);
                    }
                  }),
              )

              Column() {
                Row()
                  .width(2)
                  .height(10)
                  .backgroundColor(this.isDark ? '#64B5F6' : '#1B88EE')
                Row()
                  .width(14)
                  .height(14)
                  .borderRadius(7)
                  .backgroundColor(this.isDark ? '#64B5F6' : '#1B88EE')
              }
              .width(40)
              .height(40)
              .justifyContent(FlexAlign.Start)
              .alignItems(HorizontalAlign.Center)
              .position({
                x: this.selectionRects[this.selectionRects.length - 1].rightVp - 20,
                y: this.selectionRects[this.selectionRects.length - 1].bottomVp - 8,
              })
              .gesture(
                PanGesture({ fingers: 1, direction: PanDirection.All, distance: 1 })
                  .onActionStart(() => {
                    if (this.selectionRects.length > 0) {
                      const r = this.selectionRects[this.selectionRects.length - 1];
                      this.endDragBaseX = r.rightVp;
                      this.endDragBaseY = (r.topVp + r.bottomVp) * 0.5;
                    }
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    if (this.onDragSelectionHandle !== null) {
                      this.onDragSelectionHandle(false, this.endDragBaseX + event.offsetX, this.endDragBaseY + event.offsetY);
                    }
                  }),
              )
            }

            Column() {
              WeReadSelectionActionBar({
                isDark: this.isDark,
                selectedStyleWire: this.activeStyle,
                showRangeControls: this.showRangeControls,
                showExtendNextPage: this.showExtendNextPage,
                selectedCharCount: this.longPressedParagraph.quoteText.length,
                onPickStyle: (style: HighlightStyle) => {
                  this.activeStyle = style;
                },
                onPickColor: (color: AnnotationColor) => {
                  const target = this.longPressedParagraph;
                  if (target !== null) {
                    if (this.onPickHighlightColorWithStyle !== null) {
                      this.onPickHighlightColorWithStyle(target, color, this.activeStyle);
                    } else {
                      this.onPickHighlightColor(target, color);
                    }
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
                onExtendNextPage: () => { this.onExtendSelectionNextPage(); },
              })
            }
            .width('92%')
            .constraintSize({ maxWidth: 356 })
            .margin({ top: this.computeActionBarTopVp() })
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const h: number = Number(newArea.height);
              if (h > 0 && Math.abs(h - this.actionBarHeightVp) > 1) {
                this.actionBarHeightVp = h;
              }
            })
          }
          .width('100%')
          .height('100%')
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            const h: number = Number(newArea.height);
            if (h > 0 && Math.abs(h - this.overlayHeightVp) > 1) {
              this.overlayHeightVp = h;
            }
          })
        }
      }

      if (this.creatingNoteTarget !== null) {
        WeReadAnnotationNoteDialog({
          isDark: this.isDark,
          quoteText: this.creatingNoteTarget.quoteText,
          initialNoteText: '',
          initialColorWire: 'yellow',
          initialStyleWire: this.activeStyle,
          onDismiss: () => {
            this.onDismissCreatingNote();
          },
          onConfirm: (noteText: string, color: AnnotationColor) => {
            const target = this.creatingNoteTarget;
            if (target !== null) {
              this.onConfirmCreatingNote(target, noteText, color);
            }
          },
          onConfirmFull: (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
            this.activeStyle = style;
            const target = this.creatingNoteTarget;
            if (target !== null) {
              if (this.onConfirmCreatingNoteFull !== null) {
                this.onConfirmCreatingNoteFull(target, noteText, color, style, tags);
              } else {
                this.onConfirmCreatingNote(target, noteText, color);
              }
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
          initialStyleWire: normalizeHighlightStyle(this.editingHighlightTarget.style),
          initialTags: this.editingHighlightTarget.tags ?? [],
          showDelete: this.onDeleteEditingHighlight !== null,
          onDismiss: () => {
            this.onDismissEditingHighlight();
          },
          onConfirm: (noteText: string, color: AnnotationColor) => {
            const target = this.editingHighlightTarget;
            if (target !== null) {
              this.onConfirmEditingHighlight(target, noteText, color);
            }
          },
          onConfirmFull: (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
            this.activeStyle = style;
            const target = this.editingHighlightTarget;
            if (target !== null) {
              if (this.onConfirmEditingHighlightFull !== null) {
                this.onConfirmEditingHighlightFull(target, noteText, color, style, tags);
              } else {
                this.onConfirmEditingHighlight(target, noteText, color);
              }
            }
          },
          onDelete: () => {
            const target = this.editingHighlightTarget;
            if (target !== null && this.onDeleteEditingHighlight !== null) {
              this.onDeleteEditingHighlight(target);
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
