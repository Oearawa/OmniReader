import { Book, BookFormat, Locator } from 'core_model';
import { ReaderEngine } from '../ReaderEngineContract';

export type PdfPageLayoutMode = 'SINGLE' | 'DOUBLE';

export interface PdfSearchMatch {
  pageIndex: number;
  matchIndex: number;
  snippet: string;
}

export interface PdfDocumentMeta {
  totalPages: number;
  title?: string;
}

/**
 * Platform-agnostic bridge between `PdfReaderEngine` and `@kit.PDFKit`
 * (`pdfViewManager.PdfController`) or offline Hypium fakes.
 */
export interface PdfPlatformAdapter {
  openDocument(localPath: string, initialPageIndex: number): Promise<PdfDocumentMeta>;
  goToPage(pageIndex: number, scrollYRatio: number): void;
  setPageLayout(layoutMode: PdfPageLayoutMode): void;
  setZoom(zoomScale: number): void;
  searchText(query: string): Promise<PdfSearchMatch[]>;
  clearSearch(): void;
  closeDocument(): void;
}

export class NoOpPdfPlatformAdapter implements PdfPlatformAdapter {
  private readonly defaultPages: number;

  constructor(defaultPages: number = 1) {
    this.defaultPages = Math.max(1, defaultPages);
  }

  async openDocument(_localPath: string, _initialPageIndex: number): Promise<PdfDocumentMeta> {
    return { totalPages: this.defaultPages };
  }

  goToPage(_pageIndex: number, _scrollYRatio: number): void {}
  setPageLayout(_layoutMode: PdfPageLayoutMode): void {}
  setZoom(_zoomScale: number): void {}
  async searchText(_query: string): Promise<PdfSearchMatch[]> {
    return [];
  }
  clearSearch(): void {}
  closeDocument(): void {}
}

export interface PdfReaderState {
  book: Book | null;
  totalPages: number;
  currentPageIndex: number;
  scrollYRatio: number;
  layoutMode: PdfPageLayoutMode;
  zoomScale: number;
  searchQuery: string;
  searchMatches: PdfSearchMatch[];
  currentSearchMatchIndex: number;
  isLoading: boolean;
  errorMessage: string | null;
}

export const PDF_MIN_ZOOM: number = 0.5;
export const PDF_MAX_ZOOM: number = 4.0;
export const PDF_ZOOM_STEP: number = 0.25;

export function clampPdfScrollY(ratio: number): number {
  if (!Number.isFinite(ratio)) {
    return 0;
  }
  return Math.max(0, Math.min(1, ratio));
}

export function getPdfPageStep(layoutMode: PdfPageLayoutMode): number {
  return layoutMode === 'DOUBLE' ? 2 : 1;
}

/**
 * Unified HarmonyOS PDF `ReaderEngine` implementation managing 0-based `pageIndex`,
 * `scrollYRatio` in `[0.0, 1.0]`, single/double layout mode, zoom bounds,
 * search navigation, and WebDAV-compatible `Locator` emission.
 */
export class PdfReaderEngine implements ReaderEngine {
  readonly engineName: string = 'PdfEngine (@kit.PDFKit)';
  readonly supportedFormats: BookFormat[] = ['PDF'];

  private adapter: PdfPlatformAdapter;
  private currentLocator: Locator | null = null;
  private state: PdfReaderState;

  constructor(adapter: PdfPlatformAdapter = new NoOpPdfPlatformAdapter()) {
    this.adapter = adapter;
    this.state = this.createEmptyState('SINGLE');
  }

  private createEmptyState(layoutMode: PdfPageLayoutMode): PdfReaderState {
    return {
      book: null,
      totalPages: 1,
      currentPageIndex: 0,
      scrollYRatio: 0,
      layoutMode: layoutMode,
      zoomScale: 1.0,
      searchQuery: '',
      searchMatches: [],
      currentSearchMatchIndex: -1,
      isLoading: false,
      errorMessage: null,
    };
  }

  getState(): PdfReaderState {
    return this.state;
  }

  getCurrentLocator(): Locator | null {
    return this.currentLocator;
  }

