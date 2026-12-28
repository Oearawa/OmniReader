package com.omnireader.feature.ui.reader

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.engine.reader.txt.BookSearchHit
import com.omnireader.engine.reader.txt.RenderedImageBlock
import java.io.File
import java.util.concurrent.atomic.AtomicLong

/**
 * Coordinates UI state, overlay dismissal, search/annotation state, and
 * monotonic [sessionGeneration] guards for [EpubReaderScreen] outside composition.
 */
class EpubReaderStateHolder(
    val bookId: String,
    initialThemeWire: String,
    hasSyncCoordinator: Boolean,
) {
    private val generation = AtomicLong(1L)

    @Volatile
    var disposed: Boolean = false
        private set

    val showHudState = mutableStateOf(false)
    var showHud by showHudState

    val activeSheetState = mutableStateOf(ReaderHudSheet.NONE)
    var activeSheet by activeSheetState

    val lastDayThemeWireState = mutableStateOf(
        if (initialThemeWire != "dark") initialThemeWire else "sepia",
    )
    var lastDayThemeWire by lastDayThemeWireState

    val windowBrightnessState = mutableStateOf(0.55f)
    var windowBrightness by windowBrightnessState

    val hasUserNavigatedState = mutableStateOf(false)
    var hasUserNavigated by hasUserNavigatedState

    val bookmarksState = mutableStateOf<List<BookBookmarkRecord>>(emptyList())
    var bookmarks by bookmarksState

    val highlightNotesState = mutableStateOf<List<HighlightNoteRecord>>(emptyList())
    var highlightNotes by highlightNotesState

    val annotationRevisionState = mutableStateOf(0)
    var annotationRevision by annotationRevisionState

    val searchPulseChapterState = mutableStateOf(-1)
    var searchPulseChapter by searchPulseChapterState

    val searchPulseRangeState = mutableStateOf<IntRange?>(null)
    var searchPulseRange by searchPulseRangeState

    val editingHighlightTargetState = mutableStateOf<HighlightNoteRecord?>(null)
    var editingHighlightTarget by editingHighlightTargetState

    val searchQueryState = mutableStateOf("")
    var searchQuery by searchQueryState

    val searchResultsState = mutableStateOf<List<BookSearchHit>>(emptyList())
    var searchResults by searchResultsState

    val isSearchingState = mutableStateOf(false)
    var isSearching by isSearchingState

    val hasSearchedState = mutableStateOf(false)
    var hasSearched by hasSearchedState

    val searchSeqState = mutableStateOf(0)
    var searchSeq by searchSeqState

    val markdownPreviewState = mutableStateOf<String?>(null)
    var markdownPreview by markdownPreviewState

    val customFontsState = mutableStateOf<List<CustomFontRecord>>(emptyList())
    var customFonts by customFontsState

    var extractedDir by mutableStateOf<File?>(null)
    var isExtracting by mutableStateOf(false)
    var illustrationRefreshTick by mutableStateOf(0)
    var lightboxImage by mutableStateOf<RenderedImageBlock?>(null)
    var readerNotice by mutableStateOf<String?>(null)
    var conflictPrompt by mutableStateOf<SyncOutcome.PromptRemoteJump?>(null)
    var initialSyncDone by mutableStateOf(!hasSyncCoordinator)
    var settledInitialCfi by mutableStateOf<String?>(null)
    var longPressedParagraph by mutableStateOf<LongPressedParagraphTarget?>(null)
    var isDraggingSelection by mutableStateOf(false)
    var selectionAnchorOffset by mutableStateOf(-1)
    var lookupTarget by mutableStateOf<Pair<LongPressedParagraphTarget, LookupResult>?>(null)
    var creatingNoteTarget by mutableStateOf<Pair<LongPressedParagraphTarget, String>?>(null)

    fun currentGeneration(): Long = generation.get()

    fun nextSessionGeneration(): Long = generation.incrementAndGet()

    fun isSessionValid(expectedGen: Long): Boolean =
        !disposed && generation.get() == expectedGen

    fun applyLoadedAnnotations(
        expectedGen: Long,
        loadedBookmarks: List<BookBookmarkRecord>,
        loadedHighlights: List<HighlightNoteRecord>,
    ): Boolean {
        if (!isSessionValid(expectedGen)) return false
        bookmarks = loadedBookmarks
        highlightNotes = loadedHighlights
        annotationRevision += 1
        return true
    }

    fun applySearchResults(
        expectedGen: Long,
        expectedSearchSeq: Int,
        hits: List<BookSearchHit>,
    ): Boolean {
        if (!isSessionValid(expectedGen) || searchSeq != expectedSearchSeq) return false
        searchResults = hits
        hasSearched = true
        isSearching = false
        return true
    }

    fun clearSearch() {
        searchSeq += 1
        searchQuery = ""
        searchResults = emptyList()
        isSearching = false
        hasSearched = false
    }

    fun selectSheet(sheet: ReaderHudSheet) {
        activeSheet = sheet
    }

    fun dismissHud() {
        showHud = false
        activeSheet = ReaderHudSheet.NONE
    }

    /**
     * Dismisses the topmost reader overlay (lightbox, dialogs, sheet, or HUD).
     * Returns true if an overlay was dismissed.
     */
    fun dismissTopOverlay(): Boolean {
        if (lightboxImage != null) {
            lightboxImage = null
            return true
        }
        if (markdownPreview != null) {
            markdownPreview = null
            return true
        }
        if (editingHighlightTarget != null) {
            editingHighlightTarget = null
            return true
        }
        if (creatingNoteTarget != null) {
            creatingNoteTarget = null
            return true
        }
        if (lookupTarget != null) {
            lookupTarget = null
            return true
        }
        if (longPressedParagraph != null) {
            longPressedParagraph = null
            return true
        }
        if (activeSheet != ReaderHudSheet.NONE) {
            activeSheet = ReaderHudSheet.NONE
            return true
        }
        if (showHud) {
            showHud = false
            return true
        }
        return false
    }

    fun dispose() {
        disposed = true
        generation.incrementAndGet()
    }
}
