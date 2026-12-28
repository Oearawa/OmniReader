package com.omnireader.engine.reader.txt

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import kotlin.math.min

data class ChapterIndex(
    val chapterIndex: Int,
    val title: String,
    val startByteOffset: Long,
    val endByteOffset: Long,
)

data class TextChapterSlice(
    val index: Int,
    val title: String,
    val startOffset: Int,
    val endOffset: Int,
    val content: String,
)

@Serializable
data class TxtChapterRules(
    val version: Int = 1,
    val name: String = "omni_reader_txt_chapter_rules_v1",
    val maxTitleLength: Int = 45,
    val preambleTitle: String = "序言",
    val singleChunkTitle: String = "正文",
    val fallbackChunkTitleTemplate: String = "第 {index} 部分",
    val fallbackChunkChars: Int = 4000,
    val fallbackChunkBytes: Int = 12288,
    val maxChapterChars: Int = 120_000,
    val maxChapterBytes: Int = 360_000,
    val patterns: List<String> = DEFAULT_PATTERNS,
) {
    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        val DEFAULT_PATTERNS: List<String> = listOf(
            "^第[零一二三四五六七八九十百千万两0-9]{1,9}[章节卷回集部篇](?:[\\s　:：\\-—·、.].*)?$",
            "^【第[零一二三四五六七八九十百千万两0-9]{1,9}[章节卷回集部篇][^】]{0,30}】$",
            "^(?:序章|楔子|引子|前言|序言|尾声|后记|番外)(?:[\\s　:：\\-—·、.0-9零一二三四五六七八九十].*)?$",
            "^(?:Chapter|CHAPTER|chapter|Prologue|PROLOGUE|prologue|Epilogue|EPILOGUE|epilogue)(?:\\s+[0-9IVXLCDMivxlcdm]+)?(?:[\\s:：\\-—.].*)?$",
            "^[0-9]{1,4}[\\s　、.．:：\\-—]+\\S.*$",
        )

        val DEFAULT: TxtChapterRules = TxtChapterRules()

        fun fromJson(raw: String): TxtChapterRules = json.decodeFromString(raw)

        fun withCustomPattern(
            customPattern: String?,
            base: TxtChapterRules = DEFAULT,
        ): TxtChapterRules {
            val safe = com.omnireader.core.model.validateCustomChapterRegex(customPattern)
                ?: return base
            return base.copy(patterns = listOf(safe) + base.patterns)
        }
    }
}

/**
 * Streaming TXT chapter indexer aligned with `shared/contracts/txt_chapter_rules.json`.
 * All file I/O runs on [Dispatchers.IO].
 */
object TxtChapterIndexer {
    private const val STREAM_BUFFER_SIZE = 65536

    fun normalizeNewlines(rawText: String): String =
        rawText.replace("\r\n", "\n").replace("\r", "\n")

