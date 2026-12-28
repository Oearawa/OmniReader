import {
  AnnotationColor,
  HighlightNoteRecord,
  normalizeAnnotationColor,
  normalizeHighlightTags,
} from 'core_model';
import {
  APP_THEME_STORAGE_KEY,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import {
  APP_IS_DARK_STORAGE_KEY,
  WeReadPalette,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import { BOTTOM_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';

interface QuoteCardThemeOption {
  id: string;
  label: string;
  bgHex: string;
  borderHex: string;
  primaryTextHex: string;
  secondaryTextHex: string;
  thoughtBgHex: string;
}

const QUOTE_CARD_THEMES: QuoteCardThemeOption[] = [
  {
    id: 'paper',
    label: '宣纸',
    bgHex: '#FAF6EE',
    borderHex: '#E7DEC9',
    primaryTextHex: '#2B2620',
    secondaryTextHex: '#7B7062',
    thoughtBgHex: '#F1E9D8',
  },
  {
    id: 'ink',
    label: '暗夜',
    bgHex: '#181A1F',
    borderHex: '#2D313B',
    primaryTextHex: '#EAECEF',
    secondaryTextHex: '#939AA8',
    thoughtBgHex: '#232730',
  },
  {
    id: 'celadon',
    label: '青瓷',
    bgHex: '#EDF5F0',
    borderHex: '#CDE1D4',
    primaryTextHex: '#1E3228',
    secondaryTextHex: '#5D786A',
    thoughtBgHex: '#DFECE4',
  },
  {
    id: 'amber',
    label: '琥珀',
    bgHex: '#FDF2E9',
    borderHex: '#F2D7C0',
    primaryTextHex: '#3A2618',
    secondaryTextHex: '#8C6950',
    thoughtBgHex: '#F6E4D4',
  },
];

function resolveQuoteAccentHex(color: AnnotationColor | string): string {
  const norm = normalizeAnnotationColor(color);
  if (norm === 'blue') { return '#4F93E8'; }
  if (norm === 'green') { return '#4CAF7D'; }
  if (norm === 'pink') { return '#E66D8E'; }
  if (norm === 'purple') { return '#9C7CF4'; }
  return '#E5A932';
}

export function formatQuoteShareText(
  note: HighlightNoteRecord,
  bookTitle: string,
  bookAuthor: string,
): string {
  let out = `「${note.quoteText.trim()}」`;
  const thought = note.noteText.trim();
  if (thought.length > 0) {
    out += `\n\n想法：${thought}`;
  }
  const tags = normalizeHighlightTags(note.tags);
  if (tags.length > 0) {
    out += `\n${tags.map((t: string) => `#${t}`).join(' ')}`;
  }
  const titleText = bookTitle.trim().length > 0 ? bookTitle.trim() : '未命名书籍';
  out += `\n\n——《${titleText}》`;
  if (bookAuthor.trim().length > 0) {
    out += ` · ${bookAuthor.trim()}`;
  }
  if (note.chapterTitle.trim().length > 0) {
    out += ` · ${note.chapterTitle.trim()}`;
  }
  return out;
}

@Component
export struct NoteQuoteCardSheet {
  @Prop note: HighlightNoteRecord = {
    id: '',
    bookId: '',
    bookFingerprint: '',
    chapterIndex: 0,
    chapterTitle: '',
    startCharOffset: 0,
    endCharOffset: 0,
    cfiRange: null,
    quoteText: '',
    noteText: '',
    color: 'yellow',
    createdAt: 0,
    updatedAt: 0,
    deleted: false,
  };
  @Prop bookTitle: string = '';
  @Prop bookAuthor: string = '';
  onCopyShareText: (shareText: string) => void = () => {};
  onDismiss: () => void = () => {};

  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;
  @StorageProp(APP_THEME_STORAGE_KEY) appThemeId: string = 'paper';
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @State private selectedThemeIdx: number = 0;
  @State private copiedHint: string = '';

  private pal(): WeReadPalette {
    return omniToWeReadPalette(resolveOmniSurfacePalette(this.appIsDark, this.appThemeId));
  }

  private currentTheme(): QuoteCardThemeOption {
    return QUOTE_CARD_THEMES[this.selectedThemeIdx] ?? QUOTE_CARD_THEMES[0];
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#59000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.pal().hairline)

        Row() {
          Text('金句卡片')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal().primaryText)
            .layoutWeight(1)
          Text('关闭')
            .fontSize(13)
            .fontColor(this.pal().secondaryText)
            .padding({ left: 8, right: 4, top: 4, bottom: 4 })
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')

        // 卡片预览区
        Column({ space: 12 }) {
          Text('“')
            .fontSize(34)
            .fontColor(resolveQuoteAccentHex(this.note.color))
            .width('100%')
            .lineHeight(30)

          Row({ space: 10 }) {
            Row()
              .width(3)
              .height(46)
              .borderRadius(1.5)
              .backgroundColor(resolveQuoteAccentHex(this.note.color))
            Text(this.note.quoteText.trim())
              .fontSize(15)
              .lineHeight(24)
              .fontColor(this.currentTheme().primaryTextHex)
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          if (this.note.noteText.trim().length > 0) {
            Column() {
              Text(`想法：${this.note.noteText.trim()}`)
                .fontSize(13)
                .lineHeight(20)
                .fontColor(this.currentTheme().primaryTextHex)
                .width('100%')
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(10)
            .backgroundColor(this.currentTheme().thoughtBgHex)
          }

          if (normalizeHighlightTags(this.note.tags).length > 0) {
            Row({ space: 8 }) {
              ForEach(normalizeHighlightTags(this.note.tags), (tag: string) => {
                Text(`#${tag}`)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(resolveQuoteAccentHex(this.note.color))
              }, (tag: string) => tag)
            }
            .width('100%')
          }

          Divider()
            .strokeWidth(0.8)
            .color(this.currentTheme().borderHex)

          Row() {
            Column({ space: 2 }) {
              Text(
                this.bookAuthor.trim().length > 0
                  ? `《${this.bookTitle}》 · ${this.bookAuthor}`
                  : `《${this.bookTitle}》`
              )
                .fontSize(12)
                .fontColor(this.currentTheme().secondaryTextHex)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.note.chapterTitle.trim().length > 0) {
                Text(this.note.chapterTitle.trim())
                  .fontSize(11)
                  .fontColor(this.currentTheme().secondaryTextHex)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text('境阅')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.currentTheme().secondaryTextHex)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 18, bottom: 18 })
        .backgroundColor(this.currentTheme().bgHex)
        .borderRadius(16)
        .border({ width: 1, color: this.currentTheme().borderHex })

        // 模板切换条
        Row({ space: 8 }) {
          Text('风格')
            .fontSize(12)
            .fontColor(this.pal().secondaryText)
          ForEach(QUOTE_CARD_THEMES, (opt: QuoteCardThemeOption, idx: number) => {
            Text(opt.label)
              .fontSize(12)
              .fontWeight(this.selectedThemeIdx === idx ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.selectedThemeIdx === idx ? this.pal().accent : this.pal().secondaryText)
              .backgroundColor(this.selectedThemeIdx === idx ? weReadAccentSoftBg(this.pal()) : this.pal().controlBg)
              .borderRadius(10)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .onClick(() => {
                this.selectedThemeIdx = idx;
              })
          }, (opt: QuoteCardThemeOption) => opt.id)
        }
        .width('100%')

        if (this.copiedHint.length > 0) {
          Text(this.copiedHint)
            .fontSize(12)
            .fontColor(this.pal().accent)
            .width('100%')
        }

        Row({ space: 10 }) {
          Button('复制金句文案')
            .type(ButtonType.Normal)
            .layoutWeight(1)
            .height(40)
            .borderRadius(20)
            .backgroundColor(this.pal().accent)
            .fontColor('#FFFFFF')
            .fontSize(14)
            .onClick(() => {
              const shareText = formatQuoteShareText(this.note, this.bookTitle, this.bookAuthor);
              this.onCopyShareText(shareText);
              this.copiedHint = '已复制金句文案到剪贴板';
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 12, bottom: Math.max(18, this.bottomSafeAreaVp + 12) })
      .backgroundColor(this.pal().surface)
      .borderRadius({ topLeft: 22, topRight: 22 })
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: -4 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}
