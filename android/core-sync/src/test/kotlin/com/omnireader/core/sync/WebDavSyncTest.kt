package com.omnireader.core.sync

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.engine.reader.txt.TextMeasurer
import com.omnireader.engine.reader.txt.TxtReaderEngine
import com.omnireader.engine.reader.txt.TypographyConfig
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WebDavSyncTest {

    private class FakeWebDavTransport : WebDavTransport {
        val collections = mutableSetOf<String>()
        val files = mutableMapOf<String, ByteArray>()
        val recordedRequests = mutableListOf<WebDavHttpRequest>()

        override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse {
            recordedRequests.add(request)
            val normalizedUrl = request.url.trimEnd('/')
            return when (request.method.uppercase()) {
                "MKCOL" -> {
                    if (collections.contains(normalizedUrl)) {
                        WebDavHttpResponse(statusCode = 405)
                    } else {
                        collections.add(normalizedUrl)
                        WebDavHttpResponse(statusCode = 201)
                    }
                }
                "PUT" -> {
                    files[normalizedUrl] = request.body ?: ByteArray(0)
                    WebDavHttpResponse(statusCode = 201)
                }
                "GET" -> {
                    val data = files[normalizedUrl]
                    if (data == null) {
                        WebDavHttpResponse(statusCode = 404)
                    } else {
                        WebDavHttpResponse(statusCode = 200, body = data)
                    }
                }
                "PROPFIND" -> {
                    val xml = buildString {
                        append("""<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:" xmlns:lp1="DAV:">""")
                        append("<D:response><d:href>/dav/</d:href></D:response>")
                        for (path in files.keys) {
                            append("<D:response><lp1:href>$path</lp1:href></D:response>")
                        }
                        append("</D:multistatus>")
                    }
                    WebDavHttpResponse(statusCode = 207, body = xml.toByteArray(Charsets.UTF_8))
                }
                else -> WebDavHttpResponse(statusCode = 400)
            }
        }
    }

    private class MockMeasurer : TextMeasurer {
        override val lineHeightPx: Float = 24f
        override fun measureCharWidth(ch: Char): Float = if (ch.code <= 0x7F) 10f else 20f
    }

    private fun sampleConfig(): WebDavConfig = WebDavConfig(
        baseUrl = "https://dav.example.test/remote.php/dav/files/alice/",
        username = "alice",
        password = "app-password-123",
        deviceId = "android-pixel-9",
        deviceName = "Pixel 9 Pro",
    )

    @Test
    fun webDavClient_handlesStepByStepMkcolPropfindGetPutAndBasicAuth() = runBlocking {
        val transport = FakeWebDavTransport()
        val client = StandardWebDavClient(sampleConfig(), transport)

        assertTrue(client.testConnection())
        assertEquals(
            "Basic YWxpY2U6YXBwLXBhc3N3b3JkLTEyMw==",
            transport.recordedRequests.first().headers["Authorization"],
        )

        // First ensureDirectories creates all 3 levels (201)
        assertTrue(client.ensureDirectories())
        val mkcolUrls = transport.recordedRequests.filter { it.method == "MKCOL" }.map { it.url }
        assertEquals(
            listOf(
                "https://dav.example.test/remote.php/dav/files/alice/omni-reader",
                "https://dav.example.test/remote.php/dav/files/alice/omni-reader/v1",
                "https://dav.example.test/remote.php/dav/files/alice/omni-reader/v1/progress",
            ),
            mkcolUrls,
        )

        // Second ensureDirectories gets 405 (already exists) and still succeeds
        assertTrue(client.ensureDirectories())

        val bookId = "local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845"
        val relPath = WebDavLayout.buildProgressRelativePath(bookId)
        assertEquals(
            "omni-reader/v1/progress/local_1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845.json",
            relPath,
        )

        // 404 returns null
        assertNull(client.get(relPath))

        // PUT + GET + PROPFIND multi-namespace XML
        assertTrue(client.put(relPath, """{"ok":true}""".toByteArray(Charsets.UTF_8)))
        assertEquals("""{"ok":true}""", client.get(relPath)?.toString(Charsets.UTF_8))

        val hrefs = client.propfind(WebDavLayout.PROGRESS_PATH_PREFIX, depth = 1)
        assertTrue(hrefs.any { it.endsWith(".json") })
    }

    @Test
    fun syncCoordinator_firstSync404PushesLocalRecord() = runBlocking {
        val transport = FakeWebDavTransport()
        val client = StandardWebDavClient(sampleConfig(), transport)
        val coordinator = SyncCoordinator(client)

        val local = SyncRecord(
            schemaVersion = 1,
            bookId = "local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845",
            bookTitle = "斗破苍穹",
            bookAuthor = "天蚕土豆",
            format = BookFormat.TXT,
            deviceId = "android-pixel-9",
            deviceName = "Pixel 9 Pro",
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730000100000L,
            locator = Locator(
                format = BookFormat.TXT,
                progressRatio = 0.12,
                chapterIndex = 0,
                chapterTitle = "第一章 陨落的天才",
                charOffset = 42,
                anchorText = "萧炎微微点头",
            ),
        )

        val outcome = coordinator.syncBook(local)
        assertTrue("Expected PushedLocal, got $outcome", outcome is SyncOutcome.PushedLocal)

        val remotePath = WebDavLayout.buildProgressRelativePath(local.bookId)
        val uploaded = client.get(remotePath)
        assertNotNull(uploaded)
        val decoded = OmniJson.instance.decodeFromString<SyncRecord>(uploaded!!.toString(Charsets.UTF_8))
        assertEquals(local, decoded)
    }

    @Test
    fun syncCoordinator_remoteNewerOtherDevicePromptsWithoutOverwriting_andTxtAnchorJumpWorks() = runBlocking {
        val transport = FakeWebDavTransport()
        val client = StandardWebDavClient(sampleConfig(), transport)
        val coordinator = SyncCoordinator(client)

        val bookId = "local:1a71862315f0e885abe8f9513836585c3dc00d697d812e2f7a7cec3e36554845"
        val rawText = buildString {
            append("第一章 陨落的天才\n")
            append("【本地修订版多出一段前缀】清晨的微风拂过青石板路，远处的钟声缓缓回荡在山谷之间。\n")
            append("萧炎微微点头，目光扫过桌面上的黑色古戒，心中思绪万千。\n")
        }

        // Seed remote record uploaded from HarmonyOS tablet with slightly shifted charOffset (off by 12 chars)
        val remoteAnchor = "萧炎微微点头，目光扫过桌面"
        val remoteRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = "斗破苍穹",
            bookAuthor = "天蚕土豆",
            format = BookFormat.TXT,
            deviceId = "harmony-matepad-pro",
            deviceName = "MatePad Pro 13.2",
            platform = SyncPlatform.HARMONYOS,
            updatedAt = 1730000900000L,
            locator = Locator(
                format = BookFormat.TXT,
                progressRatio = 0.65,
                chapterIndex = 0,
                chapterTitle = "第一章 陨落的天才",
                charOffset = 42, // intentionally shifted relative to local revised text
                anchorText = remoteAnchor,
            ),
        )
        val remotePath = WebDavLayout.buildProgressRelativePath(bookId)
        client.ensureDirectories()
        client.put(remotePath, OmniJson.instance.encodeToString(remoteRecord).toByteArray(Charsets.UTF_8))

        // Local Android engine starts at offset 0
        val book = Book(
            bookId = bookId,
            format = BookFormat.TXT,
            title = "斗破苍穹",
            author = "天蚕土豆",
            sourceType = BookOriginType.LOCAL,
            fileSize = 200L,
            partialHash = bookId.removePrefix("local:"),
            totalChapters = 1,
            addedAt = 1730000000000L,
            lastReadAt = 1730000100000L,
            progressRatio = 0.0,
        )
        val engine = TxtReaderEngine()
        engine.openWithRawText(book, rawText)
        engine.updateLayout(
            viewportWidthPx = 220f,
            viewportHeightPx = 120f,
            measurer = MockMeasurer(),
            typography = TypographyConfig(paddingHorizontalPx = 10f, paddingVerticalPx = 10f),
        )
        val localBefore = engine.currentLocator.value!!
        assertEquals(0, localBefore.charOffset)

        val localSyncRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = book.title,
            bookAuthor = book.author,
            format = BookFormat.TXT,
            deviceId = "android-pixel-9",
            deviceName = "Pixel 9 Pro",
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730000200000L,
            locator = localBefore,
        )

        val outcome = coordinator.syncBook(localSyncRecord)
        assertTrue("Expected PromptRemoteJump, got $outcome", outcome is SyncOutcome.PromptRemoteJump)
        val prompt = outcome as SyncOutcome.PromptRemoteJump
        assertEquals("MatePad Pro 13.2", prompt.deviceName)
        assertEquals("第一章 陨落的天才", prompt.chapterTitle)

        // Verify local engine was NOT silently overwritten before user clicks Jump
        assertEquals(0, engine.currentLocator.value!!.charOffset)

        // User accepts Jump -> TxtReaderEngine uses TxtAnchorResolver to recover exact anchor position
        engine.goTo(prompt.locator)
        val activePage = engine.state.value.activePages.first()
        val exactAnchorIdx = rawText.indexOf(remoteAnchor)
        assertTrue(exactAnchorIdx > 42)
        assertTrue(
            "Expected anchor offset $exactAnchorIdx to fall inside [${activePage.startCharOffset}, ${activePage.endCharOffset})",
            exactAnchorIdx in activePage.startCharOffset until activePage.endCharOffset,
        )

        // Verify credential store round-trip
        val store = InMemoryCredentialStore()
        assertNull(store.load())
        store.save(sampleConfig())
        assertEquals("alice", store.load()?.username)
        store.clear()
        assertNull(store.load())
    }

    @Test
    fun debouncedSyncUploader_flushNowFollowedByCloseStillCompletesUpload() = runBlocking {
        val transport = FakeWebDavTransport()
        val client = StandardWebDavClient(sampleConfig(), transport)
        val coordinator = SyncCoordinator(client)
        val uploader = DebouncedSyncUploader(coordinator, debounceMs = 10_000L)

        val record = SyncRecord(
            schemaVersion = 1,
            bookId = "local:flush_test_001",
            bookTitle = "龙族",
            bookAuthor = "江南",
            format = BookFormat.EPUB,
            deviceId = "android-test",
            deviceName = "Android Test",
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730001234000L,
            locator = Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.04,
                chapterIndex = 6,
                chapterTitle = "序章 白帝城",
                epubCfi = "epubcfi(/6/14!/4/2,/80/1:0,/84/1:12)",
            ),
        )

        uploader.scheduleUpload(record)
        uploader.flushNow(record)
        uploader.close()

        val remotePath = WebDavLayout.buildProgressRelativePath(record.bookId)
        val deadline = System.currentTimeMillis() + 2000L
        var uploaded = client.get(remotePath)
        while (uploaded == null && System.currentTimeMillis() < deadline) {
            kotlinx.coroutines.delay(25L)
            uploaded = client.get(remotePath)
        }
        assertNotNull("flushNow followed immediately by close() must still deliver PUT", uploaded)
        val decoded = OmniJson.instance.decodeFromString<SyncRecord>(uploaded!!.toString(Charsets.UTF_8))
        assertEquals(record.locator.epubCfi, decoded.locator.epubCfi)
    }

    @Test
    fun syncCoordinator_nullLocalForUnreadBookAppliesRemoteWithoutOverwriting() = runBlocking {
        val transport = FakeWebDavTransport()
        val client = StandardWebDavClient(sampleConfig(), transport)
        val coordinator = SyncCoordinator(client)
        val bookId = "local:4a90b6cd4906da462bc724b6bc5a39d9c862403c6c0aff1930dc90f46fe3e44f"
        val remoteCfi = "epubcfi(/6/14!/4/2,/80/1:0,/84/1:12)"
        val remoteRecord = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = "龙族",
            bookAuthor = "江南",
            format = BookFormat.EPUB,
            deviceId = "android-phone",
            deviceName = "Android Phone",
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730000500000L,
            locator = Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.04,
                chapterIndex = 6,
                chapterTitle = "序章 白帝城",
                epubCfi = remoteCfi,
            ),
        )
        client.ensureDirectories()
        client.put(WebDavLayout.buildProgressRelativePath(bookId), OmniJson.instance.encodeToString(remoteRecord).toByteArray(Charsets.UTF_8))

        val outcome = coordinator.syncBook(null, bookId)
        assertTrue("Unread local book (null) must apply remote silently", outcome is SyncOutcome.AppliedRemoteSilent)
        assertEquals(remoteCfi, (outcome as SyncOutcome.AppliedRemoteSilent).remoteRecord.locator.epubCfi)
    }

    @Test
    fun syncCoordinator_corruptRemoteJsonReturnsErrorWithoutOverwritingCloud() = runBlocking {
        val transport = FakeWebDavTransport()
        val client = StandardWebDavClient(sampleConfig(), transport)
        val coordinator = SyncCoordinator(client)
        val bookId = "local:corrupt_guard_001"
        val remotePath = WebDavLayout.buildProgressRelativePath(bookId)
        val corruptPayload = "{not valid json".toByteArray(Charsets.UTF_8)
        client.ensureDirectories()
        client.put(remotePath, corruptPayload)

        val local = SyncRecord(
            schemaVersion = 1,
            bookId = bookId,
            bookTitle = "三体",
            bookAuthor = "刘慈欣",
            format = BookFormat.TXT,
            deviceId = "android-test",
            deviceName = "Android Test",
            platform = SyncPlatform.ANDROID,
            updatedAt = 1730009999000L,
            locator = Locator(format = BookFormat.TXT, progressRatio = 0.25, chapterIndex = 1, charOffset = 10),
        )

        val outcome = coordinator.syncBook(local)
        assertTrue("Corrupt remote JSON must return Error, got $outcome", outcome is SyncOutcome.Error)
        val after = requireNotNull(client.get(remotePath)).toString(Charsets.UTF_8)
        assertEquals("Remote file must not be silently overwritten", "{not valid json", after)

        // Unknown future keys must decode cleanly without throwing
        val futureJson = """{"schemaVersion":1,"bookId":"$bookId","bookTitle":"三体","bookAuthor":"刘慈欣","format":"TXT","deviceId":"harmony-1","deviceName":"MatePad","platform":"HARMONYOS","updatedAt":1730010000000,"futureField":42,"locator":{"format":"TXT","progressRatio":0.6,"chapterIndex":2,"charOffset":88,"extraKey":true}}"""
        client.put(remotePath, futureJson.toByteArray(Charsets.UTF_8))
        val futureOutcome = coordinator.syncBook(local)
        assertTrue("Future unknown keys must decode cleanly, got $futureOutcome", futureOutcome is SyncOutcome.PromptRemoteJump)
    }

    @Test
    fun webDavClient_retriesMkcolWithTrailingSlash_andFallsBackToPropfindOn403ExistingDir() = runBlocking {
        val slashRequiredTransport = object : WebDavTransport {
            override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse {
                if (request.method == "MKCOL") {
                    return if (request.url.endsWith("/")) WebDavHttpResponse(201) else WebDavHttpResponse(409)
                }
                return WebDavHttpResponse(207)
            }
        }
        val client1 = StandardWebDavClient(sampleConfig(), slashRequiredTransport)
        assertTrue("MKCOL must retry with trailing slash", client1.ensureDirectories())

        val existingDir403Transport = object : WebDavTransport {
            override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse = when (request.method) {
                "MKCOL" -> WebDavHttpResponse(403)
                "PROPFIND" -> WebDavHttpResponse(207, """<D:multistatus xmlns:D="DAV:"><D:response><D:href>/dav/omni-reader/</D:href></D:response></D:multistatus>""".toByteArray())
                else -> WebDavHttpResponse(200)
            }
        }
        val client2 = StandardWebDavClient(sampleConfig(), existingDir403Transport)
        assertTrue("403 on already-existing collection must verify via PROPFIND Depth:0", client2.mkcol("omni-reader"))
    }

    @Test
    fun webDavClient_diagnosesNasRoot403WithDiscoveredSharedFolders() = runBlocking {
        val nasRootTransport = object : WebDavTransport {
            override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse = when (request.method) {
                "MKCOL" -> WebDavHttpResponse(403)
                "PROPFIND" -> {
                    if (request.headers["Depth"] == "1") {
                        val xml = """<D:multistatus xmlns:D="DAV:"><D:response><D:href>/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response><D:response><D:href>/home/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response><D:response><D:href>/%E4%B9%A6%E7%B1%8D/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response><D:response><D:href>/readme.txt</D:href><D:propstat><D:prop><D:resourcetype/></D:prop></D:propstat></D:response></D:multistatus>"""
                        WebDavHttpResponse(207, xml.toByteArray(Charsets.UTF_8))
                    } else if (request.url.trimEnd('/').endsWith("/omni-reader")) {
                        WebDavHttpResponse(404)
                    } else {
                        WebDavHttpResponse(207)
                    }
                }
                else -> WebDavHttpResponse(404)
            }
        }
        val nasConfig = WebDavConfig(
            baseUrl = "http://198.51.100.10:5005",
            username = "nasuser",
            password = "secret",
            deviceId = "android-test",
            deviceName = "Android Test",
        )
        val client = StandardWebDavClient(nasConfig, nasRootTransport)
        val ok = client.ensureDirectories()
        assertTrue("NAS root MKCOL 403 must return false", !ok)
        val err = client.lastErrorMessage().orEmpty()
        assertTrue("Diagnostic must mention HTTP 403 and decoded folders, got: $err", err.contains("403") && err.contains("/home") && err.contains("/书籍"))

        val probe = client.probeConnection()
        assertTrue("Probe must report connected", probe.connected)
        assertTrue("Probe must report needsSubpath", probe.needsSubpath)
        assertTrue("Probe must report not writable", !probe.writable)
        assertEquals(listOf("home", "书籍"), probe.folders)
    }

    @Test
    fun webDavClient_doesNotTreat301OrNasRoot405AsMkcolSuccess_andChecksSameOrigin() = runBlocking {
        val status405Transport = object : WebDavTransport {
            override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse = when (request.method) {
                "MKCOL" -> WebDavHttpResponse(405)
                "PROPFIND" -> {
                    if (request.headers["Depth"] == "1") {
                        WebDavHttpResponse(207, """<D:multistatus xmlns:D="DAV:"><D:response><D:href>/books/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response></D:multistatus>""".toByteArray(Charsets.UTF_8))
                    } else {
                        WebDavHttpResponse(404)
                    }
                }
                else -> WebDavHttpResponse(404)
            }
        }
        val nasConfig = WebDavConfig("http://198.51.100.10:5005", "u", "p", "d1", "Test")
        val client405 = StandardWebDavClient(nasConfig, status405Transport)
        assertTrue("NAS root MKCOL 405 without existing dir must return false", !client405.mkcol("omni-reader"))
        assertTrue("Diagnostic must mention 405", client405.lastErrorMessage().orEmpty().contains("405"))

        val status301Transport = object : WebDavTransport {
            override suspend fun execute(request: WebDavHttpRequest): WebDavHttpResponse = WebDavHttpResponse(301)
        }
        val client301 = StandardWebDavClient(sampleConfig(), status301Transport)
        assertTrue("MKCOL 301 must return false", !client301.mkcol("omni-reader"))

        assertTrue(HttpUrlConnectionWebDavTransport.isSameOrigin("https://dav.example.com/a", "https://dav.example.com:443/b"))
        assertTrue(!HttpUrlConnectionWebDavTransport.isSameOrigin("https://dav.example.com/a", "http://dav.example.com/b"))
        assertTrue(!HttpUrlConnectionWebDavTransport.isSameOrigin("https://dav.example.com/a", "https://evil.example.com/b"))

        // Error message must propagate into syncReaderSettings too
        val failCoord = SyncCoordinator(client405)
        val settingsRes = failCoord.syncReaderSettings(com.omnireader.core.model.ReaderSettings())
        assertTrue("syncReaderSettings error must include client detail, got: ${settingsRes.error}", settingsRes.error.orEmpty().contains("405"))
    }
}