    fun splitText(
        rawText: String,
        rules: TxtChapterRules = TxtChapterRules.DEFAULT,
        fallbackChunkCharsOverride: Int? = null,
    ): List<TextChapterSlice> {
        val normalized = normalizeNewlines(rawText)
        val regexes = rules.patterns.map { Regex(it) }
        val chunkChars = fallbackChunkCharsOverride ?: rules.fallbackChunkChars

        if (normalized.isEmpty()) {
            return listOf(
                TextChapterSlice(
                    index = 0,
                    title = rules.singleChunkTitle,
                    startOffset = 0,
                    endOffset = 0,
                    content = "",
                )
            )
        }

        val headings = mutableListOf<Pair<Int, String>>()
        var cursor = 0
        while (cursor <= normalized.length) {
            val nlIdx = normalized.indexOf('\n', startIndex = cursor)
            val lineEnd = if (nlIdx == -1) normalized.length else nlIdx
            val trimmed = normalized.substring(cursor, lineEnd).trim()
            if (trimmed.isNotEmpty() && trimmed.length <= rules.maxTitleLength) {
                if (regexes.any { it.matches(trimmed) }) {
                    headings.add(cursor to trimmed)
                }
            }
            if (nlIdx == -1) break
            cursor = nlIdx + 1
        }

        if (headings.isEmpty()) {
            if (normalized.length <= chunkChars) {
                return listOf(
                    TextChapterSlice(
                        index = 0,
                        title = rules.singleChunkTitle,
                        startOffset = 0,
                        endOffset = normalized.length,
                        content = normalized,
                    )
                )
            }
            val chunks = mutableListOf<TextChapterSlice>()
            var start = 0
            var part = 1
            while (start < normalized.length) {
                val end = min(normalized.length, start + chunkChars)
                val title = rules.fallbackChunkTitleTemplate.replace("{index}", part.toString())
                chunks.add(
                    TextChapterSlice(
                        index = chunks.size,
                        title = title,
                        startOffset = start,
                        endOffset = end,
                        content = normalized.substring(start, end),
                    )
                )
                start = end
                part++
            }
            return chunks
        }

        val chapters = mutableListOf<TextChapterSlice>()
        if (headings.first().first > 0 && normalized.substring(0, headings.first().first).trim().isNotEmpty()) {
            chapters.add(
                TextChapterSlice(
                    index = chapters.size,
                    title = rules.preambleTitle,
                    startOffset = 0,
                    endOffset = headings.first().first,
                    content = normalized.substring(0, headings.first().first),
                )
            )
        }
        for (i in headings.indices) {
            val start = headings[i].first
            val end = if (i + 1 < headings.size) headings[i + 1].first else normalized.length
            appendSubdividedTextChapter(
                target = chapters,
                normalized = normalized,
                baseTitle = headings[i].second,
                start = start,
                end = end,
                maxChapterChars = rules.maxChapterChars.coerceAtLeast(chunkChars),
                subChunkChars = chunkChars.coerceAtLeast(256),
            )
        }
        return chapters
    }

    private fun appendSubdividedTextChapter(
        target: MutableList<TextChapterSlice>,
        normalized: String,
        baseTitle: String,
        start: Int,
        end: Int,
        maxChapterChars: Int,
        subChunkChars: Int,
    ) {
        if (end - start <= maxChapterChars) {
            target.add(
                TextChapterSlice(
                    index = target.size,
                    title = baseTitle,
                    startOffset = start,
                    endOffset = end,
                    content = normalized.substring(start, end),
                )
            )
            return
        }
        var cursor = start
        var part = 1
        while (cursor < end) {
            var sliceEnd = min(end, cursor + subChunkChars)
            if (sliceEnd < end) {
                val searchStart = (sliceEnd - 256).coerceAtLeast(cursor + 1)
                val nlIdx = normalized.lastIndexOf('\n', startIndex = sliceEnd - 1)
                if (nlIdx >= searchStart) {
                    sliceEnd = nlIdx + 1
                }
            }
            target.add(
                TextChapterSlice(
                    index = target.size,
                    title = "$baseTitle ($part)",
                    startOffset = cursor,
                    endOffset = sliceEnd,
                    content = normalized.substring(cursor, sliceEnd),
                )
            )
            cursor = sliceEnd
            part++
        }
    }

