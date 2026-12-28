package com.omnireader.engine.reader.epub

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.charset.Charset
import java.util.zip.ZipFile

class ReflowableUnpackException(message: String) : Exception(message)

data class UnpackedEbookChapter(
    val fileName: String,
    val title: String,
    val xhtml: String,
)

data class UnpackedEbookImage(
    val fileName: String,
    val mediaType: String,
    val bytes: ByteArray,
)

data class UnpackedEbookArchive(
    val title: String,
    val author: String,
    val coverImageFileName: String?,
    val chapters: List<UnpackedEbookChapter>,
    val images: List<UnpackedEbookImage>,
)

/**
 * Pure-Kotlin, zero-dependency unpacker converting FB2 (.fb2 / .fb2.zip) and
 * MOBI / AZW3 (.mobi / .prc / .azw3 / .azw) into OmniReader's standard unpacked
 * EPUB directory structure (`META-INF/container.xml`, `OEBPS/content.opf`,
 * `OEBPS/toc.ncx`, `OEBPS/Text/<chapter>.xhtml`, `OEBPS/Images/<file>`).
 */
object ReflowableBookUnpacker {
    private val ZIP_MAGIC = byteArrayOf(0x50, 0x4B, 0x03, 0x04)
    private const val MAX_CHAPTER_CHARS = 24_000
    private const val COMPRESSION_NONE = 1
    private const val COMPRESSION_PALMDOC = 2
    private const val COMPRESSION_HUFFCDIC = 17480

    fun unpackFb2FileToEpubDir(sourceFile: File, targetDir: File, fallbackTitle: String): UnpackedEbookArchive {
        val rawXml = readFb2XmlText(sourceFile)
        val archive = parseFb2Xml(rawXml, fallbackTitle)
        writeArchiveToEpubDir(archive, targetDir)
        return archive
    }

    fun unpackMobiFileToEpubDir(sourceFile: File, targetDir: File, fallbackTitle: String): UnpackedEbookArchive {
        val bytes = sourceFile.readBytes()
        val archive = parseMobiBytes(bytes, fallbackTitle)
        writeArchiveToEpubDir(archive, targetDir)
        return archive
    }

