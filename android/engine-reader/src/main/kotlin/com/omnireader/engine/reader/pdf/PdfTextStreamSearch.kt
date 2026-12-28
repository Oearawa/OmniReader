package com.omnireader.engine.reader.pdf

import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.charset.StandardCharsets
import java.util.zip.Inflater

/**
 * Pure-Kotlin PDF content-stream text extractor and full-text search helper.
 * Supports both uncompressed and `/FlateDecode` PDF text streams so Android PDF search
 * returns real [PdfSearchMatch] hits without requiring native third-party PDF SDKs.
 */
object PdfTextStreamSearch {
    private const val MAX_FILE_BYTES = 32 * 1024 * 1024
    private const val MAX_STREAM_OUT_BYTES = 4 * 1024 * 1024
    private const val MAX_MATCHES = 200

    fun searchFile(
        file: File,
        query: String,
        totalPages: Int = 1,
        maxMatches: Int = MAX_MATCHES,
    ): List<PdfSearchMatch> {
        val trimmed = query.trim()
        if (trimmed.isEmpty() || !file.exists() || !file.isFile) return emptyList()
        if (file.length() <= 0L || file.length() > MAX_FILE_BYTES) return emptyList()
        val bytes = runCatching { file.readBytes() }.getOrNull() ?: return emptyList()
        return searchBytes(bytes, trimmed, totalPages, maxMatches)
    }

    fun searchBytes(
        pdfBytes: ByteArray,
        query: String,
        totalPages: Int = 1,
        maxMatches: Int = MAX_MATCHES,
    ): List<PdfSearchMatch> {
        val trimmed = query.trim()
        if (trimmed.isEmpty() || pdfBytes.isEmpty()) return emptyList()
        val pageTexts = extractPageTexts(pdfBytes, totalPages.coerceAtLeast(1))
        if (pageTexts.isEmpty()) return emptyList()

        val needle = trimmed.lowercase()
        val matches = mutableListOf<PdfSearchMatch>()
        var globalMatchIndex = 0
        for ((pageIdx, pageText) in pageTexts.withIndex()) {
            if (pageText.isBlank()) continue
            val lower = pageText.lowercase()
            var searchFrom = 0
            while (searchFrom < lower.length && matches.size < maxMatches) {
                val found = lower.indexOf(needle, searchFrom)
                if (found < 0) break
                val start = (found - 24).coerceAtLeast(0)
                val end = (found + trimmed.length + 24).coerceAtMost(pageText.length)
                val snippet = pageText.substring(start, end)
                    .replace(Regex("\\s+"), " ")
                    .trim()
                matches.add(
                    PdfSearchMatch(
                        pageIndex = pageIdx.coerceIn(0, (totalPages - 1).coerceAtLeast(0)),
                        matchIndex = globalMatchIndex,
                        snippet = snippet,
                    ),
                )
                globalMatchIndex += 1
                searchFrom = found + trimmed.length.coerceAtLeast(1)
            }
            if (matches.size >= maxMatches) break
        }
        return matches
    }

    fun extractPageTexts(pdfBytes: ByteArray, expectedPageCount: Int = 1): List<String> {
        if (pdfBytes.isEmpty()) return emptyList()
        val rawLatin = String(pdfBytes, StandardCharsets.ISO_8859_1)
        val extractedStreams = mutableListOf<String>()

        var cursor = 0
        while (cursor < rawLatin.length) {
            val streamPos = rawLatin.indexOf("stream", cursor)
            if (streamPos < 0) break
            // Verify stream keyword boundary (not part of another word like "endstream")
            if (streamPos > 0 && rawLatin[streamPos - 1].isLetterOrDigit()) {
                cursor = streamPos + 6
                continue
            }
            var dataStart = streamPos + 6
            if (dataStart < rawLatin.length && rawLatin[dataStart] == '\r') dataStart += 1
            if (dataStart < rawLatin.length && rawLatin[dataStart] == '\n') {
                dataStart += 1
            } else {
                cursor = streamPos + 6
                continue
            }
            val endPos = rawLatin.indexOf("endstream", dataStart)
            if (endPos < 0) break

            val headerStart = (streamPos - 512).coerceAtLeast(0)
            val headerSlice = rawLatin.substring(headerStart, streamPos)
            val isFlate = headerSlice.contains("/FlateDecode")
            val isImage = headerSlice.contains("/Subtype /Image") || headerSlice.contains("/Subtype/Image")

            if (!isImage && endPos > dataStart) {
                val slice = pdfBytes.copyOfRange(dataStart, endPos)
                val decoded = if (isFlate) inflateSafely(slice) else slice
                if (decoded != null && decoded.isNotEmpty()) {
                    val content = String(decoded, StandardCharsets.ISO_8859_1)
                    val text = extractTextFromContentStream(content)
                    if (text.isNotBlank()) {
                        extractedStreams.add(text)
                    }
                }
            }
            cursor = endPos + 9
        }

        if (extractedStreams.isEmpty()) {
            // Fallback: some minimal/uncompressed PDFs may have inline BT..ET outside streams
            val inlineText = extractTextFromContentStream(rawLatin)
            if (inlineText.isNotBlank()) {
                extractedStreams.add(inlineText)
            }
        }
        if (extractedStreams.isEmpty()) return emptyList()

        val pageCount = expectedPageCount.coerceAtLeast(1)
        if (extractedStreams.size <= pageCount) {
            return extractedStreams
        }
        // Bucket extra streams proportionally across expected pages
        val buckets = Array(pageCount) { StringBuilder() }
        for ((idx, text) in extractedStreams.withIndex()) {
            val pageIdx = ((idx.toLong() * pageCount) / extractedStreams.size).toInt().coerceIn(0, pageCount - 1)
            if (buckets[pageIdx].isNotEmpty()) buckets[pageIdx].append('\n')
            buckets[pageIdx].append(text)
        }
        return buckets.map { it.toString() }
    }

