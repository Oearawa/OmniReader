import { Book, BookFormat, Locator } from 'core_model';
import { ReaderEngine } from '../ReaderEngineContract';
import { buildEpubCfi, extractSpineIndexFromCfi } from '../epub/EpubCfi';
import {
  ChapterIndex,
  DEFAULT_TXT_CHAPTER_RULES,
  TextChapterSlice,
  TxtChapterRules,
  indexTxtBytes,
  splitTxtText,
} from './TxtChapterIndexer';
import {
  ChapterByteSource,
  TaskPoolFileChapterByteSource,
  TxtChapterRepository,
} from './TxtChapterRepository';
import {
  DetectedCharset,
  HarmonyTxtByteDecoder,
  TxtByteDecoder,
  TxtEncoding,
  detectTxtCharset,
} from './TxtCharsetDetector';
import {
  RenderedPage,
  TextMeasurer,
  TypographyConfig,
  cloneTypographyConfig,
  computeTypographySignature,
  createDefaultTypographyConfig,
  findPageIndexForOffset,
  paginateTxtChapter,
} from './TxtPaginator';
import {
  BookSearchHit,
  SearchableChapterText,
  searchChaptersText,
} from './BookSearchEngine';
import { scanTxtFileInTaskPool } from './TxtTaskPoolWorkers';

/**
 * Immutable spread snapshot frozen before drag/animation starts so page-turn
 * rendering performs pure graphical compositing with zero re-pagination flicker.
 */
export interface PageSpreadSnapshot {
  chapterIndex: number;
  chapterTitle: string;
  pages: RenderedPage[];
  spreadNumber: number;
  totalSpreads: number;
  progressPercent: number;
  startPageIndex: number;
  bookTitle?: string;
  slotKey?: string;
}

/**
 * Three-page slot cache (`prev`, `current`, `next`) supporting seamless cross-chapter
 * previews and atomic page-turn commit.
 */
export type SyncStepStatus = 'STEPPED' | 'NEEDS_ASYNC_LOAD' | 'AT_BOUNDARY';

export interface SyncStepResult {
  status: SyncStepStatus;
  frameSlots: PageTurnFrameSnapshot;
}

export interface PageTurnFrameSnapshot {
  prev: PageSpreadSnapshot | null;
  current: PageSpreadSnapshot | null;
  next: PageSpreadSnapshot | null;
}

export interface TxtReaderState {
  book: Book | null;
  detectedCharsetName: TxtEncoding;
  chapters: ChapterIndex[];
  currentChapterIndex: number;
  currentChapterTitle: string;
  currentChapterText: string;
  pages: RenderedPage[];
  currentPageIndex: number;
  typography: TypographyConfig;
  frameSlots: PageTurnFrameSnapshot;
  isLoading: boolean;
  errorMessage: string | null;
}

export function getActiveSpreadPages(state: TxtReaderState): RenderedPage[] {
  if (state.pages.length === 0) {
    return [];
  }
  if (state.currentPageIndex < 0 || state.currentPageIndex >= state.pages.length) {
    return [];
  }
  const first = state.pages[state.currentPageIndex];
  if (state.typography.columnCount === 2 && state.currentPageIndex + 1 < state.pages.length) {
    return [first, state.pages[state.currentPageIndex + 1]];
  }
  return [first];
}

export function getTotalSpreads(state: TxtReaderState): number {
  if (state.pages.length === 0) {
    return 1;
  }
  if (state.typography.columnCount === 2) {
    return Math.ceil(state.pages.length / 2);
  }
  return state.pages.length;
}

export function getCurrentSpreadNumber(state: TxtReaderState): number {
  if (state.typography.columnCount === 2) {
    return Math.floor(state.currentPageIndex / 2) + 1;
  }
  return state.currentPageIndex + 1;
}

/**
 * Pluggable online chapter content loader for `WEB` books so web novels
 * reuse `TxtReaderEngine` (pagination, kinsoku, dual-column, anchor fallback).
 */
export interface ExternalChapterSource {
  loadChapterContent(chapterIndex: number): Promise<string>;
}

interface CachedChapterPages {
  chapterIndex: number;
  chapterText: string;
  pages: RenderedPage[];
}

function isSameTypography(a: TypographyConfig, b: TypographyConfig): boolean {
  return (
    a.fontSizeVp === b.fontSizeVp &&
    a.lineSpacingMultiplier === b.lineSpacingMultiplier &&
    a.paragraphSpacingVp === b.paragraphSpacingVp &&
    a.letterSpacingVp === b.letterSpacingVp &&
    a.firstLineIndentEm === b.firstLineIndentEm &&
    a.paddingHorizontalVp === b.paddingHorizontalVp &&
    a.paddingVerticalVp === b.paddingVerticalVp &&
    a.columnCount === b.columnCount &&
    a.columnGutterVp === b.columnGutterVp &&
    (a.fontFamilyCss ?? 'sans-serif') === (b.fontFamilyCss ?? 'sans-serif') &&
    (a.safeTopVp ?? 0) === (b.safeTopVp ?? 0) &&
    (a.safeBottomVp ?? 0) === (b.safeBottomVp ?? 0)
  );
}

/**
 * Production HarmonyOS TXT ReaderEngine implementation:
 *  - TaskPool file scanning & chapter byte reading (never blocks UI thread)
 *  - On-demand chapter decoding with LRU cache + N-1/N+1 prefetch
 *  - Three-page slot cache (`prev`/`current`/`next`) with cross-chapter pre-pagination
 *  - Pure ArkTS pagination with kinsoku, 1vp viewport debounce, and exact anchor preservation
 */
export class TxtReaderEngine implements ReaderEngine {
  readonly engineName: string = 'TxtEngine (ArkUI Canvas)';
  readonly supportedFormats: BookFormat[] = ['TXT', 'WEB'];

  private rules: TxtChapterRules;
  private readonly decoder: TxtByteDecoder;
  private repository: TxtChapterRepository | null = null;
  private inMemoryChapters: TextChapterSlice[] | null = null;
  private externalChapterSource: ExternalChapterSource | null = null;
  private currentLocator: Locator | null = null;
  private state: TxtReaderState;

  private viewportWidth: number = 0;
  private viewportHeight: number = 0;
  private activeMeasurer: TextMeasurer | null = null;
  private imageAspectRatioProvider: ((relPath: string) => number | null) | null = null;
  private pendingRestoreOffset: number | null = null;
  private pendingRestoreAnchor: string | null = null;
  private logicalAnchorCharOffset: number | null = null;
  private logicalAnchorText: string | null = null;
  private readonly chapterPagesCache: Map<number, CachedChapterPages> = new Map<number, CachedChapterPages>();
  private readonly chapterTextCache: Map<number, string> = new Map<number, string>();
  private adjacentPrefetchTimerId: number = -1;
  private adjacentPrefetchSeq: number = 0;
  private cacheGeneration: number = 0;
  private replaceRulesRevision: number = 0;
  private replaceContentTransform: ((raw: string) => string) | null = null;
  private replaceTitleTransform: ((raw: string) => string) | null = null;

