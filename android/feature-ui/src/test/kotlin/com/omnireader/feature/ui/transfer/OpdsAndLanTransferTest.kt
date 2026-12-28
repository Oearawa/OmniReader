package com.omnireader.feature.ui.transfer

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.LanTransferStatus
import com.omnireader.core.model.OpdsCatalogConfig
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.URL
import java.nio.file.Files

class OpdsAndLanTransferTest {
    private val sampleCalibreFeedXml = """<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dc="http://purl.org/dc/terms/">
  <title>家庭 Calibre 书库</title>
  <link rel="search" type="application/opensearchdescription+xml" href="/opds/search.xml" />
  <link rel="next" type="application/atom+xml;profile=opds-catalog;kind=acquisition" href="books?page=2" />
  <entry>
    <id>nav-recent</id>
    <title>最新上架</title>
    <summary><![CDATA[最近导入的 <b>精品</b> 书籍]]></summary>
    <link rel="subsection" type="application/atom+xml;profile=opds-catalog;kind=acquisition" href="/opds/recent" />
  </entry>
  <entry>
    <id>urn:uuid:book-santi</id>
    <title>三体 &amp; 黑暗森林</title>
    <author><name>刘慈欣</name></author>
    <dc:language>zh</dc:language>
    <summary>地球往事三部曲</summary>
    <link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="/covers/santi.jpg" />
    <link rel="http://opds-spec.org/acquisition/open-access" type="text/plain" href="/download/santi.txt" title="TXT" />
    <link rel="http://opds-spec.org/acquisition" type="application/pdf" href="/download/santi.pdf" title="PDF" />
  </entry>
</feed>"""

    private val sampleOpenSearchXml = """<?xml version="1.0" encoding="UTF-8"?>
<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
  <Url type="application/atom+xml" template="/opds/search?q={searchTerms}&amp;page={startPage?}" />
</OpenSearchDescription>"""

