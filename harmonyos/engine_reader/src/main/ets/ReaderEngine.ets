import { BookFormat } from 'core_model';
import { ReaderEngine } from './ReaderEngineContract';
import { EpubReaderEngine } from './epub/EpubReaderEngine';
import { PdfReaderEngine } from './pdf/PdfReaderEngine';
import { TxtReaderEngine } from './txt/TxtReaderEngine';

export { ReaderEngine, PlaceholderReaderEngine } from './ReaderEngineContract';

export class TxtEngine extends TxtReaderEngine {
  constructor() {
    super();
  }
}

export class EpubEngine extends EpubReaderEngine {
  constructor() {
    super();
  }
}

export class PdfEngine extends PdfReaderEngine {
  constructor() {
    super();
  }
}

export class ReaderEngineRouter {
  private readonly txtEngine: ReaderEngine;
  private readonly epubEngine: ReaderEngine;
  private readonly pdfEngine: ReaderEngine;

  constructor(
    txtEngine: ReaderEngine = new TxtEngine(),
    epubEngine: ReaderEngine = new EpubEngine(),
    pdfEngine: ReaderEngine = new PdfEngine()
  ) {
    this.txtEngine = txtEngine;
    this.epubEngine = epubEngine;
    this.pdfEngine = pdfEngine;
  }

  engineFor(format: BookFormat): ReaderEngine {
    switch (format) {
      case 'TXT':
      case 'WEB':
        return this.txtEngine;
      case 'EPUB':
      case 'MOBI':
      case 'AZW3':
      case 'FB2':
        return this.epubEngine;
      case 'PDF':
        return this.pdfEngine;
    }
  }
}
