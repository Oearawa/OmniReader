package com.omnireader.feature.ui.reader

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.ui.unit.IntOffset
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt
import com.omnireader.core.model.BookBookmarkRecord
import com.omnireader.core.model.CustomFontRecord
import com.omnireader.core.model.CustomThemeRecord
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.HighlightRecord
import com.omnireader.core.model.resolveActiveCustomTheme
import com.omnireader.engine.reader.txt.BookSearchHit
import com.omnireader.feature.ui.theme.OmniBreakpoint
import com.omnireader.feature.ui.theme.OmniGlassStyle
import com.omnireader.feature.ui.theme.OmniGlassSurface
import com.omnireader.feature.ui.theme.LocalOmniReduceMotion
import com.omnireader.feature.ui.theme.OmniMotion
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadDesignTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPalette
import com.omnireader.feature.ui.theme.omniPressable
import com.omnireader.feature.ui.theme.resolveOmniLayoutSpec
import com.omnireader.feature.ui.theme.resolveReaderGlassStyle
import com.omnireader.feature.ui.theme.weReadPalette
import com.omnireader.feature.ui.theme.weReadSubtleBorder

internal fun resolveReaderThemeBgHex(
    activeThemeWire: String,
    customThemes: List<CustomThemeRecord>,
): String = when (activeThemeWire) {
    "light" -> "#FFFFFF"
    "sepia" -> "#F5EFE4"
    "green" -> "#DCEAD6"
    "dark" -> "#111214"
    else -> {
        val custom = if (activeThemeWire.startsWith("custom:")) {
            resolveActiveCustomTheme(activeThemeWire, customThemes)
        } else {
            null
        }
        custom?.backgroundHex?.takeIf { it.isNotBlank() }
            ?: if (activeThemeWire == "dark") "#111214" else "#F5EFE4"
    }
}

enum class ReaderHudSheet {
    NONE,
    SEARCH,
    TOC,
    PROGRESS,
    THEME,
    TYPOGRAPHY,
}

enum class ReaderTypographySubPanel {
    NONE,
    FONT_FAMILY,
    INDENT_AND_SPACING,
    PAGE_TURN_OR_FLOW,
}

data class ReaderHudTocItem(
    val id: String,
    val title: String,
    val isCurrent: Boolean,
    val isCached: Boolean = false,
    val isVolume: Boolean = false,
)

data class ReaderHudPageTurnOption(
    val wireValue: String,
    val label: String,
    val selected: Boolean,
)

/**
 * Pure overlay WeRead-style reader HUD shared across EPUB and TXT readers.
 * Never resizes or triggers rebuilds of the underlying WebView or Canvas.
 */
