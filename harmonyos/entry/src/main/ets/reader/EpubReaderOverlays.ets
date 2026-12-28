import { AnnotationColor, EpubFootnoteEntry, HighlightNoteRecord, HighlightStyle, normalizeHighlightStyle } from 'core_model';
import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { LookupResult } from './ReaderLookupService';
import {
  LongPressedParagraphTarget,
  SelectionRectVp,
  computeSelectionActionBarTopVp,
} from './ReaderAnnotationSupport';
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
  @Prop isDraggingSelection: boolean = false;
  @Prop showRangeControls: boolean = false;
  @Prop showExtendNextPage: boolean = false;
  @Prop activeFootnote: EpubFootnoteEntry | null = null;
  @Prop activeFootnotePopup: EpubFootnoteEntry | null = null;
  @Prop showFootnoteJumpAction: boolean = false;
  @Prop creatingNoteTarget: LongPressedParagraphTarget | null = null;
  @Prop editingHighlightTarget: HighlightNoteRecord | null = null;
  @Prop lookupResult: LookupResult | null = null;
  @Prop lightboxImageRelPath: string = '';
  @Prop lightboxImageAltText: string = '';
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
  onPickHighlightColor: (color: AnnotationColor) => void = () => {};
  onPickHighlightColorWithStyle: ((color: AnnotationColor, style: HighlightStyle) => void) | null = null;
  onOpenWriteNote: () => void = () => {};
  onLookupLongPress: () => void = () => {};
  onOpenFootnote: () => void = () => {};
  onDismissFootnote: () => void = () => {};
  onJumpToFootnoteSource: () => void = () => {};
  onCopyLongPress: () => void = () => {};
  onAdjustSelectionRange: (startDelta: number, endDelta: number) => void = () => {};
  onExpandSelectionSentence: () => void = () => {};
  onExpandSelectionParagraph: () => void = () => {};
  onExtendSelectionNextPage: () => void = () => {};
  onDismissCreatingNote: () => void = () => {};
  onConfirmCreatingNote: (noteText: string, color: AnnotationColor) => void = () => {};
  onConfirmCreatingNoteFull: ((noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => void) | null = null;
  onDismissEditingHighlight: () => void = () => {};
  onConfirmEditingHighlight: (noteText: string, color: AnnotationColor) => void = () => {};
  onConfirmEditingHighlightFull: ((noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => void) | null = null;
  onDeleteEditingHighlight: ((target: HighlightNoteRecord) => void) | null = null;
  onSaveLookupToNote: () => void = () => {};
  onCopyLookupDefinition: () => void = () => {};
  onDismissLookup: () => void = () => {};
  onDismissLightbox: () => void = () => {};
  onCopyMarkdown: () => void = () => {};
  onDismissMarkdown: () => void = () => {};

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
                showFootnote: this.activeFootnote !== null,
                showRangeControls: this.showRangeControls,
                showExtendNextPage: this.showExtendNextPage,
                selectedCharCount: this.longPressedParagraph.quoteText.length,
                onPickStyle: (style: HighlightStyle) => {
                  this.activeStyle = style;
                },
                onPickColor: (color: AnnotationColor) => {
                  if (this.onPickHighlightColorWithStyle !== null) {
                    this.onPickHighlightColorWithStyle(color, this.activeStyle);
                  } else {
                    this.onPickHighlightColor(color);
                  }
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
            this.onConfirmCreatingNote(noteText, color);
          },
          onConfirmFull: (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
            this.activeStyle = style;
            if (this.onConfirmCreatingNoteFull !== null) {
              this.onConfirmCreatingNoteFull(noteText, color, style, tags);
            } else {
              this.onConfirmCreatingNote(noteText, color);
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
            this.onConfirmEditingHighlight(noteText, color);
          },
          onConfirmFull: (noteText: string, color: AnnotationColor, style: HighlightStyle, tags: string[]) => {
            this.activeStyle = style;
            if (this.onConfirmEditingHighlightFull !== null) {
              this.onConfirmEditingHighlightFull(noteText, color, style, tags);
            } else {
              this.onConfirmEditingHighlight(noteText, color);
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
