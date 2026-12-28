package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.Book
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightStyle
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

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
    isDraggingSelection: Boolean = false,
    onDragSelectionHandle: ((isStartHandle: Boolean, xPx: Float, yPx: Float) -> Unit)? = null,
    chapterTextForSelection: String = "",
    currentSpreadSnapshot: com.omnireader.engine.reader.txt.PageSpreadSnapshot? = null,
    onStepNextPageForSelection: (() -> Unit)? = null,
) {
    var activeStyleWire by remember { mutableStateOf(HighlightStyle.MARKER.wireValue) }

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
        if (isDraggingSelection) {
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
        } else {
            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxSize()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = { onLongPressedParagraphChange(null) },
                    ),
            ) {
                val density = LocalDensity.current
                val defaultBarHeightPx = with(density) { 148.dp.toPx() }
                var measuredBarHeightPx by remember { mutableFloatStateOf(defaultBarHeightPx) }
                val topSafeInsetPx = WindowInsets.statusBars.getTop(density).toFloat()
                val bottomSafeInsetPx = WindowInsets.navigationBars.getBottom(density).toFloat()
                val gapPx = with(density) { 12.dp.toPx() }
                val handleClearancePx = with(density) { 34.dp.toPx() }
                val viewportHeightPx = constraints.maxHeight.toFloat()
                val barTopPx = remember(selectionRects, measuredBarHeightPx, viewportHeightPx, topSafeInsetPx, bottomSafeInsetPx) {
                    computeSelectionActionBarTopPx(
                        selectionRects = selectionRects,
                        barHeightPx = measuredBarHeightPx,
                        viewportHeightPx = viewportHeightPx,
                        topSafeInsetPx = topSafeInsetPx,
                        bottomSafeInsetPx = bottomSafeInsetPx,
                        gapPx = gapPx,
                        handleClearancePx = handleClearancePx,
                    )
                }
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
                    if (onDragSelectionHandle != null) {
                        SelectionDragHandlesOverlay(
                            selectionRects = selectionRects,
                            isDark = isDark,
                            onDragSelectionHandle = onDragSelectionHandle,
                        )
                    }
                }
                val canAdjustRange = chapterTextForSelection.isNotEmpty()
                WeReadSelectionActionBar(
                isDark = isDark,
                selectedStyleWire = activeStyleWire,
                onPickStyle = { styleWire -> activeStyleWire = styleWire },
                onPickColor = { colorWire ->
                    val now = System.currentTimeMillis()
                    val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                        chapterTextForSelection,
                        longPressedParagraph.startCharOffset,
                        longPressedParagraph.endCharOffset,
                    )
                    val newRecord = buildHighlightRecord(
                        bookId = book.bookId,
                        bookFingerprint = bookFingerprint,
                        target = longPressedParagraph,
                        noteText = "",
                        colorWire = colorWire,
                        now = now,
                        styleWire = activeStyleWire,
                        contextPrefix = ctxPrefix,
                        contextSuffix = ctxSuffix,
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
                onExtendNextPage = if (canAdjustRange && onStepNextPageForSelection != null && (currentSpreadSnapshot?.pages?.lastOrNull()?.endCharOffset ?: Int.MAX_VALUE) < chapterTextForSelection.length) {
                    {
                        val nextTarget = extendSelectionToNextPage(longPressedParagraph, chapterTextForSelection, currentSpreadSnapshot)
                        onLongPressedParagraphChange(nextTarget)
                        onStepNextPageForSelection()
                    }
                } else {
                    null
                },
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .offset { IntOffset(0, barTopPx.roundToInt()) }
                        .onSizeChanged { size ->
                            if (size.height > 0) {
                                measuredBarHeightPx = size.height.toFloat()
                            }
                        },
                )
            }
        }
    }

    if (creatingNoteTarget != null) {
        val target = creatingNoteTarget.first
        WeReadAnnotationNoteDialog(
            isDark = isDark,
            quoteText = target.quoteText,
            initialNoteText = "",
            initialColorWire = creatingNoteTarget.second,
            initialStyleWire = activeStyleWire,
            onDismiss = { onCreatingNoteTargetChange(null) },
            onConfirm = { noteText, colorWire ->
                val now = System.currentTimeMillis()
                val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                    chapterTextForSelection,
                    target.startCharOffset,
                    target.endCharOffset,
                )
                val rec = buildHighlightRecord(
                    bookId = book.bookId,
                    bookFingerprint = bookFingerprint,
                    target = target,
                    noteText = noteText,
                    colorWire = colorWire,
                    now = now,
                    styleWire = activeStyleWire,
                    contextPrefix = ctxPrefix,
                    contextSuffix = ctxSuffix,
                )
                onCreatingNoteTargetChange(null)
                upsertHighlightAndReload(rec, "已保存想法")
            },
            onConfirmFull = { noteText, colorWire, styleWire, tags ->
                activeStyleWire = styleWire
                val now = System.currentTimeMillis()
                val (ctxPrefix, ctxSuffix) = extractHighlightContext(
                    chapterTextForSelection,
                    target.startCharOffset,
                    target.endCharOffset,
                )
                val rec = buildHighlightRecord(
                    bookId = book.bookId,
                    bookFingerprint = bookFingerprint,
                    target = target,
                    noteText = noteText,
                    colorWire = colorWire,
                    now = now,
                    styleWire = styleWire,
                    tags = tags,
                    contextPrefix = ctxPrefix,
                    contextSuffix = ctxSuffix,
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
            initialStyleWire = editingHighlightTarget.style,
            initialTags = editingHighlightTarget.tags,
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
            onConfirmFull = { noteText, colorWire, styleWire, tags ->
                activeStyleWire = styleWire
                val now = System.currentTimeMillis()
                val targetId = editingHighlightTarget.id
                onEditingHighlightTargetChange(null)
                scope.launch {
                    if (persistenceCoordinator != null) {
                        persistenceCoordinator.updateHighlightNoteAndColor(targetId, noteText, colorWire, now, styleWire, tags)
                        onHighlightNotesChange(persistenceCoordinator.loadHighlights(book.bookId))
                    } else {
                        onHighlightNotesChange(
                            highlightNotes.map { item ->
                                if (item.id == targetId) {
                                    item.copy(noteText = noteText, color = colorWire, style = styleWire, tags = tags, updatedAt = now)
                                } else {
                                    item
                                }
                            },
                        )
                    }
                    onBumpAnnotationRevision()
                    onShowBoundaryHint("已更新笔记")
                }
            },
            onDelete = {
                val now = System.currentTimeMillis()
                val targetId = editingHighlightTarget.id
                onEditingHighlightTargetChange(null)
                scope.launch {
                    if (persistenceCoordinator != null) {
                        persistenceCoordinator.deleteHighlight(targetId, now)
                        onHighlightNotesChange(persistenceCoordinator.loadHighlights(book.bookId))
                    } else {
                        onHighlightNotesChange(highlightNotes.filterNot { it.id == targetId })
                    }
                    onBumpAnnotationRevision()
                    onShowBoundaryHint("已删除划线")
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
    styleWire: String = HighlightStyle.MARKER.wireValue,
    tags: List<String> = emptyList(),
    contextPrefix: String = "",
    contextSuffix: String = "",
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
    style = HighlightStyle.fromWireValue(styleWire).wireValue,
    tags = tags,
    contextPrefix = contextPrefix,
    contextSuffix = contextSuffix,
    createdAt = now,
    updatedAt = now,
    deleted = false,
)

@Composable
internal fun SelectionDragHandlesOverlay(
    selectionRects: List<SelectionRect>,
    isDark: Boolean,
    onDragSelectionHandle: (isStartHandle: Boolean, xPx: Float, yPx: Float) -> Unit,
) {
    if (selectionRects.isEmpty()) return
    val firstRect = selectionRects.first()
    val lastRect = selectionRects.last()
    val latestRects by rememberUpdatedState(selectionRects)
    val latestOnDrag by rememberUpdatedState(onDragSelectionHandle)
    val density = LocalDensity.current
    val handleBoxPx = with(density) { 40.dp.toPx() }
    val handleColor = if (isDark) Color(0xFF64B5F6) else Color(0xFF1B88EE)

    Box(
        modifier = Modifier
            .offset {
                IntOffset(
                    x = (firstRect.leftPx - handleBoxPx * 0.5f).roundToInt(),
                    y = (firstRect.bottomPx - handleBoxPx * 0.25f).roundToInt(),
                )
            }
            .size(40.dp)
            .pointerInput(Unit) {
                var dragX = 0f
                var dragY = 0f
                detectDragGestures(
                    onDragStart = {
                        val r = latestRects.firstOrNull()
                        if (r != null) {
                            dragX = r.leftPx
                            dragY = (r.topPx + r.bottomPx) * 0.5f
                        }
                    },
                    onDrag = { change, dragAmount ->
                        change.consume()
                        dragX += dragAmount.x
                        dragY += dragAmount.y
                        latestOnDrag(true, dragX, dragY)
                    },
                )
            },
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cx = size.width * 0.5f
            val cy = size.height * 0.45f
            drawCircle(color = handleColor, radius = 7.dp.toPx(), center = Offset(cx, cy))
            drawLine(
                color = handleColor,
                start = Offset(cx, 0f),
                end = Offset(cx, cy),
                strokeWidth = 2.dp.toPx(),
            )
        }
    }

    Box(
        modifier = Modifier
            .offset {
                IntOffset(
                    x = (lastRect.rightPx - handleBoxPx * 0.5f).roundToInt(),
                    y = (lastRect.bottomPx - handleBoxPx * 0.25f).roundToInt(),
                )
            }
            .size(40.dp)
            .pointerInput(Unit) {
                var dragX = 0f
                var dragY = 0f
                detectDragGestures(
                    onDragStart = {
                        val r = latestRects.lastOrNull()
                        if (r != null) {
                            dragX = r.rightPx
                            dragY = (r.topPx + r.bottomPx) * 0.5f
                        }
                    },
                    onDrag = { change, dragAmount ->
                        change.consume()
                        dragX += dragAmount.x
                        dragY += dragAmount.y
                        latestOnDrag(false, dragX, dragY)
                    },
                )
            },
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cx = size.width * 0.5f
            val cy = size.height * 0.45f
            drawCircle(color = handleColor, radius = 7.dp.toPx(), center = Offset(cx, cy))
            drawLine(
                color = handleColor,
                start = Offset(cx, 0f),
                end = Offset(cx, cy),
                strokeWidth = 2.dp.toPx(),
            )
        }
    }
}
