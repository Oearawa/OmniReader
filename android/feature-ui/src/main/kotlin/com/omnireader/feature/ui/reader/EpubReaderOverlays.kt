package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.EpubInternalLinkTarget
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightStyle
import com.omnireader.engine.reader.txt.RenderedImageBlock
import java.io.File

@Composable
internal fun EpubSelectionAndNoteOverlays(
    context: Context,
    isDark: Boolean,
    bookTitle: String,
    longPressedParagraph: LongPressedParagraphTarget?,
    creatingNoteTarget: Pair<LongPressedParagraphTarget, String>?,
    onDismissLongPress: () -> Unit,
    onPickColor: (LongPressedParagraphTarget, String) -> Unit,
    onPickColorWithStyle: ((LongPressedParagraphTarget, String, String) -> Unit)? = null,
    onOpenWriteNote: (LongPressedParagraphTarget) -> Unit,
    onLookup: (LongPressedParagraphTarget) -> Unit,
    onOpenFootnote: ((LongPressedParagraphTarget) -> Unit)? = null,
    onCopyQuote: (LongPressedParagraphTarget) -> Unit,
    onDismissCreatingNote: () -> Unit,
    onConfirmCreatingNote: (LongPressedParagraphTarget, String, String) -> Unit,
    onConfirmCreatingNoteFull: ((LongPressedParagraphTarget, String, String, String, List<String>) -> Unit)? = null,
    selectionRects: List<SelectionRect> = emptyList(),
    isDraggingSelection: Boolean = false,
    onDragSelectionHandle: ((isStartHandle: Boolean, xPx: Float, yPx: Float) -> Unit)? = null,
    chapterTextForSelection: String = "",
    onUpdateLongPressedParagraph: ((LongPressedParagraphTarget) -> Unit)? = null,
    currentSpreadSnapshot: com.omnireader.engine.reader.txt.PageSpreadSnapshot? = null,
    onStepNextPageForSelection: (() -> Unit)? = null,
) {
    var activeStyleWire by remember { mutableStateOf(HighlightStyle.MARKER.wireValue) }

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
                        onClick = onDismissLongPress,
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
                val canAdjustRange = chapterTextForSelection.isNotEmpty() && onUpdateLongPressedParagraph != null
                WeReadSelectionActionBar(
                isDark = isDark,
                selectedStyleWire = activeStyleWire,
                onPickStyle = { styleWire -> activeStyleWire = styleWire },
                onPickColor = { colorWire ->
                    if (onPickColorWithStyle != null) {
                        onPickColorWithStyle(longPressedParagraph, colorWire, activeStyleWire)
                    } else {
                        onPickColor(longPressedParagraph, colorWire)
                    }
                },
                onWriteNote = { onOpenWriteNote(longPressedParagraph) },
                onLookup = { onLookup(longPressedParagraph) },
                onOpenFootnote = onOpenFootnote?.let { cb -> { cb(longPressedParagraph) } },
                onCopyQuote = { onCopyQuote(longPressedParagraph) },
                onDismiss = onDismissLongPress,
                selectedCharCount = longPressedParagraph.quoteText.length,
                onExpandStart = if (canAdjustRange) {
                    { onUpdateLongPressedParagraph?.invoke(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, -1, 0)) }
                } else {
                    null
                },
                onShrinkStart = if (canAdjustRange) {
                    { onUpdateLongPressedParagraph?.invoke(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, 1, 0)) }
                } else {
                    null
                },
                onShrinkEnd = if (canAdjustRange) {
                    { onUpdateLongPressedParagraph?.invoke(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, 0, -1)) }
                } else {
                    null
                },
                onExpandEnd = if (canAdjustRange) {
                    { onUpdateLongPressedParagraph?.invoke(adjustSelectionRange(longPressedParagraph, chapterTextForSelection, 0, 1)) }
                } else {
                    null
                },
                onSelectSentence = if (canAdjustRange) {
                    { onUpdateLongPressedParagraph?.invoke(expandSelectionToSentence(longPressedParagraph, chapterTextForSelection)) }
                } else {
                    null
                },
                onSelectParagraph = if (canAdjustRange) {
                    { onUpdateLongPressedParagraph?.invoke(expandSelectionToParagraph(longPressedParagraph, chapterTextForSelection)) }
                } else {
                    null
                },
                onExtendNextPage = if (canAdjustRange && onStepNextPageForSelection != null && (currentSpreadSnapshot?.pages?.lastOrNull()?.endCharOffset ?: Int.MAX_VALUE) < chapterTextForSelection.length) {
                    {
                        val nextTarget = extendSelectionToNextPage(longPressedParagraph, chapterTextForSelection, currentSpreadSnapshot)
                        onUpdateLongPressedParagraph?.invoke(nextTarget)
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
            initialColorWire = creatingNoteTarget.second.ifBlank { AnnotationColor.YELLOW.wireValue },
            initialStyleWire = activeStyleWire,
            onDismiss = onDismissCreatingNote,
            onConfirm = { noteText, colorWire -> onConfirmCreatingNote(target, noteText, colorWire) },
            onConfirmFull = if (onConfirmCreatingNoteFull != null) {
                { noteText, colorWire, styleWire, tags ->
                    activeStyleWire = styleWire
                    onConfirmCreatingNoteFull(target, noteText, colorWire, styleWire, tags)
                }
            } else {
                null
            },
        )
    }
}

