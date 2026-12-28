package com.omnireader.engine.reader

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.Locator
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.pdf.PdfReaderEngine
import com.omnireader.engine.reader.txt.TxtReaderEngine
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Unified format-agnostic ReaderEngine contract (enforces engine isolation).
 * Concrete engines route by BookFormat:
 *  - TXT / WEB -> TxtEngine (custom Canvas pagination, F004)
 *  - EPUB      -> EpubEngine (WebView + shared/epub-runtime, F008)
 *  - PDF       -> PdfEngine (androidx.pdf, F007)
 */
interface ReaderEngine {
    val engineName: String
    val supportedFormats: Set<BookFormat>
    val currentLocator: StateFlow<Locator?>

    suspend fun open(book: Book, initialLocator: Locator?)
    suspend fun goTo(locator: Locator)
    suspend fun close()
}

abstract class PlaceholderReaderEngine(
    override val engineName: String,
    override val supportedFormats: Set<BookFormat>,
) : ReaderEngine {
    private val _currentLocator = MutableStateFlow<Locator?>(null)
    override val currentLocator: StateFlow<Locator?> = _currentLocator.asStateFlow()

    override suspend fun open(book: Book, initialLocator: Locator?) {
        require(book.format in supportedFormats) {
            "$engineName does not support format ${book.format}"
        }
        _currentLocator.value = initialLocator ?: book.currentLocator
    }

    override suspend fun goTo(locator: Locator) {
        require(locator.format in supportedFormats) {
            "$engineName cannot navigate to locator format ${locator.format}"
        }
        _currentLocator.value = locator
    }

    override suspend fun close() {
        _currentLocator.value = null
    }
}

class TxtEngine(
    val delegate: TxtReaderEngine = TxtReaderEngine(),
) : ReaderEngine by delegate

class EpubEngine(
    val delegate: EpubReaderEngine = EpubReaderEngine(),
) : ReaderEngine by delegate

class PdfEngine(
    val delegate: PdfReaderEngine = PdfReaderEngine(),
) : ReaderEngine by delegate

class ReaderEngineRouter(
    private val txtEngine: ReaderEngine = TxtEngine(),
    private val epubEngine: ReaderEngine = EpubEngine(),
    private val pdfEngine: ReaderEngine = PdfEngine(),
) {
    fun engineFor(format: BookFormat): ReaderEngine = when (format) {
        BookFormat.TXT, BookFormat.WEB -> txtEngine
        BookFormat.EPUB, BookFormat.MOBI, BookFormat.AZW3, BookFormat.FB2 -> epubEngine
        BookFormat.PDF -> pdfEngine
    }
}