  setReplaceRuleTransform(
    revision: number,
    contentTransform: ((raw: string) => string) | null,
    titleTransform: ((raw: string) => string) | null = null,
  ): boolean {
    if (
      revision === this.replaceRulesRevision &&
      (contentTransform === null) === (this.replaceContentTransform === null) &&
      (titleTransform === null) === (this.replaceTitleTransform === null) &&
      revision !== 0
    ) {
      return false;
    }
    this.replaceRulesRevision = revision;
    this.replaceContentTransform = contentTransform;
    this.replaceTitleTransform = titleTransform;
    this.cacheGeneration += 1;
    this.chapterPagesCache.clear();
    this.chapterTextCache.clear();
    return true;
  }

  async reloadCurrentChapterForReplaceRules(): Promise<void> {
    if (this.state.chapters.length === 0) {
      return;
    }
    const curPage = (this.state.currentPageIndex >= 0 && this.state.currentPageIndex < this.state.pages.length)
      ? this.state.pages[this.state.currentPageIndex]
      : null;
    const charOffset = curPage !== null ? curPage.startCharOffset : (this.currentLocator?.charOffset ?? 0);
    const anchor = this.currentLocator?.anchorText ?? null;
    this.chapterPagesCache.clear();
    this.chapterTextCache.clear();
    await this.goToChapter(this.state.currentChapterIndex, charOffset, anchor);
  }

  setChapterRules(rules: TxtChapterRules): void {
    this.rules = rules;
  }

  formatChapterTitle(rawTitle: string): string {
    if (this.replaceTitleTransform === null || rawTitle.length === 0) {
      return rawTitle;
    }
    return this.replaceTitleTransform(rawTitle);
  }

  constructor(
    rules: TxtChapterRules = DEFAULT_TXT_CHAPTER_RULES,
    decoder: TxtByteDecoder = new HarmonyTxtByteDecoder()
  ) {
    this.rules = rules;
    this.decoder = decoder;
    this.state = this.createEmptyState(createDefaultTypographyConfig(1));
  }

  private createEmptyState(typography: TypographyConfig): TxtReaderState {
    return {
      book: null,
      detectedCharsetName: 'UTF-8',
      chapters: [],
      currentChapterIndex: 0,
      currentChapterTitle: '',
      currentChapterText: '',
      pages: [],
      currentPageIndex: 0,
      typography: typography,
      frameSlots: { prev: null, current: null, next: null },
      isLoading: false,
      errorMessage: null,
    };
  }

  getState(): TxtReaderState {
    return this.state;
  }

  getCurrentLocator(): Locator | null {
    return this.currentLocator;
  }

  getFrameSlots(): PageTurnFrameSnapshot {
    return this.state.frameSlots;
  }

  /**
   * Returns the spread two steps ahead (`next2`) or behind (`prev2`) using already-paginated pages
   * in O(1) without triggering any chapter I/O or synchronous pagination. Used by offscreen
   * rasterizer idle prewarm so consecutive page turns hit the 5-slot LRU without cold DMA allocation.
   */
  peekLookaheadSpread(forward: boolean): PageSpreadSnapshot | null {
    if (this.state.pages.length === 0) {
      return null;
    }
    const col = this.state.typography.columnCount;
    const totalCh = Math.max(1, this.state.chapters.length);
    if (forward) {
      const targetIdx = this.state.currentPageIndex + col * 2;
      if (targetIdx < this.state.pages.length) {
        return this.buildSpreadSnapshot(
          this.state.currentChapterIndex,
          this.state.currentChapterTitle,
          this.state.pages,
          targetIdx,
          col,
          totalCh
        );
      }
      const nextChIdx = this.state.currentChapterIndex + 1;
      if (nextChIdx < this.state.chapters.length) {
        const nextCached = this.chapterPagesCache.get(nextChIdx);
        if (nextCached !== undefined && nextCached.pages.length > 0) {
          const inNextStartIdx = this.state.currentPageIndex + col < this.state.pages.length ? 0 : col;
          if (inNextStartIdx < nextCached.pages.length) {
            return this.buildSpreadSnapshot(
              nextCached.chapterIndex,
              this.state.chapters[nextCached.chapterIndex].title,
              nextCached.pages,
              inNextStartIdx,
              col,
              totalCh
            );
          }
        }
      }
      return null;
    }
    const targetIdx = this.state.currentPageIndex - col * 2;
    if (targetIdx >= 0) {
      return this.buildSpreadSnapshot(
        this.state.currentChapterIndex,
        this.state.currentChapterTitle,
        this.state.pages,
        targetIdx,
        col,
        totalCh
      );
    }
    return null;
  }

  async open(book: Book, initialLocator: Locator | null): Promise<void> {
    if (!this.supportedFormats.includes(book.format)) {
      throw new Error(`${this.engineName} does not support format ${book.format}`);
    }
    await this.close();
    this.state.book = book;
    this.state.isLoading = true;
    this.state.errorMessage = null;

    const path = book.localPath;
    if (!path || path.length === 0) {
      this.state.isLoading = false;
      this.state.errorMessage = '本地文件路径为空，请先导入 TXT 文件';
      return;
    }

    try {
      const scan = await scanTxtFileInTaskPool(path, book.charset ?? '', 10000, book.chapterRegexOverride ?? '');
      const byteSource = new TaskPoolFileChapterByteSource(path);
      this.repository = new TxtChapterRepository(
        byteSource,
        scan.detected,
        scan.chapters,
        this.decoder
      );

      this.state.detectedCharsetName = scan.detected.encoding;
      this.state.chapters = scan.chapters;
      this.chapterPagesCache.clear();
      this.chapterTextCache.clear();
      this.state.isLoading = false;

      const targetLocator = initialLocator ?? book.currentLocator ?? null;
      const targetChapter = Math.max(
        0,
        Math.min(targetLocator?.chapterIndex ?? 0, Math.max(0, scan.chapters.length - 1))
      );
      const targetOffset = targetLocator?.charOffset ?? 0;
      const targetAnchor = targetLocator?.anchorText ?? null;
      await this.loadAndDisplayChapter(targetChapter, targetOffset, targetAnchor, false);
    } catch {
      this.state.isLoading = false;
      this.state.errorMessage = `无法打开本地 TXT 文件：${path}`;
    }
  }