@Composable
internal fun EpubReaderAuxOverlays(
    isDark: Boolean,
    bookId: String,
    bookTitle: String,
    bookFingerprint: String,
    extractedDir: File?,
    editingHighlightTarget: HighlightNoteRecord?,
    lookupTarget: Pair<LongPressedParagraphTarget, LookupResult>?,
    lightboxImage: RenderedImageBlock?,
    markdownPreview: String?,
    onDismissEditHighlight: () -> Unit,
    onSaveEditHighlight: (HighlightNoteRecord, String, String) -> Unit,
    onSaveEditHighlightFull: ((HighlightNoteRecord, String, String, String, List<String>) -> Unit)? = null,
    onDeleteEditHighlight: ((HighlightNoteRecord) -> Unit)? = null,
    onDismissLookup: () -> Unit,
    onSaveLookupToNote: (LongPressedParagraphTarget, LookupResult) -> Unit,
    onCopyLookup: (LookupResult) -> Unit,
    onDismissLightbox: () -> Unit,
    onCopyMarkdown: (String) -> Unit,
    onDismissMarkdown: () -> Unit,
) {
    if (editingHighlightTarget != null) {
        WeReadAnnotationNoteDialog(
            isDark = isDark,
            quoteText = editingHighlightTarget.quoteText,
            initialNoteText = editingHighlightTarget.noteText,
            initialColorWire = editingHighlightTarget.color,
            initialStyleWire = editingHighlightTarget.style,
            initialTags = editingHighlightTarget.tags,
            onDismiss = onDismissEditHighlight,
            onConfirm = { noteText, colorWire ->
                onSaveEditHighlight(editingHighlightTarget, noteText, colorWire)
            },
            onConfirmFull = if (onSaveEditHighlightFull != null) {
                { noteText, colorWire, styleWire, tags ->
                    onSaveEditHighlightFull(editingHighlightTarget, noteText, colorWire, styleWire, tags)
                }
            } else {
                null
            },
            onDelete = if (onDeleteEditHighlight != null) {
                { onDeleteEditHighlight(editingHighlightTarget) }
            } else {
                null
            },
        )
    }

    if (lookupTarget != null) {
        val (targetPara, lookupRes) = lookupTarget
        WeReadLookupSheet(
            isDark = isDark,
            result = lookupRes,
            onSaveToNote = { onSaveLookupToNote(targetPara, lookupRes) },
            onCopyDefinition = { onCopyLookup(lookupRes) },
            onDismiss = onDismissLookup,
        )
    }

    if (lightboxImage != null) {
        EpubIllustrationLightbox(
            relPath = lightboxImage.relPath,
            altText = lightboxImage.altText,
            extractedDir = extractedDir,
            onDismiss = onDismissLightbox,
        )
    }

    if (markdownPreview != null) {
        WeReadMarkdownPreviewDialog(
            isDark = isDark,
            markdownText = markdownPreview,
            onCopyAgain = { onCopyMarkdown(markdownPreview) },
            onDismiss = onDismissMarkdown,
        )
    }
}

@Composable
fun ReaderFootnotePopup(
    footnote: com.omnireader.core.model.EpubFootnoteEntry,
    isDark: Boolean,
    footnoteLinks: List<Pair<String, EpubInternalLinkTarget>> = emptyList(),
    onJumpToLink: ((EpubInternalLinkTarget) -> Unit)? = null,
    onJumpToSource: (() -> Unit)? = null,
    onDismiss: () -> Unit,
) {
    val bgColor = if (isDark) Color(0xFF1F2227) else Color(0xFFFCFBF8)
    val titleColor = if (isDark) Color(0xFFE8E6E1) else Color(0xFF1F2329)
    val bodyColor = if (isDark) Color(0xFFC5C8CE) else Color(0xFF42474F)
    val accentColor = Color(0xFF1A82D2)
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = bgColor,
        title = {
            Text(
                text = footnote.label,
                color = titleColor,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
            )
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = footnote.content,
                    color = bodyColor,
                    fontSize = 14.sp,
                    lineHeight = 22.sp,
                )
                if (footnoteLinks.isNotEmpty() && onJumpToLink != null) {
                    footnoteLinks.forEach { (label, target) ->
                        Text(
                            text = "跳转：$label",
                            color = accentColor,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clickable {
                                    onJumpToLink(target)
                                    onDismiss()
                                }
                                .padding(vertical = 2.dp),
                        )
                    }
                }
            }
        },
        confirmButton = {
            androidx.compose.material3.TextButton(onClick = onDismiss) {
                Text("关闭", color = accentColor)
            }
        },
        dismissButton = if (onJumpToSource != null) {
            {
                androidx.compose.material3.TextButton(
                    onClick = {
                        onJumpToSource()
                        onDismiss()
                    },
                ) {
                    Text("跳转原文", color = accentColor)
                }
            }
        } else {
            null
        },
    )
}
