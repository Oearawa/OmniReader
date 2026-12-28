package com.omnireader.feature.ui

import androidx.compose.ui.graphics.Color
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.InMemoryPersistenceStore
import com.omnireader.core.model.Locator
import com.omnireader.core.model.OmniJson
import com.omnireader.core.model.PageTurnPhysics
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderTapAction
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.ReplaceRuleEngine
import com.omnireader.core.model.SyncPlatform
import com.omnireader.core.model.SyncRecord
import com.omnireader.core.model.TocDisplayEntry
import com.omnireader.core.model.createPageDelegate
import com.omnireader.core.model.mergeReaderSettings
import com.omnireader.engine.reader.txt.TxtChapterIndexer
import com.omnireader.engine.reader.txt.TxtChapterRules
import com.omnireader.feature.ui.reader.NativePageTurnView
import com.omnireader.feature.ui.reader.PageTurnMode
import com.omnireader.feature.ui.reader.VOLUME_KEY_CLICK_DEBOUNCE_MS
import com.omnireader.feature.ui.reader.VOLUME_KEY_REPEAT_THROTTLE_MS
import com.omnireader.feature.ui.reader.VolumeKeyEventController
import com.omnireader.feature.ui.reader.resolveIsLightStatusBar
import com.omnireader.feature.ui.reader.resolveTopSafeAreaPaddingDp
import com.omnireader.feature.ui.reader.resolveVolumeKeyTurnForward
import com.omnireader.feature.ui.reader.shouldInterceptVolumeKey
import com.omnireader.feature.ui.settings.AppCacheManager
import com.omnireader.feature.ui.theme.BookMorphOrigin
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.SettingsSubPageTransitionMode
import com.omnireader.feature.ui.theme.WeReadDarkPalette
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLightPalette
import com.omnireader.feature.ui.theme.weReadIconPathData
import com.omnireader.feature.ui.theme.weReadPalette
import com.omnireader.feature.ui.tts.TtsForegroundNotificationSpec
import com.omnireader.feature.ui.tts.TtsMediaCommand
import com.omnireader.feature.ui.tts.TtsMediaCommandDispatcher
import com.omnireader.feature.ui.tts.TtsPlaybackServiceController
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MainShellAndSettingsTest {

    @Test
    fun bottomBarHasStrictlyThreeTabsBookshelfExploreSettings() {
        val labels = TopLevelDestination.entries.map { it.label }
        assertEquals(listOf("书架", "探索", "设置"), labels)
        assertFalse(labels.contains("云同步"))
    }

    @Test
    fun readerSettingsNewFieldsRoundTripAndBackwardCompatDeserialize() = runBlocking {
        val defaults = ReaderSettings().clamped()
        assertEquals("system", defaults.darkMode)
        assertFalse(defaults.keepScreenOn)
        assertFalse(defaults.volumeKeyTurn)
        assertFalse(defaults.leftTapNextPage)
        assertEquals("auto", defaults.dualColumnMode)
        assertTrue(defaults.firstLineIndent)
        assertEquals("slide", defaults.pageTurnMode)

        val store = InMemoryPersistenceStore()
        val custom = ReaderSettings(
            pageTurnMode = "simulation",
            dualColumnMode = "single",
            firstLineIndent = false,
            darkMode = "dark",
            keepScreenOn = true,
            volumeKeyTurn = true,
            leftTapNextPage = true,
            updatedAt = 123456L,
        )
        store.settings.saveSettings(custom)
        val loaded = store.settings.loadSettings()
        assertEquals("simulation", loaded.pageTurnMode)
        assertEquals("single", loaded.dualColumnMode)
        assertFalse(loaded.firstLineIndent)
        assertEquals("dark", loaded.darkMode)
        assertTrue(loaded.keepScreenOn)
        assertTrue(loaded.volumeKeyTurn)
        assertTrue(loaded.leftTapNextPage)

        // Invalid darkMode clamps safely to "system"
        val invalidClamped = ReaderSettings(darkMode = "amoled_unknown").clamped()
        assertEquals("system", invalidClamped.darkMode)

        // Legacy JSON without new fields deserializes cleanly with defaults
        val legacyJson = """
            {
              "schemaVersion": 1,
              "theme": "sepia",
              "fontSizeSp": 18.0,
              "lineHeightMultiplier": 1.7,
              "letterSpacingEm": 0.02,
              "paragraphSpacingDp": 10.0,
              "pageTurnMode": "scroll",
              "dualColumnMode": "auto",
              "ttsSpeechRate": 1.0
            }
        """.trimIndent()
        val decoded = OmniJson.instance.decodeFromString<ReaderSettings>(legacyJson).clamped()
        assertEquals("scroll", decoded.pageTurnMode)
        assertEquals("system", decoded.darkMode)
        assertFalse(decoded.keepScreenOn)
        assertFalse(decoded.volumeKeyTurn)
        assertFalse(decoded.leftTapNextPage)
        assertTrue(decoded.firstLineIndent)

        // Serialized JSON round-trips cleanly
        val encoded = OmniJson.instance.encodeToString(loaded)
        val roundTripped = OmniJson.instance.decodeFromString<ReaderSettings>(encoded).clamped()
        assertEquals(loaded, roundTripped)
    }


    @Test
    fun leftTapNextPageRemapsLeftZonePrevToNextOnlyWhenEnabled() {
        assertEquals(
            ReaderTapAction.PREV_PAGE,
            NativePageTurnView.resolveTapActionWithLeftNext(ReaderTapAction.PREV_PAGE, leftTapNextPage = false),
        )
        assertEquals(
            ReaderTapAction.NEXT_PAGE,
            NativePageTurnView.resolveTapActionWithLeftNext(ReaderTapAction.PREV_PAGE, leftTapNextPage = true),
        )
        assertEquals(
            ReaderTapAction.TOGGLE_HUD,
            NativePageTurnView.resolveTapActionWithLeftNext(ReaderTapAction.TOGGLE_HUD, leftTapNextPage = true),
        )
        assertEquals(
            ReaderTapAction.DISMISS_OVERLAY,
            NativePageTurnView.resolveTapActionWithLeftNext(ReaderTapAction.DISMISS_OVERLAY, leftTapNextPage = true),
        )
        assertEquals("0 B", AppCacheManager.formatBytes(0L))
        assertEquals("1.5 MB", AppCacheManager.formatBytes(1_572_864L))
    }


    @Test
    fun themePalettesStatusBarInversionAndTopSafeAreaPaddingAreConsistent() {
        val light = weReadPalette(isDark = false)
        assertEquals(Color(0xFFF5F6F8), light.canvas)
        assertEquals(Color(0xFFFFFFFF), light.surface)
        assertEquals(Color(0xFF18191C), light.primaryText)
        assertEquals(Color(0xFF666B75), light.secondaryText)
        assertTrue(resolveIsLightStatusBar(isDarkTheme = false))
        assertTrue(light.canvas != light.primaryText)

        val dark = weReadPalette(isDark = true)
        assertEquals(Color(0xFF0E0F12), dark.canvas)
        assertEquals(Color(0xFF1C1D21), dark.surface)
        assertEquals(Color(0xFFECEEF2), dark.primaryText)
        assertEquals(Color(0xFF8E95A2), dark.secondaryText)
        assertFalse(resolveIsLightStatusBar(isDarkTheme = true))
        assertTrue(dark.canvas != dark.primaryText)
        assertTrue(WeReadLightPalette.canvas != WeReadDarkPalette.canvas)

        assertEquals(42f, resolveTopSafeAreaPaddingDp(32f, 10f), 0.01f)
        assertEquals(10f, resolveTopSafeAreaPaddingDp(-5f, 10f), 0.01f)
    }


    @Test
    fun benchmarkUpgrade_toc3000ReverseFilterAndProgressSliderPreview() {
        val entries = (0 until 3000).map { i ->
            TocDisplayEntry(
                id = "ch-$i",
                title = "第${i + 1}章 苍穹之战_${i + 1}",
                isCurrent = (i == 2345),
                originalIndex = i,
            )
        }
        val asc = ReaderUxHelpers.filterAndSortTocEntries(entries, "", descending = false)
        assertEquals(3000, asc.size)
        assertEquals(2345, ReaderUxHelpers.findCurrentTocDisplayIndex(asc))

        val desc = ReaderUxHelpers.filterAndSortTocEntries(entries, "", descending = true)
        assertEquals(3000, desc.size)
        assertEquals(2999 - 2345, ReaderUxHelpers.findCurrentTocDisplayIndex(desc))
        assertEquals(2999, desc.first().originalIndex)

        val filtered = ReaderUxHelpers.filterAndSortTocEntries(entries, "2346", descending = false)
        assertEquals(1, filtered.size)
        assertEquals(2345, filtered.first().originalIndex)

        val preview = ReaderUxHelpers.previewChapterAtFraction(
            titles = entries.map { it.title },
            fraction = 0.5,
            fallbackTitle = "fallback",
        )
        assertEquals(50, preview.percent)
        assertTrue(preview.chapterIndex in 1499..1500)
        assertTrue(preview.chapterTitle.contains("苍穹之战"))
    }

    @Test
    fun benchmarkUpgrade_txtSmartChapterSplitNumericBracketedAndOversizeSubdivision() {
        val mixedText = buildString {
            appendLine("001 初入江湖")
            appendLine("少年背剑下山。")
            appendLine("【第二章 风云突变】")
            appendLine("山雨欲来风满楼。")
            appendLine("chapter 3: The Trial")
            appendLine("He stepped into the arena.")
            appendLine("第4章 " + "很长的对话内容不应该被误判为章节标题".repeat(4))
            appendLine("依然属于第三章。")
        }
        val slices = TxtChapterIndexer.splitText(mixedText)
        assertEquals(3, slices.size)
        assertEquals("001 初入江湖", slices[0].title)
        assertEquals("【第二章 风云突变】", slices[1].title)
        assertEquals("chapter 3: The Trial", slices[2].title)

        // Single heading + giant body > maxChapterChars must automatically subdivide
        val giant = "前言\n" + "这是一段非常长的正文内容。\n".repeat(120)
        val customRules = TxtChapterRules(
            fallbackChunkChars = 300,
            maxChapterChars = 500,
        )
        val subdivided = TxtChapterIndexer.splitText(giant, customRules)
        assertTrue("Expected giant single-heading chapter to subdivide, got ${subdivided.size}", subdivided.size >= 4)
        assertTrue(subdivided.first().title.startsWith("前言 (1)"))
    }

    @Test
    fun benchmarkUpgrade_syncConflictSummaryAndCacheWhitelist() {
        // WebDAV conflict side-by-side summary
        val remoteRec = SyncRecord(
            bookId = "b1",
            bookTitle = "诡秘之主",
            bookAuthor = "爱潜水的乌贼",
            format = BookFormat.TXT,
            deviceId = "d-remote",
            deviceName = "MatePad Pro",
            platform = SyncPlatform.HARMONYOS,
            locator = Locator(
                format = BookFormat.TXT,
                chapterIndex = 12,
                chapterTitle = "第13章 终局",
                progressRatio = 0.64,
            ),
            updatedAt = 1_765_000_000_000L,
        )
        val summary = ReaderUxHelpers.buildSyncConflictSummary(
            localDeviceName = "Pixel 9",
            localChapterLabel = "第10章 前夕",
            localProgress = 0.42,
            localUpdatedAtMs = 1_764_990_000_000L,
            remoteRecord = remoteRec,
        )
        assertEquals("Pixel 9", summary.local.deviceName)
        assertEquals(42, summary.local.progressPercent)
        assertEquals("MatePad Pro", summary.remote.deviceName)
        assertEquals("第13章 终局", summary.remote.chapterLabel)
        assertEquals(64, summary.remote.progressPercent)

        // Cache cleanup whitelist protection
        assertTrue(ReaderUxHelpers.isProtectedFromCacheClear("books/my_novel.epub"))
        assertTrue(ReaderUxHelpers.isProtectedFromCacheClear("fonts/custom.ttf"))
        assertTrue(ReaderUxHelpers.isProtectedFromCacheClear("databases/omnireader.db"))
        assertTrue(ReaderUxHelpers.isProtectedFromCacheClear("shared_prefs/webdav.xml"))
        assertFalse(ReaderUxHelpers.isProtectedFromCacheClear("online_cache/book1/ch_0.txt"))
        assertFalse(ReaderUxHelpers.isProtectedFromCacheClear("cache/epub/tmp"))
    }


    @Test
    fun p1b_ttsForegroundNotificationAndInterruptDispatcher_workDeterministically() {
        val specPlaying = TtsForegroundNotificationSpec(
            isActive = true,
            bookTitle = "三体",
            chapterTitle = "第一章",
            isPlaying = true,
        )
        assertEquals("三体", specPlaying.contentTitle)
        assertEquals("正在朗读 · 第一章", specPlaying.contentText)

        val specPaused = specPlaying.copy(isPlaying = false, chapterTitle = "")
        assertEquals("已暂停", specPaused.contentText)

        var playCount = 0
        var pauseCount = 0
        var stopCount = 0
        val dispatcher = TtsMediaCommandDispatcher(
            onPlay = { playCount++ },
            onPause = { pauseCount++ },
            onStop = { stopCount++ },
            onNext = {},
            onPrevious = {},
        )
        TtsPlaybackServiceController.activeDispatcher = dispatcher
        TtsPlaybackServiceController.lastSpec = specPlaying

        // Toggling while playing dispatches PAUSE; headphone disconnect dispatches PAUSE; STOP dispatches STOP
        TtsPlaybackServiceController.handleServiceAction(
            TtsPlaybackServiceController.ACTION_TOGGLE_PLAY_PAUSE,
        )
        dispatcher.dispatch(TtsMediaCommand.HEADPHONE_DISCONNECTED)
        TtsPlaybackServiceController.handleServiceAction(
            TtsPlaybackServiceController.ACTION_STOP,
        )

        assertEquals(0, playCount)
        assertEquals(2, pauseCount)
        assertEquals(1, stopCount)
    }

    @Test
    fun p1b_pageTurnModeSwitch_resetsDelegateAndEnablesAnimationDuration() {
        for (mode in listOf(
            PageTurnMode.SIMULATION,
            PageTurnMode.SLIDE,
            PageTurnMode.SCROLL,
            PageTurnMode.NONE,
        )) {
            val delegate = createPageDelegate(mode.wireValue)
            assertEquals(mode == PageTurnMode.SCROLL, delegate.isVerticalScroll)
        }

        val simDuration = PageTurnPhysics.computeCommitDurationMs(
            modeWire = "simulation",
            remainingPx = 540.0,
            viewportWidthPx = 1080.0,
            releaseVelocityDpPerSec = 0.0,
        )
        val slideDuration = PageTurnPhysics.computeCommitDurationMs(
            modeWire = "slide",
            remainingPx = 540.0,
            viewportWidthPx = 1080.0,
            releaseVelocityDpPerSec = 0.0,
        )
        assertTrue(simDuration > 0)
        assertTrue(slideDuration > 0)
    }

    @Test
    fun uiUnification_designTokensAndVectorIcons_matchCrossPlatformContract() {
        assertEquals(8, WeReadDesignTokens.RADIUS_COVER_DP)
        assertEquals(12, WeReadDesignTokens.RADIUS_CONTROL_DP)
        assertEquals(16, WeReadDesignTokens.RADIUS_CARD_DP)
        assertEquals(24, WeReadDesignTokens.RADIUS_SHEET_DP)
        assertEquals(999, WeReadDesignTokens.RADIUS_PILL_DP)
        assertEquals(0.75f, WeReadDesignTokens.HAIRLINE_BORDER_WIDTH_DP)
        assertEquals(1.8f, WeReadDesignTokens.ICON_STROKE_WIDTH_DP)
        assertEquals(36, WeReadDesignTokens.SHEET_HANDLE_WIDTH_DP)
        assertEquals(4, WeReadDesignTokens.SHEET_HANDLE_HEIGHT_DP)

        assertEquals(57, WeReadIconName.entries.size)
        for (icon in WeReadIconName.entries) {
            val path = weReadIconPathData(icon).trim()
            assertTrue("Missing SVG path for $icon", path.isNotEmpty())
            assertTrue("Expected SVG path for $icon to start with M", path.startsWith("M"))
        }
    }

    @Test
    fun volumeKeyPageTurn_settingsGuardDirectionAndPairedDebounce() {
        // 1. ReaderSettings.volumeKeyInvert default, JSON round-trip, legacy fallback & sync merge
        val defaults = ReaderSettings()
        assertFalse(defaults.volumeKeyTurn)
        assertFalse(defaults.volumeKeyInvert)

        val encoded = OmniJson.instance.encodeToString(defaults.copy(volumeKeyTurn = true, volumeKeyInvert = true))
        val decoded = OmniJson.instance.decodeFromString<ReaderSettings>(encoded).clamped()
        assertTrue(decoded.volumeKeyTurn)
        assertTrue(decoded.volumeKeyInvert)

        val legacyDecoded = OmniJson.instance.decodeFromString<ReaderSettings>("""{"volumeKeyTurn":true}""").clamped()
        assertTrue(legacyDecoded.volumeKeyTurn)
        assertFalse(legacyDecoded.volumeKeyInvert)

        val mergedRemoteWins = mergeReaderSettings(
            localSettings = defaults.copy(volumeKeyTurn = true, volumeKeyInvert = false, updatedAt = 100L),
            remoteSettings = defaults.copy(volumeKeyTurn = true, volumeKeyInvert = true, updatedAt = 200L),
        )
        assertTrue(mergedRemoteWins.volumeKeyInvert)

        // 2. Interception guard
        assertTrue(shouldInterceptVolumeKey(volumeKeyTurnEnabled = true, isTtsPlaying = false, hasBlockingOverlay = false, isAppForeground = true))
        assertFalse(shouldInterceptVolumeKey(volumeKeyTurnEnabled = false, isTtsPlaying = false, hasBlockingOverlay = false, isAppForeground = true))
        assertFalse(shouldInterceptVolumeKey(volumeKeyTurnEnabled = true, isTtsPlaying = true, hasBlockingOverlay = false, isAppForeground = true))
        assertFalse(shouldInterceptVolumeKey(volumeKeyTurnEnabled = true, isTtsPlaying = false, hasBlockingOverlay = true, isAppForeground = true))
        assertFalse(shouldInterceptVolumeKey(volumeKeyTurnEnabled = true, isTtsPlaying = false, hasBlockingOverlay = false, isAppForeground = false))

        // 3. Direction resolution (standard & inverted)
        assertTrue(resolveVolumeKeyTurnForward(isVolumeDown = true, invertDirection = false))
        assertFalse(resolveVolumeKeyTurnForward(isVolumeDown = false, invertDirection = false))
        assertFalse(resolveVolumeKeyTurnForward(isVolumeDown = true, invertDirection = true))
        assertTrue(resolveVolumeKeyTurnForward(isVolumeDown = false, invertDirection = true))

        // 4. Paired ACTION_DOWN/ACTION_UP consumption + click debounce + repeat throttle
        val controller = VolumeKeyEventController()
        val turnedDirections = mutableListOf<Boolean>()
        var allowIntercept = true
        var inverted = false

        // First press at t=1000ms -> Volume Down => forward=true, consumed DOWN + paired UP
        assertTrue(controller.onKeyDown(25, isVolumeDown = true, repeatCount = 0, nowMs = 1000L, canIntercept = { allowIntercept }, invertDirection = { inverted }) { fwd -> turnedDirections.add(fwd); true })
        assertEquals(listOf(true), turnedDirections)
        assertTrue(controller.onKeyUp(25))
        assertFalse(controller.onKeyUp(25))

        // Rapid click within click debounce (1000 + 80ms < 160ms) -> swallowed without duplicate turn, UP still paired
        assertTrue(controller.onKeyDown(25, isVolumeDown = true, repeatCount = 0, nowMs = 1000L + VOLUME_KEY_CLICK_DEBOUNCE_MS / 2, canIntercept = { allowIntercept }, invertDirection = { inverted }) { fwd -> turnedDirections.add(fwd); true })
        assertEquals(listOf(true), turnedDirections)
        assertTrue(controller.onKeyUp(25))

        // Inverted click after debounce -> Volume Up => forward=true
        inverted = true
        assertTrue(controller.onKeyDown(24, isVolumeDown = false, repeatCount = 0, nowMs = 1000L + VOLUME_KEY_CLICK_DEBOUNCE_MS, canIntercept = { allowIntercept }, invertDirection = { inverted }) { fwd -> turnedDirections.add(fwd); true })
        assertEquals(listOf(true, true), turnedDirections)

        // Long-press repeat within 260ms throttle -> swallowed; at >=260ms -> fires
        assertTrue(controller.onKeyDown(24, isVolumeDown = false, repeatCount = 1, nowMs = 1000L + VOLUME_KEY_CLICK_DEBOUNCE_MS + 100L, canIntercept = { allowIntercept }, invertDirection = { inverted }) { fwd -> turnedDirections.add(fwd); true })
        assertEquals(listOf(true, true), turnedDirections)
        assertTrue(controller.onKeyDown(24, isVolumeDown = false, repeatCount = 2, nowMs = 1000L + VOLUME_KEY_CLICK_DEBOUNCE_MS + VOLUME_KEY_REPEAT_THROTTLE_MS, canIntercept = { allowIntercept }, invertDirection = { inverted }) { fwd -> turnedDirections.add(fwd); true })
        assertEquals(listOf(true, true, true), turnedDirections)
        assertTrue(controller.onKeyUp(24))

        // Guard disabled -> falls through to system volume
        allowIntercept = false
        assertFalse(controller.onKeyDown(25, isVolumeDown = true, repeatCount = 0, nowMs = 5000L, canIntercept = { allowIntercept }, invertDirection = { inverted }) { fwd -> turnedDirections.add(fwd); true })
        assertFalse(controller.onKeyUp(25))
    }

    @Test
    fun omniMotion_p1TransitionTokensAndReducedMotionFallbacksAreFrozen() {
        assertEquals(180, OmniMotion.TAB_SWITCH_MS)
        assertEquals(10, OmniMotion.TAB_SHIFT_DP)
        assertEquals(240, OmniMotion.PAGE_PUSH_ENTER_MS)
        assertEquals(180, OmniMotion.PAGE_PUSH_EXIT_MS)
        assertEquals(0.25f, OmniMotion.PAGE_PARALLAX_RATIO, 0.0001f)
        assertEquals(6, OmniMotion.SPLIT_DETAIL_SHIFT_DP)
        assertEquals(0.95f, OmniMotion.DIALOG_ENTER_SCALE, 0.0001f)
        assertEquals(0.95f, OmniMotion.BOOK_MORPH_DAMPING, 0.0001f)

        assertEquals(180, OmniMotion.resolveMotionDurationMs(OmniMotion.TAB_SWITCH_MS, reduceMotion = false))
        assertEquals(0, OmniMotion.resolveMotionDurationMs(OmniMotion.TAB_SWITCH_MS, reduceMotion = true))
        assertEquals(0, OmniMotion.resolveMotionDurationMs(OmniMotion.PAGE_PUSH_ENTER_MS, reduceMotion = true))
        assertEquals(0, OmniMotion.resolveMotionDurationMs(OmniMotion.PAGE_PUSH_EXIT_MS, reduceMotion = true))
    }

    @Test
    fun omniMotion_resolveTabSlideDirection_respectsOrderAndReduceMotion() {
        assertEquals(1, OmniMotion.resolveTabSlideDirection(0, 1, reduceMotion = false))
        assertEquals(1, OmniMotion.resolveTabSlideDirection(0, 2, reduceMotion = false))
        assertEquals(-1, OmniMotion.resolveTabSlideDirection(2, 0, reduceMotion = false))
        assertEquals(0, OmniMotion.resolveTabSlideDirection(1, 1, reduceMotion = false))
        assertEquals(0, OmniMotion.resolveTabSlideDirection(0, 2, reduceMotion = true))
        assertEquals(0, OmniMotion.resolveTabSlideDirection(2, 0, reduceMotion = true))
    }

    @Test
    fun omniMotion_resolveSubPageTransitionModeAndDialogScale_handleSplitAndReduceMotion() {
        assertEquals(
            SettingsSubPageTransitionMode.STACK_PUSH,
            OmniMotion.resolveSubPageTransitionMode(isSplitPane = false, reduceMotion = false),
        )
        assertEquals(
            SettingsSubPageTransitionMode.SPLIT_FADE,
            OmniMotion.resolveSubPageTransitionMode(isSplitPane = true, reduceMotion = false),
        )
        assertEquals(
            SettingsSubPageTransitionMode.NONE,
            OmniMotion.resolveSubPageTransitionMode(isSplitPane = false, reduceMotion = true),
        )
        assertEquals(
            SettingsSubPageTransitionMode.NONE,
            OmniMotion.resolveSubPageTransitionMode(isSplitPane = true, reduceMotion = true),
        )

        assertEquals(0.95f, OmniMotion.resolveDialogEnterScale(reduceMotion = false), 0.0001f)
        assertEquals(1.0f, OmniMotion.resolveDialogEnterScale(reduceMotion = true), 0.0001f)
    }

    @Test
    fun omniMotion_p2BookCoverMorphTokensAndKeyContractAreFrozen() {
        assertEquals(0.95f, OmniMotion.BOOK_MORPH_DAMPING, 0.0001f)
        assertEquals(380f, OmniMotion.BOOK_MORPH_STIFFNESS, 0.0001f)
        assertEquals(220, OmniMotion.BOOK_MORPH_FADE_MS)
        assertEquals("omni_book_cover_book_42", OmniMotion.resolveBookMorphKey("book_42"))
        assertEquals(220, OmniMotion.resolveMotionDurationMs(OmniMotion.BOOK_MORPH_FADE_MS, reduceMotion = false))
        assertEquals(0, OmniMotion.resolveMotionDurationMs(OmniMotion.BOOK_MORPH_FADE_MS, reduceMotion = true))
    }

    @Test
    fun omniMotion_singleTakeScopedMorphOriginAndDelayTokensAreFrozen() {
        assertEquals(180, OmniMotion.BOOK_OPENING_OVERLAY_DELAY_MS)
        assertEquals(0.97f, OmniMotion.SHELF_BG_DEPTH_SCALE, 0.0001f)
        assertEquals(24, OmniMotion.NAV_CHROME_EXIT_SHIFT_DP)
        assertEquals(0.94f, OmniMotion.HUD_SPRING_DAMPING, 0.0001f)
        assertEquals(420f, OmniMotion.HUD_SPRING_STIFFNESS, 0.0001f)

        // When HERO launches book_1, ONLY HERO attaches the key (no duplicate with GRID or LIST)
        assertTrue(OmniMotion.shouldAttachBookMorphKey("book_1", "book_1", BookMorphOrigin.HERO, BookMorphOrigin.HERO, false))
        assertFalse(OmniMotion.shouldAttachBookMorphKey("book_1", "book_1", BookMorphOrigin.HERO, BookMorphOrigin.GRID, false))
        assertFalse(OmniMotion.shouldAttachBookMorphKey("book_1", "book_1", BookMorphOrigin.HERO, BookMorphOrigin.LIST, false))

        // When LIST launches book_1, ONLY LIST attaches the key
        assertTrue(OmniMotion.shouldAttachBookMorphKey("book_1", "book_1", BookMorphOrigin.LIST, BookMorphOrigin.LIST, false))
        assertFalse(OmniMotion.shouldAttachBookMorphKey("book_1", "book_1", BookMorphOrigin.LIST, BookMorphOrigin.GRID, false))

        // Idle / non-targeted book: only GRID holds default key
        assertTrue(OmniMotion.shouldAttachBookMorphKey("book_2", "book_1", BookMorphOrigin.HERO, BookMorphOrigin.GRID, false))
        assertFalse(OmniMotion.shouldAttachBookMorphKey("book_2", "book_1", BookMorphOrigin.HERO, BookMorphOrigin.HERO, false))

        // reduceMotion or blank bookId disables morph key everywhere
        assertFalse(OmniMotion.shouldAttachBookMorphKey("book_1", "book_1", BookMorphOrigin.HERO, BookMorphOrigin.HERO, true))
        assertFalse(OmniMotion.shouldAttachBookMorphKey("   ", "book_1", BookMorphOrigin.GRID, BookMorphOrigin.GRID, false))
    }
}
