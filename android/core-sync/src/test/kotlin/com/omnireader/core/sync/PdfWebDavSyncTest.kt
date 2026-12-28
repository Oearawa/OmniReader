package com.omnireader.core.sync

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.engine.reader.pdf.NoOpPdfPlatformAdapter
import com.omnireader.engine.reader.pdf.PdfReaderEngine
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PdfWebDavSyncTest {

    private class FakeTransport : WebDavTransport {
        val files = mutableMapOf<String, ByteArray>()
        override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse {
            val url = request.url.trimEnd('/')
            return when (request.method.uppercase()) {
                "MKCOL" -> WebDavHttpResponse(201)
                "PUT" -> {
                    files[url] = request.body ?: ByteArray(0)
                    WebDavHttpResponse(201)
                }
                "GET" -> files[url]?.let { WebDavHttpResponse(200, it) } ?: WebDavHttpResponse(404)
                else -> WebDavHttpResponse(200)
            }
        }
    }

    @Test
    fun pdfWebDavConflict_promptsJumpAndRestoresExactPageAndScrollY() = runBlocking {
        val transport = FakeTransport()
        val config = WebDavConfig(
            baseUrl = "https://dav.example.test/dav",
            username = "alice",
            password = "secret",
            deviceId = "android-pixel-9",
            deviceName = "Pixel 9 Pro",
        )
        val client = StandardWebDavClient(config, transport)
        val coordinator = SyncCoordinator(client)

        val bookId = "local:01a233d0f6028ba150ee8864f91ea2591319f2aadc23229c892fd71f86f15950"
        val remoteRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = "深入理解计算机系统",
            bookAuthor = "Randal E. Bryant",
            format = BookFormat.PDF,
            deviceId = "harmony-matepad-pro",
            deviceName = "MatePad Pro 13.2",
            platform = SyncPlatform.HARMONYOS,
            updatedAt = 1730000900000L,
            locator = Locator(
                format = BookFormat.PDF,
                progressRatio = 0.54,
                pageIndex = 108,
                scrollYRatio = 0.42,
            ),
        )
        client.ensureDirectories()
        client.put(
            WebDavLayout.buildProgressRelativePath(bookId),
            OmniJson.instance.encodeToString(remoteRecord).toByteArray(Charsets.UTF_8),
        )

        val pdfBook = Book(
            bookId = bookId,
            format = BookFormat.PDF,
            title = "深入理解计算机系统",
            author = "Randal E. Bryant",
            sourceType = BookOriginType.LOCAL,
            fileSize = 131072L,
            partialHash = bookId.removePrefix("local:"),
            totalChapters = 200,
            addedAt = 1730000000000L,
            lastReadAt = 1730000100000L,
            progressRatio = 0.05,
        )
        val engine = PdfReaderEngine(NoOpPdfPlatformAdapter(defaultPages = 200))
        engine.open(pdfBook, Locator(format = BookFormat.PDF, progressRatio = 0.05, pageIndex = 10, scrollYRatio = 0.1))

        val localRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = pdfBook.title,
            bookAuthor = pdfBook.author,
            format = BookFormat.PDF,
            deviceId = config.deviceId,
            deviceName = config.deviceName,
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730000200000L,
            locator = engine.currentLocator.value!!,
        )

        val outcome = coordinator.syncBook(localRecord, bookId)
        assertTrue("Expected PromptRemoteJump, got $outcome", outcome is SyncOutcome.PromptRemoteJump)
        val prompt = outcome as SyncOutcome.PromptRemoteJump
        assertEquals("MatePad Pro 13.2", prompt.deviceName)
        assertEquals(108, prompt.locator.pageIndex)

        // Local engine must NOT be overwritten before accepting jump
        assertEquals(10, engine.state.value.currentPageIndex)

        // Accept jump -> exact pageIndex & scrollYRatio applied
        engine.goTo(prompt.locator)
        assertEquals(108, engine.state.value.currentPageIndex)
        assertEquals(0.42, engine.state.value.scrollYRatio, 1e-6)
    }
}