  async reloadWithCharset(charsetName: string | null): Promise<void> {
    const book = this.state.book;
    if (book === null) {
      return;
    }
    const path = book.localPath;
    if (!path || path.length === 0) {
      return;
    }
    const prevChapter = this.state.currentChapterIndex;
    const prevOffset = this.currentLocator?.charOffset ?? 0;
    try {
      const scan = await scanTxtFileInTaskPool(path, charsetName ?? '', 10000, book.chapterRegexOverride ?? '');
      this.repository?.close();
      const byteSource = new TaskPoolFileChapterByteSource(path);
      this.repository = new TxtChapterRepository(
        byteSource,
        scan.detected,
        scan.chapters,
        this.decoder,
      );
      this.state.detectedCharsetName = scan.detected.encoding;
      this.state.chapters = scan.chapters;
      this.cacheGeneration += 1;
      this.chapterPagesCache.clear();
      this.chapterTextCache.clear();
      this.state.isLoading = false;
      this.state.errorMessage = null;
      const targetChapter = Math.max(0, Math.min(prevChapter, Math.max(0, scan.chapters.length - 1)));
      await this.loadAndDisplayChapter(targetChapter, prevOffset, null, false);
    } catch {
      this.state.errorMessage = `切换编码失败：${path}`;
    }
  }

  async openWithRawText(
    book: Book,
    rawText: string,
    initialLocator: Locator | null = null
  ): Promise<void> {
    if (!this.supportedFormats.includes(book.format)) {
      throw new Error(`${this.engineName} does not support format ${book.format}`);
    }
    await this.close();
    const slices = splitTxtText(rawText, this.rules);
    this.inMemoryChapters = slices;
    const indices: ChapterIndex[] = [];
    for (let i = 0; i < slices.length; i++) {
      indices.push({
        chapterIndex: slices[i].index,
        title: slices[i].title,
        startByteOffset: slices[i].startOffset,
        endByteOffset: slices[i].endOffset,
      });
    }

    this.state.book = book;
    this.state.detectedCharsetName = 'UTF-8';
    this.state.chapters = indices;
    this.state.isLoading = false;
    this.state.errorMessage = null;

    const targetLocator = initialLocator ?? book.currentLocator ?? null;
    const targetChapter = Math.max(
      0,
      Math.min(targetLocator?.chapterIndex ?? 0, Math.max(0, indices.length - 1))
    );
    const targetOffset = targetLocator?.charOffset ?? 0;
    const targetAnchor = targetLocator?.anchorText ?? null;
    await this.loadAndDisplayChapter(targetChapter, targetOffset, targetAnchor, false);
  }

  async openWithBytes(
    book: Book,
    bytes: Uint8Array,
    byteSource: ChapterByteSource,
    initialLocator: Locator | null = null
  ): Promise<void> {
    await this.close();
    const detected: DetectedCharset = detectTxtCharset(bytes.subarray(0, Math.min(65536, bytes.length)));
    const indices = indexTxtBytes(bytes, detected, this.decoder, this.rules);
    this.repository = new TxtChapterRepository(byteSource, detected, indices, this.decoder);

    this.state.book = book;
    this.state.detectedCharsetName = detected.encoding;
    this.state.chapters = indices;
    this.state.isLoading = false;
    this.state.errorMessage = null;

    const targetLocator = initialLocator ?? book.currentLocator ?? null;
    const targetChapter = Math.max(
      0,
      Math.min(targetLocator?.chapterIndex ?? 0, Math.max(0, indices.length - 1))
    );
    await this.loadAndDisplayChapter(
      targetChapter,
      targetLocator?.charOffset ?? 0,
      targetLocator?.anchorText ?? null,
      false
    );
  }

  async openWithExternalChapters(
    book: Book,
    chapterTitles: string[],
    source: ExternalChapterSource,
    initialLocator: Locator | null = null
  ): Promise<void> {
    if (!this.supportedFormats.includes(book.format)) {
      throw new Error(`${this.engineName} does not support format ${book.format}`);
    }
    await this.close();
    this.externalChapterSource = source;
    const indices: ChapterIndex[] = [];
    for (let i = 0; i < chapterTitles.length; i++) {
      indices.push({
        chapterIndex: i,
        title: chapterTitles[i],
        startByteOffset: 0,
        endByteOffset: 0,
      });
    }
    this.state.book = book;
    this.state.detectedCharsetName = 'UTF-8';
    this.state.chapters = indices;
    this.state.isLoading = false;
    this.state.errorMessage = null;

    if (indices.length > 0) {
      const targetLocator = initialLocator ?? book.currentLocator ?? null;
      const targetChapter = Math.max(
        0,
        Math.min(targetLocator?.chapterIndex ?? 0, indices.length - 1)
      );
      await this.loadAndDisplayChapter(
        targetChapter,
        targetLocator?.charOffset ?? 0,
        targetLocator?.anchorText ?? null,
        false
      );
    }
  }

  async openWithStructuredChapters(
    book: Book,
    chapterTitles: string[],
    source: ExternalChapterSource,
    initialLocator: Locator | null = null
  ): Promise<void> {
    await this.close();
    this.externalChapterSource = source;
    const indices: ChapterIndex[] = [];
    for (let i = 0; i < chapterTitles.length; i++) {
      indices.push({
        chapterIndex: i,
        title: chapterTitles[i],
        startByteOffset: 0,
        endByteOffset: 0,
      });
    }
    this.state.book = book;
    this.state.detectedCharsetName = 'UTF-8';
    this.state.chapters = indices;
    this.state.isLoading = false;
    this.state.errorMessage = null;

    if (indices.length > 0) {
      const targetLocator = initialLocator ?? book.currentLocator ?? null;
      const cfiSpine = this.extractSpineIndexFlexible(targetLocator?.epubCfi ?? null);
      const rawChapter = targetLocator?.chapterIndex ?? (cfiSpine >= 0 ? cfiSpine : 0);
      const targetChapter = Math.max(0, Math.min(rawChapter, indices.length - 1));
      await this.loadAndDisplayChapter(
        targetChapter,
        targetLocator?.charOffset ?? 0,
        targetLocator?.anchorText ?? null,
        false
      );
    }
  }

  async switchExternalChapters(
    chapterTitles: string[],
    source: ExternalChapterSource,
    targetChapterIndex: number,
    preserveCharOffset: number = this.currentLocator?.charOffset ?? 0,
    preserveAnchorText: string | null = this.currentLocator?.anchorText ?? null
  ): Promise<void> {
    this.externalChapterSource = source;
    this.chapterPagesCache.clear();
    this.chapterTextCache.clear();
    const indices: ChapterIndex[] = [];
    for (let i = 0; i < chapterTitles.length; i++) {
      indices.push({
        chapterIndex: i,
        title: chapterTitles[i],
        startByteOffset: 0,
        endByteOffset: 0,
      });
    }
    this.state.chapters = indices;
    this.state.isLoading = false;
    this.state.errorMessage = null;
    if (indices.length > 0) {
      const safeIdx = Math.max(0, Math.min(targetChapterIndex, indices.length - 1));
      await this.loadAndDisplayChapter(safeIdx, preserveCharOffset, preserveAnchorText, false);
    }
  }