    /**
     * Streams a potentially large TXT file without loading the full file into memory,
     * emitting exact byte offsets for each detected chapter.
     */
    suspend fun indexFile(
        file: File,
        detected: DetectedCharset,
        rules: TxtChapterRules = TxtChapterRules.DEFAULT,
    ): List<ChapterIndex> = withContext(Dispatchers.IO) {
        val fileLength = file.length()
        val contentStart = detected.bomLength.toLong().coerceAtMost(fileLength)
        if (fileLength <= contentStart) {
            return@withContext listOf(
                ChapterIndex(0, rules.singleChunkTitle, contentStart, fileLength)
            )
        }

        val regexes = rules.patterns.map { Regex(it) }
        val isUtf16 = detected.charset == Charsets.UTF_16LE || detected.charset == Charsets.UTF_16BE
        val headings = if (isUtf16) {
            scanUtf16Headings(file, contentStart, detected, rules, regexes)
        } else {
            scanSingleByteNewlineHeadings(file, contentStart, detected, rules, regexes)
        }

        if (headings.isEmpty()) {
            val totalContentBytes = fileLength - contentStart
            val chunkBytes = rules.fallbackChunkBytes.toLong().coerceAtLeast(1024L)
            if (totalContentBytes <= chunkBytes) {
                return@withContext listOf(
                    ChapterIndex(0, rules.singleChunkTitle, contentStart, fileLength)
                )
            }
            val chunks = mutableListOf<ChapterIndex>()
            var start = contentStart
            var part = 1
            while (start < fileLength) {
                var end = alignByteBoundary(file, start, min(fileLength, start + chunkBytes), fileLength, contentStart, detected)
                if (end <= start) end = min(fileLength, start + chunkBytes)
                val title = rules.fallbackChunkTitleTemplate.replace("{index}", part.toString())
                chunks.add(ChapterIndex(chunks.size, title, start, end))
                start = end
                part++
            }
            return@withContext chunks
        }

        val result = mutableListOf<ChapterIndex>()
        val firstHeadingOffset = headings.first().first
        if (firstHeadingOffset > contentStart) {
            val preambleBytes = readRange(file, contentStart, firstHeadingOffset)
            if (String(preambleBytes, detected.charset).trim().isNotEmpty()) {
                result.add(ChapterIndex(result.size, rules.preambleTitle, contentStart, firstHeadingOffset))
            }
        }

        val maxChapterBytes = rules.maxChapterBytes.toLong().coerceAtLeast(rules.fallbackChunkBytes.toLong())
        val subChunkBytes = rules.fallbackChunkBytes.toLong().coerceAtLeast(1024L)
        for (i in headings.indices) {
            val start = headings[i].first
            val end = if (i + 1 < headings.size) headings[i + 1].first else fileLength
            if (end - start <= maxChapterBytes) {
                result.add(ChapterIndex(result.size, headings[i].second, start, end))
            } else {
                var cursor = start
                var part = 1
                while (cursor < end) {
                    var sliceEnd = alignByteBoundary(file, cursor, min(end, cursor + subChunkBytes), end, contentStart, detected)
                    if (sliceEnd <= cursor) sliceEnd = min(end, cursor + subChunkBytes)
                    result.add(ChapterIndex(result.size, "${headings[i].second} ($part)", cursor, sliceEnd))
                    cursor = sliceEnd
                    part++
                }
            }
        }
        result
    }

    private fun alignByteBoundary(
        file: File,
        start: Long,
        proposedEnd: Long,
        limitEnd: Long,
        contentStart: Long,
        detected: DetectedCharset,
    ): Long {
        if (proposedEnd >= limitEnd) return limitEnd
        val isUtf16 = detected.charset == Charsets.UTF_16LE || detected.charset == Charsets.UTF_16BE
        if (isUtf16) {
            return if ((proposedEnd - contentStart) % 2L != 0L && proposedEnd < limitEnd) proposedEnd + 1L else proposedEnd
        }
        // Prefer aligning to a newline within the trailing 512 bytes; otherwise align to a UTF-8 char boundary.
        val windowStart = (proposedEnd - 512L).coerceAtLeast(start + 1L)
        val probe = readRange(file, windowStart, proposedEnd)
        for (idx in probe.size - 1 downTo 0) {
            if (probe[idx] == '\n'.code.toByte()) {
                return windowStart + idx + 1L
            }
        }
        if (detected.charset == Charsets.UTF_8) {
            var adjusted = proposedEnd
            var back = 0
            while (adjusted > start + 1L && back < 4) {
                val nextProbe = readRange(file, adjusted, min(limitEnd, adjusted + 1L))
                if (nextProbe.isEmpty() || (nextProbe[0].toInt() and 0xC0) != 0x80) {
                    return adjusted
                }
                adjusted--
                back++
            }
            return adjusted
        }
        return proposedEnd
    }

