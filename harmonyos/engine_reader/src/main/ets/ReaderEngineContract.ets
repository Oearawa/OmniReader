import { Book, BookFormat, Locator } from 'core_model';

/**
 * Unified format-agnostic ReaderEngine contract (enforces engine isolation).
 *  - TXT / WEB -> TxtEngine (ArkUI Canvas pagination, F005)
 *  - EPUB      -> EpubEngine (ArkWeb + shared/epub-runtime, F008)
 *  - PDF       -> PdfEngine (@kit.PDFKit, F007)
 */
export interface ReaderEngine {
  readonly engineName: string;
  readonly supportedFormats: BookFormat[];
  open(book: Book, initialLocator: Locator | null): Promise<void>;
  goTo(locator: Locator): Promise<void>;
  getCurrentLocator(): Locator | null;
  close(): Promise<void>;
}

export class PlaceholderReaderEngine implements ReaderEngine {
  readonly engineName: string;
  readonly supportedFormats: BookFormat[];
  private currentLocator: Locator | null = null;

  constructor(engineName: string, supportedFormats: BookFormat[]) {
    this.engineName = engineName;
    this.supportedFormats = supportedFormats;
  }

  async open(book: Book, initialLocator: Locator | null): Promise<void> {
    if (!this.supportedFormats.includes(book.format)) {
      throw new Error(`${this.engineName} does not support format ${book.format}`);
    }
    this.currentLocator = initialLocator ?? book.currentLocator ?? null;
  }

  async goTo(locator: Locator): Promise<void> {
    if (!this.supportedFormats.includes(locator.format)) {
      throw new Error(`${this.engineName} cannot navigate to locator format ${locator.format}`);
    }
    this.currentLocator = locator;
  }

  getCurrentLocator(): Locator | null {
    return this.currentLocator;
  }

  async close(): Promise<void> {
    this.currentLocator = null;
  }
}