@Composable
fun WeReadReaderHudOverlay(
    showHud: Boolean,
    activeSheet: ReaderHudSheet,
    onSelectSheet: (ReaderHudSheet) -> Unit,
    onDismissHud: () -> Unit,
    onBack: () -> Unit,
    bookTitle: String,
    chapterTitle: String,
    progressRatio: Double,
    pageIndicatorText: String,
    activeThemeWire: String,
    onSelectThemeWire: (String) -> Unit,
    customThemes: List<CustomThemeRecord> = emptyList(),
    onUpsertCustomTheme: ((CustomThemeRecord) -> Unit)? = null,
    onDeleteCustomTheme: ((String) -> Unit)? = null,
    onToggleDayNight: () -> Unit,
    windowBrightness: Float,
    onBrightnessChange: (Float) -> Unit,
    fontSizePx: Int,
    onFontSizeChange: (Int) -> Unit,
    horizontalMarginDp: Int,
    onHorizontalMarginChange: (Int) -> Unit,
    lineHeightMultiplier: Double,
    onLineHeightChange: (Double) -> Unit,
    paragraphSpacingEm: Double,
    onParagraphSpacingChange: (Double) -> Unit,
    firstLineIndent: Boolean,
    onFirstLineIndentChange: (Boolean) -> Unit,
    fontFamilyWire: String,
    onFontFamilyChange: (String) -> Unit,
    customFonts: List<CustomFontRecord> = emptyList(),
    onImportCustomFontClick: (() -> Unit)? = null,
    onDeleteCustomFont: ((String) -> Unit)? = null,
    supportsEditorialTypography: Boolean,
    columnCount: Int,
    dualColumnMode: String = "auto",
    canUseDualColumn: Boolean,
    onSelectColumnCount: (Int) -> Unit,
    pageTurnLabel: String,
    pageTurnOptions: List<ReaderHudPageTurnOption>,
    onSelectPageTurnOption: (String) -> Unit,
    tocItems: List<ReaderHudTocItem>,
    onSelectTocIndex: (Int) -> Unit,
    highlights: List<HighlightRecord>,
    onSelectHighlight: (HighlightRecord) -> Unit,
    onCreateHighlight: (() -> Unit)?,
    isCurrentPageBookmarked: Boolean = false,
    onToggleBookmark: (() -> Unit)? = null,
    bookmarks: List<BookBookmarkRecord> = emptyList(),
    onSelectBookmark: (BookBookmarkRecord) -> Unit = {},
    onDeleteBookmark: (BookBookmarkRecord) -> Unit = {},
    highlightNotes: List<HighlightNoteRecord> = emptyList(),
    onSelectHighlightNote: (HighlightNoteRecord) -> Unit = {},
    onEditHighlightNote: (HighlightNoteRecord) -> Unit = {},
    onDeleteHighlightNote: (HighlightNoteRecord) -> Unit = {},
    onExportAnnotationsMarkdown: (() -> Unit)? = null,
    supportsSearch: Boolean = true,
    searchQuery: String = "",
    onSearchQueryChange: (String) -> Unit = {},
    onExecuteSearch: (String) -> Unit = {},
    searchResults: List<BookSearchHit> = emptyList(),
    isSearching: Boolean = false,
    hasSearched: Boolean = false,
    onSelectSearchHit: (BookSearchHit) -> Unit = {},
    onSwitchSourceClick: (() -> Unit)?,
    onOpenOnlineCacheClick: (() -> Unit)? = null,
    onReloadChapterClick: (() -> Unit)? = null,
    onOpenReplaceRulesClick: (() -> Unit)? = null,
    onPrevChapter: () -> Unit,
    onNextChapter: () -> Unit,
    canPrevChapter: Boolean,
    canNextChapter: Boolean,
    onScrubProgressFraction: (Float) -> Unit,
    autoTurnIntervalSec: Int = 0,
    onAutoTurnIntervalChange: ((Int) -> Unit)? = null,
    onStartTtsClick: (() -> Unit)? = null,
    showAddToBookshelfAction: Boolean = false,
    onAddToBookshelfClick: (() -> Unit)? = null,
    currentCharsetName: String = "",
    onSelectCharset: ((String?) -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val activeCustomTheme = remember(activeThemeWire, customThemes) {
        resolveActiveCustomTheme(activeThemeWire, customThemes)
    }
    val isDark = activeThemeWire == "dark" || (activeCustomTheme?.isDark == true)
    val palette: WeReadPalette = weReadPalette(isDark)
    val glassStyle = remember(activeThemeWire, customThemes, isDark) {
        val bgHex = resolveReaderThemeBgHex(activeThemeWire, customThemes)
        resolveReaderGlassStyle(bgHex, isDark)
    }
    var moreMenuExpanded by remember { mutableStateOf(false) }
    var tocTabIndex by remember { mutableStateOf(0) } // 0 = 目录, 1 = 书签, 2 = 笔记
    var subPanel by remember(activeSheet) { mutableStateOf(ReaderTypographySubPanel.NONE) }
    var showCustomThemeEditor by remember { mutableStateOf(false) }
    var editingCustomTheme by remember { mutableStateOf<CustomThemeRecord?>(null) }
    var showCharsetPickerDialog by remember { mutableStateOf(false) }

    val reduceMotion = LocalOmniReduceMotion.current
    val sheetEnterMs = OmniMotion.resolveMotionDurationMs(OmniMotion.SHEET_ENTER_MS, reduceMotion)
    val sheetExitMs = OmniMotion.resolveMotionDurationMs(OmniMotion.SHEET_EXIT_MS, reduceMotion)

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val layoutSpec = resolveOmniLayoutSpec(maxWidth.value)
        val isExpanded = layoutSpec.breakpoint != OmniBreakpoint.SM
        val stableTopInset = rememberStableStatusBarTopPadding()
        val stableBottomInset = rememberStableNavigationBarBottomPadding()
        val availableVerticalSpace = (maxHeight - stableTopInset - stableBottomInset - 146.dp)
            .coerceAtLeast(160.dp)
        val maxSidePaneHeight = availableVerticalSpace.coerceAtMost(560.dp)

        // Middle empty tap interceptor when HUD or sheet is visible
        if (showHud) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = {
                            if (activeSheet != ReaderHudSheet.NONE) {
                                onSelectSheet(ReaderHudSheet.NONE)
                            } else {
                                onDismissHud()
                            }
                        },
                    ),
            )
        }

        val calmEaseOut = remember { CubicBezierEasing(0.22f, 1.0f, 0.36f, 1.0f) }
        val hudEnterMs = if (reduceMotion) 0 else 220
        val hudExitMs = if (reduceMotion) 0 else 160
        val density = androidx.compose.ui.platform.LocalDensity.current
        val subtleBarShiftPx = with(density) { 20.dp.roundToPx() }
        val subtleSheetShiftPx = with(density) { 14.dp.roundToPx() }

        // Top minimal glass bar (calm, restrained glide)
        AnimatedVisibility(
            visible = showHud,
            enter = if (reduceMotion) {
                EnterTransition.None
            } else {
                fadeIn(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) +
                    slideInVertically(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) { -subtleBarShiftPx }
            },
            exit = if (reduceMotion) {
                ExitTransition.None
            } else {
                fadeOut(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) +
                    slideOutVertically(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) { -subtleBarShiftPx }
            },
            modifier = Modifier.align(Alignment.TopCenter),
        ) {
            ReaderHudTopBar(
                palette = palette,
                glassStyle = glassStyle,
                bookTitle = bookTitle,
                chapterTitle = chapterTitle,
                progressRatio = progressRatio,
                activeSheet = activeSheet,
                supportsSearch = supportsSearch,
                showAddToBookshelfAction = showAddToBookshelfAction,
                onAddToBookshelfClick = onAddToBookshelfClick,
                isCurrentPageBookmarked = isCurrentPageBookmarked,
                onToggleBookmark = onToggleBookmark,
                onBack = onBack,
                onToggleSearch = {
                    onSelectSheet(
                        if (activeSheet == ReaderHudSheet.SEARCH) ReaderHudSheet.NONE else ReaderHudSheet.SEARCH,
                    )
                },
                onStartTtsClick = onStartTtsClick,
                moreMenuExpanded = moreMenuExpanded,
                onMoreMenuExpandedChange = { moreMenuExpanded = it },
                onCreateHighlight = onCreateHighlight,
                onSwitchSourceClick = onSwitchSourceClick,
                onOpenOnlineCacheClick = onOpenOnlineCacheClick,
                onReloadChapterClick = onReloadChapterClick,
                onOpenReplaceRulesClick = onOpenReplaceRulesClick,
                onSelectCharset = onSelectCharset,
                currentCharsetName = currentCharsetName,
                onOpenCharsetPicker = { showCharsetPickerDialog = true },
                onOpenTocFromMenu = {
                    tocTabIndex = 0
                    onSelectSheet(ReaderHudSheet.TOC)
                },
            )
        }

        // Expanded MD/LG right-side floating Supporting Pane (keeps left reading canvas unobstructed)
        if (isExpanded) {
            val sidePaneShape = RoundedCornerShape(OmniShapeTokens.RADIUS_SHEET)
            val shadowColor = Color.Black.copy(alpha = if (isDark) 0.30f else 0.11f)
            AnimatedVisibility(
                visible = showHud && activeSheet != ReaderHudSheet.NONE,
                enter = if (reduceMotion) {
                    EnterTransition.None
                } else {
                    fadeIn(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) +
                        slideInVertically(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) { subtleSheetShiftPx }
                },
                exit = if (reduceMotion) {
                    ExitTransition.None
                } else {
                    fadeOut(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) +
                        slideOutVertically(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) { subtleSheetShiftPx }
                },
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(
                        top = stableTopInset + 52.dp,
                        end = (OmniSpacingTokens.SPACE_150 - 10.dp).coerceAtLeast(2.dp),
                        bottom = stableBottomInset + 58.dp + OmniSpacingTokens.SPACE_300 - 10.dp,
                    )
                    .width(layoutSpec.sidePaneWidthDp.dp + 20.dp)
                    .widthIn(max = maxWidth - OmniSpacingTokens.SPACE_100)
                    .heightIn(max = maxSidePaneHeight + 20.dp),
            ) {
                // Soft Canvas drop shadow inside 10dp breathing padding so AnimatedVisibility
                // never clips the feathering and shadow alpha stays 100% locked to fadeIn/fadeOut.
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(10.dp)
                        .omniSoftDropShadow(
                            cornerRadius = OmniShapeTokens.RADIUS_SHEET,
                            blurRadius = 10.dp,
                            offsetY = 3.dp,
                            shadowColor = shadowColor,
                            surfaceColor = glassStyle.fillFallback,
                        )
                        .clip(sidePaneShape)
                        .animateContentSize(
                            animationSpec = if (reduceMotion) {
                                snap()
                            } else {
                                tween(durationMillis = 200, easing = calmEaseOut)
                            },
                        ),
                ) {
                AnimatedContent(
                    targetState = activeSheet,
                    label = "HudSidePaneMorph",
                    transitionSpec = {
                        if (reduceMotion || initialState == targetState) {
                            (EnterTransition.None togetherWith ExitTransition.None)
                                .using(SizeTransform(clip = false))
                        } else {
                            (fadeIn(animationSpec = tween(160, easing = calmEaseOut)) togetherWith
                                fadeOut(animationSpec = tween(110, easing = FastOutSlowInEasing)))
                                .using(SizeTransform(clip = false))
                        }
                    },
                ) { targetSheet ->
                ReaderHudActiveSheet(
                    activeSheet = targetSheet,
                    isSidePane = true,
                    glassStyle = glassStyle,
                    palette = palette,
                    tocTabIndex = tocTabIndex,
                    onSelectTocTab = { tocTabIndex = it },
                    subPanel = subPanel,
                    onToggleSubPanel = { target ->
                        subPanel = if (subPanel == target) ReaderTypographySubPanel.NONE else target
                    },
                    searchQuery = searchQuery,
                    onSearchQueryChange = onSearchQueryChange,
                    onExecuteSearch = onExecuteSearch,
                    searchResults = searchResults,
                    isSearching = isSearching,
                    hasSearched = hasSearched,
                    onSelectSearchHit = onSelectSearchHit,
                    tocItems = tocItems,
                    onSelectTocIndex = onSelectTocIndex,
                    bookmarks = bookmarks,
                    onSelectBookmark = onSelectBookmark,
                    onDeleteBookmark = onDeleteBookmark,
                    highlightNotes = highlightNotes,
                    onSelectHighlightNote = onSelectHighlightNote,
                    onEditHighlightNote = onEditHighlightNote,
                    onDeleteHighlightNote = onDeleteHighlightNote,
                    onExportAnnotationsMarkdown = onExportAnnotationsMarkdown,
                    highlights = highlights,
                    onSelectHighlight = onSelectHighlight,
                    onCreateHighlight = onCreateHighlight,
                    chapterTitle = chapterTitle,
                    progressRatio = progressRatio,
                    pageIndicatorText = pageIndicatorText,
                    canPrevChapter = canPrevChapter,
                    canNextChapter = canNextChapter,
                    onPrevChapter = onPrevChapter,
                    onNextChapter = onNextChapter,
                    onScrubProgressFraction = onScrubProgressFraction,
                    autoTurnIntervalSec = autoTurnIntervalSec,
                    onAutoTurnIntervalChange = onAutoTurnIntervalChange,
                    windowBrightness = windowBrightness,
                    onBrightnessChange = onBrightnessChange,
                    activeThemeWire = activeThemeWire,
                    onSelectThemeWire = onSelectThemeWire,
                    customThemes = customThemes,
                    onOpenCreateCustomTheme = if (onUpsertCustomTheme != null) {
                        {
                            editingCustomTheme = null
                            showCustomThemeEditor = true
                        }
                    } else {
                        null
                    },
                    onOpenEditCustomTheme = if (onUpsertCustomTheme != null) {
                        { themeRec ->
                            editingCustomTheme = themeRec
                            showCustomThemeEditor = true
                        }
                    } else {
                        null
                    },
                    columnCount = columnCount,
                    dualColumnMode = dualColumnMode,
                    canUseDualColumn = canUseDualColumn,
                    onSelectColumnCount = onSelectColumnCount,
                    fontSizePx = fontSizePx,
                    onFontSizeChange = onFontSizeChange,
                    horizontalMarginDp = horizontalMarginDp,
                    onHorizontalMarginChange = onHorizontalMarginChange,
                    lineHeightMultiplier = lineHeightMultiplier,
                    onLineHeightChange = onLineHeightChange,
                    paragraphSpacingEm = paragraphSpacingEm,
                    onParagraphSpacingChange = onParagraphSpacingChange,
                    firstLineIndent = firstLineIndent,
                    onFirstLineIndentChange = onFirstLineIndentChange,
                    fontFamilyWire = fontFamilyWire,
                    onFontFamilyChange = onFontFamilyChange,
                    customFonts = customFonts,
                    onImportCustomFontClick = onImportCustomFontClick,
                    onDeleteCustomFont = onDeleteCustomFont,
                    supportsEditorialTypography = supportsEditorialTypography,
                    pageTurnLabel = pageTurnLabel,
                    pageTurnOptions = pageTurnOptions,
                    onSelectPageTurnOption = onSelectPageTurnOption,
                )
                }
                }
            }
        }

        // Bottom HUD stack (SM: single-container morphing sheet + full-width bottom bar; MD/LG: floating glass capsule)
        AnimatedVisibility(
            visible = showHud,
            enter = if (reduceMotion) {
                EnterTransition.None
            } else {
                fadeIn(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) +
                    slideInVertically(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) { subtleBarShiftPx }
            },
            exit = if (reduceMotion) {
                ExitTransition.None
            } else {
                fadeOut(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) +
                    slideOutVertically(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) { subtleBarShiftPx }
            },
            modifier = Modifier.align(Alignment.BottomCenter),
        ) {
            val bottomSheetShape = RoundedCornerShape(
                topStart = OmniShapeTokens.RADIUS_SHEET,
                topEnd = OmniShapeTokens.RADIUS_SHEET,
            )
            val bottomShadowColor = Color.Black.copy(alpha = if (isDark) 0.36f else 0.14f)
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                AnimatedVisibility(
                    visible = !isExpanded && activeSheet != ReaderHudSheet.NONE,
                    enter = if (reduceMotion) {
                        EnterTransition.None
                    } else {
                        fadeIn(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) +
                            slideInVertically(animationSpec = tween(hudEnterMs, easing = calmEaseOut)) { subtleSheetShiftPx }
                    },
                    exit = if (reduceMotion) {
                        ExitTransition.None
                    } else {
                        fadeOut(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) +
                            slideOutVertically(animationSpec = tween(hudExitMs, easing = FastOutSlowInEasing)) { subtleSheetShiftPx }
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = availableVerticalSpace),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 12.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .omniSoftDropShadow(
                                    cornerRadius = OmniShapeTokens.RADIUS_SHEET,
                                    blurRadius = 10.dp,
                                    offsetY = (-2).dp,
                                    shadowColor = Color.Black.copy(alpha = if (isDark) 0.28f else 0.10f),
                                    surfaceColor = glassStyle.fillFallback,
                                    roundBottomCorners = false,
                                )
                                .clip(bottomSheetShape)
                                .animateContentSize(
                                    animationSpec = if (reduceMotion) {
                                        snap()
                                    } else {
                                        tween(durationMillis = 200, easing = calmEaseOut)
                                    },
                                ),
                        ) {
                    AnimatedContent(
                        targetState = activeSheet,
                        label = "HudBottomSheetMorph",
                        transitionSpec = {
                            if (reduceMotion || initialState == targetState) {
                                (EnterTransition.None togetherWith ExitTransition.None)
                                    .using(SizeTransform(clip = false))
                            } else {
                                (fadeIn(animationSpec = tween(160, easing = calmEaseOut)) togetherWith
                                    fadeOut(animationSpec = tween(110, easing = FastOutSlowInEasing)))
                                    .using(SizeTransform(clip = false))
                            }
                        },
                    ) { targetSheet ->
                    ReaderHudActiveSheet(
                        activeSheet = targetSheet,
                        isSidePane = false,
                        glassStyle = glassStyle,
                        palette = palette,
                        tocTabIndex = tocTabIndex,
                        onSelectTocTab = { tocTabIndex = it },
                        subPanel = subPanel,
                        onToggleSubPanel = { target ->
                            subPanel = if (subPanel == target) ReaderTypographySubPanel.NONE else target
                        },
                        searchQuery = searchQuery,
                        onSearchQueryChange = onSearchQueryChange,
                        onExecuteSearch = onExecuteSearch,
                        searchResults = searchResults,
                        isSearching = isSearching,
                        hasSearched = hasSearched,
                        onSelectSearchHit = onSelectSearchHit,
                        tocItems = tocItems,
                        onSelectTocIndex = onSelectTocIndex,
                        bookmarks = bookmarks,
                        onSelectBookmark = onSelectBookmark,
                        onDeleteBookmark = onDeleteBookmark,
                        highlightNotes = highlightNotes,
                        onSelectHighlightNote = onSelectHighlightNote,
                        onEditHighlightNote = onEditHighlightNote,
                        onDeleteHighlightNote = onDeleteHighlightNote,
                        onExportAnnotationsMarkdown = onExportAnnotationsMarkdown,
                        highlights = highlights,
                        onSelectHighlight = onSelectHighlight,
                        onCreateHighlight = onCreateHighlight,
                        chapterTitle = chapterTitle,
                        progressRatio = progressRatio,
                        pageIndicatorText = pageIndicatorText,
                        canPrevChapter = canPrevChapter,
                        canNextChapter = canNextChapter,
                        onPrevChapter = onPrevChapter,
                        onNextChapter = onNextChapter,
                        onScrubProgressFraction = onScrubProgressFraction,
                        autoTurnIntervalSec = autoTurnIntervalSec,
                        onAutoTurnIntervalChange = onAutoTurnIntervalChange,
                        windowBrightness = windowBrightness,
                        onBrightnessChange = onBrightnessChange,
                        activeThemeWire = activeThemeWire,
                        onSelectThemeWire = onSelectThemeWire,
                        customThemes = customThemes,
                        onOpenCreateCustomTheme = if (onUpsertCustomTheme != null) {
                            {
                                editingCustomTheme = null
                                showCustomThemeEditor = true
                            }
                        } else {
                            null
                        },
                        onOpenEditCustomTheme = if (onUpsertCustomTheme != null) {
                            { themeRec ->
                                editingCustomTheme = themeRec
                                showCustomThemeEditor = true
                            }
                        } else {
                            null
                        },
                        columnCount = columnCount,
                        dualColumnMode = dualColumnMode,
                        canUseDualColumn = canUseDualColumn,
                        onSelectColumnCount = onSelectColumnCount,
                        fontSizePx = fontSizePx,
                        onFontSizeChange = onFontSizeChange,
                        horizontalMarginDp = horizontalMarginDp,
                        onHorizontalMarginChange = onHorizontalMarginChange,
                        lineHeightMultiplier = lineHeightMultiplier,
                        onLineHeightChange = onLineHeightChange,
                        paragraphSpacingEm = paragraphSpacingEm,
                        onParagraphSpacingChange = onParagraphSpacingChange,
                        firstLineIndent = firstLineIndent,
                        onFirstLineIndentChange = onFirstLineIndentChange,
                        fontFamilyWire = fontFamilyWire,
                        onFontFamilyChange = onFontFamilyChange,
                        customFonts = customFonts,
                        onImportCustomFontClick = onImportCustomFontClick,
                        onDeleteCustomFont = onDeleteCustomFont,
                        supportsEditorialTypography = supportsEditorialTypography,
                        pageTurnLabel = pageTurnLabel,
                        pageTurnOptions = pageTurnOptions,
                        onSelectPageTurnOption = onSelectPageTurnOption,
                    )
                    }
                    }
                    }
                }

                ReaderHudBottomNavBar(
                    isExpanded = isExpanded,
                    hudBarMaxWidthDp = layoutSpec.hudBarMaxWidthDp,
                    hasBottomSheetOpen = !isExpanded && activeSheet != ReaderHudSheet.NONE,
                    activeSheet = activeSheet,
                    isDark = isDark,
                    palette = palette,
                    glassStyle = glassStyle,
                    onSelectSheet = onSelectSheet,
                    onToggleDayNight = onToggleDayNight,
                )
            }
        }

        if (showCharsetPickerDialog && onSelectCharset != null) {
            HudCharsetPickerDialog(
                palette = palette,
                currentCharsetName = currentCharsetName,
                onSelectCharset = onSelectCharset,
                onDismiss = { showCharsetPickerDialog = false },
            )
        }

        if (showCustomThemeEditor && onUpsertCustomTheme != null) {
            CustomThemeEditorSheet(
                palette = palette,
                editingTheme = editingCustomTheme,
                onSaveAndApply = { saved ->
                    onUpsertCustomTheme(saved)
                    onSelectThemeWire("custom:${saved.themeId}")
                    showCustomThemeEditor = false
                    editingCustomTheme = null
                },
                onDelete = if (onDeleteCustomTheme != null) {
                    { tid ->
                        onDeleteCustomTheme(tid)
                        showCustomThemeEditor = false
                        editingCustomTheme = null
                    }
                } else {
                    null
                },
                onDismiss = {
                    showCustomThemeEditor = false
                    editingCustomTheme = null
                },
            )
        }
    }
}