  private searchSeq: number = 0;

  attachAdapter(newAdapter: PdfPlatformAdapter): void {
    if (this.adapter !== newAdapter) {
      try {
        this.adapter.closeDocument();
      } catch {
        // Ignore previous adapter close error
      }
    }
    this.adapter = newAdapter;
    this.adapter.setPageLayout(this.state.layoutMode);
    this.adapter.setZoom(this.state.zoomScale);
    if (this.state.book !== null) {
      this.adapter.goToPage(this.state.currentPageIndex, this.state.scrollYRatio);
    }
  }

  async open(book: Book, initialLocator: Locator | null): Promise<void> {
    if (!this.supportedFormats.includes(book.format)) {
      throw new Error(`${this.engineName} does not support format ${book.format}`);
    }
    await this.close();
    this.state.book = book;
    this.state.isLoading = true;
    this.state.errorMessage = null;

    const targetLocator = initialLocator ?? book.currentLocator ?? null;
    const requestedPage = Math.max(0, targetLocator?.pageIndex ?? 0);
    const requestedScrollY = clampPdfScrollY(targetLocator?.scrollYRatio ?? 0);

    try {
      const path = book.localPath ?? '';
      let meta: PdfDocumentMeta;
      if (path.length > 0) {
        meta = await this.adapter.openDocument(path, requestedPage);
      } else {
        meta = { totalPages: Math.max(1, book.totalChapters), title: book.title };
      }

      const safeTotal = Math.max(1, meta.totalPages);
      const safePage = Math.max(0, Math.min(requestedPage, safeTotal - 1));
      this.state.totalPages = safeTotal;
      this.state.currentPageIndex = safePage;
      this.state.scrollYRatio = requestedScrollY;
      this.state.isLoading = false;

      this.adapter.setPageLayout(this.state.layoutMode);
      this.adapter.setZoom(this.state.zoomScale);
      this.adapter.goToPage(safePage, requestedScrollY);
      this.emitCurrentLocator();
    } catch (err) {
      this.state.isLoading = false;
      this.state.errorMessage = '无法打开 PDF 文档';
    }
  }

  async goTo(locator: Locator): Promise<void> {
    if (!this.supportedFormats.includes(locator.format)) {
      throw new Error(`${this.engineName} cannot navigate to locator format ${locator.format}`);
    }
    const maxPage = Math.max(0, this.state.totalPages - 1);
    const safePage = Math.max(0, Math.min(locator.pageIndex ?? this.state.currentPageIndex, maxPage));
    const safeScroll = clampPdfScrollY(locator.scrollYRatio ?? 0);

    this.state.currentPageIndex = safePage;
    this.state.scrollYRatio = safeScroll;
    this.adapter.goToPage(safePage, safeScroll);
    this.emitCurrentLocator();
  }

  nextPage(): boolean {
    const maxIndex = Math.max(0, this.state.totalPages - 1);
    if (this.state.currentPageIndex >= maxIndex) {
      return false;
    }
    const step = getPdfPageStep(this.state.layoutMode);
    const target = Math.min(maxIndex, this.state.currentPageIndex + step);
    this.state.currentPageIndex = target;
    this.state.scrollYRatio = 0;
    this.adapter.goToPage(target, 0);
    this.emitCurrentLocator();
    return true;
  }

  previousPage(): boolean {
    if (this.state.currentPageIndex <= 0) {
      return false;
    }
    const step = getPdfPageStep(this.state.layoutMode);
    const target = Math.max(0, this.state.currentPageIndex - step);
    this.state.currentPageIndex = target;
    this.state.scrollYRatio = 0;
    this.adapter.goToPage(target, 0);
    this.emitCurrentLocator();
    return true;
  }

  setLayoutMode(mode: PdfPageLayoutMode): void {
    if (this.state.layoutMode === mode) {
      return;
    }
    this.state.layoutMode = mode;
    this.adapter.setPageLayout(mode);
  }