    private fun scanSingleByteNewlineHeadings(
        file: File,
        contentStart: Long,
        detected: DetectedCharset,
        rules: TxtChapterRules,
        regexes: List<Regex>,
    ): List<Pair<Long, String>> {
        val headings = mutableListOf<Pair<Long, String>>()
        val maxLineBytes = rules.maxTitleLength * 4 + 32
        val lineBuf = ByteArrayOutputStream(256)
        var lineTooLong = false
        var lineStartOffset = contentStart
        var currentOffset = contentStart
        var prevWasCr = false

        fun flushLine() {
            if (!lineTooLong && lineBuf.size() > 0) {
                val trimmed = String(lineBuf.toByteArray(), detected.charset).trim()
                if (trimmed.isNotEmpty() && trimmed.length <= rules.maxTitleLength) {
                    if (regexes.any { it.matches(trimmed) }) {
                        headings.add(lineStartOffset to trimmed)
                    }
                }
            }
            lineBuf.reset()
            lineTooLong = false
        }

        BufferedInputStream(FileInputStream(file), STREAM_BUFFER_SIZE).use { input ->
            var toSkip = contentStart
            while (toSkip > 0) {
                val skipped = input.skip(toSkip)
                if (skipped <= 0) break
                toSkip -= skipped
            }

            val chunk = ByteArray(STREAM_BUFFER_SIZE)
            while (true) {
                val read = input.read(chunk)
                if (read <= 0) break
                for (i in 0 until read) {
                    val b = chunk[i].toInt() and 0xff
                    if (b == 0x0A) { // \n
                        if (prevWasCr) {
                            // Second byte of \r\n: advance lineStartOffset past \n
                            lineStartOffset = currentOffset + 1
                            prevWasCr = false
                        } else {
                            flushLine()
                            lineStartOffset = currentOffset + 1
                        }
                    } else if (b == 0x0D) { // \r
                        flushLine()
                        lineStartOffset = currentOffset + 1
                        prevWasCr = true
                    } else {
                        prevWasCr = false
                        if (!lineTooLong) {
                            if (lineBuf.size() < maxLineBytes) {
                                lineBuf.write(b)
                            } else {
                                lineTooLong = true
                            }
                        }
                    }
                    currentOffset++
                }
            }
        }
        flushLine()
        return headings
    }

    private fun scanUtf16Headings(
        file: File,
        contentStart: Long,
        detected: DetectedCharset,
        rules: TxtChapterRules,
        regexes: List<Regex>,
    ): List<Pair<Long, String>> {
        val headings = mutableListOf<Pair<Long, String>>()
        val isLe = detected.charset == Charsets.UTF_16LE
        val lineBuf = StringBuilder()
        var lineTooLong = false
        var lineStartOffset = contentStart
        var currentOffset = contentStart
        var prevWasCr = false

        fun flushLine() {
            if (!lineTooLong && lineBuf.isNotEmpty()) {
                val trimmed = lineBuf.toString().trim()
                if (trimmed.isNotEmpty() && trimmed.length <= rules.maxTitleLength) {
                    if (regexes.any { it.matches(trimmed) }) {
                        headings.add(lineStartOffset to trimmed)
                    }
                }
            }
            lineBuf.setLength(0)
            lineTooLong = false
        }

        BufferedInputStream(FileInputStream(file), STREAM_BUFFER_SIZE).use { input ->
            var toSkip = contentStart
            while (toSkip > 0) {
                val skipped = input.skip(toSkip)
                if (skipped <= 0) break
                toSkip -= skipped
            }
            while (true) {
                val b0 = input.read()
                if (b0 == -1) break
                val b1 = input.read()
                if (b1 == -1) break
                val codeUnit = if (isLe) (b0 or (b1 shl 8)) else ((b0 shl 8) or b1)
                val ch = codeUnit.toChar()
                if (ch == '\n') {
                    if (prevWasCr) {
                        lineStartOffset = currentOffset + 2
                        prevWasCr = false
                    } else {
                        flushLine()
                        lineStartOffset = currentOffset + 2
                    }
                } else if (ch == '\r') {
                    flushLine()
                    lineStartOffset = currentOffset + 2
                    prevWasCr = true
                } else {
                    prevWasCr = false
                    if (!lineTooLong) {
                        if (lineBuf.length <= rules.maxTitleLength + 8) {
                            lineBuf.append(ch)
                        } else {
                            lineTooLong = true
                        }
                    }
                }
                currentOffset += 2
            }
        }
        flushLine()
        return headings
    }

    private fun readRange(file: File, start: Long, end: Long): ByteArray {
        val len = (end - start).toInt().coerceAtLeast(0)
        val out = ByteArray(len)
        if (len == 0) return out
        java.io.RandomAccessFile(file, "r").use { raf ->
            raf.seek(start)
            raf.readFully(out)
        }
        return out
    }
}
