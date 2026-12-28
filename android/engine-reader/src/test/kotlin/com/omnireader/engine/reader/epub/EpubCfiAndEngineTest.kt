package com.omnireader.engine.reader.epub

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.HighlightRecord
import com.omnireader.engine.reader.EpubEngine
import com.omnireader.engine.reader.ReaderEngineRouter
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class EpubCfiAndEngineTest {

    private val json = Json { ignoreUnknownKeys = true }

    @Serializable
    private data class CfiCase(
        val id: String,
        val cfi: String,
        val expectValid: Boolean,
        val expectedSpineIndex: Int,
        val expectedSpineStep: Int? = null,
        val expectedIdAssertion: String? = null,
        val expectedCharOffset: Int? = null,
    )

    @Serializable
    private data class OrderingCase(
        val id: String,
        val a: String,
        val b: String,
        val expected: Int,
    )

    @Serializable
    private data class ContainerCase(
        val id: String,
        val containerXml: String,
        val opfPath: String,
        val opfXml: String,
        val tocXml: String,
        val expectedTitle: String,
        val expectedAuthor: String,
        val expectedCoverHref: String? = null,
        val expectedSpineHrefs: List<String>,
        val expectedTocTitles: List<String>,
    )

    @Serializable
    private data class TocResolutionCase(
        val id: String,
        val tocFilePath: String,
        val rawHref: String,
        val spineHrefs: List<String>,
        val expectedPath: String,
        val expectedFragment: String? = null,
        val expectedSpineIndex: Int,
    )

    @Serializable
    private data class ResourceUrlCase(
        val id: String,
        val virtualUrl: String,
        val expectedNormalizedPath: String,
    )

    @Serializable
    private data class EpubVectorFile(
        val cfiCases: List<CfiCase>,
        val orderingCases: List<OrderingCase>,
        val containerCases: List<ContainerCase>,
        val tocResolutionCases: List<TocResolutionCase> = emptyList(),
        val resourceUrlCases: List<ResourceUrlCase> = emptyList(),
    )

    private fun loadVectors(): EpubVectorFile {
        val candidates = listOf(
            File("../../shared/test-vectors/epub_cfi.vectors.json"),
            File("../shared/test-vectors/epub_cfi.vectors.json"),
            File("shared/test-vectors/epub_cfi.vectors.json"),
        )
        val file = candidates.firstOrNull { it.isFile }
            ?: error("Unable to locate shared/test-vectors/epub_cfi.vectors.json")
        return json.decodeFromString(file.readText(Charsets.UTF_8))
    }

    private class FakeEpubWebBridge : EpubWebBridge {
        val loadedUrls = mutableListOf<String>()
        val appliedConfigs = mutableListOf<EpubRenderConfig>()
        val jumpedCfis = mutableListOf<String>()
        val jumpedFragments = mutableListOf<String>()
        var scrolledToLastPageCount: Int = 0
        var restoredHighlights: List<HighlightRecord> = emptyList()
        var canNextInChapter: Boolean = false
        var canPrevInChapter: Boolean = false

        override fun loadChapterUrl(url: String, spineIndex: Int, spineId: String) {
            loadedUrls.add(url)
        }

        override fun applyConfig(config: EpubRenderConfig, spineIndex: Int, spineId: String) {
            appliedConfigs.add(config)
        }

        override fun goToCfi(cfi: String) {
            jumpedCfis.add(cfi)
        }

        override fun goToFragment(fragmentId: String) {
            jumpedFragments.add(fragmentId)
        }

        override fun scrollToLastPage() {
            scrolledToLastPageCount++
        }

        override fun nextPage(): Boolean = canNextInChapter
        override fun prevPage(): Boolean = canPrevInChapter

        override fun restoreHighlights(highlights: List<HighlightRecord>) {
            restoredHighlights = highlights
        }
    }

    @Test
    fun epubCfi_andContainerParser_matchAllSharedTestVectors() {
        val vectors = loadVectors()
        assertTrue(vectors.cfiCases.size >= 8)

        for (c in vectors.cfiCases) {
            val parsed = EpubCfi.parse(c.cfi)
            assertEquals("${c.id}: validity", c.expectValid, parsed.valid)
            assertEquals("${c.id}: spineIndex", c.expectedSpineIndex, EpubCfi.extractSpineIndex(c.cfi))
            if (c.expectValid) {
                assertEquals("${c.id}: spineStep", c.expectedSpineStep, parsed.spineStep)
                assertEquals("${c.id}: idAssertion", c.expectedIdAssertion, parsed.idAssertion)
                assertEquals("${c.id}: charOffset", c.expectedCharOffset, parsed.charOffset)
            }
        }

        for (o in vectors.orderingCases) {
            assertEquals("${o.id}: ordering", o.expected, EpubCfi.compare(o.a, o.b))
        }

        for (cc in vectors.containerCases) {
            val pkg = EpubPackageParser.parsePackage(cc.containerXml, cc.opfXml, cc.tocXml)
            assertEquals("${cc.id}: opfPath", cc.opfPath, pkg.opfPath)
            assertEquals("${cc.id}: title", cc.expectedTitle, pkg.title)
            assertEquals("${cc.id}: author", cc.expectedAuthor, pkg.author)
            assertEquals("${cc.id}: coverHref", cc.expectedCoverHref, pkg.coverHref)
            assertEquals("${cc.id}: spine", cc.expectedSpineHrefs, pkg.spine.map { it.href })
            assertEquals("${cc.id}: toc", cc.expectedTocTitles, pkg.toc.map { it.title })
        }

        assertTrue(vectors.tocResolutionCases.size >= 4)
        for (tc in vectors.tocResolutionCases) {
            val resolved = EpubPackageParser.resolveTocHref(tc.tocFilePath, tc.rawHref)
            assertEquals("${tc.id}: path", tc.expectedPath, resolved.path)
            assertEquals("${tc.id}: fragment", tc.expectedFragment, resolved.fragment)
            assertEquals(
                "${tc.id}: spineIndex",
                tc.expectedSpineIndex,
                EpubPackageParser.matchSpineIndex(tc.spineHrefs, resolved.path),
            )
        }

        assertTrue(vectors.resourceUrlCases.size >= 3)
        for (rc in vectors.resourceUrlCases) {
            assertEquals(
                "${rc.id}: normalizedPath",
                rc.expectedNormalizedPath,
                EpubPackageParser.normalizeResourcePath(rc.virtualUrl),
            )
        }
    }

    @Test
    fun epubReaderEngine_handlesCrossSpinePagingReflowAndHighlights() = runBlocking {
        val router = ReaderEngineRouter()
        assertTrue(router.engineFor(BookFormat.EPUB) is EpubEngine)

        val vectors = loadVectors()
        val epub3 = vectors.containerCases.first()
        val pkg = EpubPackageParser.parsePackage(epub3.containerXml, epub3.opfXml, epub3.tocXml)
        val bridge = FakeEpubWebBridge()
        val engine = EpubReaderEngine(bridge)

        val book = Book(
            bookId = "local:7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198",
            format = BookFormat.EPUB,
            title = pkg.title,
            author = pkg.author,
            sourceType = BookOriginType.LOCAL,
            fileSize = 65536L,
            partialHash = "7b5a2598fcd1ea4851b778348f5d6b49d5e448af5be380c9f1f765edf0064198",
            totalChapters = pkg.spine.size,
            addedAt = 1730000000000L,
            lastReadAt = 1730000200000L,
            progressRatio = 0.0,
        )

        engine.openWithPackage(book, pkg)
        assertEquals(0, engine.state.value.currentSpineIndex)
        assertEquals("https://epub.omnireader.local/OEBPS/text/ch1.xhtml", bridge.loadedUrls.last())

        // Runtime ready + location update
        engine.onRuntimeReady(totalPagesInChapter = 3)
        val midCfi = EpubCfi.build(0, listOf(4, 6), 12, "c1")
        engine.onLocationChanged(midCfi, pageInChapter = 1, totalPagesInChapter = 3, progressInChapter = 0.5, anchorText = "科学边界")
        assertEquals(midCfi, engine.currentLocator.value?.epubCfi)

        // Switch single -> dual column: must preserve exact CFI via goToCfi
        engine.updateRenderConfig(engine.state.value.renderConfig.copy(columnCount = 2))
        assertEquals(2, bridge.appliedConfigs.last().columnCount)
        assertEquals(midCfi, bridge.jumpedCfis.last())

        // Create highlight
        val endCfi = EpubCfi.build(0, listOf(4, 6), 20, "c1")
        engine.onHighlightCreated(midCfi, endCfi, "科学边界")
        assertEquals(1, engine.state.value.highlights.size)
        assertEquals(1, bridge.restoredHighlights.size)

        // Cross-spine forward page turn (bridge returns false at end of chapter)
        bridge.canNextInChapter = false
        assertTrue(engine.nextPage())
        assertEquals(1, engine.state.value.currentSpineIndex)
        assertEquals("https://epub.omnireader.local/OEBPS/text/ch2.xhtml", bridge.loadedUrls.last())

        // Cross-spine backward page turn
        bridge.canPrevInChapter = false
        assertTrue(engine.previousPage())
        assertEquals(0, engine.state.value.currentSpineIndex)
        engine.onRuntimeReady(totalPagesInChapter = 4)
        assertEquals(3, engine.state.value.pageInChapter)
        assertEquals(1, bridge.scrolledToLastPageCount)

        // Cannot go before spine 0
        assertFalse(engine.previousPage())
    }

    @Test
    fun epubReaderEngine_coverImageBoundaryAndTocFragmentStateMachine() {
        val pkg = EpubPackage(
            opfPath = "OEBPS/content.opf",
            title = "图文测试",
            author = "测试",
            coverHref = "OEBPS/Images/cover.jpg",
            manifest = emptyMap(),
            spine = listOf(
                EpubSpineItem(0, "cover", "OEBPS/Text/cover.xhtml", "application/xhtml+xml"),
                EpubSpineItem(1, "ch1", "OEBPS/Text/ch01.xhtml", "application/xhtml+xml"),
                EpubSpineItem(2, "ch2", "OEBPS/Text/ch02.xhtml", "application/xhtml+xml"),
            ),
            toc = listOf(
                EpubTocItem("封面", "OEBPS/Text/cover.xhtml", 0, null),
                EpubTocItem("第一章", "OEBPS/Text/ch01.xhtml", 1, "sec1"),
                EpubTocItem("第一章·第二节", "OEBPS/Text/ch01.xhtml", 1, "sec2"),
                EpubTocItem("第二章", "OEBPS/Text/ch02.xhtml", 2, "start"),
            ),
        )
        val bridge = FakeEpubWebBridge()
        val engine = EpubReaderEngine(bridge)
        val book = Book(
            bookId = "local:cover-test",
            format = BookFormat.EPUB,
            title = pkg.title,
            author = pkg.author,
            sourceType = BookOriginType.LOCAL,
            totalChapters = pkg.spine.size,
            addedAt = 1L,
            lastReadAt = 1L,
            progressRatio = 0.0,
        )

        // Single-page cover image (totalPages = 1): onBoundaryReached("next") switches to spine 1
        engine.openWithPackage(book, pkg)
        engine.onRuntimeReady(totalPagesInChapter = 1)
        assertTrue(engine.onBoundaryReached("next"))
        assertEquals(1, engine.state.value.currentSpineIndex)
        assertEquals("https://epub.omnireader.local/OEBPS/Text/ch01.xhtml", bridge.loadedUrls.last())

        // Previous boundary from spine 1 jumps back to cover spine 0
        assertTrue(engine.onBoundaryReached("prev"))
        assertEquals(0, engine.state.value.currentSpineIndex)
        assertFalse(engine.onBoundaryReached("prev"))

        // TOC jump across spine with fragment: loads clean URL (no #fragment), applies config + goToFragment on ready
        val loadCountBeforeCross = bridge.loadedUrls.size
        engine.goToTocItem(pkg.toc[1])
        assertEquals(loadCountBeforeCross + 1, bridge.loadedUrls.size)
        assertEquals("https://epub.omnireader.local/OEBPS/Text/ch01.xhtml", bridge.loadedUrls.last())
        assertFalse(bridge.loadedUrls.last().contains("#"))
        val configCountBeforeReady = bridge.appliedConfigs.size
        engine.onRuntimeReady(totalPagesInChapter = 5)
        assertEquals(configCountBeforeReady + 1, bridge.appliedConfigs.size)
        assertEquals("sec1", bridge.jumpedFragments.last())

        // Same-spine TOC jump with fragment: calls goToFragment directly without reloading URL
        val loadCountBeforeSame = bridge.loadedUrls.size
        engine.goToTocItem(pkg.toc[2])
        assertEquals(loadCountBeforeSame, bridge.loadedUrls.size)
        assertEquals("sec2", bridge.jumpedFragments.last())
    }

    @Test
    fun foliateSinglePageHost_handlesOpenTocRelocateAndSyncWithoutReloadingWebView() = runBlocking {
        class FakeFoliateSinglePageBridge : EpubWebBridge {
            override val supportsSinglePageHost: Boolean = true
            val loadedUrls = mutableListOf<String>()
            val openedLocations = mutableListOf<String?>()
            val goToTargets = mutableListOf<String>()
            val appliedConfigs = mutableListOf<EpubRenderConfig>()
            var nextCalls = 0
            var prevCalls = 0

            override fun loadChapterUrl(url: String, spineIndex: Int, spineId: String) {
                loadedUrls.add(url)
            }

            override fun openBookInHost(
                bookBaseUrl: String,
                lastLocation: String?,
                config: EpubRenderConfig,
                highlights: List<HighlightRecord>,
            ) {
                openedLocations.add(lastLocation)
            }

            override fun applyConfig(config: EpubRenderConfig, spineIndex: Int, spineId: String) {
                appliedConfigs.add(config)
            }

            override fun goToTarget(target: String) {
                goToTargets.add(target)
            }

            override fun goToCfi(cfi: String) = goToTarget(cfi)
            override fun nextPage(): Boolean {
                nextCalls++
                return true
            }
            override fun prevPage(): Boolean {
                prevCalls++
                return true
            }
            override fun restoreHighlights(highlights: List<HighlightRecord>) = Unit
        }

        val bridge = FakeFoliateSinglePageBridge()
        val engine = EpubReaderEngine(bridge)
        val savedCfi = "epubcfi(/6/10[ch2]!/4/2/8/1:14)"
        val book = Book(
            bookId = "local:foliate-test",
            format = BookFormat.EPUB,
            title = "三体",
            author = "刘慈欣",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 10,
            addedAt = 1L,
            lastReadAt = 2L,
            progressRatio = 0.25,
            currentLocator = com.omnireader.core.model.Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.25,
                chapterIndex = 4,
                chapterTitle = "红岸基地",
                epubCfi = savedCfi,
            ),
        )

        engine.openWithPackage(book, epubPackage = null, initialLocator = book.currentLocator)
        // Host not ready yet -> queued until onHostReady()
        assertEquals(0, bridge.openedLocations.size)
        engine.onHostReady()
        assertEquals(1, bridge.openedLocations.size)
        assertEquals(savedCfi, bridge.openedLocations.first())
        assertEquals("Single-page host must never reload chapter URLs", 0, bridge.loadedUrls.size)

        // TOC loaded from foliate-js & jump directly via goToTarget (zero reload)
        val foliateToc = listOf(
            EpubTocItem("序章", "Text/intro.xhtml", 0, null),
            EpubTocItem("第二章 科学边界", "Text/ch02.xhtml", 2, "sec-boundary"),
        )
        engine.onFoliateTocLoaded(foliateToc)
        assertEquals(2, engine.state.value.tocItems.size)
        engine.goToTocItem(foliateToc[1])
        assertEquals("Text/ch02.xhtml#sec-boundary", bridge.goToTargets.last())
        assertEquals(0, bridge.loadedUrls.size)

        // Relocate callback updates Locator & bookFraction accurately
        val newCfi = "epubcfi(/6/6[ch02]!/4/12/1:0)"
        engine.onFoliateRelocate(
            epubCfi = newCfi,
            spineIndex = 2,
            chapterTitle = "第二章 科学边界",
            pageInChapter = 3,
            totalPagesInChapter = 12,
            bookFraction = 0.37,
            anchorText = "汪淼看着倒计时",
        )
        assertEquals(newCfi, engine.currentLocator.value?.epubCfi)
        assertEquals(0.37, engine.currentLocator.value?.progressRatio ?: 0.0, 0.001)
        assertEquals("第二章 科学边界", engine.currentLocator.value?.chapterTitle)

        // WebDAV remote jump calls goToTarget directly with zero WebView reload
        val remoteCfi = "epubcfi(/6/14[ch06]!/4/4/1:6)"
        engine.goTo(
            com.omnireader.core.model.Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.62,
                chapterIndex = 6,
                chapterTitle = "第六章",
                epubCfi = remoteCfi,
            ),
        )
        assertEquals(remoteCfi, bridge.goToTargets.last())
        assertEquals(0, bridge.loadedUrls.size)
    }

    @Test
    fun epubRangeCfi_hostReadyPreservation_andReaderSettingsConfigParity() = runBlocking {
        class RecordingFoliateBridge : EpubWebBridge {
            override val supportsSinglePageHost: Boolean = true
            val openedLocations = mutableListOf<String?>()
            val openedConfigs = mutableListOf<EpubRenderConfig>()
            val goToTargets = mutableListOf<String>()

            override fun loadChapterUrl(url: String, spineIndex: Int, spineId: String) = Unit
            override fun openBookInHost(
                bookBaseUrl: String,
                lastLocation: String?,
                config: EpubRenderConfig,
                highlights: List<com.omnireader.core.model.HighlightRecord>,
            ) {
                openedLocations.add(lastLocation)
                openedConfigs.add(config)
            }
            override fun applyConfig(config: EpubRenderConfig, spineIndex: Int, spineId: String) = Unit
            override fun goToTarget(target: String) { goToTargets.add(target) }
            override fun goToCfi(cfi: String) { goToTargets.add(cfi) }
            override fun nextPage(): Boolean = true
            override fun prevPage(): Boolean = true
            override fun restoreHighlights(highlights: List<com.omnireader.core.model.HighlightRecord>) = Unit
        }

        // 1. ReaderSettings -> EpubRenderConfig deterministic parity (rounding, clamping, dualColumnMode priority)
        val settings = com.omnireader.core.model.ReaderSettings(
            theme = "dark",
            fontSizeSp = 21.6, // rounds to 22 identically on Android & HarmonyOS
            lineHeightMultiplier = 2.8, // clamps to 2.4
            dualColumnMode = "auto",
        )
        val cfgDual = EpubRenderConfig.fromReaderSettings(settings, defaultDualColumn = true)
        assertEquals(EpubTheme.DARK, cfgDual.theme)
        assertEquals(22, cfgDual.fontSizePx)
        assertEquals(2.4, cfgDual.lineHeight, 0.0001)
        assertEquals(2, cfgDual.columnCount)

        val cfgSingleOverride = EpubRenderConfig.fromReaderSettings(
            settings.copy(dualColumnMode = "single", fontSizeSp = 8.0),
            defaultDualColumn = true,
            currentFlow = "scrolled",
        )
        assertEquals(1, cfgSingleOverride.columnCount)
        assertEquals(12, cfgSingleOverride.fontSizePx)
        assertEquals("scrolled", cfgSingleOverride.flow)

        // 2. EPUB 3 Range CFI (comma syntax) restores exact spineIndex even when chapterIndex is null,
        //    and isHostShellReady is preserved across open()!
        val bridge = RecordingFoliateBridge()
        val engine = EpubReaderEngine(bridge)
        engine.onHostReady() // host ready BEFORE open()
        engine.updateRenderConfig(cfgDual)

        val rangeCfi = "epubcfi(/6/14[ch07]!/4/2/12/1:0,/4/2/30/1:18)"
        val book = Book(
            bookId = "local:range-cfi-test",
            format = BookFormat.EPUB,
            title = "龙族",
            author = "江南",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 20,
            addedAt = 1L,
            lastReadAt = 2L,
            progressRatio = 0.04,
            currentLocator = com.omnireader.core.model.Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.04,
                chapterIndex = null,
                epubCfi = rangeCfi,
            ),
        )
        engine.open(book, book.currentLocator)

        assertEquals("open() must preserve pre-existing isHostShellReady and dispatch immediately", 1, bridge.openedLocations.size)
        assertEquals(rangeCfi, bridge.openedLocations.first())
        assertEquals(22, bridge.openedConfigs.first().fontSizePx)
        assertEquals(6, engine.state.value.currentSpineIndex)

        // 3. goTo with Range CFI without chapterIndex resolves spineIndex = 8 (/6/18!)
        val jumpRangeCfi = "epubcfi(/6/18!/4/2,/2/1:0,/6/1:10)"
        engine.goTo(
            com.omnireader.core.model.Locator(
                format = BookFormat.EPUB,
                progressRatio = 0.5,
                chapterIndex = null,
                epubCfi = jumpRangeCfi,
            ),
        )
        assertEquals(8, engine.state.value.currentSpineIndex)
        assertEquals(jumpRangeCfi, bridge.goToTargets.last())
    }
}