    internal fun extractTextFromContentStream(content: String): String {
        if (!content.contains("BT") && !content.contains("Tj") && !content.contains("TJ")) {
            return ""
        }
        val out = StringBuilder()
        var i = 0
        val n = content.length
        while (i < n) {
            when (content[i]) {
                '(' -> {
                    val (decoded, nextIdx) = readPdfLiteralString(content, i)
                    if (decoded.isNotEmpty()) {
                        out.append(decoded)
                    }
                    i = nextIdx
                }
                '<' -> {
                    if (i + 1 < n && content[i + 1] != '<') {
                        val endHex = content.indexOf('>', i + 1)
                        if (endHex > i + 1) {
                            val hex = content.substring(i + 1, endHex)
                            val decoded = decodePdfHexString(hex)
                            if (decoded.isNotEmpty()) {
                                out.append(decoded)
                            }
                            i = endHex + 1
                            continue
                        }
                    }
                    i += 1
                }
                else -> {
                    if (content.startsWith("T*", i) || content.startsWith("TD", i) || content.startsWith("Td", i)) {
                        if (out.isNotEmpty() && out.last() != ' ' && out.last() != '\n') {
                            out.append(' ')
                        }
                    }
                    i += 1
                }
            }
        }
        return out.toString().replace(Regex("[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F]"), " ").trim()
    }

    private fun readPdfLiteralString(src: String, startIdx: Int): Pair<String, Int> {
        val sb = StringBuilder()
        var i = startIdx + 1
        var depth = 1
        val n = src.length
        while (i < n && depth > 0) {
            val ch = src[i]
            when (ch) {
                '\\' -> {
                    if (i + 1 >= n) break
                    val next = src[i + 1]
                    when (next) {
                        'n' -> { sb.append('\n'); i += 2 }
                        'r' -> { sb.append('\r'); i += 2 }
                        't' -> { sb.append('\t'); i += 2 }
                        'b' -> { sb.append('\b'); i += 2 }
                        'f' -> { sb.append('\u000C'); i += 2 }
                        '(', ')', '\\' -> { sb.append(next); i += 2 }
                        '\r' -> {
                            i += if (i + 2 < n && src[i + 2] == '\n') 3 else 2
                        }
                        '\n' -> { i += 2 }
                        in '0'..'7' -> {
                            var oct = 0
                            var digits = 0
                            var j = i + 1
                            while (j < n && digits < 3 && src[j] in '0'..'7') {
                                oct = oct * 8 + (src[j] - '0')
                                j += 1
                                digits += 1
                            }
                            sb.append(oct.toChar())
                            i = j
                        }
                        else -> { sb.append(next); i += 2 }
                    }
                }
                '(' -> {
                    depth += 1
                    sb.append(ch)
                    i += 1
                }
                ')' -> {
                    depth -= 1
                    if (depth > 0) sb.append(ch)
                    i += 1
                }
                else -> {
                    sb.append(ch)
                    i += 1
                }
            }
        }
        return sb.toString() to i
    }

    private fun decodePdfHexString(hexRaw: String): String {
        val clean = buildString(hexRaw.length) {
            for (ch in hexRaw) {
                if (ch in '0'..'9' || ch in 'a'..'f' || ch in 'A'..'F') append(ch)
            }
        }
        if (clean.length < 2) return ""
        val padded = if (clean.length % 2 == 1) "${clean}0" else clean
        val byteCount = padded.length / 2
        val bytes = ByteArray(byteCount)
        for (idx in 0 until byteCount) {
            val hi = Character.digit(padded[idx * 2], 16)
            val lo = Character.digit(padded[idx * 2 + 1], 16)
            if (hi < 0 || lo < 0) return ""
            bytes[idx] = ((hi shl 4) or lo).toByte()
        }
        return if (bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()) {
            String(bytes, 2, bytes.size - 2, StandardCharsets.UTF_16BE)
        } else {
            val printableAscii = bytes.count { b ->
                val v = b.toInt() and 0xFF
                v in 0x20..0x7E || v == 0x0A || v == 0x0D || v == 0x09
            }
            if (printableAscii * 2 >= bytes.size) {
                String(bytes, StandardCharsets.ISO_8859_1)
            } else if (bytes.size % 2 == 0) {
                String(bytes, StandardCharsets.UTF_16BE)
            } else {
                ""
            }
        }
    }

    private fun inflateSafely(input: ByteArray): ByteArray? {
        val inflater = Inflater()
        return try {
            inflater.setInput(input)
            val buffer = ByteArray(4096)
            val out = ByteArrayOutputStream()
            while (!inflater.finished() && out.size() < MAX_STREAM_OUT_BYTES) {
                val count = inflater.inflate(buffer)
                if (count == 0) {
                    if (inflater.needsInput() || inflater.needsDictionary()) break
                } else {
                    out.write(buffer, 0, count)
                }
            }
            out.toByteArray()
        } catch (_: Exception) {
            null
        } finally {
            inflater.end()
        }
    }
}