  setImageAspectRatioProvider(provider: ((relPath: string) => number | null) | null): void {
    this.imageAspectRatioProvider = provider;
  }

  async repaginateForUpdatedImages(): Promise<void> {
    const preserveOffset = this.currentLocator?.charOffset ?? 0;
    const preserveAnchor = this.currentLocator?.anchorText ?? null;
    this.chapterPagesCache.clear();
    if (this.state.chapters.length === 0 && this.state.currentChapterText.length === 0) {
      return;
    }
    this.repaginateCurrentChapter(preserveOffset, preserveAnchor, false);
    await this.refreshTurnSlotsAsync();
  }

  updateLayout(
    viewportWidth: number,
    viewportHeight: number,
    measurer: TextMeasurer,
    typography?: TypographyConfig
  ): void {
    if (viewportWidth <= 0 || viewportHeight <= 0) {
      return;
    }
    const nextTypography = typography ?? this.state.typography;
    const sameSize =
      Math.abs(this.viewportWidth - viewportWidth) <= 1 &&
      Math.abs(this.viewportHeight - viewportHeight) <= 1;
    const sameTypo = isSameTypography(this.state.typography, nextTypography);
    if (sameSize && sameTypo && this.state.pages.length > 0 && this.pendingRestoreOffset === null) {
      return;
    }

    const preserveOffset = this.pendingRestoreOffset ?? this.logicalAnchorCharOffset ?? (this.currentLocator?.charOffset ?? 0);
    const preserveAnchor = this.pendingRestoreAnchor ?? this.logicalAnchorText ?? (this.currentLocator?.anchorText ?? null);
    this.pendingRestoreOffset = null;
    this.pendingRestoreAnchor = null;

    this.viewportWidth = viewportWidth;
    this.viewportHeight = viewportHeight;
    this.activeMeasurer = measurer;
    this.state.typography = nextTypography;
    this.cancelDeferredAdjacentRefresh();
    this.chapterPagesCache.clear();

    if (this.state.chapters.length === 0 && this.state.currentChapterText.length === 0) {
      return;
    }

    this.repaginateCurrentChapter(preserveOffset, preserveAnchor, false, true);
    this.scheduleDeferredAdjacentRefresh(220);
  }

  setColumnCount(columnCount: number): void {
    const normalized = columnCount === 2 ? 2 : 1;
    if (this.state.typography.columnCount === normalized) {
      return;
    }
    const preserveOffset = this.logicalAnchorCharOffset ?? (this.currentLocator?.charOffset ?? 0);
    const preserveAnchor = this.logicalAnchorText ?? (this.currentLocator?.anchorText ?? null);
    this.cancelDeferredAdjacentRefresh();
    this.chapterPagesCache.clear();
    this.state.typography = cloneTypographyConfig(
      this.state.typography,
      undefined,
      undefined,
      normalized
    );
    this.repaginateCurrentChapter(preserveOffset, preserveAnchor, false, true);
    this.scheduleDeferredAdjacentRefresh(220);
  }

  updateTypography(typography: TypographyConfig): void {
    if (isSameTypography(this.state.typography, typography)) {
      return;
    }
    const preserveOffset = this.logicalAnchorCharOffset ?? (this.currentLocator?.charOffset ?? 0);
    const preserveAnchor = this.logicalAnchorText ?? (this.currentLocator?.anchorText ?? null);
    this.cancelDeferredAdjacentRefresh();
    this.chapterPagesCache.clear();
    this.state.typography = typography;
    this.repaginateCurrentChapter(preserveOffset, preserveAnchor, false, true);
    this.scheduleDeferredAdjacentRefresh(220);
  }

  async ensureAdjacentSlotsReady(): Promise<void> {
    await this.refreshTurnSlotsAsync();
  }

  stepPageSync(forward: boolean): SyncStepResult {
    if (this.state.pages.length === 0) {
      return { status: 'AT_BOUNDARY', frameSlots: this.state.frameSlots };
    }
    const step = this.state.typography.columnCount;
    if (forward) {
      const nextIdx = this.state.currentPageIndex + step;
      if (nextIdx < this.state.pages.length) {
        this.state.currentPageIndex = nextIdx;
        this.emitCurrentLocator();
        this.refreshTurnSlotsSync();
        this.scheduleDeferredAdjacentRefresh();
        return { status: 'STEPPED', frameSlots: this.state.frameSlots };
      }
      const nextChIdx = this.state.currentChapterIndex + 1;
      if (nextChIdx >= this.state.chapters.length) {
        return { status: 'AT_BOUNDARY', frameSlots: this.state.frameSlots };
      }
      const cached = this.chapterPagesCache.get(nextChIdx);
      if (cached !== undefined && cached.pages.length > 0) {
        this.state.currentChapterIndex = nextChIdx;
        this.state.currentChapterTitle = this.state.chapters[nextChIdx].title;
        this.state.currentChapterText = cached.chapterText;
        this.state.pages = cached.pages;
        this.state.currentPageIndex = 0;
        this.emitCurrentLocator();
        this.refreshTurnSlotsSync();
        this.scheduleDeferredAdjacentRefresh();
        return { status: 'STEPPED', frameSlots: this.state.frameSlots };
      }
      return { status: 'NEEDS_ASYNC_LOAD', frameSlots: this.state.frameSlots };
    } else {
      const prevIdx = this.state.currentPageIndex - step;
      if (prevIdx >= 0) {
        this.state.currentPageIndex = prevIdx;
        this.emitCurrentLocator();
        this.refreshTurnSlotsSync();
        this.scheduleDeferredAdjacentRefresh();
        return { status: 'STEPPED', frameSlots: this.state.frameSlots };
      }
      const prevChIdx = this.state.currentChapterIndex - 1;
      if (prevChIdx < 0) {
        return { status: 'AT_BOUNDARY', frameSlots: this.state.frameSlots };
      }
      const cached = this.chapterPagesCache.get(prevChIdx);
      if (cached !== undefined && cached.pages.length > 0) {
        const lastSpreadIdx = this.computeLastSpreadIndex(cached.pages.length, step);
        this.state.currentChapterIndex = prevChIdx;
        this.state.currentChapterTitle = this.state.chapters[prevChIdx].title;
        this.state.currentChapterText = cached.chapterText;
        this.state.pages = cached.pages;
        this.state.currentPageIndex = lastSpreadIdx;
        this.emitCurrentLocator();
        this.refreshTurnSlotsSync();
        this.scheduleDeferredAdjacentRefresh();
        return { status: 'STEPPED', frameSlots: this.state.frameSlots };
      }
      return { status: 'NEEDS_ASYNC_LOAD', frameSlots: this.state.frameSlots };
    }
  }