    @Test
    fun opdsServiceParsesFeedResolvesSearchAuthAndDeduplicatesDownloads() = runBlocking {
        val seenAuthHeaders = mutableListOf<String?>()
        val sampleTxtBytes = "第一章 科学边界\n汪淼看着眼前的倒计时。\n\n第二章 台球\n物理规律从未改变。\n".toByteArray(Charsets.UTF_8)

        val mockTransport = object : OpdsHttpTransport {
            override suspend fun getText(url: String, headers: Map<String, String>): OpdsHttpResponse {
                seenAuthHeaders.add(headers["Authorization"])
                return when {
                    url == "http://198.51.100.10:8083/opds/index.xml" ->
                        OpdsHttpResponse(200, "application/atom+xml", bodyText = sampleCalibreFeedXml)
                    url == "http://198.51.100.10:8083/opds/search.xml" ->
                        OpdsHttpResponse(200, "application/opensearchdescription+xml", bodyText = sampleOpenSearchXml)
                    url == "http://198.51.100.10:8083/opds/search?q=%E4%B8%89%E4%BD%93" ->
                        OpdsHttpResponse(200, "application/atom+xml", bodyText = sampleCalibreFeedXml)
                    else -> OpdsHttpResponse(404)
                }
            }

            override suspend fun downloadBytes(url: String, headers: Map<String, String>): OpdsHttpResponse {
                seenAuthHeaders.add(headers["Authorization"])
                return if (url == "http://198.51.100.10:8083/download/santi.txt") {
                    OpdsHttpResponse(200, "text/plain", bodyBytes = sampleTxtBytes)
                } else {
                    OpdsHttpResponse(404)
                }
            }
        }

        val service = OpdsCatalogService(mockTransport)
        val catalog = OpdsCatalogConfig(
            catalogId = "cat-1",
            name = "Calibre",
            baseUrl = "http://198.51.100.10:8083/opds/index.xml",
            username = "reader",
            password = "secret",
        )

        val feedRes = service.fetchFeed(catalog)
        assertTrue(feedRes is OpdsFeedLoadResult.Success)
        val feed = (feedRes as OpdsFeedLoadResult.Success).feed
        assertEquals("家庭 Calibre 书库", feed.title)
        assertEquals("http://198.51.100.10:8083/opds/books?page=2", feed.nextPageUrl)
        assertEquals(
            "http://198.51.100.10:8083/opds/search?q={searchTerms}&page={startPage?}",
            feed.searchTemplateUrl,
        )
        assertEquals(2, feed.entries.size)
        assertTrue(feed.entries[0].isNavigation)
        assertEquals("http://198.51.100.10:8083/opds/recent", feed.entries[0].navigationUrl)

        val bookEntry = feed.entries[1]
        assertFalse(bookEntry.isNavigation)
        assertEquals("三体 & 黑暗森林", bookEntry.title)
        assertEquals("刘慈欣", bookEntry.author)
        assertEquals("http://198.51.100.10:8083/covers/santi.jpg", bookEntry.coverUrl)
        assertEquals(2, bookEntry.acquisitions.size)
        assertEquals("txt", bookEntry.acquisitions[0].format)

        // Verify Basic Auth header sent
        assertTrue(seenAuthHeaders.all { it == "Basic cmVhZGVyOnNlY3JldA==" })

        // Verify OpenSearch query expansion
        val searchRes = service.searchFeed(catalog, feed.searchTemplateUrl!!, "三体")
        assertTrue(searchRes is OpdsFeedLoadResult.Success)

        // Verify download + partialHash dedup
        val tempDir = Files.createTempDirectory("omni_opds_test_").toFile()
        try {
            val shelf = mutableListOf<Book>()
            val firstDl = service.downloadAndImportBook(
                catalog = catalog,
                entry = bookEntry,
                link = bookEntry.acquisitions[0],
                booksDir = tempDir,
                existingBooksProvider = { shelf.toList() },
                upsertBook = { b, _ -> shelf.add(b) },
            )
            assertTrue(firstDl is OpdsDownloadImportResult.Imported)
            val firstImp = firstDl as OpdsDownloadImportResult.Imported
            assertFalse(firstImp.alreadyOnBookshelf)
            assertEquals(BookFormat.TXT, firstImp.book.format)
            assertEquals(1, shelf.size)

            val secondDl = service.downloadAndImportBook(
                catalog = catalog,
                entry = bookEntry,
                link = bookEntry.acquisitions[0],
                booksDir = tempDir,
                existingBooksProvider = { shelf.toList() },
                upsertBook = { b, _ -> shelf.add(b) },
            )
            assertTrue(secondDl is OpdsDownloadImportResult.Imported)
            assertTrue((secondDl as OpdsDownloadImportResult.Imported).alreadyOnBookshelf)
            assertEquals(1, shelf.size)
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun opdsParserSurvivesMalformedXmlWithoutCrash() {
        val feed = OpdsAtomParser.parseFeed("<feed><title>Broken<entry><title>Unclosed", "http://127.0.0.1/opds")
        assertEquals("OPDS 书库", feed.title)
        assertTrue(feed.entries.isEmpty())
    }

    @Test
    fun multipartCodecPreservesUtf8ChineseNameAndBinaryBytesAndBlocksTraversal() {
        val boundary = "----OmniBoundary12345"
        val binaryPayload = byteArrayOf(
            0x50, 0x4B, 0x03, 0x04, 0x00, 0xFF.toByte(), 0x80.toByte(), 0x0D, 0x0A, 0x7F, 0x11, 0x22,
        )
        val body = buildMultipartBody(boundary, "三体全集.epub", binaryPayload)
        val parsed = LanTransferHttpCodec.parseMultipartFileUpload(body, boundary)
        assertTrue(parsed is MultipartParseOutcome.Success)
        val file = (parsed as MultipartParseOutcome.Success).file
        assertEquals("三体全集.epub", file.safeFileName)
        assertEquals(BookFormat.EPUB, file.format)
        assertArrayEquals(binaryPayload, file.bytes)

        // RFC 5987 filename*=UTF-8''
        val rfcBody = buildMultipartBodyRfc5987(boundary, "%E9%BE%99%E6%97%8F.pdf", "%PDF-1.4\n".toByteArray())
        val rfcParsed = LanTransferHttpCodec.parseMultipartFileUpload(rfcBody, boundary)
        assertTrue(rfcParsed is MultipartParseOutcome.Success)
        assertEquals("龙族.pdf", (rfcParsed as MultipartParseOutcome.Success).file.safeFileName)

        // Path traversal rejected
        val evilBody = buildMultipartBody(boundary, "../../etc/passwd.epub", binaryPayload)
        val evilParsed = LanTransferHttpCodec.parseMultipartFileUpload(evilBody, boundary)
        assertTrue(evilParsed is MultipartParseOutcome.Rejected)
        assertEquals(400, (evilParsed as MultipartParseOutcome.Rejected).statusCode)

        // Unsupported extension rejected
        val exeBody = buildMultipartBody(boundary, "trojan.exe", binaryPayload)
        val exeParsed = LanTransferHttpCodec.parseMultipartFileUpload(exeBody, boundary)
        assertTrue(exeParsed is MultipartParseOutcome.Rejected)
    }

    @Test
    fun loopbackLanTransferServerHandlesGetMultipartUploadDedupAndTraversal() {
        val tempDir = Files.createTempDirectory("omni_lan_srv_").toFile()
        val shelf = mutableListOf<Book>()
        val server = LanTransferServer(
            booksDir = tempDir,
            existingBooksProvider = { shelf.toList() },
            onBookImported = { b, _ -> shelf.add(b) },
        )
        try {
            val state = server.start(explicitPort = 0, bindAddress = InetAddress.getByName("127.0.0.1"))
            assertTrue(state.running)
            assertTrue(state.port > 0)
            val baseUrl = "http://127.0.0.1:${state.port}"

            // 1. GET /
            val homeConn = (URL("$baseUrl/").openConnection() as HttpURLConnection).apply { requestMethod = "GET" }
            assertEquals(200, homeConn.responseCode)
            val html = homeConn.inputStream.readBytes().toString(Charsets.UTF_8)
            assertTrue(html.contains("OmniReader Wi-Fi 传书"))
            homeConn.disconnect()

            // 2. POST /api/upload multipart with Chinese filename
            val boundary = "OmniLoopbackBoundary"
            val txtBytes = "第一章 启程\n你好，局域网传书测试。\n".toByteArray(Charsets.UTF_8)
            val mpBody = buildMultipartBody(boundary, "局域网测试书.txt", txtBytes)
            val uploadConn = (URL("$baseUrl/api/upload").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
                setRequestProperty("Content-Length", mpBody.size.toString())
            }
            uploadConn.outputStream.use { it.write(mpBody) }
            assertEquals(201, uploadConn.responseCode)
            val uploadJson = uploadConn.inputStream.readBytes().toString(Charsets.UTF_8)
            assertTrue(uploadJson.contains("\"ok\":true"))
            assertEquals(1, shelf.size)
            uploadConn.disconnect()

            // 3. Re-upload identical file -> dedup status DUPLICATE (200)
            val dupConn = (URL("$baseUrl/api/upload?filename=%E5%B1%80%E5%9F%9F%E7%BD%91%E6%B5%8B%E8%AF%95%E4%B9%A6.txt").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", "application/octet-stream")
                setRequestProperty("Content-Length", txtBytes.size.toString())
            }
            dupConn.outputStream.use { it.write(txtBytes) }
            assertEquals(200, dupConn.responseCode)
            assertEquals(1, shelf.size)
            assertEquals(LanTransferStatus.DUPLICATE, server.getRecords().first().status)
            dupConn.disconnect()

            // 4. Reject traversal attempt -> 400
            val badConn = (URL("$baseUrl/api/upload").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("X-File-Name", "../../evil.epub")
                setRequestProperty("Content-Length", txtBytes.size.toString())
            }
            badConn.outputStream.use { it.write(txtBytes) }
            assertEquals(400, badConn.responseCode)
            badConn.disconnect()

            // 5. GET /api/status lists uploaded records
            val statusConn = (URL("$baseUrl/api/status").openConnection() as HttpURLConnection).apply { requestMethod = "GET" }
            assertEquals(200, statusConn.responseCode)
            val statusJson = statusConn.inputStream.readBytes().toString(Charsets.UTF_8)
            assertTrue(statusJson.contains("\"running\":true"))
            assertTrue(statusJson.contains("局域网测试书.txt"))
            statusConn.disconnect()
        } finally {
            val stopped = server.stop()
            assertFalse(stopped.running)
            tempDir.deleteRecursively()
        }
    }

    private fun buildMultipartBody(boundary: String, fileName: String, content: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        out.write("--$boundary\r\n".toByteArray(Charsets.UTF_8))
        out.write("Content-Disposition: form-data; name=\"file\"; filename=\"$fileName\"\r\n".toByteArray(Charsets.UTF_8))
        out.write("Content-Type: application/octet-stream\r\n\r\n".toByteArray(Charsets.UTF_8))
        out.write(content)
        out.write("\r\n--$boundary--\r\n".toByteArray(Charsets.UTF_8))
        return out.toByteArray()
    }

    private fun buildMultipartBodyRfc5987(boundary: String, encodedName: String, content: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        out.write("--$boundary\r\n".toByteArray(Charsets.UTF_8))
        out.write("Content-Disposition: form-data; name=\"file\"; filename*=UTF-8''$encodedName\r\n".toByteArray(Charsets.UTF_8))
        out.write("Content-Type: application/pdf\r\n\r\n".toByteArray(Charsets.UTF_8))
        out.write(content)
        out.write("\r\n--$boundary--\r\n".toByteArray(Charsets.UTF_8))
        return out.toByteArray()
    }

    @Test
    fun auditHardening_opdsSearchTemplate_truncatedMultipart_andCachePathTraversal() {
        // 1. Optional first query param stripped must preserve leading '?' for remaining params
        val expanded = com.omnireader.core.model.OpdsAndLanAlgorithms.expandOpdsSearchTemplate(
            "https://calibre.test/opds?lang={language?}&q={searchTerms}",
            "三体",
        )
        assertTrue("Expected query delimiter '?' preserved, got $expanded", expanded.contains("?q="))
        assertFalse("Must not leave malformed '&q=' without '?'", expanded.contains("/opds&q="))

        // 2. Truncated multipart upload missing closing boundary must be rejected (HTTP 400)
        val boundary = "TruncatedBoundary"
        val truncated = ("--$boundary\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.txt\"\r\n\r\npartial data")
            .toByteArray(Charsets.UTF_8)
        val parsed = LanTransferHttpCodec.parseMultipartFileUpload(truncated, boundary)
        assertTrue("Truncated upload without closing boundary must be rejected", parsed is MultipartParseOutcome.Rejected)

        // 3. Cache clear protection must reject '..' traversal into books/
        assertTrue(
            com.omnireader.core.model.ReaderUxHelpers.isProtectedFromCacheClear("cache/../books/secret.epub"),
        )
        assertFalse(
            com.omnireader.core.model.ReaderUxHelpers.isProtectedFromCacheClear("online_cache/ch_1.txt"),
        )
    }
}
