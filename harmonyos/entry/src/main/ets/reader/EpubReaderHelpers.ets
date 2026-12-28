import {
  AnnotationColor,
  HighlightNoteRecord,
  HighlightStyle,
  normalizeHighlightStyle,
  normalizeHighlightTags,
} from 'core_model';
import {
  EpubTocItem,
  buildEpubCfi,
} from 'engine_reader';
import { LongPressedParagraphTarget } from './ReaderAnnotationSupport';
import { ReaderHudTocItem } from './WeReadReaderHud';

export function buildEpubSpineTitles(
  spineLength: number,
  tocItems: EpubTocItem[],
): string[] {
  const spineLen = spineLength > 0 ? spineLength : Math.max(1, tocItems.length);
  const titles: string[] = [];
  for (let i = 0; i < spineLen; i++) {
    titles.push('');
  }
  for (let i = 0; i < tocItems.length; i++) {
    const toc = tocItems[i];
    if (toc.spineIndex >= 0 && toc.spineIndex < spineLen && titles[toc.spineIndex].length === 0) {
      titles[toc.spineIndex] = toc.title;
    }
  }
  for (let i = 0; i < spineLen; i++) {
    if (titles[i].length === 0) {
      titles[i] = i === 0 ? '封面' : `第 ${i + 1} 节`;
    }
  }
  return titles;
}

export function buildEpubHudTocItems(
  tocItems: EpubTocItem[],
  currentSpineIndex: number,
): ReaderHudTocItem[] {
  const out: ReaderHudTocItem[] = [];
  for (let i = 0; i < tocItems.length; i++) {
    const item = tocItems[i];
    out.push({
      id: `${i}_${item.spineIndex}_${item.fragment ?? ''}`,
      title: item.title,
      isCurrent: item.spineIndex === currentSpineIndex,
    });
  }
  return out;
}

export function buildEpubHighlightRecord(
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
    cfiRange: buildEpubCfi(target.chapterIndex, [4, 2], target.startCharOffset),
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