  async nextPage(): Promise<boolean> {
    if (this.state.pages.length === 0) {
      return false;
    }
    const step = this.state.typography.columnCount;
    const nextIdx = this.state.currentPageIndex + step;
    if (nextIdx < this.state.pages.length) {
      this.state.currentPageIndex = nextIdx;
      this.emitCurrentLocator();
      this.refreshTurnSlotsSync();
      await this.refreshTurnSlotsAsync();
      return true;
    }
    const nextChIdx = this.state.currentChapterIndex + 1;
    if (nextChIdx < this.state.chapters.length) {
      const cached = this.chapterPagesCache.get(nextChIdx);
      if (cached !== undefined && cached.pages.length > 0) {
        this.state.currentChapterIndex = nextChIdx;
        this.state.currentChapterTitle = this.state.chapters[nextChIdx].title;
        this.state.currentChapterText = cached.chapterText;
        this.state.pages = cached.pages;
        this.state.currentPageIndex = 0;
        this.emitCurrentLocator();
        this.refreshTurnSlotsSync();
        await this.refreshTurnSlotsAsync();
      } else {
        await this.loadAndDisplayChapter(nextChIdx, 0, null, false);
      }
      return true;
    }
    return false;
  }

  async previousPage(): Promise<boolean> {
    if (this.state.pages.length === 0) {
      return false;
    }
    const step = this.state.typography.columnCount;
    const prevIdx = this.state.currentPageIndex - step;
    if (prevIdx >= 0) {
      this.state.currentPageIndex = prevIdx;
      this.emitCurrentLocator();
      this.refreshTurnSlotsSync();
      await this.refreshTurnSlotsAsync();
      return true;
    }
    const prevChIdx = this.state.currentChapterIndex - 1;
    if (prevChIdx >= 0) {
      const cached = this.chapterPagesCache.get(prevChIdx);
      if (cached !== undefined && cached.pages.length > 0) {
        const lastSpreadIdx = this.computeLastSpreadIndex(cached.pages.length, this.state.typography.columnCount);
        this.state.currentChapterIndex = prevChIdx;
        this.state.currentChapterTitle = this.state.chapters[prevChIdx].title;
        this.state.currentChapterText = cached.chapterText;
        this.state.pages = cached.pages;
        this.state.currentPageIndex = lastSpreadIdx;
        this.emitCurrentLocator();
        this.refreshTurnSlotsSync();
        await this.refreshTurnSlotsAsync();
      } else {
        await this.loadAndDisplayChapter(prevChIdx, Number.MAX_SAFE_INTEGER, null, true);
      }
      return true;
    }
    return false;
  }

  async goToChapter(
    chapterIndex: number,
    charOffset: number = 0,
    anchorText: string | null = null
  ): Promise<void> {
    if (this.state.chapters.length === 0) {
      return;
    }
    const safeIdx = Math.max(0, Math.min(chapterIndex, this.state.chapters.length - 1));
    await this.loadAndDisplayChapter(safeIdx, charOffset, anchorText, false);
  }

  async goTo(locator: Locator): Promise<void> {
    const activeFormat = this.state.book?.format;
    if (!this.supportedFormats.includes(locator.format) && locator.format !== activeFormat) {
      throw new Error(`${this.engineName} cannot navigate to locator format ${locator.format}`);
    }
    const cfiSpine = this.extractSpineIndexFlexible(locator.epubCfi ?? null);
    const targetChapter =
      locator.chapterIndex ?? (cfiSpine >= 0 ? cfiSpine : this.state.currentChapterIndex);
    const targetOffset = locator.charOffset ?? 0;
    await this.goToChapter(targetChapter, targetOffset, locator.anchorText ?? null);
  }

  async close(): Promise<void> {
    this.cancelDeferredAdjacentRefresh();
    this.logicalAnchorCharOffset = null;
    this.logicalAnchorText = null;
    if (this.repository !== null) {
      this.repository.close();
      this.repository = null;
    }
    this.inMemoryChapters = null;
    this.externalChapterSource = null;
    this.pendingRestoreOffset = null;
    this.pendingRestoreAnchor = null;
    this.chapterPagesCache.clear();
    this.chapterTextCache.clear();
    this.currentLocator = null;
    this.state = this.createEmptyState(this.state.typography);
  }

  private putCachedChapterText(chapterIndex: number, text: string): void {
    if (text.length === 0) {
      return;
    }
    if (this.chapterTextCache.has(chapterIndex)) {
      this.chapterTextCache.delete(chapterIndex);
    } else if (this.chapterTextCache.size >= 16) {
      const oldest = this.chapterTextCache.keys().next();
      if (!oldest.done && oldest.value !== undefined) {
        this.chapterTextCache.delete(oldest.value);
      }
    }
    this.chapterTextCache.set(chapterIndex, text);
  }

