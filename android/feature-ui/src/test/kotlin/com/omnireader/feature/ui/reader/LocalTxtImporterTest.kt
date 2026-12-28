package com.omnireader.feature.ui.reader

import com.omnireader.core.model.BookFormat
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class LocalTxtImporterTest {

    @Test
    fun detectBookFormat_handlesMagicBytesAndOemOctetStreamMime() {
        val pdfHeader = "%PDF-1.7".toByteArray(Charsets.US_ASCII)
        val zipHeader = byteArrayOf(0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00)

        // OEM file manager reports PDF without .pdf extension as application/octet-stream
        assertEquals(
            BookFormat.PDF,
            LocalTxtImporter.detectBookFormat("download_1234", "application/octet-stream", pdfHeader),
        )
        // OEM file manager reports .epub as application/zip or application/octet-stream
        assertEquals(
            BookFormat.EPUB,
            LocalTxtImporter.detectBookFormat("三体.epub", "application/zip", zipHeader),
        )
        assertEquals(
            BookFormat.EPUB,
            LocalTxtImporter.detectBookFormat("novel.EPUB", "application/octet-stream", zipHeader),
        )
        // Plain text reported as octet-stream
        assertEquals(
            BookFormat.TXT,
            LocalTxtImporter.detectBookFormat("斗破苍穹.txt", "application/octet-stream", "第一章".toByteArray()),
        )
        // MOBI / PRC
        assertEquals(
            BookFormat.MOBI,
            LocalTxtImporter.detectBookFormat("novel.mobi", "application/octet-stream", ByteArray(0)),
        )
        assertEquals(
            BookFormat.MOBI,
            LocalTxtImporter.detectBookFormat("BOOK.PRC", "application/x-mobipocket-ebook", ByteArray(0)),
        )
        // AZW3 / AZW
        assertEquals(
            BookFormat.AZW3,
            LocalTxtImporter.detectBookFormat("kindle.azw3", "application/octet-stream", ByteArray(0)),
        )
        assertEquals(
            BookFormat.AZW3,
            LocalTxtImporter.detectBookFormat("LEGACY.AZW", "application/vnd.amazon.ebook", ByteArray(0)),
        )
        assertEquals(
            BookFormat.AZW3,
            LocalTxtImporter.detectBookFormat("book_no_ext", "application/x-mobi8-ebook", ByteArray(0)),
        )
        // FB2 / FB2.ZIP
        assertEquals(
            BookFormat.FB2,
            LocalTxtImporter.detectBookFormat("classic.fb2", "application/x-fictionbook+xml", ByteArray(0)),
        )
        assertEquals(
            BookFormat.FB2,
            LocalTxtImporter.detectBookFormat("story.fb2.zip", "application/zip", zipHeader),
        )
        assertEquals(
            BookFormat.FB2,
            LocalTxtImporter.detectBookFormat("STORY.FB2.ZIP", "application/x-zip-compressed-fb2", zipHeader),
        )
        // Unsupported formats must return null (not silently treated as TXT)
        assertNull(LocalTxtImporter.detectBookFormat("photo.png", "image/png", byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47)))
        assertNull(LocalTxtImporter.detectBookFormat("archive.zip", "application/zip", zipHeader))
    }

    @Test
    fun importFromFile_copiesToManagedSandboxAndParsesTxtAndEpub() = runBlocking {
        val tempRoot = Files.createTempDirectory("omni_import_test").toFile()
        val booksDir = File(tempRoot, "books")
        try {
            // 1. TXT managed import
            val srcTxt = File(tempRoot, "sample.txt")
            srcTxt.writeText("第一章 启程\n风起青萍之末。\n\n第二章 远方\n长风破浪会有时。\n", Charsets.UTF_8)

            val txtRes = LocalTxtImporter.importFromFile(
                sourceFile = srcTxt,
                displayName = "sample.txt",
                mimeType = "application/octet-stream",
                booksDir = booksDir,
            )
            assertTrue(txtRes is SingleImportResult.Success)
            val txtBook = (txtRes as SingleImportResult.Success).book
            assertEquals(BookFormat.TXT, txtBook.format)
            assertEquals(2, txtBook.totalChapters)
            assertTrue(txtBook.bookId.startsWith("local:"))
            val managedTxt = File(requireNotNull(txtBook.localPath))
            assertTrue(managedTxt.exists())
            assertEquals(booksDir.canonicalPath, managedTxt.parentFile?.canonicalPath)
            assertTrue(managedTxt.name.endsWith(".txt"))

            // 2. Minimal real ZIP EPUB managed import
            val srcEpub = File(tempRoot, "demo.epub")
            ZipOutputStream(srcEpub.outputStream()).use { zos ->
                zos.putNextEntry(ZipEntry("META-INF/container.xml"))
                zos.write(
                    """<?xml version="1.0"?><container version="1.0"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"""
                        .toByteArray(Charsets.UTF_8),
                )
                zos.closeEntry()
                zos.putNextEntry(ZipEntry("OEBPS/content.opf"))
                zos.write(
                    """<?xml version="1.0"?><package version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>测试精排</dc:title><dc:creator>作者甲</dc:creator></metadata><manifest><item id="c1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/></spine></package>"""
                        .toByteArray(Charsets.UTF_8),
                )
                zos.closeEntry()
            }

            val epubRes = LocalTxtImporter.importFromFile(
                sourceFile = srcEpub,
                displayName = "demo.epub",
                mimeType = "application/zip",
                booksDir = booksDir,
            )
            assertTrue(epubRes is SingleImportResult.Success)
            val epubBook = (epubRes as SingleImportResult.Success).book
            assertEquals(BookFormat.EPUB, epubBook.format)
            assertEquals("测试精排", epubBook.title)
            assertEquals("作者甲", epubBook.author)
            assertTrue(File(requireNotNull(epubBook.localPath)).exists())

            // 3. MOBI fast managed import
            val srcMobi = File(tempRoot, "sample_book.mobi")
            srcMobi.writeBytes("STUB-MOBI-PAYLOAD".toByteArray(Charsets.US_ASCII))
            val mobiRes = LocalTxtImporter.importFromFile(
                sourceFile = srcMobi,
                displayName = "sample_book.mobi",
                mimeType = "application/octet-stream",
                booksDir = booksDir,
            )
            assertTrue(mobiRes is SingleImportResult.Success)
            val mobiBook = (mobiRes as SingleImportResult.Success).book
            assertEquals(BookFormat.MOBI, mobiBook.format)
            assertEquals("sample_book", mobiBook.title)
            val managedMobi = File(requireNotNull(mobiBook.localPath))
            assertTrue(managedMobi.exists())
            assertTrue(managedMobi.name.endsWith(".mobi"))

            // 4. AZW3 fast managed import
            val srcAzw3 = File(tempRoot, "sample_book.azw3")
            srcAzw3.writeBytes("STUB-AZW3-PAYLOAD".toByteArray(Charsets.US_ASCII))
            val azw3Res = LocalTxtImporter.importFromFile(
                sourceFile = srcAzw3,
                displayName = "sample_book.azw3",
                mimeType = "application/octet-stream",
                booksDir = booksDir,
            )
            assertTrue(azw3Res is SingleImportResult.Success)
            val azw3Book = (azw3Res as SingleImportResult.Success).book
            assertEquals(BookFormat.AZW3, azw3Book.format)
            assertEquals("sample_book", azw3Book.title)
            val managedAzw3 = File(requireNotNull(azw3Book.localPath))
            assertTrue(managedAzw3.exists())
            assertTrue(managedAzw3.name.endsWith(".azw3"))

            // 5. FB2 fast managed import
            val srcFb2 = File(tempRoot, "novel.fb2")
            srcFb2.writeText("<FictionBook><body><section><p>hi</p></section></body></FictionBook>", Charsets.UTF_8)
            val fb2Res = LocalTxtImporter.importFromFile(
                sourceFile = srcFb2,
                displayName = "novel.fb2",
                mimeType = "application/x-fictionbook+xml",
                booksDir = booksDir,
            )
            assertTrue(fb2Res is SingleImportResult.Success)
            val fb2Book = (fb2Res as SingleImportResult.Success).book
            assertEquals(BookFormat.FB2, fb2Book.format)
            assertEquals("novel", fb2Book.title)
            val managedFb2 = File(requireNotNull(fb2Book.localPath))
            assertTrue(managedFb2.exists())
            assertTrue(managedFb2.name.endsWith(".fb2"))

            // 6. FB2.ZIP fast managed import (verifies double-extension stripping -> title == "story")
            val srcFb2Zip = File(tempRoot, "story.fb2.zip")
            ZipOutputStream(srcFb2Zip.outputStream()).use { zos ->
                zos.putNextEntry(ZipEntry("story.fb2"))
                zos.write("<FictionBook><body><section><p>zip</p></section></body></FictionBook>".toByteArray(Charsets.UTF_8))
                zos.closeEntry()
            }
            val fb2ZipRes = LocalTxtImporter.importFromFile(
                sourceFile = srcFb2Zip,
                displayName = "story.fb2.zip",
                mimeType = "application/zip",
                booksDir = booksDir,
            )
            assertTrue(fb2ZipRes is SingleImportResult.Success)
            val fb2ZipBook = (fb2ZipRes as SingleImportResult.Success).book
            assertEquals(BookFormat.FB2, fb2ZipBook.format)
            assertEquals("story", fb2ZipBook.title)
            val managedFb2Zip = File(requireNotNull(fb2ZipBook.localPath))
            assertTrue(managedFb2Zip.exists())
            assertTrue(managedFb2Zip.name.endsWith(".fb2"))

            // 7. Unsupported file rejected cleanly
            val srcImg = File(tempRoot, "cover.jpg")
            srcImg.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte()))
            val imgRes = LocalTxtImporter.importFromFile(
                sourceFile = srcImg,
                displayName = "cover.jpg",
                mimeType = "image/jpeg",
                booksDir = booksDir,
            )
            assertTrue(imgRes is SingleImportResult.Unsupported)
        } finally {
            tempRoot.deleteRecursively()
        }
    }
}
