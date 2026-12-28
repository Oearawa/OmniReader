package com.omnireader.feature.ui.reader

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.omnireader.core.model.Book
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.ReadingJumpPoint
import com.omnireader.core.sync.SyncOutcome
import com.omnireader.engine.reader.txt.BookSearchHit

/**
 * Holds non-rendering peripheral UI state for [TxtReaderScreen] (annotations, search,
 * online source switching/caching, jump-back stack, sync conflict, and overlay flags).
 */
@Stable
internal class TxtReaderPeripheryState(
    book: Book,
) {
    var isBookInShelf by mutableStateOf(book.inBookshelf)
    var showTrialShelfDialog by mutableStateOf(false)
    var selectedCharsetOverride by mutableStateOf(book.charset.orEmpty())
    var jumpBackStack by mutableStateOf<List<ReadingJumpPoint>>(emptyList())
    var chapterError by mutableStateOf<String?>(null)

    var windowBrightness by mutableStateOf(0.55f)
    var boundaryNotice by mutableStateOf<String?>(null)
    var conflictPrompt by mutableStateOf<SyncOutcome.PromptRemoteJump?>(null)
    var customFonts by mutableStateOf<List<CustomFontRecord>>(emptyList())

    var bookmarks by mutableStateOf<List<BookBookmarkRecord>>(emptyList())
    var highlightNotes by mutableStateOf<List<HighlightNoteRecord>>(emptyList())
    var annotationRevision by mutableStateOf(0)
    var searchPulseChapter by mutableStateOf(-1)
    var searchPulseRange by mutableStateOf<IntRange?>(null)
    var longPressedParagraph by mutableStateOf<LongPressedParagraphTarget?>(null)
    var isDraggingSelection by mutableStateOf(false)
    var selectionAnchorOffset by mutableStateOf(-1)
    var lookupTarget by mutableStateOf<Pair<LongPressedParagraphTarget, LookupResult>?>(null)
    var editingHighlightTarget by mutableStateOf<HighlightNoteRecord?>(null)
    var creatingNoteTarget by mutableStateOf<Pair<LongPressedParagraphTarget, String>?>(null)
    var searchQuery by mutableStateOf("")
    var searchResults by mutableStateOf<List<BookSearchHit>>(emptyList())
    var isSearching by mutableStateOf(false)
    var hasSearched by mutableStateOf(false)
    var searchSeq by mutableStateOf(0)
    var markdownPreview by mutableStateOf<String?>(null)

    fun hasBlockingOverlay(showHud: Boolean, activeSheet: ReaderHudSheet): Boolean =
        showHud ||
            activeSheet != ReaderHudSheet.NONE ||
            showTrialShelfDialog ||
            longPressedParagraph != null ||
            creatingNoteTarget != null ||
            editingHighlightTarget != null ||
            lookupTarget != null ||
            markdownPreview != null ||
            conflictPrompt != null

    fun hasTapDismissableOverlay(showHud: Boolean, activeSheet: ReaderHudSheet): Boolean =
        showHud ||
            activeSheet != ReaderHudSheet.NONE ||
            longPressedParagraph != null ||
            lookupTarget != null ||
            editingHighlightTarget != null ||
            creatingNoteTarget != null ||
            markdownPreview != null

    fun dismissTopOverlay(
        showHud: Boolean,
        activeSheet: ReaderHudSheet,
        onClearHud: () -> Unit,
        onClearSheet: () -> Unit,
    ): Boolean = when {
        markdownPreview != null -> { markdownPreview = null; true }
        lookupTarget != null -> { lookupTarget = null; true }
        editingHighlightTarget != null -> { editingHighlightTarget = null; true }
        creatingNoteTarget != null -> { creatingNoteTarget = null; true }
        longPressedParagraph != null -> { longPressedParagraph = null; true }
        showTrialShelfDialog -> { showTrialShelfDialog = false; true }
        activeSheet != ReaderHudSheet.NONE -> { onClearSheet(); true }
        showHud -> { onClearHud(); true }
        else -> false
    }
}

@Composable
internal fun rememberTxtReaderPeripheryState(
    book: Book,
): TxtReaderPeripheryState = remember(book.bookId) {
    TxtReaderPeripheryState(book)
}
