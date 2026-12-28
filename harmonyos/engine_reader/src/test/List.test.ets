import bookSearchEngineTest from './BookSearchEngine.test';
import txtEngineAndPaginatorTest from './TxtEngineAndPaginator.test';
import pdfReaderEngineTest from './PdfReaderEngine.test';
import epubCfiAndEngineTest from './EpubCfiAndEngine.test';
import txtSlotsAndPersistenceRestoreTest from './TxtSlotsAndPersistenceRestore.test';
import epubIllustrationPaginationTest from './EpubIllustrationPagination.test';
import reflowableBookUnpackerTest from './ReflowableBookUnpacker.test';

export default function testsuite(): void {
  txtEngineAndPaginatorTest();
  bookSearchEngineTest();
  pdfReaderEngineTest();
  epubCfiAndEngineTest();
  txtSlotsAndPersistenceRestoreTest();
  epubIllustrationPaginationTest();
  reflowableBookUnpackerTest();
}
