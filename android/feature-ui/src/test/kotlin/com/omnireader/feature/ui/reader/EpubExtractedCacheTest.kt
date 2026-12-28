package com.omnireader.feature.ui.reader

import com.omnireader.core.model.CachePolicy
import com.omnireader.engine.reader.epub.EpubReaderEngine
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class EpubExtractedCacheTest {
    private fun createTestEpub(dir: File, name: String, jpegBytes: ByteArray, pngBytes: ByteArray): File {
        val epubFile = File(dir, name)
        ZipOutputStream(FileOutputStream(epubFile)).use { zos ->
            fun addEntry(entryName: String, bytes: ByteArray) {
                zos.putNextEntry(ZipEntry(entryName))
                zos.write(bytes)
                zos.closeEntry()
            }
            addEntry(
                "META-INF/container.xml",
                """<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""".toByteArray(Charsets.UTF_8),
            )
            addEntry(
                "OEBPS/content.opf",
                """<package version="3.0"><metadata><dc:title>插图测试书</dc:title></metadata><manifest><item id="ch1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/><item id="cov" href="Images/cover.jpg" media-type="image/jpeg"/></manifest><spine><itemref idref="ch1"/></spine></package>""".toByteArray(Charsets.UTF_8),
            )
            addEntry(
                "OEBPS/Text/ch1.xhtml",
                """<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>Ch1</title></head><body><h1>第一章</h1><img src="../Images/cover.jpg" alt="cover"/></body></html>""".toByteArray(Charsets.UTF_8),
            )
            addEntry("OEBPS/Images/cover.jpg", jpegBytes)
            addEntry("OEBPS/Images/图 片.png", pngBytes)
            addEntry("OEBPS/Styles/book.css", "body { color: #222; }".toByteArray(Charsets.UTF_8))
        }
        return epubFile
    }

    @Test
    fun extractAndResolveResources_returnsNullEncodingForImagesAndExactMimeAndCorsHeader() {
        val tempRoot = Files.createTempDirectory("omni_epub_cache_test").toFile()
        try {
            val cacheDir = File(tempRoot, "cache")
            val jpegHeader = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte(), 0x11, 0x22, 0x33)
            val pngHeader = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
            val epubFile = createTestEpub(tempRoot, "illustrated.epub", jpegHeader, pngHeader)
            val lru = EpubExtractedCache.createLruManager(cacheDir, CachePolicy())

            val extractedDir = EpubExtractedCache.extractIfNeeded(
                epubFile = epubFile,
                cacheDir = cacheDir,
                bookId = "local:illustrated_01",
                lruManager = lru,
                nowMs = 1000L,
            )

            // 1. Relative path `OEBPS/Text/../Images/cover.jpg` -> JPEG with encoding == null & CORS
            val imgRes = EpubExtractedCache.resolveResource(
                extractedDir,
                "${EpubReaderEngine.VIRTUAL_ORIGIN}/OEBPS/Text/../Images/cover.jpg?v=1#top",
            )
            assertNotNull("Expected cover.jpg to resolve", imgRes.file)
            assertEquals("image/jpeg", imgRes.mimeType)
            assertNull("Image WebResourceResponse MUST have encoding = null", imgRes.encoding)
            assertFalse(imgRes.isHtmlDocument)
            assertEquals("*", imgRes.responseHeaders["Access-Control-Allow-Origin"])
            assertArrayEquals(jpegHeader, imgRes.file!!.readBytes())

            // 2. Percent-encoded Chinese PNG filename + case-insensitive folder match
            val pngRes = EpubExtractedCache.resolveResource(
                extractedDir,
                "${EpubReaderEngine.VIRTUAL_ORIGIN}/oebps/images/%E5%9B%BE%20%E7%89%87.png",
            )
            assertNotNull("Expected Chinese PNG to resolve", pngRes.file)
            assertEquals("image/png", pngRes.mimeType)
            assertNull("PNG MUST have encoding = null", pngRes.encoding)
            assertArrayEquals(pngHeader, pngRes.file!!.readBytes())

            // 3. Chapter XHTML returns text/html + UTF-8 and safely injects omni-epub-runtime.js
            val chRes = EpubExtractedCache.resolveResource(
                extractedDir,
                "${EpubReaderEngine.VIRTUAL_ORIGIN}/OEBPS/Text/ch1.xhtml",
            )
            assertNotNull(chRes.file)
            assertEquals("text/html", chRes.mimeType)
            assertEquals("UTF-8", chRes.encoding)
            assertTrue(chRes.isHtmlDocument)
            val injected = EpubExtractedCache.injectRuntimeScript(chRes.file!!.readText(Charsets.UTF_8))
            assertTrue(injected.contains(EpubReaderEngine.RUNTIME_SCRIPT_PATH))
            assertTrue(injected.indexOf(EpubReaderEngine.RUNTIME_SCRIPT_PATH) < injected.lastIndexOf("</body>"))

            // 4. foliate-js virtual router: blob:/data: MUST pass through, /__omni__/*.js -> application/javascript, /book/* -> raw entry
            assertTrue(
                EpubExtractedCache.classifyVirtualRoute("blob:https://epub.omnireader.local/1234-5678") is EpubVirtualRoute.Passthrough,
            )
            assertTrue(
                EpubExtractedCache.classifyVirtualRoute("data:image/png;base64,iVBORw0KGgo=") is EpubVirtualRoute.Passthrough,
            )

            val hostJsRoute = EpubExtractedCache.classifyVirtualRoute(
                "${EpubReaderEngine.VIRTUAL_ORIGIN}/__omni__/vendor/foliate-js/view.js",
            ) as EpubVirtualRoute.HostAsset
            assertEquals("vendor/foliate-js/view.js", hostJsRoute.assetRelativePath)
            assertEquals("application/javascript", hostJsRoute.mimeType)
            assertEquals("UTF-8", hostJsRoute.encoding)
            assertEquals("*", hostJsRoute.responseHeaders["Access-Control-Allow-Origin"])

            val bookImgRoute = EpubExtractedCache.classifyVirtualRoute(
                "${EpubReaderEngine.VIRTUAL_ORIGIN}/book/OEBPS/Text/../Images/cover.jpg",
            ) as EpubVirtualRoute.BookFile
            val rawImg = EpubExtractedCache.resolveRawBookEntry(extractedDir, bookImgRoute.entryPath)
            assertNotNull(rawImg.file)
            assertEquals("image/jpeg", rawImg.mimeType)
            assertNull("foliate-js /book/ binary image MUST have encoding = null", rawImg.encoding)
            assertEquals("*", rawImg.responseHeaders["Access-Control-Allow-Origin"])
        } finally {
            tempRoot.deleteRecursively()
        }
    }
}
