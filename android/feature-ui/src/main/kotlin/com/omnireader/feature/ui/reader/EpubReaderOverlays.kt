package com.omnireader.feature.ui.reader

import android.content.Context
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.EpubInternalLinkTarget
import com.omnireader.core.model.HighlightNoteRecord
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
    onOpenWriteNote: (LongPressedParagraphTarget) -> Unit,
    onLookup: (LongPressedParagraphTarget) -> Unit,
    onOpenFootnote: ((LongPressedParagraphTarget) -> Unit)? = null,
    onCopyQuote: (LongPressedParagraphTarget) -> Unit,
    onDismissCreatingNote: () -> Unit,
    onConfirmCreatingNote: (LongPressedParagraphTarget, String, String) -> Unit,
    selectionRects: List<SelectionRect> = emptyList(),
    chapterTextForSelection: String = "",
    onUpdateLongPressedParagraph: ((LongPressedParagraphTarget) -> Unit)? = null,
) {
    if (longPressedParagraph != null) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onDismissLongPress,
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
            val canAdjustRange = chapterTextForSelection.isNotEmpty() && onUpdateLongPressedParagraph != null
            WeReadSelectionActionBar(
                isDark = isDark,
                onPickColor = { colorWire -> onPickColor(longPressedParagraph, colorWire) },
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
            initialColorWire = creatingNoteTarget.second.ifBlank { AnnotationColor.YELLOW.wireValue },
            onDismiss = onDismissCreatingNote,
            onConfirm = { noteText, colorWire -> onConfirmCreatingNote(target, noteText, colorWire) },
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
            onDismiss = onDismissEditHighlight,
            onConfirm = { noteText, colorWire ->
                onSaveEditHighlight(editingHighlightTarget, noteText, colorWire)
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
