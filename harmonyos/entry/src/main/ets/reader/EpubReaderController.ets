import {
  AppStatePersistenceCoordinator,
  Book,
  BookBookmarkRecord,
  ChineseConversionMode,
  HighlightNoteRecord,
  HighlightRecord,
  ReplaceRuleContext,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
  convertChineseScript,
  sanitizeChineseConversionMode,
} from 'core_model';
import { EpubTocItem } from 'engine_reader';
import { ReaderHudTocItem } from './WeReadReaderHud';

export type EpubTextTransform = (raw: string) => string;

export interface EpubAnnotationLoadOutcome {
  accepted: boolean;
  bookmarks: BookBookmarkRecord[];
  highlightNotes: HighlightNoteRecord[];
  legacyHighlights: HighlightRecord[];
}

export interface EpubReplaceTransformPair {
  revisionKey: number;
  contentTransform: EpubTextTransform | null;
  titleTransform: EpubTextTransform | null;
}

/**
 * Pure ArkTS coordinator for [EpubReaderView], isolating session generation
 * race guards, annotation loading, replace-rule transform construction, and
 * HUD TOC/highlight projection from declarative UI layout code.
 */
export class EpubReaderController {
  private sessionGeneration: number = 1;
  private disposed: boolean = false;

  currentGeneration(): number {
    return this.sessionGeneration;
  }

  nextSessionGeneration(): number {
    this.sessionGeneration += 1;
    return this.sessionGeneration;
  }

  isSessionValid(expectedGen: number): boolean {
    return !this.disposed && this.sessionGeneration === expectedGen;
  }

  dispose(): void {
    this.disposed = true;
    this.sessionGeneration += 1;
  }

  resetForBookSwitch(): number {
    this.disposed = false;
    return this.nextSessionGeneration();
  }

  toLegacyHighlights(notes: HighlightNoteRecord[]): HighlightRecord[] {
    const out: HighlightRecord[] = [];
    for (let i = 0; i < notes.length; i++) {
      const hl = notes[i];
      if (!hl.deleted && hl.cfiRange !== undefined && hl.cfiRange !== null && hl.cfiRange.length > 0) {
        out.push({
          id: hl.id,
          createdAt: hl.createdAt,
          color: hl.color,
          quote: hl.quoteText,
          note: hl.noteText.length > 0 ? hl.noteText : null,
          locator: {
            format: 'EPUB',
            progressRatio: 0,
            chapterIndex: hl.chapterIndex,
            chapterTitle: hl.chapterTitle,
            charOffset: hl.startCharOffset,
            epubCfi: hl.cfiRange,
          },
        });
      }
    }
    return out;
  }

  async loadAnnotations(
    coordinator: AppStatePersistenceCoordinator | null,
    bookId: string,
    expectedGen: number,
  ): Promise<EpubAnnotationLoadOutcome> {
    if (coordinator === null || !this.isSessionValid(expectedGen)) {
      return {
        accepted: false,
        bookmarks: [],
        highlightNotes: [],
        legacyHighlights: [],
      };
    }
    const loadedBm = await coordinator.loadBookmarks(bookId);
    const loadedHl = await coordinator.loadHighlights(bookId);
    if (!this.isSessionValid(expectedGen)) {
      return {
        accepted: false,
        bookmarks: [],
        highlightNotes: [],
        legacyHighlights: [],
      };
    }
    return {
      accepted: true,
      bookmarks: loadedBm,
      highlightNotes: loadedHl,
      legacyHighlights: this.toLegacyHighlights(loadedHl),
    };
  }

  buildReplaceRuleTransforms(
    book: Book,
    replaceRules: ReplaceRuleRecord[],
    revision: number,
    bookReplaceEnabled: boolean,
    chineseConversionMode: ChineseConversionMode = 'off',
  ): EpubReplaceTransformPair {
    const activeRules: ReplaceRuleRecord[] = [];
    if (bookReplaceEnabled) {
      for (let i = 0; i < replaceRules.length; i++) {
        const r = replaceRules[i];
        if (!r.deleted && r.enabled) {
          activeRules.push(r);
        }
      }
    }
    const scriptMode = sanitizeChineseConversionMode(chineseConversionMode);
    const hasScript = scriptMode !== 'off';
    const scriptSalt = scriptMode === 's2t' ? 1000000 : (scriptMode === 't2s' ? 2000000 : 0);
    const revisionKey = revision + (bookReplaceEnabled ? 1 : 100000) + scriptSalt;
    if (activeRules.length === 0 && !hasScript) {
      return {
        revisionKey: 0,
        contentTransform: null,
        titleTransform: null,
      };
    }
    const sourceId = '';
    const contentCtx: ReplaceRuleContext = {
      bookTitle: book.title,
      bookId: book.bookId,
      sourceId,
      target: 'content',
    };
    const titleCtx: ReplaceRuleContext = {
      bookTitle: book.title,
      bookId: book.bookId,
      sourceId,
      target: 'title',
    };
    return {
      revisionKey,
      contentTransform: (raw: string): string => {
        const replaced = activeRules.length > 0
          ? ReplaceRuleEngine.applyToText(raw, activeRules, contentCtx, revision).text
          : raw;
        return hasScript ? convertChineseScript(replaced, scriptMode) : replaced;
      },
      titleTransform: (raw: string): string => {
        const replaced = activeRules.length > 0
          ? ReplaceRuleEngine.applyToText(raw, activeRules, titleCtx, revision).text
          : raw;
        return hasScript ? convertChineseScript(replaced, scriptMode) : replaced;
      },
    };
  }

  buildHudTocItems(
    epubTocItems: EpubTocItem[],
    purifiedTitles: string[],
    isPurifiedMode: boolean,
    activeSpineIdx: number,
  ): ReaderHudTocItem[] {
    if (isPurifiedMode && epubTocItems.length === 0) {
      const out: ReaderHudTocItem[] = [];
      for (let i = 0; i < purifiedTitles.length; i++) {
        out.push({
          id: `purified_${i}`,
          title: purifiedTitles[i],
          isCurrent: i === activeSpineIdx,
        });
      }
      return out;
    }
    const out: ReaderHudTocItem[] = [];
    for (let i = 0; i < epubTocItems.length; i++) {
      const item = epubTocItems[i];
      out.push({
        id: `${i}_${item.spineIndex}_${item.fragment ?? ''}`,
        title: item.title,
        isCurrent: item.spineIndex === activeSpineIdx,
      });
    }
    return out;
  }
}
