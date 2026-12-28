package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.HighlightNoteRecord
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

@Composable
internal fun TxtReaderAnnotationOverlays(
    context: Context,
    scope: CoroutineScope,
    book: Book,
    bookFingerprint: String,
    isDark: Boolean,
    persistenceCoordinator: AppStatePersistenceCoordinator?,
    highlightNotes: List<HighlightNoteRecord>,
    onHighlightNotesChange: (List<HighlightNoteRecord>) -> Unit,
    onBumpAnnotationRevision: () -> Unit,
    onShowBoundaryHint: (String) -> Unit,
    longPressedParagraph: LongPressedParagraphTarget?,
    onLongPressedParagraphChange: (LongPressedParagraphTarget?) -> Unit,
    creatingNoteTarget: Pair<LongPressedParagraphTarget, String>?,
    onCreatingNoteTargetChange: (Pair<LongPressedParagraphTarget, String>?) -> Unit,
    editingHighlightTarget: HighlightNoteRecord?,
    onEditingHighlightTargetChange: (HighlightNoteRecord?) -> Unit,
    markdownPreview: String?,
    onMarkdownPreviewChange: (String?) -> Unit,
    lookupTarget: Pair<LongPressedParagraphTarget, LookupResult>?,
    onLookupTargetChange: (Pair<LongPressedParagraphTarget, LookupResult>?) -> Unit,
    selectionRects: List<SelectionRect> = emptyList(),
    chapterTextForSelection: String = "",
) {
    fun upsertHighlightAndReload(record: HighlightNoteRecord, hint: String) {
        scope.launch {
            if (persistenceCoordinator != null) {
                persistenceCoordinator.upsertHighlight(record)
                onHighlightNotesChange(persistenceCoordinator.loadHighlights(book.bookId))
            } else {
                onHighlightNotesChange(highlightNotes + record)
            }
            onBumpAnnotationRevision()
            onShowBoundaryHint(hint)
        }
    }

    if (longPressedParagraph != null) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = { onLongPressedParagraphChange(null) },
                ),
        ) {
            if (selectionRects.isNotEmpty()) {
                val highlightFill = if (isDark) Color(0x4D64B5F6) else Color(0x4D1B88EE)
                Canvas(modifier = Modifier.fillMaxSize()) {
                    for (rect in selectionRects) {
                        drawRoundRect(
                            color = highlightFill,
                            topLeft = Offset(rect.leftPx, rect.topPx),
                            size = Size(
                                (rect.rightPx - rect.leftPx).coerceAtLeast(4f),
                                (rect.bottomPx - rect.topPx).coerceAtLeast(4f),
                            ),
                            cornerRadius = CornerRadius(6f, 6f),
                        )
                    }
                }
            }
            val canAdjustRange = chapterTextForSelection.isNotEmpty()
            WeReadSelectionActionBar(
                isDark = isDark,
                onPickColor = { colorWire ->
                    val now = System.currentTimeMillis()
                    val newRecord = buildHighlightRecord(
                        bookId = book.bookId,
                        bookFingerprint = bookFingerprint,
                        target = longPressedParagraph,
                        noteText = "",
                        colorWire = colorWire,
                        now = now,
                    )
                    onLongPressedParagraphChange(null)
                    upsertHighlightAndReload(newRecord, "已添加划线")
                },
                onWriteNote = {
                    onCreatingNoteTargetChange(longPressedParagraph to AnnotationColor.YELLOW.wireValue)
                    onLongPressedParagraphChange(null)
                },
                onLookup = {
                    val target = longPressedParagraph
                    onLongPressedParagraphChange(null)
                    scope.launch {
                        val res = ReaderLookupService().lookup(target.quoteText)
                        onLookupTargetChange(target to res)
                    }
                },
                onCopyQuote = {
                    copyTextToClipboard(context, book.title, longPressedParagraph.quoteText)
                    onLongPressedParagraphChange(null)
                    onShowBoundaryHint("已复制")
                },
                onDismiss = { onLongPressedParagraphChange(null) },
                selectedCharCount = longPressedParagraph.quoteText.length,
                onExpandStart = if (canAdjustRange) {
                    { onLongPressedParagraphChange(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, -1, 0)) }
                } else {
                    null
                },
                onShrinkStart = if (canAdjustRange) {
                    { onLongPressedParagraphChange(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, 1, 0)) }
                } else {
                    null
                },
                onShrinkEnd = if (canAdjustRange) {
                    { onLongPressedParagraphChange(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, 0, -1)) }
                } else {
                    null
                },
                onExpandEnd = if (canAdjustRange) {
                    { onLongPressedParagraphChange(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, 0, 1)) }
                } else {
                    null
                },
                onSelectSentence = if (canAdjustRange) {
                    { onLongPressedParagraphChange(expandSelectionToSentence(longPressedParagraph, chapterTextForSelection)) }
                } else {
                    null
                },
                onSelectParagraph = if (canAdjustRange) {
                    { onLongPressedParagraphChange(expandSelectionToParagraph(longPressedParagraph, chapterTextForSelection)) }
                } else {
                    null
                },
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(top = 72.dp),
            )
        }
    }

    if (creatingNoteTarget != null) {
        val target = creatingNoteTarget.first
        WeReadAnnotationNoteDialog(
            isDark = isDark,
            quoteText = target.quoteText,
            initialNoteText = "",
            initialColorWire = creatingNoteTarget.second,
            onDismiss = { onCreatingNoteTargetChange(null) },
            onConfirm = { noteText, colorWire ->
                val now = System.currentTimeMillis()
                val rec = buildHighlightRecord(
                    bookId = book.bookId,
                    bookFingerprint = bookFingerprint,
                    target = target,
                    noteText = noteText,
                    colorWire = colorWire,
                    now = now,
                )
                onCreatingNoteTargetChange(null)
                upsertHighlightAndReload(rec, "已保存想法")
            },
        )
    }

    if (editingHighlightTarget != null) {
        WeReadAnnotationNoteDialog(
            isDark = isDark,
            quoteText = editingHighlightTarget.quoteText,
            initialNoteText = editingHighlightTarget.noteText,
            initialColorWire = editingHighlightTarget.color,
            onDismiss = { onEditingHighlightTargetChange(null) },
            onConfirm = { noteText, colorWire ->
                val now = System.currentTimeMillis()
                val targetId = editingHighlightTarget.id
                onEditingHighlightTargetChange(null)
                scope.launch {
                    if (persistenceCoordinator != null) {
                        persistenceCoordinator.updateHighlightNoteAndColor(targetId, noteText, colorWire, now)
                        onHighlightNotesChange(persistenceCoordinator.loadHighlights(book.bookId))
                    } else {
                        onHighlightNotesChange(
                            highlightNotes.map { item ->
                                if (item.id == targetId) item.copy(noteText = noteText, color = colorWire, updatedAt = now) else item
                            },
                        )
                    }
                    onBumpAnnotationRevision()
                    onShowBoundaryHint("已更新笔记")
                }
            },
        )
    }

    if (markdownPreview != null) {
        WeReadMarkdownPreviewDialog(
            isDark = isDark,
            markdownText = markdownPreview,
            onCopyAgain = {
                copyTextToClipboard(context, "${book.title} 笔记", markdownPreview)
                onShowBoundaryHint("已复制到剪贴板")
            },
            onDismiss = { onMarkdownPreviewChange(null) },
        )
    }

    if (lookupTarget != null) {
        val (targetPara, lookupRes) = lookupTarget
        WeReadLookupSheet(
            isDark = isDark,
            result = lookupRes,
            onSaveToNote = {
                val now = System.currentTimeMillis()
                val rec = buildHighlightRecord(
                    bookId = book.bookId,
                    bookFingerprint = bookFingerprint,
                    target = targetPara,
                    noteText = "${lookupRes.normalizedQuery}：${lookupRes.summary}",
                    colorWire = AnnotationColor.BLUE.wireValue,
                    now = now,
                )
                onLookupTargetChange(null)
                upsertHighlightAndReload(rec, "已记入笔记")
            },
            onCopyDefinition = {
                copyTextToClipboard(context, lookupRes.normalizedQuery, lookupRes.summary)
                onLookupTargetChange(null)
                onShowBoundaryHint("已复制释义")
            },
            onDismiss = { onLookupTargetChange(null) },
        )
    }
}

private fun buildHighlightRecord(
    bookId: String,
    bookFingerprint: String,
    target: LongPressedParagraphTarget,
    noteText: String,
    colorWire: String,
    now: Long,
): HighlightNoteRecord = HighlightNoteRecord(
    id = "hl-${bookId.hashCode().toUInt()}-${target.chapterIndex}-${target.startCharOffset}-$now",
    bookId = bookId,
    bookFingerprint = bookFingerprint,
    chapterIndex = target.chapterIndex,
    chapterTitle = target.chapterTitle,
    startCharOffset = target.startCharOffset,
    endCharOffset = target.endCharOffset,
    cfiRange = null,
    quoteText = target.quoteText,
    noteText = noteText,
    color = colorWire,
    createdAt = now,
    updatedAt = now,
    deleted = false,
)