    fun readFb2XmlText(sourceFile: File): String {
        val header = ByteArray(4)
        val readLen = sourceFile.inputStream().use { it.read(header) }
        val isZip = readLen == 4 && ZIP_MAGIC.indices.all { header[it] == ZIP_MAGIC[it] }
        val rawBytes = if (isZip) {
            ZipFile(sourceFile).use { zip ->
                val entries = zip.entries()
                var matched: ByteArray? = null
                var fallbackEntry: ByteArray? = null
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    if (entry.isDirectory) continue
                    val lower = entry.name.lowercase()
                    if (lower.endsWith(".fb2")) {
                        matched = zip.getInputStream(entry).use { it.readBytes() }
                        break
                    } else if (fallbackEntry == null) {
                        fallbackEntry = zip.getInputStream(entry).use { it.readBytes() }
                    }
                }
                matched ?: fallbackEntry ?: throw ReflowableUnpackException("FB2 压缩包内未找到正文文件")
            }
        } else {
            sourceFile.readBytes()
        }
        return decodeXmlBytes(rawBytes)
    }

    fun parseFb2Xml(xmlText: String, fallbackTitle: String = "未命名 FB2"): UnpackedEbookArchive {
        val normalized = xmlText.replace("\r\n", "\n").replace("\r", "\n")
        val titleInfo = extractFirstTagBody(normalized, "title-info") ?: ""
        val parsedTitle = stripXmlTags(extractFirstTagBody(titleInfo, "book-title").orEmpty()).trim()
        val title = parsedTitle.ifEmpty { fallbackTitle.ifBlank { "未命名 FB2" } }

        val authorBlock = extractFirstTagBody(titleInfo, "author").orEmpty()
        val authorParts = listOf("first-name", "middle-name", "last-name")
            .mapNotNull { tag -> stripXmlTags(extractFirstTagBody(authorBlock, tag).orEmpty()).trim().ifEmpty { null } }
        val nickname = stripXmlTags(extractFirstTagBody(authorBlock, "nickname").orEmpty()).trim()
        val author = when {
            authorParts.isNotEmpty() -> authorParts.joinToString(" ")
            nickname.isNotEmpty() -> nickname
            else -> "本地 FB2"
        }

        val images = mutableListOf<UnpackedEbookImage>()
        val imageIdToFile = LinkedHashMap<String, String>()
        val binaryRegex = Regex("""<binary\b([^>]*)>([\s\S]*?)</binary>""", RegexOption.IGNORE_CASE)
        var imgSeq = 0
        for (match in binaryRegex.findAll(normalized)) {
            val attrs = match.groupValues[1]
            val id = extractXmlAttr(attrs, "id")?.trim().orEmpty()
            if (id.isEmpty()) continue
            val contentType = extractXmlAttr(attrs, "content-type")?.trim()?.lowercase().orEmpty()
            val decoded = decodeBase64(match.groupValues[2])
            if (decoded.isEmpty()) continue
            imgSeq += 1
            val (ext, mime) = resolveImageType(contentType, decoded)
            val fileName = "img_${imgSeq.toString().padStart(4, '0')}.$ext"
            images.add(UnpackedEbookImage(fileName = fileName, mediaType = mime, bytes = decoded))
            imageIdToFile[id] = fileName
            imageIdToFile["#$id"] = fileName
            imageIdToFile[id.lowercase()] = fileName
            val urlDecoded = safeUrlDecode(id)
            if (urlDecoded != id) {
                imageIdToFile[urlDecoded] = fileName
                imageIdToFile[urlDecoded.lowercase()] = fileName
            }
        }

        val coverBlock = extractFirstTagBody(titleInfo, "coverpage").orEmpty()
        val coverHref = extractImageHref(coverBlock)?.removePrefix("#")
        val coverImageFileName = coverHref?.let { resolveFb2ImageFile(it, imageIdToFile) } ?: images.firstOrNull()?.fileName

        val bodyBlock = extractFirstTagBody(normalized, "body")
            ?: throw ReflowableUnpackException("FB2 文件缺少 <body> 正文内容")
        val sections = extractNestedFb2Sections(bodyBlock)
        val chapters = mutableListOf<UnpackedEbookChapter>()
        if (sections.isEmpty()) {
            val htmlBody = convertFb2FragmentToHtml(bodyBlock, imageIdToFile)
            chapters.add(
                UnpackedEbookChapter(
                    fileName = "ch_0001.xhtml",
                    title = title,
                    xhtml = wrapChapterXhtml(title, htmlBody.ifBlank { "<p>（空章节）</p>" }),
                ),
            )
        } else {
            sections.forEachIndexed { idx, (rawSecTitle, sectionXml) ->
                val chTitle = rawSecTitle.ifEmpty { "第 ${idx + 1} 章" }
                val htmlBody = convertFb2FragmentToHtml(sectionXml, imageIdToFile)
                chapters.add(
                    UnpackedEbookChapter(
                        fileName = "ch_${(idx + 1).toString().padStart(4, '0')}.xhtml",
                        title = chTitle,
                        xhtml = wrapChapterXhtml(chTitle, htmlBody.ifBlank { "<p>（空章节）</p>" }),
                    ),
                )
            }
        }

        return UnpackedEbookArchive(
            title = title,
            author = author,
            coverImageFileName = coverImageFileName,
            chapters = chapters,
            images = images,
        )
    }

    fun parseMobiBytes(rawBytes: ByteArray, fallbackTitle: String = "未命名 MOBI"): UnpackedEbookArchive {
        if (rawBytes.size < 78) {
            throw ReflowableUnpackException("MOBI/AZW3 文件头不完整")
        }
        val numRecords = readU16BE(rawBytes, 76)
        if (numRecords <= 1 || 78 + numRecords * 8 > rawBytes.size) {
            throw ReflowableUnpackException("MOBI/AZW3 记录表损坏")
        }
        val offsets = IntArray(numRecords)
        for (i in 0 until numRecords) {
            val offLong = readU32BE(rawBytes, 78 + i * 8)
            if (offLong < 0L || offLong > rawBytes.size.toLong()) {
                throw ReflowableUnpackException("MOBI/AZW3 记录偏移越界")
            }
            val off = offLong.toInt()
            if (i > 0 && off < offsets[i - 1]) {
                throw ReflowableUnpackException("MOBI/AZW3 记录表偏移非单调递增")
            }
            offsets[i] = off
        }

        fun getRecord(index: Int): ByteArray {
            if (index < 0 || index >= numRecords) return ByteArray(0)
            val start = offsets[index]
            val end = if (index + 1 < numRecords) offsets[index + 1] else rawBytes.size
            if (end <= start) return ByteArray(0)
            return rawBytes.copyOfRange(start, end)
        }

        val primaryHeaderRec = getRecord(0)
        if (primaryHeaderRec.size < 16) {
            throw ReflowableUnpackException("MOBI/AZW3 PalmDOC 头部损坏")
        }

        var activeBaseRecord = 0
        val primaryMeta = parseMobiHeaderRecord(primaryHeaderRec, fallbackTitle)
        if (primaryMeta.encryptionType != 0) {
            throw ReflowableUnpackException("此书籍受 DRM 保护，暂无法打开")
        }

        var activeMeta = primaryMeta
        val kf8Idx = primaryMeta.kf8BoundaryIndex
        if (kf8Idx != null && kf8Idx > 0 && kf8Idx + 1 < numRecords) {
            val boundaryRec = getRecord(kf8Idx)
            val isBoundary = boundaryRec.size >= 8 &&
                String(boundaryRec, 0, 8, Charsets.US_ASCII) == "BOUNDARY"
            if (isBoundary) {
                val kf8HeaderRec = getRecord(kf8Idx + 1)
                if (kf8HeaderRec.size >= 16) {
                    val kf8Meta = runCatching { parseMobiHeaderRecord(kf8HeaderRec, primaryMeta.title) }.getOrNull()
                    if (kf8Meta != null && kf8Meta.encryptionType == 0 && kf8Meta.compression != COMPRESSION_HUFFCDIC) {
                        activeBaseRecord = kf8Idx + 1
                        activeMeta = kf8Meta
                    }
                }
            }
        }

        if (activeMeta.encryptionType != 0) {
            throw ReflowableUnpackException("此书籍受 DRM 保护，暂无法打开")
        }
        if (activeMeta.compression == COMPRESSION_HUFFCDIC) {
            throw ReflowableUnpackException("暂不支持 HUFF/CDIC 压缩格式的 MOBI 书籍")
        }
        if (activeMeta.compression != COMPRESSION_NONE && activeMeta.compression != COMPRESSION_PALMDOC) {
            throw ReflowableUnpackException("不支持的 MOBI 压缩类型 (${activeMeta.compression})")
        }

        val maxDecompressedTextBytes = 64 * 1024 * 1024
        val textStream = ByteArrayOutputStream()
        val firstTextRec = activeBaseRecord + 1
        val lastTextRec = (activeBaseRecord + activeMeta.textRecordCount).coerceAtMost(numRecords - 1)
        for (recIdx in firstTextRec..lastTextRec) {
            val rec = getRecord(recIdx)
            if (rec.isEmpty()) continue
            val trimmed = stripMobiTrailingData(rec, activeMeta.extraDataFlags)
            val decoded = when (activeMeta.compression) {
                COMPRESSION_NONE -> trimmed
                COMPRESSION_PALMDOC -> decompressPalmDoc(trimmed)
                else -> trimmed
            }
            if (textStream.size() + decoded.size > maxDecompressedTextBytes) {
                throw ReflowableUnpackException("MOBI/AZW3 正文解压体积超过安全上限")
            }
            textStream.write(decoded)
        }

        val charset = if (activeMeta.textEncoding == 65001) Charsets.UTF_8 else Charset.forName("windows-1252")
        val allTextBytes = textStream.toByteArray()
        // For KF8/AZW3, FDST flow 0 marks the exact HTML byte range; bytes after flow 0 are CSS/SVG flows.
        val htmlByteEnd = resolveKf8PrimaryFlowEnd(
            allTextBytes.size,
            activeBaseRecord,
            activeMeta.fdstIndex,
            numRecords,
            ::getRecord,
        )
        val rawHtml = String(allTextBytes, 0, htmlByteEnd, charset)

        val images = mutableListOf<UnpackedEbookImage>()
        val recIndexToFile = LinkedHashMap<Int, String>()
        val firstImgIdx = activeMeta.firstImageIndex ?: primaryMeta.firstImageIndex
        val coverOff = activeMeta.coverOffset ?: primaryMeta.coverOffset
        var coverImageFileName: String? = null
        if (firstImgIdx != null && firstImgIdx in 1 until numRecords) {
            var imgOrdinal = 0
            for (recIdx in firstImgIdx until numRecords) {
                val rec = getRecord(recIdx)
                val sniffed = sniffImageMagic(rec) ?: continue
                imgOrdinal += 1
                val fileName = "img_${imgOrdinal.toString().padStart(4, '0')}.${sniffed.first}"
                images.add(UnpackedEbookImage(fileName = fileName, mediaType = sniffed.second, bytes = rec))
                val relativeOneBased = (recIdx - firstImgIdx) + 1
                recIndexToFile[relativeOneBased] = fileName
                if (coverOff != null && recIdx == firstImgIdx + coverOff) {
                    coverImageFileName = fileName
                }
            }
            if (coverImageFileName == null && images.isNotEmpty()) {
                coverImageFileName = images.first().fileName
            }
        }

        val cleanedHtml = rewriteMobiHtmlImages(rawHtml, recIndexToFile)
        val title = primaryMeta.title.ifBlank { fallbackTitle.ifBlank { "未命名 MOBI" } }
        val author = primaryMeta.author.ifBlank { "本地 MOBI" }
        val chapters = splitHtmlIntoChapters(cleanedHtml, title)

        return UnpackedEbookArchive(
            title = title,
            author = author,
            coverImageFileName = coverImageFileName,
            chapters = chapters,
            images = images,
        )
    }

    fun writeArchiveToEpubDir(archive: UnpackedEbookArchive, targetDir: File) {
        val metaInfDir = File(targetDir, "META-INF")
        val oebpsDir = File(targetDir, "OEBPS")
        val textDir = File(oebpsDir, "Text")
        val imagesDir = File(oebpsDir, "Images")
        metaInfDir.mkdirs()
        textDir.mkdirs()
        if (archive.images.isNotEmpty()) {
            imagesDir.mkdirs()
        }

        File(metaInfDir, "container.xml").writeText(buildContainerXml(), Charsets.UTF_8)
        File(oebpsDir, "content.opf").writeText(buildContentOpf(archive), Charsets.UTF_8)
        File(oebpsDir, "toc.ncx").writeText(buildTocNcx(archive), Charsets.UTF_8)

        archive.chapters.forEach { ch ->
            File(textDir, ch.fileName).writeText(ch.xhtml, Charsets.UTF_8)
        }
        archive.images.forEach { img ->
            FileOutputStream(File(imagesDir, img.fileName)).use { out ->
                out.write(img.bytes)
            }
        }
    }

    private data class ParsedMobiHeader(
        val compression: Int,
        val textRecordCount: Int,
        val encryptionType: Int,
        val textEncoding: Int,
        val title: String,
        val author: String,
        val firstImageIndex: Int?,
        val coverOffset: Int?,
        val kf8BoundaryIndex: Int?,
        val extraDataFlags: Int,
        val fdstIndex: Int? = null,
    )

    private fun parseMobiHeaderRecord(rec0: ByteArray, fallbackTitle: String): ParsedMobiHeader {
        val compression = readU16BE(rec0, 0)
        val textRecordCount = readU16BE(rec0, 8)
        val encryptionType = readU16BE(rec0, 12)
        val hasMobiMagic = rec0.size >= 24 && String(rec0, 16, 4, Charsets.US_ASCII) == "MOBI"
        if (!hasMobiMagic) {
            return ParsedMobiHeader(
                compression = compression,
                textRecordCount = textRecordCount,
                encryptionType = encryptionType,
                textEncoding = 65001,
                title = fallbackTitle,
                author = "",
                firstImageIndex = null,
                coverOffset = null,
                kf8BoundaryIndex = null,
                extraDataFlags = 0,
            )
        }
        val headerLengthLong = readU32BE(rec0, 20)
        val headerLength = headerLengthLong.coerceAtMost(rec0.size.toLong()).toInt()
        val textEncoding = if (rec0.size >= 32) readU32BE(rec0, 28).toInt() else 65001
        val charset = if (textEncoding == 65001) Charsets.UTF_8 else Charset.forName("windows-1252")

        var title = fallbackTitle
        if (rec0.size >= 92) {
            val fullNameOff = readU32BE(rec0, 84)
            val fullNameLen = readU32BE(rec0, 88)
            if (fullNameOff > 0L && fullNameLen > 0L && fullNameOff <= rec0.size.toLong() && fullNameLen <= rec0.size.toLong() - fullNameOff) {
                val parsed = String(rec0, fullNameOff.toInt(), fullNameLen.toInt(), charset).trim().trim('\u0000')
                if (parsed.isNotEmpty()) title = parsed
            }
        }

        val firstImageIndex = if (rec0.size >= 112) {
            val idx = readU32BE(rec0, 108)
            if (idx > 0L && idx < 0xFFFFFFL) idx.toInt() else null
        } else {
            null
        }

        val fdstIndex = if (headerLengthLong >= 196L && rec0.size >= 196) {
            val idx = readU32BE(rec0, 192)
            if (idx > 0L && idx < 0xFFFFFFL) idx.toInt() else null
        } else {
            null
        }

        val extraDataFlags = if (headerLengthLong >= 228L && rec0.size >= 244) {
            readU16BE(rec0, 242)
        } else {
            0
        }

        var author = ""
        var coverOffset: Int? = null
        var kf8BoundaryIndex: Int? = null

        val exthFlags = if (rec0.size >= 132) readU32BE(rec0, 128).toInt() else 0
        val exthOffsetLong = 16L + headerLengthLong
        if ((exthFlags and 0x40) != 0 && exthOffsetLong >= 16L && exthOffsetLong <= rec0.size.toLong() - 12L &&
            String(rec0, exthOffsetLong.toInt(), 4, Charsets.US_ASCII) == "EXTH"
        ) {
            val exthOffset = exthOffsetLong.toInt()
            val exthCount = readU32BE(rec0, exthOffset + 8).coerceIn(0L, 512L).toInt()
            var cursor = exthOffset + 12
            for (i in 0 until exthCount) {
                if (cursor > rec0.size - 8) break
                val recType = readU32BE(rec0, cursor).toInt()
                val recLenLong = readU32BE(rec0, cursor + 4)
                if (recLenLong < 8L || recLenLong > (rec0.size - cursor).toLong()) break
                val recLen = recLenLong.toInt()
                val dataStart = cursor + 8
                val dataLen = recLen - 8
                when (recType) {
                    100 -> {
                        val a = String(rec0, dataStart, dataLen, charset).trim().trim('\u0000')
                        if (a.isNotEmpty()) author = if (author.isEmpty()) a else "$author、$a"
                    }
                    503 -> {
                        val t = String(rec0, dataStart, dataLen, charset).trim().trim('\u0000')
                        if (t.isNotEmpty()) title = t
                    }
                    201 -> if (dataLen >= 4) {
                        val off = readU32BE(rec0, dataStart)
                        if (off >= 0L && off < 0xFFFFFFL) coverOffset = off.toInt()
                    }
                    121 -> if (dataLen >= 4) {
                        val idx = readU32BE(rec0, dataStart)
                        if (idx > 0L && idx < 0xFFFFFFL) kf8BoundaryIndex = idx.toInt()
                    }
                }
                cursor += recLen
            }
        }

        return ParsedMobiHeader(
            compression = compression,
            textRecordCount = textRecordCount,
            encryptionType = encryptionType,
            textEncoding = textEncoding,
            title = title,
            author = author,
            firstImageIndex = firstImageIndex,
            coverOffset = coverOffset,
            kf8BoundaryIndex = kf8BoundaryIndex,
            extraDataFlags = extraDataFlags,
            fdstIndex = fdstIndex,
        )
    }

    internal fun decompressPalmDoc(input: ByteArray): ByteArray {
        var buf = ByteArray((input.size * 2).coerceAtLeast(64))
        var outSize = 0
        fun ensureCap(additional: Int) {
            val needed = outSize + additional
            if (needed > buf.size) {
                buf = buf.copyOf(maxOf(buf.size * 2, needed))
            }
        }
        var i = 0
        while (i < input.size) {
            val c = input[i].toInt() and 0xFF
            i += 1
            when {
                c == 0 -> {
                    ensureCap(1)
                    buf[outSize++] = 0
                }
                c in 1..8 -> {
                    val count = c.coerceAtMost(input.size - i)
                    ensureCap(count)
                    System.arraycopy(input, i, buf, outSize, count)
                    outSize += count
                    i += count
                }
                c in 9..0x7F -> {
                    ensureCap(1)
                    buf[outSize++] = c.toByte()
                }
                c in 0x80..0xBF -> {
                    if (i >= input.size) break
                    val next = input[i].toInt() and 0xFF
                    i += 1
                    val pair = ((c shl 8) or next) and 0x3FFF
                    val distance = pair shr 3
                    val length = (pair and 0x07) + 3
                    if (distance > 0 && distance <= outSize) {
                        ensureCap(length)
                        for (k in 0 until length) {
                            buf[outSize] = buf[outSize - distance]
                            outSize += 1
                        }
                    }
                }
                else -> {
                    ensureCap(2)
                    buf[outSize++] = 0x20
                    buf[outSize++] = (c xor 0x80).toByte()
                }
            }
        }
        return buf.copyOf(outSize)
    }

    internal fun stripMobiTrailingData(record: ByteArray, extraDataFlags: Int): ByteArray {
        if (extraDataFlags == 0 || record.isEmpty()) return record
        var end = record.size
        var flags = extraDataFlags shr 1
        while (flags > 0 && end > 0) {
            if ((flags and 1) != 0) {
                val trailLen = readBackwardVarInt(record, end)
                end = (end - trailLen).coerceAtLeast(0)
            }
            flags = flags shr 1
        }
        if ((extraDataFlags and 1) != 0 && end > 0) {
            val multibyteCount = (record[end - 1].toInt() and 0x03) + 1
            end = (end - multibyteCount).coerceAtLeast(0)
        }
        return if (end == record.size) record else record.copyOfRange(0, end)
    }

    private fun readBackwardVarInt(data: ByteArray, endExclusive: Int): Int {
        var result = 0
        var shift = 0
        var pos = endExclusive - 1
        var count = 0
        while (pos >= 0 && count < 4) {
            val b = data[pos].toInt() and 0xFF
            result = result or ((b and 0x7F) shl shift)
            shift += 7
            pos -= 1
            count += 1
            if ((b and 0x80) != 0) break
        }
        return result.coerceIn(0, endExclusive)
    }

    private fun resolveKf8PrimaryFlowEnd(
        totalBytes: Int,
        activeBaseRecord: Int,
        fdstIndex: Int?,
        numRecords: Int,
        getRecord: (Int) -> ByteArray,
    ): Int {
        if (totalBytes <= 0) return 0
        val candidateIndices = buildList {
            if (fdstIndex != null) {
                add(activeBaseRecord + fdstIndex)
                if (activeBaseRecord > 0) add(fdstIndex)
            }
        }
        var fdstRec: ByteArray? = null
        for (idx in candidateIndices) {
            if (idx in 1 until numRecords) {
                val r = getRecord(idx)
                if (r.size >= 20 && String(r, 0, 4, Charsets.US_ASCII) == "FDST") {
                    fdstRec = r
                    break
                }
            }
        }
        if (fdstRec == null) return totalBytes
        val flowCount = readU32BE(fdstRec, 8).toInt()
        if (flowCount < 2 || fdstRec.size < 20) return totalBytes
        val flow0Start = readU32BE(fdstRec, 12).toInt()
        val flow0End = readU32BE(fdstRec, 16).toInt()
        if (flow0Start == 0 && flow0End in 64..totalBytes) {
            return flow0End
        }
        return totalBytes
    }

    private fun resolveMobiEmbedFile(rawToken: String, recIndexToFile: Map<Int, String>): String? {
        val trimmed = rawToken.trim()
        if (trimmed.isEmpty()) return null
        val base32 = trimmed.toIntOrNull(32)
        if (base32 != null) {
            recIndexToFile[base32]?.let { return it }
            recIndexToFile[base32 + 1]?.let { return it }
        }
        val base10 = trimmed.toIntOrNull(10)
        if (base10 != null) {
            recIndexToFile[base10]?.let { return it }
            recIndexToFile[base10 + 1]?.let { return it }
        }
        return null
    }

    private fun rewriteMobiHtmlImages(rawHtml: String, recIndexToFile: Map<Int, String>): String {
        // Always strip document wrappers (<?xml?>, <!DOCTYPE>, <head>, <html>, <body>) instead of
        // slicing only <body>...</body>, because KF8/AZW3 emits skeleton <body> shells followed by
        // actual chapter FRAG content outside </html>.
        val bodyContent = rawHtml
            .replace(Regex("""<\?xml[\s\S]*?\?>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<!DOCTYPE[\s\S]*?>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<head\b[^>]*>[\s\S]*?</head>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""</?(?:html|body)\b[^>]*>""", RegexOption.IGNORE_CASE), "")
        val noScripts = bodyContent
            .replace(Regex("""<script\b[^>]*>[\s\S]*?</script>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<style\b[^>]*>[\s\S]*?</style>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<idx:[^>]*>[\s\S]*?</idx:[^>]*>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<mbp:nu\b[^>]*>[\s\S]*?</mbp:nu>""", RegexOption.IGNORE_CASE), "")
        if (recIndexToFile.isEmpty()) return noScripts
        val recIndexRegex = Regex("""<img\b([^>]*?)(?:media)?recindex\s*=\s*["']?(\d+)["']?([^>]*?)/?>""", RegexOption.IGNORE_CASE)
        val afterRecIndex = recIndexRegex.replace(noScripts) { match ->
            val recIdx = match.groupValues[2].toIntOrNull()
            val fileName = recIdx?.let { recIndexToFile[it] }
            if (fileName != null) {
                """<img src="../Images/$fileName" alt=""/>"""
            } else {
                ""
            }
        }
        val embedImgRegex = Regex("""<img\b[^>]*?src\s*=\s*["']kindle:embed:([0-9A-Za-z]+)(?:\?[^"']*)?["'][^>]*?/?>""", RegexOption.IGNORE_CASE)
        val afterEmbedImg = embedImgRegex.replace(afterRecIndex) { match ->
            val fileName = resolveMobiEmbedFile(match.groupValues[1], recIndexToFile)
            if (fileName != null) {
                """<img src="../Images/$fileName" alt=""/>"""
            } else {
                ""
            }
        }
        val embedSvgImageRegex = Regex(
            """<image\b[^>]*?(?:xlink:)?href\s*=\s*["']kindle:embed:([0-9A-Za-z]+)(?:\?[^"']*)?["'][^>]*?(?:/>|>\s*</image>)""",
            RegexOption.IGNORE_CASE,
        )
        return embedSvgImageRegex.replace(afterEmbedImg) { match ->
            val fileName = resolveMobiEmbedFile(match.groupValues[1], recIndexToFile)
            if (fileName != null) {
                """<img src="../Images/$fileName" alt=""/>"""
            } else {
                ""
            }
        }
    }

    private fun findSafeHtmlSplitIndex(segment: String, start: Int, tentativeEnd: Int): Int {
        val minSplit = start + MAX_CHAPTER_CHARS / 3
        val closeTags = listOf("</p>", "</div>", "</blockquote>", "</h1>", "</h2>", "</h3>", "</section>", "</ul>", "</ol>")
        var bestSplit = -1
        for (tag in closeTags) {
            val idx = segment.lastIndexOf(tag, tentativeEnd, ignoreCase = true)
            if (idx > minSplit) {
                val candidate = idx + tag.length
                if (candidate <= tentativeEnd && candidate > bestSplit) {
                    bestSplit = candidate
                }
            }
        }
        return if (bestSplit > minSplit) bestSplit else tentativeEnd
    }

    private fun splitHtmlIntoChapters(html: String, fallbackTitle: String): List<UnpackedEbookChapter> {
        var rawSegments = html
            .split(Regex("""<mbp:pagebreak\s*/?>""", RegexOption.IGNORE_CASE))
            .map { it.trim() }
            .filter { stripXmlTags(it).trim().isNotEmpty() || it.contains("<img", ignoreCase = true) }

        if (rawSegments.size <= 1) {
            val h1Matches = Regex("""<h1\b""", RegexOption.IGNORE_CASE).findAll(html).toList()
            val h2Matches = Regex("""<h2\b""", RegexOption.IGNORE_CASE).findAll(html).toList()
            val headingSplits = when {
                h2Matches.size >= 3 && h2Matches.size > h1Matches.size -> {
                    Regex("""<h[12]\b""", RegexOption.IGNORE_CASE).findAll(html).toList()
                }
                h1Matches.size >= 2 -> h1Matches
                h2Matches.size >= 2 -> h2Matches
                else -> emptyList()
            }
            if (headingSplits.size >= 2) {
                val parts = mutableListOf<String>()
                for (i in headingSplits.indices) {
                    val start = headingSplits[i].range.first
                    val end = if (i + 1 < headingSplits.size) headingSplits[i + 1].range.first else html.length
                    val slice = html.substring(start, end).trim()
                    if (stripXmlTags(slice).trim().isNotEmpty() || slice.contains("<img", ignoreCase = true)) {
                        parts.add(slice)
                    }
                }
                if (parts.size >= 2) {
                    val prefix = html.substring(0, headingSplits.first().range.first).trim()
                    if (stripXmlTags(prefix).trim().isNotEmpty() || prefix.contains("<img", ignoreCase = true)) {
                        rawSegments = listOf(prefix) + parts
                    } else {
                        rawSegments = parts
                    }
                }
            }
        }

        val expanded = mutableListOf<Pair<String, String?>>()
        val sourceList = if (rawSegments.isEmpty()) listOf(html) else rawSegments
        val headingRegex = Regex("""<h[1-3]\b[^>]*>([\s\S]*?)</h[1-3]>""", RegexOption.IGNORE_CASE)
        for (seg in sourceList) {
            val segHeading = headingRegex.find(seg)?.groupValues?.get(1)
                ?.let { stripXmlTags(it) }
                ?.replace(Regex("\\s+"), " ")
                ?.trim()
                ?.take(64)
                ?.ifEmpty { null }
            if (seg.length <= MAX_CHAPTER_CHARS) {
                expanded.add(seg to segHeading)
            } else {
                var start = 0
                var partIndex = 0
                while (start < seg.length) {
                    val tentativeEnd = (start + MAX_CHAPTER_CHARS).coerceAtMost(seg.length)
                    val splitAt = if (tentativeEnd < seg.length) {
                        findSafeHtmlSplitIndex(seg, start, tentativeEnd)
                    } else {
                        tentativeEnd
                    }
                    val partTitle = when {
                        partIndex == 0 -> segHeading
                        segHeading != null -> "$segHeading（续 ${partIndex + 1}）"
                        else -> null
                    }
                    expanded.add(seg.substring(start, splitAt) to partTitle)
                    start = splitAt
                    partIndex += 1
                }
            }
        }

        if (expanded.isEmpty()) {
            return listOf(
                UnpackedEbookChapter(
                    fileName = "ch_0001.xhtml",
                    title = fallbackTitle,
                    xhtml = wrapChapterXhtml(fallbackTitle, "<p>（空内容）</p>"),
                ),
            )
        }

        return expanded.mapIndexed { idx, (chunk, inheritedTitle) ->
            val headingMatch = headingRegex.find(chunk)
            val headingText = headingMatch?.groupValues?.get(1)?.let { stripXmlTags(it) }
                ?.replace(Regex("\\s+"), " ")
                ?.trim()
                .orEmpty()
            val chTitle = when {
                headingText.isNotEmpty() -> headingText.take(64)
                !inheritedTitle.isNullOrBlank() -> inheritedTitle
                expanded.size == 1 -> fallbackTitle
                else -> "第 ${idx + 1} 章"
            }
            UnpackedEbookChapter(
                fileName = "ch_${(idx + 1).toString().padStart(4, '0')}.xhtml",
                title = chTitle,
                xhtml = wrapChapterXhtml(chTitle, sanitizeHtmlToXhtmlFragment(chunk)),
            )
        }
    }

    internal fun sanitizeHtmlToXhtmlFragment(fragment: String): String {
        val cleaned = fragment
            .replace(Regex("""</?(?:mbp|idx):[^>]+>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""</?font\b[^>]*>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""\s+(?:filepos|aid|bgcolor|color)\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""\s+(?:width|height)\s*=\s*["']?0(?:px|pt|em|%)?["']?""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<br\b[^>]*/?>""", RegexOption.IGNORE_CASE), "<br/>")
            .replace(Regex("""<hr\b([^>]*?)/?>""", RegexOption.IGNORE_CASE)) { m ->
                val attrs = m.groupValues[1].trim().trimEnd('/').trim()
                if (attrs.isEmpty()) "<hr/>" else "<hr $attrs/>"
            }
            .replace(Regex("""<img\b([^>]*?)(?<!/)>""", RegexOption.IGNORE_CASE)) { m ->
                val attrs = m.groupValues[1].trim()
                "<img $attrs/>"
            }
            .replace(Regex("""&nbsp;""", RegexOption.IGNORE_CASE), "&#160;")
            .replace(Regex("""&(?!(?:#\d+|#x[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);)"""), "&amp;")
            .replace(Regex("""<p\b[^>]*>(?:\s|&#160;|<br/>)*</p>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""<div\b[^>]*>(?:\s|&#160;|<br/>)*</div>""", RegexOption.IGNORE_CASE), "")
            .trim()
        return cleaned.ifBlank { "<p>&#160;</p>" }
    }

    private fun safeUrlDecode(raw: String): String {
        if (!raw.contains('%')) return raw
        return runCatching { java.net.URLDecoder.decode(raw.replace("+", "%2B"), "UTF-8") }.getOrDefault(raw)
    }

    private fun resolveFb2ImageFile(rawHref: String, imageIdToFile: Map<String, String>): String? {
        val clean = rawHref.trim().removePrefix("#")
        if (clean.isEmpty()) return null
        imageIdToFile[clean]?.let { return it }
        imageIdToFile[clean.lowercase()]?.let { return it }
        val decoded = safeUrlDecode(clean)
        imageIdToFile[decoded]?.let { return it }
        return imageIdToFile[decoded.lowercase()]
    }

    private fun extractNestedFb2Sections(
        containerXml: String,
        parentPrefix: String = "",
    ): List<Pair<String, String>> {
        val topLevel = extractTopLevelSections(containerXml)
        if (topLevel.isEmpty()) return emptyList()
        val result = mutableListOf<Pair<String, String>>()
        val openTagRegex = Regex("""^<section\b[^>]*>""", RegexOption.IGNORE_CASE)
        val closeTagRegex = Regex("""</section>\s*$""", RegexOption.IGNORE_CASE)
        for (secXml in topLevel) {
            val inner = secXml.replace(openTagRegex, "").replace(closeTagRegex, "")
            val children = extractTopLevelSections(inner)
            if (children.size < 2) {
                val ownTitle = stripXmlTags(extractFirstTagBody(inner, "title").orEmpty())
                    .replace(Regex("\\s+"), " ")
                    .trim()
                val fullTitle = when {
                    parentPrefix.isNotEmpty() && ownTitle.isNotEmpty() -> "$parentPrefix · $ownTitle"
                    ownTitle.isNotEmpty() -> ownTitle
                    else -> parentPrefix
                }
                result.add(fullTitle to secXml)
            } else {
                val firstChildIdx = inner.indexOf(children.first())
                val prefixXml = if (firstChildIdx > 0) inner.substring(0, firstChildIdx) else ""
                val containerTitle = stripXmlTags(extractFirstTagBody(prefixXml, "title").orEmpty())
                    .replace(Regex("\\s+"), " ")
                    .trim()
                val nextPrefix = when {
                    parentPrefix.isNotEmpty() && containerTitle.isNotEmpty() -> "$parentPrefix · $containerTitle"
                    containerTitle.isNotEmpty() -> containerTitle
                    else -> parentPrefix
                }
                val prefixWithoutTitle = prefixXml.replace(Regex("""<title\b[^>]*>[\s\S]*?</title>""", RegexOption.IGNORE_CASE), "")
                if (stripXmlTags(prefixWithoutTitle).trim().isNotEmpty() || prefixWithoutTitle.contains("<image", ignoreCase = true)) {
                    result.add(nextPrefix to prefixXml)
                }
                result.addAll(extractNestedFb2Sections(inner, nextPrefix))
            }
        }
        return result
    }

    private fun extractTopLevelSections(bodyXml: String): List<String> {
        val result = mutableListOf<String>()
        val tokenRegex = Regex("""<(/?)section\b[^>]*>""", RegexOption.IGNORE_CASE)
        var depth = 0
        var startIdx = -1
        for (match in tokenRegex.findAll(bodyXml)) {
            val isClosing = match.groupValues[1] == "/"
            if (!isClosing) {
                if (depth == 0) startIdx = match.range.first
                depth += 1
            } else {
                depth -= 1
                if (depth == 0 && startIdx >= 0) {
                    result.add(bodyXml.substring(startIdx, match.range.last + 1))
                    startIdx = -1
                } else if (depth < 0) {
                    depth = 0
                }
            }
        }
        return result
    }

    private fun convertFb2FragmentToHtml(xml: String, imageIdToFile: Map<String, String>): String {
        var out = xml
        val imgRegex = Regex("""<image\b([^>]*?)(?:/>|>\s*</image>)""", RegexOption.IGNORE_CASE)
        out = imgRegex.replace(out) { match ->
            val href = extractImageHref("<image ${match.groupValues[1]}/>")?.removePrefix("#")
            val fileName = href?.let { resolveFb2ImageFile(it, imageIdToFile) }
            if (fileName != null) """<img src="../Images/$fileName" alt=""/>""" else ""
        }
        var titleCount = 0
        out = out
            .replace(Regex("""<title\b[^>]*>([\s\S]*?)</title>""", RegexOption.IGNORE_CASE)) { m ->
                val text = stripXmlTags(m.groupValues[1]).replace(Regex("\\s+"), " ").trim()
                if (text.isNotEmpty()) {
                    titleCount += 1
                    val tag = if (titleCount == 1) "h1" else "h2"
                    "<$tag>${escapeXml(text)}</$tag>"
                } else {
                    ""
                }
            }
            .replace(Regex("""<subtitle\b[^>]*>([\s\S]*?)</subtitle>""", RegexOption.IGNORE_CASE)) { m ->
                val text = stripXmlTags(m.groupValues[1]).replace(Regex("\\s+"), " ").trim()
                if (text.isNotEmpty()) "<h3>${escapeXml(text)}</h3>" else ""
            }
            .replace(Regex("""(?:<empty-line\s*/?>\s*)+""", RegexOption.IGNORE_CASE), """<hr class="omni-scene-break"/>""")
            .replace(Regex("""<text-author\b[^>]*>([\s\S]*?)</text-author>""", RegexOption.IGNORE_CASE)) { m ->
                val text = stripXmlTags(m.groupValues[1]).replace(Regex("\\s+"), " ").trim()
                if (text.isNotEmpty()) """<p class="signature" align="right">${escapeXml(text)}</p>""" else ""
            }
            .replace(Regex("""<date\b[^>]*>([\s\S]*?)</date>""", RegexOption.IGNORE_CASE)) { m ->
                val text = stripXmlTags(m.groupValues[1]).replace(Regex("\\s+"), " ").trim()
                if (text.isNotEmpty()) """<p class="signature" align="right">${escapeXml(text)}</p>""" else ""
            }
            .replace(Regex("""<v\b[^>]*>""", RegexOption.IGNORE_CASE), """<p class="verse">""")
            .replace(Regex("""</v>""", RegexOption.IGNORE_CASE), "</p>")
            .replace(Regex("""<(poem|stanza)\b[^>]*>""", RegexOption.IGNORE_CASE), """<div class="poem">""")
            .replace(Regex("""</(poem|stanza)>""", RegexOption.IGNORE_CASE), "</div>")
            .replace(Regex("""<(epigraph|cite|annotation)\b[^>]*>""", RegexOption.IGNORE_CASE), "<blockquote>")
            .replace(Regex("""</(epigraph|cite|annotation)>""", RegexOption.IGNORE_CASE), "</blockquote>")
            .replace(Regex("""<emphasis\b[^>]*>""", RegexOption.IGNORE_CASE), "<em>")
            .replace(Regex("""</emphasis>""", RegexOption.IGNORE_CASE), "</em>")
            .replace(Regex("""</?section\b[^>]*>""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""</?body\b[^>]*>""", RegexOption.IGNORE_CASE), "")
        return sanitizeHtmlToXhtmlFragment(out)
    }

    private fun extractImageHref(xmlFragment: String): String? {
        val m = Regex("""(?:[a-zA-Z0-9_-]+:)?href\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(xmlFragment)
        return m?.groupValues?.get(1)?.trim()
    }

    private fun extractFirstTagBody(xml: String, tagName: String): String? {
        val regex = Regex("""<$tagName\b[^>]*>([\s\S]*?)</$tagName>""", RegexOption.IGNORE_CASE)
        return regex.find(xml)?.groupValues?.get(1)
    }

    private fun extractXmlAttr(attrs: String, attrName: String): String? {
        val regex = Regex("""\b$attrName\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
        return regex.find(attrs)?.groupValues?.get(1)
    }

    private fun stripXmlTags(text: String): String =
        text.replace(Regex("""<[^>]+>"""), " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace("&#160;", " ")

    private fun decodeXmlBytes(bytes: ByteArray): String {
        if (bytes.size >= 2) {
            val b0 = bytes[0].toInt() and 0xFF
            val b1 = bytes[1].toInt() and 0xFF
            if (b0 == 0xFF && b1 == 0xFE) return String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
            if (b0 == 0xFE && b1 == 0xFF) return String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
        }
        val head = String(bytes, 0, bytes.size.coerceAtMost(256), Charsets.ISO_8859_1)
        val encMatch = Regex("""encoding\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(head)
        val charset = encMatch?.groupValues?.get(1)?.let { name ->
            runCatching { Charset.forName(name.trim()) }.getOrNull()
        } ?: Charsets.UTF_8
        return String(bytes, charset)
    }

    private fun resolveImageType(contentType: String, bytes: ByteArray): Pair<String, String> {
        sniffImageMagic(bytes)?.let { return it }
        return when {
            contentType.contains("png") -> "png" to "image/png"
            contentType.contains("gif") -> "gif" to "image/gif"
            contentType.contains("webp") -> "webp" to "image/webp"
            else -> "jpg" to "image/jpeg"
        }
    }

    private fun sniffImageMagic(bytes: ByteArray): Pair<String, String>? {
        if (bytes.size < 12) return null
        val b0 = bytes[0].toInt() and 0xFF
        val b1 = bytes[1].toInt() and 0xFF
        val b2 = bytes[2].toInt() and 0xFF
        val b3 = bytes[3].toInt() and 0xFF
        return when {
            b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF -> "jpg" to "image/jpeg"
            b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47 -> "png" to "image/png"
            b0 == 0x47 && b1 == 0x49 && b2 == 0x46 && b3 == 0x38 -> "gif" to "image/gif"
            b0 == 0x52 && b1 == 0x49 && b2 == 0x46 && b3 == 0x46 &&
                bytes[8].toInt() == 0x57 && bytes[9].toInt() == 0x45 &&
                bytes[10].toInt() == 0x42 && bytes[11].toInt() == 0x50 -> "webp" to "image/webp"
            b0 == 0x42 && b1 == 0x4D -> "bmp" to "image/bmp"
            else -> null
        }
    }

    internal fun decodeBase64(raw: String): ByteArray {
        val out = ByteArrayOutputStream()
        var acc = 0
        var bits = 0
        for (ch in raw) {
            val v = when (ch) {
                in 'A'..'Z' -> ch.code - 'A'.code
                in 'a'..'z' -> ch.code - 'a'.code + 26
                in '0'..'9' -> ch.code - '0'.code + 52
                '+' -> 62
                '/' -> 63
                '=' -> break
                else -> -1
            }
            if (v < 0) continue
            acc = (acc shl 6) or v
            bits += 6
            if (bits >= 8) {
                bits -= 8
                out.write((acc shr bits) and 0xFF)
            }
        }
        return out.toByteArray()
    }

    private fun readU16BE(bytes: ByteArray, offset: Int): Int =
        ((bytes[offset].toInt() and 0xFF) shl 8) or (bytes[offset + 1].toInt() and 0xFF)

    private fun readU32BE(bytes: ByteArray, offset: Int): Long =
        ((bytes[offset].toLong() and 0xFF) shl 24) or
            ((bytes[offset + 1].toLong() and 0xFF) shl 16) or
            ((bytes[offset + 2].toLong() and 0xFF) shl 8) or
            (bytes[offset + 3].toLong() and 0xFF)

    private fun escapeXml(text: String): String = text
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")
        .replace("'", "&apos;")

    private fun wrapChapterXhtml(title: String, bodyHtml: String): String =
        """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><meta charset="utf-8"/><title>${escapeXml(title)}</title></head>
<body>
$bodyHtml
</body>
</html>"""

    private fun buildContainerXml(): String =
        """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>"""

    private fun buildContentOpf(archive: UnpackedEbookArchive): String {
        val sb = StringBuilder()
        sb.appendLine("""<?xml version="1.0" encoding="UTF-8"?>""")
        sb.appendLine("""<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="bookid">""")
        sb.appendLine("""  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">""")
        sb.appendLine("""    <dc:title>${escapeXml(archive.title)}</dc:title>""")
        sb.appendLine("""    <dc:creator>${escapeXml(archive.author)}</dc:creator>""")
        if (archive.coverImageFileName != null) {
            sb.appendLine("""    <meta name="cover" content="cover-image"/>""")
        }
        sb.appendLine("""  </metadata>""")
        sb.appendLine("""  <manifest>""")
        sb.appendLine("""    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>""")
        archive.chapters.forEachIndexed { idx, ch ->
            sb.appendLine("""    <item id="ch_${idx + 1}" href="Text/${ch.fileName}" media-type="application/xhtml+xml"/>""")
        }
        archive.images.forEachIndexed { idx, img ->
            val id = if (img.fileName == archive.coverImageFileName) "cover-image" else "img_${idx + 1}"
            sb.appendLine("""    <item id="$id" href="Images/${img.fileName}" media-type="${img.mediaType}"/>""")
        }
        sb.appendLine("""  </manifest>""")
        sb.appendLine("""  <spine toc="ncx">""")
        archive.chapters.forEachIndexed { idx, _ ->
            sb.appendLine("""    <itemref idref="ch_${idx + 1}"/>""")
        }
        sb.appendLine("""  </spine>""")
        sb.appendLine("""</package>""")
        return sb.toString()
    }

    private fun buildTocNcx(archive: UnpackedEbookArchive): String {
        val sb = StringBuilder()
        sb.appendLine("""<?xml version="1.0" encoding="UTF-8"?>""")
        sb.appendLine("""<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">""")
        sb.appendLine("""  <docTitle><text>${escapeXml(archive.title)}</text></docTitle>""")
        sb.appendLine("""  <navMap>""")
        archive.chapters.forEachIndexed { idx, ch ->
            sb.appendLine("""    <navPoint id="np_${idx + 1}" playOrder="${idx + 1}">""")
            sb.appendLine("""      <navLabel><text>${escapeXml(ch.title)}</text></navLabel>""")
            sb.appendLine("""      <content src="Text/${ch.fileName}"/>""")
            sb.appendLine("""    </navPoint>""")
        }
        sb.appendLine("""  </navMap>""")
        sb.appendLine("""</ncx>""")
        return sb.toString()
    }
}
