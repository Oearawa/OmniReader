package com.omnireader.feature.ui.reader

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.EpubFootnoteAndLinkResolver
import com.omnireader.core.model.EpubInternalLinkTarget
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.sync.WebDavConfig
import com.omnireader.engine.reader.epub.EpubPackage
import com.omnireader.engine.reader.epub.EpubTextExtractor
import com.omnireader.engine.reader.txt.ChapterContentSource
import com.omnireader.engine.reader.txt.PageTurnFrameSnapshot
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.zip.ZipFile
import kotlin.math.abs

internal fun buildEpubLegacyHighlights(notes: List<HighlightNoteRecord>): List<HighlightRecord> =
    notes.filter { !it.deleted && !it.cfiRange.isNullOrBlank() }.map { hl ->
        HighlightRecord(
            id = hl.id,
            createdAt = hl.createdAt,
            color = hl.color,
            quote = hl.quoteText,
            note = hl.noteText.takeIf { it.isNotBlank() },
            locator = Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.0,
                chapterIndex = hl.chapterIndex,
                chapterTitle = hl.chapterTitle,
                charOffset = hl.startCharOffset,
                epubCfi = hl.cfiRange,
            ),
        )
    }

internal fun buildEpubSyncRecord(
    book: Book,
    webDavConfig: WebDavConfig?,
    activeLocator: Locator?,
    highlights: List<HighlightRecord>,
    updatedAtOverride: Long? = null,
): SyncRecord? {
    val cfg = webDavConfig ?: return null
    val loc = activeLocator ?: return null
    return SyncRecord(
        schemaVersion = 1,
        bookId = book.bookId,
        bookTitle = book.title,
        bookAuthor = book.author,
        format = book.format,
        deviceId = cfg.deviceId,
        deviceName = cfg.deviceName,
        platform = SyncPlatform.ANDROID,
        updatedAt = updatedAtOverride ?: System.currentTimeMillis(),
        locator = loc,
        highlights = highlights,
    )
}

internal suspend fun loadEpubChapterRawHtml(
    book: Book,
    pkg: EpubPackage?,
    localExtractedDir: File?,
    chapterIndex: Int,
): String {
    val spineItem = pkg?.spine?.getOrNull(chapterIndex) ?: return ""
    return withContext(Dispatchers.IO) {
        val fromCache = localExtractedDir?.let { d ->
            EpubExtractedCache.resolveRawBookEntry(d, spineItem.href).file
                ?.takeIf { it.isFile }
                ?.readText(Charsets.UTF_8)
        }
        fromCache ?: book.localPath?.let { p ->
            runCatching {
                ZipFile(File(p)).use { zf ->
                    val entry = com.omnireader.engine.reader.epub.EpubPackageParser.findZipEntry(zf, spineItem.href)
                        ?: return@use null
                    zf.getInputStream(entry).bufferedReader(Charsets.UTF_8).readText()
                }
            }.getOrNull()
        }
    }.orEmpty()
}

internal fun resolveFootnoteInternalJumpLinks(
    rawHtml: String,
    footnoteId: String,
    currentChapterIndex: Int,
    chapterHrefs: List<String>,
): List<Pair<String, EpubInternalLinkTarget>> {
    if (rawHtml.isBlank() || footnoteId.isBlank()) return emptyList()
    val escapedId = Regex.escape(footnoteId)
    val blockRegex = Regex(
        """<(aside|div|li|p)\b[^>]*\bid\s*=\s*["']$escapedId["'][^>]*>([\s\S]*?)</\1>""",
        setOf(RegexOption.IGNORE_CASE),
    )
    val bodyHtml = blockRegex.find(rawHtml)?.groupValues?.get(2).orEmpty()
    if (bodyHtml.isBlank()) return emptyList()
    val links = EpubFootnoteAndLinkResolver.extractInternalLinksFromHtml(bodyHtml)
    val resolved = mutableListOf<Pair<String, EpubInternalLinkTarget>>()
    val seen = LinkedHashSet<String>()
    for (link in links) {
        val target = EpubFootnoteAndLinkResolver.resolveInternalLinkTarget(
            rawHref = link.rawHref,
            currentChapterIndex = currentChapterIndex,
            chapterHrefs = chapterHrefs,
        ) ?: continue
        val key = "${target.resolvedChapterIndex}#${target.anchorId.orEmpty()}"
        if (!seen.add(key)) continue
        val label = link.label.trim().ifEmpty {
            if (target.resolvedChapterIndex != currentChapterIndex) {
                "第 ${target.resolvedChapterIndex + 1} 节"
            } else {
                target.anchorId ?: link.rawHref
            }
        }
        resolved.add(label to target)
    }
    return resolved
}