@Composable
private fun ReaderHudTopBar(
    palette: WeReadPalette,
    glassStyle: OmniGlassStyle,
    bookTitle: String,
    chapterTitle: String,
    progressRatio: Double,
    activeSheet: ReaderHudSheet,
    supportsSearch: Boolean,
    showAddToBookshelfAction: Boolean,
    onAddToBookshelfClick: (() -> Unit)?,
    isCurrentPageBookmarked: Boolean,
    onToggleBookmark: (() -> Unit)?,
    onBack: () -> Unit,
    onToggleSearch: () -> Unit,
    onStartTtsClick: (() -> Unit)?,
    moreMenuExpanded: Boolean,
    onMoreMenuExpandedChange: (Boolean) -> Unit,
    onCreateHighlight: (() -> Unit)?,
    onSwitchSourceClick: (() -> Unit)?,
    onOpenOnlineCacheClick: (() -> Unit)?,
    onReloadChapterClick: (() -> Unit)?,
    onOpenReplaceRulesClick: (() -> Unit)?,
    onSelectCharset: ((String?) -> Unit)?,
    currentCharsetName: String,
    onOpenCharsetPicker: () -> Unit,
    onOpenTocFromMenu: () -> Unit,
) {
    val barShape = RoundedCornerShape(0.dp)
    Column(modifier = Modifier.fillMaxWidth()) {
        OmniGlassSurface(
            glassStyle = glassStyle,
            shape = barShape,
            enableBackdropBlur = false,
            shadowElevation = 0.dp,
        modifier = Modifier
            .fillMaxWidth()
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = {},
            ),
    ) {
        val stableStatusTop = rememberStableStatusBarTopPadding()
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = stableStatusTop)
                    .height(52.dp)
                    .padding(horizontal = OmniSpacingTokens.SPACE_050 + 2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = onBack) {
                    WeReadLineIcon(
                        name = WeReadIconName.BACK,
                        contentDescription = "返回",
                        tint = glassStyle.inkPrimary,
                        size = 21.dp,
                        strokeWidth = 1.8.dp,
                    )
                }
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .padding(horizontal = OmniSpacingTokens.SPACE_050 + 2.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = bookTitle,
                        color = glassStyle.inkPrimary,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    val pct = (progressRatio * 100).roundToInt().coerceIn(0, 100)
                    Text(
                        text = if (chapterTitle.isNotBlank()) "$chapterTitle · $pct%" else "已读 $pct%",
                        color = glassStyle.inkSecondary,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (showAddToBookshelfAction && onAddToBookshelfClick != null) {
                    Row(
                        modifier = Modifier
                            .height(30.dp)
                            .clip(RoundedCornerShape(OmniShapeTokens.RADIUS_PILL))
                            .background(palette.accent)
                            .omniPressable(onClick = onAddToBookshelfClick)
                            .padding(horizontal = 11.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_TIGHT),
                    ) {
                        WeReadLineIcon(
                            name = WeReadIconName.PLUS,
                            tint = Color.White,
                            size = 13.dp,
                            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
                        )
                        Text(
                            text = "书架",
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
                if (supportsSearch) {
                    IconButton(onClick = onToggleSearch) {
                        WeReadLineIcon(
                            name = WeReadIconName.SEARCH,
                            contentDescription = "书内搜索",
                            tint = if (activeSheet == ReaderHudSheet.SEARCH) palette.accent else glassStyle.inkPrimary,
                            size = 20.dp,
                            strokeWidth = 1.8.dp,
                        )
                    }
                }
                if (onStartTtsClick != null) {
                    IconButton(onClick = onStartTtsClick) {
                        WeReadLineIcon(
                            name = WeReadIconName.HEADPHONES,
                            contentDescription = "听书",
                            tint = glassStyle.inkPrimary,
                            size = 20.dp,
                            strokeWidth = 1.8.dp,
                        )
                    }
                }
                if (onToggleBookmark != null) {
                    IconButton(onClick = onToggleBookmark) {
                        WeReadLineIcon(
                            name = WeReadIconName.BOOKMARK,
                            contentDescription = "书签",
                            tint = if (isCurrentPageBookmarked) palette.accent else glassStyle.inkPrimary,
                            filled = isCurrentPageBookmarked,
                            size = 20.dp,
                            strokeWidth = 1.8.dp,
                        )
                    }
                }
                Box {
                    IconButton(onClick = { onMoreMenuExpandedChange(true) }) {
                        WeReadLineIcon(
                            name = WeReadIconName.MORE,
                            contentDescription = "更多",
                            tint = glassStyle.inkPrimary,
                            size = 20.dp,
                            strokeWidth = 1.8.dp,
                        )
                    }
                    if (moreMenuExpanded) {
                        DropdownMenu(
                            expanded = true,
                            onDismissRequest = { onMoreMenuExpandedChange(false) },
                            containerColor = Color.Transparent,
                            shadowElevation = 0.dp,
                            tonalElevation = 0.dp,
                        ) {
                            OmniGlassSurface(
                                glassStyle = glassStyle,
                                shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CARD),
                                enableBackdropBlur = true,
                                shadowElevation = 10.dp,
                            ) {
                                Column {
                                    if (onCreateHighlight != null) {
                                        DropdownMenuItem(
                                            text = { Text("划线高亮", color = glassStyle.inkPrimary, fontSize = 14.sp) },
                                            onClick = {
                                                onMoreMenuExpandedChange(false)
                                                onCreateHighlight()
                                            },
                                        )
                                    }
                                    if (onOpenOnlineCacheClick != null) {
                                        DropdownMenuItem(
                                            text = { Text("离线缓存", color = glassStyle.inkPrimary, fontSize = 14.sp) },
                                            onClick = {
                                                onMoreMenuExpandedChange(false)
                                                onOpenOnlineCacheClick()
                                            },
                                        )
                                    }
                                    if (onReloadChapterClick != null) {
                                        DropdownMenuItem(
                                            text = { Text("重新加载本章", color = glassStyle.inkPrimary, fontSize = 14.sp) },
                                            onClick = {
                                                onMoreMenuExpandedChange(false)
                                                onReloadChapterClick()
                                            },
                                        )
                                    }
                                    if (onOpenReplaceRulesClick != null) {
                                        DropdownMenuItem(
                                            text = { Text("替换净化", color = glassStyle.inkPrimary, fontSize = 14.sp) },
                                            onClick = {
                                                onMoreMenuExpandedChange(false)
                                                onOpenReplaceRulesClick()
                                            },
                                        )
                                    }
                                    if (onSelectCharset != null) {
                                        DropdownMenuItem(
                                            text = {
                                                Text(
                                                    text = if (currentCharsetName.isNotBlank()) "文件编码 ($currentCharsetName)" else "文件编码",
                                                    color = glassStyle.inkPrimary,
                                                    fontSize = 14.sp,
                                                )
                                            },
                                            onClick = {
                                                onMoreMenuExpandedChange(false)
                                                onOpenCharsetPicker()
                                            },
                                        )
                                    }
                                    DropdownMenuItem(
                                        text = { Text("章节目录", color = glassStyle.inkPrimary, fontSize = 14.sp) },
                                        onClick = {
                                            onMoreMenuExpandedChange(false)
                                            onOpenTocFromMenu()
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
            }
            HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = weReadSubtleBorder(palette))
        }
    }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(6.dp)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Black.copy(alpha = if (palette.isDark) 0.22f else 0.06f),
                            Color.Transparent,
                        ),
                    ),
                ),
        )
    }
}

@Composable
private fun ReaderHudBottomNavBar(
    isExpanded: Boolean,
    hudBarMaxWidthDp: Int,
    hasBottomSheetOpen: Boolean,
    activeSheet: ReaderHudSheet,
    isDark: Boolean,
    palette: WeReadPalette,
    glassStyle: OmniGlassStyle,
    onSelectSheet: (ReaderHudSheet) -> Unit,
    onToggleDayNight: () -> Unit,
) {
    val barShape = if (isExpanded) {
        RoundedCornerShape(OmniShapeTokens.RADIUS_SHEET)
    } else {
        RoundedCornerShape(0.dp)
    }
    val stableNavBottom = rememberStableNavigationBarBottomPadding()
    val capsuleShadowColor = Color.Black.copy(alpha = if (isDark) 0.30f else 0.11f)
    val outerModifier = if (isExpanded) {
        Modifier
            .padding(
                start = (OmniSpacingTokens.SPACE_200 - 10.dp).coerceAtLeast(4.dp),
                end = (OmniSpacingTokens.SPACE_200 - 10.dp).coerceAtLeast(4.dp),
                bottom = (OmniSpacingTokens.SPACE_150 + stableNavBottom - 10.dp).coerceAtLeast(2.dp),
            )
            .widthIn(max = hudBarMaxWidthDp.dp + 20.dp)
            .fillMaxWidth()
            .padding(10.dp)
            .omniSoftDropShadow(
                cornerRadius = OmniShapeTokens.RADIUS_SHEET,
                blurRadius = 10.dp,
                offsetY = 3.dp,
                shadowColor = capsuleShadowColor,
                surfaceColor = glassStyle.fillFallback,
            )
    } else {
        Modifier.fillMaxWidth()
    }
    val rowModifier = if (isExpanded) {
        Modifier
            .fillMaxWidth()
            .height(58.dp)
            .padding(horizontal = OmniSpacingTokens.SPACE_150)
    } else {
        Modifier
            .fillMaxWidth()
            .padding(bottom = stableNavBottom)
            .height(58.dp)
            .padding(horizontal = OmniSpacingTokens.SPACE_100)
    }

    Column(
        modifier = if (isExpanded) Modifier.fillMaxWidth() else Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (!isExpanded && !hasBottomSheetOpen) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(6.dp)
                    .background(
                        Brush.verticalGradient(
                            colors = listOf(
                                Color.Transparent,
                                Color.Black.copy(alpha = if (isDark) 0.22f else 0.06f),
                            ),
                        ),
                    ),
            )
        }
        Box(
            modifier = outerModifier,
            contentAlignment = Alignment.Center,
        ) {
            OmniGlassSurface(
                glassStyle = glassStyle,
                shape = barShape,
                enableBackdropBlur = false,
                shadowElevation = 0.dp,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = {},
                    ),
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    if (!isExpanded) {
                    HorizontalDivider(thickness = OmniShapeTokens.HAIRLINE_WIDTH, color = glassStyle.strokeOuter)
                }
                Row(
                    modifier = rowModifier,
                    horizontalArrangement = Arrangement.SpaceEvenly,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    HudBottomIconItem(
                        iconName = WeReadIconName.TOC,
                        label = "目录",
                        contentDesc = "目录",
                        active = activeSheet == ReaderHudSheet.TOC,
                        accent = palette.accent,
                        glassStyle = glassStyle,
                        onClick = {
                            onSelectSheet(
                                if (activeSheet == ReaderHudSheet.TOC) ReaderHudSheet.NONE else ReaderHudSheet.TOC,
                            )
                        },
                        modifier = Modifier.weight(1f),
                    )
                    HudBottomIconItem(
                        iconName = WeReadIconName.PROGRESS,
                        label = "进度",
                        contentDesc = "进度",
                        active = activeSheet == ReaderHudSheet.PROGRESS,
                        accent = palette.accent,
                        glassStyle = glassStyle,
                        onClick = {
                            onSelectSheet(
                                if (activeSheet == ReaderHudSheet.PROGRESS) ReaderHudSheet.NONE else ReaderHudSheet.PROGRESS,
                            )
                        },
                        modifier = Modifier.weight(1f),
                    )
                    HudBottomIconItem(
                        iconName = WeReadIconName.THEME,
                        label = "主题",
                        contentDesc = "主题",
                        active = activeSheet == ReaderHudSheet.THEME,
                        accent = palette.accent,
                        glassStyle = glassStyle,
                        onClick = {
                            onSelectSheet(
                                if (activeSheet == ReaderHudSheet.THEME) ReaderHudSheet.NONE else ReaderHudSheet.THEME,
                            )
                        },
                        modifier = Modifier.weight(1f),
                    )
                    HudBottomIconItem(
                        iconName = WeReadIconName.TYPOGRAPHY,
                        label = "排版",
                        contentDesc = "排版",
                        active = activeSheet == ReaderHudSheet.TYPOGRAPHY,
                        accent = palette.accent,
                        glassStyle = glassStyle,
                        onClick = {
                            onSelectSheet(
                                if (activeSheet == ReaderHudSheet.TYPOGRAPHY) ReaderHudSheet.NONE else ReaderHudSheet.TYPOGRAPHY,
                            )
                        },
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }
    }
    }
}

@Composable
private fun ReaderHudActiveSheet(
    activeSheet: ReaderHudSheet,
    isSidePane: Boolean,
    glassStyle: OmniGlassStyle,
    palette: WeReadPalette,
    tocTabIndex: Int,
    onSelectTocTab: (Int) -> Unit,
    subPanel: ReaderTypographySubPanel,
    onToggleSubPanel: (ReaderTypographySubPanel) -> Unit,
    searchQuery: String,
    onSearchQueryChange: (String) -> Unit,
    onExecuteSearch: (String) -> Unit,
    searchResults: List<BookSearchHit>,
    isSearching: Boolean,
    hasSearched: Boolean,
    onSelectSearchHit: (BookSearchHit) -> Unit,
    tocItems: List<ReaderHudTocItem>,
    onSelectTocIndex: (Int) -> Unit,
    bookmarks: List<BookBookmarkRecord>,
    onSelectBookmark: (BookBookmarkRecord) -> Unit,
    onDeleteBookmark: (BookBookmarkRecord) -> Unit,
    highlightNotes: List<HighlightNoteRecord>,
    onSelectHighlightNote: (HighlightNoteRecord) -> Unit,
    onEditHighlightNote: (HighlightNoteRecord) -> Unit,
    onDeleteHighlightNote: (HighlightNoteRecord) -> Unit,
    onExportAnnotationsMarkdown: (() -> Unit)?,
    highlights: List<HighlightRecord>,
    onSelectHighlight: (HighlightRecord) -> Unit,
    onCreateHighlight: (() -> Unit)?,
    chapterTitle: String,
    progressRatio: Double,
    pageIndicatorText: String,
    canPrevChapter: Boolean,
    canNextChapter: Boolean,
    onPrevChapter: () -> Unit,
    onNextChapter: () -> Unit,
    onScrubProgressFraction: (Float) -> Unit,
    autoTurnIntervalSec: Int = 0,
    onAutoTurnIntervalChange: ((Int) -> Unit)? = null,
    windowBrightness: Float,
    onBrightnessChange: (Float) -> Unit,
    activeThemeWire: String,
    onSelectThemeWire: (String) -> Unit,
    customThemes: List<CustomThemeRecord>,
    onOpenCreateCustomTheme: (() -> Unit)?,
    onOpenEditCustomTheme: ((CustomThemeRecord) -> Unit)?,
    columnCount: Int,
    dualColumnMode: String = "auto",
    canUseDualColumn: Boolean,
    onSelectColumnCount: (Int) -> Unit,
    fontSizePx: Int,
    onFontSizeChange: (Int) -> Unit,
    horizontalMarginDp: Int,
    onHorizontalMarginChange: (Int) -> Unit,
    lineHeightMultiplier: Double,
    onLineHeightChange: (Double) -> Unit,
    paragraphSpacingEm: Double,
    onParagraphSpacingChange: (Double) -> Unit,
    firstLineIndent: Boolean,
    onFirstLineIndentChange: (Boolean) -> Unit,
    fontFamilyWire: String,
    onFontFamilyChange: (String) -> Unit,
    customFonts: List<CustomFontRecord>,
    onImportCustomFontClick: (() -> Unit)?,
    onDeleteCustomFont: ((String) -> Unit)?,
    supportsEditorialTypography: Boolean,
    pageTurnLabel: String,
    pageTurnOptions: List<ReaderHudPageTurnOption>,
    onSelectPageTurnOption: (String) -> Unit,
) {
    when (activeSheet) {
        ReaderHudSheet.SEARCH -> BookSearchSheet(
            palette = palette,
            query = searchQuery,
            onQueryChange = onSearchQueryChange,
            onExecuteSearch = onExecuteSearch,
            results = searchResults,
            isSearching = isSearching,
            hasSearched = hasSearched,
            onSelectSearchHit = onSelectSearchHit,
            isSidePane = isSidePane,
            glassStyle = glassStyle,
        )

        ReaderHudSheet.TOC -> TocAndHighlightsSheet(
            palette = palette,
            tocTabIndex = tocTabIndex,
            onSelectTab = onSelectTocTab,
            tocItems = tocItems,
            onSelectTocIndex = onSelectTocIndex,
            bookmarks = bookmarks,
            onSelectBookmark = onSelectBookmark,
            onDeleteBookmark = onDeleteBookmark,
            highlightNotes = highlightNotes,
            onSelectHighlightNote = onSelectHighlightNote,
            onEditHighlightNote = onEditHighlightNote,
            onDeleteHighlightNote = onDeleteHighlightNote,
            onExportAnnotationsMarkdown = onExportAnnotationsMarkdown,
            legacyHighlights = highlights,
            onSelectLegacyHighlight = onSelectHighlight,
            onCreateHighlight = onCreateHighlight,
            isSidePane = isSidePane,
            glassStyle = glassStyle,
        )

        ReaderHudSheet.PROGRESS -> ProgressSheet(
            palette = palette,
            chapterTitle = chapterTitle,
            progressRatio = progressRatio,
            pageIndicatorText = pageIndicatorText,
            canPrevChapter = canPrevChapter,
            canNextChapter = canNextChapter,
            onPrevChapter = onPrevChapter,
            onNextChapter = onNextChapter,
            onScrubProgressFraction = onScrubProgressFraction,
            tocItems = tocItems,
            autoTurnIntervalSec = autoTurnIntervalSec,
            onAutoTurnIntervalChange = onAutoTurnIntervalChange,
            isSidePane = isSidePane,
            glassStyle = glassStyle,
        )

        ReaderHudSheet.THEME -> ThemeAndBrightnessSheet(
            palette = palette,
            windowBrightness = windowBrightness,
            onBrightnessChange = onBrightnessChange,
            activeThemeWire = activeThemeWire,
            onSelectThemeWire = onSelectThemeWire,
            customThemes = customThemes,
            onOpenCreateCustomTheme = onOpenCreateCustomTheme,
            onOpenEditCustomTheme = onOpenEditCustomTheme,
            columnCount = columnCount,
            dualColumnMode = dualColumnMode,
            canUseDualColumn = canUseDualColumn,
            onSelectColumnCount = onSelectColumnCount,
            isSidePane = isSidePane,
            glassStyle = glassStyle,
        )

        ReaderHudSheet.TYPOGRAPHY -> TypographySheet(
            palette = palette,
            fontSizePx = fontSizePx,
            onFontSizeChange = onFontSizeChange,
            horizontalMarginDp = horizontalMarginDp,
            onHorizontalMarginChange = onHorizontalMarginChange,
            lineHeightMultiplier = lineHeightMultiplier,
            onLineHeightChange = onLineHeightChange,
            paragraphSpacingEm = paragraphSpacingEm,
            onParagraphSpacingChange = onParagraphSpacingChange,
            firstLineIndent = firstLineIndent,
            onFirstLineIndentChange = onFirstLineIndentChange,
            fontFamilyWire = fontFamilyWire,
            onFontFamilyChange = onFontFamilyChange,
            customFonts = customFonts,
            onImportCustomFontClick = onImportCustomFontClick,
            onDeleteCustomFont = onDeleteCustomFont,
            supportsEditorialTypography = supportsEditorialTypography,
            pageTurnLabel = pageTurnLabel,
            pageTurnOptions = pageTurnOptions,
            onSelectPageTurnOption = onSelectPageTurnOption,
            subPanel = subPanel,
            onToggleSubPanel = onToggleSubPanel,
            isSidePane = isSidePane,
            glassStyle = glassStyle,
        )

        ReaderHudSheet.NONE -> Unit
    }
}

@Composable
private fun HudBottomIconItem(
    iconName: WeReadIconName,
    label: String,
    contentDesc: String,
    active: Boolean,
    accent: Color,
    glassStyle: OmniGlassStyle,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val tint = if (active) accent else glassStyle.inkPrimary
    Column(
        modifier = modifier
            .fillMaxHeight()
            .omniPressable(onClick = onClick)
            .semantics { contentDescription = contentDesc },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        WeReadLineIcon(
            name = iconName,
            tint = tint,
            size = 20.dp,
            strokeWidth = WeReadDesignTokens.ICON_STROKE_WIDTH,
        )
        Spacer(modifier = Modifier.height(2.dp))
        Text(
            text = label,
            color = if (active) accent else glassStyle.inkSecondary,
            fontSize = 10.sp,
            maxLines = 1,
        )
    }
}

private fun Modifier.omniSoftDropShadow(
    cornerRadius: Dp,
    blurRadius: Dp,
    offsetY: Dp,
    shadowColor: Color,
    surfaceColor: Color,
    roundBottomCorners: Boolean = true,
): Modifier = this.drawBehind {
    val radiusPx = cornerRadius.toPx()
    val blurPx = blurRadius.toPx()
    val dyPx = offsetY.toPx()
    drawIntoCanvas { canvas ->
        val paint = Paint()
        val frameworkPaint = paint.asFrameworkPaint()
        frameworkPaint.isAntiAlias = true
        frameworkPaint.color = surfaceColor.toArgb()
        frameworkPaint.setShadowLayer(blurPx, 0f, dyPx, shadowColor.toArgb())
        if (roundBottomCorners) {
            canvas.drawRoundRect(
                left = 0f,
                top = 0f,
                right = size.width,
                bottom = size.height,
                radiusX = radiusPx,
                radiusY = radiusPx,
                paint = paint,
            )
        } else {
            val path = android.graphics.Path().apply {
                addRoundRect(
                    android.graphics.RectF(0f, 0f, size.width, size.height),
                    floatArrayOf(radiusPx, radiusPx, radiusPx, radiusPx, 0f, 0f, 0f, 0f),
                    android.graphics.Path.Direction.CW,
                )
            }
            canvas.nativeCanvas.drawPath(path, frameworkPaint)
        }
    }
}