  setZoom(zoomScale: number): void {
    const safeZoom = Number.isFinite(zoomScale) ? zoomScale : 1.0;
    const clamped = Math.max(PDF_MIN_ZOOM, Math.min(PDF_MAX_ZOOM, safeZoom));
    this.state.zoomScale = clamped;
    this.adapter.setZoom(clamped);
  }

  zoomIn(step: number = PDF_ZOOM_STEP): void {
    this.setZoom(this.state.zoomScale + step);
  }

  zoomOut(step: number = PDF_ZOOM_STEP): void {
    this.setZoom(this.state.zoomScale - step);
  }

  resetZoom(): void {
    this.setZoom(1.0);
  }

  async search(query: string): Promise<PdfSearchMatch[]> {
    const seq = ++this.searchSeq;
    const trimmed = query.trim();
    if (trimmed.length === 0) {
      this.clearSearch();
      return [];
    }
    let matches: PdfSearchMatch[] = [];
    try {
      matches = await this.adapter.searchText(trimmed);
    } catch {
      matches = [];
    }
    if (seq !== this.searchSeq) {
      return [];
    }
    this.state.searchQuery = trimmed;
    this.state.searchMatches = matches;
    this.state.currentSearchMatchIndex = matches.length > 0 ? 0 : -1;
    if (matches.length > 0) {
      this.jumpToSearchMatch(0);
    }
    return matches;
  }

  nextSearchMatch(): boolean {
    if (this.state.searchMatches.length === 0) {
      return false;
    }
    const next = (this.state.currentSearchMatchIndex + 1) % this.state.searchMatches.length;
    this.jumpToSearchMatch(next);
    return true;
  }

  previousSearchMatch(): boolean {
    if (this.state.searchMatches.length === 0) {
      return false;
    }
    const prev =
      this.state.currentSearchMatchIndex <= 0
        ? this.state.searchMatches.length - 1
        : this.state.currentSearchMatchIndex - 1;
    this.jumpToSearchMatch(prev);
    return true;
  }

  clearSearch(): void {
    this.adapter.clearSearch();
    this.state.searchQuery = '';
    this.state.searchMatches = [];
    this.state.currentSearchMatchIndex = -1;
  }

  onPlatformPositionChanged(
    pageIndex: number,
    scrollYRatio: number,
    totalPages?: number
  ): void {
    const safeTotal = Math.max(1, totalPages !== undefined ? totalPages : this.state.totalPages);
    const safePage = Math.max(0, Math.min(pageIndex, safeTotal - 1));
    const safeScroll = clampPdfScrollY(scrollYRatio);
    this.state.totalPages = safeTotal;
    this.state.currentPageIndex = safePage;
    this.state.scrollYRatio = safeScroll;
    this.emitCurrentLocator();
  }

  async close(): Promise<void> {
    this.adapter.closeDocument();
    this.currentLocator = null;
    this.state = this.createEmptyState(this.state.layoutMode);
  }

  private jumpToSearchMatch(matchIdx: number): void {
    if (matchIdx < 0 || matchIdx >= this.state.searchMatches.length) {
      return;
    }
    const match = this.state.searchMatches[matchIdx];
    this.state.currentSearchMatchIndex = matchIdx;
    if (match.pageIndex >= 0) {
      const maxPage = Math.max(0, this.state.totalPages - 1);
      const safePage = Math.max(0, Math.min(match.pageIndex, maxPage));
      this.state.currentPageIndex = safePage;
      this.state.scrollYRatio = 0;
      this.adapter.goToPage(safePage, 0);
    }
    this.emitCurrentLocator();
  }

  private emitCurrentLocator(): void {
    let progress = 1;
    if (this.state.totalPages > 1) {
      if (this.state.currentPageIndex >= this.state.totalPages - 1) {
        progress = 1;
      } else {
        progress = Math.max(
          0,
          Math.min(1, (this.state.currentPageIndex + this.state.scrollYRatio) / (this.state.totalPages - 1))
        );
      }
    }
    this.currentLocator = {
      format: 'PDF',
      progressRatio: progress,
      pageIndex: this.state.currentPageIndex,
      scrollYRatio: this.state.scrollYRatio,
    };
  }
}
