package com.omnireader.feature.ui.reader

import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightStyle
import com.omnireader.engine.reader.epub.EpubCfi

internal fun buildEpubHighlightRecord(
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
    cfiRange = EpubCfi.build(target.chapterIndex, listOf(4, 2), target.startCharOffset),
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
