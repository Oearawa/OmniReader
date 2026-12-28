package com.omnireader.engine.reader.epub

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.Base64
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class ReflowableBookUnpackerTest {

    private val samplePngBytes = byteArrayOf(
        0x89.toByte(), 0x50, 0x4E, 0x47,
        0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52,
    )

    private fun buildSampleFb2Xml(): String {
        val coverBase64 = Base64.getEncoder().encodeToString(samplePngBytes)
        return """<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
  <description>
    <title-info>
      <author>
        <first-name>Leo</first-name>
        <last-name>Tolstoy</last-name>
      </author>
      <book-title>星河远航</book-title>
      <coverpage>
        <image l:href="#cover.png"/>
      </coverpage>
    </title-info>
  </description>
  <body>
    <section>
      <title><p>第一章 启程</p></title>
      <p><image l:href="#cover.png"/></p>
      <p>清晨的港口静悄悄。</p>
    </section>
    <section>
      <title><p>第二章 远方</p></title>
      <p>帆船驶向深蓝海面。</p>
    </section>
  </body>
  <binary id="cover.png" content-type="image/png">$coverBase64</binary>
</FictionBook>"""
    }

    @Test
    fun parseFb2Xml_parsesMetadataCoverImageRewriteAndSections() {
        val archive = ReflowableBookUnpacker.parseFb2Xml(buildSampleFb2Xml(), fallbackTitle = "回退标题")

        assertEquals("星河远航", archive.title)
        assertEquals("Leo Tolstoy", archive.author)
        assertEquals("img_0001.png", archive.coverImageFileName)
        assertEquals(1, archive.images.size)
        assertEquals("img_0001.png", archive.images[0].fileName)
        assertEquals("image/png", archive.images[0].mediaType)
        assertArrayEquals(samplePngBytes, archive.images[0].bytes)

        assertEquals(2, archive.chapters.size)
        val ch1 = archive.chapters[0]
        val ch2 = archive.chapters[1]
        assertEquals("ch_0001.xhtml", ch1.fileName)
        assertEquals("第一章 启程", ch1.title)
        assertTrue(ch1.xhtml.contains("""src="../Images/img_0001.png""""))
        assertFalse(ch1.xhtml.contains("""l:href="#cover.png""""))
        assertTrue(ch1.xhtml.contains("清晨的港口静悄悄。"))

        assertEquals("ch_0002.xhtml", ch2.fileName)
        assertEquals("第二章 远方", ch2.title)
        assertTrue(ch2.xhtml.contains("帆船驶向深蓝海面。"))
    }

    @Test
    fun unpackFb2FileToEpubDir_unpacksFb2ZipAndParsesWithEpubPackageParser() {
        val tempRoot = Files.createTempDirectory("omni_fb2_zip_test").toFile()
        try {
            val fb2ZipFile = File(tempRoot, "voyage.fb2.zip")
            ZipOutputStream(fb2ZipFile.outputStream()).use { zos ->
                zos.putNextEntry(ZipEntry("voyage.fb2"))
                zos.write(buildSampleFb2Xml().toByteArray(Charsets.UTF_8))
                zos.closeEntry()
            }

            val outputDir = File(tempRoot, "unpacked")
            val archive = ReflowableBookUnpacker.unpackFb2FileToEpubDir(
                sourceFile = fb2ZipFile,
                targetDir = outputDir,
                fallbackTitle = "voyage",
            )
            assertEquals("星河远航", archive.title)

            val containerFile = File(outputDir, "META-INF/container.xml")
            val opfFile = File(outputDir, "OEBPS/content.opf")
            val ncxFile = File(outputDir, "OEBPS/toc.ncx")
            val ch1File = File(outputDir, "OEBPS/Text/ch_0001.xhtml")
            val ch2File = File(outputDir, "OEBPS/Text/ch_0002.xhtml")
            val imgFile = File(outputDir, "OEBPS/Images/img_0001.png")

            assertTrue(containerFile.isFile)
            assertTrue(opfFile.isFile)
            assertTrue(ncxFile.isFile)
            assertTrue(ch1File.isFile)
            assertTrue(ch2File.isFile)
            assertTrue(imgFile.isFile)
            assertArrayEquals(samplePngBytes, imgFile.readBytes())

            val pkg = EpubPackageParser.parsePackage(
                containerXml = containerFile.readText(Charsets.UTF_8),
                opfXml = opfFile.readText(Charsets.UTF_8),
                tocXml = ncxFile.readText(Charsets.UTF_8),
            )
            assertEquals("OEBPS/content.opf", pkg.opfPath)
            assertEquals("星河远航", pkg.title)
            assertEquals("Leo Tolstoy", pkg.author)
            assertEquals("OEBPS/Images/img_0001.png", pkg.coverHref)
            assertEquals(2, pkg.spine.size)
            assertEquals("OEBPS/Text/ch_0001.xhtml", pkg.spine[0].href)
            assertEquals("OEBPS/Text/ch_0002.xhtml", pkg.spine[1].href)
            assertEquals(2, pkg.toc.size)
            assertEquals("第一章 启程", pkg.toc[0].title)
            assertEquals(0, pkg.toc[0].spineIndex)
            assertEquals("第二章 远方", pkg.toc[1].title)
            assertEquals(1, pkg.toc[1].spineIndex)
        } finally {
            tempRoot.deleteRecursively()
        }
    }

    @Test
    fun parseMobiBytes_uncompressed_parsesMetadataCoverImageRewriteAndChapters() {
        val html = "<html><body><h1>Chapter One</h1><p>Hello world</p>" +
            """<img recindex="00001"/><mbp:pagebreak/>""" +
            "<h1>Chapter Two</h1><p>Goodbye world</p></body></html>"
        val mobiBytes = buildMinimalMobi(
            compression = 1,
            encryptionType = 0,
            title = "Mobi Test Book",
            author = "Alice Writer",
            coverOffset = 0,
            textRecords = listOf(html.toByteArray(Charsets.UTF_8)),
            imageRecords = listOf(samplePngBytes),
        )

        val archive = ReflowableBookUnpacker.parseMobiBytes(mobiBytes, fallbackTitle = "fallback")

        assertEquals("Mobi Test Book", archive.title)
        assertEquals("Alice Writer", archive.author)
        assertEquals("img_0001.png", archive.coverImageFileName)
        assertEquals(1, archive.images.size)
        assertEquals("image/png", archive.images[0].mediaType)
        assertArrayEquals(samplePngBytes, archive.images[0].bytes)

        assertEquals(2, archive.chapters.size)
        assertEquals("ch_0001.xhtml", archive.chapters[0].fileName)
        assertEquals("Chapter One", archive.chapters[0].title)
        assertTrue(archive.chapters[0].xhtml.contains("Hello world"))
        assertTrue(archive.chapters[0].xhtml.contains("""src="../Images/img_0001.png""""))
        assertFalse(archive.chapters[0].xhtml.contains("recindex="))

        assertEquals("ch_0002.xhtml", archive.chapters[1].fileName)
        assertEquals("Chapter Two", archive.chapters[1].title)
        assertTrue(archive.chapters[1].xhtml.contains("Goodbye world"))
    }

    @Test
    fun parseMobiBytes_palmDocCompressed_decompressesLz77AndParsesBook() {
        val prefix = """<html><body><h1>Chapter One</h1><p>Hello"""
        val expectedHtml = prefix +
            """ world Hello world</p><img recindex="00001"/><mbp:pagebreak/>""" +
            """<h1>Chapter Two</h1><p>Hello world</p></body></html>"""

        val compressed = ByteArrayOutputStream().apply {
            // Literal prefix: "<html><body><h1>Chapter One</h1><p>Hello" (all ASCII 0x20..0x7E)
            write(prefix.toByteArray(Charsets.US_ASCII))
            // 0xC0..0xFF space+char encoding: " world"
            write(0xC0 or 'w'.code)
            write("orld".toByteArray(Charsets.US_ASCII))
            // 0xC0..0xFF space+char encoding: " H" -> followed by back-ref of " world" (6 bytes, dist=12)
            val distHello = 12 // "Hello world " is 12 bytes before current end (" world" starts at -12)
            write(0xC0 or 'H'.code)
            write("ello".toByteArray(Charsets.US_ASCII))
            // Back-ref " world" (length 6, distance 11)
            writePalmDocBackRef(this, distance = distHello, length = 6)
            write("""</p><img recindex="00001"/><mbp:pagebreak/><h1>Chapter Two</h1><p>""".toByteArray(Charsets.US_ASCII))
            // Back-ref "Hello world" is 11 bytes: split into length 6 + length 5 from the end of "</p><img..."
            val soFar = """<html><body><h1>Chapter One</h1><p>Hello world Hello world</p><img recindex="00001"/><mbp:pagebreak/><h1>Chapter Two</h1><p>"""
            val helloStart = soFar.indexOf("Hello world")
            val distToHelloWorld = soFar.length - helloStart
            writePalmDocBackRef(this, distance = distToHelloWorld, length = 6) // "Hello "
            writePalmDocBackRef(this, distance = distToHelloWorld, length = 5) // "world"
            write("</p></body></html>".toByteArray(Charsets.US_ASCII))
        }.toByteArray()

        // Sanity-check test vector actually exercises both PalmDOC LZ77 token classes
        assertTrue(compressed.any { (it.toInt() and 0xFF) in 0x80..0xBF })
        assertTrue(compressed.any { (it.toInt() and 0xFF) in 0xC0..0xFF })
        assertEquals(
            expectedHtml,
            String(ReflowableBookUnpacker.decompressPalmDoc(compressed), Charsets.UTF_8),
        )

        val mobiBytes = buildMinimalMobi(
            compression = 2,
            encryptionType = 0,
            title = "LZ77 AZW3 Book",
            author = "Bob Author",
            coverOffset = 0,
            textRecords = listOf(compressed),
            imageRecords = listOf(samplePngBytes),
        )

        val archive = ReflowableBookUnpacker.parseMobiBytes(mobiBytes, fallbackTitle = "fallback")

        assertEquals("LZ77 AZW3 Book", archive.title)
        assertEquals("Bob Author", archive.author)
        assertEquals("img_0001.png", archive.coverImageFileName)
        assertEquals(1, archive.images.size)
        assertEquals(2, archive.chapters.size)
        assertEquals("Chapter One", archive.chapters[0].title)
        assertTrue(archive.chapters[0].xhtml.contains("Hello world Hello world"))
        assertTrue(archive.chapters[0].xhtml.contains("""src="../Images/img_0001.png""""))
        assertEquals("Chapter Two", archive.chapters[1].title)
        assertTrue(archive.chapters[1].xhtml.contains("Hello world"))
    }

    @Test
    fun parseMobiBytes_drmEncrypted_throwsDrmException() {
        val mobiBytes = buildMinimalMobi(
            compression = 1,
            encryptionType = 2,
            title = "Protected",
            author = "DRM Author",
            coverOffset = null,
            textRecords = listOf("<p>secret</p>".toByteArray(Charsets.UTF_8)),
            imageRecords = emptyList(),
        )
        val ex = runCatching { ReflowableBookUnpacker.parseMobiBytes(mobiBytes) }.exceptionOrNull()
        assertTrue(ex is ReflowableUnpackException)
        assertTrue(requireNotNull(ex?.message).contains("DRM"))
    }

    @Test
    fun parseMobiBytes_huffCdicCompression_throwsUnsupportedException() {
        val mobiBytes = buildMinimalMobi(
            compression = 17480,
            encryptionType = 0,
            title = "Compressed",
            author = "Huff Author",
            coverOffset = null,
            textRecords = listOf("<p>data</p>".toByteArray(Charsets.UTF_8)),
            imageRecords = emptyList(),
        )
        val ex = runCatching { ReflowableBookUnpacker.parseMobiBytes(mobiBytes) }.exceptionOrNull()
        assertTrue(ex is ReflowableUnpackException)
        assertTrue(requireNotNull(ex?.message).contains("HUFF/CDIC"))
    }

    @Test
    fun parseMobiBytes_truncatedOrCorruptedHeader_throwsReflowableUnpackException() {
        val shortBytes = ByteArray(32)
        val exShort = runCatching { ReflowableBookUnpacker.parseMobiBytes(shortBytes) }.exceptionOrNull()
        assertTrue(exShort is ReflowableUnpackException)

        val badNumRecords = ByteArray(100)
        badNumRecords[76] = 0x00
        badNumRecords[77] = 0x50 // 80 records -> table exceeds file size
        val exBadTable = runCatching { ReflowableBookUnpacker.parseMobiBytes(badNumRecords) }.exceptionOrNull()
        assertTrue(exBadTable is ReflowableUnpackException)

        val badOffset = ByteArray(78 + 2 * 8 + 4)
        badOffset[76] = 0x00
        badOffset[77] = 0x02
        ByteBuffer.wrap(badOffset, 78, 4).order(ByteOrder.BIG_ENDIAN).putInt(9999)
        val exBadOffset = runCatching { ReflowableBookUnpacker.parseMobiBytes(badOffset) }.exceptionOrNull()
        assertTrue(exBadOffset is ReflowableUnpackException)
    }

    @Test
    fun parseMobiBytes_kf8MultiBodyKindleEmbedAndH1Split_parsesAllChaptersAndImages() {
        val pngBytes = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        )
        val kf8Html = """<html><head><title>x</title></head><body><h1>版权页</h1><p>版权说明</p></body></html>""" +
            """<html><head><title>x</title></head><body><h1>第一章 山野</h1><p><img src="kindle:embed:0001?mime=image/png"/></p><p>正文甲</p></body></html>""" +
            """<html><head><title>x</title></head><body><h1>第二章 归途</h1><p>正文乙</p></body></html>"""
        val mobiBytes = buildMinimalMobi(
            compression = 1,
            encryptionType = 0,
            title = "KF8 Sample",
            author = "KF8 Author",
            coverOffset = 0,
            textRecords = listOf(kf8Html.toByteArray(Charsets.UTF_8)),
            imageRecords = listOf(pngBytes),
        )
        val archive = ReflowableBookUnpacker.parseMobiBytes(mobiBytes)
        assertEquals("KF8 Sample", archive.title)
        assertEquals("KF8 Author", archive.author)
        assertEquals(3, archive.chapters.size)
        assertEquals("版权页", archive.chapters[0].title)
        assertEquals("第一章 山野", archive.chapters[1].title)
        assertEquals("第二章 归途", archive.chapters[2].title)
        assertTrue(archive.chapters[1].xhtml.contains("../Images/img_0001.png"))
        assertTrue(archive.chapters[2].xhtml.contains("正文乙"))

        // Standalone KF8 skeleton variant: empty <body>\n</body> shells with real content outside
        val skeletonHtml = """<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title></head><body>
</body></html><div class="ch"><h1>版权页</h1><p>版权说明</p></div>""" +
            """<html><head><title>y</title></head><body>
</body></html><div class="ch"><h1>第一章 云边</h1><p><img src="kindle:embed:0001?mime=image/png"/></p><p>真实正文甲</p></div>""" +
            """<div class="ch"><h1>第二章 晚风</h1><p>真实正文乙</p></div>"""
        val skeletonMobi = buildMinimalMobi(
            compression = 1,
            encryptionType = 0,
            title = "KF8 Skeleton",
            author = "Author B",
            coverOffset = 0,
            textRecords = listOf(skeletonHtml.toByteArray(Charsets.UTF_8)),
            imageRecords = listOf(pngBytes),
        )
        val skeletonArchive = ReflowableBookUnpacker.parseMobiBytes(skeletonMobi)
        assertEquals(3, skeletonArchive.chapters.size)
        assertEquals("第一章 云边", skeletonArchive.chapters[1].title)
        assertTrue(skeletonArchive.chapters[1].xhtml.contains("../Images/img_0001.png"))
        assertTrue(skeletonArchive.chapters[1].xhtml.contains("真实正文甲"))
        assertEquals("第二章 晚风", skeletonArchive.chapters[2].title)
        assertTrue(skeletonArchive.chapters[2].xhtml.contains("真实正文乙"))
    }

    @Test
    fun parseFb2Xml_missingBody_throwsReflowableUnpackException() {
        val noBodyXml = """<?xml version="1.0" encoding="utf-8"?>
<FictionBook>
  <description>
    <title-info><book-title>无正文书</book-title></title-info>
  </description>
</FictionBook>"""
        val ex = runCatching { ReflowableBookUnpacker.parseFb2Xml(noBodyXml) }.exceptionOrNull()
        assertTrue(ex is ReflowableUnpackException)
    }

    @Test
    fun sanitizeHtmlAndFb2Typography_normalizesXhtmlAndPreservesLongChapterTitles() {
        // 1. XHTML sanitization: self-closes void tags, escapes bare &, strips Kindle attrs & empty <p>
        val dirtyHtml = """
            <p filepos="00123" bgcolor="#fff"><font color="red">A & B &nbsp;C</font><br><img src="../Images/a.jpg" width="0" height="0"></p>
            <p>  &nbsp; </p>
            <hr class="sep">
            <idx:entry>ignored</idx:entry>
        """.trimIndent()
        val sanitized = ReflowableBookUnpacker.sanitizeHtmlToXhtmlFragment(dirtyHtml)
        assertTrue(sanitized.contains("A &amp; B &#160;C"))
        assertTrue(sanitized.contains("<br/>"))
        assertTrue(sanitized.contains("<hr class=\"sep\"/>"))
        assertTrue(sanitized.contains("<img src=\"../Images/a.jpg\"/>"))
        assertFalse(sanitized.contains("filepos"))
        assertFalse(sanitized.contains("bgcolor"))
        assertFalse(sanitized.contains("<font"))
        assertFalse(sanitized.contains("<idx:"))

        // 2. FB2 hierarchical titles, empty-line collapse, poem/signature mapping
        val fb2Xml = """<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns:l="http://www.w3.org/1999/xlink">
  <description>
    <title-info>
      <book-title>排版测试集</book-title>
      <author><first-name>测试</first-name><last-name>作者</last-name></author>
    </title-info>
  </description>
  <body>
    <section>
      <title><p>第一章 诗与远方</p></title>
      <epigraph><p>题记内容</p><text-author>——某某</text-author></epigraph>
      <p>第一段正文。</p>
      <empty-line/><empty-line/>
      <subtitle>小节副标题</subtitle>
      <poem><stanza><v>床前明月光</v><v>疑是地上霜</v></stanza></poem>
      <section><title><p>嵌套小节标题</p></title><p>小节正文。</p></section>
    </section>
  </body>
</FictionBook>"""
        val fb2Archive = ReflowableBookUnpacker.parseFb2Xml(fb2Xml)
        assertEquals(1, fb2Archive.chapters.size)
        val chXhtml = fb2Archive.chapters[0].xhtml
        assertTrue(chXhtml.contains("<h1>第一章 诗与远方</h1>"))
        assertTrue(chXhtml.contains("<h2>嵌套小节标题</h2>"))
        assertTrue(chXhtml.contains("<h3>小节副标题</h3>"))
        assertTrue(chXhtml.contains("<hr class=\"omni-scene-break\"/>"))
        assertTrue(chXhtml.contains("<div class=\"poem\">"))
        assertTrue(chXhtml.contains("<p class=\"verse\">床前明月光</p>"))
        assertTrue(chXhtml.contains("<p class=\"signature\" align=\"right\">——某某</p>"))

        // 3. Long MOBI chapter (>24,000 chars) splits safely on </p> and keeps parent heading
        val longBody = buildString {
            append("<h1>超长章节标题</h1>")
            repeat(900) { idx ->
                append("<p>这是第${idx}段用于测试超长章节在块级标签边界安全切分的中文测试段落内容。</p>")
            }
        }
        val longMobi = buildMinimalMobi(
            compression = 1,
            encryptionType = 0,
            title = "Long Chapter Book",
            author = "Tester",
            coverOffset = null,
            textRecords = listOf("<html><body>$longBody</body></html>".toByteArray(Charsets.UTF_8)),
            imageRecords = emptyList(),
        )
        val longArchive = ReflowableBookUnpacker.parseMobiBytes(longMobi)
        assertTrue("Expected >= 2 split chapters", longArchive.chapters.size >= 2)
        assertEquals("超长章节标题", longArchive.chapters[0].title)
        assertEquals("超长章节标题（续 2）", longArchive.chapters[1].title)
        assertFalse(longArchive.chapters[0].xhtml.contains("<p><p>"))
    }

    private fun writePalmDocBackRef(out: ByteArrayOutputStream, distance: Int, length: Int) {
        require(distance in 1..2047) { "Invalid distance: $distance" }
        require(length in 3..10) { "Invalid length: $length" }
        val pair = (distance shl 3) or (length - 3)
        out.write(0x80 or ((pair shr 8) and 0x3F))
        out.write(pair and 0xFF)
    }

    private fun buildMinimalMobi(
        compression: Int,
        encryptionType: Int,
        title: String,
        author: String,
        coverOffset: Int?,
        textRecords: List<ByteArray>,
        imageRecords: List<ByteArray>,
    ): ByteArray {
        val headerLength = 232
        val exthOffset = 16 + headerLength // 248

        val exthEntries = mutableListOf<Pair<Int, ByteArray>>()
        exthEntries.add(100 to author.toByteArray(Charsets.UTF_8))
        exthEntries.add(503 to title.toByteArray(Charsets.UTF_8))
        if (coverOffset != null) {
            val buf = ByteBuffer.allocate(4).order(ByteOrder.BIG_ENDIAN).putInt(coverOffset).array()
            exthEntries.add(201 to buf)
        }
        val exthBodyLen = exthEntries.sumOf { 8 + it.second.size }
        val exthTotalLen = 12 + exthBodyLen

        val rec0 = ByteArray(exthOffset + exthTotalLen)
        val rec0Buf = ByteBuffer.wrap(rec0).order(ByteOrder.BIG_ENDIAN)
        rec0Buf.putShort(0, compression.toShort())
        rec0Buf.putShort(8, textRecords.size.toShort())
        rec0Buf.putShort(12, encryptionType.toShort())
        "MOBI".toByteArray(Charsets.US_ASCII).copyInto(rec0, destinationOffset = 16)
        rec0Buf.putInt(20, headerLength)
        rec0Buf.putInt(28, 65001) // UTF-8
        val firstImageIndex = if (imageRecords.isNotEmpty()) 1 + textRecords.size else 0xFFFFFFFF.toInt()
        rec0Buf.putInt(108, firstImageIndex)
        rec0Buf.putInt(128, 0x40) // EXTH present
        rec0Buf.putShort(242, 0) // extraDataFlags

        "EXTH".toByteArray(Charsets.US_ASCII).copyInto(rec0, destinationOffset = exthOffset)
        rec0Buf.putInt(exthOffset + 4, exthTotalLen)
        rec0Buf.putInt(exthOffset + 8, exthEntries.size)
        var cursor = exthOffset + 12
        for ((type, payload) in exthEntries) {
            rec0Buf.putInt(cursor, type)
            rec0Buf.putInt(cursor + 4, 8 + payload.size)
            payload.copyInto(rec0, destinationOffset = cursor + 8)
            cursor += 8 + payload.size
        }

        val allRecords = mutableListOf<ByteArray>()
        allRecords.add(rec0)
        allRecords.addAll(textRecords)
        allRecords.addAll(imageRecords)

        val tableSize = 78 + allRecords.size * 8
        val out = ByteArrayOutputStream()
        val header = ByteArray(tableSize)
        val headerBuf = ByteBuffer.wrap(header).order(ByteOrder.BIG_ENDIAN)
        headerBuf.putShort(76, allRecords.size.toShort())
        var nextOffset = tableSize
        allRecords.forEachIndexed { idx, rec ->
            headerBuf.putInt(78 + idx * 8, nextOffset)
            nextOffset += rec.size
        }
        out.write(header)
        allRecords.forEach { out.write(it) }
        return out.toByteArray()
    }

    @Test
    fun parseMobiBytes_kf8NonEmptyCoverBodyDoesNotDropTrailingFragmentsAndSvgImages() {
        val pngBytes = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        )
        val kf8Html = """<html><body><svg><image xlink:href="kindle:embed:0001?mime=image/png"/></svg></body></html>""" +
            """<h1>第一卷</h1><p>卷首语</p>""" +
            """<h2>第一章 初遇</h2><p>正文内容甲</p>""" +
            """<h2>第二章 重逢</h2><p><img src="kindle:embed:0001?mime=image/png"/></p><p>正文内容乙</p>""" +
            """<h2>第三章 尾声</h2><p>正文内容丙</p>"""
        val mobiBytes = buildMinimalMobi(
            compression = 1,
            encryptionType = 0,
            title = "KF8 Frag Book",
            author = "Author",
            coverOffset = 0,
            textRecords = listOf(kf8Html.toByteArray(Charsets.UTF_8)),
            imageRecords = listOf(pngBytes),
        )
        val archive = ReflowableBookUnpacker.parseMobiBytes(mobiBytes)
        assertTrue("Expected >= 4 chapters from h1+h2 split, got ${archive.chapters.size}", archive.chapters.size >= 4)
        assertTrue(archive.chapters.any { it.xhtml.contains("../Images/img_0001.png") })
        assertTrue(archive.chapters.any { it.title.contains("第二章 重逢") && it.xhtml.contains("正文内容乙") })
        assertTrue(archive.chapters.any { it.title.contains("第三章 尾声") && it.xhtml.contains("正文内容丙") })
    }

    @Test
    fun parseFb2Xml_nestedVolumeSectionsAndCaseInsensitiveImageRefs() {
        val pngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        val fb2Xml = """<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns:l="http://www.w3.org/1999/xlink">
  <description>
    <title-info>
      <book-title>分卷 FB2</book-title>
      <author><nickname>作者甲</nickname></author>
    </title-info>
  </description>
  <body>
    <section>
      <title><p>第一卷</p></title>
      <section><title><p>第一章</p></title><p>甲正文</p><image l:href="#Cover%201.JPG"></image></section>
      <section><title><p>第二章</p></title><p>乙正文</p></section>
    </section>
  </body>
  <binary id="cover 1.jpg" content-type="image/png">$pngB64</binary>
</FictionBook>"""
        val archive = ReflowableBookUnpacker.parseFb2Xml(fb2Xml)
        assertEquals(2, archive.chapters.size)
        assertEquals("第一卷 · 第一章", archive.chapters[0].title)
        assertEquals("第一卷 · 第二章", archive.chapters[1].title)
        assertTrue(archive.chapters[0].xhtml.contains("../Images/img_0001.png"))
        assertFalse(archive.chapters[0].xhtml.contains("</image>"))
    }
}
