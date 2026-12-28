package com.omnireader.feature.ui

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.BookOriginType
import com.omnireader.core.model.FeatureModuleConfig
import com.omnireader.core.model.GlobalBackAction
import com.omnireader.core.model.GlobalBackCoordinator
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.atomic.AtomicInteger

class M1FeatureModulesAndLazyLoadTest {

    @Test
    fun lazyModuleInitGateInitializesOnceOnDemandAndResetsCleanly() {
        val createCount = AtomicInteger(0)
        val releasedCount = AtomicInteger(0)
        val gate = LazyModuleInitGate {
            val id = createCount.incrementAndGet()
            "tts-engine-instance-$id"
        }

        // Not initialized before trigger
        assertFalse(gate.isInitialized)
        assertNull(gate.peek())
        assertEquals(0, createCount.get())

        // First trigger creates instance
        val first = gate.ensureInitialized()
        assertTrue(gate.isInitialized)
        assertEquals("tts-engine-instance-1", first)
        assertEquals(1, createCount.get())

        // Repeated calls return exact same instance without re-initializing
        val second = gate.ensureInitialized()
        assertSame(first, second)
        assertEquals(1, createCount.get())

        // Clean release resets gate
        gate.resetForRelease { releasedCount.incrementAndGet() }
        assertFalse(gate.isInitialized)
        assertNull(gate.peek())
        assertEquals(1, releasedCount.get())
    }

    @Test
    fun visibleDestinationsContainBookshelfStatsAndSettingsWithoutBackLoop() {
        val config = FeatureModuleConfig()
        val visible = resolveVisibleTopLevelDestinations(config)
        assertEquals(listOf(TopLevelDestination.BOOKSHELF, TopLevelDestination.STATS, TopLevelDestination.SETTINGS), visible)
        assertFalse(visible.contains(TopLevelDestination.EXPLORE))

        // Active EXPLORE tab immediately reconciles back to BOOKSHELF
        val reconciled = reconcileActiveDestination(TopLevelDestination.EXPLORE, config)
        assertEquals(TopLevelDestination.BOOKSHELF, reconciled)

        // GlobalBackCoordinator from SETTINGS switches to BOOKSHELF (never to hidden EXPLORE)
        val backCoordinator = GlobalBackCoordinator()
        val fromSettings = backCoordinator.handleBackPress(
            hasActiveDialog = false,
            hasReaderOverlay = false,
            isReaderOpen = false,
            isFocusMode = false,
            activeTab = TopLevelDestination.SETTINGS.name,
            nowMs = 1000L,
        )
        assertEquals(GlobalBackAction.SWITCH_TO_BOOKSHELF, fromSettings.action)

        // From BOOKSHELF, back prompts exit rather than navigating to hidden EXPLORE
        val fromBookshelf = backCoordinator.handleBackPress(
            hasActiveDialog = false,
            hasReaderOverlay = false,
            isReaderOpen = false,
            isFocusMode = false,
            activeTab = TopLevelDestination.BOOKSHELF.name,
            nowMs = 2000L,
        )
        assertEquals(GlobalBackAction.PROMPT_EXIT, fromBookshelf.action)
    }

    @Test
    fun clickingWebBookTriggersBlockedInterceptNotLocalBooks() {
        val webBook = Book(
            bookId = "web:sample",
            format = BookFormat.WEB,
            title = "非本地书籍",
            author = "作者",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 10,
            addedAt = 1000L,
            lastReadAt = 2000L,
            progressRatio = 0.2,
        )
        val localTxtBook = Book(
            bookId = "local:sample",
            format = BookFormat.TXT,
            title = "本地小说",
            author = "作者",
            sourceType = BookOriginType.LOCAL,
            totalChapters = 10,
            addedAt = 1000L,
            lastReadAt = 2000L,
            progressRatio = 0.2,
        )
        val config = FeatureModuleConfig()

        assertTrue(shouldBlockWebBookOpen(webBook, config))
        assertFalse(shouldBlockWebBookOpen(localTxtBook, config))
    }
}