internal fun buildEpubStructuredChapterSource(
    book: Book,
    pkg: EpubPackage?,
    localExtractedDir: File?,
): Pair<List<String>, ChapterContentSource> {
    val spineItems = pkg?.spine.orEmpty()
    val spineTitles = spineItems.mapIndexed { idx, _ ->
        pkg?.toc?.firstOrNull { it.spineIndex == idx && it.title.isNotBlank() }?.title
            ?: "第 ${idx + 1} 节"
    }
    val structuredSource = object : ChapterContentSource {
        override suspend fun loadChapterContent(chapterIndex: Int): String {
            val spineItem = spineItems.getOrNull(chapterIndex) ?: return ""
            val fallbackTitle = spineTitles.getOrNull(chapterIndex) ?: "第 ${chapterIndex + 1} 节"
            val rawHtml = loadEpubChapterRawHtml(book, pkg, localExtractedDir, chapterIndex)
            val extracted = EpubTextExtractor.extractStructuredText(rawHtml, spineItem.href)
            return extracted.ifBlank { fallbackTitle }
        }
    }
    return spineTitles to structuredSource
}

internal data class EpubIllustrationDecodeResult(
    val anyDecoded: Boolean,
    val aspectChanged: Boolean,
)

internal suspend fun resolveEpubChapterAnchorOffset(
    book: Book,
    pkg: EpubPackage?,
    localExtractedDir: File?,
    spineIndex: Int,
    fragment: String?,
): Int {
    if (fragment.isNullOrBlank()) return 0
    val spineItem = pkg?.spine?.getOrNull(spineIndex) ?: return 0
    val rawHtml = loadEpubChapterRawHtml(book, pkg, localExtractedDir, spineIndex)
    if (rawHtml.isBlank()) return 0
    val extracted = EpubTextExtractor.extractStructuredTextWithAnchors(rawHtml, spineItem.href)
    return EpubTextExtractor.resolveAnchorOffset(extracted.anchorOffsets, fragment) ?: 0
}

internal suspend fun decodeEpubImagesList(
    images: List<com.omnireader.engine.reader.txt.RenderedImageBlock>,
    illustrationCache: EpubIllustrationBitmapCache,
): EpubIllustrationDecodeResult {
    val distinct = images.distinctBy { it.relPath }
    if (distinct.isEmpty()) return EpubIllustrationDecodeResult(anyDecoded = false, aspectChanged = false)
    var anyDecoded = false
    var aspectChanged = false
    for (img in distinct) {
        val layoutRatio = if (img.height > 1f) img.width / img.height else 0f
        val cachedBmp = illustrationCache.getCachedBitmap(img.relPath, img.width.toInt(), img.height.toInt())
        if (cachedBmp != null) {
            val cachedRatio = illustrationCache.getAspectRatio(img.relPath)?.coerceIn(0.4f, 3.0f)
            if (cachedRatio != null && (layoutRatio <= 0f || abs(layoutRatio - cachedRatio) > 0.04f)) {
                aspectChanged = true
            }
            continue
        }
        if (!illustrationCache.tryMarkInFlight(img.relPath, img.width.toInt(), img.height.toInt())) {
            continue
        }
        val prevRatio = illustrationCache.getAspectRatio(img.relPath)?.coerceIn(0.4f, 3.0f)
        val ok = illustrationCache.decodeAndCache(img.relPath, img.width.toInt(), img.height.toInt())
        if (ok) {
            anyDecoded = true
            val nextRatio = illustrationCache.getAspectRatio(img.relPath)?.coerceIn(0.4f, 3.0f)
            if (
                nextRatio != null &&
                (
                    prevRatio == null ||
                        abs(prevRatio - nextRatio) > 0.03f ||
                        layoutRatio <= 0f ||
                        abs(layoutRatio - nextRatio) > 0.04f
                    )
            ) {
                aspectChanged = true
            }
        }
    }
    return EpubIllustrationDecodeResult(anyDecoded = anyDecoded, aspectChanged = aspectChanged)
}

internal suspend fun decodeEpubFrameSlotIllustrations(
    frameSlots: PageTurnFrameSnapshot,
    illustrationCache: EpubIllustrationBitmapCache,
): EpubIllustrationDecodeResult {
    val images = listOfNotNull(
        frameSlots.current,
        frameSlots.prev,
        frameSlots.next,
    ).flatMap { it.pages }.flatMap { it.images }
    return decodeEpubImagesList(images, illustrationCache)
}
