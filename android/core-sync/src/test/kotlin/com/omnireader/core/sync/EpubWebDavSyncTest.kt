package com.omnireader.core.sync

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.engine.reader.epub.EpubPackageParser
import com.omnireader.engine.reader.epub.EpubReaderEngine
import com.omnireader.engine.reader.epub.EpubRenderConfig
import com.omnireader.engine.reader.epub.EpubWebBridge
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class EpubWebDavSyncTest {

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

    private class RecordingBridge : EpubWebBridge {
        var lastUrl: String = ""
        var lastCfi: String = ""
        override fun loadChapterUrl(url: String, spineIndex: Int, spineId: String) {
            lastUrl = url
        }
        override fun applyConfig(config: EpubRenderConfig, spineIndex: Int, spineId: String) = Unit
        override fun goToCfi(cfi: String) {
            lastCfi = cfi
        }
        override fun nextPage(): Boolean = false
        override fun prevPage(): Boolean = false
        override fun restoreHighlights(highlights: List<HighlightRecord>) = Unit
    }

    @Test
    fun epubWebDavConflict_promptsJumpAndNavigatesToExactSpineAndCfi() = runBlocking {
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

        val bookId = "local:7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198"
        val remoteCfi = "epubcfi(/6/4[c2]!/4/2/8/1:14)"
        val remoteRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = "三体",
            bookAuthor = "刘慈欣",
            format = BookFormat.EPUB,
            deviceId = "harmony-matepad-pro",
            deviceName = "MatePad Pro 13.2",
            platform = SyncPlatform.HARMONYOS,
            updatedAt = 1730000900000L,
            locator = Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.75,
                chapterIndex = 1,
                chapterTitle = "第二章 台球",
                epubCfi = remoteCfi,
            ),
        )
        client.ensureDirectories()
        client.put(
            WebDavLayout.buildProgressRelativePath(bookId),
            OmniJson.instance.encodeToString(remoteRecord).toByteArray(Charsets.UTF_8),
        )

        val pkg = EpubPackageParser.parsePackage(
            containerXml = """<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>""",
            opfXml = """<package version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>三体</dc:title><dc:creator>刘慈欣</dc:creator></metadata><manifest><item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>""",
        )
        val bridge = RecordingBridge()
        val engine = EpubReaderEngine(bridge)
        val book = Book(
            bookId = bookId,
            format = BookFormat.EPUB,
            title = "三体",
            author = "刘慈欣",
            sourceType = BookOriginType.LOCAL,
            fileSize = 65536L,
            partialHash = bookId.removePrefix("local:"),
            totalChapters = 2,
            addedAt = 1730000000000L,
            lastReadAt = 1730000100000L,
            progressRatio = 0.0,
        )
        engine.openWithPackage(book, pkg)

        val localRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = "三体",
            bookAuthor = "刘慈欣",
            format = BookFormat.EPUB,
            deviceId = config.deviceId,
            deviceName = config.deviceName,
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730000200000L,
            locator = engine.currentLocator.value!!,
        )

        val outcome = coordinator.syncBook(localRecord, bookId)
        assertTrue(outcome is SyncOutcome.PromptRemoteJump)
        val prompt = outcome as SyncOutcome.PromptRemoteJump
        assertEquals("MatePad Pro 13.2", prompt.deviceName)
        assertEquals(0, engine.state.value.currentSpineIndex)

        // User accepts jump -> switches to spine 1 and invokes runtime.goToCfi on ready
        engine.goTo(prompt.locator)
        assertEquals(1, engine.state.value.currentSpineIndex)
        assertEquals("https://epub.omnireader.local/OEBPS/text/ch2.xhtml", bridge.lastUrl)
        engine.onRuntimeReady(totalPagesInChapter = 5)
        assertEquals(remoteCfi, bridge.lastCfi)
    }
}