  async loadChapterText(chapterIndex: number): Promise<string | null> {
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return null;
    }
    const existing = this.getCachedChapterText(chapterIndex);
    if (existing !== null && existing.length > 0) {
      return existing;
    }
    const loaded = await this.readChapterText(chapterIndex, false);
    this.putCachedChapterText(chapterIndex, loaded);
    return loaded;
  }

  async searchInBook(
    query: string,
    limit: number = 500,
    isCancelled?: () => boolean,
  ): Promise<BookSearchHit[]> {
    const trimmed = query.trim();
    const maxHits = limit > 0 ? Math.floor(limit) : 500;
    const chapters = this.state.chapters;
    if (trimmed.length === 0 || chapters.length === 0) {
      return [];
    }
    const hits: BookSearchHit[] = [];
    for (let i = 0; i < chapters.length; i++) {
      if (hits.length >= maxHits || (isCancelled !== undefined && isCancelled())) {
        break;
      }
      const ch = chapters[i];
      const text = await this.readChapterText(ch.chapterIndex, false);
      if (text.length === 0) {
        continue;
      }
      const remaining = maxHits - hits.length;
      const chapterInput: SearchableChapterText[] = [
        { chapterIndex: ch.chapterIndex, chapterTitle: ch.title, text },
      ];
      const chapterHits = searchChaptersText(chapterInput, trimmed, remaining, isCancelled);
      for (let h = 0; h < chapterHits.length; h++) {
        hits.push(chapterHits[h]);
      }
    }
    return hits;
  }

  private async readChapterText(chapterIndex: number, prefetchAdjacent: boolean): Promise<string> {
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return '';
    }
    let raw = '';
    if (this.repository !== null) {
      raw = await this.repository.loadChapter(chapterIndex, prefetchAdjacent);
    } else if (this.inMemoryChapters !== null && chapterIndex < this.inMemoryChapters.length) {
      raw = this.inMemoryChapters[chapterIndex].content;
    } else if (this.externalChapterSource !== null) {
      raw = await this.externalChapterSource.loadChapterContent(chapterIndex);
    }
    if (raw.length === 0 || this.replaceContentTransform === null) {
      return raw;
    }
    return this.applyTransformPreservingMarkers(raw, this.replaceContentTransform);
  }

  private applyTransformPreservingMarkers(raw: string, transform: (s: string) => string): string {
    if (raw.indexOf('[[OMNI_') < 0) {
      return transform(raw);
    }
    const lines = raw.split('\n');
    const out: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const trimmed = line.trim();
      if ((trimmed.startsWith('[[OMNI_IMG:') && trimmed.endsWith(']]')) || trimmed === '[[OMNI_HR]]') {
        out.push(line);
      } else {
        out.push(transform(line));
      }
    }
    return out.join('\n');
  }

  private async getOrPaginateChapterAsync(chapterIndex: number): Promise<CachedChapterPages | null> {
    if (this.activeMeasurer === null || this.viewportWidth <= 0 || this.viewportHeight <= 0) {
      return null;
    }
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return null;
    }
    const existing = this.chapterPagesCache.get(chapterIndex);
    if (existing !== undefined) {
      return existing;
    }
    const gen = this.cacheGeneration;
    const width = this.viewportWidth;
    const height = this.viewportHeight;
    const measurer = this.activeMeasurer;
    const typography = this.state.typography;
    const text = await this.readChapterText(chapterIndex, false);
    if (gen !== this.cacheGeneration) {
      return null;
    }
    const pages = paginateTxtChapter(
      chapterIndex,
      text,
      width,
      height,
      measurer,
      typography,
      this.imageAspectRatioProvider,
    );
    if (gen !== this.cacheGeneration) {
      return null;
    }
    const cached: CachedChapterPages = { chapterIndex, chapterText: text, pages };
    this.chapterPagesCache.set(chapterIndex, cached);
    this.trimChapterPagesCache(this.state.currentChapterIndex);
    return cached;
  }

  private trimChapterPagesCache(centerChapter: number): void {
    const toRemove: number[] = [];
    this.chapterPagesCache.forEach((_val: CachedChapterPages, key: number) => {
      if (Math.abs(key - centerChapter) > 1) {
        toRemove.push(key);
      }
    });
    for (let i = 0; i < toRemove.length; i++) {
      this.chapterPagesCache.delete(toRemove[i]);
    }
  }

  private async loadAndDisplayChapter(
    chapterIndex: number,
    expectedCharOffset: number,
    anchorText: string | null,
    jumpToLastSpread: boolean
  ): Promise<void> {
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return;
    }
    const chapterText = await this.readChapterText(chapterIndex, true);
    this.state.currentChapterIndex = chapterIndex;
    this.state.currentChapterTitle = this.state.chapters[chapterIndex].title;
    this.state.currentChapterText = chapterText;

    this.repaginateCurrentChapter(expectedCharOffset, anchorText, jumpToLastSpread);
    await this.refreshTurnSlotsAsync();
  }

  private repaginateCurrentChapter(
    expectedCharOffset: number,
    anchorText: string | null,
    jumpToLastSpread: boolean,
    preserveLogicalAnchor: boolean = false
  ): void {
    if (this.activeMeasurer === null || this.viewportWidth <= 0 || this.viewportHeight <= 0) {
      const clamped = Math.max(0, Math.min(expectedCharOffset, this.state.currentChapterText.length));
      this.pendingRestoreOffset = clamped;
      this.pendingRestoreAnchor = anchorText;
      this.currentLocator = this.buildLocator(
        this.state.currentChapterIndex,
        this.state.currentChapterTitle,
        clamped,
        anchorText
      );
      return;
    }

    const pages = paginateTxtChapter(
      this.state.currentChapterIndex,
      this.state.currentChapterText,
      this.viewportWidth,
      this.viewportHeight,
      this.activeMeasurer,
      this.state.typography,
      this.imageAspectRatioProvider,
    );
    this.chapterPagesCache.set(this.state.currentChapterIndex, {
      chapterIndex: this.state.currentChapterIndex,
      chapterText: this.state.currentChapterText,
      pages: pages,
    });
    this.trimChapterPagesCache(this.state.currentChapterIndex);

    let pageIndex = 0;
    if (jumpToLastSpread) {
      pageIndex = this.computeLastSpreadIndex(pages.length, this.state.typography.columnCount);
    } else {
      pageIndex = findPageIndexForOffset(
        pages,
        this.state.currentChapterText,
        expectedCharOffset,
        anchorText,
        this.state.typography.columnCount
      );
    }

    this.state.pages = pages;
    this.state.currentPageIndex = pageIndex;
    if (!preserveLogicalAnchor) {
      if (jumpToLastSpread) {
        const lastP = pageIndex >= 0 && pageIndex < pages.length ? pages[pageIndex] : null;
        this.logicalAnchorCharOffset = lastP !== null ? lastP.startCharOffset : 0;
        this.logicalAnchorText = lastP !== null && lastP.anchorText.length > 0 ? lastP.anchorText : null;
      } else {
        this.logicalAnchorCharOffset = Math.max(0, Math.min(expectedCharOffset, this.state.currentChapterText.length));
        this.logicalAnchorText = anchorText;
      }
      this.emitCurrentLocator(true);
    } else {
      this.emitCurrentLocator(true);
    }
    this.refreshTurnSlotsSync();
  }

  private refreshTurnSlotsSync(): void {
    if (this.state.pages.length === 0) {
      this.state.frameSlots = { prev: null, current: null, next: null };
      return;
    }
    const col = this.state.typography.columnCount;
    const totalCh = Math.max(1, this.state.chapters.length);
    const cur = this.buildSpreadSnapshot(
      this.state.currentChapterIndex,
      this.state.currentChapterTitle,
      this.state.pages,
      this.state.currentPageIndex,
      col,
      totalCh
    );

    let prev: PageSpreadSnapshot | null = null;
    if (this.state.currentPageIndex - col >= 0) {
      prev = this.buildSpreadSnapshot(
        this.state.currentChapterIndex,
        this.state.currentChapterTitle,
        this.state.pages,
        this.state.currentPageIndex - col,
        col,
        totalCh
      );
    } else if (this.state.currentChapterIndex - 1 >= 0) {
      const prevCached = this.chapterPagesCache.get(this.state.currentChapterIndex - 1);
      if (prevCached !== undefined && prevCached.pages.length > 0) {
        const lastIdx = this.computeLastSpreadIndex(prevCached.pages.length, col);
        prev = this.buildSpreadSnapshot(
          prevCached.chapterIndex,
          this.state.chapters[prevCached.chapterIndex].title,
          prevCached.pages,
          lastIdx,
          col,
          totalCh
        );
      }
    }

    let next: PageSpreadSnapshot | null = null;
    if (this.state.currentPageIndex + col < this.state.pages.length) {
      next = this.buildSpreadSnapshot(
        this.state.currentChapterIndex,
        this.state.currentChapterTitle,
        this.state.pages,
        this.state.currentPageIndex + col,
        col,
        totalCh
      );
    } else if (this.state.currentChapterIndex + 1 < this.state.chapters.length) {
      const nextCached = this.chapterPagesCache.get(this.state.currentChapterIndex + 1);
      if (nextCached !== undefined && nextCached.pages.length > 0) {
        next = this.buildSpreadSnapshot(
          nextCached.chapterIndex,
          this.state.chapters[nextCached.chapterIndex].title,
          nextCached.pages,
          0,
          col,
          totalCh
        );
      }
    }

    this.state.frameSlots = { prev, current: cur, next };
  }

  getCachedChapterPages(chapterIndex: number): CachedChapterPages | null {
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return null;
    }
    if (chapterIndex === this.state.currentChapterIndex && this.state.pages.length > 0) {
      return {
        chapterIndex,
        chapterText: this.state.currentChapterText,
        pages: this.state.pages,
      };
    }
    return this.chapterPagesCache.get(chapterIndex) ?? null;
  }

  getCachedChapterText(chapterIndex: number): string | null {
    const cached = this.chapterPagesCache.get(chapterIndex);
    if (cached !== undefined) {
      return cached.chapterText;
    }
    const rawCached = this.chapterTextCache.get(chapterIndex);
    return rawCached !== undefined ? rawCached : null;
  }

  /**
   * O(1) main-thread locator synchronization used by `HarmonyScrollListReader`.
   * Updates active chapter metadata, character offset, and overall book progress
   * without invoking UI-thread Canvas pagination or neighbor slot pre-pagination.
   */
  syncScrollLocatorLightweight(chapterIndex: number, charOffset: number): boolean {
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return false;
    }
    const chapterMeta = this.state.chapters[chapterIndex];
    const cachedText = this.getCachedChapterText(chapterIndex);
    const chapterChanged = chapterIndex !== this.state.currentChapterIndex;
    if (chapterChanged) {
      this.state.currentChapterIndex = chapterIndex;
      this.state.currentChapterTitle = chapterMeta.title;
      if (cachedText !== null) {
        this.state.currentChapterText = cachedText;
      }
    }
    const textForOffset = cachedText !== null ? cachedText : this.state.currentChapterText;
    const textLen = Math.max(1, textForOffset.length);
    const safeOffset = Math.max(0, Math.min(textForOffset.length, Math.floor(charOffset)));
    const chapterFraction = textForOffset.length > 0
      ? Math.max(0, Math.min(1, safeOffset / textLen))
      : 0;
    const totalChapters = Math.max(1, this.state.chapters.length);
    const progress = Math.max(0, Math.min(1, (chapterIndex + chapterFraction) / totalChapters));
    const snippetEnd = Math.min(textForOffset.length, safeOffset + 32);
    const rawSnippet = textForOffset.length > safeOffset ? textForOffset.slice(safeOffset, snippetEnd).trim() : '';
    const anchorText = rawSnippet.length > 0 ? rawSnippet : null;
    const fmt = this.state.book?.format ?? 'TXT';
    const isReflowBook = fmt === 'EPUB' || fmt === 'MOBI' || fmt === 'AZW3' || fmt === 'FB2';
    const epubCfi = isReflowBook ? buildEpubCfi(chapterIndex, [4, 2], safeOffset) : undefined;
    this.logicalAnchorCharOffset = safeOffset;
    this.logicalAnchorText = anchorText;
    this.currentLocator = {
      format: fmt,
      progressRatio: progress,
      chapterIndex: chapterIndex,
      chapterTitle: chapterMeta.title,
      charOffset: safeOffset,
      anchorText: anchorText,
      epubCfi: epubCfi,
    };
    return true;
  }

  syncScrollChapterAndOffset(chapterIndex: number, charOffset: number): boolean {
    if (chapterIndex < 0 || chapterIndex >= this.state.chapters.length) {
      return false;
    }
    const chapterChanged = chapterIndex !== this.state.currentChapterIndex;
    if (chapterChanged) {
      const cached = this.chapterPagesCache.get(chapterIndex);
      if (cached === undefined || cached.pages.length === 0) {
        return false;
      }
      this.state.currentChapterIndex = chapterIndex;
      this.state.currentChapterTitle = this.state.chapters[chapterIndex].title;
      this.state.currentChapterText = cached.chapterText;
      this.state.pages = cached.pages;
    }
    let targetPage = 0;
    for (let i = 0; i < this.state.pages.length; i++) {
      if (this.state.pages[i].startCharOffset <= charOffset) {
        targetPage = i;
      } else {
        break;
      }
    }
    if (!chapterChanged && targetPage === this.state.currentPageIndex) {
      this.emitCurrentLocator();
      return true;
    }
    this.state.currentPageIndex = targetPage;
    this.emitCurrentLocator();
    this.refreshTurnSlotsSync();
    void this.refreshTurnSlotsAsync();
    return true;
  }

  syncScrollPageIndex(pageIndex: number): boolean {
    if (this.state.pages.length === 0) {
      return false;
    }
    const clamped = Math.max(0, Math.min(this.state.pages.length - 1, pageIndex));
    if (clamped === this.state.currentPageIndex) {
      return false;
    }
    this.state.currentPageIndex = clamped;
    this.emitCurrentLocator();
    this.refreshTurnSlotsSync();
    return true;
  }

  stepScrollChapterSync(forward: boolean): boolean {
    const targetCh = forward ? this.state.currentChapterIndex + 1 : this.state.currentChapterIndex - 1;
    if (targetCh < 0 || targetCh >= this.state.chapters.length) {
      return false;
    }
    const cached = this.chapterPagesCache.get(targetCh);
    if (cached === undefined || cached.pages.length === 0) {
      return false;
    }
    const title = this.state.chapters[targetCh].title;
    const targetPage = forward ? 0 : cached.pages.length - 1;
    this.state.currentChapterIndex = targetCh;
    this.state.currentChapterTitle = title;
    this.state.currentChapterText = cached.chapterText;
    this.state.pages = cached.pages;
    this.state.currentPageIndex = targetPage;
    this.emitCurrentLocator();
    this.refreshTurnSlotsSync();
    this.scheduleDeferredAdjacentRefresh();
    return true;
  }

  private cancelDeferredAdjacentRefresh(): void {
    this.adjacentPrefetchSeq += 1;
    if (this.adjacentPrefetchTimerId >= 0) {
      clearTimeout(this.adjacentPrefetchTimerId);
      this.adjacentPrefetchTimerId = -1;
    }
  }

  private scheduleDeferredAdjacentRefresh(customDelayMs?: number): void {
    if (this.state.pages.length === 0) {
      return;
    }
    const centerCh = this.state.currentChapterIndex;
    const step = this.state.typography.columnCount;
    const needNext =
      this.state.currentPageIndex + step >= this.state.pages.length &&
      centerCh + 1 < this.state.chapters.length &&
      !this.chapterPagesCache.has(centerCh + 1);
    const needPrev =
      this.state.currentPageIndex - step < 0 &&
      centerCh - 1 >= 0 &&
      !this.chapterPagesCache.has(centerCh - 1);
    const hasNextOrEnd = centerCh + 1 >= this.state.chapters.length || this.chapterPagesCache.has(centerCh + 1);
    const hasPrevOrStart = centerCh <= 0 || this.chapterPagesCache.has(centerCh - 1);
    if (!needNext && !needPrev && hasNextOrEnd && hasPrevOrStart) {
      return;
    }
    if (this.adjacentPrefetchTimerId >= 0) {
      clearTimeout(this.adjacentPrefetchTimerId);
    }
    const delayMs = customDelayMs !== undefined ? customDelayMs : ((needNext || needPrev) ? 80 : 480);
    const seq = this.adjacentPrefetchSeq;
    this.adjacentPrefetchTimerId = setTimeout(() => {
      this.adjacentPrefetchTimerId = -1;
      if (seq !== this.adjacentPrefetchSeq) {
        return;
      }
      void this.refreshTurnSlotsAsync();
    }, delayMs);
  }

  private async refreshTurnSlotsAsync(): Promise<void> {
    if (this.state.pages.length === 0) {
      return;
    }
    const seq = this.adjacentPrefetchSeq;
    const centerCh = this.state.currentChapterIndex;
    let didPaginateNext = false;
    if (centerCh + 1 < this.state.chapters.length && !this.chapterPagesCache.has(centerCh + 1)) {
      await this.getOrPaginateChapterAsync(centerCh + 1);
      didPaginateNext = true;
    }
    if (seq !== this.adjacentPrefetchSeq || this.state.pages.length === 0) {
      return;
    }
    if (centerCh - 1 >= 0 && !this.chapterPagesCache.has(centerCh - 1)) {
      const yieldMs = this.state.currentPageIndex === 0 ? 16 : (didPaginateNext ? 64 : 16);
      await new Promise<void>((resolve) => {
        setTimeout(() => resolve(), yieldMs);
      });
      if (seq !== this.adjacentPrefetchSeq || this.state.pages.length === 0) {
        return;
      }
      await this.getOrPaginateChapterAsync(centerCh - 1);
    }
    if (seq === this.adjacentPrefetchSeq) {
      this.refreshTurnSlotsSync();
    }
  }

  private buildSpreadSnapshot(
    chapterIndex: number,
    chapterTitle: string,
    allPages: RenderedPage[],
    startPageIndex: number,
    columnCount: number,
    totalChapters: number
  ): PageSpreadSnapshot | null {
    if (startPageIndex < 0 || startPageIndex >= allPages.length) {
      return null;
    }
    const first = allPages[startPageIndex];
    const spreadPages: RenderedPage[] =
      columnCount === 2 && startPageIndex + 1 < allPages.length
        ? [first, allPages[startPageIndex + 1]]
        : [first];
    const totalSpreads = Math.max(1, columnCount === 2 ? Math.ceil(allPages.length / 2) : allPages.length);
    const spreadNumber = columnCount === 2 ? Math.floor(startPageIndex / 2) + 1 : startPageIndex + 1;
    const pageFraction = startPageIndex / Math.max(1, allPages.length);
    const progress = Math.max(0, Math.min(1, (chapterIndex + pageFraction) / totalChapters));
    return {
      chapterIndex,
      chapterTitle,
      pages: spreadPages,
      spreadNumber,
      totalSpreads,
      progressPercent: Math.round(progress * 100),
      startPageIndex,
      bookTitle: this.state.book?.title ?? '',
      slotKey: `${this.state.book?.bookId ?? ''}:${chapterIndex}:${startPageIndex}:${totalSpreads}:${spreadPages.length}:${first.startCharOffset}-${first.endCharOffset}:${first.lines.length}:${computeTypographySignature(this.state.typography)}`,
    };
  }

  private computeLastSpreadIndex(pageCount: number, columnCount: number): number {
    if (pageCount <= 0) {
      return 0;
    }
    const lastIdx = pageCount - 1;
    return columnCount === 2 ? Math.floor(lastIdx / 2) * 2 : lastIdx;
  }

  private emitCurrentLocator(preserveLogicalAnchor: boolean = false): void {
    const page =
      this.state.currentPageIndex >= 0 && this.state.currentPageIndex < this.state.pages.length
        ? this.state.pages[this.state.currentPageIndex]
        : null;
    const pageStart = page !== null ? page.startCharOffset : 0;
    const pageAnchor = page !== null && page.anchorText.length > 0 ? page.anchorText : null;
    if (!preserveLogicalAnchor || this.logicalAnchorCharOffset === null) {
      this.logicalAnchorCharOffset = pageStart;
      this.logicalAnchorText = pageAnchor;
    }
    const charOffset = this.logicalAnchorCharOffset !== null ? this.logicalAnchorCharOffset : pageStart;
    const anchor = this.logicalAnchorText !== null ? this.logicalAnchorText : pageAnchor;
    this.currentLocator = this.buildLocator(
      this.state.currentChapterIndex,
      this.state.currentChapterTitle,
      charOffset,
      anchor
    );
  }

  private buildLocator(
    chapterIndex: number,
    chapterTitle: string,
    charOffset: number,
    anchorText: string | null
  ): Locator {
    const total = Math.max(1, this.state.chapters.length);
    const lastPageStart = this.computeLastSpreadIndex(this.state.pages.length, this.state.typography.columnCount);
    let pageFraction = 0;
    if (this.state.pages.length === 0 || lastPageStart <= 0) {
      pageFraction = chapterIndex >= total - 1 ? 1 : 0;
    } else {
      pageFraction = Math.max(0, Math.min(1, this.state.currentPageIndex / lastPageStart));
    }
    const progress = Math.max(0, Math.min(1, (chapterIndex + pageFraction) / total));
    const fmt = this.state.book?.format ?? 'TXT';
    const isReflowBook = fmt === 'EPUB' || fmt === 'MOBI' || fmt === 'AZW3' || fmt === 'FB2';
    const epubCfi = isReflowBook ? buildEpubCfi(chapterIndex, [4, 2], charOffset) : undefined;
    return {
      format: fmt,
      progressRatio: progress,
      chapterIndex: chapterIndex,
      chapterTitle: chapterTitle,
      charOffset: charOffset,
      anchorText: anchorText,
      epubCfi: epubCfi,
    };
  }

  private extractSpineIndexFlexible(cfi: string | null): number {
    if (!cfi || cfi.trim().length === 0) {
      return -1;
    }
    const exact = extractSpineIndexFromCfi(cfi);
    if (exact >= 0) {
      return exact;
    }
    const match = /^epubcfi\(\/6\/(\d+)/.exec(cfi.trim());
    if (match === null) {
      return -1;
    }
    const step = Number.parseInt(match[1], 10);
    return Number.isInteger(step) && step >= 2 && step % 2 === 0 ? step / 2 - 1 : -1;
  }
}
